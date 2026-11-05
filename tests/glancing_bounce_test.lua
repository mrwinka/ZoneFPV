-- Reuse the frozen native-shaped floor oracle/actual-main closure fixture.
-- The fixture emits zero-Time outgoing touches; it never replaces flight or
-- aircraft contact code. A second oracle is exercised by retained suites.
local fp=assert(io.open('tests/ground_liftoff_test.lua','rb'));local fixture=fp:read('*a');fp:close()
local prefix=assert(fixture:match('^(.-)local function recovery'))
local api=assert(load(prefix..'\nreturn {setup=setup,flight=flight,zero=zero}','@ground-contact-fixture'))()
local f,setup,zero=api.flight,api.setup,api.zero
local aircraft=require('aircraft_physics')
local passed=0
local filter=arg[3]or'all'
local function test(name,fn)if filter=='all'or name:find(filter,1,true)then fn();passed=passed+1;print('PASS '..name);io.stdout:flush()end end
local function speed(s,c)
 local scale=f.horizontal_scale(c.speed_preset)
 return math.sqrt((s.v.x*scale)^2+(s.v.y*scale)^2+(s.v.z*1.5)^2)
end
local function energy(s,c)
 local p=s.aircraftPhysics
 return .5*p.massKg*speed(s,c)^2+.5*(p.inertia.x*s.omega.x^2+p.inertia.y*s.omega.y^2+p.inertia.z*s.omega.z^2)
