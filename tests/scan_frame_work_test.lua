-- Real writer/projector with an independent quaternion lens and native-call
-- counters. Optional source arguments qualify the exact installed baseline.
local function loadModule(path,canonical)
    local f=assert(io.open(path,'r'));local text=f:read('*a');f:close()
    return assert(load(text,'@mod/Scripts/'..canonical))()
end
local Overlay=loadModule(arg[1]or'mod/Scripts/scan_overlay.lua','scan_overlay.lua')
local Projection=loadModule(arg[2]or'mod/Scripts/scan_projection.lua','scan_projection.lua')
Overlay.projection=Projection
Overlay.view=nil
local count=0
local function test(name,fn)
    if not arg[3]or arg[3]=='all'or arg[3]==name then fn();count=count+1;print('PASS '..name)end
end
local function near(a,b)assert(type(a)=='number'and math.abs(a-b)<1e-7,tostring(a)..' != '..tostring(b))end
local id=100
local function object(t)
    id=id+1;t=t or {};t.address=id
    function t:IsValid()return not self.invalid end
    function t:GetAddress()return self.address end
    function t:HasAnyFlags()return false end
    return t
end
local function multiply(a,b)
    return {w=a.w*b.w-a.x*b.x-a.y*b.y-a.z*b.z,x=a.w*b.x+a.x*b.w+a.y*b.z-a.z*b.y,
        y=a.w*b.y-a.x*b.z+a.y*b.w+a.z*b.x,z=a.w*b.z+a.x*b.y-a.y*b.x+a.z*b.w}
end
local function axis(x,y,z,degrees)
    local t=math.rad(degrees)/2;local s=math.sin(t)
    return {w=math.cos(t),x=x*s,y=y*s,z=z*s}
end
local function cross(a,b)return {X=a.Y*b.Z-a.Z*b.Y,Y=a.Z*b.X-a.X*b.Z,Z=a.X*b.Y-a.Y*b.X}end
local function rotate(q,v)
    local u={X=q.x,Y=q.y,Z=q.z};local a=cross(u,v);local b=cross(u,a)
    return {X=v.X+2*(q.w*a.X+b.X),Y=v.Y+2*(q.w*a.Y+b.Y),Z=v.Z+2*(q.w*a.Z+b.Z)}
end
local function oracle(pose,lens,p)
    local r=pose.rotation
    local q=multiply(axis(0,0,1,r.Yaw),multiply(axis(0,1,0,-r.Pitch),axis(1,0,0,-r.Roll)))
    local f,h,v=rotate(q,{X=1,Y=0,Z=0}),rotate(q,{X=0,Y=1,Z=0}),rotate(q,{X=0,Y=0,Z=1})
    local x,y,z=p.X-pose.position.X,p.Y-pose.position.Y,p.Z-pose.position.Z
    local d=x*f.X+y*f.Y+z*f.Z;if d<=1 then return end
    local a,b=(x*h.X+y*h.Y+z*h.Z)/d,(x*v.X+y*v.Y+z*v.Z)/d
    return lens.x+lens.rx*a+lens.ux*b,lens.y+lens.ry*a+lens.uy*b
end
local function fixture()
    local f={calls=0,now=0,width=1920,height=1080,cache={},owned=true,
        lens={x=.47,y=.52,rx=.4,ry=.01,ux=-.015,uy=-.8}}
    f.current={position={X=0,Y=0,Z=100},rotation={Pitch=0,Yaw=0,Roll=0}};f.cached=f.current
    f.world=object();f.component=object{FieldOfView=110,AspectRatio=16/9,ProjectionMode=0,bConstrainAspectRatio=false}
    f.camera=object{CameraComponent=f.component}
    function f.camera:K2_GetActorLocation()return f.current.position end
    function f.camera:K2_GetActorRotation()return f.current.rotation end
    f.manager=object{fov=110}
    function f.manager:GetCameraLocation()return f.cached.position end
    function f.manager:GetCameraRotation()return f.cached.rotation end
    function f.manager:GetFOVAngle()return self.fov end
    f.pc=object{PlayerCameraManager=f.manager}
    function f.pc:GetViewTarget()return f.camera end
    f.native=function(p)
        f.calls=f.calls+1
        if f.nativeHook then f.nativeHook()end
        return oracle(f.cached,f.lens,p)
    end
    function f.pc:ProjectWorldLocationToScreen(p,out)
        local x,y=f.native(p);if not x then return false end
        out.X=x*f.width;out.Y=y*f.height;return true
    end
    f.s={world=f.world,pc=f.pc,camera=f.camera,flight={p={x=0,y=0,z=1}},worldExperiments={markers={}}}
    function f:project()
        local make=Projection.cached or Projection.new
        return make(self.s,self.native,self.cache,self.now,self.width,self.height,function()return self.owned end)
    end
    return f
