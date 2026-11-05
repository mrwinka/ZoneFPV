package.path='mod/Scripts/?.lua;'..package.path
local f=require('flight');local a=require('aircraft_physics');local d=require('drone_collision');local profiles=require('aircraft_profiles');local base=require('config')
local function vec(p)return{X=p.x*100,Y=p.y*100,Z=p.z*100}end
local zero={roll=0,pitch=0,yaw=0,throttle=0}
local function nativeFloor(_,pawn,start,finish,half,orientation,filter,complex,ignore,draw,hit)
    local q=f.mul(f.mul(f.axis(0,0,1,math.rad(orientation.Yaw)),f.axis(0,1,0,-math.rad(orientation.Pitch))),f.axis(1,0,0,-math.rad(orientation.Roll)))
    local extent=0
    for _,v in ipairs({{x=half.X,y=0,z=0},{x=0,y=half.Y,z=0},{x=0,y=0,z=half.Z}})do extent=extent+math.abs(f.rotate(q,v).z)end
    local from,to=start.Z-extent,finish.Z-extent
    local time
    if from< -1e-9 then time=0;hit.PenetrationDepth=-from
    elseif to<0 then time=math.max(0,from/(from-to));hit.PenetrationDepth=0
    elseif from<=1e-9 then time=0;hit.PenetrationDepth=0 -- native outgoing start touch
    else return false end
    hit.Time=time;hit.bStartPenetrating=true;hit.Normal={X=0,Y=0,Z=1}
    hit.Location={X=start.X+(finish.X-start.X)*time,Y=start.Y+(finish.Y-start.Y)*time,Z=start.Z+(finish.Z-start.Z)*time}
    hit.ImpactPoint={X=hit.Location.X,Y=hit.Location.Y,Z=0};return true
end
local total,maxSeconds=0,0
for id=1,3 do for _,axis in ipairs({'roll','pitch'})do for _,sign in ipairs({-1,1})do for _,angle in ipairs({0,90,180})do
    local c=setmetatable({},{__index=base});assert(profiles.apply(profiles.preset(id),c));local s=f.new({x=0,y=0,z=1},0)
    s.q=f.axis(axis=='roll'and 1 or 0,axis=='pitch'and 1 or 0,0,math.rad(angle));a.ensure(s,c)
    local shape=a.collisionEnvelope(s,c);local _,_,h,r=d.assemblySweep(vec(s.p),vec(s.p),s.q,s.q,shape)
    local q=s.q;local extent=0
    for _,v in ipairs({{x=shape.half.x,y=0,z=0},{x=0,y=shape.half.y,z=0},{x=0,y=0,z=shape.half.z}})do extent=extent+math.abs(f.rotate(q,v).z)end
    s.p.z=extent-f.rotate(q,shape.center).z
    local system={BoxTraceSingle=nativeFloor}
    local session={pawn={},camera={},traceProfile=false,assemblyQualifiedSystem=system}
    local function collide(body,old)
        local yes,hit=d.traceAssembly(system,session,vec(old),vec(body.p),old.q,body.q,shape)
        if not yes then return end
        body.q=hit.AssemblyQ
        local p={x=hit.Location.X/100,y=hit.Location.Y/100,z=hit.Location.Z/100}
        local depth=hit.PenetrationDepth or 0
        if d.isPenetrating(hit)and depth>0 then p={x=old.x,y=old.y,z=old.z+depth/100}end
        if not(body.aircraftPhysics.contactRecoveryRequested and depth<=.1)then p.z=p.z+.002 end
        f.collide(body,p,{x=0,y=0,z=1},c.restitution,c.surface_friction,c.speed_preset,d.contact(hit,p,{x=0,y=0,z=1},shape.radius))
    end
    for _=1,30 do f.advance(s,zero,c,1/120,collide)end
    local u={roll=0,pitch=0,yaw=0,throttle=0};u[axis]=sign
    local tipped=angle~=0;local reached
    for i=1,600 do
        f.advance(s,u,c,1/120,collide)
        local up=f.rotate(s.q,{x=0,y=0,z=1}).z
        if up<0 then tipped=true end
        if tipped and up>=.9 then reached=i/120;break end
    end
    assert(reached,string.format('native OBB recovery stalled build%d %s sign%d start%d up%.5f',id,axis,sign,angle,f.rotate(s.q,{x=0,y=0,z=1}).z))
    for _=1,240 do f.advance(s,zero,c,1/120,collide)end
    assert(f.rotate(s.q,{x=0,y=0,z=1}).z>=.9,'native OBB recovery failed neutral settling')
    local z=s.p.z
    for _=1,120 do f.advance(s,{roll=0,pitch=0,yaw=0,throttle=.7},c,1/120,collide)end
    assert(s.p.z>z+.5,'native OBB liftoff pinned')
    total=total+1;maxSeconds=math.max(maxSeconds,reached)
end end end end
print(string.format('PASS native OBB floor zero-Time/depth 36poses recovery/settle/liftoff max_seconds %.4f',maxSeconds))
