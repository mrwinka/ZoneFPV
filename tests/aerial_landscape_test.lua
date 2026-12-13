local world={IsValid=function()return true end,HasAnyFlags=function()return false end,GetAddress=function()return 3 end}
local material={IsValid=world.IsValid,HasAnyFlags=world.HasAnyFlags,
    GetFullName=function()return 'Object /Game/Materials/MI_Landscape_V8_HLOD:MI_Landscape_V8_HLOD'end}
local function fixture()
    local f={module=dofile('mod/Scripts/aerial_landscape.lua'),events={},detail={},alive=true,scans=0,observers={}}
    local function component(id,kind,x,y,radius,visible)
        local c={visible=visible,x=x,y=y,radius=radius,registered=true}
        function c:IsValid()return self.registered end
        c.HasAnyFlags=world.HasAnyFlags
        function c:GetFullName()return 'Object /Game/WorldMap_WP/_Generated_/'..kind..id end
        function c:GetAddress()return id end
        function c:GetWorld()return world end
        function c:GetMaterial()return material end
        function c:IsVisible()return self.visible end
        function c:SetVisibility(value,propagate)
            assert(propagate==false,'only change this scene component')
            self.visible=value;f.events[#f.events+1]={id,value}
            if self.fail then self.fail=nil;error('injected setter failure after mutation')end
        end
        return c
    end
    f.proxy=component(20,'HLOD_Terrain_L0_',0,0,25400,false)
    f.detail={component(1,'Terrain_',-12700,-12700,12700,true),component(2,'Terrain_',12700,-12700,12700,true),
        component(3,'Terrain_',-12700,12700,12700,true),component(4,'Terrain_',12700,12700,12700,true)}
    f.component=component
    f.proxies={f.proxy}
    FindAllOf=function(name)
        f.scans=f.scans+1
        return name=='LandscapeComponent'and f.detail or f.proxies
    end
    NotifyOnNewObject=function(name,changed)f.observers[name]=changed end
    local system={GetComponentBounds=function(_,c,p,r)
        p.X,p.Y,p.Z=c.x,c.y,0;r.X,r.Y,r.Z=c.radius,c.radius,200
    end}
    f.system=system
    f.session={origin={z=0},flight={p={x=0,y=0,z=510}}}
    f.live=function()return f.alive end
    f.log=function()end
    function f:update(now,enabled)self.module.update(self.session,system,world,now,enabled~=false,self.live,self.log)end
    function f:restore(now)self.module.restore(self.session,world,now,self.live,self.log)end
    function f:expect(proxy,detailed)
        assert(self.proxy.visible==proxy,'unexpected HLOD visibility')
        for _,c in ipairs(self.detail)do if c.registered then assert(c.visible==detailed,'unexpected detailed tile visibility')end end
    end
    return f
end

local f=fixture()
f:update(0,false);f:expect(false,true)
f:update(.5);f:expect(true,false)
assert(f.events[1][1]==20 and f.events[1][2]==true,'show covering HLOD before hiding detail')
f:update(.8);assert(#f.events==5 and f.scans==2,'do not rescan or rewrite owned visibility during an unchanged hover')
f.session.flight.p.z=145;f:update(1.1);f:expect(false,true)
assert(f.events[10][1]==20 and f.events[10][2]==false,'restore detailed ground before hiding HLOD')

f=fixture();f.detail[4].registered=false;f:update(0);f:expect(false,true)
assert(#f.events==0,'one missing quadrant must prevent takeover')
f.detail[4].registered=true;f.observers['/Script/Landscape.LandscapeComponent']();f:update(.6);f:expect(true,false)
assert(f.scans==4,'newly loaded terrain invalidates the cached survey')
f.detail[4].registered=false;f:update(.9);f:expect(true,true)
assert(f.session.aerialLandscape and next(f.session.aerialLandscape.groups)==nil,'a disappearing cell keeps the native HLOD visible')

f=fixture();f.proxy.visible=true;f:update(0);f:expect(true,false)
f:restore(.1);f:expect(true,true)

f=fixture();f.detail[2].fail=true;f:update(0);f:expect(false,true)
assert(f.session.aerialLandscapeUnavailable and not f.session.aerialLandscape,'roll back partial application after a setter fails')

f=fixture();f:update(0);f:expect(true,false)
f.alive=false;f.module.retire(f.session);f:expect(true,false)
f.module.recover(world,.1,f.live,f.log);f:expect(true,false)
f.alive=true;f.module.recover(world,.4,f.live,f.log);f:expect(false,true)

print('PASS aerial terrain coverage, application order, descent, component unload, existing visibility and recovery')

f=fixture()
f.session.pc={}
function f.system:ExecuteConsoleCommand()error('aerial terrain must leave reflection settings untouched')end
local reads=0
function f.system:GetConsoleVariableIntValue()reads=reads+1;return 1 end
f:update(0,false);f:update(.5);f:restore(1)
assert(reads==0,'terrain must not depend on the water renderer')

-- Regression from the CNPP 10x hover. The last cells are beyond the old
-- radial cutoff, and two more hidden L1 meshes have no associated detail.
f=fixture()
for i=1,53 do
    local x,y=(i%9-4)*50800,(i//9+1)*50800
    f.proxies[#f.proxies+1]=f.component(1000+i,'HLOD_Terrain_L0_',x,y,25400,false)
    for _,dx in ipairs({-12700,12700})do
        for _,dy in ipairs({-12700,12700})do
            f.detail[#f.detail+1]=f.component(2000+#f.detail,'Terrain_',x+dx,y+dy,12700,true)
        end
    end
end
for i=1,2 do f.proxies[#f.proxies+1]=f.component(3000+i,'HLOD_Terrain_L1_',i*50800,-254000,25400,false)end
f:update(0)
assert(#f.events<=60,'bound the first frame of visibility changes')
for i=1,5 do f:update(i*.26)end
for _,c in ipairs(f.proxies)do assert(c.visible,'missed outer cell '..c:GetFullName())end
for _,c in ipairs(f.detail)do assert(not c.visible)end
assert(f.scans==2,'the full ring must reuse the cached survey')
f:restore(2)
for _,c in ipairs(f.proxies)do assert(not c.visible)end
for _,c in ipairs(f.detail)do assert(c.visible)end
print('PASS all 54 full L0 cells and both distant L1 gaps, then restore 216 detailed tiles')

f=fixture()
local l1=f.component(30,'HLOD_Terrain_L1_',0,0,25400,false)
f.proxies={l1}
f.detail[4].registered=false
f:update(0)
assert(not l1.visible and #f.events==0,'no replacement across incomplete L1 detail')
f.detail={}
f.observers['/Script/Landscape.LandscapeComponent']()
f:update(.6)
assert(l1.visible)
f:restore(1)
assert(not l1.visible)
f=fixture()
local far=f.component(31,'HLOD_Terrain_L1_',300000,0,25400,true)
f.proxies[2]=far
local pending=f.detail[1]
pending.radius=0
f:update(0)
f:expect(false,true)
pending.radius=12700
far.visible=false
f:update(.6)
assert(far.visible and f.proxy.visible,'retry late bounds and hidden L1 on hover')
f:restore(1)
assert(not far.visible)
print('PASS streaming coverage, partial cells, pending bounds and stock visibility')

f=fixture()
local camera={IsValid=world.IsValid,HasAnyFlags=world.HasAnyFlags,GetAddress=function()return 99 end}
f.session.camera=camera
local made,removed=0,0
StaticFindObject=function()return world end
function camera:AddComponentByClass(class,manual,t,defer)
    assert(manual and defer and t.Translation.Z< -6000)
    made=made+1
    local c={IsValid=world.IsValid,HasAnyFlags=world.HasAnyFlags}
    function c:SetMobility(v)assert(v==2)end
    function c:SetCollisionEnabled(v)assert(v==0);self.noCollision=true end
    function c:SetGenerateOverlapEvents(v)assert(not v)end
    function c:SetCastShadow(v)assert(not v)end
    function c:SetStaticMesh(m)assert(m==world);return true end
    function c:SetMaterial(slot,m)assert(slot==0 and m==material);self.mat=m end
    function c:K2_SetWorldTransform(v)assert(v==t)end
    function c:GetOwner()return camera end
    function c:SetVisibility(v)assert(not v);self.hidden=true end
    function c:K2_DestroyComponent(owner)assert(owner==camera and self.hidden);removed=removed+1 end
    return c
end
function camera:FinishAddComponent(c,manual,t)assert(manual and c.mat==material and c.noCollision)end
f:update(0);f:update(.5)
assert(made==1 and removed==0)
f.session.flight.p.z=120;f:update(1)
assert(removed==1)
f.session.flight.p.z=675;f:update(1.5);f:restore(2)
assert(made==2 and removed==2)
print('PASS stock material, world-fixed noncolliding backing, descent, ascent and exit')
