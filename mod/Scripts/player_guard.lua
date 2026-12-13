-- Preserve pre-flight exposure; suppress player sleep sources and Geiger audio
-- during FPV without removing timed effects or changing world anomaly actors.
local M={}
local here=debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])')
local contextIdentity=here and dofile(here..'owner_context.lua').identity
local hookObservers,hookOwner={},nil
local hookPaths={
    '/Script/Stalker2.Obj:SetCurrentSleepinessPoints',
    '/Script/Stalker2.Obj:SetCurrentPoppyFieldSleepiness',
    '/Script/Stalker2.Obj:ForceSetRadiation',
    '/Script/Stalker2.Obj:SetCurrentEnvironmentRadiationValue',
}
M.nativeGeiger=here and dofile(here..'native_geiger.lua')
M.nativeDamage=here and dofile(here..'native_bridge.lua')
local damagePath='/Script/Stalker2.Obj:ReceiveDamage'
-- Explicit getter/setter pairs confirmed in the live reflected API inventory.
-- These are scalar state values, not the full timed-effect registry.
local states={
    {'GetCurrentPsyPoints','SetCurrentPsyPoints'},
    {'GetBleeding','ForceSetBleeding'},
    {'GetCurrentHungerPoints','ForceSetCurrentHungerPoints'},
    {'GetCurrentThirstPoints','SetCurrentThirstPoints'},
    {'GetCurrentSleepinessPoints','SetCurrentSleepinessPoints',0},
    {'GetCurrentPoppyFieldSleepiness','SetCurrentPoppyFieldSleepiness',0},
}
local function get(o,name)
    return pcall(function() return o[name](o) end)
end
local function set(o,name,value)
    return pcall(function() return o[name](o,value) end)
end
local function field(o,name)
    local ok,value=pcall(function() return o[name] end)
    if ok then return value,true end
    return nil,false
end
local function valid(o)
    if not o then return false end
    local ok,value=pcall(function() return o:IsValid() end)
    return ok and value
end
local function restoreAudio(state)
    if valid(state.object) then set(state.object,'SetVolumeMultiplier',state.volume) end
end
local function restoreGeiger(state)
    if state.native then
        if state.nativeReady and type(state.native.poll)=='function' then
            pcall(state.native.poll,state.native)
            print('[ZoneFPV] Player Geiger native updates blocked: '..tostring(state.native.blocked or 0)..'; active loops stopped: '..tostring(state.native.stopped or 0)..'\n')
        end
        state.native:disarm()
    end
    local counter=state.object
    if valid(counter) then
        if state.percent~=nil then set(counter,'SetRadiationPercent',state.percent) end
        if state.tick~=nil then set(counter,'SetComponentTickEnabled',state.tick) end
    end
    if state.wwisePaused and valid(state.wwiseEvent) and valid(state.pawn) then
        -- Match only the single actor/event Pause owned by this guard. Resume
        -- preserves the existing loop; Stop/Play would restart it on exit.
        pcall(function()state.wwiseEvent:ExecuteAction(2,state.pawn,0,0,4)end)
        state.wwisePaused=false
    end
end
local function pauseGeiger(state,pawn)
    if state.wwisePaused or (state.wwiseAttempts or 0)>=3 or state.tick==nil or not valid(pawn) then return end
    local event=field(state.object,'SFXStartEvent')
    if not valid(event) and type(StaticFindObject)=='function' and (state.wwiseLookups or 0)<2 then
        -- Exact owned event from CoreVariables.GeigerSFXStart. No world audio,
        -- all-actor StopActor, ambient sound classes or global mix are touched.
        local ok,value=pcall(StaticFindObject,'/Game/_STALKER2/Audio/WwiseAudio/Events/Radiation/SFX_GeigerCounter_Play.SFX_GeigerCounter_Play')
        state.wwiseLookups=(state.wwiseLookups or 0)+1
        if ok then event=value end
    end
    if not valid(event) then return end
    state.wwiseAttempts=(state.wwiseAttempts or 0)+1
    local ok,result=pcall(function()return event:ExecuteAction(1,pawn,0,0,4)end)
    -- SDK AkActionOnEventType Pause=1/Resume=2, Curve Linear=4, EAkResult
    -- Success=1. PlayingID=0 selects this event's instances on this actor.
    if ok and result==1 then
        state.wwiseEvent=event;state.pawn=pawn;state.wwisePaused=true
        state.eventID=contextIdentity(event)
        print('[ZoneFPV] Player Geiger Wwise loop paused for FPV; component tick held off.\n')
    elseif not state.wwiseFailureReported then
        state.wwiseFailureReported=true
        print('[ZoneFPV] Player Geiger event pause unavailable: '..tostring(result)..'\n')
    end
