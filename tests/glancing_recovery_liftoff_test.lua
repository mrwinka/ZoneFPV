-- Exercise the actual main.collide closure, actual swept collision dispatcher
-- and actual fixed-step flight/contact code. Only the native sphere query is
-- replaced by a static plane oracle with Unreal centimetres/result fields.
local modules=arg[1]or'mod/Scripts'
package.path=modules..'/?.lua;'..package.path
local flight=require('flight');local collision=require('drone_collision')
local profiles=require('aircraft_profiles');local battery=require('battery');local base=require('config')
local file=assert(io.open(arg[2]or(modules..'/main.lua'),'rb'))
local source=file:read('*a');file:close()
local body=assert(source:match('(local function collisionEnabled%(s%).-)%s*local function actionsAllowed'))
local passed=0
local function test(name,fn)fn();passed=passed+1;print('PASS '..name);io.stdout:flush()end
local function near(a,b,e)assert(math.abs(a-b)<(e or 1e-9),a..' differs from '..b)end
local function vec(p)return{X=p.x*100,Y=p.y*100,Z=p.z*100}end
local function meters(p)return{x=p.X/100,y=p.Y/100,z=p.Z/100}end
local function float(v)return string.unpack('f',string.pack('f',v))end
local zero={roll=0,pitch=0,yaw=0,throttle=0}
local function setup(id,axis,angle,slope,options)
 options=options or{}
 local c=setmetatable({},{__index=base});local pack={};assert(profiles.apply(profiles.preset(id),c,pack));c.flight_mode='acro'
 local n={x=math.sin(math.rad(slope or 0)),y=0,z=math.cos(math.rad(slope or 0))}
 -- Use the observed remote position and native centimetre conversion, rather
 -- than an origin-centred ideal floor. Float rounding is optional per query.
 local origin={x=4053.45,y=5489.75,z=4.91}
 -- Float-authored geometry is followed by a deliberately conservative full
 -- float32 hit-centre round trip, covering submillimetre shallow overlaps at
 -- distant coordinates even though the reflected FVector itself is double.
 if options.floatCm then
  for k,v in pairs(origin)do origin[k]=float(v*100)/100 end
  for k,v in pairs(n)do n[k]=float(v)end
  local length=math.sqrt(n.x*n.x+n.y*n.y+n.z*n.z)
  for k,v in pairs(n)do n[k]=v/length end
 end
 local p={x=origin.x+n.x*(c.radius+.002),y=origin.y,z=origin.z+n.z*(c.radius+.002)}
 if options.initialPenetration then for k,v in pairs(n)do p[k]=p[k]-v*options.initialPenetration end end
 local s=flight.new(p,0);s.battery=battery.new(pack)
 s.q=flight.axis(axis=='roll'and 1 or 0,axis=='pitch'and 1 or 0,0,math.rad(angle))
 local session={pawn={},camera={},world={},pc={},traceProfile='PlayerCapsule'}
 local stats={queries=0,hits=0,penetrating=0,enabled=true}
 local function trace(_,_,a,b,r,_,_,_,_,hit)
  stats.queries=stats.queries+1
  if not stats.enabled then return false end
  local normal=stats.normal or n
  local function distance(v)return(v.X/100-origin.x)*normal.x+(v.Y/100-origin.y)*normal.y+(v.Z/100-origin.z)*normal.z end
  local da,db=distance(a),distance(b);local radius=r/100
  local overlap=da<radius-1e-10
  -- Native initial-contact reports can be blocking Time=0/depth=0 even
  -- while the requested segment moves away from the floor. The previous
  -- oracle omitted this branch and therefore could not detect pinned takeoff.
  local startTouch=math.abs(da-radius)<=1e-9
  local t=(overlap or startTouch)and 0 or db<radius and math.max(0,(da-radius)/(da-db))or nil
  local depth=overlap and math.max(0,radius-da)*100 or 0
  if stats.wallX then
   local wa,wb=stats.wallX-a.X/100,stats.wallX-b.X/100
   local wo=wa<radius-1e-10
   local wt=(wo or math.abs(wa-radius)<=1e-9)and 0 or wb<radius and math.max(0,(wa-radius)/(wa-wb))or nil
   if wt and(not t or wt<t)then
    t=wt;normal={x=-1,y=0,z=0};depth=wo and math.max(0,radius-wa)*100 or 0
    stats.wallReports=(stats.wallReports or 0)+1
   end
  end
  if not t then return false end
  local loc={X=a.X+(b.X-a.X)*t,Y=a.Y+(b.Y-a.Y)*t,Z=a.Z+(b.Z-a.Z)*t}
  if options.floatCm then for k,v in pairs(loc)do loc[k]=float(v)end end
  hit.Location=loc;hit.ImpactPoint={X=loc.X-normal.x*r,Y=loc.Y-normal.y*r,Z=loc.Z-normal.z*r}
  hit.Normal={X=normal.x,Y=normal.y,Z=normal.z};hit.ImpactNormal=hit.Normal
  hit.Time=math.max(0,t);hit.PenetrationDepth=depth
  -- The installed UE4SS packed-bool alias returns true for both fields on
  -- an ordinary positive-Time blocking impact. It must not depenetrate that.
  hit.bBlockingHit=true;hit.bStartPenetrating=true
  stats.hits=stats.hits+1;if depth>0 then stats.penetrating=stats.penetrating+1 end
  return true
 end
 local system={SphereTraceSingle=trace,SphereTraceSingleByProfile=trace}
 local env={session=session,cfg=c,droneCollision=collision,flight=flight,vec=vec,meters=meters,system=system,
  weaponSettings={hasKamikaze=function()return false end},experiments={},math=math,ipairs=ipairs}
 local collide=assert(load(body..'\nreturn collide','@actual-main-collide','t',env))()
 stats.manualSteps=0
 local function actualCollision(state,old)
  if state.aircraftPhysics and state.aircraftPhysics.manualRecovery then stats.manualSteps=stats.manualSteps+1 end
  return collide(state,old)
 end
 local function advance(u,dt)
  collision.beginFrame(session,math.floor((s.accumulator+math.min(dt,.1)+1e-12)/c.step))
  return flight.advance(s,u,c,dt,actualCollision)
 end
 return s,c,n,stats,advance,collide,env,origin
