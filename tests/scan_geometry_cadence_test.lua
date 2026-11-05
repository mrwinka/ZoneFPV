-- Real overlay, target authority, camera calibration and packet writer. Only
-- UObject-shaped local fixtures and packet I/O are substituted; no game calls.
local Overlay
if arg[1]then
    local f=assert(io.open(arg[1],'r'));local source=f:read('*a');f:close()
    Overlay=assert(load(source,'@mod/Scripts/scan_overlay.lua'))()
else Overlay=dofile('mod/Scripts/scan_overlay.lua')end
Overlay.nativeBridge=nil;Overlay.view=nil
local oldOpen,oldFind,oldName=io.open,StaticFindObject,FName
local packet,writes
io.open=function(path,mode)
    assert(path:match('^geometry%-fixture/scan%-frame%-[ab]%.txt$'),path)
    if mode=='r'then return nil end
    assert(mode=='w');local buffer={}
    return {write=function(self,...)
        for i=1,select('#',...)do buffer[#buffer+1]=tostring(select(i,...))end
        return self
    end,close=function()packet=table.concat(buffer);writes=(writes or 0)+1;return true end}
end
local address=100
local function object(fields)
    address=address+1;local o=fields or {};o.address=address
    function o:IsValid()return not self.invalid end
    function o:GetAddress()return self.address end
    return o
end
local names={'jnt_head','jnt_spine_03','jnt_r_foot','jnt_l_foot','jnt_r_hand','jnt_l_hand'}
local function offsets(width)
    return {jnt_head={X=0,Y=0,Z=175},jnt_spine_03={X=0,Y=0,Z=120},
        jnt_r_foot={X=0,Y=15,Z=5},jnt_l_foot={X=0,Y=-15,Z=5},
        jnt_r_hand={X=0,Y=width or 50,Z=100},jnt_l_hand={X=0,Y=-(width or 50),Z=100}}
end
local function multiply(a,b)
    return {w=a.w*b.w-a.x*b.x-a.y*b.y-a.z*b.z,x=a.w*b.x+a.x*b.w+a.y*b.z-a.z*b.y,
        y=a.w*b.y-a.x*b.z+a.y*b.w+a.z*b.x,z=a.w*b.z+a.x*b.y-a.y*b.x+a.z*b.w}
end
local function axis(x,y,z,angle)
    local a=math.rad(angle)/2;local sine=math.sin(a)
    return {w=math.cos(a),x=x*sine,y=y*sine,z=z*sine}
end
local function cross(a,b)return {X=a.Y*b.Z-a.Z*b.Y,Y=a.Z*b.X-a.X*b.Z,Z=a.X*b.Y-a.Y*b.X}end
local function rotate(q,v)
    local u={X=q.x,Y=q.y,Z=q.z};local a=cross(u,v);local b=cross(u,a)
    return {X=v.X+2*(q.w*a.X+b.X),Y=v.Y+2*(q.w*a.Y+b.Y),Z=v.Z+2*(q.w*a.Z+b.Z)}
end
local function project(pose,p)
    local r=pose.rotation
    local q=multiply(axis(0,0,1,r.Yaw),multiply(axis(0,1,0,-r.Pitch),axis(1,0,0,-r.Roll)))
    local f,h,v=rotate(q,{X=1,Y=0,Z=0}),rotate(q,{X=0,Y=1,Z=0}),rotate(q,{X=0,Y=0,Z=1})
    local x,y,z=p.X-pose.position.X,p.Y-pose.position.Y,p.Z-pose.position.Z
    local depth=x*f.X+y*f.Y+z*f.Z;if depth<=1 then return end
    return .5+.4*(x*h.X+y*h.Y+z*h.Z)/depth,.5-.8*(x*v.X+y*v.Y+z*v.Z)/depth
end
local function near(a,b)
    assert(type(a)=='number'and math.abs(a-b)<1e-7,tostring(a)..' != '..tostring(b))
end
local function fixture()
    FName=function(value)return value end
    local f={world=object(),offsets=offsets(),counts={exists=0,locations=0,bounds=0,owner=0,actor=0}}
    f.current={position={X=0,Y=0,Z=100},rotation={Pitch=0,Yaw=0,Roll=0}};f.cached=f.current
    local component=object{FieldOfView=110};f.camera=object{CameraComponent=component}
    function f.camera:K2_GetActorLocation()return f.current.position end
    function f.camera:K2_GetActorRotation()return f.current.rotation end
    local manager=object()
    function manager:GetCameraLocation()return f.cached.position end
    function manager:GetCameraRotation()return f.cached.rotation end
    function manager:GetFOVAngle()return 110 end
    f.pc=object{PlayerCameraManager=manager}
    function f.pc:GetViewTarget()return f.camera end
    function f.pc:ProjectWorldLocationToScreen(p,out)
        local x,y=project(f.cached,p);if not x then return false end
        out.X=x*1920;out.Y=y*1080;return true
    end
    local layout=object();function layout:GetViewportSize()return {X=1920,Y=1080}end
    StaticFindObject=function(path)assert(path=='/Script/UMG.Default__WidgetLayoutLibrary');return layout end
    f.actor=object{RootComponent=object(),bHidden=false,position={X=5000,Y=0,Z=0},instance=1}
    function f.actor:GetWorld()return f.world end
    function f.actor:GetFName()return 'npc_'..self.instance end
    function f.actor:K2_GetActorLocation()f.counts.actor=f.counts.actor+1;return self.position end
    function f.actor:GetActorBounds(_,center,extent)
        f.counts.bounds=f.counts.bounds+1;local p=self.position
        center.X,center.Y,center.Z=p.X,p.Y,p.Z+90;extent.X,extent.Y,extent.Z=40,50,90
    end
    function f:newMesh()
        local mesh=object{SkinnedAsset=object()}
        function mesh:GetOwner()f.counts.owner=f.counts.owner+1;return f.actor end
        function mesh:DoesSocketExist(name)
            f.counts.exists=f.counts.exists+1;return not self.unavailable and f.offsets[name]~=nil
        end
        function mesh:GetSocketLocation(name)
            f.counts.locations=f.counts.locations+1
            local p,o=f.actor.position,f.offsets[name]
            local result=self.origin and {X=p.X,Y=p.Y,Z=p.Z}or {X=p.X+o.X,Y=p.Y+o.Y,Z=p.Z+o.Z}
            local hook=f.socketHook;if hook then f.socketHook=nil;hook()end
            return result
        end
        return mesh
    end
    f.mesh=f:newMesh();f.actor.Mesh=f.mesh;f.entry={mesh=f.mesh,type=1}
    function f:marker()
        local p=self.actor.position
        return {actor=self.actor,type=1,actorPosition={X=p.X,Y=p.Y,Z=p.Z},position={X=p.X,Y=p.Y,Z=p.Z+90},
            extent={X=40,Y=50,Z=90},entry=self.entry,world=self.world,identityAddress=self.actor:GetAddress(),identityName=self.actor:GetFName()}
    end
    function f:session()
        return {world=self.world,pc=self.pc,camera=self.camera,flight={p={x=0,y=0,z=1}},worldExperiments={markers={}}}
    end
    f.s=f:session();f.writer=Overlay.new('geometry-fixture/',{}, {},function()end)
    function f:frame(now,marker,s)
        s=s or self.s;s.worldExperiments.markers={marker or self:marker()};self.writer(now,s)
        assert(packet,'packet missing');local count=tonumber(packet:match('^4 %d+ %d+ (%d+)\n'))
        if count==0 then return nil end
        local x,y,w,h=packet:match('\n1 ([%d.]+) ([%d.]+) ([%d.]+) ([%d.]+) ')
        assert(count==1 and x,'invalid fixture packet');return {tonumber(x),tonumber(y),tonumber(w),tonumber(h)}
    end
    function f:delta(now,exists,locations,marker,s)
        local e,l=self.counts.exists,self.counts.locations;local row=self:frame(now,marker,s)
        assert(self.counts.exists-e==exists,string.format('DoesSocketExist: wanted %d, got %d',exists,self.counts.exists-e))
        assert(self.counts.locations-l==locations,string.format('GetSocketLocation: wanted %d, got %d',locations,self.counts.locations-l))
        return row
    end
    function f:expected(custom)
        local l,t,r,b=math.huge,math.huge,-math.huge,-math.huge
        for _,name in ipairs(names)do
            local p,o=self.actor.position,(custom or self.offsets)[name]
            local x,y=project(self.current,{X=p.X+o.X,Y=p.Y+o.Y,Z=p.Z+o.Z});assert(x)
            l,t,r,b=math.min(l,x),math.min(t,y),math.max(r,x),math.max(b,y)
        end
        local margin=(b-t)*.025
        l,t,r,b=math.max(0,l-margin),math.max(0,t-margin),math.min(1,r+margin),math.min(1,b+margin)
        return {(l+r)/2,(t+b)/2,r-l,b-t}
    end
    function f:exact(row,custom)
        assert(row,'current target must remain visible');local want=self:expected(custom)
        for i=1,4 do near(row[i],want[i])end
    end
    return f
end
local failures,total={},0
local function group(name,fn)
    total=total+1;packet=nil;local ok,err=xpcall(fn,debug.traceback)
    if ok then print('PASS '..name)else failures[#failures+1]=name;print('FAIL '..name..': '..err)end
end
local ok,err=xpcall(function()
    group('warm 12 socket calls, cached zero, expired fresh 12',function()
        local f=fixture();local initial=f.offsets;f:exact(f:delta(1,6,6))
        f.offsets=offsets(200)
        f:exact(f:delta(1.05,0,0),initial) -- Animation sampling is bounded, not screen projection.
        f:exact(f:delta(1.101,6,6)) -- Fresh animated shape replaces the sampled offsets after expiry.
    end)
    group('cached actor translation and current camera are exact; bounds and mesh authority stay live',function()
        local f=fixture();f:delta(1,6,6);local b,a,o=f.counts.bounds,f.counts.actor,f.counts.owner
        f.actor.position={X=5200,Y=240,Z=50};f.cached=f.current
        f.current={position={X=100,Y=-150,Z=140},rotation={Pitch=3,Yaw=4,Roll=17}}
        f:exact(f:delta(1.05,0,0));assert(f.counts.bounds>b and f.counts.actor>a and f.counts.owner>o,
            'cached offsets must not cache live bounds, actor position or mesh ownership')
    end)
    group('entry, world, name, mesh and session replacements resample immediately',function()
        for _,kind in ipairs({'entry','world','name','mesh','session','actor'})do
            local f=fixture();f:delta(1,6,6);f.offsets=offsets(200)
            if kind=='entry'then f.entry={mesh=f.mesh,type=1}
            elseif kind=='world'then f.world=object();f.s.world=f.world
            elseif kind=='name'then f.actor.instance=2
            elseif kind=='mesh'then f.mesh=f:newMesh();f.actor.Mesh=f.mesh;f.entry.mesh=f.mesh
            elseif kind=='actor'then
                local previous=f.actor;f.actor=object()
                for k,v in pairs(previous)do f.actor[k]=v end -- Same numeric address/name, different wrapper.
            else f.s=f:session()end
            f:exact(f:delta(1.05,6,6))
        end
    end)
    group('stale identity, dead, invalid root and suspended entries cannot reuse or publish',function()
        for _,kind in ipairs({'identity','dead','root','suspended'})do
            local f=fixture();f:delta(1,6,6);local stale=f:marker()
            if kind=='identity'then f.actor.instance=2
            elseif kind=='dead'then f.actor.DeadBodyComponent=object()
            elseif kind=='root'then f.actor.RootComponent.invalid=true
            else f.entry.suspended=true end
            assert(not f:delta(1.05,0,0,stale),kind..' must clear packet')
            f.actor.DeadBodyComponent=nil;f.actor.RootComponent.invalid=false;f.entry.suspended=nil
            f.offsets=offsets(200);f:exact(f:delta(1.06,6,6))
        end
    end)
    group('teleport, backwards time, exit and unknown/nonfinite keys never reuse',function()
        for _,kind in ipairs({'teleport','backwards','exit','zero','infinite','fractional','unsafe_integer'})do
            local f=fixture()
            if kind=='zero'then f.actor.address=0 elseif kind=='infinite'then f.actor.address=math.huge
            elseif kind=='fractional'then f.actor.address=1.5 elseif kind=='unsafe_integer'then f.actor.address=9007199254740994 end
            f:delta(1,6,6);local now=1.05;f.offsets=offsets(200)
            if kind=='teleport'then f.actor.position.X=f.actor.position.X+1001
            elseif kind=='backwards'then now=.99
            elseif kind=='exit'then f.writer(1.02,nil);assert(packet:match('^4 %d+ %d+ 0\n'))end
            f:exact(f:delta(now,6,6))
        end
    end)
    group('unavailable or collapsed sockets keep current collider fallback and do not cache failure',function()
        for _,kind in ipairs({'unavailable','origin'})do
            local f=fixture();f:delta(1,6,6);f.mesh[kind]=true
            local row=f:delta(1.2,kind=='unavailable'and 1 or 6,kind=='unavailable'and 0 or 6)
            assert(row,'genuine current collider fallback must remain visible')
            local want={Overlay.bounds({X=5000,Y=0,Z=90},{X=40,Y=50,Z=90},function(p)return project(f.current,p)end)}
            for i=1,4 do near(row[i],want[i])end
            f.mesh[kind]=false;f.offsets=offsets(200);f:exact(f:delta(1.21,6,6))
        end
    end)
    group('native socket reentry cannot commit retired outer sample over current session',function()
        local f=fixture();local inner=f:session();local wide=offsets(200);local normal=f.offsets
        f.socketHook=function()
            f.offsets=wide;f:frame(1.001,nil,inner);f.offsets=normal
        end
        f:frame(1);f.s=inner
        -- The nested session owns the last published row and its sampled pose.
        f:exact(f:delta(1.02,0,0),wide)
    end)
    group('authority lost during socket read cannot publish or retain that sample',function()
        local f=fixture();f.socketHook=function()f.actor.DeadBodyComponent=object()end
        assert(not f:frame(1),'native-boundary dead actor must not publish')
        f.actor.DeadBodyComponent=nil;f.offsets=offsets(200);f:exact(f:delta(1.02,6,6))
    end)
    group('unavailable current collider cannot authorize cached skeletal shape',function()
        local f=fixture();f:delta(1,6,6);local genuine=f.actor.GetActorBounds
        function f.actor:GetActorBounds(_,center,extent)
            center.X,center.Y,center.Z=0,0,0;extent.X,extent.Y,extent.Z=0,0,0
        end
        f.mesh.origin=true
        assert(not f:delta(1.02,6,6),'invalid live collider plus collapsed pose must clear cached brackets')
        f.actor.GetActorBounds=genuine;f.mesh.origin=false;f.offsets=offsets(200)
        f:exact(f:delta(1.03,6,6))
    end)
    group('metadata native boundary rejects dead samples, preserves successor and resamples rebound mesh',function()
        local bridgeOK,bridgeErr=xpcall(function()
            for _,kind in ipairs({'dead','reentry','mesh'})do
                local f=fixture();local nested=false;local inner=f:session();local wide=offsets(200);local normal=f.offsets
                Overlay.nativeBridge={new=function()return {metadata=function()
                    if not nested then
                        nested=true
                        if kind=='dead'then f.actor.DeadBodyComponent=object()
                        elseif kind=='mesh'then
                            f.mesh=f:newMesh();f.actor.Mesh=f.mesh;f.entry.mesh=f.mesh;f.offsets=wide
                        else f.offsets=wide;f:frame(1.001,nil,inner);f.offsets=normal end
                    end
                    return {}
                end}end}
                local row=f:frame(1)
                if kind=='dead'then
                    assert(not row,'metadata-boundary dead actor must not publish')
                    f.actor.DeadBodyComponent=nil;f.offsets=wide;f:exact(f:delta(1.02,6,6))
                elseif kind=='mesh'then f:exact(f:delta(1.02,6,6))
                else f.s=inner;f:exact(f:delta(1.02,0,0),wide)end
                Overlay.nativeBridge=nil
            end
        end,debug.traceback)
        Overlay.nativeBridge=nil;assert(bridgeOK,bridgeErr)
    end)
end,debug.traceback)
io.open,StaticFindObject,FName=oldOpen,oldFind,oldName
assert(ok,err);assert(#failures==0,string.format('%d/%d geometry cadence groups failed: %s',#failures,total,table.concat(failures,', ')))
print(string.format('PASS all %d actual-overlay geometry cadence groups; target calls/writes=0',total))
