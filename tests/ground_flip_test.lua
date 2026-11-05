-- Real flight/aircraft/contact modules, no engine or controller mock.
package.path=(arg[1]or'mod/Scripts')..'/?.lua;'..package.path
local f=require('flight');local a=require('aircraft_physics')
local profiles=require('aircraft_profiles');local battery=require('battery');local base=require('config')
local passed=0
local function test(name,fn)fn();passed=passed+1;print('PASS '..name);io.stdout:flush()end
local function close(x,y,e)assert(math.abs(x-y)<(e or 1e-8),x..' differs from '..y)end
local function setup(id,axis,angle,slope)
 local c=setmetatable({},{__index=base});local pack={};assert(profiles.apply(profiles.preset(id or 2),c,pack))
 c.flight_mode='acro'
 local n={x=math.sin(math.rad(slope or 0)),y=0,z=math.cos(math.rad(slope or 0))}
 local s=f.new({x=0,y=0,z=c.radius/n.z},0);s.battery=battery.new(pack)
 s.q=f.axis(axis=='roll'and 1 or 0,axis=='pitch'and 1 or 0,0,math.rad(angle or 180))
 local contacts=0
 local function floor(body)
  local distance=body.p.x*n.x+body.p.y*n.y+body.p.z*n.z
  if distance<c.radius then
   contacts=contacts+1;local d=c.radius-distance
   local p={x=body.p.x+n.x*d,y=body.p.y+n.y*d,z=body.p.z+n.z*d}
   f.collide(body,p,n,c.restitution,c.surface_friction,c.speed_preset,
    {surfacePoint={x=p.x-n.x*c.radius,y=p.y-n.y*c.radius,z=p.z-n.z*c.radius},radius=c.radius})
  end
 end
 return s,c,n,floor,function()return contacts end
end
local zero={roll=0,pitch=0,yaw=0,throttle=0}
local function recovery(id,axis,sign,angle,gas,slope)
 local s,c,n,floor,contacts=setup(id,axis,angle,slope)
 for _=1,30 do f.advance(s,zero,c,1/120,floor)end
 local u={roll=0,pitch=0,yaw=0,throttle=gas or 0};u[axis]=sign
 local reached,reversals,steps=false,0,0
 for i=1,360 do
  f.advance(s,u,c,1/120,floor);steps=i
  local p=s.aircraftPhysics
  if p.manualRecovery then
   reversals=reversals+1
   assert(math.abs(s.thrust*p.massKg)<=math.min(4*p.maximumRotorForceN,p.massKg*c.gravity*n.z*.95)+1e-8,'bounded recovery collective')
   for _,force in ipairs(p.rotorForces)do assert(math.abs(force)<=p.maximumRotorForceN+1e-8,'motor capacity')end
   assert(math.abs(p.torque.x)<=4*p.maximumRotorForceN*(p.configuration.armLengthM+math.abs(p.centerOfMass.y))+1e-8,'physical roll moment')
   assert(math.abs(p.torque.y)<=4*p.maximumRotorForceN*(p.configuration.armLengthM+math.abs(p.centerOfMass.x))+1e-8,'physical pitch moment')
   assert(math.abs(p.torque.z)<=4*p.maximumRotorForceN*p.configuration.yawMomentArmM+1e-8,'physical yaw moment')
  end
  local up=f.rotate(s.q,{x=0,y=0,z=1})
  if up.x*n.x+up.y*n.y+up.z*n.z>=.9 then reached=true;break end
 end
 assert(contacts()>0 and reversals>0,'scenario must exercise ground recovery')
 assert(reached,string.format('self-right failed id%d %s sign%d start%d gas%.2f slope%d',id,axis,sign,angle,gas or 0,slope or 0))
 local late
 for i=1,240 do
  f.advance(s,zero,c,1/120,floor)
  if i==180 then late={x=s.p.x,y=s.p.y,z=s.p.z}end
 end
 local up=f.rotate(s.q,{x=0,y=0,z=1});local aligned=up.x*n.x+up.y*n.y+up.z*n.z
 local drift=math.sqrt((s.p.x-late.x)^2+(s.p.y-late.y)^2+(s.p.z-late.z)^2)
 assert(aligned>=.9,'released recovery must settle upright: '..aligned)
 assert(drift<.1,'neutral late ground drift: '..drift)
 print(string.format('METRIC build%d %s sign%d start%d gas%.2f slope%d upright_seconds%.4f settled_up%.6f late_drift_m%.6f',id,axis,sign,angle,gas or 0,slope or 0,steps/120,aligned,drift))
 return s,c,n,floor
end