end
test('moving lens cost',function()
    local f=fixture();local p={X=8000,Y=250,Z=1600}
    for i=1,180 do
        f.now=i/60;f.cached=f.current
        f.current={position={X=50*math.sin(f.now),Y=200*math.cos(f.now),Z=100+70*math.sin(f.now*.4)},
            rotation={Pitch=8*math.sin(f.now),Yaw=18*math.sin(f.now*.8),Roll=45*math.sin(f.now*.6)}}
        local project,reason,owned=f:project();assert(project,reason)
        local x,y=project(p);local a,b=oracle(f.current,f.lens,p);near(x,a);near(y,b)
        if owned then assert(owned())end
    end
    assert(f.calls<=65,'redundant lens calibration exceeds65 native calls/3s: '..f.calls)
    assert(f.calls>=50,'periodic real native refresh remains enabled')
    print('native_projection_calls='..f.calls..' baseline=900 frames=180')
end)
test('lens invalidation',function()
    local f=fixture();local function fresh(change)
        f.now=f.now+.01;local before=f.calls;change();local p,r=f:project();assert(p,r)
        assert(f.calls-before==5,'changed lens/owner must calibrate immediately')
    end
    assert(f:project());fresh(function()f.width=3440 end)
    fresh(function()f.component.AspectRatio=2.1 end)
    fresh(function()f.component.bConstrainAspectRatio=true end)
    fresh(function()f.component=object{FieldOfView=110};f.camera.CameraComponent=f.component end)
    fresh(function()f.world=object();f.s.world=f.world end)
    fresh(function()f.manager=object{GetCameraLocation=f.manager.GetCameraLocation,GetCameraRotation=f.manager.GetCameraRotation,
        GetFOVAngle=function()return 110 end};f.pc.PlayerCameraManager=f.manager end)
    f.component.FieldOfView=125;local before=f.calls
    assert(not f:project()and f.calls==before,'FOV transition denies cached lens')
    f.manager.GetFOVAngle=function()return 125 end;assert(f:project()and f.calls==before+5)
    f.pc.GetViewTarget=function()return object()end;assert(not f:project(),'foreign view target invalidates cached authority')
    f.pc.GetViewTarget=function()return f.camera end;assert(f:project())
    f.owned=false;before=f.calls;assert(not f:project()and before==f.calls,'revoked frame does no calibration')
    f.owned=true;f.now=-1;assert(f:project()and f.calls==before+5,'clock rewind refreshes')
    f.now=1;f.nativeHook=function()f.camera.invalid=true end
    assert(not f:project(),'mid-call camera retirement rejects the calibrated lens')
end)
local oldOpen,oldFind,oldName=io.open,StaticFindObject,FName
local packet,writes
io.open=function(path,mode)
    assert(path:match('^scan%-work/scan%-frame%-[ab]%.txt$'))
    if mode=='r'then return nil end
    local parts={};return {write=function(self,...)
        for i=1,select('#',...)do parts[#parts+1]=tostring(select(i,...))end;return self
    end,close=function()packet=table.concat(parts);writes=writes+1;return true end}
end
FName=function(name)return {GetComparisonIndex=function()return name=='Varta'and 12 or 100 end}end
local function writerFixture(n)
    local f=fixture();f.actors={};writes=0;packet=nil
    local layout=object{GetViewportSize=function()return {X=f.width,Y=f.height}end}
    StaticFindObject=function()return layout end
    for i=1,n do
        local a=object{position={X=-5000,Y=i*20,Z=100},instance=1,RootComponent=object(),worldCalls=0,locationCalls=0}
        function a:IsActorBeingDestroyed()return false end
        function a:GetWorld()self.worldCalls=self.worldCalls+1;if self.hook then self.hook(self)end;return self.foreignWorld or f.world end
        function a:GetFName()return 'actor'..self.instance end
        function a:K2_GetActorLocation()self.locationCalls=self.locationCalls+1;return self.position end
        function a:GetActorBounds(_,c,e)
            c.X,c.Y,c.Z=self.position.X,self.position.Y,self.position.Z;e.X,e.Y,e.Z=40,50,90
        end
        a.Mesh=object{SkinnedAsset=object(),GetOwner=function()return a end}
        local p=a.position
        f.s.worldExperiments.markers[i]={actor=a,type=2,actorPosition={X=p.X,Y=p.Y,Z=p.Z},position={X=p.X,Y=p.Y,Z=p.Z},
            extent={X=40,Y=50,Z=90},world=f.world,identityAddress=a.address,identityName=a:GetFName(),entry={mesh=a.Mesh,type=2}}
        f.actors[i]=a
    end
    Overlay.nativeBridge=nil
    f.writer,f.abandon=Overlay.new('scan-work/',{}, {},function()end)
    function f:frame()self.now=self.now+.02;self.writer(self.now,self.s);return packet and tonumber(packet:match('^4 %d+ %d+ (%d+)\n'))end
    return f
end
local ok,err=xpcall(function()
    test('offscreen work and teleport',function()
        local f=writerFixture(64)
        for i=1,5 do assert(f:frame()==0)end
        local worlds,locations=0,0
        for _,a in ipairs(f.actors)do worlds=worlds+a.worldCalls;locations=locations+a.locationCalls end
        assert(worlds==0,'offscreen candidates repeat full native world/mesh checks: '..worlds)
        assert(locations==320,'coarse culling must read live transforms, never cached actor positions')
        f.actors[64].position={X=6000,Y=0,Z=100};assert(f:frame()==1,'offscreen-to-view teleport must appear in this frame')
        f.actors[64].position.X=-5000;assert(f:frame()==0,'current transform immediately clears offscreen target')
    end)
    test('publication authority',function()
        local f=writerFixture(1);local a=f.actors[1];a.position={X=5000,Y=0,Z=100}
        local id=FName('Varta'):GetComparisonIndex()
        Overlay.nativeBridge={new=function()return {metadata=function()
            if f.metadataHook then f.metadataHook()end
            return {[a.address]={relation=3,names={id}}}
        end}end}
        assert(f:frame()==1 and packet:match(' 3 12\n'),'faction and relation survive optimized frame')
        f.metadataHook=function()a.instance=2 end
        f.now=f.now+.2;assert(f:frame()==0,'metadata getter cannot revive reused actor identity before publication')
        a.instance=1;f.s.worldExperiments.markers[1].entry.mesh.invalid=true
        assert(f:frame()==0,'invalid mesh never inherits a marker')
        f=writerFixture(1);a=f.actors[1];a.position={X=5000,Y=0,Z=100}
        Overlay.nativeBridge={new=function()return {metadata=function()
            f.camera.CameraComponent=object{FieldOfView=110};return {}
        end}end}
        assert(f:frame()==0,'late component replacement invalidates the whole projected frame')
    end)
    test('mid-getter cancellation',function()
        local f=writerFixture(1);local a=f.actors[1];a.position={X=5000,Y=0,Z=100};assert(f:frame()==1)
        local before=writes;a.hook=function()a.hook=nil;f.abandon()end
        f:frame();assert(writes==before,'abandoned publication continues after a native getter')
        a.hook=function()a.hook=nil;f.writer(f.now+.001,nil)end
        f:frame();assert(packet:match('^4 %d+ %d+ 0\n'),'old frame overwrites reentrant exit publication')
        a.hook=nil;assert(f:frame()==1,'a later valid fresh frame can publish normally')
        f=writerFixture(2);local second=f.actors[2]
        f.actors[1].K2_GetActorLocation=function(self)f.abandon();return self.position end
        f:frame();assert(second.locationCalls==0,'cancelled coarse cull continues reading the next old actor')
    end)
end,debug.traceback)
io.open,StaticFindObject,FName=oldOpen,oldFind,oldName
assert(ok,err)
print('PASS '..count..' scanner frame-work groups')
