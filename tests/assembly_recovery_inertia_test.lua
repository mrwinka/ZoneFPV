-- Actual main closure and public OBB sweep plane oracle; not Chaos/game validation.
package.path='mod/Scripts/?.lua;'..package.path
local f=require('flight');local a=require('aircraft_physics');local d=require('drone_collision');local profiles=require('aircraft_profiles');local base=require('config');local battery=require('battery')
local function read(p)local h=assert(io.open(p,'rb'));local s=h:read('*a');h:close();return s end
local actual=assert(read('mod/Scripts/main.lua'):match('(local function collisionEnabled%(s%).-)%s*local function actionsAllowed'))
local function dot(a,b)return a.x*b.x+a.y*b.y+a.z*b.z end
local function vec(p)return{X=p.x*100,Y=p.y*100,Z=p.z*100}end
local zero={roll=0,pitch=0,yaw=0,throttle=0};local failures=0;local cases=0
local maxRight,maxTurn=0,0
local function run(id,axis,angle,yaw,slope,gas,callback,saved,scenario)
 scenario=scenario or{}
 local c=setmetatable({},{__index=base});local profile=saved and assert(profiles.parse(read(scenario.profilePath or'build/rc3-fix-verification-followup/diagnostic/aircraft-profile.txt')))or profiles.preset(id)
 for key,value in pairs(scenario.profileChanges or{})do profile[key]=value end
 assert(profiles.apply(profile,c));c.flight_mode='acro'
 local s=f.new({x=0,y=0,z=1},0);s.battery=battery.new(c.aircraftBattery)
 if scenario.soc then s.battery.remainingMah=s.battery.capacity*scenario.soc;s.battery.usedMah=s.battery.capacity-s.battery.remainingMah;s.battery.percent=100*scenario.soc end
 s.q=f.mul(f.axis(0,0,1,math.rad(yaw)),f.axis(axis=='roll'and 1 or 0,axis=='pitch'and 1 or 0,0,math.rad(angle)));a.ensure(s,c)
 local n={x=math.sin(math.rad(slope)),y=0,z=math.cos(math.rad(slope))};local calls=0
 local function nativeFloor(_,pawn,start,finish,half,orientation,filter,complex,ignore,draw,hit)
  calls=calls+1
  local q=f.mul(f.mul(f.axis(0,0,1,math.rad(orientation.Yaw)),f.axis(0,1,0,-math.rad(orientation.Pitch))),f.axis(1,0,0,-math.rad(orientation.Roll)))
  local extent=0;for _,v in ipairs({{x=half.X,y=0,z=0},{x=0,y=half.Y,z=0},{x=0,y=0,z=half.Z}})do extent=extent+math.abs(dot(f.rotate(q,v),n))end
  local from,to=start.X*n.x+start.Y*n.y+start.Z*n.z-extent,finish.X*n.x+finish.Y*n.y+finish.Z*n.z-extent
  local t;if from< -1e-9 then t=0;hit.PenetrationDepth=-from elseif to<0 then t=math.max(0,from/(from-to));hit.PenetrationDepth=0 elseif from<=1e-9 then t=0;hit.PenetrationDepth=0 else return false end
  hit.Time=t;hit.bStartPenetrating=true;hit.Normal=vec({x=n.x/100,y=n.y/100,z=n.z/100})
  hit.Location={X=start.X+(finish.X-start.X)*t,Y=start.Y+(finish.Y-start.Y)*t,Z=start.Z+(finish.Z-start.Z)*t}
  hit.ImpactPoint={X=hit.Location.X-n.x*extent,Y=hit.Location.Y-n.y*extent,Z=hit.Location.Z-n.z*extent};return true
 end
 local system={BoxTraceSingle=nativeFloor};local session={pawn={},camera={},traceProfile=false,assemblyQualifiedSystem=system}
 local env={session=session,cfg=c,droneCollision=d,aircraftPhysics=a,flight=f,vec=vec,meters=function(p)return{x=p.X/100,y=p.Y/100,z=p.Z/100}end,system=system,weaponSettings={hasKamikaze=function()return false end},experiments={},math=math,ipairs=ipairs}
 local collide=assert(load(actual..'\nreturn collide','@actual-main','t',env))()
 for _=1,math.ceil(.5/callback)do f.advance(s,zero,c,callback,collide)end
 local u=scenario.input or{roll=0,pitch=0,yaw=0,throttle=gas};if not scenario.input then u[axis]=1 end
 local tipped=dot(f.rotate(s.q,{x=0,y=0,z=1}),n)<.8
 local found;local active=0;local requests=0;local maxSpeed=0;local support=0
 for i=1,math.ceil(4/callback)do
  f.advance(s,u,c,callback,collide)
  if scenario.inspect then scenario.inspect(s,c,n)end
  local p=s.aircraftPhysics;if p.manualRecovery then active=active+1 end;if p.contactRecoveryRequested then requests=requests+1 end
  local up=dot(f.rotate(s.q,{x=0,y=0,z=1}),n);if up<0 then tipped=true end
  maxSpeed=math.max(maxSpeed,math.sqrt(s.v.x^2+s.v.y^2+s.v.z^2));if p.supportTime and p.elapsed-p.supportTime<c.step*1.5 then support=support+1 end
  if tipped and up>=.9 then found=i*callback;break end
 end
 cases=cases+1
 if found and not scenario.noAftercare then
  if angle>=90 then maxRight=math.max(maxRight,found)else maxTurn=math.max(maxTurn,found)end
  for _=1,math.ceil(2/callback)do f.advance(s,zero,c,callback,collide);assert(not s.aircraftPhysics.manualRecovery,'release must retire recovery')end
  assert(dot(f.rotate(s.q,{x=0,y=0,z=1}),n)>=.85,'released frame must remain upright')
  local z=s.p.z
  for _=1,math.ceil(1/callback)do f.advance(s,{roll=0,pitch=0,yaw=0,throttle=.7},c,callback,collide)end
  assert(s.p.z>z+.3,'liftoff after recovery must not pin')
 end
 if not found and not scenario.expectedCutoff then failures=failures+1;print(string.format('FAIL id%d %s start%d yaw%d slope%d gas%.2f dt%.4f up%.3f active%d request%d support%d maxspeed%.3f xyz%.3f/%.3f/%.3f',id,axis,angle,yaw,slope,gas,callback,dot(f.rotate(s.q,{x=0,y=0,z=1}),n),active,requests,support,maxSpeed,s.p.x,s.p.y,s.p.z))end
 return{found=found,state=s,config=c,normal=n,active=active,requests=requests}