test('ordinary Acro manually rights inverted and side poses using either roll or pitch direction',function()
 for _,axis in ipairs({'roll','pitch'})do for _,sign in ipairs({-1,1})do for _,angle in ipairs({90,180})do
  recovery(2,axis,sign,angle)
 end end end
end)
test('small and large builds retain low-gas recovery on sloped ground',function()
 for _,id in ipairs({1,3})do
  recovery(id,'roll',-1,180,.10,12)
  recovery(id,'pitch',1,90,.10,-12)
 end
end)
test('neutral resting frames do not self-right or roll like a ball',function()
 for _,angle in ipairs({0,180})do
  local s,c,n,floor=setup(2,'roll',angle)
  for _=1,240 do f.advance(s,zero,c,1/120,floor);assert(not s.aircraftPhysics.manualRecovery)end
  local up=f.rotate(s.q,{x=0,y=0,z=1}).z
  assert(angle==0 and up>.95 or angle==180 and up<-.95,'neutral frame pose changed')
  assert(s.aircraftPhysics.rotorPowerW<.001 and math.abs(s.omega.x)+math.abs(s.omega.y)+math.abs(s.omega.z)<.1,'neutral contact must settle')
 end
end)
test('releasing sticks immediately ends recovery and prevents powered ground rolling',function()
 local s,c,n,floor=setup(2,'roll',180)
 for _=1,30 do f.advance(s,zero,c,1/120,floor)end
 local active=false
 for _=1,120 do
  f.advance(s,{roll=1,pitch=0,yaw=0,throttle=0},c,1/120,floor)
  if s.aircraftPhysics.manualRecovery and math.abs(s.omega.x)>.5 then active=true;break end
 end
 assert(active,'release fixture must first observe an active moving recovery')
 f.advance(s,zero,c,1/120,floor);assert(not s.aircraftPhysics.manualRecovery)
 for _,force in ipairs(s.aircraftPhysics.rotorForces)do assert(force>=-1e-9,'released stick must stop reverse motors')end
 for _=1,240 do f.advance(s,zero,c,1/120,floor);assert(not s.aircraftPhysics.manualRecovery)end
 assert(s.aircraftPhysics.rotorPowerW<.001 and math.abs(s.omega.x)+math.abs(s.omega.y)+math.abs(s.omega.z)<.1)
end)
test('airborne, wall, ceiling and stale floor evidence cannot authorize reverse',function()
 for _,kind in ipairs({'air','wall','ceiling','stale','yaw','highgas'})do
  local s,c,n=setup(2,'roll',180);a.ensure(s,c)
  if kind~='air'then
   local normal=kind=='wall'and{x=1,y=0,z=0}or kind=='ceiling'and{x=0,y=0,z=-1}or n
   a.contact(s,s.p,normal,0,.8,1,{surfacePoint=s.p,radius=c.radius})
  end
  local u={roll=1,pitch=0,yaw=0,throttle=kind=='highgas'and .2 or 0}
  if kind=='yaw'then u.roll=0;u.yaw=1 end
  if kind=='stale'then s.aircraftPhysics.elapsed=s.aircraftPhysics.elapsed+c.step*3 end
  f.step(s,u,c,c.step);assert(not s.aircraftPhysics.manualRecovery,kind)
  for _,force in ipairs(s.aircraftPhysics.rotorForces)do assert(force>=-1e-9,'no reverse in '..kind)end
 end
end)
test('motor, battery, control and zero-speed cutoffs prevent powered recovery',function()
 for _,kind in ipairs({'motorsOff','controlLost','linkLost','empty','speed0'})do
  local s,c,n=setup(2,'roll',180);a.ensure(s,c)
  a.contact(s,s.p,n,0,.8,1,{surfacePoint=s.p,radius=c.radius})
  if kind=='empty'then s.battery.depleted=true
  elseif kind=='speed0'then c.speed_preset=0
  else s[kind]=true end
  f.step(s,{roll=1,pitch=0,yaw=0,throttle=0},c,c.step)
  assert(not s.aircraftPhysics.manualRecovery and s.thrust==0,kind)
  for _,force in ipairs(s.aircraftPhysics.rotorForces)do close(force,0)end
 end
end)
test('full-throttle free-flight trim and normal gravity remain unchanged',function()
 local s,c=setup(2,'roll',0);s.p.z=100
 for _=1,120 do f.step(s,{roll=0,pitch=0,yaw=0,throttle=1},c,c.step)end
 close(s.omega.x,0);close(s.omega.y,0);close(s.omega.z,0)
 assert(not s.aircraftPhysics.manualRecovery and f.rotate(s.q,{x=0,y=0,z=1}).z>.999999)
 local free,fc=setup(2,'roll',180);free.motorsOff=true;fc.linear_drag=0;fc.quadratic_drag=0
 f.step(free,zero,fc,fc.step);close(free.v.z,-fc.gravity*fc.step)
end)
print('PASS '..passed..' manual ground recovery groups')
