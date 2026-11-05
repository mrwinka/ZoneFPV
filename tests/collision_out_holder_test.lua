-- Model the reviewed UE4SS registry retaining every supplied out table. The
-- production collision module is exercised unchanged through its public API.
local collision=dofile(arg[1]or'mod/Scripts/drone_collision.lua')
local selector=arg[2]or'all'
local start,finish={X=0,Y=0,Z=0},{X=1000,Y=0,Z=0}
local q={w=1,x=0,y=0,z=0}
local shape={radius=.3,half={x=.2,y=.15,z=.1},center={x=0,y=0,z=0}}
local function count(t)local n=0;for _ in pairs(t)do n=n+1 end;return n end
local function fixture(profile)
    local f={registry={},sphere={},box={},calls={},serial=0,version=1,miss=false,fail=false}
    local s={world={},pc={},pawn={},camera={},traceProfile=profile~=false and'PlayerCustom'or false}
    f.s=s
    local sys={};f.system=sys;s.assemblyQualifiedSystem=sys
    local function query(kind,context,a,b,size,orientation,filter,complex,ignore,debug,out,ignoreSelf,color,hitColor,drawTime)
        assert(context==s.pawn and ignore==s.traceIgnore and ignore[1]==s.pawn and ignore[2]==s.camera)
        assert(debug==0 and ignoreSelf==true and drawTime==0 and color.A==0 and hitColor.A==0)
        assert(filter==(kind:find('profile',1,true)and'PlayerCustom'or 0))
        assert(getmetatable(out)==nil and next(out)==nil,'each native call must receive an empty plain out holder')
        local lane=kind:find('sphere',1,true)and'sphere'or'box'
        f[lane][out]=true;f.registry[#f.registry+1]=out
        f.calls[#f.calls+1]={kind=kind,complex=complex,size=size,orientation=orientation,a=a,b=b,out=out}
        f.serial=f.serial+1
        local slot=(f.serial-1)%((s.traceProfile and 4)or 2)+1
        if f.nest and not f.nested then
            f.nest=false;f.nested=true
            local yes,h=collision.trace(sys,s,start,finish,12)
            assert(yes and h.nested==true,'nested query must return its own nearest hit')
            f.inner=h;f.nested=false
        end
        if f.fail then f.fail=false;out.Time=.01;out.failurePayload=true;error('modeled native binding error')end
        if f.miss then out.missPayload=true;return false end
        local times={.8,.1,.4,.6};local time=times[slot]
        if f.nested then time=.01 end
        if not f.noTime then out.Time=time end
        out.bBlockingHit=true;out.bStartPenetrating=false;out.PenetrationDepth=0
        -- A conservative table-filling fake reuses nested values if present.
        -- Clearing the holder must make these new vectors on each native call.
        out.Location=out.Location or{};out.Location.X=time*1000;out.Location.Y=0;out.Location.Z=f.version
        out.Normal=out.Normal or{};out.Normal.X=-1;out.Normal.Y=0;out.Normal.Z=0
        out.ImpactPoint=out.ImpactPoint or{};out.ImpactPoint.X=time*1000-12;out.ImpactPoint.Y=0;out.ImpactPoint.Z=f.version
        out.version=f.version;out.nested=f.nested==true
        return true
    end
    function sys:SphereTraceSingle(context,a,b,r,filter,complex,ignore,debug,out,selfIgnore,c,h,d)
        return query('sphere-channel',context,a,b,r,nil,filter,complex,ignore,debug,out,selfIgnore,c,h,d)
    end
    function sys:SphereTraceSingleByProfile(context,a,b,r,filter,complex,ignore,debug,out,selfIgnore,c,h,d)
        return query('sphere-profile',context,a,b,r,nil,filter,complex,ignore,debug,out,selfIgnore,c,h,d)
    end
    function sys:BoxTraceSingle(context,a,b,half,orientation,filter,complex,ignore,debug,out,selfIgnore,c,h,d)
        assert(half.X>=shape.half.x*100 and half.Y>=shape.half.y*100 and half.Z>=shape.half.z*100)
        return query('box-channel',context,a,b,half,orientation,filter,complex,ignore,debug,out,selfIgnore,c,h,d)
    end
    function sys:BoxTraceSingleByProfile(context,a,b,half,orientation,filter,complex,ignore,debug,out,selfIgnore,c,h,d)
        return query('box-profile',context,a,b,half,orientation,filter,complex,ignore,debug,out,selfIgnore,c,h,d)
    end
    function f:sphereTrace()return collision.trace(sys,s,start,finish,12)end
    function f:boxTrace()return collision.traceAssembly(sys,s,start,finish,q,q,shape)end
    return f
end
local total=0
local function test(name,fn)
    if selector=='all'or selector==name then fn();total=total+1;print('PASS '..name)end
end

test('retained-registry-payload-is-bounded-to-eight-holders-per-session',function()
    local f=fixture();local weakHits=setmetatable({},{__mode='v'})
    for i=1,800 do
        f.version=i
        local yes,a=f:sphereTrace();assert(yes and a.Time==.1)
        local box,b=f:boxTrace();assert(box and b.Time==.1 and b.AssemblyQ==q and b.AssemblyRadius==shape.radius)
        weakHits[#weakHits+1]=a;weakHits[#weakHits+1]=b
    end
    assert(#f.registry==6400,'all four channel/profile/simple/complex queries remain active for both lanes')
    assert(count(f.sphere)==4 and count(f.box)==4,
        'Repeated real collision queries must retain only four Sphere and four Box out-holder payloads, not a new table per call')
    collectgarbage('collect')
    assert(next(weakHits)==nil,'public best-hit copies must not be retained by the modeled native registry')
    for _,call in ipairs(f.calls)do
        assert(call.a==start and call.b==finish or call.kind:find('box',1,true),'sphere query path must stay exact')
    end
    print('MEASURED model: native refs='..#f.registry..' unique output payload holders='..(count(f.sphere)+count(f.box))..'; registry integer refs still grow, not an FPS result')
end)

test('nearest-hit-and-nested-vectors-remain-stable-across-reuse',function()
    local f=fixture();local yes,first=f:sphereTrace();assert(yes and first.Time==.1)
    local firstLocation,firstPoint=first.Location,first.ImpactPoint
    for _,out in ipairs(f.registry)do assert(first~=out,'returned hit must be detached from pooled carrier')end
    f.version=2;local _,second=f:sphereTrace()
    assert(first~=second and first.version==1 and first.Location==firstLocation and firstLocation.Z==1 and firstPoint.Z==1)
    assert(second.version==2 and second.Location~=firstLocation and second.ImpactPoint~=firstPoint)
    local _,box=f:boxTrace();assert(box.Time==.1 and box.AssemblyQ==q)
    for _,out in ipairs(f.registry)do assert(out.AssemblyQ==nil and out.AssemblyRadius==nil,'caller metadata must not pollute native holders')end
    f.miss=true;assert(not f:sphereTrace());assert(not f:boxTrace())
    f.miss=false;f.noTime=true
    local found,geometric=f:sphereTrace();assert(found and geometric.Time==nil and geometric.Location.X==100)
    assert(first.Time==.1 and first.version==1 and first.Location.Z==1,'misses and partial writes cannot alter a previous successful return')
end)

test('native-error-releases-primary-lane-and-reentrant-call-cannot-alias-it',function()
    local f=fixture();f.fail=true
    local ok,why=pcall(function()f:sphereTrace()end)
    assert(not ok and tostring(why):find('modeled native binding error',1,true))
    f.serial=0
    for _=1,20 do local yes,h=f:sphereTrace();assert(yes and h.Time==.1)end
    assert(count(f.sphere)==4,'a binding error must not strand the lane in fresh-table fallback')
    local nested=fixture();nested.nest=true
    local yes,outer=nested:sphereTrace()
    assert(yes and not outer.nested and outer.Time==.1 and nested.inner.Time==.01)
    assert(count(nested.sphere)==8,'one reentrant four-query set needs its own temporary four holders')
    local inner=nested.inner;local oldPoint=inner.Location
    nested.version=3;local _,nextHit=nested:sphereTrace()
    assert(nextHit.version==3 and inner.Location==oldPoint and oldPoint.Z==1)
    assert(count(nested.sphere)==8,'ordinary post-reentry calls must return to the original primary pool')
end)

test('enlarged-clearance-rotation-and-new-session-keep-existing-query-contract',function()
    local f=fixture();f.miss=true
    collision.beginFrame(f.s,12)
    assert(not f:sphereTrace()and #f.calls==4,'one enlarged clear set must keep the existing same-frame proof')
    assert(f.calls[1].size>12)
    local nextStart,nextEnd={X=1000,Y=0,Z=0},{X=1010,Y=0,Z=0}
    assert(not collision.trace(f.system,f.s,nextStart,nextEnd,12)and #f.calls==4,'same-frame empty proof remains unchanged')
    collision.beginFrame(f.s,12)
    assert(not collision.trace(f.system,f.s,nextStart,nextEnd,12)and #f.calls==8,'new callback must issue fresh native queries')
    assert(collision.rotationClear(f.system,f.s,start,shape)and #f.calls==12)
    assert(count(f.sphere)==4)
    local other=fixture(false);local yes,h=other:sphereTrace();assert(yes and h.Time==.1 and #other.calls==2)
    assert(count(other.sphere)==2)
    for holder in pairs(other.sphere)do assert(not f.sphere[holder],'new session must not adopt old holder ownership')end
end)

test('teleports-release-reflected-payload-across-flights-and-errors',function()
    local holders, nested = {}, false
    local actor = {}
    function actor:K2_SetActorLocation(position,sweep,out,teleport)
        assert(position==start and not sweep and teleport and next(out)==nil)
        holders[out]=true
        out.HitActor=self
        if not nested then
            nested=true
            assert(collision.teleport(self,position)==false)
            assert(out.HitActor==self)
            nested=false
        end
        if self.fail then error('rejected movement') end
        return false
    end
    for flight=1,50 do assert(collision.teleport(actor,start)==false) end
    nested=true
    actor.fail=true
    assert(not pcall(collision.teleport,actor,start))
    actor.fail=false
    nested=false
    assert(collision.teleport(actor,start)==false and count(holders)==2)
    for out in pairs(holders) do assert(next(out)==nil) end
end)

assert(total>0,'unknown collision holder selector')
print('PASS '..total..' collision out-holder groups; no game/UE4SS binary or FPS claim')