end
if rawget(_G,'ZONEFPV_ASSEMBLY_RECOVERY_FIXTURE_ONLY')then return{run=run,physics=a,flight=f,battery=battery,profiles=profiles,base=base}end
for _,axis in ipairs({'roll','pitch'})do for _,angle in ipairs({0,45,90,135,180})do for _,yaw in ipairs({0,45})do run(0,axis,angle,yaw,0,0,1/60,true)end end end
assert(failures==0,'saved custom wide frame failed manual ground recovery')
print('PASS saved custom 61x62cm profile arbitrary starts recover, release, and lift; twenty actual-main/native-OBB scenarios')
for _,id in ipairs({1,3})do for _,axis in ipairs({'roll','pitch'})do for _,v in ipairs({{90,45,0,0,1/60},{135,45,15,0,1/60},{180,45,30,0,1/60},{180,0,-15,.1,1/30},{90,45,-30,.1,1/60},{180,45,0,0,.12}})do run(id,axis,table.unpack(v))end end end
assert(failures==0,'oblique/sloping native-OBB floor stalled recovery')
print('PASS small/large frames oblique slopes, low gas and long callback retain bounded recovery and liftoff')
print(string.format('METRIC actual_native_obb cases%d self_right_max_s%.4f commanded_full_turn_max_s%.4f',cases,maxRight,maxTurn))

-- Exact pre-fix module is an immutable behavioral control; ordinary control
-- must not change just because the explicit recovery intent was moved earlier.
local before=assert(loadfile('build/rc3-fix-verification-followup/physics-before/aircraft_physics.lua'))()
local current=assert(loadfile('mod/Scripts/aircraft_physics.lua'))()
for _,kind in ipairs({'air','neutral','yaw','highgas','highspeed','wall','ceiling','stale','unavailable','3d'})do
 local c=setmetatable({},{__index=base});assert(profiles.apply(assert(profiles.parse(read('build/rc3-fix-verification-followup/diagnostic/aircraft-profile.txt'))),c))
 local old,new=f.new({x=0,y=0,z=1},0),f.new({x=0,y=0,z=1},0)
 local function prepare(m,s)
  s.q=f.axis(1,0,0,math.pi);m.ensure(s,c)
  if kind~='air'then m.contact(s,s.p,kind=='wall'and{x=1,y=0,z=0}or kind=='ceiling'and{x=0,y=0,z=-1}or{x=0,y=0,z=1},0,.8,1,{surfacePoint=s.p,radius=.5})end
  if kind=='stale'then s.aircraftPhysics.elapsed=s.aircraftPhysics.elapsed+c.step*3 end
  if kind=='highspeed'then s.v.x=3 end
 end
 if kind=='3d'then c.flight_mode='3d'end
 prepare(before,old);prepare(current,new)
 local tilt=kind~='neutral'and kind~='yaw';local gas=kind=='highgas'and .2 or 0
 local target={x=tilt and 2 or 0,y=0,z=kind=='yaw'and 1 or 0}
 before.step(old,target,c,c.step,gas,kind~='unavailable',tilt or kind=='yaw',tilt)
 current.step(new,target,c,c.step,gas,kind~='unavailable',tilt or kind=='yaw',tilt)
 for _,key in ipairs({'w','x','y','z'})do assert(old.q[key]==new.q[key],'ordinary quaternion changed: '..kind)end
 for _,key in ipairs({'x','y','z'})do assert(old.omega[key]==new.omega[key],'ordinary angular response changed: '..kind)end
 for i=1,4 do assert(old.aircraftPhysics.rotorForces[i]==new.aircraftPhysics.rotorForces[i],'ordinary allocation changed: '..kind)end
 assert(old.thrust==new.thrust,'ordinary thrust changed: '..kind)
end
print('PASS exact old/new ordinary airborne, neutral, high-gas/speed, wall/ceiling, stale, unavailable and3D response parity')
