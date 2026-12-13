-- Camera-local experimental sensors. Palette work is bounded and target meshes
-- come from the existing streaming cache; no periodic global object searches.
local here=debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])')
local modes=dofile(here..'vision_modes.lua')
local M={assets=dofile(here..'vision_asset_specs.lua'),clock=os.clock,modes=modes,
    MAX_ACTORS=96,MAX_WORK_SCANS=192,MAX_MESHES=512,MAX_COMPONENTS=256,MAX_SLOTS=128,MAX_PINS=2048,MAX_TARGET_MIDS=128,RANGE_CM=10000,
    WORK_STEPS=16,WORK_SECONDS=.001,ARRAY_QUERIES=1,MAX_CORE_PROBES=8,SUSPEND_SECONDS=1}
M.needsTargets=modes.needsTargets
local assetLoader=dofile(here..'asset_loader.lua').new()
local parts=dofile(here..'vision_parts.lua')
local surfaces=dofile(here..'thermal_surface.lua')
local stencilFields=dofile(here..'thermal_stencil_fields.lua')
local nativeAssets={
    '/ZoneFPVThermal/Thermal/M_PP_ThermalStencilComposite.M_PP_ThermalStencilComposite',
    '/ZoneFPVThermal/Thermal/M_ThermalEncoder.M_ThermalEncoder',
    '/ZoneFPVThermal/Thermal/BP_ThermalRetentionHolder.BP_ThermalRetentionHolder_C',
}
local nativeConfig
local rpcTimingOps={generationBegin=true,generationPrepare=true,generationEnd=true,generationQuarantine=true,
    componentCapture=true,componentCaptureBatch=true,componentFields=true,componentFieldsBatch=true,componentCurrent=true,
    componentRetire=true,componentSettleExtinct=true,componentRead=true,componentInvoke=true,componentReplaceField=true,componentReplaceMaterial=true,
    camera=true,holderSnapshot=true,holderTransact=true,materialCreateAndHold=true,materialConfigure=true,neutralizeEncoder=true,
    identityCandidate=true,identityCurrent=true,materialCandidate=true}
local function recordRpcTiming(g,op,before,after)
    if not g or not rpcTimingOps[op]or type(before)~='number'or type(after)~='number'
        or before~=before or after~=after or math.abs(before)==math.huge or math.abs(after)==math.huge or after<before then return end
    local elapsed=math.min(after-before,60)
    local stats=g.nativeRpcTiming or{calls=0,total=0,maximum=0,maximumOp='none',ops={}};g.nativeRpcTiming=stats
    stats.calls=math.min(stats.calls+1,1000000);stats.total=math.min(stats.total+elapsed,3600)
    if elapsed>stats.maximum then stats.maximum=elapsed;stats.maximumOp=op end
    local row=stats.ops[op]or{calls=0,total=0,maximum=0};stats.ops[op]=row
    row.calls=math.min(row.calls+1,1000000);row.total=math.min(row.total+elapsed,3600);row.maximum=math.max(row.maximum,elapsed)
end
function M.configureThermal(options)
    assert(type(options)=='table'and type(options.root)=='string'and type(options.scope)=='function'
        and type(options.admit)=='function','native thermal scope/resource ports required')
    nativeConfig=options;M.nativeConfigured=true -- configuration only; no loadlib/asset/native call
end
function M.dedicated(mode,s)
    return nativeConfig~=nil and modes.needsTargets(mode) and not (s and s.compatibleThermal)
end
function M.usesStencil(mode,s)
    return M.dedicated(mode,s) or modes.needsTargets(mode) and s and s.reflectedThermalRequested
end
function M.nativeStatus(s)local g=s and s.vision
    if g and g.native then
        -- A process-reused backend may still describe an older abandoned
        -- generation after start() rejects this request. Only an accepted
        -- start can supply this generation's status; otherwise the caller
        -- must see its own terminal startup failure immediately.
        local status=g.backendStarted and g.backend and g.backend:status()or{state=g.nativeStage,reason=g.reason}
        status.stage=g.nativeStage;status.assetIndex=g.assetIndex
        status.assetsReady=math.min((g.assetIndex or 1)-1,3)
        if g.nativeWaitKind and g.nativeStage~='unavailable'then status.state='waiting_'..g.nativeWaitKind;status.reason=g.nativeWaitReason;status.admission=g.nativeWaitSample end
        if g.nativeDebt then status.state='debt';status.reason=g.reason end
        return status
    end
end
function M.pendingExit(s)
    local g=s and s.vision;return g~=nil and g.native==true and not g.cleanupDone
end
function M.applied(s,mode)
    local g=s and s.vision
    if mode==0 then return g==nil end
    if not g or g.mode~=mode or g.nativeStopping or g.legacyStopping then return false end
    if g.native then
        local status=g.backendStarted and g.backend and g.backend:status()
        return status~=nil and status.active==true and status.mode==mode and not status.palettePending
    end
    return g.activeMode==mode and not g.pending
end
local function clearChildSamples(job)
    for _=1,16 do
        if not job then break end
        job.nearChildRoots=nil;job.nearChildSeen=nil;job.nearChildRoot=nil;job.nearChildIdentity=nil;job.nearChildCursorRecord=nil
        job=job.parent
    end
end
function M.stop(s,reason)
    local g=s and s.vision;if not g or not g.native then return false end
    local first=not g.nativeStopping
    g.nativeStopping=true;g.pendingMode=nil;g.nativeNearDiscovery=nil;g.nativeCapacityReservation=nil;g.nativeCapacityBlocked=nil
    clearChildSamples(g.workJob)
    for _,key in ipairs({'primaryWork','backgroundWork','cleanupWork'})do
        for _,job in ipairs(g[key]or{})do clearChildSamples(job)end
    end
    if g.backendStarted then if first then g.backend:stop(reason or'vision stop')end else g.cleanupDone=true end
    return true
end
-- Four shared flat radiance levels per flight, rather than a MID per NPC or
-- the outfit's original albedo. Keep ample finite HDR exposure headroom.
M.TARGET_LEVELS={metal=64,gear=256,clothing=1024,skin=4096}
M.LIT_ALBEDO={skin=.82,clothing=.50,gear=.28,metal=.12}
M.LIT_FILL={skin=.06,clothing=.018,gear=.007,metal=.003}
-- In the compensated shader these are normalized pre-tonemap heat targets:
-- emission = heat / eyeAdaptation, rather than scene-linear HDR wattage.
-- Skin is the unit reference; covered surfaces retain successively less heat.
M.COMPENSATED_HEAT={skin=1,clothing=.35,gear=.12,metal=.04}
local sensorForTier,paintMaterial
local function read(o,k)local ok,v=pcall(function()return o[k]end);if ok then return v end end
local function invoke(o,k,...)
    return o[k](o,...)
end
local function call(o,k,...)
    local ok,v=pcall(invoke,o,k,...)
    if ok then return v end
