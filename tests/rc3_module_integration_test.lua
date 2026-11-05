package.path='mod/Scripts/?.lua;'..package.path
local flight=require('flight')
local physics=require('aircraft_physics')
local battery=require('battery')
local profiles=require('aircraft_profiles')
local radio=require('radio_link')
local wind=require('wind')
local base=require('config')
local function near(x,y,t)assert(math.abs(x-y)<(t or 1e-9),tostring(x)..' ~= '..tostring(y))end
local function assembly()
    local p=profiles.defaults();p['physics.enabled']=1;p['rates.model']=1;p['link.enabled']=1;p['link.recoverSeconds']=.1
    local c=setmetatable({},{__index=base});local pack={};assert(profiles.apply(p,c,pack))
    local f=flight.new({x=0,y=0,z=100},0);f.battery=battery.new(pack)
    return c,{origin={x=0,y=0,z=100},flight=f},{}
end
local c,s,epoch=assembly()
local u={roll=.5,pitch=-.2,yaw=.25,throttle=0}
for _=1,120 do flight.step(s.flight,u,c,c.step)end
local before=s.flight.omega.x;assert(before< -1 and s.flight.aircraftPhysics.rotorPowerW>0)
local settings={enabled=true,range=1000,attenuation=2}
local source={experiment=c.experiments.link,epoch=epoch,controlBlocked=true}
local r=assert(radio.update(s,settings,.05,source));assert(r.controlLost and not r.videoLost)
local q=s.flight.q.x
flight.step(s.flight,u,c,c.step)
assert(s.flight.omega.x< -.5 and s.flight.q.x~=q,'Actual rates must coast while the control channel is unavailable')
near(s.flight.thrust,0);near(s.flight.aircraftPhysics.rotorPowerW,0);near(s.flight.battery.requestedPowerW,10)
local elapsed=r.model.elapsed
assert(radio.update(s,settings,.1,{experiment=c.experiments.link,epoch={}})==nil)
near(r.model.elapsed,elapsed);assert(s.flight.controlLost)
source.controlBlocked=false
for _=1,9 do assert(radio.update(s,settings,.01,source).controlLost)end
assert(radio.update(s,settings,.01,source).controlAvailable and not s.flight.controlLost)
flight.step(s.flight,u,c,c.step)
assert(s.flight.aircraftPhysics.motorsAvailable and s.flight.aircraftPhysics.rotorPowerW>0)
assert(not s.flight.linkLost,'recovery must leave the permanent latch untouched')
radio.lose(s,'destroyed');source.controlBlocked=false
for _=1,30 do radio.update(s,settings,.01,source);flight.step(s.flight,u,c,c.step)end
assert(s.flight.linkLost and s.radio.lost and not s.flight.aircraftPhysics.motorsAvailable)

-- Link is independently opt-in: unavailable controls must not run the legacy
-- rate controller or regenerate filtered thrust while the inertia model is OFF.
local legacy,legacySession,legacyEpoch=assembly();legacy.aircraftPhysics.enabled=false
local powered={roll=.5,pitch=-.2,yaw=.25,throttle=.4}
for _=1,120 do flight.step(legacySession.flight,powered,legacy,legacy.step)end
local legacySource={experiment=legacy.experiments.link,epoch=legacyEpoch,controlBlocked=true}
assert(radio.update(legacySession,settings,.05,legacySource).controlLost)
local spin=legacySession.flight.omega.x;local orientation=legacySession.flight.q.w
flight.advance(legacySession.flight,powered,legacy,.5)
near(legacySession.flight.omega.x,spin);assert(legacySession.flight.q.w~=orientation)
near(legacySession.flight.thrust,0);near(legacySession.flight.battery.requestedPowerW,10)
legacySource.controlBlocked=false
assert(radio.update(legacySession,settings,.1,legacySource).controlAvailable)
flight.step(legacySession.flight,powered,legacy,legacy.step)
assert(legacySession.flight.thrust>0 and not legacySession.flight.linkLost)