end
test('coast glancing contacts preserve forward trajectory in upright side and inverted poses',function()
 for _,id in ipairs({1,2,3})do for _,angle in ipairs({0,4,75,180})do for _,motorsOff in ipairs({false,true})do
  local s,c,n,stats,advance=setup(id,'pitch',angle,0);c.restitution=1;c.surface_friction=.8;s.motorsOff=motorsOff
  local start=s.p.x;s.v={x=20,y=0,z=-.1/1.5}
  for _=1,60 do
   advance(zero,1/60)
   assert(not s.aircraftPhysics.contactRecoveryRequested and not s.aircraftPhysics.manualRecovery,'neutral skim must not become turtle recovery')
  end
  local moved=s.p.x-start
  assert(stats.hits>0 and moved>5,string.format('glancing position pinned: build%d angle%d motorsOff%s moved%.6f retained_vx%.6f',id,angle,tostring(motorsOff),moved,s.v.x))
  print(string.format('GLANCE build%d angle%d motorsOff%d forward_m%.6f final_vx%.6f',id,angle,motorsOff and 1 or 0,moved,s.v.x))
 end end end
end)
test('reverse ground recovery cannot activate during a fast low-gas roll contact',function()
 for _,id in ipairs({1,2,3})do
  local s,c,n,stats,advance=setup(id,'roll',180,0);c.restitution=1;c.surface_friction=.8
  s.v={x=20,y=0,z=-.1/1.5};local start=s.p.x;local fastContact=false
  local u={roll=.5,pitch=0,yaw=0,throttle=.02}
  for _=1,240 do
   local before=speed(s,c);advance(u,1/240)
   if before>2.5 then
    assert(not s.aircraftPhysics.contactRecoveryRequested and not s.aircraftPhysics.manualRecovery,'fast skim triggered manual reverse')
    for _,force in ipairs(s.aircraftPhysics.rotorForces)do assert(force>=-1e-9,'fast skim allocated reverse motor thrust')end
    if s.aircraftPhysics.contactCount>0 then fastContact=true end
   end
  end
  assert(fastContact and s.p.x-start>5,'fast commanded skim must continue its swept trajectory')
  print(string.format('FAST_ROLL build%d forward_m%.6f final_speed%.6f',id,s.p.x-start,speed(s,c)))
 end
end)
test('first contact receives pilot recovery intent without a circular fresh-floor prerequisite',function()
 local s,c,n,stats,advance,collide,env,origin=setup(1,'roll',180,0)
 local u={roll=1,pitch=0,yaw=0,throttle=0};local contact,active=false,false
 for _=1,120 do
  advance(u,1/240)
  local p=s.aircraftPhysics
  if not contact and p.contactCount>0 then
   contact=true
   assert(p.contactRecoveryRequested,'first hit must see the pilot request established before contact')
   assert(math.abs(s.p.z-(origin.z+c.radius))<1e-8,'first recovery touch must not introduce a separation gap')
  end
  active=active or p.manualRecovery
 end
 assert(contact and active,'first actual native floor contact must enable subsequent slow manual recovery')
end)
test('speed gate uses world calibration and recovery intent alone grants no airborne authority',function()
 for _,preset in ipairs({.5,2,5})do for _,mode in ipairs({'acro','3d'})do
  for _,worldSpeed in ipairs({2.4,2.6})do
   local s,c,n=setup(1,'roll',180,0);c.speed_preset=preset;c.flight_mode=mode
   aircraft.ensure(s,c);aircraft.contact(s,s.p,n,0,.8,f.horizontal_scale(preset),{surfacePoint=s.p,radius=c.radius})
   s.v={x=worldSpeed/f.horizontal_scale(preset),y=0,z=0}
   f.step(s,{roll=1,pitch=0,yaw=0,throttle=mode=='3d'and .5 or 0},c,c.step)
   assert(s.aircraftPhysics.contactRecoveryRequested==(worldSpeed<2.5),'incorrect calibrated recovery speed')
   assert(s.aircraftPhysics.groundRecovery==(worldSpeed<2.5),'speed boundary must also gate actual recovery')
  end
 end end
 for _,kind in ipairs({'airborne','stale','motorsOff','controlLost','linkLost','empty','release'})do
  local s,c,n=setup(1,'roll',180,0);aircraft.ensure(s,c)
  if kind~='airborne'then aircraft.contact(s,s.p,n,0,.8,1,{surfacePoint=s.p,radius=c.radius})end
  if kind=='stale'then s.aircraftPhysics.elapsed=s.aircraftPhysics.elapsed+c.step*3
  elseif kind=='empty'then s.battery.depleted=true
  elseif kind~='airborne'and kind~='release'then s[kind]=true end
  f.step(s,{roll=kind=='release'and 0 or 1,pitch=0,yaw=0,throttle=0},c,c.step)
  assert(not s.aircraftPhysics.manualRecovery,kind..' cannot authorize reverse')
  if kind=='airborne'or kind=='stale'then assert(s.aircraftPhysics.contactRecoveryRequested,'request may exist before fresh floor authority')
  else assert(not s.aircraftPhysics.contactRecoveryRequested,kind..' must clear the request')end
  aircraft.cutoff(s);assert(not s.aircraftPhysics.contactRecoveryRequested,'cutoff must clear contact intent')
 end
end)
test('energy and Coulomb normal-tangent response remain unchanged for glancing impacts',function()
 for _,id in ipairs({1,2,3})do for _,mu in ipairs({0,.8})do
  local s,c,n=setup(id,'roll',0,0);aircraft.ensure(s,c);s.v={x=20,y=0,z=-1/1.5}
  local before=energy(s,c)
  f.collide(s,s.p,n,1,mu,c.speed_preset,{surfacePoint={x=s.p.x,y=s.p.y,z=s.p.z-c.radius},radius=c.radius})
  assert(energy(s,c)<=before+1e-8,'impact created kinetic energy')
  assert(s.v.x>18 and s.v.z*1.5>.9,'glancing impact must rebound without erasing tangential momentum')
  if mu==0 then assert(math.abs(s.v.x-20)<1e-8,'frictionless contact must preserve tangential momentum')end
 end end
end)
test('slow recovery completes its partial-upright edge without broadening motor limits',function()
 for _,up in ipairs({.85,.95})do
  local s,c,n=setup(1,'roll',math.deg(math.acos(up)),0)
  aircraft.ensure(s,c);aircraft.contact(s,s.p,n,0,.8,1,{surfacePoint=s.p,radius=c.radius})
  f.step(s,{roll=1,pitch=0,yaw=0,throttle=0},c,c.step)
  local p=s.aircraftPhysics
  assert(p.contactRecoveryRequested and p.manualRecovery==(up<.9),'recovery must finish through the edge and stop at an upright support pose')
  if p.manualRecovery then
   assert(math.abs(s.thrust*p.massKg)<=math.min(p.maximumRotorForceN,p.massKg*c.gravity*.95)+1e-8,'recovery collective cap changed')
   for _,force in ipairs(p.rotorForces)do assert(math.abs(force)<=p.maximumRotorForceN+1e-8,'rotor cap changed')end
  end
 end
end)
assert(passed>0,'no selected test groups')
print('PASS '..passed..' glancing contact groups')