end
local function gateGeiger(state,pawn)
    if state.nativeAttempted or not M.nativeGeiger then return end
    state.nativeAttempted=true;state.native=M.nativeGeiger.new(here..'../')
    local ok,result,why=pcall(state.native.arm,state.native,state.object,pawn)
    state.nativeReady=ok and result==true
    state.nextNativePoll=os.clock()+1
    print('[ZoneFPV] Player Geiger native update gate: '..(state.nativeReady and 'armed for owned component' or tostring(ok and why or result))..'\n')
end
local function replace(entries,id,object,restore)
    for oldId,state in pairs(entries) do
        if oldId~=id or (state.object~=object and not valid(state.object)) then restore(state);entries[oldId]=nil end
    end
end
local function correct(o,getter,setter,wanted)
    local ok,current=get(o,getter)
    if not ok or current~=wanted then set(o,setter,wanted) end
end
local function same(a,b)
    if a==b then return true end
    local ok,value=pcall(function() return a:GetAddress()==b:GetAddress() end)
    return ok and value
end
local function stopHooks(g)
    g.active=false
    if hookOwner==g then hookOwner=nil end
    g.hooks={}
end
local function registerObserver(path)
    if hookObservers[path]~=nil then return hookObservers[path]end
    if type(RegisterHook)~='function'then return end
    -- The process callback owns no pawn/context. Record the attempt before
    -- registration, including uncertain failures; never stack another hook.
    local observer={path=path};hookObservers[path]=observer
    local ok,why=pcall(function()
        local pre,post=RegisterHook(path,function(context,value,damageType,armorDamage,_,bleeding,bleedingChance)
            local g=hookOwner
            if not g or not g.active or not g.hookSetters[path]or not g.pawnID or not g.worldID then return end
            local accepted=pcall(function()
                -- Inspect the fresh callback argument only. A previous pawn,
                -- world or address reuse can never inherit this scalar lease.
                local owner=context:get()
                if contextIdentity(owner)~=g.pawnID then return end
                local worldOK,currentWorld=get(owner,'GetWorld')
                if not worldOK or contextIdentity(currentWorld)~=g.worldID then return end
                if hookOwner~=g or not g.active then return end
                if g.effects and (path==hookPaths[3]or path==hookPaths[4])then return end
                if path==hookPaths[4]and g.sampleField then return end
                if path==damagePath then
                    if not g.radiationDamageType or damageType:get()~=g.radiationDamageType then return end
                    local amount=value:get()
                    if type(amount)=='number'and amount>0 and amount<math.huge then g.pendingDose=(g.pendingDose or 0)+amount end
                    value:set(0);armorDamage:set(0);bleeding:set(0);bleedingChance:set(0)
                else value:set(0)end
            end)
            if not accepted then g.hookCallbackFailure=true end
        end)
        assert(type(pre)=='number'and type(post)=='number','player state hook IDs unavailable')
        observer.pre,observer.post=pre,post
    end)
    observer.ready=ok
    if not ok then
        print('[ZoneFPV] Player state setter observer unavailable: '..path..' / '..tostring(why)..'\n')
    end
    return observer
end
local function radiationEnum(enum)
    local value
    local ok=pcall(function()
        local object=StaticFindObject('/Script/Stalker2.'..enum)
        assert(valid(object))
        object:ForEachName(function(name,n)
            if name:ToString()==enum..'::Radiation' and type(n)=='number' and n>0 and n%1==0 and n<=255 then value=n end
        end)
    end)
    if ok then return value end
end
local function startRadiationFallback(g)
    g.radiationDamageType=radiationEnum('EDamageType')
    if g.radiationDamageType then
        local observer=registerObserver(damagePath)
        if observer and observer.ready then g.hookSetters[damagePath]=true end
    end
end
local function startRadiation(g)
    if not g.pawnID or not g.worldID then return end
    local source=radiationEnum('EDamageSource')
    if M.nativeDamage and source then
        local ok,armed,detail=pcall(function()
            local client=M.nativeDamage.new(here..'../',nil,source)
            g.nativeRadiation=client
            return client:arm(g.pawn)
        end)
        if ok and armed then
            print('[ZoneFPV] Player radiation damage native guard armed for owned pawn.\n')
            return
        end
        if g.nativeRadiation then pcall(g.nativeRadiation.disarm,g.nativeRadiation);g.nativeRadiation=nil end
        print('[ZoneFPV] Player radiation damage native guard unavailable: '..tostring(ok and detail or armed)..'\n')
    end
    startRadiationFallback(g)