end
local function recovery(id,axis,sign,angle,gas,slope,fps,options)
 local s,c,n,stats,advance=setup(id,axis,angle,slope,options);local dt=1/fps
 for _=1,math.ceil(.5/dt)do advance(zero,dt)end
 local u={roll=0,pitch=0,yaw=0,throttle=gas};u[axis]=sign
 local reached,active,steps=false,0,0;local best=-1
 for i=1,math.ceil(2/dt)do
  advance(u,dt);steps=i
  if s.aircraftPhysics.manualRecovery then active=active+1 end
  local up=flight.rotate(s.q,{x=0,y=0,z=1});local align=up.x*n.x+up.y*n.y+up.z*n.z;best=math.max(best,align)
  if align>=.9 then reached=true;break end
 end
 assert(reached,string.format('actual main/sphere contact cannot self-right: build%d %s sign%d start%d gas%.5f slope%d fps%d best_up%.6f',id,axis,sign,angle,gas,slope,fps,best))
 assert(stats.hits>0 and stats.manualSteps>0,'scenario must exercise native-shaped collision and manual recovery')
 local late
 for i=1,math.ceil(2/dt)do
  advance(zero,dt)
  if i==math.floor(1.5/dt)then late={x=s.p.x,y=s.p.y,z=s.p.z}end
 end
 local up=flight.rotate(s.q,{x=0,y=0,z=1});local align=up.x*n.x+up.y*n.y+up.z*n.z
 local drift=math.sqrt((s.p.x-late.x)^2+(s.p.y-late.y)^2+(s.p.z-late.z)^2)
 assert(align>=.9,'release must settle upright: '..align);assert(drift<.1,'neutral drift: '..drift)
 local resting=s.p.z
 for _=1,math.ceil(1/dt)do advance({roll=0,pitch=0,yaw=0,throttle=1},dt)end
 local rise=s.p.z-resting
 assert(rise>.5,'flipped frame cannot take off: rise '..rise)
 print(string.format('METRIC build%d %s sign%d start%d gas%.5f slope%d fps%d nativeFloat%d upright_seconds%.4f settled_up%.6f late_drift_m%.6f takeoff_rise_m%.6f hits%d overlaps%d',id,axis,sign,angle,gas,slope,fps,options and options.floatCm and 1 or 0,steps*dt,align,drift,rise,stats.hits,stats.penetrating))
