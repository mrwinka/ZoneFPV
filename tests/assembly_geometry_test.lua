package.path='mod/Scripts/?.lua;'..package.path
local f=require('flight');local a=require('aircraft_physics');local collision=require('drone_collision')
local profiles=require('aircraft_profiles');local base=require('config')
local n=0
local function test(name,fn)fn();n=n+1;print('PASS '..name)end
local function close(x,y,e)assert(math.abs(x-y)<(e or 1e-8),x..' != '..y)end
local identity={w=1,x=0,y=0,z=0}
local function shape(id,changes)
    local p=profiles.preset(id);for k,v in pairs(changes or{})do p[k]=v end
    local c=setmetatable({},{__index=base});assert(profiles.apply(p,c));local s=f.new({x=0,y=0,z=0},0)
    return a.collisionEnvelope(s,c),s,c
end
local function rotation(rot)
    return f.mul(f.mul(f.axis(0,0,1,math.rad(rot.Yaw)),f.axis(0,1,0,-math.rad(rot.Pitch))),f.axis(1,0,0,-math.rad(rot.Roll)))
end
local function extents(half,rot)
    local q=rotation(rot);local extent={x=0,y=0,z=0}
    for _,v in ipairs({{x=half.X/100,y=0,z=0},{x=0,y=half.Y/100,z=0},{x=0,y=0,z=half.Z/100}})do
        local r=f.rotate(q,v);for _,axis in ipairs({'x','y','z'})do extent[axis]=extent[axis]+math.abs(r[axis])end
    end
    return extent
end
-- Infinite thin wall at x=0, with an actual rectangular opening. The native
-- contract sweeps the entire oriented box, not its centre/rays/endpoints.
local function aperture(body,orientation,width,height,direction)
    direction=direction or'x';local tangent=direction=='x'and'y'or'x'
    local session={pawn={},camera={},traceProfile=false};local calls=0
    local function query(_,world,start,finish,half,rot,channel,complex,ignore,draw,hit,self)
        calls=calls+1;assert(world==session.pawn and channel==0 and draw==0 and self)
        assert(ignore[1]==session.pawn and ignore[2]==session.camera)
        local e=extents(half,rot)
        if e[tangent]*2<=width and e.z*2<=height then return false end
        local k=direction=='x'and'X'or'Y';local t=(-e[direction]*100-start[k])/(finish[k]-start[k])
        if t<0 or t>1 then return false end
        hit.Time=t;hit.PenetrationDepth=0;hit.bStartPenetrating=false
        hit.Location={X=start.X+(finish.X-start.X)*t,Y=start.Y+(finish.Y-start.Y)*t,Z=start.Z+(finish.Z-start.Z)*t}
        hit.Normal={X=direction=='x'and -1 or 0,Y=direction=='y'and -1 or 0,Z=0}
        return true
    end
    local system={BoxTraceSingle=query}
    session.assemblyQualifiedSystem=system -- geometry oracle; reflection tested separately below
    local start=direction=='x'and{X=-100,Y=0,Z=0}or{X=0,Y=-100,Z=0}
    local finish=direction=='x'and{X=100,Y=0,Z=0}or{X=0,Y=100,Z=0}
    local yes,hit=collision.traceAssembly(system,session,start,finish,orientation,orientation,body)
    assert(calls==2,'one simple+complex box set, no native scans')
    return yes,hit