end
local function tickRadiation(g,poll,stopping)
    local client=g.nativeRadiation
    if not client then return end
    local delta,err=client:update(0,poll)
    if err then
        client:disarm();g.nativeRadiation=nil
        if not stopping then
            print('[ZoneFPV] Player radiation damage native guard stopped: '..tostring(err)..'\n')
            startRadiationFallback(g)
        end
    elseif delta and delta.incoming>0 then
        if delta.amount and delta.amount>0 then g.pendingDose=(g.pendingDose or 0)+delta.amount end
        g.radiationBlocked=(g.radiationBlocked or 0)+delta.incoming
    end
end
local function stopRadiation(g,report)
    if not g.nativeRadiation then return end
    if report then pcall(tickRadiation,g,true,true)end
    if g.nativeRadiation then pcall(g.nativeRadiation.disarm,g.nativeRadiation);g.nativeRadiation=nil end
    if report and g.radiationBlocked then
        print('[ZoneFPV] Player radiation damage ticks blocked: '..g.radiationBlocked..'\n')
    end
end
function M.prepareHooks()
    -- At most one inert observer per existing idle game-thread Tick. This
    -- never reads a pawn, suppresses a value, waits for readiness or opens a
    -- native thermal scope. startHooks finishes any remainder on explicit entry.
    for _,path in ipairs(hookPaths)do
        if hookObservers[path]==nil then registerObserver(path);return end
    end