end
test('upright ordinary takeoff escapes native zero-Time outgoing start touch',function()
 for _,id in ipairs({1,2,3})do
  local s,c,n,stats,advance=setup(id,'roll',0,0)
  for _=1,30 do advance(zero,1/60)end
  local resting=s.p.z
  for _=1,60 do advance({roll=0,pitch=0,yaw=0,throttle=1},1/60)end
  local rise=s.p.z-resting
  assert(rise>.5,'upright frame pinned by native start touch: rise '..rise)
  print(string.format('TAKEOFF build%d rise_m%.6f',id,rise))
 end
end)
test('ordinary takeoff and landing remain repeatable without attitude reset',function()
 local s,c,n,stats,advance,collide,env,origin=setup(1,'roll',0,0)
 for cycle=1,4 do
  s.motorsOff=false
  for _=1,30 do advance(zero,1/60)end
  local resting=s.p.z
  for _=1,18 do advance({roll=0,pitch=0,yaw=0,throttle=1},1/60)end
  assert(s.p.z-resting>.1,'repeated takeoff pinned in cycle '..cycle)
  s.motorsOff=true
  local landed=false
  for _=1,180 do
   advance(zero,1/60)
   -- Resting contact retains the original 2 mm clearance, whose fixed-step
   -- fall has a small nonzero sample velocity; do not demand a zero phase.
   if s.p.z<=origin.z+c.radius+.003 and math.abs(s.v.z)<.15 then landed=true;break end
  end
  assert(landed,string.format('must land through actual main/native-contact path cycle%d z%.5f vz%.5f up%.5f',cycle,s.p.z,s.v.z,flight.rotate(s.q,{x=0,y=0,z=1}).z))
  for _=1,30 do advance(zero,1/60)end
  print(string.format('CYCLE%d z%.5f vz%.5f up%.5f',cycle,s.p.z,s.v.z,flight.rotate(s.q,{x=0,y=0,z=1}).z))
  assert(flight.rotate(s.q,{x=0,y=0,z=1}).z>.9,'landing cannot require an artificial pose reset')
 end
 print('CYCLES 4 takeoff/landing cycles without pose reset')
end)
test('departure never ignores a floor collider or hides a farther wall',function()
 local s,c,n,stats,advance,collide,env,origin=setup(1,'roll',0,0)
 s.p.z=origin.z+c.radius;stats.wallX=s.p.x+c.radius+.03
 local old={x=s.p.x,y=s.p.y,z=s.p.z}
 s.p={x=old.x+.2,y=old.y,z=old.z+.01};s.v={x=10,y=0,z=1}
 collide(s,old)
 near(s.p.x,old.x);near(s.p.z,old.z+.002)
 local departed={x=s.p.x,y=s.p.y,z=s.p.z}
 s.p={x=departed.x+.2,y=departed.y,z=departed.z+.01};s.v={x=10,y=0,z=1}
 collide(s,departed)
 assert((stats.wallReports or 0)>0,'after floor clearance native sweep must still report the wall')
 assert(s.p.x<=stats.wallX-c.radius,'farther wall must prevent horizontal passage')
end)
test('observed small Acro native-centre contact rights both axes and stick directions',function()
 for _,axis in ipairs({'roll','pitch'})do for _,sign in ipairs({-1,1})do recovery(1,axis,sign,180,384/65535,0,60)end end
end)
test('actual main sphere path supports every build and side/inverted poses across callback rates',function()
 for _,id in ipairs({1,2,3})do
  recovery(id,'roll',-1,90,0,0,20)
  recovery(id,'pitch',1,180,.10,0,120)
 end
end)
test('native centimetre rounding and sloped floor retain finite recovery and neutral settling',function()
 recovery(1,'roll',-1,180,384/65535,12,60,{floatCm=true})
 recovery(3,'pitch',1,180,.10,-12,30,{floatCm=true})
 recovery(1,'pitch',-1,180,384/65535,0,60,{initialPenetration=.008})
end)
test('real overlap keeps depenetration margin while regular packed-bool impact retains safe centre',function()
 local s,c,n,stats,advance,collide,env=setup(1,'roll',180,0)
 -- Exact-centre support belongs to an explicit slow recovery request, not a
 -- generic tilted collision. Establish intent through the real flight step.
 flight.step(s,{roll=1,pitch=0,yaw=0,throttle=0},c,c.step)
 local function hit(depth,time,normal)
  env.system.SphereTraceSingle=function(_,_,a,b,r,_,_,_,_,out)
   out.Normal=normal;out.Location={X=b.X,Y=b.Y,Z=501};out.ImpactPoint={X=b.X,Y=b.Y,Z=491}
   out.bStartPenetrating=true;out.Time=time;out.PenetrationDepth=depth;return true
  end
  env.system.SphereTraceSingleByProfile=env.system.SphereTraceSingle
 end
 hit(0,.5,{X=0,Y=0,Z=1});collide(s,{x=s.p.x,y=s.p.y,z=s.p.z});near(s.p.z,5.01)
 hit(0,0,{X=0,Y=0,Z=1});collide(s,{x=s.p.x,y=s.p.y,z=s.p.z});near(s.p.z,5.01)
 local shallow={x=s.p.x,y=s.p.y,z=5.0096};hit(.04,0,{X=0,Y=0,Z=1});collide(s,shallow);near(s.p.z,5.01)
 local old={x=s.p.x,y=s.p.y,z=5.006};hit(.4,0,{X=0,Y=0,Z=1});collide(s,old);near(s.p.z,5.012)
end)
test('legacy and non-floor contacts retain the original native clearance',function()
 for _,kind in ipairs({'legacy','wall','ceiling'})do
  local s,c,n,stats,advance,collide,env=setup(1,'roll',180,0)
  local normal=kind=='wall'and{X=1,Y=0,Z=0}or kind=='ceiling'and{X=0,Y=0,Z=-1}or{X=0,Y=0,Z=1}
  if kind=='legacy'then c.aircraftPhysics.enabled=false end
  env.system.SphereTraceSingle=function(_,_,_,_,_,_,_,_,_,out)
   out.Normal=normal;out.Location={X=10,Y=20,Z=30};out.bStartPenetrating=true;out.Time=.5;out.PenetrationDepth=0;return true
  end
  env.system.SphereTraceSingleByProfile=env.system.SphereTraceSingle
  collide(s,{x=s.p.x,y=s.p.y,z=s.p.z})
  near(s.p.x,.1+normal.X*.002);near(s.p.y,.2+normal.Y*.002);near(s.p.z,.3+normal.Z*.002)
 end
end)
test('neutral does not flip or roll and missing support stops ground reverse without grace',function()
 local s,c,n,stats,advance=setup(1,'roll',180,0)
 for _=1,120 do advance(zero,1/60)end
 assert(flight.rotate(s.q,{x=0,y=0,z=1}).z<-.95 and not s.aircraftPhysics.manualRecovery)
 local before={x=s.p.x,y=s.p.y,z=s.p.z}
 for _=1,30 do advance(zero,1/60)end
 assert((s.p.x-before.x)^2+(s.p.y-before.y)^2+(s.p.z-before.z)^2<.00001)
 stats.enabled=false
 advance({roll=1,pitch=0,yaw=0,throttle=0},1/60)
 assert(not s.aircraftPhysics.manualRecovery,'missing floor cannot keep a recovery lease')
 for _,force in ipairs(s.aircraftPhysics.rotorForces)do assert(force>=-1e-9,'stale support cannot authorize reverse')end
end)
print('PASS '..passed..' actual main flip and liftoff groups')