end
local function valid(o)return call(o,'IsValid')==true end
local function address(o)return valid(o) and call(o,'GetAddress')end
local function same(a,b)local id=address(a);return id~=nil and id==address(b)end
local function finite(v)return type(v)=='number' and v==v and math.abs(v)<math.huge end
local function count(a)
    local n=call(a,'GetArrayNum') or (type(a)=='table' and #a)
    if finite(n) and n%1==0 and n>=0 and n<=2112 then return n end
end
local function unwrap(v)
    local kind=call(v,'type')
    if kind=='RemoteUnrealParam' or kind=='LocalUnrealParam' then return call(v,'get')end
    return v
end
local function once(g,key,text)
    if not g.logged[key] then g.logged[key]=true;g.log('Vision: '..text)end
end
-- A rejected owned scalar/PP write is not proof that its camera is gone.
-- Keep the eight immediate cleanup attempts, then renew only one attempt
-- per real second. A temporary native setter fault must not become a
-- process-lifetime veto on every later sensor/analog request. This grants no
-- ownership: each caller still revalidates the captured host before writing.
local function restoreRetryReady(g,key)
    if (g[key]or 0)<8 then return true end
    local ok,now=pcall(M.clock)
    if not ok or not finite(now)then return false end
    local nextKey=key..'Next'
    if not g[nextKey]then g[nextKey]=now+1;return false end
    if now<g[nextKey]then return false end
    g[nextKey]=now+1;return true
end
-- A phase step is one small unit of material/tree work. Native calls are
-- atomic, so the elapsed deadline is soft; the step/query caps are independent.
local function load(g,path)
    if g.assets[path]~=nil then return valid(g.assets[path]) and g.assets[path] or nil end
    local ok,o,why=pcall(assetLoader.load,assetLoader,path)
    if not ok or not valid(o)then once(g,'asset-'..path,path..': '..tostring(ok and why or o))end
    g.assets[path]=ok and valid(o) and o or false
    return valid(g.assets[path]) and g.assets[path] or nil
end
local function nativeClass(g,package,name,seed)
    g.nativeClasses=g.nativeClasses or {}
    local key=package..'.'..name
    if valid(g.nativeClasses[key])then return g.nativeClasses[key]end
    local function exact(class)
        if valid(class)and call(class,'IsAnyClass')==true then
            local full=call(class,'GetFullName')
            full=type(full)=='string'and (full:match('^%S+%s+(.+)$')or full)
            if full=='/Script/'..package..'.'..name or full=='/Script/'..package..':'..name then
                g.nativeClasses[key]=class;return class
            end
        end
    end
    for _,separator in ipairs({'.',':'})do
        local ok,class=pcall(StaticFindObject,'/Script/'..package..separator..name)
        local found=ok and exact(class);if found then return found end
    end
    -- Some installed UE4SS builds cannot look up an already loaded class by
    -- either spelling. Only this NPC's proven component/actor is a seed; walk
    -- its native superclass chain without enumerating the world or loading it.
    local class=call(seed,'GetClass')
    for _=1,16 do
        if not valid(class)then break end
        local found=exact(class);if found then return found end
        class=call(class,'GetSuperStruct')
    end
end
local function meshCurrent(g,record,restoring)
    if g.meshes[record.id]~=record or not g.parts then return false end
    local current=g.parts:current(record.ownership,restoring)==true
    if not current and restoring and g.parts.lastFailure then
        local reason=g.parts.lastFailure
        once(g,'restore-lease-'..reason,'restore skipped for revoked NPC lease: '..reason)
    end
    return current
end
local function cameraCurrent(g)return not g.restoreCurrent or g.restoreCurrent()end
local function pp(g)
    if not cameraCurrent(g)or not valid(g.camera)or not cameraCurrent(g)then return end
    local value=read(g.camera,'PostProcessSettings');if cameraCurrent(g)then return value end
end
local function snapshotValue(v)
    if v==nil then return {absent=true}end
    if type(v)=='number' or type(v)=='boolean' or valid(v) then return {value=v}end
    -- A reflected null UObject is represented by an invalid UObject wrapper,
    -- rather than Lua nil. Its zero address is safe to restore as nullptr.
    if call(v,'type')=='UObject' and call(v,'GetAddress')==0 then return {null=true}end
    local x,y,z,w=read(v,'X'),read(v,'Y'),read(v,'Z'),read(v,'W')
    if finite(x) and finite(y) and finite(z) and finite(w) then return {vector={X=x,Y=y,Z=z,W=w}}end
    error('unsupported postprocess value')
end
local pin
local function set(g,key,value,override)
    local p=assert(pp(g),'camera postprocess unavailable')
    if not g.fields[key] then
        local original=snapshotValue(p[key])
        if valid(original.value) then assert(pin(g,original.value),'original postprocess texture retention failed')end
        g.fields[key]={original=original,override=p['bOverride_'..key]}
    end
    if type(value)=='table' and finite(value.X) and finite(value.Y) and finite(value.Z) and finite(value.W) then
        local v=p[key];v.X,v.Y,v.Z,v.W=value.X,value.Y,value.Z,value.W
    else p[key]=value end
    p['bOverride_'..key]=override~=false
end
local function originalField(p,key,original)
    local ok,value=pcall(function()return p[key]end);if not ok then return false end
    if original.vector then
        local v=original.vector
        return read(value,'X')==v.X and read(value,'Y')==v.Y and read(value,'Z')==v.Z and read(value,'W')==v.W
    elseif original.null or original.absent then return value==nil or call(value,'GetAddress')==0
    elseif valid(original.value)then return same(value,original.value)
    else return value==original.value end
end
local function restoreField(g,key,field)
    local p=pp(g);if not p then return false end
    -- Disable our contribution independently of restoring its value. A typed
    -- UObject/scalar setter can reject a write; that must not skip the override
    -- flag and then discard the only restoration record.
    pcall(function()p['bOverride_'..key]=false end)
    if not cameraCurrent(g)then return false end
    pcall(function()
        if field.original.vector then
            local v=p[key];local o=field.original.vector
            if not cameraCurrent(g)then return end
            for _,axis in ipairs({'X','Y','Z','W'})do v[axis]=o[axis];if not cameraCurrent(g)then return end end
        else p[key]=field.original.value end -- nil is the public UObject null setter
    end)
    if not cameraCurrent(g)then return false end
    local restored=originalField(p,key,field.original)
    if not cameraCurrent(g)then return false end
    if restored then pcall(function()p['bOverride_'..key]=field.override==true end)end
    if not cameraCurrent(g)then return false end
    local override=read(p,'bOverride_'..key)
    return cameraCurrent(g)and restored and override==(field.override==true)
end
local function resetField(g,key)
    local field=g.fields[key];if field then assert(restoreField(g,key,field),'camera field restoration unacknowledged: '..key)end
end
-- Weight-zero blendables retain original dynamic materials across engine GC.
-- They never render. Slots are changed only after the original has been pinned.
pin=function(g,object)
    if not valid(object) then return false end
    local id=address(object);if not id then return false end
    if g.pins[id] then g.pins[id].refs=g.pins[id].refs+1;return true end
    if g.pinCount>=M.MAX_PINS then return false end
    local p=assert(pp(g),'camera postprocess unavailable')
    local a=p.WeightedBlendables.Array;local n=assert(count(a),'blendable array unavailable')
    local index
    while #g.freePins>0 do
        local candidate=table.remove(g.freePins)
        if candidate<=n then
            local row=unwrap(a[candidate]);local held=unwrap(read(row,'Object'))
            if read(row,'Weight')==0 and (held==nil or call(held,'GetAddress')==0) then index=candidate;break end
        end
        g.releasedPins[candidate]=nil
    end
    if not index then if n>=2112 then return false end;index=n+1 end
    a[index]={Weight=0,Object=object};g.releasedPins[index]=nil
    g.pins[id]={object=object,index=index,refs=1};g.pinCount=g.pinCount+1
    return true
end
local function pinIndex(a,n,entry)
    local function matches(index)
        local row=unwrap(a[index]);return read(row,'Weight')==0 and same(unwrap(read(row,'Object')),entry.object)
    end
    if entry.index<=n and matches(entry.index) then return entry.index end
    -- Another system can remove/insert array rows. A uniquely matching object
    -- still identifies our row; duplicates are left untouched conservatively.
    local found
    for i=1,n do if matches(i) then if found then return end;found=i end end
    return found
end
local function release(g,object)
    local id=address(object);local entry=id and g.pins[id]
    if not entry or not cameraCurrent(g)then return end
    entry.refs=entry.refs-1;if entry.refs>0 then return end
    pcall(function()
        local p=assert(pp(g));local a=p.WeightedBlendables.Array;local n=assert(count(a))
        if not cameraCurrent(g)then return end
        local index=pinIndex(a,n,entry)
        if not index or not cameraCurrent(g)then return end
        -- Reuse a vacant engine reference slot rather than rebuilding a native
        -- array for every target that leaves range. The final restore compacts.
        -- Struct-from-table setters skip nil fields in UE4SS. Write through
        -- the live struct wrapper so Object really becomes a null pointer.
        local row=unwrap(a[index]);if not cameraCurrent(g)then return end
        row.Weight=0;if not cameraCurrent(g)then return end;row.Object=nil
        if not cameraCurrent(g)then return end
        g.pins[id]=nil;g.pinCount=g.pinCount-1
        g.releasedPins[index]=true;g.freePins[#g.freePins+1]=index
    end)
end
local function unpin(g)
    local p=pp(g);if not p then return end
    local a=p.WeightedBlendables.Array;local n=count(a);if not n or not cameraCurrent(g)then return end
    for _,entry in pairs(g.pins)do local index=pinIndex(a,n,entry);if index then entry.index=index end end
    if not cameraCurrent(g)then return end
    local kept={}
    for i=1,n do
        local v=unwrap(a[i]);local o=unwrap(read(v,'Object'));local weight=read(v,'Weight')
        local own=g.pins[address(o)]
        if not cameraCurrent(g)then return end
        local vacant=g.releasedPins[i] and weight==0 and (o==nil or call(o,'GetAddress')==0)
        if not vacant and not (own and own.index==i and weight==0 and same(own.object,o)) then
            kept[#kept+1]={Weight=weight,Object=o}
        end
    end
    -- Preserve any blendables another system appended while the sensor was on.
    if not cameraCurrent(g)then return end
    a:Empty();for i,v in ipairs(kept)do if not cameraCurrent(g)then return end;a[i]=v end
end
local function stencilBlendWeight(g,weight)
    local material=g.reflectedMaterial
    if not valid(material) then return true end
    local a=pp(g).WeightedBlendables.Array
    local entry=g.pins[address(material)]
    local row=entry and unwrap(a[entry.index])
    if not row or not same(unwrap(read(row,'Object')),material) then
        row=nil
        for i=1,assert(count(a)) do
            local candidate=unwrap(a[i])
            if same(unwrap(read(candidate,'Object')),material) then
                if row then return false end
                row=candidate
            end
        end
    end
    if not row then return weight==0 end
    if not cameraCurrent(g) then return false end
    row.Weight=weight
    return read(row,'Weight')==weight
end
local prewarmed
local function dropPrewarm(g)
    if not g then return end
    -- A pending-kill RT can fail IsValid while the host still retains its
    -- pointer. Clear only our recorded zero-weight row before compacting it.
    pcall(function()
        local p=pp(g);if not p then return end
        local a=p.WeightedBlendables.Array;local n=count(a);if not n then return end
        for id,entry in pairs(g.pins)do
            if not valid(entry.object) and entry.index<=n then
                local row=unwrap(a[entry.index]);local held=unwrap(read(row,'Object'))
                if read(row,'Weight')==0 and call(held,'GetAddress')==id then
                    row.Object=nil;g.releasedPins[entry.index]=true
                end
            end
        end
        unpin(g)
    end)
    if g.lut then pcall(g.lut.destroy,g.lut)end
    g.lut=nil;g.texture=nil;g.held=nil;g.pins={};g.pinCount=0
end
function M.clearPrewarm()
    local old=prewarmed;prewarmed=nil;dropPrewarm(old)
end
function M.prewarm(context,mode,log)
    if not modes.valid(mode)then M.clearPrewarm();return nil,'invalid vision mode'end
    if M.dedicated(mode)then M.clearPrewarm();return true,'native bootstrap after selected FPV view'end
    if mode==0 or modes.modes[mode].fusion then M.clearPrewarm();return true,'ready'end
    local world,camera=read(context,'world'),read(context,'camera')
    if not valid(world) or not valid(camera)then M.clearPrewarm();return nil,'prewarm world/camera unavailable'end
    local g=prewarmed
    if g and (g.mode~=mode or not same(g.world,world) or not same(g.camera,camera)
        or (g.held and not valid(g.held)))then M.clearPrewarm();g=nil end
    if not g then
        g={world=world,camera=camera,mode=mode,log=log or function()end,logged={},assets={},
            pins={},freePins={},releasedPins={},pinCount=0}
        prewarmed=g
    end
    if g.error then return nil,g.error end
    if valid(g.texture)then return true,'ready'end
    local ok,ready=pcall(function()
        if not g.lut then
            local library=load(g,'/Script/Engine.Default__KismetRenderingLibrary')
            assert(valid(library),'palette rendering library unavailable')
            local factory=M.lut or dofile(here..'vision_lut.lua')
            g.lut=factory.new(world,library)
        end
        local function inspect()
            local texture,state,pending=g.lut:texture(mode)
            local held=texture or pending
            if valid(held) and not same(held,g.held)then
                assert(pin(g,held),'prewarm palette retention failed')
                if g.held then release(g,g.held)end
                g.held=held
            end
            if valid(texture)then g.texture=texture;return true end
            assert(state=='pending',tostring(state));return false
        end
        -- Keep the old pending root across the native call, then root a newly
        -- created target before yielding. Never assign the visible player LUT.
        if inspect()then return true end
        local result,why=g.lut:update()
        if result==nil then error(why)end
        return inspect()
    end)
    if not ok then
        dropPrewarm(g);g.error=tostring(ready)
        return nil,g.error -- no per-frame retry/allocation for this same scope
    end
    return ready,ready and 'ready' or 'pending'
end
local function sensorMaterial(g,material)
    -- Components may expose a local dynamic instance of our shared material.
    -- Checking only pointer equality incorrectly rejects that valid override.
    for _=1,6 do
        if not valid(material)then return false end
        local id=address(material)
        local shared=g.surfaceIdentities and g.surfaceIdentities[id]
        if parts.matches(shared,material)then return true end
        if not g.surfaceIdentities and parts.matches(g.materialIdentity,material)then return true end
        if g.localMaterials[id]and parts.matches(g.localMaterialIdentities[id],material)then return true end
        material=read(material,'Parent')
    end
    return false
end
local function materialName(material)
    return tostring(call(material,'GetFullName') or address(material) or 'null')
end
local function objectName(object)
    local name=materialName(object):gsub('\\','/'):gsub('[\'\"]',''):gsub('%s+$','')
    return name:match('([^/%.:]+)$')or name
end
local function nameTokens(name)
    local role=name:gsub('^[Ss][Kk]_',''):gsub('^[Ss][Mm]_',''):gsub('^[Mm]_',''):gsub('[^%w]',''):lower()
    name=name:gsub('(%u)(%u%l)','%1_%2'):gsub('(%l)(%u)','%1_%2'):lower()
    local tokens={[role]=true};for token in name:gmatch('[a-z0-9]+')do tokens[token]=true end
    tokens.eyeocclusion=tokens.eyeocclusion or tokens.eye and tokens.occlusion
    tokens.tearline=tokens.tearline or tokens.tear and tokens.line
    tokens.eyelash=tokens.eyelash or tokens.eye and tokens.lash
    return tokens
end
local function named(tokens,words)
    for word in words:gmatch('%S+')do if tokens[word]then return true end end
    return false
end
local function nullMaterial(material)
    return material==nil or (call(material,'type')=='UObject' and call(material,'GetAddress')==0)
end
local function physicalRenderer(g,mesh)
    if not valid(mesh)then return end
    if g.beamMeshes[address(mesh)]then return end
    local owner=call(mesh,'GetOwner')
    if not valid(owner)then return end
    if read(mesh,'bVisible')==false or read(mesh,'bHiddenInGame')==true
        or read(mesh,'bOnlyOwnerSee')==true or read(mesh,'bRenderInMainPass')==false
        or read(owner,'bHidden')==true then return end
    local stencil=g.native or g.reflectedStencil
    local objectRole=stencil and objectName(mesh)or tostring(call(mesh,'GetFullName')or'')
    local name=objectRole:lower();local role=stencil and nameTokens(objectRole)or nil
    -- The actual rejected null slot is under WeaponInHandsMesh/WeaponAttachmentSM.
    -- Weapon optics/cards and direction helpers are outside the living model.
    for _,part in ipairs({'weapon','wpn_','muzzle','laser','fakelightbeam','lookat','gaze','debug','arrow','billboard','collision'})do
        if role and named(role,part=='wpn_'and'wpn'or part)or not role and name:find(part,1,true)then
            once(g,'helper-filter','retaining helper/equipment materials on '..materialName(mesh));return
        end
    end
    local asset=call(mesh,'GetSkinnedAsset')
    if not valid(asset)then asset=call(mesh,'GetSkeletalMeshAsset')end
    if not valid(asset)then asset=read(mesh,'SkinnedAsset')end
    if not valid(asset)then asset=read(mesh,'SkeletalMeshAsset')end
    if not valid(asset)then asset=read(mesh,'SkeletalMesh')end
    if valid(asset)then return asset,'skinned' end
    asset=read(mesh,'StaticMesh')
    if valid(asset)then return asset,'static' end
    -- Native field tags preserve the groom's own shader and opacity. Admit
    -- only a real GroomComponent with its live asset; a property/name on an
    -- arbitrary PrimitiveComponent cannot establish this renderer type.
    if stencil then
        local groomClass=nativeClass(g,'HairStrandsCore','GroomComponent',mesh)
        if valid(groomClass)and call(mesh,'IsA',groomClass)==true then
            asset=read(mesh,'GroomAsset')
            if valid(asset)then return asset,'groom' end
        end
    end
    -- The legacy replacement shader supports skeletal/static geometry only.
    -- Groom/shape setters do not imply compatible material replacement.
    once(g,'renderer-filter','retaining non-skeletal/static renderer '..materialName(mesh))
end
local function surfaceMaterial(material)
    local mode,tier,optical
    for _=1,6 do
        if not valid(material)then break end
        local rawName=materialName(material);local name=rawName:lower()
        if not tier then
            local candidate,_,identified=surfaces.classify(rawName)
            if identified then tier=candidate end
        end
        -- Installed assets explicitly provide fake flashlight beam geometry.
        -- Some variants are masked rather than translucent, so blend mode
        -- alone cannot distinguish them from genuine masked clothing.
        if name:find('m_fakeflashlight',1,true) or name:find('m_volumelight',1,true)then return false end
        optical=optical or name:find('glass',1,true)or name:find('lens',1,true)
        for _,part in ipairs({'cornea','tearline','eyeocclusion','eyelash','muzzle','laser','lookat','gaze','debug'})do
            if name:find(part,1,true)then return false end
        end
        local overrides=read(material,'BasePropertyOverrides')
        if mode==nil and read(overrides,'bOverride_BlendMode')==true then mode=read(overrides,'BlendMode')end
        if mode==nil then mode=read(material,'BlendMode')end
        local domain=read(material,'MaterialDomain')
        if finite(domain) and domain~=0 then return false end
        material=read(material,'Parent')
    end
    -- Masked body/clothing (1) remains eligible. Transparent/additive cards
    -- must retain their opacity rather than becoming an opaque hot polygon.
    -- Opaque accessory frames are genuine geometry and receive the cooler
    -- gear level. Unknown/masked/transparent optical cards retain opacity.
    if optical and mode~=0 then return false,mode end
    return not finite(mode) or mode<=1,mode,tier
end
local function physicalSlot(g,mesh,slot,material,asset,kind,record)
    local function classify(tier)
        if tier then return tier end
        return surfaces.classify(nil,nil,record and record.componentName,record and record.entry.type)
    end
    if valid(material)then
        local eligible,_,tier=surfaceMaterial(material)
        if not eligible then once(g,'surface-filter','retaining optical/card material '..materialName(material))end
        return eligible,classify(tier)
    end
    if not nullMaterial(material)then return false end
    -- Null weapon/helper slots are not evidence of a visible surface. A body
    -- null is eligible only when its real skeletal asset declares an opaque
    -- material there. Never resurrect a masked/empty slot with the white MID.
    if kind~='skinned' then return false end
    local materials=read(asset,'Materials');local n=count(materials)
    if not n or slot>=n then return false end
    local source=unwrap(read(unwrap(materials[slot+1]),'MaterialInterface'))
    if not valid(source)then return false end
    local eligible,mode,tier=surfaceMaterial(source)
    return eligible and mode==0,classify(tier)
end
local function nativeComponentTier(mesh,asset,kind,agentType)
    -- The tag covers the whole component. Keep its original material opacity,
    -- and classify asset/component metadata rather than the first section.
    local assetName,componentName=objectName(asset),objectName(mesh)
    local assetTokens,componentTokens=nameTokens(assetName),nameTokens(componentName)
    local function any(words)return named(assetTokens,words)or named(componentTokens,words)end
    -- Ancestor/package names are not component roles. Standalone optical cards
    -- remain excluded, while a complete head/body containing hair stays eligible.
    if any('fakeflashlight volumelight cornea tearline eyeocclusion eyelash muzzle laser lookat gaze debug helper collision beam')then return end
    if kind=='groom'then
        if any('glass lens')then return end
        return 'skin',assetName,componentName
    end
    if any('groom hair glass lens')and not any('head face facial fac hand hands han skin body ful')then return end
    local tier,_,identified=surfaces.classify(nil,nil,assetName,agentType)
    local componentTier,_,componentIdentified=surfaces.classify(nil,nil,componentName,agentType)
    -- A Head/Hands attachment can hold an entire suit. Explicit asset
    -- coverings and generic human Body/Ful assets describe that whole mesh;
    -- a component leaf must not promote all its clothing to exposed skin.
    if not identified and agentType~=2 and named(assetTokens,'body ful')then tier,identified='clothing',true end
    if not identified then tier,identified=componentTier,componentIdentified end
    -- Field tags retain the original material/opacity. An otherwise eligible
    -- static part with opaque names uses the same classifier default; exact
    -- NPC owner/world/attachment proof is still required by both writers.
    return tier,assetName,componentName
end
local function nativeDiscoverySample(g,tier,kind,assetName,componentName)
    local count=g.nativeMetadataSamples or 0;if count>=8 then return end
    g.nativeMetadataSamples=count+1
    local function label(value)return value:gsub('%c','?'):sub(1,160)end
    -- Names came from classification above. Retain only this scalar count;
    -- diagnostics add no UObject getter, native RPC or wrapper reference.
    pcall(g.log,'Vision: thermal component metadata sample='..g.nativeMetadataSamples..'/8 tier='..tier
        ..' renderer='..kind..' asset='..label(assetName)..' component='..label(componentName))
end
local function sensorTextureBindings(asset)
    local bindings={}
    if asset.texture_parameter then bindings[#bindings+1]={asset.texture_parameter,asset.white_texture}end
    if asset.emissive_texture_parameter then bindings[#bindings+1]={asset.emissive_texture_parameter,asset.white_texture}end
    if asset.normal_parameter then bindings[#bindings+1]={asset.normal_parameter,asset.neutral_normal}end
    for parameter,path in pairs(asset.texture_bindings or {})do bindings[#bindings+1]={parameter,path}end
    return bindings
end
local function setSensorTextures(g,material,source)
    for _,binding in ipairs(sensorTextureBindings(g.materialSpec))do
        local key=FName(binding[1])
        local texture=source and source:K2_GetTextureParameterValue(key)or load(g,binding[2])
        assert(valid(texture),'sensor texture unavailable: '..binding[1])
        material:SetTextureParameterValue(key,texture)
        assert(same(material:K2_GetTextureParameterValue(key),texture),'sensor texture readback mismatch: '..binding[1])
    end
end
local function quenchMaterial(g,material,identity,report)
    -- Only private dynamic instances are writable here, never the shared
    -- cooked parent or an NPC original. Recycled wrappers grant no authority.
    if not parts.matches(identity,material)then
        if report then report.materialsSkipped=report.materialsSkipped+1 end
        return
    end
    local asset=g.materialSpec
    local ok,why=pcall(function()
        if asset.intensity_parameter then
            local key=FName(asset.intensity_parameter)
            material:SetScalarParameterValue(key,0)
            assert(material:K2_GetScalarParameterValue(key)==0,'sensor emission shutdown readback mismatch')
        elseif asset.color_parameter then
            local key=FName(asset.color_parameter)
            material:SetVectorParameterValue(key,{R=0,G=0,B=0,A=1})
            local v=material:K2_GetVectorParameterValue(key)
            assert(v and v.R==0 and v.G==0 and v.B==0,'sensor colour shutdown readback mismatch')
        end
    end)
    if report then
        local key=ok and 'materialsQuenched'or 'quenchFailures';report[key]=report[key]+1
    end
    if not ok then once(g,'quench-failure','private sensor emission shutdown unavailable: '..tostring(why))end
    return ok
end
local function restoreSlot(g,record,slot,original)
    local report=g.cleanupReport
    local function result(key)
        if report then report[key]=report[key]+1 end
        return key=='slotsRestored'or key=='slotsRetained',key
    end
    local wrote=false
    -- A native setter can fail silently or throw after changing a slot. Read
    -- the real slot back before dropping its baseline, with one bounded retry
    -- only while both the exact mesh lease and our current override survive.
    for attempt=1,3 do
        if not meshCurrent(g,record,true)then return result('slotsUnleased')end
        local ok,actual=pcall(invoke,record.mesh,'GetMaterial',slot)
        if not ok then
            once(g,'restore-slot-read-failure','target material restoration readback unavailable')
            return result('slotsUnrestored')
        end
        actual=unwrap(actual)
        if original==false and nullMaterial(actual)
            or original~=false and parts.matches(record.originalIdentities[slot],original)and same(actual,original)then
            return result(wrote and 'slotsRestored'or 'slotsRetained')
        end
        if not sensorMaterial(g,actual)then return result('slotsForeign')end
        if original~=false and not parts.matches(record.originalIdentities[slot],original)then break end
        if attempt==3 then break end
        if not meshCurrent(g,record,true)then return result('slotsUnleased')end
        wrote=true
        call(record.mesh,'SetMaterial',slot,original~=false and original or nil)
    end
    once(g,'restore-slot-failure','target material restoration not verified; private sensor emission is disabled on teardown')
    return result('slotsUnrestored')
end
local function clearOverlay(g,record)
    assert(meshCurrent(g,record),'mesh ownership changed before overlay read')
    local mesh=record.mesh
    if read(mesh,'GetOverlayMaterial')==nil then return end
    local actual=mesh:GetOverlayMaterial()
    if not valid(actual)then return end
    -- A second mesh overlay pass is outside GetNumMaterials/GetMaterial. Keep
    -- it from drawing the original outfit over the verified unlit slots.
    if not same(actual,record.overlay)then
        assert(pin(g,actual),'overlay material retention failed')
        if record.overlay then release(g,record.overlay)end
        record.overlay=actual;record.overlayIdentity=assert(parts.identity(actual),'overlay identity unavailable')
    end
    record.overlayOwned=true
    assert(meshCurrent(g,record),'mesh ownership changed before overlay write')
    mesh:SetOverlayMaterial(nil)
    assert(nullMaterial(mesh:GetOverlayMaterial()),'overlay material readback mismatch: '..materialName(mesh))
    if not record.overlayVerified then
        record.overlayVerified=true;g.stats.overlays=g.stats.overlays+1
        once(g,'overlay','cleared mesh overlay on '..materialName(mesh)..' original='..materialName(actual))
    end
end
-- Both setters are registered UPrimitiveComponent UFunctions in the installed
-- Shipping executable (SetReceivesDecals 0x549feca, SetRenderCustomDepth 0x11e6d46).
-- These are secondary render passes, separate from the replaced surface slots.
local secondaryPasses={
    {key='bRenderCustomDepth',setter='SetRenderCustomDepth'},
    {key='bReceivesDecals',setter='SetReceivesDecals'},
}
local function holdSecondaryPasses(g,record)
    if not meshCurrent(g,record)then return end
    local mesh=record.mesh
    record.secondaryPasses=record.secondaryPasses or {}
    if not record.secondaryReported and (g.secondaryReports or 0)<3 then
        record.secondaryReported=true;g.secondaryReports=(g.secondaryReports or 0)+1
        local _,source=next(record.originals)
        g.log('Vision: sensor secondary passes '..materialName(mesh)
            ..' depth='..tostring(read(mesh,'bRenderCustomDepth'))
            ..' stencil='..tostring(read(mesh,'CustomDepthStencilValue'))
            ..' decals='..tostring(read(mesh,'bReceivesDecals'))
            ..' source='..materialName(source))
    end
    for _,spec in ipairs(secondaryPasses)do
        if not meshCurrent(g,record)then return end
        local current=read(mesh,spec.key)
        local saved=record.secondaryPasses[spec.key]
        if type(current)=='boolean' and not (saved and saved.failed)then
            if not saved then
                saved={value=current};record.secondaryPasses[spec.key]=saved
            end
            if current then
                -- A game re-enable is the latest real state, including when
                -- the field was false at capture. False is our held value.
                saved.value=current
                if read(mesh,spec.setter)==nil then
                    saved.failed=true
                    once(g,'secondary-api-'..spec.key,'secondary pass setter unavailable: '..spec.setter)
                else
                    -- Retain ownership before calling: an exception after a
                    -- native write must not lose the restoration snapshot.
                    if not meshCurrent(g,record)then return end
                    saved.owned=true
                    local ok,why=pcall(function()
                        mesh[spec.setter](mesh,false)
                        assert(read(mesh,spec.key)==false,'secondary flag readback mismatch')
                    end)
                    if not ok then
                        if read(mesh,spec.key)==true then saved.owned=false end
                        saved.failed=true
                        once(g,'secondary-write-'..spec.key,'secondary pass retained after failed override: '..spec.key..' '..tostring(why))
                    end
                end
            end
        end
    end
end
local function restoreSecondaryPasses(g,record)
    for _,spec in ipairs(secondaryPasses)do
        local saved=record.secondaryPasses and record.secondaryPasses[spec.key]
        -- A foreign write to true already restored the latest state. Never
        -- overwrite it or issue setters for a flag that was false throughout.
        if saved and saved.owned and meshCurrent(g,record,true)and read(record.mesh,spec.key)==false then
            local ok,why=pcall(function()
                record.mesh[spec.setter](record.mesh,saved.value)
                assert(read(record.mesh,spec.key)==saved.value,'secondary flag restoration readback mismatch')
            end)
            if not ok then once(g,'secondary-restore-'..spec.key,'secondary pass restore unavailable: '..spec.key..' '..tostring(why))end
        end
    end
    record.secondaryPasses=nil
end
local function writeSensorSlot(g,record,slot)
    local mesh=record.mesh
    -- Protect reads with a fresh exact component identity. The full native
    -- owner/world/attachment proof remains immediately before the setter.
    assert(parts.matches(record.ownership.identity,mesh),'mesh identity changed before material read')
    -- Discovery/capture may span frames. A live appearance replacement after
    -- the baseline read must become the new original before we overwrite it.
    -- Do not turn a newly transparent/hidden/removed section into a hot card.
    local asset,kind=physicalRenderer(g,mesh)
    local n=call(mesh,'GetNumMaterials')
    if not asset or not finite(n)or n%1~=0 or n<1 or n>M.MAX_SLOTS or slot>=n then return false end
    local current=unwrap(mesh:GetMaterial(slot))
    assert(valid(current)or nullMaterial(current),'material unavailable before deferred write')
    if not sensorMaterial(g,current)then
        local original=record.originals[slot]
        if valid(current)and not parts.matches(record.originalIdentities[slot],current)then
            local identity=assert(parts.identity(current),'appearance identity unavailable before deferred write')
            assert(pin(g,current),'appearance retention unavailable before deferred write')
            record.originals[slot]=current;record.originalIdentities[slot]=identity;release(g,original)
        elseif nullMaterial(current)and original~=false then
            record.originals[slot]=false;record.originalIdentities[slot]=nil;release(g,original)
        end
        local eligible,tier=physicalSlot(g,mesh,slot,current,asset,kind,record)
        if not eligible then return false end
        record.tiers[slot]=tier
    end
    local tier=record.tiers[slot]or 'clothing'
    local shared=sensorForTier(g,tier)
    local key=tostring(record.id)..':'..slot
    local cached=g.cachedMIDs[key]
    local localMID=record.localMIDs[slot]
    if localMID and not parts.matches(g.localMaterialIdentities[address(localMID)],localMID)then record.localMIDs[slot]=nil end
    if not record.localMIDs[slot] and cached and parts.matches(cached.meshIdentity,mesh)
        and parts.matches(g.localMaterialIdentities[address(cached.material)],cached.material)then
        record.localMIDs[slot]=cached.material
    end
    local localMID=record.localMIDs[slot]
    if localMID and g.localMaterialTiers[address(localMID)]~=tier then
        paintMaterial(g,localMID,g.activeSpec or g.spec,tier)
        g.localMaterialTiers[address(localMID)]=tier
    end
    assert(meshCurrent(g,record),'mesh ownership changed before deferred material setter')
    mesh:SetMaterial(slot,record.localMIDs[slot] or shared)
    local actual=mesh:GetMaterial(slot)
    if sensorMaterial(g,actual)then return true end
    -- Use the reflected component-owned creation/assignment path only when a
    -- shared override was rejected. Each slot gets at most one such attempt,
    -- with a hard per-flight allocation cap; no raw native calls or retries
    -- that continuously create UObjects.
    if not g.fallbackAttempts[key] and g.targetMIDCount<M.MAX_TARGET_MIDS
        and read(mesh,'CreateDynamicMaterialInstance')~=nil then
        g.fallbackAttempts[key]=true;g.targetMIDCount=g.targetMIDCount+1
        local createdMID,createdIdentity
        local ok,result=pcall(function()
            -- A MID cannot be the parent of another MID. Use the cooked base
            -- and transfer the verified sensor parameters explicitly.
            local asset=g.materialSpec
            assert(meshCurrent(g,record),'mesh ownership changed before local material creation')
            local localMID=mesh:CreateDynamicMaterialInstance(slot,g.assets[asset.path],FName('ZoneFPVTarget'))
            createdMID=localMID;createdIdentity=parts.identity(localMID)
            assert(createdIdentity and pin(g,localMID),'component material retention failed')
            record.localMIDs[slot]=localMID;g.localMaterials[address(localMID)]=localMID
            g.localMaterialIdentities[address(localMID)]=createdIdentity
            g.localMaterialTiers[address(localMID)]=tier
            if asset.shaded then
                paintMaterial(g,localMID,g.activeSpec or g.spec,tier)
            elseif asset.color_parameter then
                local key=FName(asset.color_parameter)
                local colour=shared:K2_GetVectorParameterValue(key)
                localMID:SetVectorParameterValue(key,colour)
                local value=localMID:K2_GetVectorParameterValue(key)
                assert(value.R==colour.R and value.G==colour.G and value.B==colour.B,'component colour readback mismatch')
                if asset.intensity_parameter then
                    local scalar=FName(asset.intensity_parameter);local intensity=shared:K2_GetScalarParameterValue(scalar)
                    localMID:SetScalarParameterValue(scalar,intensity)
                    assert(localMID:K2_GetScalarParameterValue(scalar)==intensity,'component luminance readback mismatch')
                end
            else
                for _,name in ipairs({asset.heat_parameter,asset.intensity_parameter})do
                    local key=FName(name);local value=shared:K2_GetScalarParameterValue(key)
                    localMID:SetScalarParameterValue(key,value)
                    assert(localMID:K2_GetScalarParameterValue(key)==value,'component emission readback mismatch')
                end
            end
            setSensorTextures(g,localMID,shared)
            return localMID
        end)
        actual=mesh:GetMaterial(slot)
        if ok and sensorMaterial(g,result) and sensorMaterial(g,actual)then
            -- Keep only verified instances in the bounded per-flight cache.
            -- Passive modes restore outfit slots; returning thermal reuses
            -- these pins instead of allocating another MID for the same slot.
            g.cachedMIDs[key]={mesh=mesh,meshIdentity=record.ownership.identity,material=result}
            g.cachedMaterialIds[address(result)]=true
            g.stats.localMIDs=g.stats.localMIDs+1
            once(g,'local-mid','component-owned sensor verified on '..materialName(mesh)..' slot='..slot
                ..' material='..materialName(actual))
            return true
        end
        if valid(createdMID)then
            quenchMaterial(g,createdMID,createdIdentity)
            -- A failed parameter/retention verification must not leave its
            -- assigned MID active or pinned until a later actor cleanup.
            if same(actual,createdMID)and meshCurrent(g,record,true)then
                restoreSlot(g,record,slot,record.originals[slot])
            end
            local id=address(createdMID);if id then g.localMaterials[id]=nil;g.localMaterialIdentities[id]=nil;g.localMaterialTiers[id]=nil end
            release(g,createdMID);record.localMIDs[slot]=nil
            actual=mesh:GetMaterial(slot)
        end
        if not ok then once(g,'local-mid-error','component-owned material unavailable: '..tostring(result))end
    end
    error('SetMaterial readback mismatch: mesh='..materialName(mesh)..' slot='..slot
        ..' actual='..materialName(actual)..' parent='..materialName(read(actual,'Parent'))
        ..' expected='..materialName(g.material))
end
local function releaseLocalMID(g,material)
    local id=address(material)
    if id and g.cachedMaterialIds[id]then return end
    quenchMaterial(g,material,id and g.localMaterialIdentities[id])
    if id then g.localMaterials[id]=nil;g.localMaterialIdentities[id]=nil;g.localMaterialTiers[id]=nil end
    release(g,material)
end
local function restoreReflectedFields(g,record)
    return stencilFields.release(record,function(restoring)return meshCurrent(g,record,restoring)end)
end
local function restoreAppearance(g,record)
    if g.reflectedStencil then return restoreReflectedFields(g,record) end
    if meshCurrent(g,record,true)then
        for slot,original in pairs(record.originals)do
            restoreSlot(g,record,slot,original)
        end
        if record.overlayOwned and meshCurrent(g,record,true)and parts.matches(record.overlayIdentity,record.overlay)then
            local ok,overlay=pcall(function()return record.mesh:GetOverlayMaterial()end)
            if ok and nullMaterial(overlay)and meshCurrent(g,record,true)then call(record.mesh,'SetOverlayMaterial',record.overlay)end
        end
        restoreSecondaryPasses(g,record)
        if record.indirect~=nil and meshCurrent(g,record,true)then call(record.mesh,'SetAffectDynamicIndirectLighting',record.indirect)end
    elseif g.cleanupReport then
        for _ in pairs(record.originals)do g.cleanupReport.slotsUnleased=g.cleanupReport.slotsUnleased+1 end
    end
end
local function restoreMesh(g,record,unleased)
    -- A deferred transaction can already have rejected this exact record's
    -- restoration lease. It still releases every pin/private MID below.
    if not unleased then restoreAppearance(g,record)end
    for slot,original in pairs(record.originals)do
        release(g,original);record.originals[slot]=nil
    end
    -- Initial/late slot capture can be suspended before its complete baseline
    -- is committed. Those pins still belong to this record and must be freed
    -- on mode changes, exit, or a rejected capture.
    for slot,original in pairs(record.capturing or {})do
        release(g,original);record.capturing[slot]=nil
    end
    record.capturing=nil
    if record.overlay then release(g,record.overlay)end
    for slot,material in pairs(record.localMIDs)do
            releaseLocalMID(g,material)
        record.localMIDs[slot]=nil
    end
    record.originals={}
    g.meshes[record.id]=nil
end
local function clearTargets(g)
    g.workJob=nil;g.primaryWork={};g.backgroundWork={};g.cleanupWork={};g.pendingScans=0;g.initialScans=0;g.coreScans=0;g.workEpoch=(g.workEpoch or 0)+1
    for _,record in pairs(g.meshes)do if not cameraCurrent(g)then return end;restoreMesh(g,record)end
    g.meshOrder={};g.actors={};g.actorOrder={};g.actorCount=0;g.areaByEntry=nil
    g.nativeNearAuditActors=nil;g.nativeNearAuditSet=nil;g.nativeNearAuditCursor=0
    g.nativeNearDiscovery=nil;g.nativeCapacityReservation=nil;g.nativeCapacityBlocked=nil
    g.restoreCursor=0;g.actorCursor=0
end
local function cleanupReport()
    return {slotsRestored=0,slotsRetained=0,slotsForeign=0,slotsUnleased=0,slotsUnrestored=0,
        materialsQuenched=0,materialsSkipped=0,quenchFailures=0}
end
local function quench(g,report)
    if g.emissionSuspended or not g.materialSpec then return end
    local failed=quenchMaterial(g,g.material,g.materialIdentity,report)==false
    for tier,material in pairs(g.surfaceMaterials or {})do
        if tier~='clothing'and quenchMaterial(g,material,g.surfaceIdentities[address(material)],report)==false then failed=true end
    end
    for id,material in pairs(g.localMaterials)do
        if quenchMaterial(g,material,g.localMaterialIdentities[id],report)==false then failed=true end
    end
    g.emissionSuspended=not failed
end
function M.restore(s)
    local g=s.vision;if not g then return end
    if g.native then
        if not g.cleanupDone then M.stop(s,'vision restore');return {pending=true,restored=false}end
        s.vision=nil;return {pending=false,restored=not g.nativeDetached,dedicated=true,
            detached=g.nativeDetached==true,quarantinedFieldDebt=g.nativeQuarantinedFieldDebt or 0}
    end
    local report=g.cleanupReport or cleanupReport();g.cleanupReport=report
    g.legacyStopping=true;g.pending=false
    local actor,world,component=s.camera,s.world,g.camera
    local function current()return s.vision==g and s.camera==actor and s.world==world and g.camera==component end
    g.restoreCurrent=current
    local function revoked()
        report.cameraRevoked=true;report.restored=false
        if s.vision==g then s.vision=nil end
        once(g,'camera-restore-revoked','camera restoration skipped: captured owner retired')
        return report
    end
    -- Stop owned HDR emitters before any mesh/host teardown. A component can
    -- be gone, transferred or reject its original material; it must not keep
    -- a still-hot private MID merely because restoring that mesh is unsafe.
    quench(g,report)
    -- Revalidate the captured host; a recycled/replaced camera never inherits
    -- this field restoration authority. Do not compact pins through it either.
    if not parts.matches(g.worldIdentity,g.world)or not parts.matches(g.cameraIdentity,g.camera)
        or not parts.matches(g.cameraIdentity,read(s.camera,'CameraComponent'))
        or not parts.matches(g.actorIdentity,s.camera)or not current()then return revoked()end
    -- Revocation is checked even while retries are parked. A replacement
    -- camera cannot inherit this lease or be blocked by its old failure.
    if not restoreRetryReady(g,'restoreAttempts')then report.pending=true;report.restored=false;return report end
    if not g.legacyCleanupStarted then
        if g.reflectedMaterial then
            local ok,removed=pcall(stencilBlendWeight,g,0)
            if not ok or not removed then
                g.restoreAttempts=math.min((g.restoreAttempts or 0)+1,1000000)
                report.pending=true;report.restored=false;return report
            end
        end
        g.legacyCleanupStarted=true
        if valid(g.illuminator)then call(g.illuminator,'K2_DestroyActor')end
        if not current()then return revoked()end
        clearTargets(g)
        if not current()then return revoked()end
        for _,cached in pairs(g.cachedMIDs)do if not current()then return revoked()end;release(g,cached.material)end
        g.cachedMIDs={};g.cachedMaterialIds={};g.localMaterials={};g.localMaterialIdentities={};g.localMaterialTiers={}
    end
    g.restoreAttempts=math.min((g.restoreAttempts or 0)+1,1000000)
    local remaining=0
    for key,field in pairs(g.fields)do
        if not current()then return revoked()end
        if not field.restored then field.restored=restoreField(g,key,field)end
        if not field.restored then remaining=remaining+1 end
    end
    if not current()then return revoked()end
    local weight=false
    pcall(function()g.camera.PostProcessBlendWeight=g.weight end)
    if not current()then return revoked()end
    weight=read(g.camera,'PostProcessBlendWeight')==g.weight
    if not current()then return revoked()end
    if remaining>0 or not weight then
        report.pending=true;report.restored=false;report.cameraFieldsPending=remaining;report.cameraWeightPending=not weight
        once(g,'camera-restore-pending','camera restoration pending readback; eight immediate attempts then at most one owned retry per second')
        return report
    end
    pcall(unpin,g)
    if not current()then return revoked()end
    if g.lut then pcall(g.lut.destroy,g.lut)end
    if not current()then return revoked()end
    report.pending=false;report.restored=true;report.cameraFieldsPending=0;report.cameraWeightPending=false
    s.vision=nil
    g.log(string.format('Vision cleanup: slotsRestored=%d slotsRetained=%d slotsForeign=%d slotsUnleased=%d slotsUnrestored=%d materialsQuenched=%d materialsSkipped=%d quenchFailures=%d',
        report.slotsRestored,report.slotsRetained,report.slotsForeign,report.slotsUnleased,report.slotsUnrestored,
        report.materialsQuenched,report.materialsSkipped,report.quenchFailures))
    g.cleanupReport=nil
    return report
end
function M.restoreTargets(s,freshContext)
    -- A same-world controller handoff can preserve NPC appearance leases but
    -- invalidate the mod's camera/RT/illuminator wrappers. Restore only proven
    -- mesh state; do not even release pins through the old camera host here.
    -- The caller follows this with abandon(), retiring those host references.
    local g=s.vision;if not g then return end
    if g.native then if g.backend then g.backend:abandon('owner context retired')end;return false end
    if freshContext and not parts.matches(g.worldIdentity,read(freshContext,'world'))then return false end
    quench(g)
    g.workJob=nil;g.primaryWork={};g.backgroundWork={};g.cleanupWork={};g.pendingScans=0;g.initialScans=0;g.coreScans=0;g.workEpoch=(g.workEpoch or 0)+1
    for _,record in pairs(g.meshes)do restoreAppearance(g,record)end
    return true
end
function M.abandon(s)
    -- A departed world can leave apparently valid wrappers at reused native
    -- addresses. Drop authority without querying or restoring any UObject.
    local g=s and s.vision
    if g and g.native then
        s.nativeVisionDebt=g.backend and g.backend:status()or{state=g.nativeStage,reason='native bootstrap abandoned'}
        g.log('Vision: dedicated generation abandoned; restoration not acknowledged ('..tostring(s.nativeVisionDebt.state)..')')
        if g.backend then g.backend:abandon('native thermal context retired')end
        if g.parts then g.parts:abandon()end
        g.assetLoader=nil;g.assets={};g.camera=nil;g.world=nil
        g.nativeNearDiscovery=nil;g.nativeCapacityReservation=nil;g.nativeCapacityBlocked=nil
        s.vision=nil;prewarmed=nil;return
    end
    if g then
        g.workJob=nil;g.primaryWork={};g.backgroundWork={};g.cleanupWork={};g.pendingScans=0;g.initialScans=0;g.coreScans=0;g.workEpoch=(g.workEpoch or 0)+1
        if g.parts and type(g.parts.abandon)=='function'then g.parts:abandon()end
        g.meshes={};g.meshOrder={};g.actors={};g.actorOrder={}
        g.nativeNearAuditActors=nil;g.nativeNearAuditSet=nil;g.nativeNearAuditCursor=0
        g.nativeNearDiscovery=nil;g.nativeCapacityReservation=nil;g.nativeCapacityBlocked=nil
        g.pins={};g.freePins={};g.releasedPins={};g.cachedMIDs={};g.cachedMaterialIds={};g.localMaterials={};g.localMaterialIdentities={};g.localMaterialTiers={}
        g.surfaceMaterials={};g.surfaceIdentities={};g.surfaceAttempts={}
        g.lut=nil;g.material=nil;g.materialIdentity=nil;g.illuminator=nil;g.assets={};g.fields={};g.lutPins={}
        g.world=nil;g.camera=nil;g.worldIdentity=nil
    end
    if s then s.vision=nil end
    prewarmed=nil
end
local function illuminator(g,s)
    local gameplay=load(g,'/Script/Engine.Default__GameplayStatics')
    local class=load(g,'/Script/Engine.SpotLight')
    assert(valid(gameplay) and valid(class),'IR illuminator engine class unavailable')
    local transform=assert(call(s.camera,'GetTransform'),'IR camera transform unavailable')
    local actor=gameplay:BeginDeferredActorSpawnFromClass(s.camera,class,transform,1,s.camera,0)
    assert(valid(actor),'IR illuminator spawn failed');g.illuminator=actor
    local light=read(actor,'SpotLightComponent')
    if not valid(light)then light=read(actor,'LightComponent')end
    assert(valid(light),'IR spotlight component unavailable')
    light:SetMobility(2)
    light:SetIntensity(5000)
    light:SetAttenuationRadius(3500)
    light:SetInnerConeAngle(22)
    light:SetOuterConeAngle(48)
    light:SetCastShadows(true)
    gameplay:FinishSpawningActor(actor,transform,0)
    actor:SetActorEnableCollision(false)
    assert(actor:K2_AttachToActor(s.camera,FName('None'),2,2,2,false)~=false,'IR illuminator attach failed')
end
-- A daylight exposure can reduce an unlit value of 3 to near black. Sensor
-- targets are intentionally in the HDR range; bloom is disabled and mesh
-- indirect-light participation is suspended while the override is owned.
-- Keep headroom for pre-exposure and temporal reconstruction: the previous
-- 65536 already exceeded the largest finite FP16 channel (65504) before any
-- exposure gain. A clipped/Inf hot surface can contaminate neighbouring
-- history pixels; disabling bloom alone does not prevent that path.
M.TARGET_EMISSION=4096
local function prepareMaterial(g)
    if parts.matches(g.materialIdentity,g.material) and g.materialReady then return end
    if valid(g.material)then release(g,g.material);g.material=nil end
    -- Prefer the shipped inverse-exposure permutation. Missing parents or
    -- texture dependencies fall through before allocating any private MID.
    local spec,parent
    for _,candidate in ipairs({M.assets.surface_compensated,M.assets.surface_lit,M.assets.silhouette,
        M.assets.uniform_emissive,M.assets.emissive_fallback})do
        local loaded=load(g,candidate.path)
        if valid(loaded)and read(loaded,'bUsedWithSkeletalMesh')~=false then
            local ready=true
            for _,binding in ipairs(sensorTextureBindings(candidate))do
                if not valid(load(g,binding[2]))then ready=false;break end
            end
            if ready then spec,parent=candidate,loaded;break end
        end
    end
    if spec~=M.assets.surface_compensated then
        once(g,'compensated-fallback','compensated lit surface unavailable; available sensor fallback selected')
    end
    local library=load(g,'/Script/Engine.Default__KismetMaterialLibrary')
    assert(valid(parent) and valid(library),'skeletal sensor material unavailable')
    assert(read(parent,'bUsedWithSkeletalMesh')~=false,'sensor parent lacks cooked SkeletalMesh usage')
    local material=library:CreateDynamicMaterialInstance(g.world,parent,FName('ZoneFPVSensor'),0)
    assert(valid(material),'sensor material creation failed')
    assert(pin(g,material),'sensor material retention failed')
    g.material=material;g.materialSpec=spec
    g.materialIdentity=assert(parts.identity(material),'private sensor identity unavailable')
    g.surfaceMaterials=g.surfaceMaterials or {};g.surfaceMaterials.clothing=material
    g.surfaceIdentities=g.surfaceIdentities or {};g.surfaceIdentities[address(material)]=g.materialIdentity
    g.surfaceAttempts=g.surfaceAttempts or {}
    setSensorTextures(g,material)
    if spec.texture_parameter then
        once(g,'texture','target texture readback '..spec.texture_parameter..'='..spec.white_texture)
    end
    g.materialReady=true
    once(g,'material','created target MID '..spec.path..'; mesh assignment not yet verified')
end
paintMaterial=function(g,material,spec,tier)
    local asset=g.materialSpec
    local level=M.TARGET_LEVELS[tier]or M.TARGET_LEVELS.clothing
    if asset.shaded then
        local albedo=M.LIT_ALBEDO[tier]or M.LIT_ALBEDO.clothing
        local levels=asset.exposure_compensated and M.COMPENSATED_HEAT or M.LIT_FILL
        local fill=levels[tier]or levels.clothing
        local function colour(value)
            return {R=value,G=spec.fusion and value/16 or value,B=spec.fusion and value/4096 or value,A=1}
        end
        local vectors={}
        for parameter,value in pairs(asset.vector_parameters or {})do vectors[parameter]=value end
        vectors[asset.color_parameter]=colour(albedo);vectors[asset.emissive_parameter]=colour(fill)
        for parameter,value in pairs(vectors)do
            local key=FName(parameter);material:SetVectorParameterValue(key,value)
            local actual=material:K2_GetVectorParameterValue(key)
            assert(actual and math.abs(actual.R-value.R)<.00001 and math.abs(actual.G-value.G)<.00001
                and math.abs(actual.B-value.B)<.00001 and actual.A==value.A,'lit surface colour readback mismatch: '..parameter)
        end
        local scalars={[asset.intensity_parameter]=1}
        if asset.metallic_parameter then scalars[asset.metallic_parameter]=0 end
        if asset.roughness_parameter then scalars[asset.roughness_parameter]=.9 end
        if asset.normal_scale_parameter then scalars[asset.normal_scale_parameter]=1 end
        for parameter,value in pairs(asset.scalar_parameters or {})do scalars[parameter]=value end
        for parameter,value in pairs(scalars)do
            local key=FName(parameter);material:SetScalarParameterValue(key,value)
            assert(math.abs(material:K2_GetScalarParameterValue(key)-value)<.00001,'lit surface scalar readback mismatch: '..parameter)
        end
    elseif asset.color_parameter then
        local scale=asset.unit_color and 1 or level
        local colour=spec.fusion and {R=scale,G=scale*256/M.TARGET_EMISSION,B=scale/M.TARGET_EMISSION,A=1}
            or {R=scale,G=scale,B=scale,A=1}
        material:SetVectorParameterValue(FName(asset.color_parameter),colour)
        local actual=material:K2_GetVectorParameterValue(FName(asset.color_parameter))
        assert(actual and math.abs(actual.R-colour.R)<1 and math.abs(actual.G-colour.G)<1
            and math.abs(actual.B-colour.B)<1,'target colour parameter readback mismatch')
        if asset.intensity_parameter then
            local key=FName(asset.intensity_parameter)
            material:SetScalarParameterValue(key,level)
            assert(math.abs(material:K2_GetScalarParameterValue(key)-level)<1,'target luminance readback mismatch')
        end
    else
        material:SetScalarParameterValue(FName(asset.heat_parameter),1)
        material:SetScalarParameterValue(FName(asset.intensity_parameter),level)
        assert(math.abs(material:K2_GetScalarParameterValue(FName(asset.heat_parameter))-1)<.001,
            'target heat parameter readback mismatch')
        assert(math.abs(material:K2_GetScalarParameterValue(FName(asset.intensity_parameter))-level)<1,
            'target emission parameter readback mismatch')
    end
end
local function materialColour(g,spec)
    -- A native parameter setter may write and then throw. Cleanup must still
    -- quench every private emitter after a partially completed repaint.
    g.emissionSuspended=false
    for tier,material in pairs(g.surfaceMaterials)do
        assert(parts.matches(g.surfaceIdentities[address(material)],material),'shared thermal surface identity changed')
        paintMaterial(g,material,spec,tier)
    end
    for id,localMID in pairs(g.localMaterials)do
        if parts.matches(g.localMaterialIdentities[id],localMID)then
            paintMaterial(g,localMID,spec,g.localMaterialTiers[id]or 'clothing')
        end
    end
    once(g,'surface-levels',g.materialSpec.exposure_compensated
        and 'compensated DefaultLit sensor: skin=1 clothing=.35 gear=.12 metal=.04; original scene exposure retained; pixel appearance unverified'
        or g.materialSpec.shaded and 'DefaultLit sensor: matte tier albedo and low emissive fill; original scene exposure retained'
        or 'legacy flat thermal levels: skin=4096 clothing=1024 gear=256 metal=64; shared per flight')
    g.emissionSuspended=false
end
sensorForTier=function(g,tier)
    local existing=g.surfaceMaterials[tier]
    if existing and parts.matches(g.surfaceIdentities[address(existing)],existing)then return existing end
    if tier=='clothing'or not M.TARGET_LEVELS[tier]or g.surfaceAttempts[tier]then return g.material end
    -- Allocate at most one extra shared instance per tier. Different NPCs
    -- reuse it, and a failed allocation cannot retry every frame.
    g.surfaceAttempts[tier]=true
    local material,identity
    local ok,why=pcall(function()
        local library=load(g,'/Script/Engine.Default__KismetMaterialLibrary')
        material=library:CreateDynamicMaterialInstance(g.world,g.assets[g.materialSpec.path],FName('ZoneFPVSensor_'..tier),0)
        identity=assert(parts.identity(material),'surface material identity unavailable')
        assert(pin(g,material),'surface material retention failed')
        setSensorTextures(g,material,g.material)
        paintMaterial(g,material,g.activeSpec or g.spec,tier)
    end)
    if not ok then
        if identity then quenchMaterial(g,material,identity);release(g,material)end
        once(g,'surface-failure-'..tier,'surface tier '..tier..' unavailable: '..tostring(why)..'; clothing level retained')
        return g.material
    end
    g.surfaceMaterials[tier]=material;g.surfaceIdentities[address(material)]=identity
    return material
end
local function commit(g,s,texture)
    g.committing=true
    local spec=g.spec
    if spec.thermal then prepareMaterial(g);materialColour(g,spec) else quench(g);clearTargets(g)end
    if valid(g.illuminator)then call(g.illuminator,'K2_DestroyActor');g.illuminator=nil end
    local saturation=spec.fusion and 1 or 0
    set(g,'ColorSaturation',{X=saturation,Y=saturation,Z=saturation,W=1})
    set(g,'ColorContrast',{X=1,Y=1,Z=1,W=1})
    -- Retain the scene's exposure and its local adaptation in thermal modes.
    -- The former fixed -12-stop override made the surroundings unreadable.
    -- Returning from a passive brightening filter restores the captured bias.
    if spec.thermal then resetField(g,'AutoExposureBias')
    else set(g,'AutoExposureBias',spec.exposure or 0)end
    local gamma=spec.gamma or 1.1
    set(g,'ColorGamma',{X=gamma,Y=gamma,Z=gamma,W=1})
    set(g,'BloomIntensity',0);set(g,'SceneFringeIntensity',0)
    set(g,'ColorGain',{X=1,Y=1,Z=1,W=1})
    set(g,'ColorGradingIntensity',texture and 1 or 0)
    if texture then set(g,'ColorGradingLUT',texture)end
    g.camera.PostProcessBlendWeight=1
    if spec.illuminator then
        local ready,why=pcall(illuminator,g,s)
        if not ready then
            if valid(g.illuminator)then call(g.illuminator,'K2_DestroyActor')end
            g.illuminator=nil;once(g,'illuminator',tostring(why)..'; passive NIR fallback')
        end
    end
    g.activeMode=g.mode;g.activeSpec=spec;g.appliedLUT=texture;g.pending=false
    g.committing=false
    g.log('Vision: mode '..g.mode..' committed with '..(texture and 'complete palette' or 'RGB scene'))
end
local function commitReflectedStencil(g)
    local system=load(g,'/Script/Engine.Default__KismetSystemLibrary')
    assert(call(system,'GetConsoleVariableIntValue','r.CustomDepth')==3,'stencil buffer unavailable')
    if not g.reflectedMaterial then
        local base=assert(load(g,nativeAssets[1]),'stencil compositor unavailable')
        local library=assert(load(g,'/Script/Engine.Default__KismetMaterialLibrary'),'material library unavailable')
        local material=library:CreateDynamicMaterialInstance(g.world,base,FName('ZoneFPVReflectedThermal'),0)
        assert(valid(material) and pin(g,material),'stencil compositor retention failed')
        g.reflectedMaterial=material
        for name,value in pairs({StencilID=241,VolumeStrength=.35,WorldFloor=.08,WorldCeiling=.5}) do
            material:SetScalarParameterValue(FName(name),value)
        end
    end
    g.reflectedMaterial:SetScalarParameterValue(FName('ThermalMode'),g.mode)
    assert(g.reflectedMaterial:K2_GetScalarParameterValue(FName('ThermalMode'))==g.mode,'palette write unacknowledged')
    assert(stencilBlendWeight(g,1),'stencil compositor blend weight unacknowledged')
    g.camera.PostProcessBlendWeight=1
    g.activeMode=g.mode;g.activeSpec=g.spec;g.pending=false
    g.log('Vision: reflected stencil compositor active (mode '..g.mode..')')
end
function M.apply(s,mode,log)
    if not modes.valid(mode)then return false,'invalid vision mode'end
    local dedicated=M.dedicated(mode,s)
    local reflected=s.reflectedThermalRequested==true and modes.needsTargets(mode)
    local prior=s.vision
    if prior and prior.native then
        if prior.cleanupDone then s.vision=nil;prior=nil
        elseif dedicated and prior.mode==mode and not prior.nativeStopping then return true
        elseif dedicated and not prior.nativeStopping and prior.backendStarted
            and prior.backend.selectMode and prior.backend:selectMode(mode)then
            prior.mode=mode;prior.spec=modes.modes[mode]
            return true
        else
            if not prior.nativeStopping then M.stop(s,'vision mode changed')end
            prior.pendingMode=mode;return true,'native cleanup pending'
        end
    end
    if prior and(prior.legacyStopping or dedicated or (prior.reflectedStencil==true)~=reflected)then
        local report=M.restore(s)
        if s.vision then return false,'owned camera restoration pending'end
        prior=nil
    end -- retire all legacy fields/pins BEFORE native readiness/activation
    if prior and (not same(prior.world,s.world) or not same(prior.camera,read(s.camera,'CameraComponent')))then
        M.restore(s);prior=nil
    end
    if mode==0 then M.restore(s);return s.vision==nil,s.vision and'owned camera restoration pending'or nil end
    if prior and prior.mode==mode then return true end
    local camera=read(s.camera,'CameraComponent')
    if not valid(camera)then return false,'camera component unavailable'end
    local g=prior or {camera=camera,cameraIdentity=parts.identity(camera),actorIdentity=parts.identity(s.camera),world=s.world,worldIdentity=parts.identity(s.world),log=log or function()end,logged={},fields={},assets={},
        meshes={},meshOrder={},actors={},actorOrder={},actorCount=0,primaryWork={},backgroundWork={},cleanupWork={},pins={},freePins={},releasedPins={},pinCount=0,
        lutPins={},cursor=0,restoreCursor=0,actorCursor=0,weight=read(camera,'PostProcessBlendWeight'),
        fallbackAttempts={},targetMIDCount=0,localMaterials={},localMaterialIdentities={},localMaterialTiers={},cachedMIDs={},cachedMaterialIds={},beamMeshes={},beamCount=0,rejectedMeshes={},rejectedMeshCount=0,
        stats={candidates=0,scans=0,components=0,slots=0,rejected=0,reapplied=0,localMIDs=0,attachments=0,lateSlots=0,nullSlots=0,overlays=0}}
    s.vision=g;g.mode=mode;g.spec=modes.modes[mode];g.pending=true;g.lutFailed=false
    g.parts=g.parts or parts.new(g.world,s.pawn,s.camera)
    if dedicated then
        g.native=true;g.pending=false;g.activeMode=mode;g.activeSpec=g.spec;g.nativeStage='assets';g.assetIndex=1
        g.nativeCameraIdentity=parts.identity(camera);g.nativeActorIdentity=parts.identity(s.camera)
        nativeConfig.activeGeneration=g
        g.log('Vision: dedicated compositor queued; current scene retained until native readiness')
        return true
    end
    if reflected then
        g.reflectedStencil=true
        local applied,why=pcall(commitReflectedStencil,g)
        if applied then return true end
        s.reflectedThermalRequested=nil
        g.log('Vision: reflected stencil unavailable: '..tostring(why))
        M.restore(s)
        if s.vision then return false,'owned camera restoration pending' end
        return M.apply(s,mode,log)
    end
    local ok,err=pcall(function()
        if g.spec.fusion then commit(g,s,nil);return end
        local warm=prewarmed
        if warm and warm.mode==mode and same(warm.world,s.world) and valid(warm.camera) and valid(warm.texture)then
            if not same(warm.texture,g.lutPins[mode])then
                assert(pin(g,warm.texture),'prepared palette retention failed')
                if g.lutPins[mode]then release(g,g.lutPins[mode])end
                g.lutPins[mode]=warm.texture
            end
            -- Own a separate engine reference, never the prewarm client. Exit
            -- can release this camera without closing the next flight's cache.
            commit(g,s,warm.texture);return
        end
        if not g.lut then
            local library=load(g,'/Script/Engine.Default__KismetRenderingLibrary')
            assert(valid(library),'palette rendering library unavailable')
            local factory=M.lut or dofile(here..'vision_lut.lua')
            g.lut=factory.new(s.world,library)
        end
        local texture,state=g.lut:texture(mode)
        if valid(texture)then commit(g,s,texture)
        elseif state~='pending' then error(state)
        else g.log('Vision: preparing mode '..mode..'; retaining previous camera image')end
    end)
    if not ok then
        if not prior or g.committing then M.restore(s)else g.pending=false;g.mode=g.activeMode or 0;g.spec=g.activeSpec end
        return false,tostring(err)
    end
    return true
end
function M.useCompatibleMode(s,mode)
    local g=s.vision
    if not g or not g.native or g.mode~=mode or g.nativeStopping then return end
    local status=M.nativeStatus(s)
    local failedStartup=status and status.state=='unavailable' and not g.nativeActivated
    if not failedStartup and not g.cleanupDone then return end
    -- Retire the native attempt through the same cleanup used on a mode
    -- change. The reflected palette never shares ownership of its camera row.
    s.compatibleThermal=true
    s.reflectedThermalRequested=true
    g.log('Vision: using compatible thermal rendering: '..tostring(status.reason or status.state))
    M.apply(s,mode,g.log)
end
local function near(s,e)
    local p=s.flight and s.flight.p;local q=e.position
    if not p or not q then return false end
    local px,py,pz=read(p,'x'),read(p,'y'),read(p,'z')
    local qx,qy,qz=read(q,'X'),read(q,'Y'),read(q,'Z')
    if not finite(px) or not finite(py) or not finite(pz) or not finite(qx) or not finite(qy) or not finite(qz) then return false end
    local x,y,z=qx-px*100,qy-py*100,qz-pz*100
    return x*x+y*y+z*z<=M.RANGE_CM^2
end
local function current(s,actor)
    return valid(actor) and same(call(actor,'GetWorld'),s.world) and not same(actor,s.pawn)
end
local function distanceSq(s,e)
    local p=s.flight.p;local q=e.position
    return (q.X-p.x*100)^2+(q.Y-p.y*100)^2+(q.Z-p.z*100)^2
end
local retireActor
local function within(s,e,cm)
    local ok,distance=pcall(distanceSq,s,e)
    return ok and finite(distance)and distance>=0 and distance<=cm^2
end
local function retainedRange(g,s,tracked,e)
    return near(s,e)or g.native and tracked and within(s,e,27500)
        and(tracked.prefetched or tracked.retentionPendingUntil and g.now<=tracked.retentionPendingUntil)
end
local function setNearAuditActor(g,tracked,value)
    g.nativeNearAuditActors=g.nativeNearAuditActors or{}
    g.nativeNearAuditSet=g.nativeNearAuditSet or{}
    if value and not tracked.retired and not g.nativeNearAuditSet[tracked]then
        g.nativeNearAuditSet[tracked]=true;g.nativeNearAuditActors[#g.nativeNearAuditActors+1]=tracked
    elseif not value and g.nativeNearAuditSet[tracked]then
        g.nativeNearAuditSet[tracked]=nil
        for i=#g.nativeNearAuditActors,1,-1 do if g.nativeNearAuditActors[i]==tracked then table.remove(g.nativeNearAuditActors,i);break end end
    end
end
local function backgroundJob(job)
    for _=1,16 do
        if not job then return false end
        if job.tracked then return job.tracked.prefetchBackground==true end
        job=job.parent
    end
    return false
end
local capacityBlocked,checkCapacityClosures
local function backgroundPreparing(g)
    if g.nativeAuditEventPolicy then return g.nativeFieldPreparing==true end
    return g.nativeAreaPreparing==true
end
local function prefetchCounts(g)
    local roots,meshes=0,0
    for _,tracked in pairs(g.actors)do if tracked.prefetchBackground and not tracked.retired then roots=roots+1 end end
    for _,record in ipairs(g.meshOrder)do if record.nativeBackground then meshes=meshes+1 end end
    g.nativePrefetchRoots=roots;g.nativePrefetchParts=meshes
end
local function prefetchReady(g,root)
    local status=g.prefetchStatus or{}
    return not backgroundPreparing(g)and not g.nativeWarming and status.active==true
        and status.nativeComponentCapture==true and #g.meshOrder<384 and(status.liveRecords or 512)<384
        and(root and g.actorCount<80 and(status.liveRoots or 96)<80
            or not root and g.actorCount<=80 and(status.liveRoots or 96)<=80)
end
local function prefetchLimits(g)
    local status=g.prefetchStatus or{}
    if status.eventDrivenFields==true and status.backgroundRootLimit==80 and status.backgroundPartLimit==384 then return 80,384 end
    if status.eventDrivenFields==true and status.backgroundRootLimit==8 and status.backgroundPartLimit==128 then return 8,128 end
    return 4,64 -- legacy/injected backends cannot enlarge production reservations
end
local function prefetchRoom(g,root)
    local status=g.prefetchStatus or{};local roots,parts=prefetchLimits(g)
    return prefetchReady(g,root)
        and math.max(g.nativePrefetchParts or 0,status.backgroundRecords or parts)<parts
        and(not root or math.max(g.nativePrefetchRoots or 0,status.backgroundRoots or roots)<roots)
end
local function prefetchCooling(g,entry)
    for _,row in ipairs(g.nativePrefetchCooldowns or{})do
        if row.key==(entry.key or entry)and g.now<row.untilAt then return true end
    end
    return false
end
local function prefetchReplacementReady(g)
    local status=g.prefetchStatus or{}
    return prefetchReady(g,true)and not status.logicalPhasePending
        and(status.componentCleanupDebt or 0)==0 and g.now>=(g.nativePrefetchEvictAt or 0)
end
local function replaceFarPrefetch(g,s,entry)
    if not prefetchReplacementReady(g)then return false end
    local distance=distanceSq(s,entry);local chosen,farthest
    for id,tracked in pairs(g.actors)do
        if tracked.prefetchBackground and not tracked.retired and tracked.areaDiscovered
            and not tracked.pending and not tracked.backgroundPending and not near(s,tracked.entry)then
            local d=distanceSq(s,tracked.entry)
            if not farthest or d>farthest then chosen,farthest=id,d end
        end
    end
    -- A25m improvement and1s replacement cadence prevent oscillating boundary
    -- actors from churning native leases. Foreground roots are never victims.
    if not chosen or math.sqrt(farthest)-math.sqrt(distance)<2500 then return false end
    local tracked=g.actors[chosen];local cooldowns={}
    for _,row in ipairs(g.nativePrefetchCooldowns or{})do if g.now<row.untilAt then cooldowns[#cooldowns+1]=row end end
    if #cooldowns>=4 then table.remove(cooldowns,1)end
    cooldowns[#cooldowns+1]={key=tracked.entry.key or tracked.entry,untilAt=g.now+2};g.nativePrefetchCooldowns=cooldowns
    g.nativePrefetchEvictAt=g.now+1
    -- No native request is entered here. Existing exact component cleanup
    -- keeps every lease/debt charged until acknowledged; admission still uses
    -- this backend's finite reservation after actual release.
    retireActor(g,chosen,tracked,false)
    return true
end
local function setBackground(g,tracked,value)
    if tracked.prefetchBackground==value then return true end
    local added=0
    if value then
        for _,record in ipairs(g.meshOrder)do if record.ownership.root==tracked.root and not record.nativeBackground then added=added+1 end end
        local _,parts=prefetchLimits(g)
        if (g.nativePrefetchParts or 0)+added>parts then return false end
    end
    local rootPort=type(g.backend.setRootBackground)=='function'
    if rootPort then
        local accepted,why=g.backend:setRootBackground(tracked.root,value)
        if not accepted then return false,why end
    end
    tracked.prefetchBackground=value
    if not value and tracked.prefetchCapped then
        tracked.areaDiscovered=nil;tracked.prefetchCapped=nil;tracked.nextScan=g.now
    end
    for _,record in ipairs(g.meshOrder)do if record.ownership.root==tracked.root then
        record.nativeBackground=value
        if not rootPort and type(g.backend.setComponentBackground)=='function'then g.backend:setComponentBackground(record,value)end
    end end
    local job=tracked.pending
    if not value and job and job.initial and job.prefetchInitial then
        job.prefetchInitial=nil;g.nativePrefetchInitialScans=math.max(0,(g.nativePrefetchInitialScans or 0)-1)
        g.initialScans=(g.initialScans or 0)+1
    end
    if not value then
        -- Promotion moves the existing discovery continuation, never a field
        -- lease or an entered native request, into foreground priority.
        for index=#g.backgroundWork,1,-1 do
            local head=g.backgroundWork[index];local parent=head;local owns=false
            for _=1,16 do if not parent then break end;if parent.tracked==tracked then owns=true;break end;parent=parent.parent end
            if owns then table.remove(g.backgroundWork,index);head.priority=true;g.primaryWork[#g.primaryWork+1]=head end
        end
    end
    return true
end
local function maintainPrefetch(g,s,status)
    g.prefetchStatus=status;prefetchCounts(g)
    local retired=false;local rows={};for _,id in ipairs(g.actorOrder)do rows[#rows+1]=id end
    for _,id in ipairs(rows)do
        local tracked=g.actors[id]
        if tracked and g.nativeAuditEventPolicy and not tracked.retired and not tracked.prefetched then
            local e=tracked.entry;local cache=s.worldExperiments and s.worldExperiments.byAddress
            local root=tracked.root
            local current=cache and cache[root.identity.address]==e and not e.expired and not e.suspended and not e.hiddenNPC
                and e.actor==root.actor and e.key==root.identity.address and e.name==root.identity.name
            if near(s,e)then tracked.retentionPendingUntil=nil;tracked.retentionPendingStarted=nil
            elseif current and within(s,e,tracked.retentionPendingStarted and 27500 or 25000)
                and status.eventDrivenFields==true and status.backgroundRootLimit==80 and status.backgroundPartLimit==384
                and #g.meshOrder<=M.MAX_MESHES and(status.liveRecords or M.MAX_MESHES)<=M.MAX_MESHES
                and g.actorCount<=M.MAX_ACTORS and(status.liveRoots or M.MAX_ACTORS)<=M.MAX_ACTORS
                and(status.backgroundRecords or 384)+#(tracked.nativeAuditParts or{})<=384
                and(status.backgroundRoots or 80)<80 then
                local accepted,why=setBackground(g,tracked,true)
                if accepted then
                    tracked.prefetched=true;tracked.retentionPendingUntil=nil;tracked.retentionPendingStarted=nil
                else
                    local healthy=why=='pending'and type(g.backend.fieldExpectation)=='function'
                        and tracked.nativeAuditParts and #tracked.nativeAuditParts>0
                    if healthy then
                        for _,record in ipairs(tracked.nativeAuditParts)do
                            local _,_,state=g.backend:fieldExpectation(record)
                            if record.retiring or state~='active'then healthy=false;break end
                        end
                    end
                    if healthy then
                        tracked.retentionPendingStarted=tracked.retentionPendingStarted or g.now
                        tracked.retentionPendingUntil=tracked.retentionPendingStarted+M.SUSPEND_SECONDS
                    else tracked.retentionPendingUntil=nil end
                end
            else tracked.retentionPendingUntil=nil end
        end
        if tracked and tracked.prefetched then
            local cache=s.worldExperiments and s.worldExperiments.byAddress
            local replacement=cache and cache[tracked.root.identity.address]
            -- The existing work-phase refresh must close a replaced scanner
            -- table's identity/root before it changes this generation's rows.
            -- Do not retire an expired old alias ahead of that normal proof.
            if not(replacement and replacement~=tracked.entry and not replacement.expired)then
            local e=tracked.entry
            if near(s,e)then setBackground(g,tracked,false)
            elseif not tracked.prefetchBackground then
                if prefetchRoom(g,true)and setBackground(g,tracked,true)then
                elseif not retired then retireActor(g,id,tracked,false);retired=true end
            end
            if not retired and tracked.prefetchBackground and(e.expired or e.hiddenNPC or not within(s,e,27500))then
                retireActor(g,id,tracked,false);retired=true
            end
            end
        end
    end
    prefetchCounts(g)
    local event=status.eventDrivenFields==true and status.backgroundRootLimit==80 and status.backgroundPartLimit==384
    local roots,parts=prefetchLimits(g)
    -- Existing healthy fields allocate nothing during demotion. Retain their
    -- exact leases within the real background and total quotas; the separate
    -- NEW background admission gate above still reserves128parts/16roots.
    local totalParts=event and M.MAX_MESHES or 384;local totalRoots=event and M.MAX_ACTORS or 80
    local full=#g.meshOrder>=totalParts or(status.liveRecords or 0)>=totalParts or g.actorCount>=totalRoots or(status.liveRoots or 0)>=totalRoots
    local over=#g.meshOrder>totalParts or(status.liveRecords or 0)>totalParts or g.actorCount>totalRoots or(status.liveRoots or 0)>totalRoots
        or math.max(g.nativePrefetchParts or 0,status.backgroundRecords or 0)>parts
        or math.max(g.nativePrefetchRoots or 0,status.backgroundRoots or 0)>roots
    if not retired and(over or backgroundPreparing(g)and full)then
        local chosen,farthest
        for id,tracked in pairs(g.actors)do if tracked.prefetchBackground then
            local ok,distance=pcall(distanceSq,s,tracked.entry)
            if ok and(not farthest or distance>farthest)then chosen,farthest=id,distance end
        end end
        if chosen then retireActor(g,chosen,g.actors[chosen],false);prefetchCounts(g)end
    end
end
local function areaTracked(g,e)
    local row=e and(e.key~=nil and g.actors[e.key]or g.areaByEntry and g.areaByEntry[e])
    local id=row and row.root and row.root.identity and row.root.identity.address
    -- Passive restoration clears actor membership. A weak advisory alias may
    -- outlive it and must not preserve an old nextScan/admission barrier.
    return row and not row.retired and id and g.actors[id]==row and row or nil
end
local function updateNativeArea(g,s,status)
    -- Regional preparation uses published cache metadata, never projection,
    -- camera heading, render recency or a new engine enumeration. A complete
    -- census rotates through at most16 cached rows per existing update.
    local area=g.nativeArea or{cursor=0,periodicScansDeferred=0,periodicScanEscapes=0,lastProgressAt=g.now};g.nativeArea=area
    local entries=s.worldExperiments and s.worldExperiments.entries or{}
    if not area.counting then
        -- Finish one finite published-table/count snapshot. Travel or a new
        -- cache publication cannot restart a long pass before its tail is seen.
        -- These counters only schedule work: each selected row, root and native
        -- operation still renews current identity/world/attachment authority.
        local p=s.flight and s.flight.p
        area.entries=entries;area.entryCount=#entries;area.cursor=0
        area.origin=p and{x=p.x,y=p.y,z=p.z}or nil
        area.counting={roots=0,hidden=0,suspended=0,eligible=0,notDiscovered=0,discovering=0,discovered=0,capacityBlocked=0}
    end
    local counts=area.counting
    for _=1,math.min(16,area.entryCount-area.cursor)do
        area.cursor=area.cursor+1;local e=area.entries[area.cursor]
        if e and not e.expired and finite(e.type)and e.type>=1 and e.type<=2 and near(s,e)then
            counts.roots=counts.roots+1
            if e.hiddenNPC then counts.hidden=counts.hidden+1
            elseif e.suspended then counts.suspended=counts.suspended+1
            else
                counts.eligible=counts.eligible+1
                local tracked=areaTracked(g,e)
                if not tracked and area.entries==entries and within(s,e,1000)then
                    -- The census already read this published row. Preserve a
                    -- bounded advisory hint so a nearby late cache entry does
                    -- not wait for the older far discovery window to drain.
                    local hint=g.nativeNearDiscovery;local d=distanceSq(s,e);local prior=math.huge
                    if hint then local ok,value=pcall(distanceSq,s,hint.entry);if ok and finite(value)then prior=value end end
                    if not hint or hint.entries~=entries or g.now-hint.at>1
                        or areaTracked(g,hint.entry)or d<prior then
                        g.nativeNearDiscovery={entry=e,entries=entries,at=g.now}
                    end
                end
                if capacityBlocked and capacityBlocked(g,s,e,status)then counts.capacityBlocked=counts.capacityBlocked+1
                elseif tracked and tracked.entry==e and not tracked.retired and tracked.areaDiscovered then counts.discovered=counts.discovered+1
                elseif tracked and tracked.entry==e and not tracked.retired and(tracked.pending or tracked.backgroundPending)then counts.discovering=counts.discovering+1
                else counts.notDiscovered=counts.notDiscovered+1 end
            end
        end
    end
    if area.cursor>=area.entryCount then
        for key,value in pairs(counts)do area[key]=value end
        area.censusSource=area.entries;area.censusSize=area.entryCount
        area.cursor=0;area.counting=nil;area.entries=nil;area.censusReady=true
    end
    area.queuedFields=status.foregroundPendingRecords or status.pendingRecords or 0;area.armedFields=status.assignedSlots or 0
    area.settling=status.foregroundSettling or status.pendingSettlingRefreshes or 0;area.periodic=status.pendingPeriodicRefreshes or 0
    -- This is an advisory scheduling barrier, not native field authority.
    -- A finished finite pass remains useful while the next bounded pass reads
    -- appended/replaced cache metadata. Requiring an exact current table/count
    -- here makes harmless continuous cache publication fence background work
    -- forever, even though every pass reaches its own tail. New/changed rows
    -- enter the next finite census and normal discovery; all selected actors,
    -- roots, captures and writes still require their independent fresh proofs.
    -- A single-tick census cannot cover a new multi-tick region. Once
    -- a multi-tick pass completes, keep its result through incremental
    -- cache churn. A doubling of the snapshot requires a fresh pass.
    local previous=area.censusSize or 0
    local censusCurrent=area.censusReady==true and (area.entryCount<=16
        or (previous>16 and area.entryCount<previous*2))
    g.nativeAreaPreparing=not censusCurrent or(area.notDiscovered or 0)>0 or(area.discovering or 0)>0
        or(g.initialScans or 0)>0 or area.queuedFields>0 or area.settling>0
    -- Metadata completeness is deliberately kept separate from this native
    -- scheduling barrier. A long low-priority tree walk must not suppress
    -- already-owned background roots after known foreground work drained.
    g.nativeFieldPreparing=g.nativeAreaPreparing
    if status.eventDrivenFields==true then
        g.nativeFieldPreparing=not censusCurrent or(area.notDiscovered or 0)>0
            or(g.initialScans or 0)>0 or area.queuedFields>0 or area.settling>0
    end
    local progress=g.stats.slots+(area.discovered or 0)
    if progress~=area.progress then area.progress=progress;area.lastProgressAt=g.now end
    return g.nativeAreaPreparing
end
local function deferAreaRepeat(g,tracked)
    if not g.nativeAreaPreparing or not tracked then return false end
    local area=g.nativeArea
    -- All first direct bodies keep priority. Once those passes drained, an
    -- older full hierarchy is not a barrier to discovering a late body part.
    -- Selection below uses oldest due time; one close repeating actor cannot
    -- consume every regional refresh turn.
    if g.nativeAuditEventPolicy and g.nativeCaptureCandidates and not tracked.pending
        and(g.initialScans or 0)==0 and area and(area.notDiscovered or 0)==0 then return false end
    if tracked.backgroundPending and not tracked.areaDiscovered then return true end
    if not tracked.areaDiscovered then return false end
    local area=g.nativeArea
    return not area or g.now-(area.lastProgressAt or g.now)<1 or g.now<(area.nextPeriodicScanAt or 0)
end
-- All native work stays on the Lua state supplied by EngineTick. Lua-created
-- coroutine states are not registered in UE4SS LuaMadeSimple and even IsValid
-- rejects those states. Explicit phase records retain only the pending work.
local function reservedAdvisory(g,job)
    local reservation=g.nativeCapacityReservation
    return reservation and reservation.job==job and reservation.tracked==job.tracked
        and job.tracked.capacityUntracked and g.actors[job.actorId]==nil
end
local function rootReady(g,job,s)
    if g.actors[job.actorId]~=job.tracked and not reservedAdvisory(g,job)
        or job.entry.expired or job.entry.suspended then return false end
    if g.nativeCaptureCandidates then
        local function current()return not g.nativeStopping and(not s or s.vision==g)end
        local function query(object,method,...)
            if not current()then return end
            local value=call(object,method,...)
            if current()then return value end
        end
        local function matches(saved,object)
            if not saved or query(object,'IsValid')~=true
                or query(object,'HasAnyFlags',0x18030)==true
                or query(object,'IsBeingDestroyed')==true or query(object,'IsActorBeingDestroyed')==true
                or not current()or query(object,'GetAddress')~=saved.address
                or query(query(object,'GetClass'),'GetAddress')~=saved.class then return false end
            local name=query(object,'GetFName')
            local ok,equal=pcall(function()return name~=nil and name==saved.name end)
            return current()and ok and equal
        end
        if not current()then return false end
        local root=job.tracked.root
        if not matches(root.identity,job.entry.actor)then return false end
        local component=read(job.entry.actor,'RootComponent')
        if not current()then return false end
        local sameRoot=root.component and matches(root.component,component)
            or not root.component and query(component,'IsValid')~=true
        return current()and sameRoot
    end
    return g.parts:rootCurrent(job.tracked.root)
end
local function queueJob(g,job)
    local key=job.kind=='restore'and 'cleanupWork'or job.priority and 'primaryWork'or 'backgroundWork'
    if not job.nativeWorkOrder then
        g.nativeWorkSerial=(g.nativeWorkSerial or 0)+1;job.nativeWorkOrder=g.nativeWorkSerial
    end
    g[key]=g[key]or {};g[key][#g[key]+1]=job
end
local function takeJob(g,key,s)
    if g.native and key=='cleanupWork'and g.nativeLogicalPending then return false end
    local queue=g[key]
    if queue and #queue>0 then
        local index=1
        if g.native and key=='backgroundWork'then
            index=nil
            for at,head in ipairs(queue)do
                if not backgroundJob(head)or not backgroundPreparing(g) then index=at;break end
            end
            if index and g.nativeAuditEventPolicy and s then
                -- Alternate one urgent nearby hierarchy with the original
                -- eligible FIFO lane. This reuses the same scan steps/query
                -- allowance; neither old distant jobs nor near jobs vanish.
                local urgent,closest
                if not g.nativeNearBackgroundLast then
                    for at,head in ipairs(queue)do
                        if head.kind=='scan'and(not backgroundJob(head)or not backgroundPreparing(g))
                            and head.entry and not head.entry.expired and not head.entry.suspended
                            and head.tracked and not head.tracked.retired and within(s,head.entry,1000)then
                            local d=distanceSq(s,head.entry)
                            if not closest or d<closest then urgent,closest=at,d end
                        end
                    end
                end
                g.nativeNearBackgroundLast=urgent~=nil
                index=urgent or index
            end
        end
        if g.native and key=='primaryWork'and s then
            -- Distance only orders already queued work; every selected phase
            -- still renews its exact actor/root/component authority below.
            -- A nearby completed core must not wait for every distant core
            -- before its own modular clothing can enter the same primary lane.
            local closest=math.huge;local oldest,oldestOrder,initial,initialDistance
            for at,head in ipairs(queue)do
                local job=head;local entry
                for _=1,16 do
                    if not job then break end
                    entry=job.entry or job.record and job.record.entry
                    if entry then break end
                    job=job.parent
                end
                local distance=entry and near(s,entry)and distanceSq(s,entry)or math.huge
                if distance<closest then closest,index=distance,at end
                if g.nativeAuditEventPolicy then
                    local order=head.nativeWorkOrder or math.huge
                    if not oldestOrder or order<oldestOrder then oldest,oldestOrder=at,order end
                    if job and job.initial and(not initialDistance or distance<initialDistance)then initial,initialDistance=at,distance end
                end
            end
            if g.nativeAuditEventPolicy then
                -- A continuation keeps its original order across queueJob.
                -- Urgent initial bodies within10m get at most3 priority
                -- turns per oldest turn; ordinary regional work alternates
                --1:1 with the oldest pure Lua continuation. Entered native phases and cleanup are
                -- separate lanes and cannot be preempted by this ordering.
                local urgent=initial and initialDistance<=1000^2
                local priority=urgent and(g.nativePrimaryPriorityStreak or 0)<3
                    or not urgent and not g.nativePrimaryLastPriority
                if priority then
                    index=initial or index;g.nativePrimaryLastPriority=true
                    g.nativePrimaryPriorityStreak=(g.nativePrimaryPriorityStreak or 0)+1
                else
                    index=oldest or index;g.nativePrimaryLastPriority=false;g.nativePrimaryPriorityStreak=0
                end
            end
        elseif key=='primaryWork'and (g.coreScans or 0)>0 then
            index=nil
            for at,head in ipairs(queue)do
                local job=head
                while job do
                    if job.corePending then index=at;break end
                    job=job.parent
                end
                if index then break end
            end
        end
        if index then g.workJob=table.remove(queue,index);return true end
    end
    return false
end
local function forgetRecord(g,r)
    local tracked=r.nativeAuditOwner
    if tracked and tracked.nativeAuditParts then
        for i=#tracked.nativeAuditParts,1,-1 do if tracked.nativeAuditParts[i]==r then table.remove(tracked.nativeAuditParts,i);break end end
        if #tracked.nativeAuditParts==0 then setNearAuditActor(g,tracked,false)end
        r.nativeAuditOwner=nil
    end
    for i=#g.meshOrder,1,-1 do if g.meshOrder[i]==r then table.remove(g.meshOrder,i);break end end
    g.meshes[r.id]=nil
end
local function releaseCore(g,job)
    if job.corePending then job.corePending=false;g.coreScans=math.max(0,(g.coreScans or 0)-1)end
end
local function releaseBody(g,job)
    releaseCore(g,job)
    if job.initial then
        job.initial=false
        local key=job.prefetchInitial and'nativePrefetchInitialScans'or'initialScans'
        g[key]=math.max(0,(g[key]or 0)-1)
    end
    if job.tracked and job.tracked.pending==job then
        job.tracked.pending=nil;job.tracked.nextScan=g.now+1
    end
end
local beginRestore,finishJob
local capacityPreflightStep
retireActor=function(g,id,tracked,rootRevoked)
    if not tracked or tracked.retired then return end
    tracked.retired=true;tracked.nativeCapacityMiss=nil
    if g.native then setNearAuditActor(g,tracked,false)end
    if g.areaByEntry and g.areaByEntry[tracked.entry]==tracked then g.areaByEntry[tracked.entry]=nil end
    -- A delayed scan can outlive a cache-row replacement for this address.
    -- Retire only its own generation; it has no authority over the new row
    -- or the replacement row's material transactions.
    if g.actors[id]==tracked then
        g.actors[id]=nil;g.actorCount=g.actorCount-1
        for i=#g.actorOrder,1,-1 do if g.actorOrder[i]==id then table.remove(g.actorOrder,i);break end end
    end
    -- A native root change revokes the entire old generation. Cancel its
    -- continuations with Lua identities before any further native getter;
    -- retaining them behind hundreds of live audits delays baseline release.
    local function owns(head)
        local job=head
        while job do
            if job.tracked==tracked or job.record and job.record.ownership.root==tracked.root then return true end
            job=job.parent
        end
        return false
    end
    local function cancel(head)
        while head do
            local parent=head.parent;head.parent=nil
            finishJob(g,head);head=parent
        end
    end
    if g.workJob and owns(g.workJob)then
        local job=g.workJob;g.workJob=nil;cancel(job)
    end
    for _,key in ipairs({'primaryWork','backgroundWork','cleanupWork'})do
        local queue=g[key]or {}
        for index=#queue,1,-1 do
            if owns(queue[index])then cancel(table.remove(queue,index))end
        end
    end
    -- All old discovery continuations are cancelled before this optional
    -- identity query. Expiry/range metadata alone need only local cleanup;
    -- a changed actual root still revokes the complete captured generation.
    if g.native and rootRevoked==nil then rootRevoked=not g.parts:rootCurrent(tracked.root)end
    -- Each exact component retains one restoration transaction, including
    -- staged but unwritten originals. Obsolete scan parents grant no work.
    for _,r in ipairs(g.meshOrder)do
        if r.actorId==id and r.ownership.root==tracked.root then
            r.retiring=true;r.nativeRootRevoked=rootRevoked==true;beginRestore(g,r);queueJob(g,g.workJob);g.workJob=nil
        end
    end
end
local function suspensionExpired(g,root)
    if not root.entry.suspended then root.suspendedAt=nil;return false end
    -- Missing scanner samples pause native work briefly. A permanent miss
    -- must release the initial-scan barrier and retained original materials.
    root.suspendedAt=root.suspendedAt or g.now
    return g.now-root.suspendedAt>=M.SUSPEND_SECONDS
end
finishJob=function(g,job)
    if job.record then job.record.busy=false end
    if job.kind=='scan'and job.tracked then
        clearChildSamples(job)
        if g.nativeCapacityReservation and g.nativeCapacityReservation.job==job then g.nativeCapacityReservation=nil end
        if job.nativeRecoveryEvent then
            local event=job.nativeRecoveryEvent;job.nativeRecoveryEvent=nil
            if job.nativeRecoveryComplete and not g.nativeStopping and not job.tracked.retired
                and g.actors[job.actorId]==job.tracked and rootReady(g,job)
                and parts.matches(g.worldIdentity,call(job.entry.actor,'GetWorld'))then
                g.backend:completeDiscoveryRecovery(event,job.tracked.root)
            else g.backend:cancelDiscoveryRecovery(event)end
        end
        if g.native and job.discoveryComplete and not job.tracked.retired and g.actors[job.actorId]==job.tracked then
            job.tracked.areaDiscovered=true -- advisory completion, never a native field/renderer proof
        end
        releaseBody(g,job)
        if job.tracked.backgroundPending==job then job.tracked.backgroundPending=nil end
        if job.counted then
            job.counted=false;g.pendingScans=math.max(0,(g.pendingScans or 0)-1)
        end
    end
    if g.workJob==job then g.workJob=job.parent end
end
beginRestore=function(g,r,parent)
    -- Staged slots have never been written but still own retention pins.
    for slot,original in pairs(r.capturing or {})do
        r.originals[slot]=original;r.originalIdentities[slot]=r.capturingIdentities and r.capturingIdentities[slot]
    end
    r.capturing=nil;r.capturingIdentities=nil
    local slots={};for slot in pairs(r.originals)do slots[#slots+1]=slot end
    r.busy=true
    g.workJob={kind='restore',record=r,slots=slots,index=1,parent=parent,priority=parent and parent.priority}
end
local function beginMesh(g,r,n,asset,kind,mode,parent)
    local added,identities={},{}
    r.capturing=added;r.capturingIdentities=identities;r.busy=true
    g.workJob={kind='mesh',stage='capture',record=r,n=n,asset=asset,renderer=kind,mode=mode,
        slot=0,added=added,identities=identities,nulls=0,changed=0,parent=parent,priority=parent and parent.priority}
end
local function inspectMesh(g,job,mesh,attachment,bodyOnly,capacityCandidate)
    if g.native and job.tracked.prefetchBackground and not prefetchRoom(g,false)then return end
    local id=address(mesh);if not id then return end
    local existing=g.meshes[id]
    if existing then
        -- A completed hierarchy pass alone never renews a skipped leaf. Only
        -- the actual observed existing component can produce this rare clean
        -- recovery observation, after the ordinary three attempts exhausted.
        if g.native and type(g.backend.wantsDiscoveryRecovery)=='function'
            and existing.ownership.root==job.tracked.root and existing.entry==job.entry
            and g.backend:wantsDiscoveryRecovery(existing)
            and parts.matches(existing.ownership.identity,mesh)then
            local fresh=parts.nativeCandidate(job.tracked.root,mesh)
            if fresh and parts.matches(existing.ownership.owner,fresh.owner.object)then
                local asset,kind=physicalRenderer(g,mesh)
                local tier=asset and nativeComponentTier(mesh,asset,kind,job.entry.type)
                if tier and parts.matches(fresh.identity,mesh)
                    and parts.matches(fresh.owner,call(mesh,'GetOwner'))then
                    job.nativeRecoveryEvent=job.nativeRecoveryEvent or g.backend:beginDiscoveryRecovery(job.tracked.root)
                    if job.nativeRecoveryEvent then g.backend:observeDiscoveryRecovery(job.nativeRecoveryEvent,existing,fresh)end
                end
            end
        end
        return
    end
    local ownership=g.nativeCaptureCandidates and parts.nativeCandidate(job.tracked.root,mesh)
        or not g.nativeCaptureCandidates and g.parts:capture(job.tracked.root,mesh)
    if not ownership then
        once(g,'ownership-filter','thermal material left intact: component has no exact current NPC attachment lease (not a HUD scanner decision): '..materialName(mesh));return
    end
    local asset,kind=physicalRenderer(g,mesh)
    if bodyOnly and kind~='skinned'then return end
    if not asset or read(job.entry.actor,'bHidden')==true or (g.rejectedMeshes[id]or -math.huge)>g.now then return end
    g.stats.components=g.stats.components+1
    local fieldTier,assetName,componentName,rendererIdentity
    if g.native or g.reflectedStencil then
        fieldTier,assetName,componentName=nativeComponentTier(mesh,asset,kind,job.entry.type)
        -- Retain this already classified renderer as an advisory baseline.
        -- Otherwise an asset changed after ARM but before the first active
        -- audit would silently become that audit's healthy initial value.
        -- Native capture and every requested dirty operation still renew
        -- their complete leaf/owner/root/world/view authority independently.
        if fieldTier then rendererIdentity=parts.identity(asset)end
    end
    if (g.native or g.reflectedStencil) and not fieldTier then return end
    local n=(g.native or g.reflectedStencil) and 1 or call(mesh,'GetNumMaterials')
    if not finite(n)or n%1~=0 or n<1 or n>M.MAX_SLOTS then return end
    if not capacityCandidate and #g.meshOrder>=M.MAX_MESHES then
        if g.native and fieldTier then
            job.tracked.nativeCapacityDenied=true
            -- One already observed positive child may sit beyond the capped
            -- direct-body array. Keep only its advisory identity; a later
            -- capacity pass must renew its leaf/owner/renderer before use.
            job.tracked.nativeCapacityMiss={mesh=mesh,identity=ownership.identity}
        end
        return
    end
    return {id=id,mesh=mesh,ownership=ownership,asset=asset,renderer=kind,n=n,
        componentName=g.native and assetName or materialName(asset),fieldTier=fieldTier,attachment=attachment,
        nativeRendererIdentity=rendererIdentity,nativeAssetName=assetName,nativeComponentName=componentName}
end
local function offerNativeComponent(g,r,tier,assetName,componentName,renderer,s,renderChanged)
    local reservation=g.nativeCapacityReservation
    if reservation and r.ownership.root~=reservation.tracked.root then
        -- Existing active repairs allocate no new component/root. Other new
        -- admissions wait until this nearest actor consumes its reserved room.
        local state
        if type(g.backend.fieldExpectation)=='function'then local _,_,value=g.backend:fieldExpectation(r);state=value end
        if state~='active'then return false,'actor capacity reserved'end
    end
    r.nativeTier=tier;r.tiers[0]=tier
    local tracked=g.actors[r.actorId]
    local current=tracked and tracked.root==r.ownership.root and tracked.entry==r.entry
        and not r.entry.expired and not r.entry.suspended
    local core=current and tracked.core
    r.nativePriority=core~=nil and core.identity==r.ownership.identity
        or core~=nil and core.mesh==r.mesh or false
    local distance
    if current and s and r.entry.position then
        local ok,value=pcall(distanceSq,s,r.entry)
        if ok and finite(value)and value>=0 then distance=value end
    end
    if r.nativeComponent then
        local accepted,reason=g.backend:auditComponent(r,tier,distance,renderChanged)
        if g.nativeAuditEventPolicy and(accepted or reason=='already queued'or reason=='phase pending')then g.nativeAuditWorkQueued=true end
        return accepted,reason
    end
    local accepted,reason=g.backend:offerComponent(r,tier,distance)
    if accepted then
        if g.nativeAuditEventPolicy then g.nativeAuditWorkQueued=true end
        r.nativeComponent=true;g.stats.slots=g.stats.slots+1
        nativeDiscoverySample(g,tier,renderer,assetName,componentName)
    end
    return accepted,reason
end
local function prepareInspected(g,job,item,s)
    if g.nativeCapacityReservation and job.tracked~=g.nativeCapacityReservation.tracked then return end
    if not item or g.meshes[item.id]or not parts.matches(item.ownership.identity,item.mesh)then return end
    local r={id=item.id,mesh=item.mesh,actor=job.entry.actor,actorId=job.actorId,entry=job.entry,ownership=item.ownership,
        localMIDs={},originals={},originalIdentities={},tiers={},componentName=item.componentName,nativeTier=item.fieldTier,nextAudit=0,attachment=item.attachment,
        nativeBackground=job.tracked.prefetchBackground==true,
        nativeRendererIdentity=item.nativeRendererIdentity,nativeRendererKind=g.native and item.renderer or nil}
    g.meshes[item.id]=r;g.meshOrder[#g.meshOrder+1]=r
    local missed=job.tracked.nativeCapacityMiss
    if missed and parts.matches(missed.identity,item.mesh)then job.tracked.nativeCapacityMiss=nil end
    if r.nativeBackground then g.nativePrefetchParts=(g.nativePrefetchParts or 0)+1 end
    if g.reflectedStencil then
        r.nextAudit=g.now+.75
        local applied,why=stencilFields.apply(r,function(restoring)return meshCurrent(g,r,restoring)end,item.fieldTier)
        if applied then g.stats.slots=g.stats.slots+1
        else once(g,'reflected-field-'..tostring(why),'stencil component skipped: '..tostring(why)) end
        return
    end
    if g.native then
        local tracked=job.tracked
        tracked.nativeAuditParts=tracked.nativeAuditParts or{}
        tracked.nativeAuditParts[#tracked.nativeAuditParts+1]=r;r.nativeAuditOwner=tracked
        setNearAuditActor(g,tracked,within(s,job.entry,1000))
        -- Inspection and this pure-Lua offer share one guarded scanner step.
        -- No deferred metadata reread or two extra work phases are needed:
        -- the backend still acquires its own full native lease before a write.
        offerNativeComponent(g,r,item.fieldTier,item.nativeAssetName,item.nativeComponentName,item.renderer,s)
        r.nextAudit=g.now+.2
        return
    end
    beginMesh(g,r,item.n,item.asset,item.renderer,'new',job)
end
local function prepareMesh(g,job,mesh,attachment,bodyOnly,s)
    prepareInspected(g,job,inspectMesh(g,job,mesh,attachment,bodyOnly),s)
end
local function patchMaterial(material)
    local raw=materialName(material):lower()
    local name=raw:match('([^/%.:]+)$')or raw
    name='_'..name:gsub('[^a-z0-9]+','_')..'_'
    return name:find('_chevron_',1,true)or name:find('_patch_',1,true)
        or name:find('_emblem_',1,true)or name:find('_badge_',1,true)
end
local function primaryPatch(g,mesh)
    -- This is read-only priority advice. Prove the exact component before
    -- each native getter; actual capture and setters retain their full lease.
    local identity=parts.identity(mesh)
    if not identity or not parts.matches(identity,mesh)then return end
    if g.native then
        local asset,kind=physicalRenderer(g,mesh)
        local name=asset and materialName(asset):lower()or ''
        return kind~='skinned'or name:find('chevron',1,true)or name:find('patch',1,true)or name:find('emblem',1,true),identity
    end
    local record=g.meshes[identity.address]
    if record and record.patchOnly~=nil and parts.matches(record.ownership.identity,mesh)then
        return record.patchOnly,identity
    end
    if call(mesh,'GetNumMaterials')~=1 or not parts.matches(identity,mesh)then return false end
    local material=unwrap(call(mesh,'GetMaterial',0))
    return valid(material)and patchMaterial(material),identity
end
local function coreSurface(g,item)
    -- CharacterMesh0 can contain only a chevron. Advisory source metadata
    -- selects a useful first surface; it never replaces actual setter proofs.
    if g.native or g.reflectedStencil then return item.fieldTier=='skin'or item.fieldTier=='clothing'end
    if #item.ownership.path[1].actors>0 then return false end
    for slot=0,math.min(item.n,2)-1 do
        if not parts.matches(item.ownership.identity,item.mesh)then return false end
        local material=unwrap(call(item.mesh,'GetMaterial',slot))
        if valid(material)then
            if not patchMaterial(material)and surfaceMaterial(material)then return true end
        elseif nullMaterial(material)then return true end
    end
    return false
end
local function knownCore(g,job,mesh)
    local id=address(mesh);local record=id and g.meshes[id]
    if not record or record.retiring or record.ownership.root~=job.tracked.root
        or not g.native and #record.ownership.path[1].actors>0
        or not parts.matches(record.ownership.identity,mesh)then return end
    for _,tier in pairs(record.tiers)do
        if tier=='skin'or tier=='clothing'then return record end
    end
end
local function captureOne(g,job,slot,s)
    local r=job.record
    if g.native then
        local tier,assetName,componentName=nativeComponentTier(r.mesh,job.asset,job.renderer,r.entry.type)
        if not tier then return end
        offerNativeComponent(g,r,tier,assetName,componentName,job.renderer,s)
        return -- guarded component fields only; no original-material access
    end
    if r.originals[slot]~=nil then return end
    -- This phase only reads and pins a baseline. The exact component must
    -- still exist, but a full owner/attachment proof belongs at each actual
    -- setter. A transfer during capture is discarded through leased cleanup.
    assert(parts.matches(r.ownership.identity,r.mesh),'mesh identity changed during material capture')
    local original=unwrap(r.mesh:GetMaterial(slot))
    assert(valid(original)or nullMaterial(original),'material readback unavailable at slot '..slot)
    assert(not sensorMaterial(g,original),'sensor material cannot become an outfit restoration baseline')
    local eligible,tier=physicalSlot(g,r.mesh,slot,original,job.asset,job.renderer,r)
    if job.n==1 then r.patchOnly=valid(original)and not not patchMaterial(original)
    else r.patchOnly=nil end
    if eligible then
        r.tiers[slot]=tier
        if valid(original)then
            job.identities[slot]=assert(parts.identity(original),'material identity unavailable')
            assert(pin(g,original),'material retention limit reached');job.added[slot]=original
        else job.added[slot]=false;job.nulls=job.nulls+1 end
    end
end
local function rejectMesh(g,job,why)
    local r=job.record
    g.stats.rejected=g.stats.rejected+1
    if g.rejectedMeshes[r.id]or g.rejectedMeshCount<M.MAX_MESHES then
        if not g.rejectedMeshes[r.id]then g.rejectedMeshCount=g.rejectedMeshCount+1 end
        g.rejectedMeshes[r.id]=g.now+5
    end
    once(g,'slot-failure','component replacement rejected: '..tostring(why))
    beginRestore(g,r,job.parent)
end
local function completeWrite(g,job)
    local r=job.record
    if job.mode=='new'and job.changed==0 then beginRestore(g,r,job.parent);return end
    if job.mode=='new'then
        clearOverlay(g,r);holdSecondaryPasses(g,r)
        g.stats.slots=g.stats.slots+job.changed;g.stats.nullSlots=g.stats.nullSlots+job.nulls
        if g.rejectedMeshes[r.id]then g.rejectedMeshes[r.id]=nil;g.rejectedMeshCount=g.rejectedMeshCount-1 end
        if r.attachment then g.stats.attachments=g.stats.attachments+1 end
        r.nextAudit=g.now+.2
        once(g,'verified-slots','verified '..job.changed..' material slots on '..materialName(r.mesh))
        finishJob(g,job)
    else
        g.stats.slots=g.stats.slots+job.changed;g.stats.nullSlots=g.stats.nullSlots+job.nulls
        g.stats.lateSlots=g.stats.lateSlots+job.changed
        job.stage='audit';job.slots={};job.index=1
        for slot in pairs(r.originals)do job.slots[#job.slots+1]=slot end
    end
end
local function meshStep(g,s,job)
    local r=job.record
    if not r.retiring and (not retainedRange(g,s,g.actors[r.actorId],r.entry)or suspensionExpired(g,r.ownership.root))then
        local tracked=g.actors[r.actorId]
        if tracked and tracked.root==r.ownership.root then retireActor(g,r.actorId,tracked);return true
        else r.retiring=true end
    end
    if not r.retiring and not r.entry.expired and r.entry.suspended then return false end
    if r.retiring or r.entry.expired then beginRestore(g,r,job.parent);return true end
    if g.native then
        if job.slot==0 then job.slot=1;captureOne(g,job,0,s)
        else r.capturing=nil;r.capturingIdentities=nil;r.nextAudit=g.now+.2;finishJob(g,job)end
        return true
    end
    -- Capture and material writes each prove their lease at the actual
    -- native operation. Repeating that entire attachment proof here makes
    -- one slot consume the frame deadline before the operation can run.
    if job.stage=='capture'then
        if job.slot<job.n then
            local slot=job.slot;job.slot=slot+1
            local ok,why=pcall(captureOne,g,job,slot)
            if not ok then
                once(g,'capture-originals',tostring(why)..'; component baseline capture stopped')
                -- Preserve the existing outfit on a failed new-slot audit.
                if job.mode=='audit'then
                    for k,original in pairs(job.added)do release(g,original);job.added[k]=nil end
                    r.capturing=nil;r.capturingIdentities=nil;r.nextSlotCapture=g.now+5
                    job.stage='audit';job.slots={};job.index=1
                    for k in pairs(r.originals)do job.slots[#job.slots+1]=k end
                else beginRestore(g,r,job.parent)end
            end
            return true
        end
        for slot,original in pairs(job.added)do r.originals[slot]=original;r.originalIdentities[slot]=job.identities[slot]end
        r.capturing=nil;r.capturingIdentities=nil
        if job.mode=='new'then
            local indirect=read(r.mesh,'bAffectDynamicIndirectLighting')
            if type(indirect)=='boolean'then
                r.indirect=indirect
                local ok,why=pcall(function()
                    assert(meshCurrent(g,r));r.mesh:SetAffectDynamicIndirectLighting(false)
                    assert(read(r.mesh,'bAffectDynamicIndirectLighting')==false)
                end)
                if not ok then once(g,'indirect-light',tostring(why))end
            end
        end
        job.stage='write';job.slots={};job.index=1
        for slot in pairs(job.added)do job.slots[#job.slots+1]=slot end
    elseif job.stage=='write'then
        local slot=job.slots[job.index]
        if slot~=nil then
            job.index=job.index+1
            local ok,written=pcall(writeSensorSlot,g,r,slot)
            if not ok then
                if job.mode=='new'then rejectMesh(g,job,written)
                else
                    g.stats.rejected=g.stats.rejected+1
                    for k in pairs(job.added)do
                        local original=r.originals[k];restoreSlot(g,r,k,original);release(g,original)
                        r.originals[k]=nil;r.originalIdentities[k]=nil
                        if r.localMIDs[k]then releaseLocalMID(g,r.localMIDs[k]);r.localMIDs[k]=nil end
                    end
                    r.nextSlotCapture=g.now+5
                    once(g,'late-slot-failure','new component slots rolled back: '..tostring(written))
                    job.changed=0;job.nulls=0;job.added={};completeWrite(g,job)
                end
            elseif written then job.changed=job.changed+1 end
        else completeWrite(g,job)end
    elseif job.stage=='audit'then
        local slot=job.slots[job.index]
        if slot~=nil then
            job.index=job.index+1
            if not meshCurrent(g,r)then beginRestore(g,r,job.parent);return true end
            local ok,current=pcall(function()return unwrap(r.mesh:GetMaterial(slot))end)
            if ok and (valid(current)or nullMaterial(current))and not sensorMaterial(g,current)then
                if job.n==1 then r.patchOnly=valid(current)and not not patchMaterial(current)end
                local wrote,why=pcall(writeSensorSlot,g,r,slot)
                if wrote and why then g.stats.reapplied=g.stats.reapplied+1
                elseif not wrote then once(g,'reapply-failure',tostring(why))end
            end
        else
            local ok,why=pcall(clearOverlay,g,r);if not ok then once(g,'overlay-failure',tostring(why))end
            holdSecondaryPasses(g,r);r.nextAudit=g.now+.2;finishJob(g,job)
        end
    end
    return true
end
local function snapshotArray(value,limit)
    local result={};local n=count(value)
    if n then for i=1,math.min(n,limit)do result[#result+1]=unwrap(value[i])end end
    return result
end
local function enqueue(g,job,mesh,attachment,nearChild)
    mesh=unwrap(mesh);local id=address(mesh)
    if not id or job.seen[id]then return end
    if #job.components>=M.MAX_COMPONENTS then once(g,'attachment-cap','component attachment scan limit reached');return end
    local identity=parts.identity(mesh);if not identity then return end
    job.seen[id]=true
    local row={mesh=mesh,identity=identity,attachment=attachment}
    if nearChild and job.componentIndex then table.insert(job.components,job.componentIndex+1,row)
    else job.components[#job.components+1]=row end
end
capacityBlocked=function(g,s,entry,status)
    local rows=g.nativeCapacityBlocked;local row=rows and rows[entry]
    if not row then return false end
    if entry.expired or entry.actor~=row.actor or entry.name~=row.name or entry.key~=row.key then rows[entry]=nil;return false end
    if row.victimRoot and not row.closed then return true end -- No unresolved victim credit is forgiven.
    status=status or g.prefetchStatus or{}
    local registered=g.actors[row.actorId]==row.tracked
    local room=#g.meshOrder+row.required<=M.MAX_MESHES
        and(status.liveRecords or M.MAX_MESHES)+row.required<=M.MAX_MESHES
        and(status.liveRoots or M.MAX_ACTORS)+row.rootRequired<=M.MAX_ACTORS
        and g.actorCount+(registered and 0 or 1)<=M.MAX_ACTORS
    if not room and g.now<row.untilAt then return true end
    rows[entry]=nil;return false -- Fresh discovery, never direct field admission.
end
checkCapacityClosures=function(g)
    if g.nativeLogicalPending or g.nativeCapacityClosureCheckAt==g.now
        or type(g.backend.sourceRootClosed)~='function'then return end
    local chosen
    for entry,row in pairs(g.nativeCapacityBlocked or{})do
        if entry.expired then g.nativeCapacityBlocked[entry]=nil
        elseif row.victimRoot and not row.closed and(not chosen
            or(row.checkedAt or -math.huge)<(chosen.checkedAt or -math.huge)
            or row.checkedAt==chosen.checkedAt and row.order<chosen.order)then chosen=row end
    end
    if chosen then
        g.nativeCapacityClosureCheckAt=g.now;chosen.checkedAt=g.now
        chosen.closed=g.backend:sourceRootClosed(chosen.victimRoot)
    end
end
local function parkCapacity(g,s,job,reservation)
    local rows=g.nativeCapacityBlocked
    if not rows then rows=setmetatable({},{__mode='k'});g.nativeCapacityBlocked=rows end
    local count,oldest,at=0,nil,nil
    for entry,row in pairs(rows)do
        if entry.expired or not row.victimRoot and g.now>=row.untilAt then rows[entry]=nil
        else count=count+1;if not row.victimRoot and(not at or row.untilAt<at)then oldest,at=entry,row.untilAt end end
    end
    if count<M.MAX_ACTORS or rows[job.entry]or oldest then
        if count>=M.MAX_ACTORS and not rows[job.entry]then rows[oldest]=nil end
        g.nativeCapacityBlockOrder=(g.nativeCapacityBlockOrder or 0)+1
        rows[job.entry]={actor=job.entry.actor,name=job.entry.name,key=job.entry.key,actorId=job.actorId,tracked=job.tracked,
            required=reservation.required,rootRequired=reservation.rootRequired or 1,order=g.nativeCapacityBlockOrder,
            victimRoot=reservation.victimRoot,untilAt=g.now+.5}
    end
    job.tracked.nativeCapacityDenied=true;job.tracked.nextScan=g.now+.5
    job.discoveryComplete=true -- Metadata was classified; this is not coverage readiness.
    if job.tracked.capacityUntracked then job.tracked.retired=true end
    finishJob(g,job) -- Release initial/core barriers while the exact debt stays in Backend.
end
local function capacitySeparation(distance)
    -- Dense interiors need the closest actor to win before a25m gap can exist.
    -- Preserve the outer-area hysteresis; within25m require at least3m and
    -- one-quarter of the victim's radius, plus the existing1s eviction cadence.
    return distance<=2500 and math.max(300,distance*.25)or 2500
end
capacityPreflightStep=function(g,s,job)
    local reservation=g.nativeCapacityReservation
    if not reservation or reservation.job~=job or reservation.tracked~=job.tracked then finishJob(g,job);return true end
    if not within(s,job.entry,1000)or job.entry.hiddenNPC or job.tracked.retired then
        retireActor(g,job.actorId,job.tracked,false);finishJob(g,job);return true
    end
    if job.stage=='capacity-query'then
        if g.arrayQueries>=M.ARRAY_QUERIES then return false,'array quota'end
        g.arrayQueries=g.arrayQueries+1
        local primary=unwrap(read(job.entry,'mesh'));if not valid(primary)then primary=unwrap(read(job.entry.actor,'Mesh'))end
        job.meshClass=nativeClass(g,'Engine','MeshComponent',primary)
        job.bodyItems=valid(job.meshClass)and snapshotArray(call(job.entry.actor,'K2_GetComponentsByClass',job.meshClass),96)or{}
        reservation.primary=primary;reservation.index=0;reservation.rootRequired=1
        reservation.missed=job.tracked.nativeCapacityMiss;reservation.missedChecked=false
        if type(g.backend.fieldExpectation)=='function'then
            for _,record in ipairs(job.tracked.nativeAuditParts or{})do
                local _,_,state=g.backend:fieldExpectation(record)
                if state=='active'or state=='pending'then reservation.rootRequired=0;break end
            end
        end
        job.stage='capacity-items';return true
    elseif job.stage=='capacity-items'then
        -- Already-known rows carry no new classification or authority. Skip
        -- at most4 of those bookkeeping cells under this same work deadline;
        -- an unknown/recovery leaf always takes its own full inspection.
        for cell=1,4 do
            local index=reservation.index;local mesh=index==0 and reservation.primary or job.bodyItems[index]
            local missedCell=index>0 and not mesh
            if missedCell then
                local missed=not reservation.missedChecked and reservation.missed
                if missed then
                    if parts.matches(missed.identity,missed.mesh)then mesh=missed.mesh
                    else
                        reservation.missedChecked=true
                        if job.tracked.nativeCapacityMiss==missed then job.tracked.nativeCapacityMiss=nil end
                    end
                    if g.nativeCapacityReservation~=reservation or g.nativeStopping or s.vision~=g then finishJob(g,job);return true end
                    if cell>1 and M.clock()>=(g.workDeadline or math.huge)then return true end
                end
                if not mesh then
                    reservation.missedChecked=true
                    reservation.required=#reservation.items;reservation.index=1;job.stage='capacity-wait';return true
                end
            end
            local alive=mesh and valid(mesh)
            local atDeadline=M.clock()>=(g.workDeadline or math.huge)
            if g.nativeCapacityReservation~=reservation or g.nativeStopping or s.vision~=g then finishJob(g,job);return true end
            if cell>1 and alive and atDeadline then return true end -- Do not lose an optional unobserved cell.
            local id=alive and call(mesh,'GetAddress')
            atDeadline=M.clock()>=(g.workDeadline or math.huge)
            if g.nativeCapacityReservation~=reservation or g.nativeStopping or s.vision~=g then finishJob(g,job);return true end
            local existing=id and g.meshes[id]
            local known=existing and(type(g.backend.wantsDiscoveryRecovery)~='function'or not g.backend:wantsDiscoveryRecovery(existing))
            if id and not reservation.seen[id]and not known then
                if cell>1 and atDeadline then return true end -- Optional unknown waits for a full phase.
                reservation.index=index+1;reservation.seen[id]=true;if missedCell then reservation.missedChecked=true end
                local item=inspectMesh(g,job,mesh,false,nil,true)
                if item then reservation.items[#reservation.items+1]=item end
                return true
            end
            reservation.index=index+1;if missedCell then reservation.missedChecked=true end
            if id then reservation.seen[id]=true end
            if not known or atDeadline then return true end
        end
        return true
    elseif job.stage=='capacity-wait'then
        job.priority=false -- waiting cannot monopolize the normal body/audit turns
        local status=g.prefetchStatus or{}
        local required=reservation.required
        if required==0 then parkCapacity(g,s,job,reservation);return true end
        -- A closed Lua row alone cannot release an unconsumed native capture.
        -- Require the backend's exact private source-root ACK before this
        -- reservation may reuse a victim's slots or choose another victim.
        if reservation.victimRoot then
            if type(g.backend.sourceRootClosed)~='function'or not g.backend:sourceRootClosed(reservation.victimRoot)then
                local occupancy=(status.liveRecords or M.MAX_MESHES)+#g.meshOrder
                if occupancy~=reservation.occupancy then reservation.occupancy=occupancy;reservation.progressAt=g.now end
                if g.now-(reservation.progressAt or g.now)>=1 then parkCapacity(g,s,job,reservation);return true end
                return false
            end
            reservation.victimRoot=nil
        end
        local room=#g.meshOrder+required<=M.MAX_MESHES
            and(status.liveRecords or M.MAX_MESHES)+required<=M.MAX_MESHES
            and(status.liveRoots or M.MAX_ACTORS)+(reservation.rootRequired or 1)<=M.MAX_ACTORS
            and g.actorCount+(job.tracked.capacityUntracked and 1 or 0)<=M.MAX_ACTORS
        if room then
            if job.tracked.capacityUntracked then
                if g.actors[job.actorId]~=nil then finishJob(g,job);return true end
                g.actors[job.actorId]=job.tracked;g.actorCount=g.actorCount+1;g.actorOrder[#g.actorOrder+1]=job.actorId
                job.tracked.capacityUntracked=nil
            end
            job.priority=true;job.stage='capacity-publish';return true
        end
        -- One whole farther actor at a time. Exact release/retirement ACKs
        -- decrease backend live counts; merely forgetting records cannot.
        if g.nativeLogicalPending or g.now<(g.nativeCapacityEvictAt or 0)then return false end
        local chosen,farthest
        local distance=distanceSq(s,job.entry)
        for id,tracked in pairs(g.actors)do
            if tracked~=job.tracked and not tracked.retired and tracked.areaDiscovered
                and not tracked.entry.expired and not tracked.entry.suspended and not tracked.entry.hiddenNPC
                and g.now-(tracked.nativeCapacityAdmittedAt or -math.huge)>=1
                and not(tracked.pending and tracked.pending.initial)then
                local d=distanceSq(s,tracked.entry)
                local count=0
                for _,record in ipairs(tracked.nativeAuditParts or{})do
                    if g.meshes[record.id]==record and not record.retiring then count=count+1 end
                end
                if count>0 and math.sqrt(d)-math.sqrt(distance)>=capacitySeparation(math.sqrt(d))
                    and(not farthest or d>farthest)then chosen,farthest=id,d end
            end
        end
        if not chosen then
            parkCapacity(g,s,job,reservation);return true
        end
        g.nativeCapacityEvictAt=g.now+1
        local victim=g.actors[chosen]
        g.nativeCapacityCooldowns=g.nativeCapacityCooldowns or{}
        if #g.nativeCapacityCooldowns>=M.MAX_ACTORS then table.remove(g.nativeCapacityCooldowns,1)end
        g.nativeCapacityCooldowns[#g.nativeCapacityCooldowns+1]={entry=victim.entry,untilAt=g.now+3}
        reservation.victims=reservation.victims+1;reservation.victimRoot=victim.root
        g.nativeCapacityReplacements=math.min((g.nativeCapacityReplacements or 0)+1,1000000)
        retireActor(g,chosen,victim,false)
        -- retireActor stages the victim's existing cleanup continuations.
        -- Keep this independent reservation continuation behind that cleanup.
        g.workJob=job;job.priority=false
        return false
    elseif job.stage=='capacity-publish'then
        local item=reservation.items[reservation.index]
        if not item then
            if not job.tracked.core then
                for _,candidate in ipairs(reservation.items)do
                    if candidate.fieldTier=='skin'or candidate.fieldTier=='clothing'then
                        job.tracked.core={mesh=candidate.mesh,identity=candidate.ownership.identity};break
                    end
                end
            end
            job.tracked.nativeCapacityDenied=nil;job.tracked.nativeCapacityAdmittedAt=g.now
            if g.nativeCapacityBlocked then g.nativeCapacityBlocked[job.entry]=nil end
            g.nativeCapacityReservation=nil;job.bodyItems=nil;job.stage='body-finish';releaseCore(g,job);return true
        end
        reservation.index=reservation.index+1
        -- The candidate may have waited for cleanup. Renew its leaf and owner
        -- before publishing ordinary discovery; native still proves all paths.
        local accepted=false
        if parts.matches(item.ownership.identity,item.mesh)
            and parts.matches(item.ownership.owner,call(item.mesh,'GetOwner'))then
            -- Registration/streaming may replace the asset while cleanup is
            -- pending. Reclassify its actual current renderer in this one
            -- guarded phase; cached preflight eligibility is not admission.
            local asset,kind=physicalRenderer(g,item.mesh)
            local tier,assetName,componentName
            if asset then tier,assetName,componentName=nativeComponentTier(item.mesh,asset,kind,job.entry.type)end
            local identity=tier and parts.identity(asset)
            if identity and parts.matches(item.ownership.identity,item.mesh)
                and parts.matches(item.ownership.owner,call(item.mesh,'GetOwner'))then
                item.asset=asset;item.renderer=kind;item.fieldTier=tier;item.nativeRendererIdentity=identity
                item.nativeAssetName=assetName;item.nativeComponentName=componentName
                prepareInspected(g,job,item,s);accepted=true
            end
        end
        if not accepted then item.fieldTier=nil end -- An excluded part cannot become the next core hint.
        return true
    end
    return false
end
local function scanStep(g,s,job)
    -- A root-capacity preflight is one advisory candidate, not a97th
    -- active actor. Its exact reservation may read the existing body array;
    -- only vacancy+ACK later admits it to the bounded active registry.
    local advisory=reservedAdvisory(g,job)
    -- Revoked generations carry no authority even for read-only discovery.
    -- Check this before native ownership or component queries.
    if g.actors[job.actorId]~=job.tracked and not advisory or job.entry.expired then
        retireActor(g,job.actorId,job.tracked);finishJob(g,job);return true
    end
    if g.native and job.tracked.prefetchBackground and job.entry.hiddenNPC then
        retireActor(g,job.actorId,job.tracked,false);finishJob(g,job);return true
    end
    -- A scanner refresh can briefly lack a body sample without revoking the
    -- actor identity. Keep this generation queued until that sample resumes;
    -- expired/replaced/out-of-range generations still cancel through the
    -- normal path, and permanently missing samples have a bounded grace.
    if not retainedRange(g,s,job.tracked,job.entry)or suspensionExpired(g,job.tracked.root)then
        retireActor(g,job.actorId,job.tracked);finishJob(g,job);return true
    end
    if job.entry.suspended and not job.entry.expired and g.actors[job.actorId]==job.tracked then return false end
    if g.native and job.tracked.prefetchBackground and backgroundPreparing(g)then return false end
    if g.native and job.tracked.prefetchBackground and not prefetchRoom(g,false)then
        -- A huge hierarchy cannot consume the foreground reservation. The
        -- bounded partial prefetch is advisory; actual fields keep all leases.
        job.discoveryComplete=true;job.tracked.prefetchCapped=true;finishJob(g,job);return true
    end
    -- Pure Lua transitions carry no native authority. Core search proves
    -- candidate/root ownership in inspectMesh; cached role advice proves the
    -- exact component identity and never performs a native setter.
    local transition=job.stage=='body-finish'or job.stage=='next-actor'or job.stage=='core-finish'
        or job.stage=='core-search'
    local rootCurrent=not(g.actors[job.actorId]~=job.tracked and not advisory or job.entry.expired)
        and(transition or rootReady(g,job,s))
    -- Cancellation is not retirement authority. rootReady may have called a
    -- getter which stopped/replaced this vision; do not enter retireActor's
    -- independent legacy/root cleanup queries through that stale context.
    if g.native and(g.nativeStopping or s.vision~=g)then finishJob(g,job);return true end
    if not rootCurrent then
        retireActor(g,job.actorId,job.tracked);finishJob(g,job);return true
    end
    if g.native and(g.nativeStopping or s.vision~=g or job.tracked.retired
        or g.actors[job.actorId]~=job.tracked and not advisory)then finishJob(g,job);return true end
    local actorRow=job.actors[job.actorIndex]
    if job.stage:sub(1,9)=='capacity-'then return capacityPreflightStep(g,s,job)
    elseif job.stage=='primary'then
        local mesh=unwrap(read(job.entry,'mesh'))
        if not valid(mesh)then mesh=unwrap(read(job.entry.actor,'Mesh'))end
        job.primaryMesh=mesh
        local hint=job.tracked.core
        if hint and parts.matches(hint.identity,hint.mesh)then
            job.stage='core-finish';prepareMesh(g,job,hint.mesh,false,true,s)
        else
            job.tracked.core=nil
            local patch,identity=primaryPatch(g,mesh)
            if not patch then
                if identity then job.tracked.core={mesh=mesh,identity=identity}end
                job.stage='core-finish';prepareMesh(g,job,mesh,false,nil,s)
            else
                job.primaryIdentity=identity;job.meshClass=nativeClass(g,'Engine','MeshComponent',mesh)
                job.coreQuery=true;job.stage='body-query'
            end
        end
    elseif job.stage=='core-search'then
        local mesh=job.bodyItems[job.coreIndex]
        if mesh and job.coreProbes<M.MAX_CORE_PROBES then
            job.coreIndex=job.coreIndex+1;job.coreProbes=job.coreProbes+1
            local item
            if not(job.primaryIdentity and parts.matches(job.primaryIdentity,mesh))then
                local known=knownCore(g,job,mesh)
                if known then
                    job.tracked.core={mesh=mesh,identity=known.ownership.identity};job.coreFallback=nil;job.stage='core-finish'
                else item=inspectMesh(g,job,mesh,false,true)end
            end
            if item then
                job.coreFallback=job.coreFallback or item
                if coreSurface(g,item)then
                    job.tracked.core={mesh=item.mesh,identity=item.ownership.identity}
                    job.coreFallback=nil;job.stage='core-finish';prepareInspected(g,job,item,s)
                end
            end
        else
            job.stage='core-finish'
            if job.coreFallback then prepareInspected(g,job,job.coreFallback,s);job.coreFallback=nil
            elseif valid(job.primaryMesh)then prepareMesh(g,job,job.primaryMesh,false,nil,s)end
        end
    elseif job.stage=='core-finish'then
        releaseCore(g,job)
        if job.bodyItems then job.bodyIndex=1;job.stage='body-items'
        else job.stage='primary-finish'end
        -- Native primary work follows nearest queued discovery ancestry;
        -- generic material work retains its all-core fairness barrier.
        queueJob(g,job);g.workJob=nil
    elseif job.stage=='primary-finish'then
        -- A modular outfit/head can be a separate skinned component of the
        -- same NPC. Finish those direct body pieces before held actors/lights.
        job.meshClass=nativeClass(g,'Engine','MeshComponent',read(job.entry.actor,'Mesh'))
        job.stage='body-query'
    elseif job.stage=='body-query'then
        if g.arrayQueries>=M.ARRAY_QUERIES then return false,'array quota'end
        g.arrayQueries=g.arrayQueries+1
        job.bodyItems=valid(job.meshClass)and snapshotArray(call(job.entry.actor,'K2_GetComponentsByClass',job.meshClass),96)or {}
        if job.coreQuery then
            job.coreQuery=nil;job.coreIndex=1;job.coreProbes=0;job.stage='core-search'
        else job.bodyIndex=1;job.stage='body-items'end
    elseif job.stage=='body-items'then
        if g.nativeAuditEventPolicy then
            -- Repeated direct-body arrays mostly contain tracked leaves.
            -- Their old one-cell phases can hold a positive late child behind
            -- an entire96-part outfit before its capacity preflight starts.
            -- The outer work loop already admitted this phase before the
            -- deadline. Root renewal can exceed the soft slice; its FIRST
            -- cell must still complete or every tick can re-prove that root
            -- without advancing. Only extra cells are deadline-gated.
            local skipped=0
            for _=1,4 do
                local mesh=job.bodyItems[job.bodyIndex]
                if not mesh or skipped>0 and M.clock()>=(g.workDeadline or math.huge)then break end
                local id=address(mesh);local existing=id and g.meshes[id]
                if g.nativeStopping or s.vision~=g or g.actors[job.actorId]~=job.tracked then return true end
                local known=existing and(type(g.backend.wantsDiscoveryRecovery)~='function'
                    or not g.backend:wantsDiscoveryRecovery(existing))
                if not known then break end
                if existing.ownership.root==job.tracked.root and not existing.retiring then
                    job.nearChildRoots=job.nearChildRoots or{};job.nearChildSeen=job.nearChildSeen or{}
                    if not job.nearChildSeen[id]then
                        job.nearChildSeen[id]=true
                        job.nearChildRoots[#job.nearChildRoots+1]={mesh=mesh,identity=existing.ownership.identity,record=existing}
                    end
                end
                job.bodyIndex=job.bodyIndex+1;skipped=skipped+1
            end
            if skipped==4 or skipped>0 and M.clock()>=(g.workDeadline or math.huge)then return true end
        end
        local mesh=job.bodyItems[job.bodyIndex];job.bodyIndex=job.bodyIndex+1
        if mesh then
            prepareMesh(g,job,mesh,false,not(g.native or g.reflectedStencil),s)
        else
            job.bodyItems=nil
            if g.nativeAuditEventPolicy and retainedRange(g,s,job.tracked,job.entry)then
                -- Existing owned modular renderers can have their own newly
                -- streamed clothing children. Primary-only sampling leaves
                -- those parts behind the much longer full hierarchy FIFO.
                -- These are finite advisory nodes from the existing body
                -- query; each child read renews its exact parent identity,
                -- and native capture still proves owner/world/full path.
                local candidates,roots={},{};local identity=parts.identity(job.primaryMesh)
                if g.nativeStopping or s.vision~=g then return true end
                if identity then
                    local record=g.meshes[identity.address]
                    if record and record.ownership.root~=job.tracked.root then record=nil end
                    roots[1]={mesh=job.primaryMesh,identity=identity,record=record}
                end
                for _,row in ipairs(job.nearChildRoots or{})do
                    if not identity or row.identity.address~=identity.address then candidates[#candidates+1]=row end
                end
                -- Keep the ordinary primary pass first. Four rotating known
                -- modular parents cannot make a96-part body hold its direct
                -- refresh barrier for another96 empty child-count phases.
                local cursor=job.tracked.nativeChildParentCursor or 0
                local limit=#g.meshOrder+97>M.MAX_MESHES and 1 or 4
                for _=1,math.min(limit,#candidates)do
                    cursor=cursor%#candidates+1;roots[#roots+1]=candidates[cursor]
                end
                job.tracked.nativeChildParentCursor=cursor
                job.nearChildRoots=roots;job.nearChildSeen=nil
                job.nearChildRootIndex=1;job.stage='body-near-count'
            else job.stage='body-finish'end
        end
    elseif job.stage=='body-near-count'then
        -- One known parent per existing work phase. No second actor/world
        -- enumeration, recursive eager walk or additional frame allowance.
        local row=job.nearChildRoots and job.nearChildRoots[job.nearChildRootIndex]
        if not row then
            job.nearChildRoots=nil;job.nearChildSeen=nil;job.stage='body-finish'
        else
            job.nearChildRoot=row.mesh;job.nearChildIdentity=row.identity
            local matches=parts.matches(row.identity,row.mesh)
            if g.nativeStopping or s.vision~=g then return true end
            local n=matches and call(row.mesh,'GetNumChildrenComponents')
            if g.nativeStopping or s.vision~=g then return true end
            job.nearChildCount=finite(n)and n%1==0 and n>=0 and math.min(n,M.MAX_COMPONENTS)or 0
            job.nearChildCursorRecord=row.record
            local cursor=row.record and row.record.nativeChildCursor or job.tracked.nativePrimaryChildCursor or 0
            job.nearChildIndex=job.nearChildCount>0 and cursor%job.nearChildCount or 0
            -- One dense primary cannot consume the entire shared child-read
            -- allowance forever. Reserve one turn for each remaining parent;
            -- numeric cursors retain finite progress without object authority.
            local remaining=#job.nearChildRoots-job.nearChildRootIndex
            job.nearChildRemaining=math.min(job.nearChildCount,math.max(0,M.MAX_COMPONENTS-job.childReads-remaining))
            if job.nearChildRemaining==0 then job.nearChildRootIndex=job.nearChildRootIndex+1
            else job.stage='body-near-children'end
        end
    elseif job.stage=='body-near-children'then
        if job.nearChildRemaining>0 and job.childReads<M.MAX_COMPONENTS
            and parts.matches(job.nearChildIdentity,job.nearChildRoot)then
            if g.nativeStopping or s.vision~=g then return true end
            local index=job.nearChildIndex;job.nearChildIndex=(index+1)%job.nearChildCount
            job.nearChildRemaining=job.nearChildRemaining-1;job.childReads=job.childReads+1
            local child=call(job.nearChildRoot,'GetChildComponent',index)
            if g.nativeStopping or s.vision~=g then return true end
            if job.nearChildCursorRecord then job.nearChildCursorRecord.nativeChildCursor=job.nearChildIndex
            else job.tracked.nativePrimaryChildCursor=job.nearChildIndex end
            if parts.matches(job.nearChildIdentity,job.nearChildRoot)and not g.nativeStopping and s.vision==g then prepareMesh(g,job,child,true,nil,s)end
            if job.tracked.nativeCapacityDenied and within(s,job.entry,1000)then
                -- A positive near child already owns the existing capacity
                -- retry hint. Extra advisory parents cannot delay that pass.
                job.stage='body-finish'
            end
        else
            job.nearChildRoot=nil;job.nearChildIdentity=nil
            job.nearChildRootIndex=job.nearChildRootIndex+1;job.stage='body-near-count'
        end
    elseif job.stage=='body-finish'then
        clearChildSamples(job)
        -- Body refreshes keep their own token and cadence. A dense attachment
        -- tree must not block outfit audits or a newly streamed waist/head.
        releaseBody(g,job)
        if g.nativeAuditEventPolicy and job.tracked.nativeCapacityDenied and within(s,job.entry,1000)then
            job.tracked.nextScan=g.now -- Freshly denied positive child requests the bounded capacity pass.
        end
        if job.tracked.backgroundPending then finishJob(g,job)
        else
            job.tracked.backgroundPending=job
            job.priority=false;job.stage='actor';queueJob(g,job);g.workJob=nil
        end
    elseif job.stage=='actor'then
        if not job.classesReady then
            job.classesReady=true
            local seed=read(job.entry.actor,'Mesh')
            job.meshClass=nativeClass(g,'Engine','MeshComponent',seed)
            job.flashlightClass=nativeClass(g,'Stalker2','FlashlightComponent',read(job.entry.actor,'FlashlightComponent'))
            g.parts.agentClass=g.parts.agentClass or nativeClass(g,'Stalker2','Agent',job.entry.actor)
        end
        if not actorRow then job.stage='tree';job.componentIndex=1;return true end
        if not parts.matches(actorRow.identity,actorRow.actor)or not current(s,actorRow.actor)then
            job.actorIndex=job.actorIndex+1;return true
        end
        job.stage='lights-query'
    elseif job.stage=='lights-query'or job.stage=='meshes-query'or job.stage=='attached-query'then
        if g.arrayQueries>=M.ARRAY_QUERIES then return false,'array quota'end
        g.arrayQueries=g.arrayQueries+1
        local actor=actorRow and actorRow.actor
        if job.stage~='attached-query'and (not parts.matches(actorRow.identity,actor)or not current(s,actor))then job.stage='next-actor';return true end
        if job.stage=='lights-query'then
            job.items=valid(job.flashlightClass)and snapshotArray(call(actor,'K2_GetComponentsByClass',job.flashlightClass),32)or {}
            job.index=1;job.stage='lights'
        elseif job.stage=='meshes-query'then
            job.items=valid(job.meshClass)and snapshotArray(call(actor,'K2_GetComponentsByClass',job.meshClass),96)or {}
            job.index=1;job.stage='meshes'
        else
            local attached={};local returned=call(job.entry.actor,'GetAttachedActors',attached,true,true)
            job.items=snapshotArray(count(returned)and returned or attached,32);job.index=1;job.stage='attached'
        end
    elseif job.stage=='lights'then
        if not parts.matches(actorRow.identity,actorRow.actor)then job.stage='next-actor';return true end
        local light=job.items[job.index];job.index=job.index+1
        if light then
            if valid(light)then
                local beam=unwrap(read(light,'FakeLightBeamComponent'));local id=address(beam)
                if id and not g.beamMeshes[id]and g.beamCount<M.MAX_MESHES then g.beamMeshes[id]=beam;g.beamCount=g.beamCount+1 end
            end
        else
            enqueue(g,job,read(actorRow.actor,'Mesh'));enqueue(g,job,read(actorRow.actor,'RootComponent'))
            job.items=nil;job.stage='meshes-query'
        end
    elseif job.stage=='meshes'then
        local mesh=job.items[job.index];job.index=job.index+1
        if mesh then enqueue(g,job,mesh)else job.items=nil;job.stage=job.actorIndex==1 and 'attached-query'or 'next-actor'end
    elseif job.stage=='attached'then
        local actor=job.items[job.index];job.index=job.index+1
        if actor then
            if current(s,actor)and not same(actor,s.camera)then
                local identity=parts.identity(actor);if identity then job.actors[#job.actors+1]={actor=actor,identity=identity}end
            end
        else job.items=nil;job.stage='next-actor'end
    elseif job.stage=='next-actor'then job.actorIndex=job.actorIndex+1;job.stage='actor'
    elseif job.stage=='tree'then
        local row=job.components[job.componentIndex]
        if not row then job.discoveryComplete=true;job.nativeRecoveryComplete=true;finishJob(g,job);return true end
        job.component=row;job.stage='children-count'
        if parts.matches(row.identity,row.mesh)then
            local owner=call(row.mesh,'GetOwner')
            if not valid(owner)or current(s,owner)and not same(owner,s.camera)then prepareMesh(g,job,row.mesh,row.attachment,nil,s)end
        end
    elseif job.stage=='children-count'then
        local row=job.component
        local n=parts.matches(row.identity,row.mesh)and call(row.mesh,'GetNumChildrenComponents')
        job.children=finite(n)and n%1==0 and n>=0 and math.min(n,M.MAX_COMPONENTS)or 0
        job.child=0;job.stage='children'
    elseif job.stage=='children'then
        local row=job.component
        if job.child<job.children and job.childReads<M.MAX_COMPONENTS and parts.matches(row.identity,row.mesh)then
            local child=job.child;job.child=child+1;job.childReads=job.childReads+1
            enqueue(g,job,call(row.mesh,'GetChildComponent',child),true,g.nativeAuditEventPolicy and within(s,job.entry,1000))
        else job.componentIndex=job.componentIndex+1;job.component=nil;job.stage='tree'end
    end
    return true
end
local function refreshScannerRow(g,tracked,entry)
    local old=tracked.entry;local root=tracked.root
    if tracked.retired or not parts.matches(root.identity,entry.actor)
        or entry.key~=nil and entry.key~=root.identity.address then return false end
    local ok,equal=pcall(function()return entry.name==nil or entry.name==root.identity.name end)
    if not ok or not equal or not g.parts:rootCurrent(root)then return false end
    -- A new scanner table is metadata, not a new native actor generation.
    -- Close the exact actor/root first, then refresh only this generation's
    -- old table references; pending scans must not keep an expired alias.
    tracked.entry=entry;if root.entry==old then root.entry=entry end
    if g.areaByEntry then g.areaByEntry[old]=nil;g.areaByEntry[entry]=tracked end
    for _,record in ipairs(g.meshOrder)do if record.ownership.root==root and record.entry==old then record.entry=entry end end
    local function refresh(job)
        while job do if job.tracked==tracked and job.entry==old then job.entry=entry end;job=job.parent end
    end
    refresh(g.workJob);refresh(tracked.pending);refresh(tracked.backgroundPending)
    for _,key in ipairs({'primaryWork','backgroundWork','cleanupWork'})do for _,job in ipairs(g[key]or{})do refresh(job)end end
    return true
end
local function refreshTrackedRow(g,s,tracked)
    if not g.native or not tracked or tracked.retired then return end
    local cache=s.worldExperiments and s.worldExperiments.byAddress
    local entry=cache and cache[tracked.root.identity.address]
    if entry and entry~=tracked.entry and not entry.expired then refreshScannerRow(g,tracked,entry)end
end
local function startScan(g,s)
    -- Production's advisory native queue may prepare the cached region during
    -- bootstrap under the same work/array/record caps. It cannot capture or
    -- write before Ready. Unspecified injected/legacy paths retain one root.
    if g.nativeWarming and g.actorCount>=1 and not(g.nativeAreaPreparing and g.nativeCaptureCandidates)then return false end
    if g.startedScan or g.nativeCapacityReservation then return false end
    g.startedScan=true
    if (g.pendingScans or 0)>=M.MAX_WORK_SCANS then return false end
    local entries=s.worldExperiments and s.worldExperiments.entries or {};local chosen,chosenBackground,chosenRetained
    local ordered
    if g.native then
        -- Keep unselected choices from this same16-row metadata window. A
        -- large world cache must not make adjacent NPCs wait an entire cache
        -- rotation each. At most one existing actor scan starts per update.
        ordered={}
        local carried=g.nativeScanWindow;g.nativeScanWindow=nil
        local hint=g.nativeNearDiscovery
        if hint then
            local entry=hint.entry
            if hint.entries~=entries or g.now<hint.at or g.now-hint.at>1 or entry.expired or entry.suspended
                or entry.hiddenNPC or not within(s,entry,1000)or areaTracked(g,entry)then
                g.nativeNearDiscovery=nil
            elseif not carried or #carried<16 then
                carried=carried or{}
                local duplicate=false;for _,row in ipairs(carried)do if row==entry then duplicate=true;break end end
                if not duplicate then carried[#carried+1]=entry end
                g.nativeNearDiscovery=nil
            end
        end
        if carried and #carried<16 and #g.actorOrder>0 then
            -- Retaining a new crowd must not hide a completed nearby actor's
            -- late outfit forever. One existing tracked row shares this same
            --16-row selection budget and the normal periodic escape policy.
            if not g.nativeScanAuditLimit or(g.nativeScanAuditCursor or 0)>=g.nativeScanAuditLimit then
                g.nativeScanAuditLimit=#g.actorOrder;g.nativeScanAuditCursor=0
            end
            g.nativeScanAuditCursor=g.nativeScanAuditCursor+1
            local tracked=g.actors[g.actorOrder[g.nativeScanAuditCursor]]
            if tracked and tracked.areaDiscovered then
                local duplicate=false;for _,entry in ipairs(carried)do if entry==tracked.entry then duplicate=true;break end end
                if not duplicate then carried[#carried+1]=tracked.entry end
            end
        end
        local wanted=g.nativePrefetchWanted
        if wanted and g.now>=wanted.untilAt then g.nativePrefetchWanted=nil
        elseif wanted and(prefetchRoom(g,true)or prefetchReplacementReady(g))then
            carried=carried or{}
            local duplicate=false;for _,entry in ipairs(carried)do if(entry.key or entry)==(wanted.entry.key or wanted.entry)then duplicate=true;break end end
            if not duplicate and #carried<16 then carried[#carried+1]=wanted.entry;duplicate=true end
            if duplicate then g.nativePrefetchWanted=nil end
        end
        local count=carried and #carried or math.min(16,#entries)
        local cache=s.worldExperiments and s.worldExperiments.byAddress
        for index=1,count do
            local entry
            if carried then
                entry=carried[index]
                if cache and entry and entry.key~=nil then entry=cache[entry.key]end
            else
                g.cursor=g.cursor%#entries+1;entry=entries[g.cursor]
            end
            g.stats.candidates=g.stats.candidates+1
            local queued=areaTracked(g,entry)
            local areaWait=queued and queued.entry==entry and deferAreaRepeat(g,queued)
            if areaWait and g.now>=queued.nextScan and g.nativeArea then
                g.nativeArea.periodicScansDeferred=math.min(g.nativeArea.periodicScansDeferred+1,1000000)
            end
            local waiting=queued and queued.entry==entry and(queued.pending
                or areaWait or g.now<queued.nextScan)
            local foreground=entry and near(s,entry)
            local retained=entry and queued and queued.prefetched and retainedRange(g,s,queued,entry)
            local capacityCooling=false
            if entry and not within(s,entry,1000)then
                for _,cooldown in ipairs(g.nativeCapacityCooldowns or{})do
                    if cooldown.entry==entry and g.now<cooldown.untilAt then capacityCooling=true;break end
                end
            end
            local background=entry and not queued and not foreground and prefetchReady(g,true)
                and not prefetchCooling(g,entry)and within(s,entry,25000)
            if entry and not waiting and not capacityCooling and not capacityBlocked(g,s,entry,g.prefetchStatus)and not entry.expired and not entry.suspended
                and not entry.hiddenNPC
                and finite(entry.type)and entry.type>=1 and entry.type<=2 and(foreground or retained or background)then
                ordered[#ordered+1]={entry=entry,distance=distanceSq(s,entry),order=#ordered+1,background=not foreground,retained=retained==true,refresh=queued~=nil,due=queued and queued.nextScan or 0}
            end
        end
        table.sort(ordered,function(a,b)
            if a.background~=b.background then return not a.background end
            if g.nativeAuditEventPolicy then
                if a.refresh~=b.refresh then return not a.refresh end
                if a.refresh and a.due~=b.due then return a.due<b.due end
            end
            return a.distance<b.distance or a.distance==b.distance and a.order<b.order
        end)
    end
    local chosenIndex
    for index=1,ordered and #ordered or math.min(16,#entries)do
        local e
        if ordered then if not ordered[index]then break end;e=ordered[index].entry
        else g.cursor=g.cursor%#entries+1;e=entries[g.cursor];g.stats.candidates=g.stats.candidates+1 end
        -- A queued row already has a phase that will prove native ownership
        -- before any write. Rediscovering it through reflected getters here
        -- consumes the frame budget while leaving that phase unprocessed.
        local queued=areaTracked(g,e)
        local waiting=queued and queued.entry==e and (queued.pending
            or deferAreaRepeat(g,queued)
            or not g.native and (g.initialScans or 0)>0 or g.now<queued.nextScan)
        local background=ordered and ordered[index]and ordered[index].background
        local retained=ordered and ordered[index]and ordered[index].retained
        if e and not waiting
            and not e.expired and not e.suspended and(not g.native or not e.hiddenNPC)
            and finite(e.type)and e.type>=1 and e.type<=2 and(near(s,e)or retained or background and prefetchReady(g,true))and current(s,e.actor)then
            local id=address(e.actor);local row=id and g.actors[id]
            if row then
                local unchanged=row.entry==e and g.parts:rootCurrent(row.root)
                    or row.entry~=e and g.native and refreshScannerRow(g,row,e)
                if not unchanged then retireActor(g,id,row,true);row=nil end
            end
            if not row then chosen=e;chosenBackground=background;chosenRetained=false;chosenIndex=index;break
            elseif not row.pending and(g.native or(g.initialScans or 0)==0)and g.now>=row.nextScan then
                chosen=chosen or e;chosenBackground=background;chosenRetained=retained
                -- Nearby completed bodies keep their existing one-second
                -- refresh even while another actor's first scan is unfinished.
                -- Late outfit parts cannot wait behind the whole new crowd.
                if g.native then chosenIndex=index;break end
            end
        end
    end
    if not chosen then return false end
    if ordered and chosenIndex and chosenIndex<#ordered then
        g.nativeScanWindow={}
        for index=chosenIndex+1,#ordered do g.nativeScanWindow[#g.nativeScanWindow+1]=ordered[index].entry end
    end
    if chosenBackground and not chosenRetained and not prefetchRoom(g,true)then
        -- This single advisory choice retries only when a safe local phase or
        -- released reservation can make progress. It never stalls the global
        -- metadata cursor while a prior release is pending or has debt.
        local canDecide=prefetchReplacementReady(g)
        if replaceFarPrefetch(g,s,chosen)or not canDecide then
            g.nativePrefetchWanted={entry=chosen,untilAt=g.now+3}
        else
            -- A decided hysteresis/no-victim rejection is final for this
            -- observation. Re-injecting it would renew its own deadline and
            -- hide a better candidate in a later metadata window.
            g.nativePrefetchWanted=nil
        end
        return false
    end
    local id=address(chosen.actor);local tracked=g.actors[id];local initial=not tracked
    local capacityStatus=g.prefetchStatus or{}
    local pressure=g.native and g.nativeAuditEventPolicy and not chosenBackground and within(s,chosen,1000)
        and(initial or tracked.nativeCapacityDenied or not tracked.nativeAuditParts or #tracked.nativeAuditParts==0)
        -- The existing direct-body query can return96parts plus a primary
        -- absent from that array. Preflight before the available room becomes
        -- smaller than that bounded outfit, avoiding a one-hot-part dead end.
        and(#g.meshOrder+97>M.MAX_MESHES or(capacityStatus.liveRecords or 0)+97>M.MAX_MESHES
            or g.actorCount>=M.MAX_ACTORS or(capacityStatus.liveRoots or 0)>=M.MAX_ACTORS)
    if g.nativeAreaPreparing and tracked and tracked.areaDiscovered and g.nativeArea then
        g.nativeArea.nextPeriodicScanAt=g.now+1
        g.nativeArea.periodicScanEscapes=math.min(g.nativeArea.periodicScanEscapes+1,1000000)
    end
    local untrackedCapacity=pressure and not tracked and g.actorCount>=M.MAX_ACTORS
    if not tracked and g.actorCount>=M.MAX_ACTORS and not untrackedCapacity then
        local farthest,farId=distanceSq(s,chosen)
        for actorId,row in pairs(g.actors)do
            local d=near(s,row.entry)and distanceSq(s,row.entry)or math.huge
            if d>farthest then farthest,farId=d,actorId end
        end
        if not farId then return false end;retireActor(g,farId,g.actors[farId])
    end
    if not tracked then
        local root=g.parts:root(chosen);if not root then return false end
        tracked={entry=chosen,root=root,prefetched=chosenBackground==true,prefetchBackground=chosenBackground==true,
            capacityUntracked=untrackedCapacity or nil}
        if not untrackedCapacity then
            g.actors[id]=tracked;g.actorCount=g.actorCount+1;g.actorOrder[#g.actorOrder+1]=id
            if chosenBackground then g.nativePrefetchRoots=(g.nativePrefetchRoots or 0)+1 end
        end
    end
    g.areaByEntry=g.areaByEntry or setmetatable({},{__mode='kv'});g.areaByEntry[chosen]=tracked
    tracked.nextScan=g.now+1;g.stats.scans=g.stats.scans+1
    g.pendingScans=(g.pendingScans or 0)+1
    if initial then
        local key=chosenBackground and'nativePrefetchInitialScans'or'initialScans';g[key]=(g[key]or 0)+1
        g.coreScans=(g.coreScans or 0)+1
    end
    g.workJob={kind='scan',stage=pressure and'capacity-query'or'primary',priority=not chosenBackground,initial=initial,prefetchInitial=chosenBackground,corePending=initial,counted=true,entry=chosen,actorId=id,tracked=tracked,
        actors={{actor=chosen.actor,identity=tracked.root.identity}},actorIndex=1,
        components={},seen={},childReads=0}
    tracked.pending=g.workJob
    if pressure then g.nativeCapacityReservation={tracked=tracked,job=g.workJob,items={},seen={},index=0,required=0,phase='query',victims=0}end
    return true
end
local function nativeAudit(g,s)
    if not g.native or g.nativeWarming or g.nativeStopping or s.vision~=g then return false end
    if g.nativeAuditEventPolicy and(g.nativeAuditWorkQueued or(g.nativeAuditChecksThisUpdate or 0)>=4)then return false end
    -- Keep a small repair lane for externally reset fields while the region
    -- discovers new roots; repeat healthy audits cannot occupy every phase.
    if backgroundPreparing(g)and g.now<(g.nativeAreaAuditAt or 0)then return false end
    local rows=g.meshOrder;local n=#rows;if n==0 then return false end
    local indexed,priority
    local nearActors=g.nativeNearAuditActors or{}
    if g.nativeAuditEventPolicy and not g.nativeAuditLastPriority and #nearActors>0 then
        g.nativeNearAuditCursor=(g.nativeNearAuditCursor or 0)%#nearActors+1
        local tracked=nearActors[g.nativeNearAuditCursor]
        local id=tracked.root and tracked.root.identity and tracked.root.identity.address
        if id and g.actors[id]==tracked and not tracked.retired and within(s,tracked.entry,1000)
            and tracked.nativeAuditParts and #tracked.nativeAuditParts>0 then
            indexed=tracked;rows=tracked.nativeAuditParts;n=#rows;priority=true
        else setNearAuditActor(g,tracked,false)end
    end
    g.nativeAuditLastPriority=priority==true
    local chosen,closest
    local window={}
    local cursor=indexed and(indexed.nativeAuditCursor or 0)or(g.nativeAuditCursor or 0)
    -- This is a bounded scalar-only window over our existing records, not a
    -- second world scan. A new-area initial scan cannot suppress rearming an
    -- already visible part whose engine render flags changed meanwhile.
    for _=1,math.min(n,32)do
        cursor=cursor%n+1
        local record=rows[cursor]
        local tracked=g.actors[record.actorId]
        if g.meshes[record.id]==record and not record.busy and not record.retiring and not record.entry.expired and not record.entry.suspended
            and not(tracked and tracked.pending and tracked.pending.initial)
            and(near(s,record.entry)or g.nativeAuditEventPolicy and retainedRange(g,s,tracked,record.entry))and g.now>=record.nextAudit then
            local ok,distance=pcall(distanceSq,s,record.entry)
            if ok and finite(distance)then window[#window+1]=record end
            -- A window can revisit after the nearest part's short audit
            -- interval. Selecting distance first would then starve all other
            -- actors in that same32-row window indefinitely. Oldest due wins;
            -- cached distance breaks equal deadlines without extra queries.
            if ok and finite(distance)and(not chosen or record.nextAudit<chosen.nextAudit
                or record.nextAudit==chosen.nextAudit and distance<closest)then chosen,closest=record,distance end
        end
    end
    if indexed then indexed.nativeAuditCursor=cursor else g.nativeAuditCursor=cursor end
    if not chosen then return false end
    -- Nearby actors rotate over their own bounded part index. Those visits do
    -- not advance the global cursor; every alternate selection still serves
    -- the oldest global window, including all more distant actors.
    if backgroundPreparing(g)then g.nativeAreaAuditAt=g.now+.25 end
    local siblings
    if g.nativeAuditEventPolicy and closest<=1000^2 and g.nativeAuditBurstAllowed
        and not backgroundPreparing(g)and(g.initialScans or 0)==0 then
        siblings={}
        for _,record in ipairs(window)do
            if record~=chosen and record.actorId==chosen.actorId and record.ownership.root==chosen.ownership.root then
                local at=#siblings+1
                for index,prior in ipairs(siblings)do if record.nextAudit<prior.nextAudit then at=index;break end end
                table.insert(siblings,at,record);if #siblings>2 then table.remove(siblings)end
            end
        end
    end
    chosen.busy=true;g.workJob={kind='nativeAudit',record=chosen,nearSiblings=siblings};return true
end
local function nextNearRepair(g,s,job)
    if not job.nearRepairCohort or not g.nativeAuditEventPolicy or not g.nativeAuditBurstAllowed
        or(g.nativeAuditChecksThisUpdate or 0)>=4 or s.vision~=g or g.nativeStopping
        or backgroundPreparing(g)or(g.initialScans or 0)>0 then return end
    local siblings=job.nearSiblings;local record=siblings and table.remove(siblings,1)
    local source=job.nearRepairSource
    if not record or not source or g.meshes[record.id]~=record or record.busy or record.retiring
        or record.entry.expired or record.entry.suspended or record.actorId~=source.actorId
        or record.ownership.root~=source.ownership.root or record.entry~=source.entry
        or not within(s,record.entry,1000)then return end
    -- Advisory records only. The next phase independently rereads its exact
    -- leaf/owner/typed tuple; no native proof or captured pointer is reused.
    record.busy=true
    g.workJob={kind='nativeAudit',record=record,nearSiblings=siblings,
        nearRepairCohort=true,nearRepairSource=source}
end
local function continueHealthyAudit(g,s)
    -- Healthy observations need no native call. Reuse spare phases from the
    -- existing16-step/1ms slice, stopping after four fresh leaves, queued
    -- native work, cancellation or foreground discovery. Each leaf still
    -- performs its own complete identity/owner/typed-scalar observation.
    if g.nativeAuditEventPolicy and g.nativeAuditBurstAllowed and not g.nativeAuditWorkQueued
        and(g.nativeAuditChecksThisUpdate or 0)<4 and s.vision==g and not g.nativeStopping
        and not backgroundPreparing(g)and(g.initialScans or 0)==0 then g.nativeAuditContinue=true end
end
local function wakeCapacityReservation(g)
    local reservation=g.nativeCapacityReservation
    if not reservation or reservation.job.stage~='capacity-wait'or reservation.wakeAt==g.now
        or g.nativeLogicalPending then return false end
    reservation.wakeAt=g.now
    if reservation.victimRoot and(type(g.backend.sourceRootClosed)~='function'
        or not g.backend:sourceRootClosed(reservation.victimRoot))then return false end
    -- The queued continuation already owns its bounded advisory candidates.
    -- ACK arrival may wake it on the ordinary discovery turn; no new scan,
    -- getter, native request or work/time allowance is created here.
    for _,name in ipairs({'primaryWork','backgroundWork'})do
        for index,job in ipairs(g[name]or{})do
            if job==reservation.job then table.remove(g[name],index);g.workJob=job;return true end
        end
    end
    return false
end
local function selectWork(g,s)
    for _=1,4 do
        g.workTurn=(g.workTurn or 0)%4+1
        if g.workTurn==1 then
            if wakeCapacityReservation(g)or startScan(g,s)or takeJob(g,'primaryWork',s)then return true end
        elseif g.workTurn==2 then
            -- Release retired baselines, then finish visible bodies before
            -- lower-priority attachment discovery and standalone audits.
            if takeJob(g,'cleanupWork')or takeJob(g,'primaryWork',s)
                or(not g.nativeWarming or g.nativeAreaPreparing and g.nativeCaptureCandidates)and takeJob(g,'backgroundWork',s)then return true end
        elseif g.workTurn==3 and #g.meshOrder>0 then
            -- Baseline release wins over live audits, while turn1 reserves
            -- discovery/body progress even under repeated native root churn.
            if takeJob(g,'cleanupWork')then return true end
            g.restoreCursor=g.restoreCursor%#g.meshOrder+1;local r=g.meshOrder[g.restoreCursor]
            refreshTrackedRow(g,s,g.actors[r.actorId])
            if not r.busy then
            if r.retiring or r.entry.expired or not retainedRange(g,s,g.actors[r.actorId],r.entry)or suspensionExpired(g,r.ownership.root)then
                beginRestore(g,r)
                if g.native and g.nativeLogicalPending then queueJob(g,g.workJob);g.workJob=nil
                else return true end
            elseif not g.native and (g.initialScans or 0)==0 and not r.entry.suspended
                and (not current(s,r.actor)or not meshCurrent(g,r))then
                beginRestore(g,r);return true
            elseif not g.native and not r.entry.suspended and (g.initialScans or 0)==0 and g.now>=r.nextAudit then
                if g.reflectedStencil then
                    g.workJob={kind='stencil-audit',record=r}
                    return true
                end
                local asset,kind=physicalRenderer(g,r.mesh)
                local n=call(r.mesh,'GetNumMaterials')
                if not asset or not finite(n)or n%1~=0 or n<1 or n>M.MAX_SLOTS then beginRestore(g,r)
                else beginMesh(g,r,n,asset,kind,'audit')end
                return true
            end
            end
            if nativeAudit(g,s)then return true end
        elseif g.workTurn==4 then
            if #g.actorOrder>0 then
                g.actorCursor=g.actorCursor%#g.actorOrder+1
                local id=g.actorOrder[g.actorCursor];local row=g.actors[id]
                refreshTrackedRow(g,s,row)
                if row.entry.expired or not retainedRange(g,s,row,row.entry)or suspensionExpired(g,row.root)
                    or (g.initialScans or 0)==0 and not row.entry.suspended
                        and not row.pending and not row.backgroundPending
                        and (not g.parts:rootCurrent(row.root)or not current(s,row.entry.actor))then retireActor(g,id,row)end
            end
            -- One independent lane keeps existing attachment work moving
            -- while periodic body refreshes occupy the primary lane.
            if takeJob(g,'cleanupWork')or(not g.nativeWarming or g.nativeAreaPreparing and g.nativeCaptureCandidates)
                and(g.initialScans or 0)==0 and takeJob(g,'backgroundWork',s)then return true end
        end
    end
    return false
end
local function workStep(g,s,job)
    refreshTrackedRow(g,s,job.tracked or job.record and g.actors[job.record.actorId])
    if job.kind=='scan'then return scanStep(g,s,job)
    elseif job.kind=='mesh'then return meshStep(g,s,job)
    elseif job.kind=='stencil-audit'then
        local r=job.record
        local asset,kind=physicalRenderer(g,r.mesh)
        local tier=asset and nativeComponentTier(r.mesh,asset,kind,r.entry.type)
        if tier then
            r.nextAudit=g.now+.75
            stencilFields.apply(r,function(restoring)return meshCurrent(g,r,restoring)end,tier)
            finishJob(g,job)
        else beginRestore(g,r)end
        return true
    elseif job.kind=='nativeAudit'then
        g.nativeAuditChecksThisUpdate=(g.nativeAuditChecksThisUpdate or 0)+1
        local r=job.record
        if r.retiring or r.entry.expired or not(near(s,r.entry)
            or g.nativeAuditEventPolicy and retainedRange(g,s,g.actors[r.actorId],r.entry))or suspensionExpired(g,r.ownership.root)
            or not parts.matches(r.ownership.identity,r.mesh)then
            if g.nativeAuditEventPolicy then g.nativeAuditWorkQueued=true end
            beginRestore(g,r);return true
        end
        if r.entry.suspended then finishJob(g,job);return true end
        -- Exact leaf identity precedes renderer getters. Full native owner,
        -- world and attachment authority remains at each backend operation.
        -- Classification and the pure audit offer share this single phase.
        if not parts.matches(r.ownership.owner,call(r.mesh,'GetOwner'))then
            if g.nativeAuditEventPolicy then g.nativeAuditWorkQueued=true end
            beginRestore(g,r);return true
        end
        local wantedTag,wantedMask,observation
        if type(g.backend.fieldExpectation)=='function'then wantedTag,wantedMask,observation=g.backend:fieldExpectation(r)end
        if job.nearRepairCohort and observation~='active'then
            r.nextAudit=g.now+.05;finishJob(g,job);return true
        end
        if observation=='pending'then
            r.nextAudit=g.now+.05;finishJob(g,job);return true
        end
        local tupleKnown,tupleHealthy=false,false
        if observation=='active'then
            local depth,tag,mask=read(r.mesh,'bRenderCustomDepth'),read(r.mesh,'CustomDepthStencilValue'),read(r.mesh,'CustomDepthStencilWriteMask')
            -- Observed reflected scalars only decide whether to ASK native for
            -- repair. They never authorize a write or replace native readback.
            if not parts.matches(r.ownership.identity,r.mesh)
                or not parts.matches(r.ownership.owner,call(r.mesh,'GetOwner'))then
                if g.nativeAuditEventPolicy then g.nativeAuditWorkQueued=true end
                beginRestore(g,r);return true
            end
            tupleKnown=type(depth)=='boolean'and finite(tag)and tag%1==0 and tag>=0 and tag<=255
                and finite(mask)and mask%1==0 and mask>=0 and mask<=255
            tupleHealthy=tupleKnown and depth and tag==wantedTag and mask==wantedMask
            if job.nearRepairCohort and not tupleKnown then
                r.nextAudit=g.now+.05;finishJob(g,job);return true
            end
            g.nativeLocalChecks=math.min((g.nativeLocalChecks or 0)+1,1000000)
            if tupleHealthy and g.now<(r.nextRendererAudit or 0)then
                g.nativeLocalHealthy=math.min((g.nativeLocalHealthy or 0)+1,1000000)
                r.nativeAuditDeferred=nil;r.nextAudit=g.now+.2;finishJob(g,job)
                nextNearRepair(g,s,job);continueHealthyAudit(g,s);return true
            end
            if not tupleKnown then g.nativeTupleUnknown=math.min((g.nativeTupleUnknown or 0)+1,1000000)
            elseif not tupleHealthy then g.nativeTupleDirty=math.min((g.nativeTupleDirty or 0)+1,1000000)end
        end
        local asset,kind=physicalRenderer(g,r.mesh)
        local tier,assetName,componentName
        if asset then tier,assetName,componentName=nativeComponentTier(r.mesh,asset,kind,r.entry.type)end
        if not tier then
            if g.nativeAuditEventPolicy then g.nativeAuditWorkQueued=true end
            beginRestore(g,r);return true
        end
        local renderChanged,observedRenderer=false,nil
        if observation=='active'then
            renderChanged=r.nativeRendererIdentity~=nil and(not parts.matches(r.nativeRendererIdentity,asset)
                or r.nativeRendererKind~=kind or r.nativeTier~=tier)
            local identity=parts.identity(asset)
            if not identity or not parts.matches(r.ownership.identity,r.mesh)
                or not parts.matches(r.ownership.owner,call(r.mesh,'GetOwner'))then
                if g.nativeAuditEventPolicy then g.nativeAuditWorkQueued=true end
                beginRestore(g,r);return true
            end
            observedRenderer=identity
            if job.nearRepairCohort and renderChanged then
                -- A renderer transition belongs to its own guarded event;
                -- a tuple-repair cohort never consumes or substitutes it.
                r.nextAudit=g.now+.05;finishJob(g,job);return true
            end
            if tupleHealthy and not renderChanged then
                r.nativeRendererIdentity=identity;r.nativeRendererKind=kind;r.nextRendererAudit=g.now+1
                g.nativeLocalHealthy=math.min((g.nativeLocalHealthy or 0)+1,1000000)
                r.nativeAuditDeferred=nil;r.nextAudit=g.now+.2;finishJob(g,job)
                nextNearRepair(g,s,job);continueHealthyAudit(g,s);return true
            end
            if renderChanged then g.nativeRendererChanges=math.min((g.nativeRendererChanges or 0)+1,1000000)end
        end
        local accepted,reason=offerNativeComponent(g,r,tier,assetName,componentName,kind,s,renderChanged)
        if accepted and observedRenderer then
            r.nativeRendererIdentity=observedRenderer;r.nativeRendererKind=kind;r.nextRendererAudit=g.now+1
        end -- queue pressure cannot consume a positively observed renderer transition
        -- An enqueue rejection is not a healthy native field readback. Retry
        -- transient scheduling pressure promptly; native ownership and capture
        -- attempt limits remain entirely in the backend.
        r.nativeAuditDeferred=accepted~=true and reason~='already queued'or nil
        r.nextAudit=g.now+(accepted~=true and reason=='phase pending'and .05 or observation=='active'and not tupleKnown and 1 or .2)
        if accepted and observation=='active'and tupleKnown and not tupleHealthy and not renderChanged then
            job.nearRepairCohort=true;job.nearRepairSource=job.nearRepairSource or r
        else job.nearRepairCohort=nil end
        finishJob(g,job);nextNearRepair(g,s,job);return true
    elseif job.kind=='restore'then
        local r=job.record;local slot=job.slots[job.index]
        if g.native then
            local _,why
            if r.nativeRootRevoked then _,why=g.backend:retireRoot(r.ownership.root,'discovery generation retired')
            else _,why=g.backend:retireComponent(r,'component discovery retired')end
            if why=='logical phase pending'then return false end -- retry this existing cleanup job after the exact phase finishes
            forgetRecord(g,r);finishJob(g,job);return true
        end
        if slot~=nil then
            job.index=job.index+1;local original=r.originals[slot]
            if job.unleased then
                if g.cleanupReport then g.cleanupReport.slotsUnleased=g.cleanupReport.slotsUnleased+1 end
            else
                local _,outcome=restoreSlot(g,r,slot,original)
                -- Rejection applies to this component lease, not its slot.
                -- Do not repeat an expensive fresh-root proof for every pin.
                -- Foreign slots and failed readbacks still follow their own
                -- ordinary behavior; successful writes retain every proof.
                job.unleased=outcome=='slotsUnleased'
            end
            release(g,original);r.originals[slot]=nil;r.originalIdentities[slot]=nil
        else restoreMesh(g,r,job.unleased);forgetRecord(g,r);finishJob(g,job)end
        return true
    end
end
local function nativeWeight(s,g,value)
    -- This is only our captured FPV camera scalar. NativeService separately
    -- proves the selected view before touching its owned blendable row.
    local actor,world,component=s.camera,s.world,g.camera
    local function current()return s.vision==g and s.camera==actor and s.world==world and g.camera==component end
    if not current()or not finite(value)or not nativeConfig.scope(s)or not current()then return false end
    if not parts.matches(g.worldIdentity,s.world)or not parts.matches(g.nativeActorIdentity,s.camera)
        or not parts.matches(g.nativeCameraIdentity,read(s.camera,'CameraComponent'))
        or not parts.matches(g.nativeCameraIdentity,g.camera)then return false end
    if not current()or not nativeConfig.scope(s)or not current()then return false end
    local ok=pcall(function()g.camera.PostProcessBlendWeight=value end)
    if not ok or not current()or not nativeConfig.scope(s)or not current()then return false end
    local restored=parts.matches(g.nativeCameraIdentity,read(s.camera,'CameraComponent'))
        and parts.matches(g.nativeCameraIdentity,g.camera)and read(g.camera,'PostProcessBlendWeight')==value
    return current()and restored
end
local function restoreNativeWeight(s,g)
    if not g.nativeWeightOwned then return true end
    if not restoreRetryReady(g,'nativeWeightRestoreAttempts')then
        g.nativeWeightRestorePending=true;g.nativeWeightRestoreDebt=true;g.nativeDebt=true
        g.reason='owned camera blend weight restoration not acknowledged';return false
    end
    g.nativeWeightRestoreAttempted=true
    g.nativeWeightRestoreAttempts=math.min((g.nativeWeightRestoreAttempts or 0)+1,1000000)
    if not nativeWeight(s,g,g.weight)then
        g.nativeWeightRestorePending=true
        if g.nativeWeightRestoreAttempts>=8 then
            g.nativeWeightRestoreDebt=true;g.nativeDebt=true;g.reason='owned camera blend weight restoration not acknowledged'
        end
        once(g,'native-weight-restore-pending','owned camera blend weight restoration pending readback; eight immediate attempts then at most one owned retry per second')
        return false
    end
    if g.nativeWeightRestoreDebt and g.reason=='owned camera blend weight restoration not acknowledged'then
        g.nativeDebt=nil;g.reason=nil
    end
    g.nativeWeightRestoreDebt=nil
    g.nativeWeightRestorePending=nil;g.nativeWeightOwned=false;return true
end
local admissionReasons={not_current_engine_tick=true,resource_sample_not_advanced=true,resource_sample_unknown=true,
    resource_sample_stale=true,hard_resource_barrier=true,commit_below_2048=true,commit_below_512=true,commit_below_256=true,physical_below_256=true,uobject_high_water=true,uobject_fixed_reserve=true}
local allocationWaitReasons={commit_below_2048=true,commit_below_512=true,commit_below_256=true,physical_below_256=true,uobject_high_water=true,uobject_fixed_reserve=true}
local nativeProgressStages={begin=true,create=true,configurePP=true,armed=true,cameraStage=true,cameraActivate=true,
    restore=true,retire=true,neutralize=true,cameraRemove=true,release=true,drain=true,idle=true}
local function nativeWait(g,kind,reason,sample)
    if kind=='scope'then reason='current_fpv_owner_tick'
    elseif not admissionReasons[reason]then reason='admission_unavailable'end
    g.nativeWaitKind=kind;g.nativeWaitReason=reason
    if type(sample)=='table'then
        local cached=g.nativeWaitSample or{};g.nativeWaitSample=cached
        cached.ram,cached.commit,cached.used,cached.maximum=sample.ram,sample.commit,sample.used,sample.maximum
    else g.nativeWaitSample=nil end
    local key='native-wait-'..kind..'-'..reason;if g.logged[key]then return end
    local measured=''
    if type(sample)=='table'then measured=' RAM_MB='..tostring(sample.ram)..' commit_MB='..tostring(sample.commit)
        ..' UObject='..tostring(sample.used)..'/'..tostring(sample.maximum)end
    once(g,key,'dedicated compositor waiting: '..reason..' stage='..g.nativeStage
        ..' assets_ready='..math.min((g.assetIndex or 1)-1,3)..'/3'..measured)
end
local function nativeResume(g)
    if not g.nativeWaitKind then return end
    once(g,'native-resume-'..g.nativeWaitKind..'-'..g.nativeWaitReason,
        'dedicated compositor '..(g.nativeStopping and'cleanup continues'or'admission resumed')..' stage='..g.nativeStage)
    g.nativeWaitKind=nil;g.nativeWaitReason=nil;g.nativeWaitSample=nil
end
local function nativeProgress(g,status,now)
    local progress=status.bootstrapProgress
    if finite(progress)and progress>=1 and progress<=256 then
        local bucket=math.floor((progress-1)/32)
        once(g,'native-bootstrap-'..bucket,'native bootstrap progress='..progress..'/256 (not active)')
    end
    if nativeProgressStages[status.state]then once(g,'native-stage-'..status.state,'dedicated compositor native stage='..status.state)end
    if status.cameraRowRemoved==true then once(g,'native-camera-removed','dedicated compositor camera row removed; field cleanup is separate')end
    if status.active then g.nativeActivated=true;once(g,'native-active','dedicated compositor active (mode '..g.mode..')')end
    if status.active then once(g,'native-rpc-timing','native RPC timing counters armed; existing clock samples only, no additional native queries')end
    if type(status.lastRootFailure)=='string'then
        local reason=status.lastRootFailure:sub(1,96)
        once(g,'native-root-failure-'..reason,'thermal target suspended: '..reason)
    end
    if finite(status.assignedSlots)and status.assignedSlots>0 then
        once(g,'native-target-assigned','thermal target material assigned; slots='..status.assignedSlots)
    end
    -- Pure Lua progress counters: at most one changed summary per five seconds.
    -- They distinguish queued work from completed assignments without another RPC.
    if status.active and finite(now)and now>=(g.nativeCoverageNext or 0)then
        g.nativeCoverageNext=now+5
        local function count(value,maximum)
            return finite(value)and value%1==0 and value>=0 and value<=maximum and value or 0
        end
        local text='assigned='..count(status.assignedSlots,2048)..' offered='..count(status.records,2048)
            ..' pending='..count(status.pendingRecords,2048)..' groups='..count(status.groups,128)
            ..' cap_skips='..count(status.groupCapSkips,2048)..' audits='..count(status.pendingAudits,2048)
            ..' root_debt='..count(status.rootCleanupDebt,128)..' component_debt='..count(status.componentCleanupDebt,512)
            ..' captures='..count(status.captureCalls,1000000)..' capture_fail='..count(status.captureFailures,1000000)
            ..' capture_batch='..count(status.captureBatchCalls,1000000)..' capture_fallback='..count(status.captureBatchFallbacks,1000000)
            ..' capture_defer='..count(status.captureBatchDeferred,1000000)
            ..' capture_exhausted='..count(status.exhaustedCaptures,512)..' skipped='..count(status.skippedRecords,2048)
            ..' discovery_recovery='..count(status.discoveryRecoveryAdmissions,512)
            ..' batch='..count(status.fieldBatchCalls,1000000)..' batch_items='..count(status.fieldBatchItems,1000000)
            ..' batch_fallback='..count(status.fieldBatchFallbacks,1000000)..' batch_fail='..count(status.fieldBatchFailures,1000000)
            ..' batch_defer='..count(status.fieldBatchDeferred,1000000)..' batch_no_result='..count(status.fieldBatchNoOutcome,1000000)
            ..' refresh='..count(status.renderRefreshes,1000000)..' refresh_pending='..count(status.pendingRenderRefreshes,512)
            ..' event_repair='..(status.eventDrivenFields and 1 or 0)..' local_checks='..count(g.nativeLocalChecks,1000000)
            ..' local_healthy='..count(g.nativeLocalHealthy,1000000)..' tuple_dirty='..count(g.nativeTupleDirty,1000000)
            ..' tuple_unknown='..count(g.nativeTupleUnknown,1000000)..' renderer_change='..count(g.nativeRendererChanges,1000000)
            ..' retiring='..count(status.retiringRecords,2048)..' closed='..count(status.closedRecords,2048)
            ..' collision_restore='..count(status.collisionRestorePriorities,1000000)
            ..' settle_probes='..count(status.extinctionProbes,1000000)..' settle_closed='..count(status.extinctionSettled,1000000)
            ..' candidate_warm_slices='..count(g.nativeCandidateWarmSlices,1000000)
        local area=g.nativeArea
        if area then
            text=text..' area_preparing='..(g.nativeAreaPreparing and 1 or 0)..' field_preparing='..(g.nativeFieldPreparing and 1 or 0)..' area_census='..(area.censusReady and 1 or 0)
                ..' area_roots='..count(area.roots,2048)..' area_unloaded='..count(area.suspended,2048)
                ..' area_hidden='..count(area.hidden,2048)..' area_eligible='..count(area.eligible,2048)
                ..' area_undiscovered='..count(area.notDiscovered,2048)..' area_discovering='..count(area.discovering,2048)
                ..' area_discovered='..count(area.discovered,2048)..' area_queued_fields='..count(status.pendingRecords,2048)
                ..' area_armed_fields='..count(status.assignedSlots,2048)..' area_settling='..count(status.pendingSettlingRefreshes,512)
                ..' area_periodic='..count(status.pendingPeriodicRefreshes,512)..' area_repeat_deferred='..count(area.periodicScansDeferred,1000000)
                ..' area_repeat_escape='..count(area.periodicScanEscapes,1000000)..' area_proxy_escape='..count(status.areaPeriodicEscapes,1000000)
                ..' capacity_wait='..(g.nativeCapacityReservation and 1 or 0)..' capacity_blocked='..count(area.capacityBlocked,96)
                ..' capacity_replacements='..count(g.nativeCapacityReplacements,1000000)
        end
        if type(status.lastBatchFailure)=='string'then
            text=text..' last_batch='..status.lastBatchFailure:sub(1,112):gsub('[^A-Za-z0-9 _:%-;=%.]','_')
        end
        local timing=g.nativeRpcTiming
        if timing then
            text=text..' rpc_calls='..timing.calls..' rpc_total_ms='..string.format('%.3f',timing.total*1000)
                ..' rpc_max_ms='..string.format('%.3f',timing.maximum*1000)..' rpc_max_op='..timing.maximumOp
            for _,op in ipairs({'generationBegin','generationPrepare','componentCapture','componentCaptureBatch','componentFieldsBatch','componentSettleExtinct'})do
                local row=timing.ops[op]
                if row then text=text..' rpc_'..op..'='..row.calls..'/'..string.format('%.3f',row.total*1000)..'/'..string.format('%.3f',row.maximum*1000)end
            end
        end
        if text~=g.nativeCoverageLast then
            g.nativeCoverageLast=text;g.log('Vision: thermal coverage '..text)
        end
    end
end
local assetRetryDelays={0.25,0.75,1.5}
local function nativeAssetStep(s,g,now)
    if g.assetRetryAt and now<g.assetRetryAt then return false end
    local function guarded(stage)
        if s.vision~=g or g.nativeStopping or not nativeConfig.scope(s)then return false end
        if stage=='load'then
            local admitted,why,snapshot=nativeConfig.admit(s,true)
            if not admitted then return false,'admission_deferred',why,snapshot end
        end
        return true
    end
    g.assetLoader=g.assetLoader or(nativeConfig.loader or function(guard)return dofile(here..'asset_loader.lua').new(guard)end)(guarded)
    local probes=type(g.assetLoader.find)=='function'
    local deadline=M.clock()+M.WORK_SECONDS
    for _=1,probes and 3 or 1 do
        local path=nativeAssets[g.assetIndex]
        if not path then g.nativeStage='hello';g.nativeAssetsResident=probes;return probes end
        once(g,'native-asset-start-'..g.assetIndex,'dedicated asset resolving '..g.assetIndex..'/3 '..path)
        local object,why,fatal,deferredReason,deferredSample
        if probes then
            object,why,fatal=g.assetLoader:find(path)
            if not object and(why~='not_resident'or fatal~=false)then
                g.nativeStage='unavailable';g.reason='dedicated resident probe failed: '..tostring(why)
                once(g,'native-assets',g.reason);return false
            end
            -- A completed null load can race world streaming on re-entry.
            -- Probe residency twice before allowing one final guarded load.
            if not object and g.assetRetry and g.assetRetry<#assetRetryDelays then
                g.assetRetry=g.assetRetry+1
                g.assetRetryAt=now+assetRetryDelays[g.assetRetry]
                return false
            end
        end
        local allocated=not object
        if allocated then
            local allowed,reason,sample=nativeConfig.admit(s,true)
            if not allowed then nativeWait(g,'resources',reason,sample);return false end
            -- Only these three fixed dedicated assets opt into the guarded
            -- soft-first route. Existing injected loaders keep their old API.
            local load=type(g.assetLoader.loadSoftFirst)=='function'and g.assetLoader.loadSoftFirst or g.assetLoader.load
            object,why,fatal,deferredReason,deferredSample=load(g.assetLoader,path)
            if not object then
                if why=='admission_deferred'and fatal==false then nativeWait(g,'resources',deferredReason,deferredSample);return false end
                if probes and not g.assetRetry and fatal==false and why=='registry fallback returned no object' then
                    g.assetRetry=1
                    g.assetRetryAt=now+assetRetryDelays[1]
                    return false
                end
                g.nativeStage='unavailable';g.reason='dedicated asset unavailable: '..tostring(why);once(g,'native-assets',g.reason);return false
            end
        end
        -- Resident lookups share no allocation stage. Each wrapper was checked
        -- under this generation's fresh guard; no old loader closure is reused.
        if s.vision~=g or g.nativeStopping then return false end
        if not nativeConfig.scope(s)then M.abandon(s);return false end
        once(g,'native-asset-ready-'..g.assetIndex,'dedicated asset ready '..g.assetIndex..'/3')
        g.assetRetry,g.assetRetryAt=nil,nil
        g.assetIndex=g.assetIndex+1
        -- StaticFindObject can itself take several frames' worth of time in a
        -- populated world. Leave the next lookup (or handshake) for the next tick.
        if allocated or M.clock()>=deadline then return false end
    end
    if probes and not nativeAssets[g.assetIndex]then
        g.nativeStage='hello';g.nativeAssetsResident=true;return true
    end
    return false
end
local function nativePump(s,g,now)
    if s.vision~=g or not g.native then return end
    if g.cleanupDone then
        local mode=g.pendingMode;g.pendingMode=nil
        if mode~=nil then s.vision=nil;return M.apply(s,mode,g.log)end
        return
    end
    if g.nativeStage=='unavailable'then return end -- terminal bootstrap outcome, not a new resource wait
    local scope=nativeConfig.scope(s)
    if not scope then nativeWait(g,'scope');if g.nativeScopeSeen then M.abandon(s)end;return end
    g.nativeScopeSeen=true
    if g.nativeStopping and not g.backendStarted then g.cleanupDone=true;return end
    if not g.nativeStopping then
        local state=g.backendStarted and g.backend and g.backend:status()
        local allocating=state and state.state=='create' -- the one fixed compositor, including its yielded constructor request
        local admitted,reason,sample=nativeConfig.admit(s,allocating==true)
        if not admitted then
            nativeWait(g,'resources',reason,sample)
            local parkedField=false
            if g.nativeActivated and reason=='resource_sample_stale'then
                local status=g.backend and g.backend:status()
                parkedField=status and status.active==true and status.fieldOnly==true
            end
            -- An allocation floor denies all further RPCs, including any
            -- pending create. Keep the already owned camera row/materials;
            -- a stale sample also parks an active field compositor without
            -- granting any work. Hard pressure or lost authority still cleans.
            if g.nativeActivated and not allocationWaitReasons[reason]and not parkedField then
                M.stop(s,'thermal resource admission lost after activation')
            end
            return -- exact queued work is paused, never run with denied admission
        end
    end
    nativeResume(g)
    if g.nativeStage=='assets'then
        if not nativeAssetStep(s,g,now)then return end
    end
    if g.nativeStage=='hello'then
        if not nativeConfig.driver then
            local Wire=dofile(here..'thermal_wire.lua')
            nativeConfig.driver=Wire.load(nativeConfig.root,function(value)
                local fresh=value and nativeConfig.scope(value.session)
                if not fresh or fresh.epoch~=value.epoch then return end
                return fresh.camera,fresh.actor,fresh.world
            end,nativeConfig.load)
        end
        if not nativeConfig.driver:ready()then
            local ok,why=nativeConfig.driver:hello(scope)
            if not ok then g.nativeStage='unavailable';g.reason=why;once(g,'native-hello','native writer handshake unavailable: '..tostring(why));return end
        end
        once(g,'native-hello-ready','native writer transport handshake complete; generation not active')
        g.nativeStage='start';if not g.nativeAssetsResident then return end
    end
    if g.nativeStage=='start'then
        if not nativeConfig.backendInstance then
            nativeConfig.backendInstance=(nativeConfig.backend or function(dispatch)return dofile(here..'thermal_backend.lua').new(dispatch,{clock=M.clock,cooperative=true,fieldOnly=true,nativeCandidateQueue=true,eventDrivenFields=true,
                restoreRetryHint=function(hint,op,scope,args)return type(nativeConfig.driver.isRestoreRetryHint)=='function'
                    and nativeConfig.driver:isRestoreRetryHint(hint,op,scope,args)end})end)(function(op,fresh,...)
                local timingGeneration=nativeConfig.activeGeneration
                local timerOK,timerBefore=pcall(M.clock)
                local returned=table.pack(pcall(nativeConfig.driver.dispatch,nativeConfig.driver,op,fresh,...))
                local active=nativeConfig.activeGeneration
                local afterOK,timerAfter=pcall(M.clock)
                if timerOK and afterOK and active==timingGeneration then pcall(recordRpcTiming,active,op,timerBefore,timerAfter)end
                if active and(not returned[1]or returned[2]==nil or returned[2]==false)then
                    local why=returned[1]and returned[3]or returned[2]
                    if type(why)=='table'then why='opcode='..tostring(why.opcode or why.operation or why.code)..' providerStatus='..tostring(why.providerStatus or why.status)end
                    pcall(once,active,'native-op-'..op,'native '..op..' '..tostring(why or'false/unavailable'):sub(1,192))
                end
                if active and op=='componentFields'and returned[1]and type(returned[2])=='table'
                    and rawget(returned[2],'ok')==false then
                    local action=select(3,...)
                    if action=='arm'or action=='release'then
                        -- Existing plain result scalars only. Diagnostic failure
                        -- cannot alter the original response or cleanup outcome.
                        local reason,owned=rawget(returned[2],'reason'),rawget(returned[2],'owned')
                        reason=type(reason)=='string'and reason:sub(1,160):gsub('[^A-Za-z0-9 _:%-;=%.]','_')or'unavailable'
                        owned=finite(owned)and owned%1==0 and owned>=0 and owned<=7 and tostring(owned)or'unknown'
                        pcall(once,active,'native-fields-'..action,'native componentFields action='..action..' owned='..owned..' reason='..reason)
                    end
                end
                if not returned[1]then return nil,'native marshal exception'end
                return table.unpack(returned,2,returned.n)
            end)
        end
        g.backend=nativeConfig.backendInstance
        local ok,why=g.backend:start(scope,g.mode)
        if not ok then g.nativeStage='unavailable';g.reason=why;once(g,'native-start','native thermal generation unavailable: '..tostring(why));return end
        once(g,'native-start-ready','native thermal generation queued; bootstrap not active')
        g.backendStarted=true;g.nativeStage='pump';return
    elseif g.nativeStage=='unavailable'then return end
    local before=g.backend:status()
    if before.state=='armed'and not g.nativeStopping then
        if not finite(g.weight)then
            M.stop(s,'captured camera blend weight unavailable');g.reason='captured camera blend weight unavailable';return
        end
        g.nativeWeightOwned=true -- intent precedes the scalar setter, including uncertain failure
        if not nativeWeight(s,g,1)then
            M.stop(s,'owned camera blend weight unavailable');g.reason='owned camera blend weight unavailable';return
        end
        g.backend:activate();nativeProgress(g,g.backend:status(),now);return -- prior legacy state retired; own camera contribution enabled first
    end
    g.backend:step(scope,now) -- SAME existing EngineTick scheduler; no second loop/actor scan
    local status=g.backend:status();g.nativeStatus=status
    nativeProgress(g,status,now)
    if status.state=='idle'then
        local clean=(status.cleanupAcknowledged==true and status.detachedAcknowledged~=true
                and(not status.quarantinedFieldDebt or status.quarantinedFieldDebt==0)
                and status.encodersNeutralized==true and status.cameraRowRemoved==true)
        local detached=status.detachedAcknowledged==true and status.cleanupAcknowledged==false
            and status.cameraRowRemoved==true and status.encodersNeutralized==true
            and finite(status.quarantinedFieldDebt)and status.quarantinedFieldDebt%1==0
            and status.quarantinedFieldDebt>0 and status.quarantinedFieldDebt<=512
        g.nativeDetached=detached and not clean or nil
        g.nativeQuarantinedFieldDebt=g.nativeDetached and status.quarantinedFieldDebt or nil
        g.cleanupDone=clean or detached
        if g.cleanupDone then g.cleanupDone=restoreNativeWeight(s,g)end
        if g.cleanupDone and g.nativeDetached then
            s.nativeVisionDebt={state='quarantined',fields=g.nativeQuarantinedFieldDebt,restored=false}
            once(g,'native-detached','dedicated generation detached; field debt retained='..g.nativeQuarantinedFieldDebt)
        end
        if not g.cleanupDone and not g.nativeWeightRestorePending then g.nativeDebt=true;g.reason=g.reason or'native cleanup acknowledgement incomplete'end
    elseif status.state=='unavailable'then
        g.reason=status.reason or'native generation unavailable'
        once(g,'native-unavailable','native thermal preparation unavailable: '..tostring(g.reason))
    elseif status.state=='debt'then
        g.nativeDebt=true;g.reason=status.reason or'native generation debt'
        once(g,'native-debt','native thermal stopped with retained debt: '..tostring(g.reason))
        -- A quarantined bootstrap material never reached the camera or any
        -- target. Preserve its native ledger and release the camera for the
        -- requested compatible mode once its original blend weight is proven.
        if status.bootstrapRetentionOnly and restoreNativeWeight(s,g)then
            s.nativeVisionDebt=status
            s.compatibleThermal=true
            s.reflectedThermalRequested=true
            if nativeConfig.activeGeneration==g then nativeConfig.activeGeneration=nil end
            s.vision=nil
            g.log('Vision: using compatible thermal rendering after quarantined compositor creation')
        end
    end
end
function M.pump(s,now)local g=s and s.vision;if g and g.native then return nativePump(s,g,now or 0)end end
local function refreshNativeDistances(g,s)
    if not g.backend or type(g.backend.updateComponentDistance)~='function'then return end
    local rows=g.meshOrder;local n=#rows;if n==0 then return end
    local cache=s.worldExperiments and s.worldExperiments.byAddress
    if not cache then return end
    -- Advisory ordering only: bounded Lua metadata reads from the existing
    -- scanner publication, never UObject getters, new discovery or authority.
    for _=1,math.min(n,64)do
        g.nativeDistanceCursor=(g.nativeDistanceCursor or 0)%n+1
        local record=rows[g.nativeDistanceCursor]
        local root=record.ownership and record.ownership.root
        local entry=root and cache[root.identity.address]
        if entry and not entry.expired and not entry.suspended and entry.key==root.identity.address
            and entry.actor==root.entry.actor then
            local ok,distance=pcall(distanceSq,s,entry)
            if ok and finite(distance)and distance>=0 then
                g.backend:updateComponentDistance(record,distance,record.nativePriority==true)
                local tracked=g.actors[record.actorId]
                if tracked and tracked.root==root then setNearAuditActor(g,tracked,distance<=1000^2)end
            end
        end
    end
end
function M.update(s,now)
    local g=s.vision;if not g then return end
    g.now=now or 0
    if g.legacyStopping then M.restore(s);return end
    if g.native then
        local started=M.clock()
        refreshNativeDistances(g,s)
        local status=g.backend and g.backend:status()
        if g.backendStarted and status and status.fieldOnly and status.active and not g.nativeStopping then maintainPrefetch(g,s,status)end
        -- Only production's explicit advisory queue policy or actual Ready
        -- permits this discovery route. Pending candidates grant no native
        -- capture/write authority; native still proves actor/world/full path.
        g.nativeCaptureCandidates=g.backendStarted==true and status and status.fieldOnly==true
            and(status.nativeCandidateQueue==true or status.nativeComponentCapture==true)or nil
        g.nativeCandidateWarming=g.nativeCaptureCandidates and status.nativeComponentCapture~=true or nil
        if g.nativeCandidateWarming then g.nativeCandidateWarmSlices=math.min((g.nativeCandidateWarmSlices or 0)+1,1000000)end
        -- Backend status is pure bookkeeping and remains unchanged throughout
        -- this discovery slice. Keep exact cleanup jobs queued until their
        -- existing native continuation has reached a safe local boundary.
        g.nativeLogicalPending=status and status.logicalPhasePending==true or nil
        if g.nativeCapacityBlocked then checkCapacityClosures(g)end
        if g.backendStarted and status and status.fieldOnly==true and type(g.backend.setAreaPreparing)=='function'and not g.nativeStopping then
            updateNativeArea(g,s,status);g.backend:setAreaPreparing(g.nativeFieldPreparing)
        else g.nativeAreaPreparing=nil end
        local warming=g.backendStarted and g.nativeStage=='pump'and status
            and(status.state=='begin'or status.state=='create'or status.state=='configurePP'
                or status.state=='armed'or status.state=='cameraStage'or status.state=='cameraActivate')
        if status and(status.active or warming)and not g.nativeStopping and nativeConfig.admit(s,false)
            and(not warming or nativeConfig.scope(s))then
            g.nativeWarming=warming==true
            g.workSteps=0;g.arrayQueries=0;g.startedScan=false;g.workDeadline=started+M.WORK_SECONDS
            g.nativeAuditEventPolicy=status.eventDrivenFields==true
            g.nativeAuditChecksThisUpdate=0;g.nativeAuditWorkQueued=nil;g.nativeAuditContinue=nil
            g.nativeAuditBurstAllowed=status.pendingRecords==0 and status.pendingAudits==0 and not status.logicalPhasePending
            for _=1,M.WORK_STEPS do
                if M.clock()-started>=M.WORK_SECONDS then break end
                if not g.workJob then
                    local continued=g.nativeAuditContinue and nativeAudit(g,s)
                    g.nativeAuditContinue=nil
                    if not continued and not selectWork(g,s)then break end
                end
                local job=g.workJob;local ok,progress,deferred=pcall(workStep,g,s,job);g.workSteps=g.workSteps+1
                if not ok then once(g,'native-discovery',tostring(progress));finishJob(g,job);break end
                if g.nativeStopping or s.vision~=g then break end
                if progress==false then
                    if deferred=='array quota'and g.workJob==job and s.vision==g and not g.nativeStopping then
                        -- Park only this pure discovery query. The same frame
                        -- may still queue a nearer initial job or observe a
                        -- known leaf within its existing step/time allowance.
                        -- The one array call is never repeated this update.
                        queueJob(g,job);g.workJob=nil
                    else break end
                end
            end
            if g.workJob and g.workJob.nearRepairCohort then finishJob(g,g.workJob)
            elseif g.workJob then queueJob(g,g.workJob);g.workJob=nil end
            g.nativeWarming=nil
        end
        nativePump(s,g,g.now)
        g.updateMs=(M.clock()-started)*1000;g.maxMs=math.max(g.maxMs or 0,g.updateMs)
        return -- dedicated selection NEVER reaches legacy paint/LUT/PP overrides
    end
    if not same(g.world,s.world) or not same(g.camera,read(s.camera,'CameraComponent')) then M.restore(s);return end
    local started=M.clock()
    if g.pending and g.lut and not g.lutFailed then
        local ok,err=pcall(function()
            local tex,state,pending=g.lut:texture(g.mode)
            if not tex then
                local result,detail=g.lut:update()
                if result==nil then error(detail)end
                tex,state,pending=g.lut:texture(g.mode)
            end
            -- A zero-weight engine reference roots partially drawn textures
            -- without touching the active camera's LUT or colour settings.
            local held=tex or pending
            if valid(held) and not same(held,g.lutPins[g.mode])then
                assert(pin(g,held),'palette retention failed')
                if g.lutPins[g.mode]then release(g,g.lutPins[g.mode])end
                g.lutPins[g.mode]=held
            end
            if tex and valid(tex)then commit(g,s,tex)
            elseif state~='pending' then error(state)end
        end)
        if not ok then
            if g.committing then
                M.restore(s)
                g.log('Vision: profile activation failed; camera and targets restored: '..tostring(err))
                return
            end
            g.lutFailed=true;g.pending=false
            once(g,'lutFailed-'..g.mode,tostring(err)..'; previous camera image retained')
        end
    end
    if g.activeSpec and g.activeSpec.thermal and (g.reflectedStencil or valid(g.material))then
        -- Discovery, complete original capture, slot writes and existing-mesh
        -- audits share this frame budget. No Lua-created execution state is
        -- used; a mode change cancels phase records before normal restoration.
        local entries=s.worldExperiments and s.worldExperiments.entries or {}
        local deadline=started+M.WORK_SECONDS
        g.workSteps=0;g.arrayQueries=0;g.startedScan=false
        local epoch=g.workEpoch
        for _=1,M.WORK_STEPS do
            if M.clock()>=deadline then break end
            if not g.workJob and not selectWork(g,s)then break end
            local job=g.workJob
            local ok,progress=pcall(workStep,g,s,job)
            g.workSteps=g.workSteps+1
            if s.vision~=g or g.workEpoch~=epoch then return end
            if not ok then
                once(g,'work-failure','target phase failed: '..tostring(progress))
                if job.kind=='mesh'then rejectMesh(g,job,progress)
                elseif job.record then beginRestore(g,job.record,job.parent)else finishJob(g,job)end
                break
            end
            if progress==false then break end
        end
        -- Rotate continuations at every EngineTick boundary, including a
        -- paused material transaction. Busy leases prevent duplicate audits;
        -- all baselines remain pinned until normal completion/cancellation.
        if g.workJob then queueJob(g,g.workJob);g.workJob=nil end
        if (now or 0)>=(g.nextReport or 0)then
            g.nextReport=(now or 0)+5
            local st=g.stats
            g.log(string.format('Vision coverage: mode=%d cache=%d candidatesTotal=%d scansTotal=%d actors=%d meshes=%d slotsVerifiedTotal=%d rejectedTotal=%d reappliedTotal=%d localMIDsTotal=%d/%d attachmentsTotal=%d lateSlotsTotal=%d nullSlotsTotal=%d overlaysTotal=%d workSteps=%d/%d primaryQueue=%d backgroundQueue=%d cleanupQueue=%d pendingScans=%d',
                g.activeMode,#entries,st.candidates,st.scans,g.actorCount,#g.meshOrder,st.slots,st.rejected,st.reapplied,st.localMIDs,g.targetMIDCount,st.attachments,st.lateSlots,st.nullSlots,st.overlays,g.workSteps,M.WORK_STEPS,
                #(g.primaryWork or {}),#(g.backgroundWork or {}),#(g.cleanupWork or {}),g.pendingScans or 0))
        end
    end
    g.updateMs=(M.clock()-started)*1000;g.maxMs=math.max(g.maxMs or 0,g.updateMs)
end
return M