end
local function startHooks(g)
    g.hooks={};g.hookSetters={};g.active=true;hookOwner=g
    if not g.pawnID or not g.worldID then return end
    local hookStates={}
    for _,state in ipairs(g.states)do hookStates[#hookStates+1]=state end
    if g.radiation~=nil then hookStates[#hookStates+1]={setter='ForceSetRadiation',wanted=0} end
    if g.environment~=nil then hookStates[#hookStates+1]={setter='SetCurrentEnvironmentRadiationValue',wanted=0} end
    for _,state in ipairs(hookStates) do
        if state.wanted==0 then
            local path='/Script/Stalker2.Obj:'..state.setter;g.hookSetters[path]=true
            -- Captured signature: one FloatProperty argument. A native pre-hook
            -- prevents a reflected setter from briefly enabling eyelid effects
            -- between updates. Native C++ paths can bypass this UFunction thunk;
            -- suppress() independently corrects their scalar values each frame.
            local observer=registerObserver(path)
            if observer and observer.ready then g.hooks[#g.hooks+1]=observer end
        end
    end
end
-- Consume each intercepted hit once. In an ambient field, apply continuous
-- exposure only while there is no native damage tick for that frame.
function M.radiationDamage(s,opts,dt)
    local g=s.playerGuard
    if not g then return 0 end
    local hit=g.pendingDose or 0
    g.pendingDose=nil
    if not opts.droneHP or not opts.radiationDamage then return 0 end
    if hit>0 then return hit end
    local ok,level=get(g.pawn,'GetCurrentEnvironmentRadiationValue')
    if ok and type(level)=='number'and level>0 and level<math.huge then
        return math.min(level,20)*math.min(.1,math.max(0,dt or 0))
    end
    return 0
end
local function syncEffects(s,g)
    local opts=s.experimentOptions or {}
    g.sampleField=opts.radiationDamage and opts.droneHP
    local enabled=opts.radiationEffects==true
    if enabled==g.effects then return end
    g.effects=enabled
    if enabled then
        for _,state in pairs(g.audio)do restoreAudio(state)end
        for _,state in pairs(g.geiger)do restoreGeiger(state)end
        g.audio={};g.geiger={}
        if g.radiation~=nil then set(g.pawn,'ForceSetRadiation',g.radiation)end
        if not g.sampleField and g.environment~=nil then set(g.pawn,'SetCurrentEnvironmentRadiationValue',g.environment)end
    end
end
-- Cheap game-frame path. The slower update retains audio/Geiger housekeeping.
function M.suppress(s)
    local g=s.playerGuard
    if not g or not same(g.pawn,s.pawn) then return end
    syncEffects(s,g)
    tickRadiation(g,false)
    if not g.effects and g.radiation~=nil then correct(g.pawn,'GetRadiation','ForceSetRadiation',0) end
    if not g.effects and not g.sampleField and g.environment~=nil then correct(g.pawn,'GetCurrentEnvironmentRadiationValue','SetCurrentEnvironmentRadiationValue',0) end
    for _,state in pairs(g.geiger)do
        if state.nativeReady and state.native:tick()==false then state.nativeReady=false end
    end
    for _,state in ipairs(g.states) do
        if state.wanted==0 or state.getter=='GetBleeding' and s.combat and s.combat.reactionReady then
            correct(g.pawn,state.getter,state.setter,0)
        end
    end
end
function M.update(s)
    local p=s.pawn
    local g=s.playerGuard
    if g and not same(g.pawn,p) then M.restore(s);g=nil end
    if not g then
        g={pawn=p,audio={},geiger={},states={},
            pawnID=s.ownerContext and s.ownerContext.pawnID or contextIdentity(p),
            worldID=s.ownerContext and s.ownerContext.worldID or contextIdentity(s.world)};s.playerGuard=g
        for _,pair in ipairs(states) do
            local ok,value=get(p,pair[1])
            if ok and type(value)=='number' and value==value and math.abs(value)<math.huge then
                g.states[#g.states+1]={getter=pair[1],setter=pair[2],value=value,wanted=pair[3]}
            end
        end
        local ok,value=get(p,'GetRadiation');if ok and type(value)=='number' then g.radiation=value end
        ok,value=get(p,'GetCurrentEnvironmentRadiationValue');if ok and type(value)=='number' then g.environment=value end
        ok,value=get(p,'AreFootstepsEnabled');if ok and type(value)=='boolean' then g.footsteps=value end
        startHooks(g)
        startRadiation(g)
    end
    syncEffects(s,g)
    tickRadiation(g,true)
    if not g.effects and g.radiation~=nil then correct(p,'GetRadiation','ForceSetRadiation',0) end
    if not g.effects and not g.sampleField and g.environment~=nil then correct(p,'GetCurrentEnvironmentRadiationValue','SetCurrentEnvironmentRadiationValue',0) end
    if g.footsteps~=nil then correct(p,'AreFootstepsEnabled','SetFootstepsEnabled',false) end
    for _,state in ipairs(g.states) do
        local wanted=state.wanted~=nil and state.wanted or state.value
        if state.getter=='GetBleeding' and s.combat and s.combat.reactionReady then wanted=0 end
        correct(p,state.getter,state.setter,wanted)
    end
    if g.effects then return end
    local audio,audioKnown=field(p,'AudioGeiger')
    local audioId=valid(audio) and audio:GetAddress() or nil
    if audioKnown then replace(g.audio,audioId,audio,restoreAudio) end
    if audioId then
        local id=audioId
        if g.audio[id]==nil then
            local volume=field(audio,'VolumeMultiplier')
            if type(volume)=='number' then
                local _,owner=get(audio,'GetOwner')
                g.audio[id]={object=audio,volume=volume,identity=contextIdentity(audio),ownerID=contextIdentity(owner)}
            end
        end
        if g.audio[id]~=nil and field(audio,'VolumeMultiplier')~=0 then set(audio,'SetVolumeMultiplier',0) end
    end
    local counter,counterKnown=field(p,'GeigerCounterComponent')
    local counterId=valid(counter) and counter:GetAddress() or nil
    if counterKnown then replace(g.geiger,counterId,counter,restoreGeiger) end
    if counterId then
        local id=counterId
        if not g.geiger[id] then
            local _,owner=get(counter,'GetOwner')
            local state={object=counter,identity=contextIdentity(counter),ownerID=contextIdentity(owner)};g.geiger[id]=state
            local ok,value=get(counter,'GetRadiationPercent');if ok then state.percent=value end
            ok,value=get(counter,'IsComponentTickEnabled');if ok then state.tick=value end
        end
        local state=g.geiger[id]
        if state.percent~=nil then correct(counter,'GetRadiationPercent','SetRadiationPercent',0) end
        if state.tick~=nil then correct(counter,'IsComponentTickEnabled','SetComponentTickEnabled',false) end
        gateGeiger(state,p)
        if state.nativeReady and type(state.native.poll)=='function' and os.clock()>=state.nextNativePoll then
            state.nextNativePoll=os.clock()+1
            local ok,ready,why=pcall(state.native.poll,state.native)
            if not ok or ready~=true then
                state.nativeReady=false;state.native:disarm()
                print('[ZoneFPV] Player Geiger native guard stopped: '..tostring(ok and why or ready)..'; scoped event fallback.\n')
            end
        end
        if not state.nativeReady then pauseGeiger(state,p) end
    end
end
function M.restore(s)
    local g=s.playerGuard;if not g then return end
    -- Deactivate callbacks before restoring nonzero pre-flight sleep values.
    stopHooks(g)
    stopRadiation(g,true)
    -- Called after the pawn returns home; each operation is independent.
    local p=g.pawn
    if g.radiation~=nil then set(p,'ForceSetRadiation',g.radiation) end
    if g.environment~=nil then set(p,'SetCurrentEnvironmentRadiationValue',g.environment) end
    if g.footsteps~=nil then set(p,'SetFootstepsEnabled',g.footsteps) end
    for _,state in ipairs(g.states) do set(p,state.setter,state.value) end
    for _,state in pairs(g.audio) do restoreAudio(state) end
    for _,state in pairs(g.geiger) do restoreGeiger(state) end
    s.playerGuard=nil
end
function M.abandon(s)
    local g=s and s.playerGuard;if not g then return end
    -- Deactivate callbacks and native value gates without inspecting a saved
    -- UObject. The disarm export only clears its atomic/locked scalar target.
    stopHooks(g)
    stopRadiation(g,false)
    local lease={pawnID=g.pawnID,worldID=g.worldID,radiation=g.radiation,
        environment=g.environment,footsteps=g.footsteps,states={},audio={},geiger={}}
    for _,state in ipairs(g.states)do
        lease.states[#lease.states+1]={setter=state.setter,value=state.value}
    end
    for _,state in pairs(g.audio)do
        if state.identity and state.ownerID==g.pawnID then
            lease.audio[#lease.audio+1]={identity=state.identity,ownerID=state.ownerID,volume=state.volume}
        end
    end
    for _,state in pairs(g.geiger)do
        if state.native then pcall(state.native.disarm,state.native)end
        if state.identity and state.ownerID==g.pawnID then
            lease.geiger[#lease.geiger+1]={identity=state.identity,ownerID=state.ownerID,
                percent=state.percent,tick=state.tick,wwisePaused=state.wwisePaused,eventID=state.eventID}
        end
    end
    g.pawn=nil;g.audio={};g.geiger={};g.states={};s.playerGuard=nil
    if lease.pawnID and lease.worldID then return lease end
end
function M.restoreFresh(lease,current)
    if not lease or lease.consumed or not current then return false end
    if lease.pawnID~=current.pawnID or lease.worldID~=current.worldID then
        lease.consumed=true;return false
    end
    local pawn=current.pawn
    if contextIdentity(pawn)~=lease.pawnID or contextIdentity(current.world)~=lease.worldID then return false end
    if lease.radiation~=nil then set(pawn,'ForceSetRadiation',lease.radiation)end
    if lease.environment~=nil then set(pawn,'SetCurrentEnvironmentRadiationValue',lease.environment)end
    if lease.footsteps~=nil then set(pawn,'SetFootstepsEnabled',lease.footsteps)end
    for _,state in ipairs(lease.states)do set(pawn,state.setter,state.value)end
    -- Recover only fresh components still held in this exact pawn's native
    -- fields. Reused addresses or equipment transferred to another owner do
    -- not inherit restoration authority from the abandoned component handle.
    local function currentComponent(fieldName,row)
        local object=field(pawn,fieldName)
        if contextIdentity(object)~=row.identity then return end
        local _,owner=get(object,'GetOwner')
        if row.ownerID==lease.pawnID and contextIdentity(owner)==lease.pawnID then return object end
    end
    for _,row in ipairs(lease.audio)do
        local object=currentComponent('AudioGeiger',row)
        if object then set(object,'SetVolumeMultiplier',row.volume)end
    end
    for _,row in ipairs(lease.geiger)do
        local object=currentComponent('GeigerCounterComponent',row)
        if object then
            if row.percent~=nil then set(object,'SetRadiationPercent',row.percent)end
            if row.tick~=nil then set(object,'SetComponentTickEnabled',row.tick)end
            if row.wwisePaused and row.eventID then
                local event=field(object,'SFXStartEvent')
                if not valid(event)and type(StaticFindObject)=='function'then
                    local ok,value=pcall(StaticFindObject,'/Game/_STALKER2/Audio/WwiseAudio/Events/Radiation/SFX_GeigerCounter_Play.SFX_GeigerCounter_Play')
                    if ok then event=value end
                end
                if contextIdentity(event)==row.eventID then
                    pcall(function()event:ExecuteAction(2,pawn,0,0,4)end)
                end
            end
        end
    end
    lease.consumed=true
    return true
end
return M