-- Recentring is the same physical aircraft and battery, with a fresh epoch.
s.flight.aircraftPhysics.damage=.45
local old=s.flight;local fresh=flight.new(s.origin,0);physics.carryWear(old,fresh);fresh.battery=old.battery
near(fresh.battery.usedMah,old.battery.usedMah)
assert(not fresh.linkLost and not fresh.controlLost and fresh.omega.x==0)
s.flight=fresh;s.radio=nil;epoch={};source.epoch=epoch
assert(radio.update(s,settings,.01,source).controlAvailable)
flight.step(fresh,u,c,c.step);near(fresh.aircraftPhysics.damage,.45)
assert(fresh.aircraftPhysics.elapsed<.01 and fresh.aircraftPhysics.contactCount==0)

-- Energy integration converges as the supported fixed step is reduced.
local function simulate(dt)
    local cfg,session=assembly();cfg.step=dt
    for _=1,math.floor(2/dt+.5)do
        flight.step(session.flight,{roll=.4,pitch=-.25,yaw=.3,throttle=.25},cfg,dt)
    end
    return session.flight
end
local coarse,fine=simulate(1/240),simulate(1/480)
assert(math.abs(coarse.battery.usedMah-fine.battery.usedMah)<.01)
near(coarse.omega.x,fine.omega.x,.01);near(coarse.omega.y,fine.omega.y,.01)

-- Profile SI wind reaches the aerodynamic branch without altering rate inputs.
c,s=assembly();local options={enabled=true,speed=4,heading=90,gust=0,vertical=0}
local air=wind.new(options,5);c.aircraftPhysics.wind=air:update(0)
local quiet={roll=0,pitch=0,yaw=0,throttle=0};flight.step(s.flight,quiet,c,c.step)
assert(s.flight.v.y>0 and math.abs(s.flight.v.x)<1e-9)
near(s.flight.omega.x,0);near(s.flight.omega.y,0);near(s.flight.omega.z,0)

-- Wind can be enabled independently of the experimental inertia/controller.
for _,preset in ipairs({.5,2,4})do
    local windy=setmetatable({speed_preset=preset,linear_drag=1,quadratic_drag=0,
        aircraftPhysics={enabled=false,wind={enabled=true,x=4,y=-2,z=3}}},{__index=base})
    local still=setmetatable({speed_preset=preset,linear_drag=1,quadratic_drag=0},{__index=base})
    local a,b=flight.new({x=0,y=0,z=100},0),flight.new({x=0,y=0,z=100},0)
    local quiet={roll=0,pitch=0,yaw=0,throttle=0}
    flight.step(a,quiet,windy,windy.step);flight.step(b,quiet,still,still.step)
    near(a.v.x*flight.horizontal_scale(preset),4*windy.step)
    near(a.v.y*flight.horizontal_scale(preset),-2*windy.step)
    near((a.v.z-b.v.z)*1.5,3*windy.step)
    for _=2,480 do flight.step(a,quiet,windy,windy.step)end
    assert(a.p.x>4 and a.p.y< -2,'wind alone must visibly change the trajectory')
    assert(not a.aircraftPhysics,'wind alone must not create the inertia/controller state')
end
for _,vector in ipairs({{enabled=false,x=40,y=-20,z=10},{enabled=true,x=0,y=0,z=0}})do
    local off=setmetatable({aircraftPhysics={enabled=false,wind=vector}},{__index=base})
    local a,b=flight.new({x=0,y=0,z=100},0),flight.new({x=0,y=0,z=100},0)
    for _=1,480 do flight.step(a,u,off,off.step);flight.step(b,u,base,base.step)end
    for _,axis in ipairs({'x','y','z'})do assert(a.p[axis]==b.p[axis]and a.v[axis]==b.v[axis])end
    assert(a.q.w==b.q.w and a.q.x==b.q.x and a.q.y==b.q.y and a.q.z==b.q.z,
        'OFF and zero wind must preserve the exact accepted trajectory')
end
print('PASS RC3 modules: Actual rates/control loss/recovery/epoch latch isolation, wear-only recenter, fixed-step energy convergence and SI wind integration')
