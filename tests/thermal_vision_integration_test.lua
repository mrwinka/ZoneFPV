-- Real vision discovery/scheduler integration with injected transport/backend.
-- Native descriptors/GC/dispatch/pixels are independently tested, not simulated here.
ZONEFPV_VISION_FIXTURE_ONLY=true
local f=dofile('tests/vision_test.lua')
ZONEFPV_VISION_FIXTURE_ONLY=nil
local vision=f.vision
vision.WORK_STEPS=f.steps.steps;vision.ARRAY_QUERIES=f.steps.arrays
local function check(v,m)assert(v,m or'check failed')end
local function fixture()
    local s,post,original,component=f.session();local state={loads={},offers={},audits=0,auditRows={},componentOffers={},view=false,admitted=true,scopeReads=0,steps=0}
    local model={state='idle'}
    function model:start(scope,mode)check(self.state=='idle');self.state='begin';self.mode=mode;self.progress=0;state.starts=(state.starts or 0)+1;return true end
    function model:status()return {state=self.state,mode=self.mode,active=self.state=='active',fieldOnly=true,cleanupAcknowledged=self.state=='idle',encodersNeutralized=self.neutralized==true,cameraRowRemoved=self.removed==true,reason=self.reason,bootstrapRetentionOnly=self.bootstrapRetentionOnly}end
    function model:step()
        state.steps=state.steps+1
        if self.state=='begin'then self.progress=self.progress+1;if self.progress==3 then self.state='armed'end
        elseif self.state=='restore'then self.state='drain';self.neutralized=true;self.removed=true
        elseif self.state=='drain'then self.state='idle'end
    end
    function model:activate()check(self.state=='armed');check(state.legacyRestored~=false);self.state='active';state.activates=(state.activates or 0)+1;return true end
    function model:offer(record,slot,tier)check(self.state=='active');state.offers[#state.offers+1]={record=record,slot=slot,tier=tier};return true end
    function model:audit()state.audits=state.audits+1;return true end
    function model:offerComponent(record,tier,distance)
        check(self.state=='active'or self.state=='begin'or self.state=='armed')
        state.componentOfferCalls=(state.componentOfferCalls or 0)+1
        if not state.componentOffers[record]then
            local offer={record=record,slot=0,tier=tier,component=true,distance=distance,priority=record.nativePriority==true};state.componentOffers[record]=offer;state.offers[#state.offers+1]=offer
        end
        return true
    end
    function model:auditComponent(record,tier)
        state.audits=state.audits+1;state.auditRows[record.mesh]={record=record,tier=tier};return true
    end
    function model:retireRoot(root)state.retiredRoot=root;return true end
    function model:retireComponent(record)state.retiredComponents=state.retiredComponents or{};state.retiredComponents[#state.retiredComponents+1]=record;return true end
    function model:stop()self.state='restore';state.stops=(state.stops or 0)+1;return true end
    function model:abandon()self.state='abandoned';state.abandons=(state.abandons or 0)+1;return true end
    local driver={}
    function driver:ready()return state.hello==true end
    function driver:hello(scope)check(state.view and scope.session==s);state.hello=true;return true end
    local options={root='C:/fixture/',driver=driver,
        scope=function(current)state.scopeReads=state.scopeReads+1;if current==s and state.view then return {epoch='fixture-1',targetProfile='fixture',session=s}end end,
        admit=function()return state.admitted end,
        loader=function(guard)return {load=function(_,path)check(guard('load'));state.loads[#state.loads+1]=path;return f.object()end}end,
        backend=function(dispatch)state.dispatch=dispatch;return model end}
    vision.configureThermal(options)
    function state.run(n)for _=1,n or 1 do state.frames=(state.frames or 0)+1;vision.update(s,state.frames/35)end end
    function state.start(mode)check(vision.apply(s,mode or 3,f.log));state.view=true;state.run(20);check(model.state=='active')end
    state.session=s;state.post=post;state.original=original;state.component=component;state.model=model;state.options=options
    return state
end
local function fieldComponent(a,options)
    options=options or{}
    local mesh,originals,entry=f.addActor(a.session,options)
    local asset=options.renderer=='static'and mesh.StaticMesh or mesh:GetSkinnedAsset()
    if options.assetName and asset then function asset:GetFullName()return options.assetName end end
    local calls={material=0,count=0,setter=0}
    function mesh:GetMaterial()calls.material=calls.material+1;error('component discovery must not read original materials')end
    function mesh:GetNumMaterials()calls.count=calls.count+1;error('component discovery must not enumerate material slots')end
    function mesh:SetMaterial()calls.setter=calls.setter+1;error('component route must not replace original materials')end
    return {mesh=mesh,originals=originals,entry=entry,calls=calls,asset=asset}
end
local function untouched(row)
    check(row.calls.material==0 and row.calls.count==0 and row.calls.setter==0,'field component cannot query or mutate material slots')
    check(row.mesh.writes==0)
    for slot,original in pairs(row.originals)do check(row.mesh.slots[slot]==original,'original slot must remain intact')end
end
local function offered(a,mesh)
    local found
    for _,offer in ipairs(a.offers)do if offer.record.mesh==mesh then check(not found,'one component admission');found=offer end end
    return found
end
local passed=0
local focus=os.getenv('ZONEFPV_VISION_INTEGRATION_FOCUS')
local function test(name,fn)if focus and not name:find(focus,1,true)then return end;fn();passed=passed+1;print('PASS '..name)end
test('compatible thermal applies every palette after native startup refusal',function()
    local a=fixture()
    local s=a.session
    a.options.driver.hello=function()return false,'incompatible UE4SS fixture'end
    a.view=true
    check(vision.apply(s,3,f.log));a.run(12)
    check(vision.nativeStatus(s).state=='unavailable' and not a.starts)
    vision.useCompatibleMode(s,3);a.run(20)
    check(s.compatibleThermal and not s.vision.native and vision.applied(s,3))
    for _,mode in ipairs({4,5,6,7,8,9,11,13,14})do
        check(vision.apply(s,mode,f.log));a.run(20)
        check(vision.applied(s,mode),'compatible palette failed: '..mode)
    end
    check(vision.apply(s,0,f.log) and vision.applied(s,0),'Off must restore the camera')
end)

test('compatible thermal waits for native generation cleanup before applying',function()
    local a=fixture()
    local s=a.session
    a.view=true
    check(vision.apply(s,3,f.log))
    for _=1,10 do
        a.run(1)
        if a.starts then break end
    end
    check(a.starts==1)
    a.model.state='unavailable';a.model.reason='binary profile proof refused'
    vision.useCompatibleMode(s,3)
    check(s.vision.native and a.stops==1 and not vision.applied(s,3))
    a.run(1);check(s.vision.native)
    a.run(20);check(a.model.removed and a.model.neutralized and vision.applied(s,3) and not s.vision.native)
end)

test('compatible thermal recovers an internally retired native compositor',function()
    local a=fixture()
    a.start(3)
    a.model:stop()
    a.run(4)
    check(a.session.vision.cleanupDone)
    vision.useCompatibleMode(a.session,3)
    a.run(20)
    check(vision.applied(a.session,3) and not a.session.vision.native)
end)

test('only private bootstrap retention debt permits compatible camera and target rendering',function()
    local a=fixture()
    local s=a.session
    a.view=true
    check(vision.apply(s,3,f.log))
    for _=1,10 do
        a.run(1)
        if a.starts then break end
    end
    check(a.starts==1 and not a.activates)
    a.model.state='debt';a.model.reason='quarantined retention'
    a.run(1);vision.useCompatibleMode(s,3)
    check(vision.pendingExit(s) and not s.compatibleThermal,'unqualified retention debt must keep the camera lease')
    a.model.removed=true;a.model.neutralized=true;a.model.bootstrapRetentionOnly=true
    a.run(1)
    check(not vision.pendingExit(s) and not s.vision and s.compatibleThermal)
    check(s.nativeVisionDebt.state=='debt' and a.model.state=='debt','private native ledger must remain quarantined')
    check(vision.apply(s,4,f.log));a.run(20)
    check(vision.applied(s,4) and vision.restore(s).restored and not s.vision)
end)

test('three actual resident probes queue one generation in the first owned pump without loading or stepping',function()
    local priorClock=vision.clock;vision.clock=function()return 0 end
    local a=fixture();local oldFind,oldLoad=StaticFindObject,LoadAsset
    local probes,loads,hellos=0,0,0;local hello=a.options.driver.hello
    a.options.driver.hello=function(self,scope)hellos=hellos+1;return hello(self,scope)end
    a.options.loader=function(guard)return dofile('mod/Scripts/asset_loader.lua').new(guard)end
    StaticFindObject=function(path)
        if path:find('/ZoneFPVThermal/',1,true)==1 then probes=probes+1;return f.object()end
        return oldFind(path)
    end
    LoadAsset=function()loads=loads+1;error('resident assets cannot allocate')end
    a.view=true;check(vision.apply(a.session,3,f.log));a.run(1)
    check(probes==3 and loads==0 and hellos==1 and a.starts==1 and a.steps==0 and a.model.state=='begin')
    check(vision.nativeStatus(a.session).assetsReady==3)
    StaticFindObject,LoadAsset=oldFind,oldLoad;vision.clock=priorClock
end)

test('slow resident lookups do not stack up in a single pump or repeat a completed probe',function()
    local a=fixture();local priorClock=vision.clock;local elapsed=0;local paths={}
    vision.clock=function()return elapsed end
    a.options.loader=function()return {find=function(_,path)
        paths[#paths+1]=path;elapsed=elapsed+.032;return f.object()
    end}end
    a.view=true;check(vision.apply(a.session,3,f.log))
    for frame=1,3 do a.run(1);check(#paths==frame and not a.starts)end
    a.run(1);check(a.starts==1 and #paths==3 and paths[1]~=paths[2] and paths[2]~=paths[3])
    vision.clock=priorClock
end)

test('resident fast path still permits at most one blocking asset load in a pump',function()
    local a=fixture();local oldFind,oldLoad=StaticFindObject,LoadAsset;local loads=0
    a.options.loader=function(guard)return dofile('mod/Scripts/asset_loader.lua').new(guard)end
    StaticFindObject=function(path)
        if path:find('KismetSystemLibrary',1,true)then return nil end -- clean library miss uses registry fallback
        if path:find('/ZoneFPVThermal/',1,true)~=1 then return oldFind(path)end
    end
    LoadAsset=function()loads=loads+1;return f.object()end
    a.view=true;check(vision.apply(a.session,3,f.log))
    for frame=1,3 do a.run(1);check(loads==frame and not a.starts and not a.hello)end
    a.run(1);check(a.starts==1 and a.hello and a.steps==0 and loads==3)
    StaticFindObject,LoadAsset=oldFind,oldLoad
end)

test('three fixed cold thermal assets use soft first one load per pump without registry search',function()
    local a=fixture();local oldFind,oldLoad=StaticFindObject,LoadAsset
    local registry,blocking,paths=0,0,{};local lib=f.object()
    a.options.loader=function(guard)return dofile('mod/Scripts/asset_loader.lua').new(guard)end
    function lib:MakeSoftObjectPath(path)return {path=path}end
    function lib:Conv_SoftObjPathToSoftObjRef(path)return path end
    function lib:LoadAsset_Blocking(ref)blocking=blocking+1;paths[#paths+1]=ref.path;return f.object()end
    StaticFindObject=function(path)
        if path=='/Script/Engine.Default__KismetSystemLibrary'then return lib end
        if path:find('/ZoneFPVThermal/',1,true)~=1 then return oldFind(path)end
    end
    LoadAsset=function()registry=registry+1;error('dedicated soft success must not use AssetRegistryHelpers')end
    a.view=true;check(vision.apply(a.session,3,f.log))
    for frame=1,3 do a.run(1);check(blocking==frame and registry==0 and not a.starts and not a.hello)end
    check(paths[1]=='/ZoneFPVThermal/Thermal/M_PP_ThermalStencilComposite.M_PP_ThermalStencilComposite')
    check(paths[2]=='/ZoneFPVThermal/Thermal/M_ThermalEncoder.M_ThermalEncoder')
    check(paths[3]=='/ZoneFPVThermal/Thermal/BP_ThermalRetentionHolder.BP_ThermalRetentionHolder_C')
    a.run(1);check(a.starts==1 and a.hello and a.steps==0 and blocking==3 and registry==0)
    StaticFindObject,LoadAsset=oldFind,oldLoad
end)

test('scope loss in the soft callback cannot inspect its wrapper fall back or queue a generation',function()
    local a=fixture();local oldFind,oldLoad=StaticFindObject,LoadAsset
    local blocking,registry,queries=0,0,0;local lib=f.object()
    local stale={IsValid=function()queries=queries+1;error('old returned wrapper inspected')end}
    a.options.loader=function(guard)return dofile('mod/Scripts/asset_loader.lua').new(guard)end
    function lib:MakeSoftObjectPath(path)return path end
    function lib:Conv_SoftObjPathToSoftObjRef(path)return path end
    function lib:LoadAsset_Blocking()blocking=blocking+1;a.view=false;return stale end
    StaticFindObject=function(path)if path:find('KismetSystemLibrary',1,true)then return lib end end
    LoadAsset=function()registry=registry+1;error('retired soft call cannot fall back')end
    a.view=true;check(vision.apply(a.session,3,f.log));a.run(10)
    check(blocking==1 and registry==0 and queries==0 and not a.starts and not a.hello and not a.activates)
    check(a.session.vision.nativeStage=='unavailable')
    StaticFindObject,LoadAsset=oldFind,oldLoad
end)

test('injected legacy asset loader without soft-first API retains its existing load contract',function()
    local a=fixture();a.start(3)
    check(#a.loads==3 and a.loads[1]:find('M_PP_ThermalStencilComposite',1,true)
        and a.loads[2]:find('M_ThermalEncoder',1,true)and a.loads[3]:find('BP_ThermalRetentionHolder',1,true))
end)

test('scope loss during resident lookup stops before further probes loads or handshake',function()
    local a=fixture();local oldFind,oldLoad=StaticFindObject,LoadAsset;local probes,loads=0,0
    a.options.loader=function(guard)return dofile('mod/Scripts/asset_loader.lua').new(guard)end
    StaticFindObject=function(path)if path:find('/ZoneFPVThermal/',1,true)==1 then probes=probes+1;a.view=false;return f.object()end;return oldFind(path)end
    LoadAsset=function()loads=loads+1;error('scope-lost probe cannot load')end
    a.view=true;check(vision.apply(a.session,3,f.log));a.run(1)
    check(probes==1 and loads==0 and not a.hello and not a.starts and a.session.vision.nativeStage=='unavailable')
    StaticFindObject,LoadAsset=oldFind,oldLoad
end)

test('only explicit nonfatal resident miss can use the allocation fallback',function()
    local a=fixture();local loads=0
    a.options.loader=function()return {find=function()return nil,'not_resident',true end,load=function()loads=loads+1 end}end
    a.view=true;check(vision.apply(a.session,3,f.log));a.run(1)
    check(loads==0 and not a.starts and a.session.vision.nativeStage=='unavailable')
end)

test('exact detached acknowledgement permits reentry without claiming quarantined fields restored',function()
    local a=fixture();a.start(3);local status=a.model.status
    a.model.status=function(self)
        local value=status(self)
        if self.state=='idle'then value.cleanupAcknowledged=false;value.detachedAcknowledged=true;value.quarantinedFieldDebt=3 end
        return value
    end
    vision.stop(a.session,'mode off');a.run(3)
    check(not vision.pendingExit(a.session)and a.component.PostProcessBlendWeight==.37)
    local report=vision.restore(a.session)
    check(report.pending==false and report.restored==false and report.detached==true and report.quarantinedFieldDebt==3)
    check(a.session.nativeVisionDebt.fields==3 and a.session.nativeVisionDebt.restored==false)
    a.start(3);check(a.starts==2 and a.model.state=='active')
end)

test('detachment without exact removed row and bounded retained field count cannot complete exit',function()
    for _,fault in ipairs({'row','count','neutral','contradictory','missing_ack'})do
        local a=fixture();a.start(3);local status=a.model.status
        a.model.status=function(self)
            local value=status(self)
            if self.state=='idle'then
                value.cleanupAcknowledged=false;value.detachedAcknowledged=true;value.quarantinedFieldDebt=fault=='count'and 513 or 3
                if fault=='contradictory'then value.cleanupAcknowledged=true end
                if fault=='missing_ack'then value.cleanupAcknowledged=nil;value.detachedAcknowledged=nil end
                if fault=='row'then value.cameraRowRemoved=false elseif fault=='neutral'then value.encodersNeutralized=false end
            end
            return value
        end
        vision.stop(a.session,'mode off');a.run(3)
        check(vision.pendingExit(a.session)and vision.restore(a.session).restored==false)
    end
end)

test('dedicated selection skips palette prewarm and all legacy material/colour overrides',function()
    local a=fixture();local s=a.session;local materials=#f.materials
    check(vision.prewarm({world=s.world,camera=a.component},3,f.log));check(#a.loads==0)
    check(vision.apply(s,3,f.log));check(#a.loads==0);check(a.post.ColorGradingIntensity==a.original.ColorGradingIntensity)
    a.view=true;a.run(20);check(a.model.state=='active'and #a.loads==3 and #f.materials==materials)
    check(s.vision.logged['native-active'],'actual backend activation must have a finite success log')
    check(a.post.ColorGradingIntensity==a.original.ColorGradingIntensity and a.component.PostProcessBlendWeight==1)
    for _,path in ipairs(a.loads)do check(path:find('/ZoneFPVThermal/',1,true)==1 and not path:find('M_Default',1,true))end
end)
test('owned global camera contribution is enabled before activation and captured weight restored after cleanup',function()
    local a=fixture();a.component.PostProcessBlendWeight=0
    local activate=a.model.activate
    a.model.activate=function(self)check(a.component.PostProcessBlendWeight==1,'native row weight alone cannot enable camera PP');return activate(self)end
    a.start(3);check(a.component.PostProcessBlendWeight==1)
    vision.stop(a.session,'analog change');vision.pump(a.session,1);check(a.component.PostProcessBlendWeight==1,'cleanup still owns native row')
    vision.pump(a.session,2);check(not vision.pendingExit(a.session)and a.component.PostProcessBlendWeight==0)
    check(vision.restore(a.session).restored)
end)
test('camera replacement cannot acquire global weight on a foreign component',function()
    local a=fixture();check(vision.apply(a.session,3,f.log));a.view=true;a.run(9);check(a.model.state=='armed')
    local foreign=f.object({PostProcessBlendWeight=.22});a.session.camera.CameraComponent=foreign
    a.run(1);check(a.model.state=='restore'and not a.activates)
    check(foreign.PostProcessBlendWeight==.22 and a.component.PostProcessBlendWeight==.37)
end)
test('missing captured blend baseline blocks activation before any global weight write',function()
    for _,weight in ipairs({false,0/0,math.huge})do
        local a=fixture();a.component.PostProcessBlendWeight=weight;a.view=true;check(vision.apply(a.session,3,f.log));a.run(10)
        check(not a.activates and a.model.state=='restore'and not a.session.vision.nativeWeightOwned)
        check(a.component.PostProcessBlendWeight==weight or weight~=weight and a.component.PostProcessBlendWeight~=a.component.PostProcessBlendWeight)
    end
end)
test('masked face and clothing reach component discovery without reading the first teeth material',function()
    local a=fixture()
    -- Conflicting component names prove the asset metadata takes priority.
    local face=fieldComponent(a,{slots=3,name='NPC:ClothingMesh',assetName='/Game/Characters/fac/SK_fac_20_00.SK_fac_20_00'})
    local cloth=fieldComponent(a,{slots=3,name='NPC:HeadMesh',assetName='/Game/Characters/cloth/SK_Jacket.SK_Jacket'})
    for _,row in ipairs({face,cloth})do
        for _,original in pairs(row.originals)do original.BlendMode=1 end
        row.originals[0].BlendMode=0
        row.originals[0].GetFullName=function()return '/Game/Material_Characters/TeethGumsMaterials/M_MasterGumsTongue.M_MasterGumsTongue'end
    end
    a.start(9);a.run(500)
    check(#a.offers==2,'each masked mesh must reach actual scan/captureOne once')
    check(offered(a,face.mesh).tier=='skin'and offered(a,cloth.mesh).tier=='clothing','first teeth section cannot classify a whole outfit as skin')
    check(a.componentOfferCalls==2 and a.audits>0,'discovery and audit must use component backend methods')
    check(a.auditRows[face.mesh].tier=='skin'and a.auditRows[cloth.mesh].tier=='clothing')
    check(a.session.vision.pinCount==0 and a.session.vision.material==nil and a.session.vision.stats.slots==2)
    untouched(face);untouched(cloth)
end)

test('component metadata fallback distinguishes unknown humans mutants and named coverings',function()
    local a=fixture()
    local human=fieldComponent(a,{name='NPC:AdditionalMesh',assetName='/Game/Characters/SK_Unknown.SK_Unknown'})
    local mutant=fieldComponent(a,{type=2,name='NPC:AdditionalMesh',assetName='/Game/Characters/SK_Unknown.SK_Unknown'})
    local named=fieldComponent(a,{type=2,name='NPC:LeatherGloves',assetName='/Game/Characters/SK_Unknown.SK_Unknown'})
    a.start(3);a.run(500);check(#a.offers==3)
    check(offered(a,human.mesh).tier=='clothing');check(offered(a,mutant.mesh).tier=='skin')
    check(offered(a,named.mesh).tier=='clothing','component covering wins agent default')
    for _,row in ipairs({human,mutant,named})do untouched(row)end
end)

test('optical hair beam and helper components stay excluded without inspecting original materials',function()
    local a=fixture();local rejected={}
    for _,token in ipairs({'Gaze','Cornea','Eyelash','Glass','Lens','Groom','Hair','Beam','M_FakeFlashLight','Helper','Collision'})do
        rejected[#rejected+1]=fieldComponent(a,{slots=1,name='NPC:AdditionalMesh',assetName='/Game/Characters/SK_'..token..'.SK_'..token})
    end
    rejected[#rejected+1]=fieldComponent(a,{slots=1,renderer='groom',name='NPC:GroomComponent'})
    rejected[#rejected+1]=fieldComponent(a,{slots=1,name='NPC:LookAtDirectionArrow',assetName='/Game/Characters/SK_fac.SK_fac'})
    local body=fieldComponent(a,{slots=1,name='NPC:Body',assetName='/Game/Characters/SK_Clothing.SK_Clothing'})
    a.start(3);a.run(800);check(#a.offers==1 and offered(a,body.mesh),'eligible body must progress beside excluded components')
    for _,row in ipairs(rejected)do check(not offered(a,row.mesh));untouched(row)end
    untouched(body);check(a.session.vision.pinCount==0)
end)

local function groomComponent(a,body,options)
    options=options or{}
    local row=fieldComponent(a,{renderer='groom',type=3,actor=body.entry.actor,
        name=options.name or'NPC:GroomComponent_Beard'})
    local class=f.loaded['/Script/HairStrandsCore.GroomComponent']
    if not class then
        class=f.object()
        function class:IsAnyClass()return true end
        function class:GetFullName()return 'Class /Script/HairStrandsCore.GroomComponent'end
        f.loaded['/Script/HairStrandsCore.GroomComponent']=class
    end
    row.mesh.class=class
    function row.mesh:IsA(candidate)return candidate==class and not options.fake end
    row.asset=f.object()
    function row.asset:GetFullName()return options.assetName or'/Game/Groom/Beard_STR.Beard_STR'end
    if not options.missing then row.mesh.GroomAsset=row.asset end
    if options.invalid then row.asset.alive=false end
    row.mesh.parent=body.mesh
    body.entry.actor.agent=true
    return row
end

test('native beard and mutant fur use actual Groom class asset and unchanged ownership',function()
    for _,agentType in ipairs({1,2})do
        local a=fixture();local body=fieldComponent(a,{type=agentType,name='NPC:Body',assetName='/Game/SK_Body.SK_Body'})
        body.entry.actor.RootComponent=body.mesh
        local hair=groomComponent(a,body,{assetName=agentType==2 and'/Game/Groom/Boar_Fur.Boar_Fur'or nil})
        function body.entry.actor:K2_GetComponentsByClass()return {body.mesh,hair.mesh}end
        a.start(3);a.run(350)
        local offer=assert(offered(a,hair.mesh),'valid native Groom must reach the field route')
        check(offer.tier=='skin'and offered(a,body.mesh))
        local proof=offer.record.ownership
        check(proof.root.identity.object==body.entry.actor and proof.owner.object==body.entry.actor and #proof.path==2)
        check(a.session.vision.parts:current(proof))
        hair.mesh.owner=f.object()
        check(not a.session.vision.parts:current(proof),'groom cannot survive an owner transfer')
        untouched(body);untouched(hair);check(a.session.vision.pinCount==0)
    end
end)

test('groom names assets and inherited query membership cannot bypass renderer or NPC proof',function()
    local a=fixture();local body=fieldComponent(a,{name='NPC:Body',assetName='/Game/SK_Body.SK_Body'})
    body.entry.actor.RootComponent=body.mesh
    local rows={groomComponent(a,body,{fake=true}),groomComponent(a,body,{missing=true}),
        groomComponent(a,body,{invalid=true}),groomComponent(a,body,{name='NPC:HelperGroom'}),
        groomComponent(a,body,{assetName='/Game/Groom/GlassLens.GlassLens'}),groomComponent(a,body),groomComponent(a,body)}
    rows[6].mesh.bVisible=false
    local foreign=f.object({agent=true});function foreign:GetWorld()return a.session.world end
    rows[7].mesh.owner=foreign
    function body.entry.actor:K2_GetComponentsByClass()
        local values={body.mesh};for _,row in ipairs(rows)do values[#values+1]=row.mesh end;return values
    end
    a.start(3);a.run(600);check(#a.offers==1 and offered(a,body.mesh))
    for _,row in ipairs(rows)do check(not offered(a,row.mesh));untouched(row)end
    untouched(body)
end)

test('physical static gear metal and opaque names admit with existing default clothing',function()
    local a=fixture()
    local gear=fieldComponent(a,{renderer='static',name='NPC:AdditionalMesh',assetName='/Game/Characters/SM_Backpack.SM_Backpack'})
    local metal=fieldComponent(a,{renderer='static',name='NPC:AdditionalMesh',assetName='/Game/Characters/SM_SteelBuckle.SM_SteelBuckle'})
    local unknown=fieldComponent(a,{renderer='static',name='NPC:AdditionalMesh',assetName='/Game/Characters/SM_Unknown.SM_Unknown'})
    a.start(3);a.run(600);check(#a.offers==3)
    check(offered(a,gear.mesh).tier=='gear'and offered(a,metal.mesh).tier=='metal');check(offered(a,unknown.mesh).tier=='clothing')
    for _,row in ipairs({gear,metal,unknown})do untouched(row)end
end)

test('direct native static parts join the body query before background without another scan lane',function()
    local a=fixture();local body=fieldComponent(a,{name='NPC:CharacterMesh0',assetName='/Game/SK_ful_sta_17.SK_ful_sta_17'})
    body.entry.actor.RootComponent=body.mesh
    local part=fieldComponent(a,{renderer='static',type=3,actor=body.entry.actor,name='NPC:StaticMeshComponent_101',assetName='/Game/SM_sur_sta_17_01.SM_sur_sta_17_01'})
    part.mesh.parent=body.mesh;body.entry.actor.agent=true
    local queries,attached,children=0,0,0
    function body.entry.actor:K2_GetComponentsByClass()queries=queries+1;return {body.mesh,part.mesh}end
    function body.entry.actor:GetAttachedActors()attached=attached+1;return {}end
    function body.mesh:GetNumChildrenComponents()children=children+1;return 1 end
    function body.mesh:GetChildComponent()children=children+1;return part.mesh end
    check(vision.apply(a.session,15,f.log));a.view=true
    for _=1,100 do if offered(a,part.mesh)then break end;a.run(1)end
    local offer=assert(offered(a,part.mesh),'opaque-name direct static part must reach the field route')
    check(offered(a,body.mesh)and offer.tier=='clothing')
    check(queries==1 and attached==0 and children==0,'use the existing body MeshComponent query before background actor/tree work')
    local proof=offer.record.ownership
    check(proof.owner.object==body.entry.actor and proof.root.identity.object==body.entry.actor and #proof.path==2)
    check(a.session.vision.parts:current(proof),'default classification cannot replace exact current attachment proof')
    untouched(body);untouched(part);check(a.session.vision.pinCount==0)
end)

test('static default classification retains physical helper visibility and ownership exclusions',function()
    local a=fixture();local body=fieldComponent(a,{name='NPC:CharacterMesh0',assetName='/Game/SK_ful_sta_17.SK_ful_sta_17'})
    body.entry.actor.RootComponent=body.mesh
    local rows={};local function part(name,asset)
        local row=fieldComponent(a,{renderer='static',type=3,actor=body.entry.actor,name=name,assetName=asset or'/Game/SM_sur_sta_17_01.SM_sur_sta_17_01'})
        row.mesh.parent=body.mesh;rows[#rows+1]=row;return row
    end
    part('NPC:Helper');part('NPC:WeaponMesh');part('NPC:StaticMeshComponent_102','/Game/SM_GlassLens.SM_GlassLens')
    part('NPC:StaticMeshComponent_103').mesh.StaticMesh=nil
    part('NPC:StaticMeshComponent_104').mesh.bVisible=false
    part('NPC:StaticMeshComponent_105').mesh.bHiddenInGame=true
    part('NPC:StaticMeshComponent_106').mesh.bOnlyOwnerSee=true
    part('NPC:StaticMeshComponent_107').mesh.bRenderInMainPass=false
    local wrongWorld=part('NPC:StaticMeshComponent_108');local foreignWorld=f.object()
    function wrongWorld.mesh:GetWorld()return foreignWorld end
    local foreign=fieldComponent(a,{renderer='static',name='OtherNPC:StaticMeshComponent_109',assetName='/Game/SM_sur_sta_17_01.SM_sur_sta_17_01'})
    foreign.entry.expired=true;rows[#rows+1]=foreign
    body.entry.actor.agent=true
    function body.entry.actor:K2_GetComponentsByClass()
        local values={body.mesh};for _,row in ipairs(rows)do values[#values+1]=row.mesh end;return values
    end
    a.start(3);a.run(700);check(#a.offers==1 and offered(a,body.mesh),'static defaults cannot admit a filtered or foreign surface')
    for _,row in ipairs(rows)do check(not offered(a,row.mesh));untouched(row)end
    untouched(body);check(a.session.vision.pinCount==0 and a.session.vision.material==nil)
end)

test('identified static clothing and skin keep exact NPC attachment proof and original materials',function()
    local a=fixture();local body=fieldComponent(a,{name='NPC:Body',assetName='/Game/SK_Body.SK_Body'})
    local cloth=fieldComponent(a,{renderer='static',type=3,actor=body.entry.actor,name='NPC:OutfitMesh',assetName='/Game/SM_Jacket.SM_Jacket'})
    local skin=fieldComponent(a,{renderer='static',type=3,actor=body.entry.actor,name='NPC:PartMesh',assetName='/Game/SM_HandSkin.SM_HandSkin'})
    local foreign=fieldComponent(a,{renderer='static',name='OtherNPC:OutfitMesh',assetName='/Game/SM_Jacket.SM_Jacket'})
    foreign.entry.expired=true
    -- Enumerating a foreign NPC mesh under this actor cannot grant ownership.
    local wrongWorld=fieldComponent(a,{renderer='static',type=3,actor=body.entry.actor,name='NPC:OtherCloth',assetName='/Game/SM_Shirt.SM_Shirt'})
    function wrongWorld.mesh:GetWorld()return f.object()end
    cloth.mesh.parent=body.mesh;skin.mesh.parent=body.mesh
    function body.entry.actor:K2_GetComponentsByClass()return {body.mesh,cloth.mesh,skin.mesh,foreign.mesh,wrongWorld.mesh}end
    -- addActor normally sets this from each scanner row; restore the root NPC role.
    body.entry.actor.agent=true
    a.start(5);a.run(700);check(#a.offers==3)
    local clothes=assert(offered(a,cloth.mesh));local exposed=assert(offered(a,skin.mesh))
    check(clothes.tier=='clothing'and exposed.tier=='skin')
    check(not offered(a,foreign.mesh)and not offered(a,wrongWorld.mesh),'named static geometry cannot bypass exact NPC/world ownership')
    for _,offer in ipairs({clothes,exposed})do
        local proof=offer.record.ownership
        check(proof.root.identity.object==body.entry.actor and proof.owner.object==body.entry.actor and #proof.path==2)
        check(a.session.vision.parts:current(proof),'same full attachment proof must remain current')
    end
    cloth.mesh.owner=foreign.entry.actor
    check(not a.session.vision.parts:current(clothes.record.ownership),'owner transfer must revoke an admitted static component')
    for _,row in ipairs({body,cloth,skin,foreign,wrongWorld})do untouched(row)end
    check(a.session.vision.pinCount==0 and a.model.mode==5)
end)

test('passive component metadata samples stop at8 without changing discovery or material access',function()
    local a=fixture();local rows={}
    for i=1,10 do rows[i]=fieldComponent(a,{renderer='static',name='NPC:Cloth'..i,assetName='/Game/SM_Jacket'..i..'.SM_Jacket_'..i..string.rep('_',180)})end
    check(vision.apply(a.session,5,f.log));local lines={}
    a.session.vision.log=function(text)
        if text:find('Vision: thermal component metadata ',1,true)==1 then
            lines[#lines+1]=text
            if #lines==1 then error('diagnostic log sink failure')end
        end
    end
    a.view=true;a.run(900);check(#a.offers==10 and #lines==8 and a.session.vision.nativeMetadataSamples==8)
    for i,text in ipairs(lines)do
        check(text:find('sample='..i..'/8 tier=clothing renderer=static asset=',1,true))
        check(#text<=440 and not text:find('[\r\n]'),'diagnostic names must be bounded single-line strings')
    end
    local samples=#lines;local offers=a.componentOfferCalls;a.run(150)
    check(#lines==samples and a.componentOfferCalls==offers and a.audits>0,'audits cannot replay admission metadata')
    for _,row in ipairs(rows)do untouched(row)end
    check(a.session.vision.pinCount==0 and a.session.vision.material==nil)
end)

test('temporary coverage label preserves all saved mode IDs and Rainbow selection',function()
    local modes=vision.modes;check(modes.max==15 and modes.count==16)
    for id=0,15 do check(modes.valid(id),'saved mode ID removed')end
    check(modes.modes[15].name=='Coverage diagnostic (temporary)'and modes.needsTargets(15))
    check(modes.modes[5].name=='Rainbow'and modes.needsTargets(5))
    local a=fixture();a.start(5);check(a.model.mode==5 and a.session.vision.mode==5,'label change must not select diagnostic mode')
end)
test('second flight recovers from a completed null load after the asset becomes resident',function()
    local a=fixture();a.start(3)
    vision.stop(a.session,'exit');a.run(4);vision.restore(a.session)
    local probes,loads=0,0
    a.options.loader=function()return {
        find=function()probes=probes+1;if probes<3 then return nil,'not_resident',false end;return f.object()end,
        loadSoftFirst=function()loads=loads+1;return nil,'registry fallback returned no object',false end}end
    check(vision.apply(a.session,3,f.log));a.run(4)
    check(probes==1 and loads==1 and not vision.applied(a.session,3))
    a.run(100);check(a.starts==2 and vision.applied(a.session,3)and loads==1)
end)
test('completed null load gets one final guarded load, partial and permanent errors stay terminal',function()
    for _,scenario in ipairs({'recovered','missing','partial'})do
        local a=fixture();local loads,probes=0,0;local ready=false
        a.options.loader=function()return {
            find=function()probes=probes+1;if ready then return f.object()end;return nil,'not_resident',false end,
            loadSoftFirst=function()
                loads=loads+1
                if scenario=='partial'then return nil,'partial_loader',true end
                if scenario=='recovered'and loads==2 then ready=true;return f.object()end
                return nil,'registry fallback returned no object',false
            end}end
        a.view=true;check(vision.apply(a.session,3,f.log));a.run(240)
        check(loads==(scenario=='partial'and 1 or 2))
        if scenario=='recovered'then check(vision.applied(a.session,3))
        else check(probes==(scenario=='partial'and 1 or 4)and a.session.vision.nativeStage=='unavailable'and not a.starts)end
    end
end)
test('failure stays readable and never enters flat legacy fallback',function()
    local a=fixture();a.options.loader=function()return {load=function()return nil,'missing exact cooked asset'end}end
    a.view=true;check(vision.apply(a.session,4,f.log));a.run(20)
    check(a.session.vision.nativeStage=='unavailable'and not a.activates)
    check(a.session.vision.material==nil and a.session.vision.pinCount==0 and a.component.PostProcessBlendWeight==.37)
end)
test('guarded loader scope loss never queries its returned old wrapper again',function()
    local a=fixture();local queries=0
    a.options.loader=function(guard)return {load=function()
        check(guard('load'));local o=f.object();o.IsValid=function()queries=queries+1;error('old wrapper queried')end
        a.view=false;return o
    end}end
    a.view=true;check(vision.apply(a.session,3,f.log));a.run(1)
    check(queries==0 and a.session.vision==nil and not a.activates)
end)
test('resource admission blocks all optional loads until healthy and stops active assignments',function()
    local a=fixture();a.admitted=false;a.view=true;check(vision.apply(a.session,3,f.log));a.run(10);check(#a.loads==0 and not a.starts)
    a.admitted=true;a.run(20);check(a.model.state=='active');a.admitted=false;a.run(2);check(a.session.vision.nativeStopping)
end)
test('active thermal pauses allocation work at soft floors without removing its existing row',function()
    for _,reason in ipairs({'physical_below_256','commit_below_2048','uobject_high_water'})do
        local a=fixture();a.start(3);local steps=a.steps;local loads=#a.loads
        a.options.admit=function()return false,reason,{ram=154,commit=8004}end
        a.run(20)
        check(a.steps==steps and #a.loads==loads and not a.stops,'denied admission must execute no backend work')
        check(a.model.state=='active'and a.component.PostProcessBlendWeight==1 and not a.session.vision.nativeStopping)
        a.options.admit=function()return true end;a.run(4)
        check(a.steps>steps and a.starts==1 and a.activates==1,'recovery must continue exact generation')
        a.options.admit=function()return false,reason end
        check(vision.stop(a.session,'user off while paused'));vision.pump(a.session,2);vision.pump(a.session,3)
        check(a.model.state=='idle'and a.component.PostProcessBlendWeight==.37,'explicit stop must clean even below allocation floors')
    end
end)
test('stale sample parks active field work then fresh same-context admission resumes the exact generation',function()
    local a=fixture();local body=fieldComponent(a,{name='NPC:Body',assetName='/Game/SK_ful_sta.SK_ful_sta'})
    a.start(15);a.run(40);check(offered(a,body.mesh));local generation=a.session.vision
    local steps,loads,offers=a.steps,#a.loads,#a.offers
    local late=fieldComponent(a,{name='NPC:LateClothing',assetName='/Game/SK_clo_sta.SK_clo_sta'})
    a.options.admit=function()return false,'resource_sample_stale',{ram=276,commit=1773}end
    a.run(40)
    local status=vision.nativeStatus(a.session)
    check(status.state=='waiting_resources'and status.reason=='resource_sample_stale')
    check(a.steps==steps and #a.loads==loads and #a.offers==offers,'stale sample cannot dispatch, discover, load or assign')
    check(a.model.state=='active'and not a.stops and not generation.nativeStopping and not generation.nativeDebt)
    check(a.component.PostProcessBlendWeight==1 and not a.model.removed,'existing camera row remains owned')
    a.options.admit=function()return true end;a.run(160)
    check(a.session.vision==generation and a.starts==1 and a.activates==1,'fresh sample resumes only the existing generation')
    check(a.steps>steps and offered(a,late.mesh));untouched(body);untouched(late)
end)

test('stale admission cannot activate a new compositor and explicit stop still cleans an active parked row',function()
    local a=fixture();a.view=true;a.options.admit=function()return false,'resource_sample_stale'end
    check(vision.apply(a.session,3,f.log));a.run(30)
    check(#a.loads==0 and not a.starts and not a.activates and a.component.PostProcessBlendWeight==.37)
    local b=fixture();b.start(3);b.options.admit=function()return false,'resource_sample_stale'end;b.run(4)
    check(not b.stops and b.model.state=='active');check(vision.stop(b.session,'user off while sample stale'))
    vision.pump(b.session,2);vision.pump(b.session,3)
    check(b.model.state=='idle'and b.stops==1 and b.model.removed and b.component.PostProcessBlendWeight==.37)
end)

test('hard pressure still removes active thermal and lost scope still abandons it',function()
    local a=fixture();a.start(3);a.options.admit=function()return false,'hard_resource_barrier'end
    a.run(2);check(a.session.vision.nativeStopping and a.stops==1)
    local b=fixture();b.start(3);b.options.admit=function()return false,'physical_below_256'end;b.run(2)
    b.view=false;b.run(2);check(b.abandons==1 and b.model.state=='abandoned')
end)
test('waiting scope and resources are explicit and logged once without extra native work',function()
    local a=fixture();check(vision.apply(a.session,3,f.log));local lines={};a.session.vision.log=function(text)lines[#lines+1]=text end
    a.run(20);check(vision.nativeStatus(a.session).state=='waiting_scope'and #a.loads==0 and not a.starts)
    check(#lines==1 and lines[1]:find('current_fpv_owner_tick',1,true))
    a.view=true;a.admitted=false;a.run(20)
    check(vision.nativeStatus(a.session).state=='waiting_resources'and #lines==2 and not a.starts)
    a.admitted=true;a.run(20);check(a.model.state=='active'and a.session.vision.nativeActivated)
    check(a.session.vision.logged['native-active']and a.session.vision.logged['native-asset-ready-3'])
    local after=#lines;a.run(30);check(#lines==after,'stable states cannot emit progress every frame')
end)
test('pre-load admission denial permits one inert loader but no load; recovery resolves assets once',function()
    local a=fixture();local allocationAllowed=false;local created=0
    a.options.admit=function(_,allocation)
        if allocation and not allocationAllowed then return false,'commit_below_2048',{ram=430,commit=2024,used=395340,maximum=720896}end
        return true
    end
    local loader=a.options.loader;a.options.loader=function(guard)created=created+1;return loader(guard)end
    a.view=true;check(vision.apply(a.session,3,f.log));a.run(15)
    local status=vision.nativeStatus(a.session);check(status.state=='waiting_resources'and status.reason=='commit_below_2048')
    check(status.admission.commit==2024 and status.assetIndex==1 and created==1 and #a.loads==0)
    allocationAllowed=true;a.run(20);check(a.model.state=='active'and #a.loads==3 and created==1)
end)
test('actual guarded loader pauses second asset on fresh PRE-call RAM denial and reaches HELLO after recovery',function()
    local a=fixture();local oldFind,oldLoad=StaticFindObject,LoadAsset
    local denied,loads,finds=true,{},{};local pp=f.object()
    a.options.admit=function(_,allocation)
        if allocation and denied then return false,'physical_below_256',{ram=229,commit=10276,used=394120,maximum=720896}end
        return true
    end
    a.options.loader=function(guard)return dofile('mod/Scripts/asset_loader.lua').new(guard)end
    StaticFindObject=function(path)finds[path]=(finds[path]or 0)+1;if path:find('M_PP_ThermalStencilComposite',1,true)then return pp end end
    LoadAsset=function(path)loads[#loads+1]=path;return f.object()end
    a.view=true;check(vision.apply(a.session,3,f.log));a.run(2)
    local g=a.session.vision;local status=vision.nativeStatus(a.session)
    check(g.nativeStage=='assets'and g.assetIndex==2 and status.state=='waiting_resources'and status.reason=='physical_below_256')
    check(status.admission.ram==229 and #loads==0 and not a.hello and not a.starts,'denied encoder must not allocate or handshake')
    denied=false;a.run(20);check(a.model.state=='active'and a.hello and a.starts==1 and #loads==2)
    local ppFinds=0;for path,count in pairs(finds)do if path:find('M_PP_ThermalStencilComposite',1,true)then ppFinds=ppFinds+count end end
    check(ppFinds==1 and loads[1]:find('M_ThermalEncoder',1,true)and loads[2]:find('BP_ThermalRetentionHolder',1,true),'successful first asset must not replay')
    StaticFindObject,LoadAsset=oldFind,oldLoad
end)
test('a later fallback admission failure after an attempted load stays terminal and never replays',function()
    local a=fixture();local checks,attempts=0,0
    local oldFind,oldLoad=StaticFindObject,LoadAsset;local blocked=0;local lib=f.object()
    a.options.admit=function(_,allocation)if allocation then checks=checks+1;return checks<3 end;return true end
    a.options.loader=function(guard)return dofile('mod/Scripts/asset_loader.lua').new(guard)end
    function lib:MakeSoftObjectPath(path)return path end
    function lib:Conv_SoftObjPathToSoftObjRef(path)return path end
    function lib:LoadAsset_Blocking()blocked=blocked+1;return nil end -- clean miss, then registry admission is denied
    StaticFindObject=function(path)if path:find('KismetSystemLibrary',1,true)then return lib end end
    LoadAsset=function()attempts=attempts+1 end
    a.view=true;check(vision.apply(a.session,3,f.log));a.run(20)
    check(a.session.vision.nativeStage=='unavailable'and vision.nativeStatus(a.session).state=='unavailable')
    check(checks==3 and attempts==0 and blocked==1 and not a.starts)
    StaticFindObject,LoadAsset=oldFind,oldLoad
end)
test('queued and partially prepared bootstrap pauses on memory dip and resumes without duplicate start',function()
    local a=fixture();a.view=true;check(vision.apply(a.session,3,f.log));a.run(6)
    check(a.model.state=='begin'and a.model.progress==0 and a.starts==1)
    a.admitted=false;local steps=a.steps;a.run(10);check(a.steps==steps and a.model.progress==0 and not a.stops)
    a.admitted=true;a.run(1);check(a.model.progress==1)
    a.admitted=false;steps=a.steps;a.run(10);check(a.steps==steps and a.model.progress==1 and not a.stops)
    a.admitted=true;a.run(15);check(a.model.state=='active'and a.starts==1 and a.activates==1 and a.session.vision.nativeActivated)
    a.admitted=false;a.run(2);check(a.session.vision.nativeStopping,'after real activation admission loss must still stop')
end)
test('actual Wire Backend Pending pauses with no RPC and normal exit drains the same generation while paused',function()
    local a=fixture();local Wire=dofile('mod/Scripts/thermal_wire.lua');local calls,begins,ends=0,0,0
    local nonce='0123456789abcdef0123456789abcdef';a.options.backend=nil
    a.options.driver=Wire.new(function(request)
        calls=calls+1
        if request=='ZTW1 HELLO'then return '{"nonce":"'..nonce..'","seq":0,"result":[true]}'end
        local args={};for token in request:gmatch('%S+')do args[#args+1]=token end
        local result
        if args[6]=='generationBegin'then begins=begins+1;result='[{"contract":"ZoneFPV.ThermalWriter/1","status":"Pending","step":'..begins..'}]'
        elseif args[6]=='generationPrepare'then result='[{"contract":"ZoneFPV.ThermalWriter/1","status":"Pending","step":'..begins..',"prepareOnly":false}]'
        else check(args[6]=='generationEnd');ends=ends+1;result='[true]'end
        return '{"nonce":"'..nonce..'","seq":'..args[3]..',"result":'..result..'}'
    end,function()return 0x10000,0x20000,0x30000 end)
    a.view=true;check(vision.apply(a.session,3,f.log));a.run(7)
    local backend=a.session.vision.backend;check(begins==1 and backend:status().bootstrapProgress==1)
    a.admitted=false;local prior=calls;a.run(15);check(calls==prior and not a.session.vision.nativeStopping)
    a.admitted=true;a.run(1);check(begins==1 and backend:status().bootstrapProgress==1,'first resumed pump observes preparation boundary only')
    a.run(1);check(begins==2 and backend:status().bootstrapProgress==2 and a.session.vision.backend==backend)
    a.admitted=false;a.run(5);check(vision.stop(a.session,'exit while paused'))
    for i=1,30 do if not vision.pendingExit(a.session)then break end;vision.pump(a.session,i)end
    check(not vision.pendingExit(a.session)and vision.restore(a.session).restored and begins==2 and ends==1 and calls==5,
        'one hello, two Begin, one Prepare and one End; actual calls='..calls)
    check(a.options.driver:ready(),'transport nonce/sequence must survive exact generation cleanup')
end)
test('preparation refusal permits generation cleanup and a second flight',function()
    local a=fixture();a.view=true;check(vision.apply(a.session,3,f.log))
    for i=1,20 do if a.model.state=='begin'then break end;a.run(1) end
    check(a.model.state=='begin')
    a.model.state='unavailable';a.run(1)
    check(vision.nativeStatus(a.session).state=='unavailable')
    check(vision.stop(a.session,'failed preparation'))
    for i=1,8 do
        if not vision.pendingExit(a.session)then break end
        check(vision.nativeStatus(a.session).state~='debt');vision.pump(a.session,i)
    end
    check(vision.restore(a.session).restored);a.start(3)
end)
test('mode change pumps restoration before selecting another backend',function()
    local a=fixture();a.start(3);check(vision.apply(a.session,0,f.log));check(vision.pendingExit(a.session));check(a.model.state=='restore')
    a.run(6);check(a.session.vision==nil and a.model.state=='idle'and a.model.neutralized and a.model.removed)
end)
test('switching a native palette waits for the existing compositor readback',function()
    local a=fixture();a.start(3)
    function a.model:selectMode(mode)self.nextMode=mode;return true end
    local generation=a.session.vision
    check(vision.apply(a.session,4,f.log) and a.model.nextMode==4)
    check(not vision.applied(a.session,4) and not a.stops and a.session.vision==generation)
    a.model.mode=4
    check(vision.applied(a.session,4) and a.starts==1)
end)
test('ordinary exit exposes pending cleanup and acknowledges both neutralization and row removal',function()
    local a=fixture();a.start(3);check(vision.stop(a.session,'exit'));check(vision.pendingExit(a.session))
    vision.pump(a.session,1);check(vision.pendingExit(a.session));vision.pump(a.session,2);check(not vision.pendingExit(a.session))
    local report=vision.restore(a.session);check(report.restored and a.session.vision==nil)
end)
test('context abandonment performs no saved-scope query and reports debt',function()
    local a=fixture();a.start(3);local reads=a.scopeReads;vision.abandon(a.session)
    check(a.scopeReads==reads and a.session.vision==nil and a.abandons==1)
    check(a.session.nativeVisionDebt and a.session.nativeVisionDebt.state=='active')
end)
test('process wire singleton survives clean generations without another HELLO',function()
    local a=fixture();a.start(3);local driver=a.options.driver;vision.stop(a.session,'mode');vision.pump(a.session,1);vision.pump(a.session,2);vision.restore(a.session)
    check(vision.apply(a.session,4,f.log));a.run(20);check(a.model.state=='active'and a.options.driver==driver and a.starts==2)
end)
test('first native failure per opcode is bounded and wrapper preserves exact return arity',function()
    local a=fixture();a.options.driver.dispatch=function()return false,{opcode=11,providerStatus=12},nil,7 end;a.start(3)
    local logs={};a.session.vision.log=function(text)logs[#logs+1]=text end
    for _=1,2 do local r=table.pack(a.dispatch('componentCapture',{}));check(r.n==4 and r[1]==false and r[2].providerStatus==12 and r[3]==nil and r[4]==7)end
    check(#logs==1 and logs[1]:find('componentCapture',1,true)and logs[1]:find('providerStatus=12',1,true))
end)
test('nested field failure logs once per action and generation without changing result arity',function()
    local a=fixture();local failure={ok=false,reason='component_field:status=11;host=0\n\0'..string.rep('x',200),owned=5}
    a.options.driver.dispatch=function()return failure,nil,7,nil end;a.start(3)
    local logs={};local function log(text)if text:find('Vision: native componentFields action=',1,true)==1 then logs[#logs+1]=text end end
    a.session.vision.log=log
    for _,action in ipairs({'arm','arm','release','release'})do
        local r=table.pack(a.dispatch('componentFields',{},'thermal-1','c1',action,action=='arm'and 241 or 0))
        check(r.n==4 and r[1]==failure and r[2]==nil and r[3]==7 and r[4]==nil,'nested diagnostics changed exact values or nil arity')
    end
    check(#logs==2 and logs[1]:find('action=arm owned=5 reason=component_field:status=11;host=0',1,true))
    check(logs[2]:find('action=release owned=5',1,true))
    for _,text in ipairs(logs)do check(#text<240 and not text:find('[\r\n%z]'),'failure reason must be bounded single-line text')end
    vision.stop(a.session,'next diagnostic generation');vision.pump(a.session,1);vision.pump(a.session,2);check(vision.restore(a.session).restored)
    check(vision.apply(a.session,4,log));a.run(20);check(a.model.state=='active')
    local r=table.pack(a.dispatch('componentFields',{},'thermal-2','c2','arm',242))
    check(r.n==4 and r[1]==failure and #logs==3,'same action must log again only for the new generation')
end)
test('field diagnostics use raw scalars and successes or unknown actions do not log',function()
    local a=fixture();local touched=0;local opaque=setmetatable({},{__tostring=function()error('opaque scalar conversion')end})
    local result=setmetatable({ok=true},{__index=function()touched=touched+1;error('result getter')end})
    a.options.driver.dispatch=function()return result,false,nil,'tail',nil end;a.start(3)
    local logs={};a.session.vision.log=function(text)logs[#logs+1]=text end
    local function dispatch(action)
        local r=table.pack(a.dispatch('componentFields',{},'thermal-1','c1',action,241))
        check(r.n==5 and r[1]==result and r[2]==false and r[3]==nil and r[4]=='tail'and r[5]==nil)
    end
    dispatch('arm');check(#logs==0 and touched==0,'successful result must not inspect diagnostic fields')
    result=setmetatable({ok=false,reason=opaque,owned=opaque},{__index=function()touched=touched+1;error('result getter')end})
    dispatch('unknown');check(#logs==0)
    dispatch('arm');check(#logs==1 and logs[1]:find('owned=unknown reason=unavailable',1,true)and touched==0)
    for _,owned in ipairs({-1,8,1.5,0/0,math.huge})do result.owned=owned;dispatch('arm')end
    check(#logs==1,'malformed scalar changes cannot expand the per-action log bound')
end)
test('throwing diagnostic log cannot change native result values or repeat an action log',function()
    local a=fixture();local result={ok=false,reason='component_field:status=9;host=0',owned=7}
    a.options.driver.dispatch=function()return result,nil,false,nil end;a.start(3)
    local calls=0;a.session.vision.log=function()calls=calls+1;error('log sink failed')end
    for _=1,2 do
        local r=table.pack(a.dispatch('componentFields',{},'thermal-1','c1','release',0))
        check(r.n==4 and r[1]==result and r[2]==nil and r[3]==false and r[4]==nil)
    end
    check(calls==1,'failed logging must remain bounded')
    a.options.driver.dispatch=function()return false,nil,'tail',nil end
    local r=table.pack(a.dispatch('componentCapture',{}))
    check(r.n==4 and r[1]==false and r[2]==nil and r[3]=='tail'and r[4]==nil and calls==2)
end)
test('actual Wire and Backend cancel before first Begin without invented native cleanup',function()
    local a=fixture();local calls=0;local Wire=dofile('mod/Scripts/thermal_wire.lua')
    a.options.backend=nil
    a.options.driver=Wire.new(function(request)
        calls=calls+1;check(request=='ZTW1 HELLO','pre-Begin cancellation must never dispatch generationEnd')
        return '{"nonce":"0123456789abcdef0123456789abcdef","seq":0,"result":[true]}'
    end,function()return 0x10000,0x20000,0x30000 end)
    check(vision.apply(a.session,3,f.log));a.view=true;a.run(6)
    local g=a.session.vision;check(g.backendStarted and g.nativeStage=='pump'and g.backend:status().state=='begin'and calls==1)
    vision.stop(a.session,'cancel before Begin');vision.pump(a.session,1)
    check(not vision.pendingExit(a.session)and vision.restore(a.session).restored and calls==1)
end)
test('native active updates pump once even when bounded discovery has work',function()
    local a=fixture();fieldComponent(a,{name='NPC:HeadMesh',assetName='/Game/SK_Clothing.SK_Clothing'})
    a.start(3);local before=a.steps
    a.run(12);check(a.steps-before==12,'discovery must not consume alternate RPC-pump updates')
    vision.stop(a.session,'test cleanup');a.run(3);check(not vision.pendingExit(a.session))
end)
test('ancestor helper names do not reject current face hands or mixed head geometry',function()
    local a=fixture();local rows={
        fieldComponent(a,{name='World:WeaponHairHelperNPC.HeadMesh',assetName='/Game/GroomHelpers/SK_Clothing.SK_Clothing'}),
        fieldComponent(a,{name='World:GlassLensNPC.HandsMesh',assetName='/Game/Characters/SK_Uniform.SK_Uniform'}),
        fieldComponent(a,{name='NPC:HeadMesh',assetName='/Game/Characters/SK_Head_Hair.SK_Head_Hair'}),
        fieldComponent(a,{name='NPC:Body',assetName='/Game/Characters/SK_Body_Hair.SK_Body_Hair'})}
    a.start(3);a.run(700);check(#a.offers==4,'all four genuine owned skinned components must be offered')
    for i,row in ipairs(rows)do check(offered(a,row.mesh).tier==(i==3 and'skin'or'clothing'));untouched(row)end
    vision.stop(a.session,'cleanup');a.run(3);check(not vision.pendingExit(a.session))
end)
test('specific clothing coverings and identified static skin admit while optical shells remain excluded',function()
    local a=fixture()
    local glove=fieldComponent(a,{name='NPC:HandsMesh',assetName='/Game/SK_LeatherGloves.SK_LeatherGloves'})
    local jacket=fieldComponent(a,{name='NPC:HeadMesh',assetName='/Game/SK_Jacket.SK_Jacket'})
    local static=fieldComponent(a,{renderer='static',name='NPC:FaceMesh',assetName='/Game/SM_Unknown.SM_Unknown'})
    local optical=fieldComponent(a,{name='NPC:HeadMesh',assetName='/Game/SK_EyeOcclusion.SK_EyeOcclusion'})
    a.start(3);a.run(700);check(#a.offers==3)
    check(offered(a,glove.mesh).tier=='clothing'and offered(a,jacket.mesh).tier=='clothing')
    check(offered(a,static.mesh).tier=='skin'and not offered(a,optical.mesh));for _,row in ipairs({glove,jacket,static,optical})do untouched(row)end
    vision.stop(a.session,'cleanup');a.run(3)
end)
test('explicit whole human body ful and suit assets stay clothed on a Head attachment',function()
    local a=fixture();local rows={}
    for _,name in ipairs({'Body','Ful','Suit','GasMask'})do rows[#rows+1]=fieldComponent(a,{name='NPC:HeadMesh',assetName='/Game/SK_'..name..'.SK_'..name})end
    local skin=fieldComponent(a,{name='NPC:HeadMesh',assetName='/Game/SK_Unknown.SK_Unknown'})
    a.start(3);a.run(900);check(#a.offers==5)
    for i,row in ipairs(rows)do check(offered(a,row.mesh).tier==(i==4 and'gear'or'clothing'));untouched(row)end
    check(offered(a,skin.mesh).tier=='skin');untouched(skin)
end)
test('same exact actor and root survives scanner table replacement without losing coverage',function()
    local a=fixture();local row=fieldComponent(a,{name='NPC:HeadMesh',assetName='/Game/SK_Head.SK_Head'})
    a.start(3);a.run(180);local g=a.session.vision;local tracked=g.actors[row.entry.actor:GetAddress()]
    check(tracked and offered(a,row.mesh));local root=tracked.root;local old=row.entry;local replacement={}
    for k,v in pairs(old)do replacement[k]=v end;old.expired=true;replacement.expired=false
    for i,value in ipairs(a.session.worldExperiments.entries)do if value==old then a.session.worldExperiments.entries[i]=replacement end end
    a.session.worldExperiments.byAddress={[root.identity.address]=replacement}
    -- Root validity precedes metadata replacement, even with an expired old
    -- scanner alias. No component identity or native token is adopted here.
    a.run(180);check(g.actors[replacement.actor:GetAddress()]==tracked and tracked.root==root and tracked.entry==replacement and root.entry==replacement)
    check(not a.retiredRoot and not a.retiredComponents and #a.offers==1)
    for _,record in ipairs(g.meshOrder)do if record.ownership.root==root then check(record.entry==replacement)end end
    untouched(row);vision.stop(a.session,'test exit');a.run(3)
end)
test('a single departed component requests local cleanup without revoking live sibling root',function()
    local a=fixture();local row=fieldComponent(a,{name='NPC:HeadMesh',assetName='/Game/SK_Head.SK_Head'})
    a.start(3);a.run(180);local g=a.session.vision;local record=offered(a,row.mesh).record
    record.retiring=true;record.nextAudit=0;a.run(100)
    check(a.retiredComponents and a.retiredComponents[1]==record and not a.retiredRoot,'ordinary component retirement cannot retire the NPC root')
    untouched(row);vision.stop(a.session,'test exit');a.run(3)
end)
test('changed actual root rejects scanner refresh and still retires the old generation',function()
    local a=fixture();local row=fieldComponent(a,{name='NPC:HeadMesh',assetName='/Game/SK_Head.SK_Head'})
    a.start(3);a.run(180);local tracked=a.session.vision.actors[row.entry.actor:GetAddress()];local oldRoot=tracked.root
    local root=f.object();function root:GetOwner()return row.entry.actor end;function root:GetWorld()return row.entry.actor:GetWorld()end
    row.entry.actor.RootComponent=root
    local replacement={};for k,v in pairs(row.entry)do replacement[k]=v end
    row.entry.expired=true;replacement.expired=false;a.session.worldExperiments.entries={replacement}
    a.session.worldExperiments.byAddress={[oldRoot.identity.address]=replacement};a.run(160)
    check(a.retiredRoot==oldRoot,'changed native root must retain whole-generation revocation')
    untouched(row);vision.stop(a.session,'test exit');a.run(3)
end)
test('one native body discovery phase immediately offers its part without deferred metadata or mesh work',function()
    local a=fixture();a.start(3)
    local body=fieldComponent(a,{x=100,name='NearNPC:CharacterMesh0',assetName='/Game/SK_ful_near.SK_ful_near'})
    body.entry.actor.RootComponent=body.mesh
    local rows,components={body},{body.mesh};local metadata={}
    for index=1,11 do
        local row=fieldComponent(a,{x=100,type=3,actor=body.entry.actor,name='NearNPC:Cloth'..index,assetName='/Game/SK_clo_near.SK_clo_near'})
        row.mesh.parent=body.mesh;rows[#rows+1]=row;components[#components+1]=row.mesh
        local name=row.asset.GetFullName
        row.asset.GetFullName=function(self)metadata[self]=(metadata[self]or 0)+1;return name(self)end
    end
    body.entry.actor.agent=true
    function body.entry.actor:K2_GetComponentsByClass()return components end
    local steps,arrays=vision.WORK_STEPS,vision.ARRAY_QUERIES
    vision.WORK_STEPS=1;vision.ARRAY_QUERIES=1
    local firstAt,allAt
    for frame=1,24 do
        a.run(1)
        if offered(a,body.mesh)and not firstAt then firstAt=frame end
        if #a.offers==12 then allAt=frame;break end
    end
    vision.WORK_STEPS,vision.ARRAY_QUERIES=steps,arrays
    print('TRACE native12part pure offers first_update='..tostring(firstAt)..' complete_update='..tostring(allAt)
        ..' offered_after_run='..#a.offers..' cap=1phase/update; native writes not modeled')
    check(firstAt==1 and allAt and allAt<=18,
        'one12partNPC must enter the pure offer queue within18single-phase updates, rather than3phases per component')
    for _,row in ipairs(rows)do
        local offer=assert(offered(a,row.mesh));check(offer.record.busy~=true and offer.record.capturing==nil)
        if row~=body then check(metadata[row.asset]==1,'initial native classification must not reread its just-proved asset name')end
        untouched(row)
    end
    check(a.session.vision.workSteps<=1 and a.session.vision.arrayQueries<=1)
end)

test('an existing nearby native part can request rearm while new-area body discovery remains unfinished',function()
    local a=fixture();local body=fieldComponent(a,{x=100,name='ExistingNPC:CharacterMesh0',assetName='/Game/SK_ful_existing.SK_ful_existing'})
    a.start(3);a.run(100);local record=assert(offered(a,body.mesh)).record
    local incoming={}
    for index=1,40 do incoming[index]=fieldComponent(a,{x=4000+index*10,name='ArrivingNPC:CharacterMesh0',assetName='/Game/SK_ful_arriving.SK_ful_arriving'})end
    local steps,arrays=vision.WORK_STEPS,vision.ARRAY_QUERIES
    vision.WORK_STEPS=1;vision.ARRAY_QUERIES=1;record.nextAudit=math.huge;a.run(4)
    check(a.session.vision.initialScans>0,'actual scanner must hold a live initial body backlog')
    record.nextAudit=0;local requestedAt,pendingAt
    local audit=a.model.auditComponent
    a.model.auditComponent=function(self,row,tier,distance)
        if row==record and not requestedAt then requestedAt=a.frames;pendingAt=a.session.vision.initialScans end
        return audit(self,row,tier,distance)
    end
    local started=a.frames
    for _=1,16 do a.run(1);if requestedAt then break end end
    vision.WORK_STEPS,vision.ARRAY_QUERIES=steps,arrays
    print('TRACE native existing-part rearm request updates='..tostring(requestedAt and requestedAt-started)..' body_backlog='..tostring(pendingAt))
    check(requestedAt and requestedAt-started<=8 and pendingAt>0,
        'new streamed bodies cannot globally suppress rearm requests for an existing nearby component')
    check(#a.offers<41,'existing part rearm must not wait for the whole new crowd')
    untouched(body);for _,row in ipairs(incoming)do untouched(row)end
end)

test('late modular parts of an existing nearby NPC are rediscovered while other initial scans remain queued',function()
    local a=fixture();local body=fieldComponent(a,{x=100,name='ExistingNPC:CharacterMesh0',assetName='/Game/SK_ful_existing.SK_ful_existing'})
    body.entry.actor.RootComponent=body.mesh;body.entry.actor.agent=true
    local components={body.mesh};function body.entry.actor:K2_GetComponentsByClass()return components end
    a.start(3);a.run(100)
    local part=fieldComponent(a,{x=100,type=3,actor=body.entry.actor,name='ExistingNPC:LateWaist',assetName='/Game/SK_clo_waist.SK_clo_waist'})
    part.mesh.parent=body.mesh;components[2]=part.mesh
    local incoming={};for index=1,40 do incoming[index]=fieldComponent(a,{x=4000+index*10,name='IncomingNPC:CharacterMesh0',assetName='/Game/SK_ful_incoming.SK_ful_incoming'})end
    local steps,arrays=vision.WORK_STEPS,vision.ARRAY_QUERIES;vision.WORK_STEPS=1;vision.ARRAY_QUERIES=1
    local g=a.session.vision;local tracked=g.actors[body.entry.actor:GetAddress()];tracked.nextScan=math.huge;a.run(4)
    check(g.initialScans>0);tracked.nextScan=0
    local offeredAt,pendingAt
    for update=1,40 do a.run(1);if offered(a,part.mesh)then offeredAt=update;pendingAt=g.initialScans;break end end
    vision.WORK_STEPS,vision.ARRAY_QUERIES=steps,arrays
    print('TRACE native late-waist offer updates='..tostring(offeredAt)..' other_body_backlog='..tostring(pendingAt))
    check(offeredAt and offeredAt<=24 and pendingAt>0,'a completed nearby NPC cannot lose its late-part refresh behind unrelated initial bodies')
    untouched(body);untouched(part);for _,row in ipairs(incoming)do untouched(row)end
end)

test('actual backend rearms an externally disabled nearby field during an unfinished new-area scan without a mode cycle',function()
    ZONEFPV_THERMAL_BACKEND_FIXTURE_ONLY=true
    local backendFixture=dofile('tools/thermal-material/prototype/thermal_backend_test.lua')
    ZONEFPV_THERMAL_BACKEND_FIXTURE_ONLY=nil
    local n=backendFixture.fixture(true,true);n.ready.componentFieldsBatch=true
    local oldIdentity,oldMatches=n.identity,n.matches
    n.identity=function(object)
        if type(object.GetAddress)=='function'then
            return {address=object:GetAddress(),class=object:GetClass():GetAddress(),serial=object:GetAddress()+1000,name=object:GetFName(),object=object}
        end
        return oldIdentity(object)
    end
    n.matches=function(id,object)
        if object and type(object.GetAddress)=='function'then
            if not object:IsValid()then return false end
            local actual=n.identity(object)
            return id and id.address==actual.address and id.class==actual.class and id.serial==actual.serial and id.name==actual.name
        end
        return oldMatches(id,object)
    end
    local a=fixture();n.scope.session=a.session;a.options.scope=function(s)if s==a.session and a.view then return n.scope end end
    a.options.driver.dispatch=function(_,...)return n.dispatch(...)end
    a.options.backend=function(dispatch)
        n.backend=dofile('mod/Scripts/thermal_backend.lua').new(dispatch,{cooperative=true,fieldOnly=true,clock=function()return 0 end})
        return n.backend
    end
    local function native(row,label)
        local mesh=row.mesh;mesh.CustomDepthStencilWriteMask=4;mesh.CustomDepthStencilValue=18;mesh.bRenderCustomDepth=false
        local handle='component-'..mesh:GetAddress()
        n.proofs[handle]={identity=n.identity(mesh),owner=n.identity(row.entry.actor),root=label,rootToken=label,world='world-1',path={},nativeToken=handle}
    end
    local body=fieldComponent(a,{x=100,name='ExistingNPC:CharacterMesh0',assetName='/Game/SK_ful_existing.SK_ful_existing'})
    native(body,'existing-root');a.view=true;check(vision.apply(a.session,3,f.log));a.run(100)
    check(n.backend:status().active and body.mesh.bRenderCustomDepth and body.mesh.CustomDepthStencilValue==242,'actual backend must initially arm all three native fields')
    local record=a.session.vision.meshes[body.mesh:GetAddress()];check(record and record.nativeComponent)
    local incoming={}
    for index=1,40 do
        local row=fieldComponent(a,{x=4000+index*10,name='ArrivingNPC:CharacterMesh0',assetName='/Game/SK_ful_arriving.SK_ful_arriving'})
        incoming[index]=row;native(row,'incoming-root-'..index)
    end
    local steps,arrays=vision.WORK_STEPS,vision.ARRAY_QUERIES
    vision.WORK_STEPS=1;vision.ARRAY_QUERIES=1;record.nextAudit=math.huge;a.run(4)
    check(a.session.vision.initialScans>0);body.mesh.bRenderCustomDepth=false;record.nextAudit=0
    local repairedAt,pendingAt
    for update=1,30 do
        a.run(1)
        if body.mesh.bRenderCustomDepth then repairedAt=update;pendingAt=a.session.vision.initialScans;break end
    end
    vision.WORK_STEPS,vision.ARRAY_QUERIES=steps,arrays
    print('TRACE actualBackend external flag rearm updates='..tostring(repairedAt)..' body_backlog='..tostring(pendingAt)..'; injected native field ledger, no GPU claim')
    check(repairedAt and repairedAt<=16 and pendingAt>0,
        'actual queued audit must repair lost physical flags before the new crowd finishes, without GreenHot/WhiteHot or flight restart')
    check(body.mesh.CustomDepthStencilValue==242 and n.backend:status().active)
    untouched(body);for _,row in ipairs(incoming)do untouched(row)end
end)

test('native audit scheduling rejection stays deferred and retries without a false healthy admission',function()
    local a=fixture();local body=fieldComponent(a,{x=100,name='NPC:CharacterMesh0',assetName='/Game/SK_ful_body.SK_ful_body'})
    a.start(3);a.run(100);local g=a.session.vision;local record=assert(offered(a,body.mesh)).record
    local tracked=g.actors[body.entry.actor:GetAddress()];tracked.nextScan=math.huge;record.nextAudit=0;g.workTurn=2
    local attempts=0;local audit=a.model.auditComponent
    a.model.auditComponent=function(self,row,tier,distance)
        if row==record then attempts=attempts+1;if attempts==1 then return false,'phase pending'end end
        return audit(self,row,tier,distance)
    end
    local steps=vision.WORK_STEPS;vision.WORK_STEPS=1;a.run(1)
    check(attempts==1 and record.nativeAuditDeferred and record.nextAudit-g.now<.051,'rejected enqueue is deferred, not a successful native readback')
    for _=1,8 do a.run(1);if attempts>=2 then break end end
    vision.WORK_STEPS=steps
    check(attempts==2 and record.nativeAuditDeferred==nil and record.nativeComponent,'same component retries through the original backend path')
    untouched(body)
end)

test('native audit proves the current exact owner before renderer getters and retires a transferred leaf',function()
    local a=fixture();local body=fieldComponent(a,{x=100,name='NPC:CharacterMesh0',assetName='/Game/SK_ful_body.SK_ful_body'})
    a.start(3);a.run(100);local g=a.session.vision;local record=assert(offered(a,body.mesh)).record
    local tracked=g.actors[body.entry.actor:GetAddress()];tracked.nextScan=math.huge;record.nextAudit=0;g.workTurn=2
    local foreign=f.object();function foreign:GetWorld()return a.session.world end;body.mesh.owner=foreign
    local reads=0;function body.mesh:GetSkinnedAsset()reads=reads+1;error('transferred renderer cannot be queried by old audit')end
    local steps=vision.WORK_STEPS;vision.WORK_STEPS=1;a.run(4);vision.WORK_STEPS=steps
    check(reads==0,'old exact owner must be checked before renderer metadata getters')
    local retired=false;for _,row in ipairs(a.retiredComponents or{})do retired=retired or row==record end
    check(retired,'transferred discovery must retain leased cleanup rather than perpetually audit a stale owner')
    untouched(body)
end)

test('an outstanding native phase parks old cleanup jobs without consuming the new-area discovery loop',function()
    local a=fixture();local old=fieldComponent(a,{x=100,name='OldNPC:CharacterMesh0',assetName='/Game/SK_ful_old.SK_ful_old'})
    a.start(3);a.run(100);local g=a.session.vision;local record=assert(offered(a,old.mesh)).record
    record.retiring=true;record.busy=true;g.cleanupWork={{kind='restore',record=record,slots={},index=1}}
    local pending=true;local attempts=0;local status=a.model.status
    a.model.status=function(self)local value=status(self);value.logicalPhasePending=pending;return value end
    local retire=a.model.retireComponent
    a.model.retireComponent=function(self,row,reason)attempts=attempts+1;if pending then return false,'logical phase pending'end;return retire(self,row,reason)end
    local body=fieldComponent(a,{x=200,name='NewNPC:CharacterMesh0',assetName='/Game/SK_ful_new.SK_ful_new'})
    body.entry.actor.RootComponent=body.mesh;body.entry.actor.agent=true
    local part=fieldComponent(a,{x=200,type=3,actor=body.entry.actor,name='NewNPC:Waist',assetName='/Game/SK_clo_waist.SK_clo_waist'})
    part.mesh.parent=body.mesh;function body.entry.actor:K2_GetComponentsByClass()return {body.mesh,part.mesh}end
    local offeredAt
    for update=1,6 do a.run(1);if offered(a,part.mesh)then offeredAt=update;break end end
    print('TRACE outstanding native phase new outfit offered_update='..tostring(offeredAt)..' rejected_cleanup_attempts='..attempts)
    check(offeredAt and offeredAt<=2 and attempts==0,'pure pending-phase status must park unsafe cleanup admission without blocking fresh modular discovery')
    check(record.busy and g.meshes[record.id]==record,'the old exact cleanup transaction stays owned while parked')
    pending=false;a.run(20);check(attempts>0 and g.meshes[record.id]==nil,'safe phase boundary resumes the same cleanup record')
    untouched(old);untouched(body);untouched(part)
end)

test('native discovery prefers nearest candidate in its bounded metadata window',function()
    local a=fixture();local rows={}
    for i=1,15 do rows[i]=fieldComponent(a,{x=4000+i*100,name='FarNPC:CharacterMesh0',assetName='/Game/SK_ful_far.SK_ful_far'})end
    local closest=fieldComponent(a,{x=100,name='NearNPC:CharacterMesh0',assetName='/Game/SK_ful_near.SK_ful_near'})
    for i=1,17 do rows[#rows+1]=fieldComponent(a,{x=6000+i*100,name='FarNPC:CharacterMesh0',assetName='/Game/SK_ful_far.SK_ful_far'})end
    a.start(3)
    for _=1,120 do if #a.offers>0 then break end;a.run(1)end
    check(a.offers[1]and a.offers[1].record.mesh==closest.mesh,'scanner insertion order must not put15far bodies ahead of nearest candidate')
    for _,row in ipairs(rows)do untouched(row)end;untouched(closest)
    vision.stop(a.session,'priority cleanup');a.run(3);check(not vision.pendingExit(a.session))
end)

test('initial fullbody component offer carries current record distance and core priority',function()
    local a=fixture();local body=fieldComponent(a,{name='NPC:Body',assetName='/Game/SK_ful_sta.SK_ful_sta',x=2400})
    a.session.flight.p.x=4
    a.start(3);a.run(80)
    local offer=offered(a,body.mesh)
    check(offer and offer.distance==2000^2 and offer.priority==true,
        'mesh phase must take initial queue distance from current record entry before first backend step')
    untouched(body)
end)

test('queued component ordering refreshes from current scanner positions before native work',function()
    local a=fixture();local body=fieldComponent(a,{name='NPC:Body',assetName='/Game/SK_ful_sta.SK_ful_sta',x=1000})
    a.start(3);a.run(80)
    local offer=offered(a,body.mesh);check(offer and offer.record.nativePriority==true,'actual selected fullbody is advisory core priority')
    local record=offer.record;local root=record.ownership.root;local events={}
    a.model.updateComponentDistance=function(_,row,distance,priority)
        events[#events+1]={record=row,distance=distance,priority=priority};return true
    end
    local fresh={};for key,value in pairs(body.entry)do fresh[key]=value end
    fresh.key=root.identity.address;fresh.position={X=1400,Y=0,Z=0}
    a.session.worldExperiments.byAddress={[root.identity.address]=fresh}
    a.session.flight.p.x=10
    local steps=vision.WORK_STEPS;vision.WORK_STEPS=0
    a.run(1);vision.WORK_STEPS=steps
    check(#events==1 and events[1].record==record and events[1].distance==160000 and events[1].priority==true,
        'new scanner table and current camera must update already queued metadata without waiting for a component audit')
    events={};fresh.position.X=25000;steps=vision.WORK_STEPS;vision.WORK_STEPS=0
    a.run(1);vision.WORK_STEPS=steps
    check(#events==1 and events[1].distance==24000^2,'departed distant queue must lose its stale near priority')
    events={};fresh.expired=true;steps=vision.WORK_STEPS;vision.WORK_STEPS=0
    a.run(1);vision.WORK_STEPS=steps;check(#events==0,'expired scanner row grants no advisory refresh')
    fresh.expired=false;fresh.actor=f.object();steps=vision.WORK_STEPS;vision.WORK_STEPS=0
    a.run(1);vision.WORK_STEPS=steps;check(#events==0,'foreign actor alias grants no advisory refresh')
    untouched(body)
end)

test('nearest native outfit continuations do not wait behind all distant core scans',function()
    local a=fixture();local body=fieldComponent(a,{x=100,name='NearNPC:CharacterMesh0',assetName='/Game/SK_ful_near.SK_ful_near'})
    body.entry.actor.RootComponent=body.mesh
    local cloth=fieldComponent(a,{x=100,type=3,actor=body.entry.actor,name='NearNPC:Cloth',assetName='/Game/SK_clo_near.SK_clo_near'})
    cloth.mesh.parent=body.mesh;body.entry.actor.agent=true
    local queries=0;function body.entry.actor:K2_GetComponentsByClass()queries=queries+1;return {body.mesh,cloth.mesh}end
    local far={};for i=1,33 do far[i]=fieldComponent(a,{x=3000+i*100,name='FarNPC:CharacterMesh0',assetName='/Game/SK_ful_far.SK_ful_far'})end
    a.start(3)
    for _=1,120 do if offered(a,cloth.mesh)then break end;a.run(1)end
    check(offered(a,cloth.mesh),'near clothing must enter the existing primary lane')
    local farOffered=0;for _,row in ipairs(far)do if offered(a,row.mesh)then farOffered=farOffered+1 end;untouched(row)end
    check(farOffered<33,'no all-body completion barrier before nearest modular clothing')
    check(queries>=1 and a.session.vision.workSteps<=vision.WORK_STEPS and a.session.vision.arrayQueries<=vision.ARRAY_QUERIES)
    untouched(body);untouched(cloth);vision.stop(a.session,'outfit cleanup');a.run(3)
end)

test('one nearest root discovery overlaps Pending without activation and stop cancels it',function()
    local a=fixture();local body=fieldComponent(a,{x=100,name='NearNPC:CharacterMesh0',assetName='/Game/SK_ful_near.SK_ful_near'})
    body.entry.actor.RootComponent=body.mesh
    local cloth=fieldComponent(a,{x=100,type=3,actor=body.entry.actor,name='NearNPC:Cloth',assetName='/Game/SK_clo_near.SK_clo_near'})
    cloth.mesh.parent=body.mesh;body.entry.actor.agent=true
    function body.entry.actor:K2_GetComponentsByClass()return {body.mesh,cloth.mesh}end
    for i=1,33 do fieldComponent(a,{x=3000+i*100,name='FarNPC:CharacterMesh0',assetName='/Game/SK_ful_far.SK_ful_far'})end
    local step=a.model.step;a.model.step=function(self)if self.state=='begin'then a.steps=a.steps+1 else return step(self)end end
    a.view=true;check(vision.apply(a.session,3,f.log));a.run(80)
    local g=a.session.vision;check(a.model.state=='begin'and not g.nativeActivated and not a.activates)
    check(g.actorCount==1 and #a.offers==2 and offered(a,body.mesh)and offered(a,cloth.mesh),'bootstrap warms one bounded root, not all33bodies')
    check(a.component.PostProcessBlendWeight==.37,'queued discovery grants no compositor ownership')
    a.admitted=false;local before=#a.offers;local steps=a.steps;a.run(10);check(#a.offers==before and a.steps==steps,'resource denial parks both preparation and RPC pump')
    check(vision.stop(a.session,'cancel warm discovery'));a.run(3);check(not vision.pendingExit(a.session))
    untouched(body);untouched(cloth)
end)

local function preparedWireFixture()
    local a=fixture();local Wire=dofile('mod/Scripts/thermal_wire.lua');local nonce='0123456789abcdef0123456789abcdef'
    local trace={progress=0,begun=false,frames={},calls=0};a.options.backend=nil
    a.options.driver=Wire.new(function(request)
        trace.calls=trace.calls+1
        if request=='ZTW1 HELLO'then return '{"nonce":"'..nonce..'","seq":0,"result":[true]}'end
        local args={};for token in request:gmatch('%S+')do args[#args+1]=token end
        local op=args[6];local frame=a.frames or 0;local row=trace.frames[frame]or{prepare=0,begin=0};trace.frames[frame]=row
        local result
        if op=='generationBegin'then trace.begun=true;row.begin=row.begin+1;trace.progress=math.min(65,trace.progress+1)
            result='[{"contract":"ZoneFPV.ThermalWriter/1","status":"Pending","step":'..trace.progress..'}]'
        elseif op=='generationPrepare'then
            check(trace.begun,'read-only preparation cannot invent native generation');row.prepare=row.prepare+1
            local eligible=trace.progress<65
            if trace.firstFalse and not trace.sentFalse then trace.sentFalse=true;eligible=false
            elseif not trace.stall then trace.progress=math.min(65,trace.progress+4);eligible=trace.progress<65 end
            if trace.onPrepare then trace.onPrepare(a,trace)end
            result='[{"contract":"ZoneFPV.ThermalWriter/1","status":"Pending","step":'..trace.progress..',"prepareOnly":'..tostring(eligible)..'}]'
        else check(op=='generationEnd','no constructor/field/camera RPC before actual readiness');result='[true]'end
        return '{"nonce":"'..nonce..'","seq":'..args[3]..',"result":'..result..'}'
    end,function()return 0x10000,0x20000,0x30000 end)
    a.view=true;check(vision.apply(a.session,3,f.log));return a,trace
end

test('actual Wire single pump batches65coldunits without extra writer or preparation RPCs',function()
    for _,fps in ipairs({30,50})do
        local a,t=preparedWireFixture();local pumps=0
        while t.progress<65 and pumps<35 do a.run(1);pumps=pumps+1 end
        check(t.progress==65 and pumps<=27,'four native cold units advance on the original pump')
        local prepares=0;for _,row in pairs(t.frames)do check(row.prepare+row.begin<=1,'one total RPC per EngineTick');prepares=prepares+row.prepare end
        check(prepares==16 and not a.session.vision.nativeActivated and not a.activates,'Pending never invents Ready')
        print('TRACE modeled cold65 fps='..fps..' total_pumps='..pumps..' preparation_rpc='..prepares..' scheduling_seconds='..pumps/fps)
        check(vision.stop(a.session,'single-pump cleanup'));a.run(50);check(not vision.pendingExit(a.session))
    end
end)

test('scope admission costing over1ms still permits the single scheduled preparation RPC',function()
    local prior=vision.clock;local elapsed=0;vision.clock=function()return elapsed end
    local a,t=preparedWireFixture()
    local originalScope=a.options.scope
    a.options.scope=function(...)elapsed=elapsed+.0012;return originalScope(...)end
    a.options.admit=function()elapsed=elapsed+.0012;return a.admitted end
    a.run(30);check(t.progress==65,'expensive scope/resource callbacks cannot consume a separate burst allowance')
    for _,row in pairs(t.frames)do check(row.prepare+row.begin<=1)end
    vision.clock=prior;check(vision.stop(a.session,'costed preparation cleanup'));a.run(50)
    local b,u=preparedWireFixture();u.stall=true;b.run(20)
    check(u.progress==1 and not b.session.vision.nativeActivated,'equal Pending pauses without readiness')
    for _,row in pairs(u.frames)do check(row.prepare+row.begin<=1)end
    check(vision.stop(b.session,'stalled prepare cleanup'));b.run(50)
end)

test('single scheduled preparation renews scope resources and cancels without saved authority',function()
    for _,lost in ipairs({'resources','scope'})do
        local a,t=preparedWireFixture();local once=false
        t.onPrepare=function(current)if not once then once=true;if lost=='resources'then current.admitted=false else current.view=false end end end
        a.run(18);check(once)
        local total=0;for _,row in pairs(t.frames)do total=total+row.prepare;check(row.prepare+row.begin<=1)end;check(total==1)
        local calls=t.calls;a.run(5);check(t.calls==calls,'denied evidence parks the original pump too')
        if lost=='resources'then check(vision.stop(a.session,'resource pause cleanup'));a.run(50);check(not vision.pendingExit(a.session))
        else check(a.session.nativeVisionDebt and not a.session.vision)end
    end
end)

test('false preparation boundary selects ordinary Begin only on the following pump',function()
    local a,t=preparedWireFixture();t.firstFalse=true;a.run(32)
    check(t.sentFalse and t.progress==65,'temporary View boundary can reopen preparation through Begin')
    local prepares,begins=0,0;for _,row in pairs(t.frames)do check(row.prepare+row.begin<=1);prepares=prepares+row.prepare;begins=begins+row.begin end
    check(prepares>=16 and begins>=2 and not a.session.vision.nativeActivated)
    check(vision.stop(a.session,'temporary boundary cleanup'));a.run(50)
end)

test('stop during preparation callback cannot schedule a second request in that pump',function()
    local a,t=preparedWireFixture();local stopped=false
    t.onPrepare=function()if not stopped then stopped=true;check(vision.stop(a.session,'preparation callback stop'))end end
    a.run(40);check(stopped and not vision.pendingExit(a.session))
    for _,row in pairs(t.frames)do check(row.prepare+row.begin<=1)end
    check(not a.activates)
end)

print('PASS '..passed..' dedicated vision integration contracts; real discovery, injected native backend only')