end
test('3in and 7in have different actual swept window clearance',function()
    local small=shape(1);local medium=shape(2);local large=shape(3)
    close(small.half.y*2,.1962);close(medium.half.y*2,.307);close(large.half.y*2,.4278)
    assert(not aperture(small,identity,.25,.20));assert(aperture(medium,identity,.25,.20));assert(aperture(large,identity,.25,.20))
    assert(not aperture(medium,identity,.35,.20));assert(aperture(large,identity,.35,.20))
end)
test('custom body XYZ changes the swept geometry on all three axes',function()
    local normal=shape(1)
    local wide=shape(1,{['physics.bodySizeM.y']=.5})
    assert(not aperture(normal,identity,.3,.3));assert(aperture(wide,identity,.3,.3))
    local long=shape(1,{['physics.bodySizeM.x']=.6})
    assert(not aperture(normal,identity,.3,.3,'y'));assert(aperture(long,identity,.3,.3,'y'))
    local tall=shape(1,{['physics.bodySizeM.z']=.4})
    assert(aperture(tall,identity,.3,.3));assert(not aperture(normal,identity,.3,.3))
end)
test('orientation changes clearance instead of using a bounding ball',function()
    local long=shape(1,{['physics.bodySizeM.x']=.6,['physics.bodySizeM.y']=.1})
    assert(not aperture(long,identity,.3,.3))
    assert(aperture(long,f.axis(0,0,1,math.pi/2),.3,.3))
    local tall=shape(1,{['physics.bodySizeM.z']=.4})
    assert(aperture(tall,identity,.5,.3));assert(not aperture(tall,f.axis(1,0,0,math.pi/2),.5,.3))
end)
test('lower camera mount stays inside each physical assembly through rotations',function()
    for id=1,3 do for _,angle in ipairs({0,.7,math.pi/2,math.pi})do
        local hull,s,c=shape(id);s.q=f.axis(0,1,0,angle)
        local camera=f.camera_position(s,true,c.radius)
        local localPoint=f.rotate({w=s.q.w,x=-s.q.x,y=-s.q.y,z=-s.q.z},camera)
        assert(math.abs(localPoint.x-hull.center.x)<=hull.half.x and math.abs(localPoint.y-hull.center.y)<=hull.half.y and math.abs(localPoint.z-hull.center.z)<=hull.half.z,'lower camera outside physical collider')
    end end
end)
test('rotational sweep bounds every intermediate corner and off-centre COM path',function()
    local hull=shape(2,{['physics.cameraPosition.x']=.4,['physics.cameraMassKg']=.2})
    for _,axis in ipairs({{x=1,y=0,z=0},{x=0,y=1,z=0},{x=.5773502691896258,y=.5773502691896258,z=.5773502691896258}})do
        local q=f.axis(axis.x,axis.y,axis.z,2.2)
        local start,finish,half,rot=collision.assemblySweep({X=0,Y=0,Z=0},{X=700,Y=100,Z=-50},identity,q,hull)
        local mid=rotation(rot);local inv={w=mid.w,x=-mid.x,y=-mid.y,z=-mid.z}
        for j=0,100 do
            local t=j/100;local qt=f.axis(axis.x,axis.y,axis.z,2.2*t)
            local center={x=(start.X+(finish.X-start.X)*t)/100,y=(start.Y+(finish.Y-start.Y)*t)/100,z=(start.Z+(finish.Z-start.Z)*t)/100}
            for _,x in ipairs({-hull.half.x,hull.half.x})do for _,y in ipairs({-hull.half.y,hull.half.y})do for _,z in ipairs({-hull.half.z,hull.half.z})do
                local point=f.rotate(qt,{x=hull.center.x+x,y=hull.center.y+y,z=hull.center.z+z})
                local localPoint=f.rotate(inv,{x=7*t+point.x-center.x,y=t+point.y-center.y,z=-.5*t+point.z-center.z})
                assert(math.abs(localPoint.x)<=half.X/100+1e-9 and math.abs(localPoint.y)<=half.Y/100+1e-9 and math.abs(localPoint.z)<=half.Z/100+1e-9,'angular corner escaped CCD envelope')
            end end end
        end
    end
end)
test('nearest native wall remains authoritative and native centre maps back to COM',function()
    local hull=shape(2);local session={pawn={},camera={},traceProfile='Player'};local calls=0
    local function query(_,world,start,finish,half,rot,filter,complex,ignore,draw,hit)
        calls=calls+1;local time=calls==4 and .1 or .8
        hit.Time=time;hit.Location={X=start.X+(finish.X-start.X)*time,Y=start.Y+(finish.Y-start.Y)*time,Z=start.Z+(finish.Z-start.Z)*time}
        hit.Normal={X=-1,Y=0,Z=0};return true
    end
    local system={BoxTraceSingle=query,BoxTraceSingleByProfile=query};session.assemblyQualifiedSystem=system
    local yes,hit=collision.traceAssembly(system,session,{X=0,Y=0,Z=0},{X=10000,Y=0,Z=0},identity,identity,hull)
    assert(yes and calls==4);close(hit.Time,.1);close(hit.Location.X,1000);close(hit.Location.Y,0);close(hit.Location.Z,0)
    assert(hit.AssemblyQ.w==1 and hit.AssemblyRadius==hull.radius)
end)
test('same-frame empty sphere proof is safe for all assembly orientations and retires next callback',function()
    local hull=shape(3);local session={pawn={},camera={},traceProfile=false};local calls=0
    local system={SphereTraceSingle=function()calls=calls+1;return false end,BoxTraceSingle=function()error('empty enclosing space requires no exact box query')end}
    session.assemblyQualifiedSystem=system
    collision.beginFrame(session,24)
    for i=1,24 do assert(not collision.traceAssembly(system,session,{X=i-1,Y=0,Z=0},{X=i,Y=0,Z=0},identity,f.axis(0,1,0,i/24),hull))end
    assert(calls==2);collision.beginFrame(session,24)
    assert(not collision.traceAssembly(system,session,{X=24,Y=0,Z=0},{X=25,Y=0,Z=0},identity,identity,hull));assert(calls==4)
end)
test('fixed-step collision receives distinct old orientation and long-tail rotation fails closed near geometry',function()
    local s=f.new({x=0,y=0,z=100},0);local c=setmetatable({aircraftPhysics={enabled=true}},{__index=base})
    local observed=0
    f.advance(s,{roll=1,pitch=0,yaw=0,throttle=.4},c,.5,function(body,old)
        assert(old.q and old.q~=body.q);observed=observed+1
    end,function(body,old)
        assert(old.q~=body.q);return false
    end)
    assert(observed==24);assert(s.aircraftPhysics.previousRate.x==s.omega.x)
end)
test('public box wrapper metadata is qualified and mismatches reject before native calls',function()
    local fields={{'WorldContextObject','ObjectProperty'},{'Start','StructProperty','Vector'},{'End','StructProperty','Vector'},
        {'HalfSize','StructProperty','Vector'},{'Orientation','StructProperty','Rotator'},{'TraceChannel','ByteProperty'},
        {'bTraceComplex','BoolProperty'},{'ActorsToIgnore','ArrayProperty'},{'DrawDebugType','ByteProperty'},
        {'OutHit','StructProperty','HitResult'},{'bIgnoreSelf','BoolProperty'},{'TraceColor','StructProperty','LinearColor'},
        {'TraceHitColor','StructProperty','LinearColor'},{'DrawTime','FloatProperty'},{'ReturnValue','BoolProperty'}}
    local function fname(text)return{ToString=function()return text end}end
    local calls=0
    local function method(profile,bad)
        return setmetatable({ForEachProperty=function(_,callback)
            for i,row in ipairs(fields)do
                local name,kind,struct=row[1],row[2],row[3]
                if profile and i==6 then name='ProfileName';kind='NameProperty'end
                if bad=='reorder'and i==4 then name='Orientation'end
                if bad=='outhit'and i==10 then struct='Vector'end
                if bad=='return'and i==15 then kind='FloatProperty'end
                if not(bad=='missing'and i==10)then callback({GetFName=function()return fname(name)end,
                    GetClass=function()return{GetFName=function()return fname(kind)end}end,
                    GetStruct=function()return{GetFName=function()return fname(struct)end}end,
                    GetInner=function()return{GetClass=function()return{GetFName=function()return fname(bad=='inner'and'StructProperty'or'ObjectProperty')end}end}end})end
            end
        end},{__call=function()calls=calls+1;return false end})
    end
    assert(collision.qualifyAssembly({BoxTraceSingle=method(),BoxTraceSingleByProfile=method(true)}))
    for _,bad in ipairs({'reorder','outhit','return','missing','inner'})do
        local system={BoxTraceSingle=method(false,bad),BoxTraceSingleByProfile=method(true)}
        assert(not collision.qualifyAssembly(system))
        local ok=pcall(collision.traceAssembly,system,{pawn={},camera={},traceProfile=false},{X=0,Y=0,Z=0},{X=10,Y=0,Z=0},identity,identity,shape(1))
        assert(not ok and calls==0,'unknown wrapper must fail before any native query')
    end
end)
print('PASS '..n..' assembly geometry groups')
