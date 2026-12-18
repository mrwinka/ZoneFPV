local here=debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])')
assert(here,'ZoneFPV requires an on-disk script path')
local root=here..'../'
local flight=dofile(here..'flight.lua')
local input=dofile(here..'input.lua')
local inputReader=dofile(here..'input_reader.lua')
local focusGuard=dofile(here..'focus_guard.lua')
local focusState={}
local inputStall=dofile(here..'input_stall_guard.lua').new()
local publishAudio=dofile(here..'audio.lua').new(root)
local cfg=dofile(here..'config.lua')
local batteryModel=dofile(here..'battery.lua')
local batteryStorage=dofile(here..'battery_settings.lua')
local batterySettings=batteryStorage.load(root)
local radioLink=dofile(here..'radio_link.lua')
local radioSettings=radioLink.load(root)
local wind=dofile(here..'wind.lua')
local aircraftPhysics=dofile(here..'aircraft_physics.lua')
local experimentsSettings=dofile(here..'experiments_settings.lua')
local experiments=experimentsSettings.load(root)
local artifactSettings=dofile(here..'artifact_settings.lua')
experiments.collectRange=artifactSettings.load(root)
local anomalyDamageSettings=dofile(here..'anomaly_damage_settings.lua')
experiments.anomalyDamageMultiplier=anomalyDamageSettings.load(root)
local visionSettings=dofile(here..'vision_settings.lua')
local visionMode=visionSettings.load(root)
local actionModeSettings=dofile(here..'action_modes.lua')
local actionModes=actionModeSettings.load(root)
local vision=dofile(here..'vision.lua')
local session,pilot
local heldActions=dofile(here..'held_actions.lua').new()
local pilotHoldPending=false
local function holdMode(name,index)return actionModes[name]==1 and pilot and pilot.keys[index]~=0 end
local function activeVisionMode(s)
    if s and s.visionEnabled==false or not s and holdMode('vision',8)then return 0 end
    return visionMode
end
local observationOptions
local function refreshObservationOptions()
    observationOptions={}
    for key,value in pairs(experiments)do observationOptions[key]=value end
    observationOptions.visionTargets=vision.needsTargets(activeVisionMode(session))
end
refreshObservationOptions()
local impactSettings=dofile(here..'impact_settings.lua')
local impactMultiplier=impactSettings.load(root)
local radioObstacles=dofile(here..'radio_obstacles.lua')
local droneCombat=dofile(here..'drone_combat.lua')
local worldExperiments=dofile(here..'world_experiments.lua')
local experimentalWorld
local publishScan,abandonScan,prewarmScan
local binoculars=dofile(here..'binoculars.lua')
local telemetry=dofile(here..'telemetry.lua')
local publishTelemetry=telemetry.new(root,flight,cfg)
local visualGuard=dofile(here..'visual_guard.lua')
local environmentGuard=dofile(here..'environment_guard.lua')
local playerVisibility=dofile(here..'player_visibility.lua')
local playerDouble=dofile(here..'player_double.lua')
local fpvParticles=dofile(here..'fpv_particles.lua')
fpvParticles.worldLeaves=dofile(here..'leaf_world_visibility.lua')
local playerGuard=dofile(here..'player_guard.lua')
local aiGuard=dofile(here..'ai_guard.lua')
local playerUI=dofile(here..'player_ui.lua')
local regionalFog=dofile(here..'regional_fog.lua')
local worldOptions=dofile(here..'world_options.lua')
local options=worldOptions.load(root)
local anomalyNoise=dofile(here..'anomaly_noise.lua')
local anomalyStyle=anomalyNoise.load(root)
local teleportGuard=dofile(here..'teleport_guard.lua')
local worldDistance=dofile(here..'world_distance.lua')
local aerialLandscape=dofile(here..'aerial_landscape.lua')
local distanceSelection=worldDistance.load(root)
local worldFreeze=dofile(here..'world_freeze.lua')
local droneCollision=dofile(here..'drone_collision.lua')
local npcAnchor=dofile(here..'npc_anchor.lua')
local godMode=dofile(here..'god_mode.lua')
local godState={}
local analog=dofile(here..'analog.lua')
local droneFlashlight=dofile(here..'drone_flashlight.lua')
local featureSettings=dofile(here..'feature_settings.lua')
local features=featureSettings.load(root)
local weaponSettings=dofile(here..'weapon_settings.lua')
local armament=weaponSettings.load(root)
local droneWeapons=dofile(here..'drone_weapons.lua')
cfg.analog_enabled=analog.load(root)
cfg.analog_style=analog.load_style(root)
cfg.analog_enabled=cfg.analog_style>0
local pilotSettings=dofile(here..'pilot_settings.lua')
pilot=pilotSettings.load(root)
refreshObservationOptions()
cfg.flight_mode=pilot.mode
local flightSettings=dofile(here..'flight_settings.lua')
flightSettings.load(root,cfg)
flightSettings.loadAircraft(root,cfg,batterySettings)
flight.validate(cfg)
local helpers=require('UEHelpers')
local localController=dofile(here..'local_controller.lua').new(helpers.GetPlayerController)
local ownerContext=dofile(here..'owner_context.lua')
local ownerEpoch=ownerContext.new()
local calibration,calibrationDevice
local function loadCalibration()
    calibration=nil
    local path=root..(calibrationDevice and ('calibration-'..calibrationDevice..'.lua') or 'calibration.lua')
    local file=io.open(path,'r')
    if not file then
        calibration=nil
        if calibrationDevice and calibrationDevice>=100 and calibrationDevice<=103 then
            calibration={};for i,name in ipairs({'roll','pitch','throttle','yaw'}) do calibration[name]={axis=i,min=0,max=65535,center=32768,invert=false} end
            return true
        end
        return false
    end
    file:close()
    local ok,value=pcall(dofile,path)
    if not ok or type(value)~='table' then return false end
    local used={}
    for _,name in ipairs({'roll','pitch','yaw','throttle'}) do
        local a=value[name]
        if type(a)~='table' then return false end
        for _,key in ipairs({'axis','min','max','center'}) do
            local v=a[key];if type(v)~='number' or v~=v or v==math.huge or v==-math.huge then return false end
        end
        if a.axis%1~=0 or a.axis<1 or a.axis>8 or used[a.axis] or type(a.invert)~='boolean' or
            a.min<0 or a.max>65535 or a.max-a.min<1000 or a.center<=a.min or a.center>=a.max then return false end
        used[a.axis]=true
    end
    calibration=value;return true
end
loadCalibration()
local function valid(o)
    local ok,value=pcall(function() return o and o:IsValid() end)
    return ok and value
end
local function same(a,b)
    if not valid(a) or not valid(b) then return false end
    local ok,value=pcall(function() return a:GetAddress()==b:GetAddress() end)
    return ok and value
end
-- The installed UE4SS retains every supplied non-const OutParm table even
-- when bSweep=false. Reuse only this unused result, never the camera inputs.
-- A native callback can reenter; each active depth owns a separate buffer.
local cameraMoveNoSweep=(function()
    local depth,outputs=0,{}
    local function clear(out)for key in next,out do rawset(out,key,nil)end end
    return function(actor,position,rotation)
        depth=depth+1
        local out=outputs[depth]
        if not out then out={};outputs[depth]=out end
        clear(out)
        local result=table.pack(pcall(function()
            return actor:K2_SetActorLocationAndRotation(position,rotation,false,out,true)
        end))
        clear(out);depth=depth-1
        if not result[1]then error(result[2],0)end
        return table.unpack(result,2,result.n)
    end
end)()
local function log(s) print('[ZoneFPV] '..s..'\n') end
-- Arm independently of FPV. The game-thread check also handles managers whose
-- normal Init ran before this Lua mod finished loading.
local achievementsReady,achievementsRecovery=dofile(here..'achievements.lua').start(root,log)
local resourcePolicy=dofile(here..'resource_guard.lua')
local resourceGuard=resourcePolicy.new(root,log)
local function canPrewarmScannerIcon(context)
    local sample=resourceGuard.sample
    local epoch=ownerEpoch.current
    local function admitted()
        local now=os.clock()
        return session==nil and resourceGuard.sample==sample and ownerEpoch.current==epoch
            and ownerContext.same(epoch,context)and sample and sample.known==true
            and type(sample.observed)=='number'and now>=sample.observed and now-sample.observed<=1
            -- One fixed 224-KiB faction atlas, retained across flights. This is
            -- essential UI preparation, not an optional cooked-package load.
            and type(resourceGuard.level)=='number'and resourceGuard.level<2
            and type(sample.ram)=='number'and sample.ram>0
            and type(sample.commit)=='number'and sample.commit>=1536
            and type(sample.maximum)=='number'and sample.maximum-resourcePolicy.claimed(sample)>=32768
    end
    if not admitted()then return false end
    -- A native backlink check can reenter Lua. Recheck the same budget and
    -- epoch afterwards, before allowing the one bounded texture allocation.
    local current=localController:get(os.clock())
    return ownerContext.matchesCurrent(context,current)and admitted()or false
end
publishScan,abandonScan,prewarmScan=dofile(here..'scan_overlay.lua').new(root,flight,cfg,log,canPrewarmScannerIcon)
local pc,gameplay,system,cameraClass
local exit,abandonContext,pdaSettings
local selectedWeather
local selectedHour
local legacyActions={}
local function controlAvailable(s)
    return not(s and s.radio and(s.radio.lost or s.radio.controlLost))
end
local function setCameraDown(value)
    if not session then return false,'fpv_required' end
    if not features.cameraDownEnabled and value~='0'then return false,'feature_disabled'end
    session.cameraDown=value=='toggle' and not session.cameraDown or value=='1'
    session.cameraDirty=true
    return true
end
local function setFeature(key,enabled)
    local saved,value,reason=featureSettings.save(root,features,key,enabled)
    if not saved then return false,reason end
    features=value
    if session and not enabled then
        if key=='cameraDownEnabled'then setCameraDown('0')
        elseif session.flashlightEnabled then droneFlashlight.set(session,false,gameplay,log)end
    end
    return true
end
local function setVisionEnabled(value)
    if not session then return false,'fpv_required' end
    session.visionEnabled=value=='toggle' and session.visionEnabled==false or value=='1'
    session.cameraDirty=true
    refreshObservationOptions()
    return true
end
local function releaseHeldActions()
    if not session then return end
    if holdMode('cameraDown',6)then setCameraDown('0')end
    if holdMode('vision',8)then setVisionEnabled('0')end
    if holdMode('flashlight',5)and session.flashlightEnabled then droneFlashlight.set(session,false,gameplay,log)end
end
local function updateHeldActions(held)
    if not session then return end
    if holdMode('cameraDown',6)then
        local enabled=features.cameraDownEnabled and held.cameraDown
        if session.cameraDown~=enabled then setCameraDown(enabled and '1' or '0')end
    end
    if holdMode('vision',8)then
        if session.visionEnabled~=held.vision then setVisionEnabled(held.vision and '1' or '0')end
    end
    if holdMode('flashlight',5)then
        local enabled=features.flashlightEnabled and held.flashlight
        if (session.flashlightEnabled==true)~=enabled then droneFlashlight.set(session,enabled,gameplay,log)end
    end
end
local function dropGrenade()
    if not session or not session.flight then return false,'fpv_required' end
    if not controlAvailable(session)then return false,'signal_lost' end
    local ok,reason=droneWeapons.drop(session,gameplay,log)
    if not ok then
        local now=os.clock()
        if now>=(session.nextDropFailureLog or 0)then
            session.nextDropFailureLog=now+2
            log('Grenade drop rejected: '..tostring(reason))
        end
    end
    return ok,reason
end
local function combatOptions(s)
    local value={}
    for key,option in pairs(experiments)do value[key]=option end
    -- The alternate camera leaves the real player at the entry point.
    value.carrier=not options.alternate
    return value
end
local function executeCommand(command)
    -- Helper notifications read the latest committed file. Replaying queued
    -- snapshots here could overwrite a newer change made inside the PDA.
    if command=='FPVBindingsReload' then
        local file=io.open(root..'bindings.txt','r');if not file then return false end
        local text=file:read(129);file:close()
        local keys=pilotSettings.parse(text);if not keys then return false end
        local changed=false;for i=1,8 do if pilot.keys[i]~=keys[i]then changed=true end end
        if not changed then return true end
        releaseHeldActions();pilot.keys=keys;legacyActions={}
        if session and keys[8]==0 then setVisionEnabled('1')end
        refreshObservationOptions();return true
    end
    if command=='FPVActionModesReload' then
        local file=io.open(root..'action-modes.txt','r');if not file then return false end
        local text=file:read(81);file:close()
        local value=actionModeSettings.parse(text);if not value then return false end
        local changed=false;for _,name in ipairs(actionModeSettings.names)do if actionModes[name]~=value[name]then changed=true end end
        if not changed then return true end
        local visionChanged=actionModes.vision~=value.vision
        releaseHeldActions();actionModes=value
        if session and visionChanged then setVisionEnabled(holdMode('vision',8)and '0' or '1')end
        return true
    end
    local weaponValues=command:match('^FPVArmament (.+)$')
    if weaponValues then
        local saved,value=weaponSettings.save(root,weaponValues)
        if not saved then return false end
        local changed=false
        for _,key in ipairs({'mode','power','grenade','charges'})do
            if armament[key]~=value[key]then changed=true end
        end
        armament=value
        if session and session.weapons then session.weapons.impactSpeed=value.impactSpeed end
        if session and changed then exit('armament changed; re-enter FPV')end
        return true
    end
    local cameraDown=command:match('^FPVCameraDown ([01])$')
    if cameraDown then return setFeature('cameraDownEnabled',cameraDown=='1')end
    if command=='FPVCameraDown toggle'then return setCameraDown('toggle')end
    local actionName,actionMode=command:match('^FPVActionMode (%a+) ([01])$')
    if actionName then
        local saved,value=actionModeSettings.save(root,actionModes,actionName,tonumber(actionMode))
        if not saved then return false end
        releaseHeldActions();actionModes=value
        if session and actionName=='vision'then setVisionEnabled(holdMode('vision',8)and '0' or '1')end
        return true
    end
    if command=='FPVVisionEnabled toggle'then return setVisionEnabled('toggle')end
    local visionEnabled=command:match('^FPVVisionEnabled ([01])$')
    if visionEnabled then return setVisionEnabled(visionEnabled)end
    local collectRange=command:match('^FPVCollectRange (.+)$')
    if collectRange then
        local saved,value=artifactSettings.save(root,collectRange)
        if saved then experiments.collectRange=value;refreshObservationOptions()end
        return saved
    end
    local anomalyDamage=command:match('^FPVAnomalyDamageMultiplier (.+)$')
    if anomalyDamage then
        local saved,value=anomalyDamageSettings.save(root,anomalyDamage)
        if saved then experiments.anomalyDamageMultiplier=value;refreshObservationOptions()end
        return saved
    end
    local flashlight=command:match('^FPVFlashlight ([01])$')
    if flashlight then return setFeature('flashlightEnabled',flashlight=='1')end
    local signal=command:match('^FPVSignal (.+)$')
    if signal then return radioLink.save(root,radioSettings,signal) end
    local batteryValue=command:match('^FPVBattery (.+)$')
    if batteryValue then
        local before=string.format('%s/%d/%d',tostring(batterySettings.enabled),batterySettings.capacity,batterySettings.cells)
        local oldEnabled,oldCapacity,oldCells=batterySettings.enabled,batterySettings.capacity,batterySettings.cells
        if not batteryStorage.save(root,batterySettings,batteryValue)then return false end
        local synced,reason=flightSettings.syncAircraftBasics(cfg,batterySettings,root)
        if not synced then
            -- Keep the effective aircraft unchanged on a conflicting/newer
            -- complete profile. Do not blindly rewrite another writer's
            -- current preferences as part of this failed command.
            batterySettings.enabled,batterySettings.capacity,batterySettings.cells=oldEnabled,oldCapacity,oldCells
            return false,reason
        end
        local after=string.format('%s/%d/%d',tostring(batterySettings.enabled),batterySettings.capacity,batterySettings.cells)
        if session and before~=after then exit('battery changed; re-enter FPV')end
        return true
    end
    local impactValue=command:match('^FPVImpact (.+)$')
    if impactValue then
        local saved,value=impactSettings.save(root,impactValue)
        if saved then impactMultiplier=value end
        return saved
    end
    local experimentValues=command:match('^FPVExperiments (.+)$')
    if experimentValues then
        local oldReaction=experiments.reaction
        if not experimentsSettings.save(root,experiments,experimentValues) then return false end
        if session then droneCombat.configure(session,combatOptions(session))end
        refreshObservationOptions()
        if session and oldReaction~=experiments.reaction then exit('experimental reaction changed; re-enter FPV') end
        return true
    end
    if command=='FPVCollectArtifact' then
        if not session or not experimentalWorld then log('Enter FPV with the artifact detector enabled first.');return false,'fpv_required' end
        if not controlAvailable(session)then return false,'signal_lost'end
        local ok,message,code=experimentalWorld:collect(session,experiments)
        log('Artifact pickup: '..tostring(message));return ok,code
    end
    if command=='FPVBinoculars' then
        if session then log('Exit FPV before requesting binoculars.');return false end
        return binoculars.give(localController:get(os.clock()),helpers.GetKismetSystemLibrary(),log)
    end
    local distance=command:match('^FPVDistance ([0-6])$')
    if distance then
        distance=tonumber(distance)
        local ok,saved=pcall(worldDistance.save,root,distance)
        if not ok or not saved then log('FPV distance: unable to save selection');return false end
        if session and distance~=distanceSelection then
            -- Collapse rapid upward wheel/slider changes without delaying a reduction.
            local applied=session.distanceAppliedRequest or distanceSelection
            session.distanceAppliedRequest=math.min(applied,distance)
            session.distanceSettle=distance>applied and os.clock()+.35 or nil
            log('FPV distance: request '..distanceSelection..' -> '..distance)
        end
        distanceSelection=distance;return true
    end
    local mode=command:match('^FPVMode (%w+)$')
    if mode then
        if not pilotSettings.save(root,'pilot-mode',mode) then return false end
        cfg.flight_mode=mode;return true
    end
    local bindingValues=command:match('^FPVBindings (.+)$')
    if bindingValues then
        local keys=pilotSettings.parse(bindingValues)
        if not keys then return false end
        if not pilotSettings.save(root,'bindings',table.concat(keys,' ')) then return false end
        releaseHeldActions();pilot.keys=keys;legacyActions={}
        if session and keys[8]==0 then setVisionEnabled('1')end
        refreshObservationOptions();return true
    end
    local style=command:match('^FPVStyle ([0-4])$')
    if style then style=tonumber(style);if not analog.save_style(root,style) then return false end;cfg.analog_style=style;cfg.analog_enabled=style>0;return true end
    local sensor=command:match('^FPVVision (%d+)$')
    if sensor then
        local saved,value=visionSettings.save(root,sensor)
        if saved then
            visionMode=value
            if session then session.visionEnabled=not holdMode('vision',8)end
            refreshObservationOptions()
        end
        return saved
    end
    local anomaly=command:match('^FPVAnomalyStyle ([0-5])$')
    if anomaly then
        local saved,value=anomalyNoise.save(root,anomaly)
        if saved then anomalyStyle=value end
        return saved
    end
    if command=='FPVCalibrationReload'  then return loadCalibration() end
    if command=='FPVAircraftFitMotors'then
        -- Recheck at dispatch: a scalar save may queue after the PDA row was
        -- rendered. Never fit or retire the flight ahead of that save.
        if not pdaSettings or pdaSettings:snapshot().pending then return false,'settings_pending'end
        local choice,reason=flightSettings.fitAircraftMotors(root,cfg,batterySettings)
        if not choice then return false,reason end
        if choice.unchanged then return true end
        if session then
            exit('motor geometry changed; re-enter FPV')
            if session then return false,'fpv_cleanup_pending'end
        end
        local ok,why=flightSettings.applySavedAircraftChoice(choice,cfg,batterySettings)
        if ok then flight.validate(cfg)end
        return ok,why
    end
    if command=='FPVAircraftPresetCurrent'then
        local choice,reason=flightSettings.savedAircraftChoice(root,cfg,batterySettings)
        if not choice then return false,reason end
        if session then exit('aircraft profile changed; re-enter FPV')end
        local ok,why=flightSettings.applySavedAircraftChoice(choice,cfg,batterySettings)
        if ok then flight.validate(cfg)end
        return ok,why
    end
    local aircraftPreset=command:match('^FPVAircraftPreset (.*)$')
    if aircraftPreset then
        if not aircraftPreset:match('^[0-3]$')then return false,'invalid_preset'end
        if session then exit('aircraft profile changed; re-enter FPV')end
        local ok,reason=flightSettings.selectAircraftPreset(root,cfg,batterySettings,tonumber(aircraftPreset))
        if ok then flight.validate(cfg)end
        return ok,reason
    end
    if command=='FPVAircraftReload' then
        -- The validated profile replaces complete option tables. Retire the
        -- current aircraft first so no frame mixes old battery/body settings.
        if session then exit('aircraft profile changed; re-enter FPV')end
        local ok,reason=flightSettings.reloadAircraft(root,cfg,batterySettings)
        if ok then flight.validate(cfg)end
        return ok,reason
    end
    local option,value=command:match('^FPVOption (%a+) ([01])$')
    if option then
        local previous=options.noclip
        local saved=worldOptions.save(root,options,option,value=='1')
        if not saved then return false end
        if session and previous~=options.noclip then
            exit('noclip changed; re-enter FPV')
            return true,'noclip_reenter'
        end
        if option=='god'then return true,value=='1'and 'god_on'or 'god_off'end
        return saved
    end
    local analogValue=command:match('^FPVAnalog ([01])$')
    if analogValue then
        local enabled=analogValue=='1'
        local style=enabled and (cfg.analog_style>0 and cfg.analog_style or 1) or 0
        if not analog.save_style(root,style) then return false end
        cfg.analog_style=style;cfg.analog_enabled=enabled
        return true
    end
    local values=command:match('^FPVSettings (.+)$')
    if values then
        local speed,tilt=flightSettings.parse(values)
        local oldSpeed,oldTilt=cfg.speed_preset,cfg.camera_tilt
        if not speed or not flightSettings.save(root,cfg,speed,tilt)then return false end
        local synced,reason=flightSettings.syncAircraftBasics(cfg,batterySettings,root)
        if not synced then cfg.speed_preset,cfg.camera_tilt=oldSpeed,oldTilt;return false,reason end
        return true
    end
    local controller=localController:get(os.clock())
    if not valid(controller) or not valid(controller.Pawn) then return false end
    local library=helpers.GetKismetSystemLibrary()
    if not valid(library) then return false end
    library:ExecuteConsoleCommand(controller,command,controller)
    local weather=command:match('^XForceWeather (%w+)$')
    if weather then selectedWeather=weather end
    local hour=command:match('^XSetWeatherTime (%d+) ')
    if hour then selectedHour=tonumber(hour) end
    if weather or command:match('^XSetWeatherTime ') then environmentGuard.changed(session,os.clock()) end
    return true
end
local environment=dofile(here..'environment.lua').new(root,executeCommand,log)
-- Snapshot stale requests before the helper can publish fresh commands.
do
    local ok,detail=dofile(here..'bridge.lua').start(root)
    log(ok and 'Input bridge ready (automatic start).' or ('Input bridge auto-start failed: '..tostring(detail)))
end
local function vec(v) return {X=v.x*100,Y=v.y*100,Z=v.z*100} end
local function meters(v) return {x=v.X/100,y=v.Y/100,z=v.Z/100} end
local stage='idle'
local cameraUpdates,cameraTime,cameraGap=0,0,0
local request,resetRequested=false,false
local pendingEntry=false
local sensorFrame=0
local sampleFrameInput,inputFrameCounts=inputReader.frame(function()return inputReader.read(root..'input.txt')end,input.parse)
local idleInputToken,nextIdleInputRead
local function readFrameInput(frame)
    -- Recovery may run at 100 Hz after exit. It needs no extra USB file
    -- exchanges: character/menu input is observed within 50 ms; active flight
    -- and requested entry retain a fresh, shared snapshot every callback.
    if session or request or pendingEntry then
        idleInputToken,nextIdleInputRead=nil,nil
        return sampleFrameInput(frame)
    end
    local now=os.clock()
    if not idleInputToken or now>=nextIdleInputRead or now<nextIdleInputRead-.05 then
        idleInputToken=frame;nextIdleInputRead=now+.05
    end
    return sampleFrameInput(idleInputToken)
end
local lastPacket,lastChange,lastButton,lastToggle=nil,0,false,-10
local legacyButtonPrimed=false
local pdaOpen,pdaAction=false,nil
local readActions=dofile(here..'action_bindings.lua').new(
    function()return inputReader.read(root..'action-input.txt')end,os.clock,os.time,
    function()return inputReader.read(root..'action-input-b.txt')end)
local actionChannelSeen,lastActionAllowed=false,false
local externalMenu=dofile(here..'external_menu_guard.lua').new(
    function()return readFrameInput(sensorFrame)end,function(sample)return sample end,os.clock,os.time,ownerContext.identity)
local navigationKeys=dofile(here..'pda_navigation_keys.lua').new(
    function()return inputReader.read(root..'pda-navigation.txt')end,os.clock,os.time)
pdaSettings=dofile(here..'pda_settings.lua').new(root)
local pdaOSD=dofile(here..'pda_osd.lua').new(root,{log=log})
local pda=dofile(here..'pda_menu.lua').new{
    root=root,log=log,execute=executeCommand,
    inFlight=function()return session~=nil end,
    navigationKeys=navigationKeys,
    snapshot=function()return {cfg=cfg,options=options,features=features,experiments=experiments,radio=radioSettings,
        vision=visionMode,visionEnabled=session and session.visionEnabled~=false or not session and not holdMode('vision',8),
        keys=pilot.keys,actionModes=actionModes,impact=impactMultiplier,distance=distanceSelection,collectRange=experiments.collectRange,armament=armament,batterySettings=batterySettings,session=session,packet=lastPacket,
        weather=selectedWeather,hour=selectedHour,anomalyStyle=anomalyStyle,resources=resourceGuard.sample,resourceLevel=resourceGuard.level,
        distanceStatus=session and worldDistance.status(session) or nil,
        telemetry=session and session.flight and telemetry.sample(session,cfg,flight) or nil,
        settings=pdaSettings:snapshot(),osd=pdaOSD:snapshot()}end,
    settings={
        request=function(action,args)return pdaSettings:request(action,args)end,
        context=function(open,section,mouseBlocked)return pdaSettings:setContext(open,section,mouseBlocked)end,
    },
    osd={execute=function(action,args)return pdaOSD:execute(action,args)end},
    action=function(action)
        if action~='flight' and action~='reset' then return false end
        pdaAction=action;return true,'Закройте КПК для выполнения.'
    end
}
local pdaController
local pdaLifecycle=dofile(here..'pda_lifecycle.lua').new{log=log}
local function updatePDA(now)
    pdaSettings:update(now)
    -- The epoch barrier has already validated this current local controller.
    local controller=pdaController
    pdaOpen=pda:update(now,controller)
    if pdaAction and not pdaOpen then
        if pdaAction=='flight' then request=true else resetRequested=true end
        pdaAction=nil
    end
end
local nextGodUpdate
local clock=os.clock
fpvParticles.clock=clock
vision.clock=clock
local diagnosticEngineTick=false
local thermalScopeSerial=0
if vision.configureThermal then
    vision.configureThermal({root=root,
        scope=function(s)
            if not diagnosticEngineTick or session~=s or not s.thermalScopeEpoch or sensorFrame<=(s.thermalViewTick or -1)then return end
            if not ownerContext.matchesCurrent(s.ownerContext,localController:get(clock()))then return end
            if not diagnosticEngineTick or session~=s or not s.thermalScopeEpoch or sensorFrame<=(s.thermalViewTick or -1)then return end
            local component=s.camera.CameraComponent
            if not valid(component)or not valid(s.camera)or not valid(s.world)then return end
            return {epoch=s.thermalScopeEpoch,targetProfile='game-2.0.6-ue4ss-d7e7826d',session=s,
                camera=component:GetAddress(),actor=s.camera:GetAddress(),world=s.world:GetAddress()}
        end,
        admit=function(s,allocation)
            if not diagnosticEngineTick or session~=s then return false,'not_current_engine_tick'end
            local sample=resourceGuard.sample
            local sampledAt=sample and sample.observed
            local age=sampledAt and clock()-sampledAt
            if allocation or not age or age<0 or age>.25 then
                local previous=resourceGuard.sample and resourceGuard.sample.seq or 0
                resourceGuard.next=0;resourceGuard:update(clock(),true)
                if not resourceGuard.sample or resourceGuard.sample.seq<=previous then return false,'resource_sample_not_advanced',resourceGuard.sample end
            end -- a stalled scanner cannot leave each subsequent pump using its old pre-scan publication
            sample=resourceGuard.sample
            if not sample or sample.known~=true then return false,'resource_sample_unknown',sample end
            local age=sample.observed and clock()-sample.observed
            if not age or age<0 or age>.25 then return false,'resource_sample_stale',sample end
            if resourceGuard.level>=2 then return false,'hard_resource_barrier',sample end
            local floor=allocation and 512 or 256
            if sample.commit<floor then return false,allocation and'commit_below_512'or'commit_below_256',sample end
            -- Fixed thermal work can use reclaimable physical cache only
            -- with a fresh ample commit reserve. No world/generic allocation
            -- policy or hard/fresh/object/context barrier changes here.
            if sample.ram<256 and sample.commit<2048 then return false,'physical_below_256',sample end
            -- The fixed sensor has its own absolute allocation reserve. World
            -- streaming keeps its80% gate and historical recovery latches.
            local capacity,why=resourcePolicy.thermalCapacity(sample,allocation)
            if not capacity then return false,why,sample end
            return true,nil,sample
        end,
    })
end
local thermalDiagnostics=dofile(here..'thermal_diagnostics.lua').new(root,{
    -- Preserve the audited protocol client byte-for-byte; load it only after
    -- the explicit one-shot request has armed a valid FPV session.
    client={new=function(...)return dofile(here..'thermal_diagnostic_client.lua').new(...)end},
    inEngineTick=function()return diagnosticEngineTick end,
    currentSession=function()return session end,
    currentOwner=function()return ownerContext.capture(localController:get(clock()))end,
    sameOwner=ownerContext.same,log=log,
})
local stageStarted,stageStats
local stageFrame={}
-- Preparation belongs to an explicit entry request. Retain at most the one
-- completed 256x16 palette for this exact player-camera/world; idle mode never
-- rebuilds or polls it. Partial requests, owner changes and critical pressure
-- release it. Rebuilding 4096 Canvas pixels on every reentry is unnecessary.
local warmController,warmWorld,warmPawn,warmPlayerManager,warmOwner,warmManager,nextWarmLookup
local warmFrame,warmFrameMode,warmFrameController,warmResult,warmDetail
local lastVisionRestore
local entryRequestStarted
local renderConfiguration
local function clearWarmVision()
    vision.clearPrewarm()
    warmController,warmWorld,warmPawn,warmPlayerManager=nil,nil,nil,nil
    warmOwner,warmManager,nextWarmLookup=nil,nil,nil
    warmFrame,warmFrameMode,warmFrameController,warmResult,warmDetail=nil,nil,nil,nil,nil
end
local function markStage(name)
    local now=clock()
    if stageStarted and stageStats then
        local ms=(now-stageStarted)*1000
        local metric=stageStats[stage] or {total=0,max=0,count=0}
        metric.total=metric.total+ms;metric.max=math.max(metric.max,ms);metric.count=metric.count+1
        stageStats[stage]=metric
        stageFrame[stage]=(stageFrame[stage]or 0)+ms
    end
    stage=name;stageStarted=now
end
local function packet(actionPacket)
    local p=readFrameInput(sensorFrame)
    -- Atomic replacement can briefly deny opening the file on Windows.
    -- Keep the previous sample only within the existing 250 ms freshness limit.
    p=p or lastPacket
    if not p then return nil,'missing_sample' end
    if p.device~=calibrationDevice then
        inputStall:clear()
        calibrationDevice=p.device;loadCalibration()
        -- Force a clean exit before a different device can control an active flight.
        return nil,'device_changed',p
    end
    if p.device and not calibration then loadCalibration();if not calibration then return nil,'missing_calibration',p end end
    if not lastPacket or p.seq~=lastPacket.seq then lastChange=clock() end
    lastPacket=p
    -- Epoch guard rejects an old file on initial launch; sequence guard is sub-second.
    local now=clock()
    if not p.connected then inputStall:clear();return nil,'controller_disconnected',p end
    if math.abs(os.time()-p.time/1000)>2 then inputStall:clear();return nil,'epoch_stale',p end
    if now-lastChange>0.25 then
        -- The USB snapshot writer may briefly lag while the independent action
        -- writer remains alive. Pause without applying any old stick values.
        local paused=session and inputStall:pause(now,actionPacket and actionPacket.ready)or nil
        if paused then return paused end
        if not session then return nil,'sequence_stall_idle',p end
        return nil,actionPacket and actionPacket.ready and 'sequence_stall_wait_unavailable'or 'sequence_stall_no_heartbeat',p
    end
    local accepted=focusGuard.accept(focusState,p,now)
    inputStall:accept(accepted)
    return accepted
end
exit=function(reason)
    pilotHoldPending=false
    local s=session
    if not s then return end
    if not s.exitRequestClock then
        s.exitRequestClock=clock()
        log('FPV transition phase=exit_requested mode='..tostring(s.visionApplied or 0))
    end
    thermalDiagnostics:cancel('fpv_exit') -- Lua-only disposal; no stale native CLOSE
    -- An error/menu command may request teardown after a native ownership
    -- transition in this same callback. Never restore through the saved PC.
    local current=ownerContext.capture(localController:get(clock()))
    if not ownerContext.same(s.ownerContext,current)then
        abandonContext(reason or 'ownership changed',current);return
    end
    if vision.pendingExit and vision.pendingExit(s)and not s.thermalExitComplete then
        local text=tostring(reason or'')
        local immediate=not diagnosticEngineTick or text:find('resource pressure:',1,true)==1
            or text:find('frame stall',1,true)==1 or text=='world time reset'or text=='world changed'
            or text=='pawn/world changed'or text:find('external teleport:',1,true)==1 or text:find('error;',1,true)==1
        if immediate then vision.abandon(s) -- original hard exits remain immediate; debt is explicit, never a restored claim
        else
            if not s.thermalExitReason then
                s.thermalCleanupWorldTime=gameplay:GetTimeSeconds(s.pc);s.thermalCleanupRealTime=clock()
            end
            s.thermalExitReason=s.thermalExitReason or reason;s.inputPaused=true
            vision.stop(s,'FPV exit: '..tostring(reason));request,resetRequested,pendingEntry=false,false,false
            return -- keep current FPV view only while bounded native cleanup pumps
        end
    end
    -- Teardown may also be triggered by stale input or memory pressure in the
    -- same frame as a story teleport. Preserve its destination on every exit.
    pcall(function()
        if valid(s.pc) and same(s.pc.Pawn,s.pawn) and same(s.pc:GetWorld(),s.world) then
            local destination=teleportGuard.update(s)
            if destination then teleportGuard.handoff(s,destination) end
        end
    end)
    session=nil
    inputStall:clear()
    refreshObservationOptions()
    pcall(publishTelemetry,clock(),nil)
    pcall(publishScan,clock(),nil,false,current)
    -- Restore in independent protected calls, so a failed camera call cannot strand input.
    local function restore(label,fn)
        local started=clock()
        local ok,err=pcall(fn)
        local ms=(clock()-started)*1000
        if ms>=20 then log(string.format('Slow return: %s %.1f ms',label,ms))end
        if not ok then log('Restore '..label..': '..tostring(err)) end
    end
    restore('radio epoch',function()
        if s.radio and s.radio.model then s.radio.model:close(s,s.experimentEpoch)end
    end)
    restore('player double',function() playerDouble.restore(s) end)
    if s.freezeOwned or s.freezePrepared then
        restore('world time',function()
            -- Restore the world we changed, even if the controller accessor
            -- fails or now points at a different world during teardown.
            if valid(s.world) then worldFreeze.set(s,false,gameplay)
            else s.freezeOwned=false;s.freezePrepared=false end
        end)
    end
    restore('return snapshot',function() teleportGuard.prepareReturn(s) end)
    if s.npcAnchor and valid(s.pawn) then
        restore('NPC anchor',function() npcAnchor.restore(s) end)
    end
    restore('drone combat proxy',function() droneCombat.restore(s) end)
    restore('return position',function() teleportGuard.checkReturn(s,current,clock(),droneCollision.teleport,log) end)
    restore('teleport trigger overlaps',function() teleportGuard.restore(s) end)
    restore('sensor vision',function()
        local started=clock()
        local mode=s.vision and s.vision.mode or s.visionApplied or 0
        local updateMaxMs=s.vision and s.vision.maxMs or 0
        local ok,result=pcall(vision.restore,s)
        local stats=ok and result or nil
        if s.nativeVisionDebt then
            stats=stats or {}
            stats.nativeDebt=s.nativeVisionDebt;stats.restored=false
            log('Vision handoff with retained native debt; native restoration not acknowledged')
        end
        lastVisionRestore={mode=mode,ms=(clock()-started)*1000,updateMaxMs=updateMaxMs,ok=ok and not s.nativeVisionDebt,stats=stats}
        if not ok then error(result)end
    end)
    restore('drone flashlight',function() droneFlashlight.restore(s) end)
    restore('drone armament',function() droneWeapons.clear(s) end)
    restore('player god mode',function()
        godMode.update(godState,s.pawn,options.god,s.pc,system)
        godMode.enforce_damage_flag(godState,s.pawn,options.god)
    end)
    if experimentalWorld then restore('experimental world cache',function() experimentalWorld:finish(s) end) end
    restore('player exposure and audio',function() playerGuard.restore(s) end)
    restore('aerial landscape',function()
        aerialLandscape.restore(s,current.world,clock(),function()return ownerContext.same(ownerEpoch.current,current)end,log)
    end)
    restore('world distance',function() worldDistance.restore(s,log) end)
    restore('thermal depth order',function()if visualGuard.restoreThermalOrder then visualGuard.restoreThermalOrder(s)end end)
    restore('camera effects and concussion recovery',function() visualGuard.beginRecovery(s,clock()) end)
    restore('regional fog',function() regionalFog.restore(s) end)
    restore('FPV weather particles',function() fpvParticles.restore(s) end)
    restore('player equipment',function() playerVisibility.restore(s) end)
    restore('player AI detection',function() aiGuard.restore(s,log) end)
    if s.movementFrozen and valid(s.movement) then
        restore('movement mode',function()
            s.movement:StopMovementImmediately()
            s.movement:SetMovementMode(s.previousMovementMode,s.previousCustomMode)
        end)
        restore('movement tick',function() s.movement:SetComponentTickEnabled(s.previousMovementTick) end)
    end
    if valid(s.pc) then
        restore('view',function()
            if not same(s.pc.Pawn,s.pawn) or not same(s.pc:GetWorld(),s.world) then return end
            if valid(s.previousView) then s.pc:SetViewTargetWithBlend(s.previousView,0,0,0,false)
            elseif valid(s.pawn) then s.pc:SetViewTargetWithBlend(s.pawn,0,0,0,false) end
        end)
        if s.moveLocked then restore('movement',function() s.pc:SetIgnoreMoveInput(false) end) end
        if s.lookLocked then restore('look',function() s.pc:SetIgnoreLookInput(false) end) end
        if s.pawnDisabled and valid(s.pawn) then restore('pawn input',function() s.pawn:EnableInput(s.pc) end) end
    end
    if valid(s.hud) then restore('HUD',function() s.hud.bShowHUD=s.hudVisible end) end
    if valid(s.camera) then restore('camera destroy',function() s.camera:K2_DestroyActor() end) end
    -- Native view/input changes can rebuild the HUD. Restore its session-local
    -- widget state only after returning to the character and removing the camera.
    restore('player UI',function() playerUI.restore(s,gameplay) end)
    lastToggle=clock()
    pilotHoldPending=false
    log('Character mode: '..reason)
    log(string.format('FPV transition phase=returned mode=%d elapsed_ms=%.3f',s.visionApplied or 0,(clock()-s.exitRequestClock)*1000))
end
-- Palette work happens on the existing game-thread callback before entry.
-- UCameraManager owns the native player component when it is not on the Pawn.
local parkedAppearance
local deferredRecovery={}
local function deferRecovery(lease)
    -- A permanently displaced PC may never return. Keep only the last eight
    -- scalar leases; no departed UObject is retained by this recovery queue.
    if #deferredRecovery>=8 then table.remove(deferredRecovery,1)end
    deferredRecovery[#deferredRecovery+1]=lease
end
local function recoverFreshLeases(current)
    if not current then return end
    pcall(function()
        aerialLandscape.recover(current.world,clock(),function()return ownerEpoch.current==current end,log)
    end)
    if worldDistance.hasRangeDebt()then
        pcall(function()worldDistance.restoreRangesFresh(helpers.GetKismetSystemLibrary(),current.pc,log,function()return ownerEpoch.current==current end)end)
    end
    if worldDistance.hasRenderDebt()then
        pcall(function()worldDistance.restoreRenderFresh(helpers.GetKismetSystemLibrary(),current.pc,log,function()return ownerEpoch.current==current end)end)
    end
    for i=#deferredRecovery,1,-1 do
        local lease=deferredRecovery[i]
        local samePC=lease.pcID==current.pcID
        local sameBody=lease.pawnID==current.pawnID and lease.worldID==current.worldID
        if lease.playerUI and samePC and lease.worldID==current.worldID then pcall(function()
            playerUI.restoreFresh(lease.playerUI,current,StaticFindObject('/Script/Engine.Default__GameplayStatics'))
        end)end
        if lease.playerGuard and sameBody then pcall(function()playerGuard.restoreFresh(lease.playerGuard,current)end)end
        if samePC then
            for _=1,lease.move or 0 do pcall(function()current.pc:SetIgnoreMoveInput(false)end)end
            for _=1,lease.look or 0 do pcall(function()current.pc:SetIgnoreLookInput(false)end)end
            lease.move,lease.look=0,0
        end
        if sameBody then
            if lease.body then pcall(function()
                local body=lease.body;local actual=current.pawn:K2_GetActorLocation()
                if actual and body.lastPosition and body.position and
                    (actual.X-body.lastPosition.X)^2+(actual.Y-body.lastPosition.Y)^2+(actual.Z-body.lastPosition.Z)^2<=500^2 then
                    current.pawn:K2_SetActorLocation(body.position,false,{},true)
                end
                if type(body.hidden)=='boolean'then current.pawn:SetActorHiddenInGame(body.hidden)end
                if type(body.collision)=='boolean'then current.pawn:SetActorEnableCollision(body.collision)end
                if type(body.damage)=='boolean'then current.pawn.bCanBeDamaged=body.damage end
            end)end
            if lease.movementID then pcall(function()
                local movement=current.pawn.CharacterMovement
                if ownerContext.identity(movement)==lease.movementID then
                    movement:SetMovementMode(lease.previousMovementMode,lease.previousCustomMode)
                    movement:SetComponentTickEnabled(lease.previousMovementTick)
                end
            end)end
            if lease.capsuleID then pcall(function()
                local capsule=current.pawn.CapsuleComponent
                if ownerContext.identity(capsule)==lease.capsuleID and ownerContext.identity(capsule:GetOwner())==current.pawnID then
                    if lease.collisionMode~=nil then capsule:SetCollisionEnabled(lease.collisionMode)end
                    if lease.capsuleOverlap~=nil then capsule:SetGenerateOverlapEvents(lease.capsuleOverlap)end
                end
            end)end
            if lease.perceptionID then pcall(function()
                local class=StaticFindObject('/Script/AIModule.AIPerceptionStimuliSourceComponent')
                local component=current.pawn:GetComponentByClass(class)
                if ownerContext.identity(component)==lease.perceptionID and ownerContext.identity(component:GetOwner())==current.pawnID then
                    component:RegisterWithPerceptionSystem()
                end
            end)end
            if lease.pawnDisabled then pcall(function()current.pawn:EnableInput(current.pc)end)end
            if lease.hudID then pcall(function()
                local hud=current.pc:GetHUD()
                if ownerContext.identity(hud)==lease.hudID then hud.bShowHUD=lease.hudVisible end
            end)end
            if lease.cameraID then pcall(function()
                local view=current.pc:GetViewTarget()
                if ownerContext.identity(view)==lease.cameraID then
                    current.pc:SetViewTargetWithBlend(current.pawn,0,0,0,false)
                    -- GetViewTarget supplied a fresh handle. Only destroy it
                    -- when its current native world is also still this world.
                    if ownerContext.identity(view:GetWorld())==current.worldID then view:K2_DestroyActor()end
                end
            end)end
            lease.pawnID=nil;lease.hudID=nil;lease.cameraID=nil;lease.pawnDisabled=nil
        end
        if lease.worldID==current.worldID then
            if lease.previousDilation then pcall(function()
                StaticFindObject('/Script/Engine.Default__GameplayStatics'):SetGlobalTimeDilation(current.world,lease.previousDilation)
            end)end
            if lease.originalRanges then pcall(function()
                worldDistance.restore({pc=current.pc,worldDistance={system=helpers.GetKismetSystemLibrary(),original=lease.originalRanges,last=lease.lastRanges,attempted=lease.attemptedRanges}},log)
            end)end
            if lease.aiFeatures then pcall(function()
                aiGuard.restore({pc=current.pc,aiGuard={system=helpers.GetKismetSystemLibrary(),pending=lease.aiFeatures}},log)
            end)end
            if lease.visualCVars then pcall(function()
                local library=helpers.GetKismetSystemLibrary()
                for name,value in pairs(lease.visualCVars)do
                    if name~='r.CustomDepth.Order'or library:GetConsoleVariableIntValue(name)==1 then
                        library:ExecuteConsoleCommand(current.pc,string.format('%s %.9g',name,value),current.pc)
                    end
                end
            end)end
            lease.previousDilation=nil;lease.originalRanges=nil;lease.aiFeatures=nil;lease.visualCVars=nil
        end
        -- Counter leases can survive travel on the same PC. Body presentation
        -- only survives while the exact captured pawn/world is current.
        if samePC or lease.move==0 and lease.look==0 then table.remove(deferredRecovery,i)end
    end
end
local function warmVision(controller)
    -- Dedicated thermal prepares its own selected FPV camera later. Its
    -- prewarm explicitly needs no player camera/LUT host, so do not perform
    -- the global CameraManager fallback before reaching that early return.
    if vision.dedicated and vision.dedicated(visionMode)then
        warmOwner,warmManager,nextWarmLookup=nil,nil,nil
        local ok,result,detail=pcall(vision.prewarm,nil,visionMode,log)
        if ok then return result,detail end
        return nil,tostring(result)
    end
    if warmFrame==sensorFrame and warmFrameMode==visionMode and same(warmFrameController,controller)then
        return warmResult,warmDetail
    end
    local function field(object,key)
        local ok,value=pcall(function()return object[key]end);if ok then return value end
    end
    local world
    if valid(controller)then local ok,value=pcall(function()return controller:GetWorld()end);if ok then world=value end end
    local pawn=field(controller,'Pawn')
    local playerManager=field(controller,'PlayerCameraManager')
    if not same(warmController,controller) or not same(warmWorld,world)
        or not same(warmPawn,pawn) or not same(warmPlayerManager,playerManager)then
        warmController,warmWorld,warmPawn,warmPlayerManager=controller,world,pawn,playerManager
        warmOwner,warmManager,nextWarmLookup=nil,nil,nil
        vision.clearPrewarm()
    end
    warmFrame,warmFrameMode,warmFrameController=sensorFrame,visionMode,controller
    if visionMode==0 or visionMode==9 then
        vision.clearPrewarm();warmResult,warmDetail=true,'ready';return warmResult,warmDetail
    end
    if not valid(world)then vision.clearPrewarm();warmResult,warmDetail=nil,'player world unavailable';return warmResult,warmDetail end
    if warmManager and (not same(field(warmManager,'PlayerCameraManager'),playerManager)
        or not same(field(warmManager,'CameraComponent'),warmOwner))then
        warmOwner,warmManager,nextWarmLookup=nil,nil,nil;vision.clearPrewarm()
    end
    if not valid(warmOwner)then
        warmOwner=field(pawn,'CameraComponent')
        if not valid(warmOwner)then warmOwner=field(playerManager,'CameraComponent')end
        if not valid(warmOwner) and (not nextWarmLookup or clock()>=nextWarmLookup)then
            nextWarmLookup=clock()+2
            local ok,managers=pcall(function()return FindAllOf('CameraManager')end)
            if ok and type(managers)=='table'then
                for i=1,math.min(#managers,8)do
                    if valid(managers[i]) and same(field(managers[i],'PlayerCameraManager'),playerManager)then
                        local component=field(managers[i],'CameraComponent')
                        if valid(component)then warmOwner,warmManager=component,managers[i];break end
                    end
                end
            end
        end
    end
    local ok,result,detail=pcall(vision.prewarm,{world=world,camera=warmOwner},visionMode,log)
    warmResult,warmDetail=ok and result or nil,ok and detail or tostring(result)
    -- Preserve false/pending: Lua's 'and/or' idiom converts it to nil.
    if ok then warmResult=result end
    return warmResult,warmDetail
end
local function quarantineActions(now)
    -- Read and block the current physical levels: clearing the tracker would
    -- replay a pilot switch held across travel as a new press after loading.
    heldActions:update(readActions(),false,now,actionModes,pilot.keys)
    request,resetRequested,pendingEntry,pilotHoldPending=false,false,false,false
    pdaAction=nil;legacyActions={};lastActionAllowed=false
    lastPacket=nil;lastButton=false;legacyButtonPrimed=false
    inputStall:clear();focusState={}
end
abandonContext=function(reason,current)
    local s=session;session=nil
    if s then worldDistance.detachRender(s);aerialLandscape.retire(s)end
    thermalDiagnostics:cancel('owner_context_retired')
    local function attempt(label,fn)
        local ok,err=pcall(fn)
        if not ok then log('Context disposal '..label..': '..tostring(err))end
    end
    if s then
        attempt('radio epoch',function()if s.radio and s.radio.model then s.radio.model:close(s,s.experimentEpoch)end end)
    end
    if s and s.ownerContext then
        local body=s.combat and s.combat.proxy or s.npcAnchor
        deferRecovery({pcID=s.ownerContext.pcID,pawnID=s.ownerContext.pawnID,
            worldID=s.ownerContext.worldID,move=s.moveLocked and 1 or 0,look=s.lookLocked and 1 or 0,
            pawnDisabled=s.pawnDisabled,hudID=s.hudIdentity,hudVisible=s.hudVisible,cameraID=s.cameraIdentity,
            movementID=s.movementFrozen and s.movementIdentity or nil,previousMovementMode=s.previousMovementMode,
            previousCustomMode=s.previousCustomMode,previousMovementTick=s.previousMovementTick,
            previousDilation=(s.freezeOwned or s.freezePrepared)and s.previousDilation or nil,
            originalRanges=s.worldDistance and s.worldDistance.original,lastRanges=s.worldDistance and s.worldDistance.last,attemptedRanges=s.worldDistance and s.worldDistance.attempted,aiFeatures=s.aiGuard and s.aiGuard.pending,
            visualCVars=s.visualGuard and s.visualGuard.cvars,
            capsuleID=s.capsuleIdentity,collisionMode=body and body.collisionMode,capsuleOverlap=s.capsuleOverlap,
            perceptionID=s.npcAnchor and s.npcAnchor.perceptionUnregistered and s.anchorPerceptionIdentity or nil,
            body=body and {position=body.position,lastPosition=body.lastPosition,hidden=body.hidden,
                collision=body.collision,damage=body.damage}or nil})
        -- Extract scalar UI leases before the generic observer/reference drop.
        local uiLease=playerUI.abandon(s)
        if uiLease then deferRecovery({pcID=s.ownerContext.pcID,worldID=s.ownerContext.worldID,
            move=0,look=0,playerUI=uiLease})end
        local guardLease=playerGuard.abandon(s)
        if guardLease then deferRecovery({pcID=s.ownerContext.pcID,pawnID=s.ownerContext.pawnID,
            worldID=s.ownerContext.worldID,move=0,look=0,playerGuard=guardLease})end
    end
    local menuLease=externalMenu:abandon()
    if menuLease then deferRecovery(menuLease)end
    recoverFreshLeases(current)
    -- A brief unpossessed/loading interval does not prove the old NPCs died.
    -- Park just the material lease in Lua until a fresh world is available;
    -- never query its old pawn/camera/world to decide whether to restore it.
    local appearance=s or parkedAppearance
    if appearance then
        if not current then
            if s then
                parkedAppearance={vision=s.vision,playerVisibility=s.playerVisibility,
                    playerDouble=s.playerDouble,ownerContext=s.ownerContext}
                s.vision=nil;s.playerVisibility=nil;s.playerDouble=nil
            end
        else
            if appearance.ownerContext and appearance.ownerContext.worldID==current.worldID then
                attempt('target materials',function()vision.restoreTargets(appearance,current)end)
                attempt('player copy',function()playerDouble.restore(appearance)end)
                if ownerContext.sameBodyWorld(appearance.ownerContext,current)then
                    attempt('player equipment',function()playerVisibility.restore(appearance)end)
                end
            end
            attempt('retired target materials',function()vision.abandon(appearance)end)
            attempt('retired player copy',function()playerDouble.abandon(appearance)end)
            parkedAppearance=nil
        end
    end
    -- A replacement PC can retain the very same pawn/world. Restore only
    -- independently verified appearance leases and scalar state through the
    -- fresh owner. Old PC, HUD, camera, particle and UI handles stay untouched.
    -- On a different world/pawn all of the following operations are Lua-only.
    -- Disable captured observer states before dropping graph references.
    if s then
        if s.playerGuard then s.playerGuard.active=false;s.playerGuard.pawn=nil end
        if s.playerUI then
            s.playerUI.active=false;s.playerUI.widgets={};s.playerUI.pending={}
            s.playerUI.pc=nil;s.playerUI.world=nil
        end
        if s.combat then
            s.combat.feedbackActive=false;s.combat.pendingHits={}
            local receiver=s.combat.nativeReceiver
            local disarm=type(receiver)=='table'and rawget(receiver,'disarm')
            if type(disarm)=='function'then pcall(disarm,receiver)end
            s.combat.nativeReceiver=nil
            if s.combat.aggression then
                s.combat.aggression.active=false;s.combat.aggression.pending={}
            end
        end
        if experimentalWorld then attempt('world observer',function()experimentalWorld:finish(s)end)end
    end
    attempt('vision',function()vision.abandon(s)end)
    attempt('visual recovery',function()visualGuard.abandon(s)end)
    attempt('armament',function()droneWeapons.abandon(s)end)
    if not parkedAppearance then attempt('player copy',function()playerDouble.abandon(s)end)end
    -- Idle prewarm also owns a viewport. Retire through the fresh owner when
    -- available; a temporary unpossessed interval parks only that private UI
    -- lease. A failed qualified detach keeps its cleanup retry references.
    attempt('scanner',function()if abandonScan then abandonScan(current,current==nil)end end)
    pda:invalidate(reason);pdaController=nil;pdaOpen=false;pdaAction=nil
    warmController,warmWorld,warmPawn,warmPlayerManager=nil,nil,nil,nil
    warmOwner,warmManager,nextWarmLookup=nil,nil,nil
    warmFrame,warmFrameMode,warmFrameController,warmResult,warmDetail=nil,nil,nil,nil,nil
    idleInputToken,nextIdleInputRead=nil,nil
    pc,gameplay,system,cameraClass=nil,nil,nil,nil
    godState={};nextGodUpdate=nil
    selectedWeather,selectedHour=nil,nil
    refreshObservationOptions();quarantineActions(clock())
    pcall(publishTelemetry,clock(),nil)
    lastToggle=clock()
    log('Local player epoch retired without old-owner restoration: '..tostring(reason))
end
local function contextBarrier(now)
    local restart=pdaLifecycle:update(now)
    if restart then localController:invalidate()end
    local controller=localController:get(now)
    local current,changed,reason=ownerEpoch:update(controller,restart)
    if changed or session and not ownerContext.same(session.ownerContext,current)then
        abandonContext(reason,current)
        return nil
    end
    if not current then quarantineActions(now);return nil end
    recoverFreshLeases(current)
    pdaController=current.pc
    return current
end
local function updateThermalRenderOrder(s)
    if not visualGuard.updateThermalOrder then return end
    local stencilMode=vision.usesStencil or vision.dedicated
    local selected=stencilMode and stencilMode(activeVisionMode(s),s)
    local status=vision.nativeStatus and vision.nativeStatus(s)
    local retained=vision.pendingExit and vision.pendingExit(s)and not(status and status.cameraRowRemoved==true)
    local ok,why=visualGuard.updateThermalOrder(s,system,selected or retained)
    if not ok and not s.thermalOrderUnavailableLogged then
        s.thermalOrderUnavailableLogged=true;log('Vision: thermal depth order unavailable: '..tostring(why))
    elseif ok and(selected or retained)and not s.thermalOrderReadyLogged then
        s.thermalOrderReadyLogged=true;log('Vision: thermal depth order ready: '..tostring(why))
    end
end
local function applyCameraEffects(s)
    local sensor=activeVisionMode(s)
    updateThermalRenderOrder(s)
    if s.analogApplied~=cfg.analog_enabled or s.analogStyleApplied~=cfg.analog_style or s.visionApplied~=sensor or not vision.applied(s,sensor)then
        if s.analogApplied~=cfg.analog_enabled or s.analogStyleApplied~=cfg.analog_style then
            if vision.pendingExit and vision.pendingExit(s)then vision.stop(s,'analog settings changed');return end
            vision.restore(s)
            if s.vision then return end -- retained restoration debt still owns the camera
            s.analogState=s.analogState or {}
            local ok,err=pcall(function()
                local camera=s.camera.CameraComponent
                analog.apply(camera,cfg.analog_enabled,cfg.analog_style,s.analogState)
                -- Keep DLSS on its velocity path even with effectively no
                -- blur. The value lives on the private FPV camera only.
                local settings=camera.PostProcessSettings
                if settings then
                    settings.MotionBlurAmount=.01
                    settings.bOverride_MotionBlurAmount=true
                    camera.PostProcessBlendWeight=1
                end
            end)
            if not ok then
                if s.analogError~=tostring(err)then log('Analog effect unavailable: '..tostring(err));s.analogError=tostring(err)end
                return
            end
            s.analogApplied=cfg.analog_enabled;s.analogStyleApplied=cfg.analog_style;s.analogError=nil
            log('Analog camera: '..(cfg.analog_enabled and 'on' or 'off'))
        end
        local sensorOK,sensorError=vision.apply(s,sensor,log)
        if sensorOK and vision.applied(s,sensor)then
            s.visionApplied=sensor;s.visionError=nil
            log('Vision mode: '..sensor)
        elseif not sensorOK and s.visionError~=tostring(sensorError)then
            s.visionError=tostring(sensorError);log('Vision unavailable: '..s.visionError)
        end
    end
end
local function protectEntry(s,p)
    markStage('entry cosmetic player')
    -- Capture the actual entry body before presentation guards hide equipment
    -- or the protected real pawn moves with the drone's simulation anchor.
    playerDouble.start(s,gameplay,clock(),log,cfg.collision and not options.noclip)
    markStage('entry body guard')
    teleportGuard.start(s)
    local capsule=s.pawn.CapsuleComponent
    s.capsuleIdentity=ownerContext.identity(capsule)
    if s.capsuleIdentity and s.teleportGuard then
        local entry=s.teleportGuard.components[capsule:GetAddress()]
        s.capsuleOverlap=entry and entry.enabled
    end
    local effectiveCombat=combatOptions(s)
    markStage('entry AI guard')
    if not effectiveCombat.reaction then aiGuard.start(s,system,log) end
    markStage('entry exposure guard')
    s.experimentOptions=experiments
    playerGuard.update(s)
    markStage('entry UI guard')
    playerUI.update(s,clock(),gameplay,p.menu)
end
local function holdEntry(s)
    if s.moveLocked then return end
    s.pc:SetIgnoreMoveInput(true);s.moveLocked=true
    s.pc:SetIgnoreLookInput(true);s.lookLocked=true
    s.pawn:DisableInput(s.pc);s.pawnDisabled=true
    s.movement=s.pawn.CharacterMovement
    if not valid(s.movement) then error('CharacterMovement missing; cannot hold character during FPV') end
    s.previousMovementMode=s.movement.MovementMode
    s.movementIdentity=ownerContext.identity(s.movement)
    s.previousCustomMode=s.movement.CustomMovementMode
    s.previousMovementTick=s.movement:IsComponentTickEnabled()
    s.movementFrozen=true -- rollback also covers a partially completed freeze
    s.movement:StopMovementImmediately()
    s.movement:DisableMovement()
    -- MOVE_None holds the body; the game's custom movement component still
    -- owns native position/simulation housekeeping. Preserve its entry tick.
end
local function commitEntry(s,p)
    markStage('entry flight setup')
    local rotation=s.entryRotation
    s.flight=s.flight or flight.new(s.origin,rotation.Yaw)
    s.camera.CameraComponent:SetFieldOfView(cfg.fov)
    cameraMoveNoSweep(s.camera,vec(flight.camera_position(s.flight,s.cameraDown,cfg.radius)),flight.camera_rotation(s.flight,cfg.camera_tilt,s.cameraDown))
    s.cameraDirty=false;s.appliedCameraTilt=cfg.camera_tilt
    s.battery=batteryModel.new(batterySettings);s.flight.battery=s.battery
    -- One scalar-only diagnostic after complete profile/pack application, never
    -- a per-frame UObject query or a flight authority/preset substitution.
    log(flight.describe(cfg,s.battery))
    local rc3=cfg.experiments or{}
    if rc3.wind and rc3.wind.enabled then
        s.wind=wind.new(rc3.wind)
    end
    local effectiveCombat=combatOptions(s)
    local payload=droneWeapons.start(s,armament,gameplay,log)
    if payload.failure then
        log('Drone armament unavailable: '..tostring(payload.failure))
        exit('armament preparation failed');return
    end
    markStage('entry player visibility')
    playerVisibility.update(s,clock())
    markStage('entry drone guard')
    droneCombat.start(s,effectiveCombat,system,log)
    playerGuard.suppress(s)
    if effectiveCombat.reaction and not s.combat.reactionReady then aiGuard.start(s,system,log) end
    markStage('entry world observer')
    experimentalWorld=worldExperiments.new(system,log)
    experimentalWorld:begin(s,observationOptions)
    log('Scanner: characters='..tostring(observationOptions.characters==true)..
        ' visionTargets='..tostring(observationOptions.visionTargets==true)..' visionMode='..tostring(activeVisionMode(s)))
    markStage('entry particles')
    fpvParticles.update(s,clock(),root,log)
    markStage('entry presentation')
    s.startYaw=rotation.Yaw
    s.hud=s.pc:GetHUD()
    if valid(s.hud) then s.hudIdentity=ownerContext.identity(s.hud);s.hudVisible=s.hud.bShowHUD;s.hud.bShowHUD=false end
    holdEntry(s)
    -- Thermal preparation needs a selected camera, but flight does not
    -- depend on that preparation. The normal flight tick advances it.
    local thermal=vision.dedicated and vision.dedicated(activeVisionMode(s),s)
    if vision.nativeConfigured then
        s.pc:SetViewTargetWithBlend(s.camera,0,0,0,false);s.thermalViewTick=sensorFrame
    end
    applyCameraEffects(s)
    if not thermal then vision.update(s,clock())end
    if not vision.nativeConfigured then
        s.pc:SetViewTargetWithBlend(s.camera,0,0,0,false)
    end
    s.entryPresented=true
    s.entryPresentedClock=clock()
    s.presentationFrame=sensorFrame
    -- One-time camera/payload preparation is not flight simulation time.
    s.lastWorldTime=gameplay:GetTimeSeconds(s.pc);s.lastRealTime=clock()
    lastToggle=clock()
    log('FPV active. Use the assigned pilot action to return and reset action to return the drone to launch. Controller calibration '..(calibration and 'loaded' or 'DEFAULT AETR'))
    log(string.format('FPV transition phase=presented mode=%d elapsed_ms=%.3f',
        s.visionApplied or 0,(clock()-(s.entryRequestClock or s.entryPresentedClock))*1000))
    -- Exactly one bounded trigger probe after successful entry. No trigger is
    -- shipped; absent/malformed requests never load the native diagnostic.
    local diagnosticOK=pcall(thermalDiagnostics.arm,thermalDiagnostics,s,sensorFrame)
    if not diagnosticOK then thermalDiagnostics:cancel('arm_exception')end
end
local function enter(p)
    local waiting=pendingEntry;pendingEntry=false
    if not waiting then entryRequestStarted=clock()end
    if clock()-lastToggle<0.6 then
        -- A fresh held press owns this wait and can cancel it on release. Other
        -- failures (throttle/cutscene/loadout) still require a new press.
        if pilotHoldPending then pendingEntry=true end
        return
    end
    if pdaOpen then log('Close the PDA before starting FPV.');return end
    if resourceGuard.level>=2 then log('FPV unavailable: '..(resourceGuard.reason or 'critical resource pressure')..'.');return end
    pc=waiting and pdaController or localController:get(clock())
    if not valid(pc) or not valid(pc.Pawn) then log('Load a save first.');return end
    gameplay=StaticFindObject('/Script/Engine.Default__GameplayStatics')
    system=helpers.GetKismetSystemLibrary()
    if not valid(gameplay) or not valid(system) then error('Engine libraries unavailable') end
    if gameplay:IsGamePaused(pc) or pc:IsMoveInputIgnored() or pc:IsLookInputIgnored() then
        log('Close menus / wait for cutscene.');return
    end
    local u=input.controls(p,cfg,calibration)
    local neutral=cfg.flight_mode=='3d' and math.abs(u.throttle-0.5)<=0.04 or cfg.flight_mode~='3d' and u.throttle<=0.08
    if not neutral and not options.hotstart then log(cfg.flight_mode=='3d' and '3D: center throttle before entering FPV.' or 'Lower throttle before entering FPV.');return end
    -- Capture the ordinary pawn flag before either flight proxy owns its
    -- temporary damage shield. Otherwise an initial/new-pawn OFF poll can
    -- remember our own shield as the player's permanent baseline.
    godMode.update(godState,pc.Pawn,options.god,pc,system)
    if not waiting then log('FPV transition phase=entry_requested mode='..tostring(visionMode))end
    if visionMode~=0 and not waiting then
        -- Read once before an explicit sensor entry, never set engine render
        -- CVars or infer a compilation count from them. The shipping UE5.5
        -- library has no reflected NumPrecompilingPSOs function.
        local values={}
        for _,name in ipairs({'r.PSOPrecaching','r.PSOPrecache.Components','r.pso.PrecompileThreadPoolSize','r.pso.PrecompileThreadPoolPercentOfHardwareThreads'})do
            local ok,value=pcall(function()return system:GetConsoleVariableIntValue(name)end)
            values[#values+1]=name..'='..(ok and type(value)=='number'and tostring(value)or 'unavailable')
        end
        renderConfiguration=table.concat(values,' ')
        local resources=resourceGuard.sample
        log(string.format('Vision render baseline: mode=%d RAM_free_MB=%d commit_free_MB=%d %s (read-only values; zero may also mean unavailable)',
            visionMode,resources and resources.ram or -1,resources and resources.commit or -1,renderConfiguration))
    end
    local ready,why=warmVision(pc)
    if ready==false then
        if not waiting then log('Vision: completing selected palette before opening FPV')end
        pendingEntry=true;return
    end
    pendingEntry=false
    if ready==nil then log('Vision prewarm unavailable: '..tostring(why)..'; normal activation retained')end
    local cm=pc.PlayerCameraManager
    if not valid(cm) then error('PlayerCameraManager missing') end
    -- A new flight inherits the game's current weather. Only a weather command
    -- sent during this flight may request extra Clear fog suppression.
    selectedWeather=nil
    local position=meters(cm:GetCameraLocation())
    local rotation=cm:GetCameraRotation()
    if not valid(cameraClass) then
        cameraClass=StaticFindObject('/Script/Engine.CameraActor')
        if not valid(cameraClass) then
            local template=StaticFindObject('/Script/Engine.Default__CameraActor')
            local candidate=valid(template) and template:GetClass()
            if valid(candidate) and candidate:GetFullName():gsub(':','.'):match(' /Script/Engine%.CameraActor$')then
                cameraClass=candidate
            end
        end
    end
    if not valid(cameraClass) then error('CameraActor class missing') end
    local s={entryRequestClock=entryRequestStarted,mode=cfg.flight_mode,noclip=options.noclip,weaponMode=armament.mode,cameraDown=false,visionEnabled=not holdMode('vision',8),pilotHoldOwned=pilotHoldPending,pc=pc,pawn=pc.Pawn,previousView=pc:GetViewTarget(),origin=position,
        world=pc:GetWorld(),lastWorldTime=gameplay:GetTimeSeconds(pc),lastRealTime=clock()}
    s.ownerContext=ownerContext.capture(pc)
    if not s.ownerContext then log('Player ownership unavailable; FPV entry deferred');return end
    s.experimentEpoch={} -- explicit Lua identity; never a UObject address
    thermalScopeSerial=thermalScopeSerial+1;s.thermalScopeEpoch='fpv-'..ownerEpoch.generation..'-'..thermalScopeSerial
    session=s -- enables rollback if any subsequent call fails
    refreshObservationOptions()
    s.entryRotation=rotation
    protectEntry(s,p)
    local halfYaw=math.rad(rotation.Yaw)*0.5
    local transform={Translation=vec(position),Rotation={X=0,Y=0,Z=math.sin(halfYaw),W=math.cos(halfYaw)},Scale3D={X=1,Y=1,Z=1}}
    s.camera=gameplay:BeginDeferredActorSpawnFromClass(s.pawn,cameraClass,transform,1,s.pawn,0)
    if not valid(s.camera) then error('CameraActor spawn failed') end
    gameplay:FinishSpawningActor(s.camera,transform,0)
    s.cameraIdentity=ownerContext.identity(s.camera)
    s.camera.CameraComponent:SetFieldOfView(cfg.fov)
    s.camera.CameraComponent.bConstrainAspectRatio=false
    s.camera:SetActorEnableCollision(false)
    commitEntry(s,p)
end
local function collisionEnabled(s)
    return not s.noclip and (cfg.collision or weaponSettings.hasKamikaze(s.weaponMode))
end
local function collide(s,old)
    if not session or session.pendingDetonation then return false end
    if not collisionEnabled(session)then return end
    local dynamics=cfg.aircraftPhysics and cfg.aircraftPhysics.enabled
    local yes,hit
    if dynamics then
        local shape=aircraftPhysics.collisionEnvelope(s,cfg)
        yes,hit=droneCollision.traceAssembly(system,session,vec(old),vec(s.p),old.q,s.q,shape)
    else
        yes,hit=droneCollision.trace(system,session,vec(old),vec(s.p),cfg.radius*100)
    end
    if yes then
        local n={x=hit.Normal.X,y=hit.Normal.Y,z=hit.Normal.Z}
        local scale=flight.horizontal_scale(cfg.speed_preset)
        local speed=math.max(0,-(s.v.x*scale*n.x+s.v.y*scale*n.y+s.v.z*1.5*n.z))
        if weaponSettings.hasKamikaze(session.weaponMode)and droneWeapons.shouldDetonate(session,speed,hit)then
            local pos=hit.Location
            session.pendingDetonation={X=pos.X,Y=pos.Y,Z=pos.Z}
            s.p=meters(pos);s.v={x=0,y=0,z=0}
            return false
        end
        if session.radio and session.radio.lost then session.radio.hit=true end
        if experiments.droneHP then
            droneCombat.impact(session,speed,n.z,impactMultiplier)
        end
        local p=meters(hit.Location)
        local penetrating=droneCollision.isPenetrating(hit)and hit.PenetrationDepth and hit.PenetrationDepth>0
        if penetrating then
            for _,k in ipairs({'x','y','z'}) do p[k]=old[k]+n[k]*hit.PenetrationDepth/100 end
        end
        -- Deliberate slow ground recovery needs the exact safe floor centre:
        -- a gap interrupts its rocking impulses. Ordinary sliding/bouncing
        -- and upright departure retain clearance, so a native zero-Time start
        -- touch cannot pin their tangential movement. No hit is ignored.
        -- Native depenetration above is always retained;
        -- a <=1 mm floor overlap also needs no additional separation (below
        -- the frame's 2 mm pad compliance, including distant-coordinate
        -- roundoff). Deep overlaps and non-floor/legacy contacts keep margin.
        local floorTouch=dynamics
            and s.aircraftPhysics and s.aircraftPhysics.contactRecoveryRequested and n.z>.6
            and(not penetrating or hit.PenetrationDepth<=.1)
        if not floorTouch then
            for _,k in ipairs({'x','y','z'}) do p[k]=p[k]+n[k]*0.002 end
        end
        local contact=dynamics and droneCollision.contact(hit,p,n,hit.AssemblyRadius or cfg.radius)or nil
        flight.collide(s,p,n,cfg.restitution,cfg.surface_friction,cfg.speed_preset,contact)
    end
end
local function attitudeClearance(s)
    if not session then return false end
    if not collisionEnabled(session)then return true end
    if not(cfg.aircraftPhysics and cfg.aircraftPhysics.enabled)then return true end
    return droneCollision.rotationClear(system,session,vec(s.p),aircraftPhysics.collisionEnvelope(s,cfg))
end
local function actionsAllowed(p)
    if not p or not p.focused or p.menu or p.paused or pdaOpen or resourceGuard.level>=2 then return false end
    local controller=session and session.pc or pdaController
    if not valid(controller) or not valid(controller.Pawn) then return false end
    local ok,world=pcall(controller.GetWorld,controller)
    if not ok or not valid(world) then return false end
    if session and (not same(controller.Pawn,session.pawn) or not same(world,session.world)) then return false end
    if not valid(gameplay) then gameplay=StaticFindObject('/Script/Engine.Default__GameplayStatics') end
    if not valid(gameplay) then return false end
    local pausedOK,paused=pcall(gameplay.IsGamePaused,gameplay,controller)
    if not pausedOK or paused then return false end
    -- Our own flight locks native movement; those locks are only a loading or
    -- cutscene guard while the player is still controlling the character.
    if not session then
        local moveOK,moveIgnored=pcall(controller.IsMoveInputIgnored,controller)
        local lookOK,lookIgnored=pcall(controller.IsLookInputIgnored,controller)
        if not moveOK or not lookOK or moveIgnored or lookIgnored then return false end
    end
    return true
end
local function update()
    markStage('local player authority')
    sensorFrame=sensorFrame+1
    local tickNow=clock()
    local current=contextBarrier(tickNow)
    if not session and teleportGuard.watching() then teleportGuard.recover(current,tickNow,droneCollision.teleport,log) end
    if not current then return end
    if session and session.radio and session.radio.model and not session.radio.model:current(session,session.experimentEpoch)then
        abandonContext('experimental session epoch retired',current);return
    end
    if session and thermalDiagnostics:pending()then
        thermalDiagnostics:step(session,current,sensorFrame)
    end
    if achievementsReady then achievementsRecovery:update(tickNow)end
    markStage('menu commands')
    environment(tickNow)
    markStage('PDA and settings')
    updatePDA(tickNow)
    markStage('visual recovery and grenades')
    local currentWorld=current.world
    visualGuard.updateRecovery(tickNow,currentWorld,pdaController)
    -- Released grenades keep their game-time fuse after the pilot leaves FPV.
    -- They share this one game-thread callback rather than owning a Lua worker.
    droneWeapons.update(tickNow,gameplay,log,currentWorld)
    markStage('external menu input locks')
    externalMenu:update(session and session.pc or pdaController)
    markStage('resource polling')
    resourceGuard:update(tickNow,session~=nil)
    if not session and type(prewarmScan)=='function'then
        markStage('scanner icon prewarm')
        prewarmScan(current,tickNow)
    end
    -- Reductions must precede vision/streaming work and the hard reserve exit.
    -- The selected setting is retained while the reporter's reserve latch holds.
    if session then
        markStage('world distance')
        local updating=session
        local function currentFlight()return session==updating and ownerEpoch.current==current end
        local sample=resourceGuard.sample
        local selected=distanceSelection
        if updating.distanceSettle and tickNow<updating.distanceSettle then
            selected=updating.distanceAppliedRequest
        else
            updating.distanceAppliedRequest=selected;updating.distanceSettle=nil
        end
        local ok,result,distanceReason=pcall(worldDistance.update,updating,system,selected,log,tickNow,resourceGuard.streamingLimited~=false,sample,resourceGuard.level>=2,currentFlight)
        if not currentFlight()or distanceReason=='owner_retired'then return end
        if not ok then
            -- A transient streaming exception must not tear down the camera.
            -- Leave hard pressure and repeated failures to normal emergency recovery.
            updating.distanceFailures=(updating.distanceFailures or 0)+1
            log('FPV distance: update failed at index '..selected..': '..tostring(result))
            if resourceGuard.level>=2 or updating.distanceFailures>=3 then error(result,0)end
        else
            updating.distanceFailures=nil
        end
        markStage('aerial landscape')
        local admit=ok and resourceGuard.level<2 and sample and sample.known==true
            and type(sample.ram)=='number'and sample.ram>=256 and type(sample.commit)=='number'and sample.commit>=512
        aerialLandscape.update(updating,system,current.world,tickNow,admit,currentFlight,log,selected)
        if not currentFlight()then return end
    end
    worldDistance.publishFeedback(root,session,distanceSelection,tickNow)
    markStage('vision prewarm')
    if resourceGuard.level>=2 then
        pendingEntry=false;clearWarmVision()
    end
    if session and resourceGuard.level>=2 then exit('resource pressure: '..(resourceGuard.reason or 'critical resource pressure'));return end
    if session and session.thermalExitReason then
        local retiring=session
        local cleanupWorld=gameplay:GetTimeSeconds(retiring.pc);local cleanupReal=clock()
        local cleanupDelta=retiring.freezeOwned and(cleanupReal-retiring.thermalCleanupRealTime)
            or(cleanupWorld-retiring.thermalCleanupWorldTime)
        retiring.thermalCleanupWorldTime=cleanupWorld;retiring.thermalCleanupRealTime=cleanupReal
        -- Each cleanup tick has its own baseline: accumulated paused flight
        -- time is not a stall, but an actual new gap/reset still retires it.
        if cleanupDelta<0 then exit('world time reset');return end
        if cleanupDelta>1 then exit('frame stall over one second during thermal cleanup');return end
        vision.pump(retiring,tickNow)
        updateThermalRenderOrder(retiring)
        local status=vision.nativeStatus(retiring)
        if not vision.pendingExit(retiring)then
            retiring.thermalExitComplete=true;exit(retiring.thermalExitReason)
        elseif status and(status.state=='debt'or status.state=='unavailable')then
            log('Native thermal cleanup blocked: '..tostring(status.reason or status.state)..'; returning control with retained debt')
            vision.abandon(retiring);retiring.thermalExitComplete=true;exit(retiring.thermalExitReason)
        end
        return -- no new input/flight/battery/weapon actions while cleanup owns the view
    end
    markStage('god mode')
    if not session then
        -- Share idle preparation: at most one inert observer registration per
        -- existing tick, so camera hooks do not join the first flight's work.
        local prepare=sensorFrame%2==0 and visualGuard.prepareHooks or playerGuard.prepareHooks
        if prepare then prepare()end
    end
    -- Console commands and controller discovery are comparatively expensive.
    -- Poll slowly and godMode applies only on an actual option/pawn change.
    if not nextGodUpdate or tickNow>=nextGodUpdate then
        -- The receiving proxy owns the damage flag for this whole flight.
        -- Apply menu changes after its teardown, before returning control.
        if not (session and(session.npcAnchor or(session.combat and session.combat.proxy))) then
            local activeController=session and session.pc or pdaController
            local activePawn=valid(activeController) and activeController.Pawn or nil
            godMode.update(godState,activePawn,options.god,activeController,helpers.GetKismetSystemLibrary())
        end
        nextGodUpdate=tickNow+0.25
    end
    markStage('input and actions')
    local actionPacket,actionReason=readActions()
    markStage('controller sample')
    local p,inputReason,inputSample=packet(actionPacket)
    if p and pdaOpen then
        local held={};for k,v in pairs(p)do held[k]=v end
        held.menu=true;p=held
    end
    markStage('action eligibility')
    local allowed=actionsAllowed(p)
    -- An expired action exchange is not a physical release when this callback's
    -- independently fresh controller packet still witnesses the owned switch.
    actionPacket=heldActions:pilotContinuity(actionPacket,p,actionReason,
        session and session.pilotHoldOwned,actionModes.pilot,pilot.keys[2])
    local suspended=false
    if session and p and p.staleInput and actionPacket and actionPacket.ready and actionPacket.focused and actionPacket.active then
        local current={};for k,v in pairs(p)do current[k]=v end
        current.focused=true;current.paused=false
        suspended=actionsAllowed(current)
    end
    local pilotPause=session and session.pilotHoldOwned and p and p.connected==true and not p.staleInput
        and(p.menu or p.paused or not p.focused or actionPacket and actionPacket.active==false)
    markStage('action dispatch')
    local held=heldActions:update(actionPacket,allowed,tickNow,actionModes,pilot.keys,suspended,
        session and p and (p.menu or p.paused),pilotPause)
    if actionPacket and actionPacket.ready then actionChannelSeen=true end
    if actionPacket and actionPacket.focused and allowed and lastActionAllowed then
        if actionPacket.pilot and actionModes.pilot==0 and pilot.keys[2]~=0 then request=true end
        if actionPacket.reset and actionModes.reset==0 and pilot.keys[3]~=0 and session then resetRequested=true end
        if actionPacket.collect and actionModes.collect==0 and pilot.keys[4]~=0 then executeCommand('FPVCollectArtifact') end
        if actionPacket.flashlight and features.flashlightEnabled and actionModes.flashlight==0 and pilot.keys[5]~=0 and session then droneFlashlight.toggle(session,gameplay,log)end
        if actionPacket.cameraDown and actionModes.cameraDown==0 and pilot.keys[6]~=0 and session then setCameraDown('toggle')end
        if actionPacket.grenadeDrop and actionModes.grenadeDrop==0 and pilot.keys[7]~=0 and session then dropGrenade()end
        if actionPacket.vision and actionModes.vision==0 and pilot.keys[8]~=0 and session then setVisionEnabled('toggle')end
    elseif not actionChannelSeen and allowed then
        -- Compatibility with old helpers: callbacks are consumed only after
        -- probing the new channel, so its first packet cannot duplicate a VK.
        if legacyActions[2]and actionModes.pilot==0 then request=true end
        if legacyActions[3]and actionModes.reset==0 and session then resetRequested=true end
        if legacyActions[4]and actionModes.collect==0 then executeCommand('FPVCollectArtifact') end
        if legacyActions[5] and features.flashlightEnabled and actionModes.flashlight==0 and session then droneFlashlight.toggle(session,gameplay,log)end
        if legacyActions[6] and actionModes.cameraDown==0 and session then setCameraDown('toggle')end
        if legacyActions[7] and actionModes.grenadeDrop==0 and session then dropGrenade()end
        if legacyActions[8] and actionModes.vision==0 and session then setVisionEnabled('toggle')end
    end
    if held.pressed.pilot and allowed then
        if session then session.pilotHoldOwned=true
        else request=true;pilotHoldPending=true end
    elseif held.released.pilot then
        if pilotHoldPending then pendingEntry=false;request=false;pilotHoldPending=false end
        if session and session.pilotHoldOwned then
            -- This reducer edge can mean physical release or lost action
            -- eligibility. Reuse this callback's snapshots; never poll an
            -- input/native source again or change the existing hold policy.
            local binding=pilot.keys[2]
            local axis=type(binding)=='number'and binding>=3001 and binding<=3024 and p and p.axes
                and p.axes[math.floor((binding-3001)/3)+1]or nil
            log(string.format('Pilot hold ended: allowed=%s action_ready=%s action_focused=%s action_active=%s source_mask=%s pilot_held=%s input_present=%s input_focused=%s input_menu=%s input_paused=%s input_stale=%s mode=%s binding=%s axis=%s input_reason=%s seq_age_ms=%.3f action_reason=%s',
                tostring(allowed),tostring(actionPacket and actionPacket.ready),tostring(actionPacket and actionPacket.focused),
                tostring(actionPacket and actionPacket.active),tostring(actionPacket and actionPacket.sourceHeld),
                tostring(actionPacket and actionPacket.pilotHeld),tostring(p~=nil),tostring(p and p.focused),
                tostring(p and p.menu),tostring(p and p.paused),tostring(p and p.staleInput),
                tostring(actionModes.pilot),tostring(binding),tostring(axis),tostring(inputReason),math.max(0,tickNow-lastChange)*1000,tostring(actionReason)))
            exit('pilot button released')
        end
    end
    if held.pulse.collect and allowed then executeCommand('FPVCollectArtifact')end
    if held.pulse.grenadeDrop and allowed and session then dropGrenade()end
    legacyActions={};lastActionAllowed=allowed
    local legacyToggle=cfg.toggle_button>0
    if legacyToggle then
        for _,code in ipairs(pilot.keys)do
            if code==1000+cfg.toggle_button then legacyToggle=false;break end
        end
    end
    if legacyToggle and p then
        local down=(p.buttons & (1 << (cfg.toggle_button-1)))~=0
        if legacyButtonPrimed and allowed and down and not lastButton then request=true end
        lastButton=down;legacyButtonPrimed=true
    else lastButton=false;legacyButtonPrimed=false end
    if not allowed then resetRequested=false end
    if request then
        request=false
        if allowed then
            if session then exit('toggle')
            elseif pendingEntry then pendingEntry=false
            else enter(p) end
        else pendingEntry=false;log('Start input bridge / focus game / check USB.') end
    elseif pendingEntry then
        if not p or not p.focused or p.menu or pdaOpen then pendingEntry=false
        else enter(p)end
    end
    if not session and not pendingEntry then
        pilotHoldPending=false
        if warmController and warmResult~=true then clearWarmVision()end
    end
    if not session then resetRequested=false;return end
    if session.thermalExitReason then return end -- a toggle/settings callback may have begun cleanup in THIS tick
    markStage('flight ownership and teleports')
    updateHeldActions(held)
    local s=session
    if s.mode~=cfg.flight_mode then exit('flight mode changed; re-enter FPV');return end
    if not p then
        -- One exit diagnostic from the snapshots already read this callback;
        -- freshness leases and the public return reason remain unchanged.
        log(string.format('Input rejected: reason=%s seq=%s device=%s last_device=%s post_reload_calibration_device=%s connected=%s packet_epoch_ms=%s seq_age_ms=%.3f action_ready=%s action_focused=%s action_active=%s',
            tostring(inputReason),tostring(inputSample and inputSample.seq),tostring(inputSample and inputSample.device),
            tostring(lastPacket and lastPacket.device),tostring(calibrationDevice),tostring(inputSample and inputSample.connected),
            tostring(inputSample and inputSample.time),math.max(0,tickNow-lastChange)*1000,
            tostring(actionPacket and actionPacket.ready),tostring(actionPacket and actionPacket.focused),tostring(actionPacket and actionPacket.active)))
        exit('controller disconnected or stale input');return
    end
    if not valid(s.pc) or not valid(s.pawn) or not valid(s.camera) or not valid(s.world) then
        exit('world changed');return
    end
    if not same(s.pc.Pawn,s.pawn) or not same(s.pc:GetWorld(),s.world) then exit('pawn/world changed');return end
    local healthOK,hp=pcall(function()return s.pawn:GetHP()end)
    if healthOK and type(hp)=='number'and hp<=0 then exit('player died');return end
    local destination=teleportGuard.update(s)
    if destination then
        teleportGuard.handoff(s,destination)
        exit('external teleport: control returned at game destination');return
    end
    if gameplay:IsGamePaused(s.pc) and not p.menu and not p.paused then exit('pause/menu');return end
    markStage('flight movement and time')
    local wasFrozen=s.freezeOwned
    worldFreeze.set(s,options.freeze,gameplay)
    if valid(s.hud) and s.hud.bShowHUD then s.hud.bShowHUD=false end
    if not valid(s.movement) then exit('character movement unavailable');return end
    -- Game scripts may request falling even though player input is disabled.
    if s.movement.MovementMode~=0 then
        if not s.movementOverrideLogged then
            log('Holding character: game changed movement mode to '..tostring(s.movement.MovementMode))
            s.movementOverrideLogged=true
        end
        s.movement:StopMovementImmediately()
        s.movement:DisableMovement()
    end
    if s.movement:IsComponentTickEnabled()~=s.previousMovementTick then
        s.movement:SetComponentTickEnabled(s.previousMovementTick)
    end
    local now=gameplay:GetTimeSeconds(s.pc)
    local realNow=clock()
    local dt=(s.freezeOwned or wasFrozen) and (realNow-s.lastRealTime) or (now-s.lastWorldTime)
    s.lastWorldTime=now;s.lastRealTime=realNow
    dt=environmentGuard.delta(s,dt,realNow)
    local inputPaused
    dt,inputPaused=focusGuard.delta(s,p,dt)
    s.inputPaused=inputPaused
    if held.reset and not inputPaused and controlAvailable(s)then
        resetRequested=true;dt=0
    end
    if dt<0 then exit('world time reset');return end
    if dt>1 and not inputPaused then
        -- Streaming may block a game frame while the controller helper keeps
        -- publishing fresh input. Ownership/input checks above still apply;
        -- discard the elapsed gap instead of integrating stale flight time.
        log(string.format('Flight resumed after %.3fs frame stall; elapsed movement discarded',dt))
        dt=0
    end
    if dt>0 and not inputPaused then cameraUpdates=cameraUpdates+1;cameraTime=cameraTime+dt;cameraGap=math.max(cameraGap,dt) end
    if dt>0.1 and not inputPaused and (not s.nextStallLog or clock()>=s.nextStallLog) then
        log(string.format('Long frame %.3fs; speed=%gx; Acro rotation catches up',dt,cfg.speed_preset))
        s.nextStallLog=clock()+10
    end
    -- The world clock reports the entry callback cost on its NEXT tick.
    -- Do not replay a quarter second of stick input on the first visible frame.
    if s.presentationFrame and sensorFrame>s.presentationFrame then
        s.presentationFrame=nil
        if dt>.05 and dt<=1 then dt=math.min(dt,1/60)end
    end
    if resetRequested and not inputPaused then
        resetRequested=false
        if controlAvailable(s)then
            local previous=s.flight
            s.flight=flight.new(s.origin,s.startYaw);s.flight.battery=s.battery
            aircraftPhysics.carryWear(previous,s.flight)
            -- Recentring does not restart a recoverable link's dwell/burst
            -- schedule. It belongs to this session/epoch.
            if not(s.radio and s.radio.experimental)then s.radio=nil end
            s.cameraDirty=true
        end
    end
    local u=input.controls(p,cfg,calibration)
    local wasLost=s.radio and s.radio.lost
    markStage('experimental world and signal')
    local experimentalDelta=inputPaused and 0 or math.max(0,math.min(dt,0.1))
    local modelDelta=inputPaused and 0 or math.max(0,math.min(dt,1))
    -- Apply the damage master before collision/hazard work can consume hits
    -- queued under the previous option value, including an OFF->ON change.
    droneCombat.configure(s,combatOptions(s))
    if s.wind then
        s.windSample=s.wind:update(modelDelta)
        cfg.aircraftPhysics=cfg.aircraftPhysics or{enabled=false}
        cfg.aircraftPhysics.wind=s.windSample -- world axes, metres/second
    end
    local priorPosition={X=s.flight.p.x*100,Y=s.flight.p.y*100,Z=s.flight.p.z*100}
    markStage('artifact pickup')
    experimentalWorld:pollPickup(s,experimentalDelta)
    markStage('world observations')
    local readings=experimentalWorld:update(s,observationOptions,experimentalDelta,realNow)
    markStage('radio signal')
    local separateLink=cfg.experiments and cfg.experiments.link and cfg.experiments.link.enabled
    local sources={obstacles=radioObstacles.update(s,system,(radioSettings.enabled or separateLink)and experiments.obstacles,realNow,log,playerDouble.radioActor),
        anomalyEnabled=experiments.anomalyInterference,anomaly=readings.anomalyInterference or 0,
        experiment=cfg.experiments and cfg.experiments.link,epoch=s.experimentEpoch}
    s.experimentOptions=experiments
    local radio=radioLink.update(s,radioSettings,modelDelta,sources)
    if not radio then abandonContext('experimental link epoch retired',current);return end
    if not controlAvailable(s)then u={roll=0,pitch=0,yaw=0,throttle=cfg.flight_mode=='3d' and 0.5 or 0} end
    if not inputPaused then s.throttle=cfg.flight_mode=='3d' and (u.throttle*2-1) or u.throttle end
    if dt>0 and not inputPaused then s.flightSeconds=(s.flightSeconds or 0)+math.min(dt,1) end
    markStage('physics and collision traces')
    if dt>0 and not inputPaused then
        droneCollision.beginFrame(s,math.floor((s.flight.accumulator+math.min(dt,0.1)+1e-12)/cfg.step))
        flight.advance(s.flight,u,cfg,dt,collide,attitudeClearance)
    end
    markStage('post-movement hazards and combat')
    local function finishKamikaze(position)
        s.pendingDetonation=nil
        -- The hidden player can still be the drone's NPC target. Return it
        -- before the engine collects nearby actors, keeping the flight guards
        -- until normal exit. Never resolve an impact at a failed proxy return.
        local body=(s.combat and s.combat.proxy) or s.npcAnchor
        if body then
            local ok,home=pcall(function()
                if not same(s.pc.Pawn,s.pawn) or (body.pawn and not same(body.pawn,s.pawn))then return false end
                local target=body.position
                s.pawn:SetActorEnableCollision(false)
                droneCollision.teleport(s.pawn,target)
                local at=s.pawn:K2_GetActorLocation()
                return (at.X-target.X)^2+(at.Y-target.Y)^2+(at.Z-target.Z)^2<=4
            end)
            if not ok or not home then exit('player return failed before impact');return end
            body.returnedHome=true
        end
        local fired,code=droneWeapons.detonate(s,position,gameplay,log)
        exit(fired and 'kamikaze impact' or ('kamikaze payload unavailable: '..tostring(code)))
    end
    if s.pendingDetonation then return finishKamikaze(s.pendingDetonation) end
    if s.battery and s.battery.enabled and s.battery.depleted then
        if not s.batteryReported then log('Battery depleted: motors stopped; returning control after emergency fall');s.batteryReported=true end
        if s.battery.emptySeconds>=3 then exit('battery depleted');return end
    end
    -- Hazards use this frame's actual movement segment, and the hit proxy moves
    -- to the completed flight position before checking incoming attack damage.
    readings=experimentalWorld:hazards(s,experiments,experimentalDelta,priorPosition)
    droneCombat.update(s,combatOptions(s),experimentalDelta,realNow)
    if playerGuard.radiationDamage then
        local amount=playerGuard.radiationDamage(s,experiments,experimentalDelta)
        if amount>0 then droneCombat.damage(s,amount,'radiation')end
    end
    if experiments.anomalyDamage and (readings.anomalyDamageAmount or 0)>0 then
        droneCombat.damage(s,readings.anomalyDamageAmount,'anomaly')
    end
    sources.anomaly=readings.anomalyInterference or 0
    s.noiseStyle=anomalyNoise.style(experiments.style,anomalyStyle,experiments.anomalyInterference and sources.anomaly>0)
    -- Check boundary crossings in this frame as well, without advancing the fall timer twice.
    if s.combat and s.combat.broken then
        if weaponSettings.hasKamikaze(s.weaponMode) and s.weapons and not s.weapons.attempted then
            return finishKamikaze(vec(s.flight.p))
        end
        radioLink.lose(s,'destroyed')
    end
    radio=radioLink.update(s,radioSettings,0,sources)
    if not radio then abandonContext('experimental link epoch retired',current);return end
    if radio.lost and not wasLost then
        log('Simulated signal lost; motors off, emergency fall.')
        -- Observed sources explain an intentional simulated-link retirement;
        -- no extra collision query or engine lookup is needed for this line.
        local point,origin=s.flight.p,s.origin
        local distance=math.sqrt((point.x-origin.x)^2+(point.y-origin.y)^2+(point.z-origin.z)^2)
        log(string.format('Signal loss context: reason=%s distance_m=%.3f configured_range_m=%.3f enabled=%s attenuation=%.3f obstacle=%.3f anomaly_enabled=%s anomaly=%.3f separate=%s rssi=%.3f control_lost=%s video_lost=%s',
            tostring(radio.reason),distance,radioSettings.range,tostring(radioSettings.enabled),radioSettings.attenuation,
            sources.obstacles,tostring(sources.anomalyEnabled),sources.anomaly,tostring(separateLink==true),radio.rssi,
            tostring(radio.controlLost),tostring(radio.videoLost)))
    end
    if radioLink.finished(s) then exit(radio.reason=='destroyed' and 'drone destroyed' or 'simulated signal loss');return end
    if not inputPaused and (not s.nextFlightLog or clock()>=s.nextFlightLog) then
        log(string.format('Flight speed=%gx yaw_input=%.3f yaw_rate=%.1fdeg/s dt=%.3fs',
            cfg.speed_preset,u.yaw,math.deg(s.flight.omega.z),dt))
        s.nextFlightLog=clock()+5
    end
    local pos=s.flight.p
    if not radio.enabled and cfg.max_distance>0 and (pos.x-s.origin.x)^2+(pos.y-s.origin.y)^2+(pos.z-s.origin.z)^2>cfg.max_distance^2 then
        exit('configured distance limit reached');return
    end
    markStage('camera preparation')
    applyCameraEffects(s)
    markStage('camera transform')
    -- Callbacks can share a world-time sample, and menus/focus hold physics.
    -- Do not dirty the camera's scene transform when no flight/tilt change occurred.
    if (dt>0 and not inputPaused) or s.cameraDirty or s.appliedCameraTilt~=cfg.camera_tilt then
        local view=flight.camera_sample(s.flight,cfg.step)
        local rotation=flight.camera_rotation(view,cfg.camera_tilt,s.cameraDown)
        cameraMoveNoSweep(s.camera,vec(flight.camera_position(view,s.cameraDown,cfg.radius)),rotation)
        s.cameraDirty=false;s.appliedCameraTilt=cfg.camera_tilt
    end
    -- Weather/region scripts can replace the view target without ending FPV.
    if not same(s.pc:GetViewTarget(),s.camera) then s.pc:SetViewTargetWithBlend(s.camera,0,0,0,false) end
    markStage('player exposure and audio')
    playerGuard.suppress(s)
    if not s.nextPlayerGuard or realNow>=s.nextPlayerGuard then
        playerGuard.update(s)
        playerUI.update(s,realNow,gameplay,p.menu)
        regionalFog.update(s,realNow,selectedWeather=='Clearly')
        s.nextPlayerGuard=realNow+0.1
    else
        playerUI.suppress(s,realNow)
    end
    markStage('camera effects')
    visualGuard.update(s,realNow,system,options.npcs,selectedWeather=='Clearly')
    markStage('sensor vision')
    local sensorOK,sensorError=pcall(vision.update,s,realNow)
    if not sensorOK then vision.restore(s);log('Vision disabled after error: '..tostring(sensorError))end
    if sensorOK and vision.useCompatibleMode then vision.useCompatibleMode(s,activeVisionMode(s))end
    updateThermalRenderOrder(s)
    markStage('telemetry publication')
    publishTelemetry(realNow,s)
    markStage('scanner overlay')
    publishScan(realNow,s)
    if playerVisibility.pending(s)or not s.nextVisibilityUpdate or realNow>=s.nextVisibilityUpdate then
        markStage('equipment visibility')
        playerVisibility.update(s,realNow,4)
        if not playerVisibility.pending(s)then s.nextVisibilityUpdate=realNow+0.1 end
    end
    markStage('world particles')
    fpvParticles.update(s,realNow,root,log)
    if droneWeapons.prepare then
        markStage('weapon preparation')
        droneWeapons.prepare(s,gameplay,log,not inputPaused and allowed and controlAvailable(s))
    end
    playerDouble.update(s,realNow,cfg.collision and not options.noclip)
    if not (s.combat and s.combat.reactionReady) and ((s.npcAnchor~=nil)~=options.npcs or not s.nextAnchorUpdate or clock()>=s.nextAnchorUpdate) then
        markStage('player streaming anchor')
        npcAnchor.update(s,options.npcs,vec(pos),log,function()
            return session==s and not s.thermalExitReason and ownerContext.same(s.ownerContext,ownerEpoch.current)
        end)
        if s.npcAnchor and s.npcAnchor.perception and not s.anchorPerceptionIdentity then
            s.anchorPerceptionIdentity=ownerContext.identity(s.npcAnchor.perception)
        end
        s.nextAnchorUpdate=clock()+0.05
    end
end
for _,vk in ipairs(pilotSettings.legacy_keys) do
    local code=vk
    -- The helper owns universal edges. Native callbacks serve old helper builds
    -- only, using their stable native key allowlist. They never invoke actions
    -- directly from an unknown UI/focus state.
    pcall(RegisterKeyBind,code,function()
        for action=2,7 do if code==pilot.keys[action] then legacyActions[action]=true end end
    end)
end
-- One game-thread callback renews itself. No concurrent Lua worker/collector.
local nextIdleUpdate=0
local perfNext,perfTotal,perfMax,perfCount=0,0,0,0
local nextSlowFrameLog=0
local schedulerGap={count=0,total=0,max=0}
-- EngineTick is required: this UE4SS build's ProcessEvent dispatcher can run
-- Lua on async loading workers. Runtime preflight requires the EngineTick hook
-- enabled; the portable installer preserves ProcessEvent and other INI values.
local scheduler=dofile(here..'scheduler.lua').new(ExecuteInGameThread,clock,log)
local function pump()
    -- Measure before the character-mode throttle. This records delays between
    -- game-thread dispatches, separately from the time spent in our Lua work.
    local dispatched=clock()
    if schedulerGap.previous and dispatched>=schedulerGap.previous then
        local ms=(dispatched-schedulerGap.previous)*1000
        schedulerGap.count=schedulerGap.count+1
        schedulerGap.total=schedulerGap.total+ms;schedulerGap.max=math.max(schedulerGap.max,ms)
    end
    schedulerGap.previous=dispatched
    if not session and not request and not pendingEntry and next(legacyActions)==nil then
        local now=clock();if now<nextIdleUpdate then return false end
        nextIdleUpdate=now+((teleportGuard.watching()or visualGuard.recoveryActive()or (pdaOpen and pda.active))and .01 or .05)
    end
    stage='game thread'
        local started=clock()
        for name in pairs(stageFrame)do stageFrame[name]=nil end
        stageStats=stageStats or {};stageStarted=started
        diagnosticEngineTick=true -- only this actual EngineTick pump owns scope
        local ok,err=xpcall(function()
            update()
            markStage('audio publication')
            publishAudio(clock(),session~=nil and not session.inputPaused,session and session.flight and session.flight.thrust or 0,cfg.gravity*cfg.thrust_to_weight)
        end,debug.traceback)
        diagnosticEngineTick=false -- also reset after any thrown update
        if not ok then
            log(tostring(err))
            local current=ownerContext.capture(localController:get(clock()))
            if ownerContext.same(ownerEpoch.current,current)then pcall(externalMenu.restore)
            else pcall(abandonContext,'error during player context transition',current)end
            local restored,restoreError=pcall(exit,'error; see UE4SS.log')
            if not restored then log('Emergency restore: '..tostring(restoreError)) end
        end
        markStage('callback complete');stageStarted=nil
        local elapsed=(clock()-started)*1000
        perfTotal=perfTotal+elapsed;perfMax=math.max(perfMax,elapsed);perfCount=perfCount+1
        if elapsed>50 and clock()>=nextSlowFrameLog then
            nextSlowFrameLog=clock()+1
            local worst={}
            for name,ms in pairs(stageFrame)do
                for index=1,3 do
                    if not worst[index]or ms>worst[index].ms then
                        table.insert(worst,index,{name=name,ms=ms});if #worst>3 then table.remove(worst)end;break
                    end
                end
            end
            local values={};for _,metric in ipairs(worst)do values[#values+1]=string.format('%s:%.3f',metric.name,metric.ms)end
            local scanner=''
            local scan=session and stageFrame['scanner overlay']and session.scannerPerformance
            if scan then
                local view=scan.viewUpdated and scan.viewBreakdownFresh and scan.viewMs>0 and session.scannerViewPerformance or {}
                scanner=string.format(' | scanner_cost_ms setup=%.3f projection=%.3f geometry=%.3f metadata=%.3f rows=%.3f diagnostics=%.3f view=%.3f publication=%.3f view_update=%d view_breakdown=%d superseded=%d; umg_ms ownership=%.3f icons=%.3f pool=%.3f setters=%.3f',
                    scan.setupMs,scan.projectionMs,scan.geometryMs,scan.metadataMs,scan.rowsMs,scan.diagnosticsMs,scan.viewMs,scan.publicationMs,scan.viewUpdated and 1 or 0,scan.viewBreakdownFresh and 1 or 0,scan.supersededSamples or 0,
                    view.ownershipMs or 0,view.iconsMs or 0,view.poolMs or 0,view.settersMs or 0)
            end
            log(string.format('Slow callback total_ms=%.3f mode=%s stages=%s',elapsed,
                session and(session.thermalExitReason and'thermal_exit'or'flight')or'character',table.concat(values,'; '))..scanner)
        end
        if clock()>=perfNext then
            perfNext=clock()+10
            pcall(function()
                -- Finish serialization before truncating the previous report.
                -- Retained debt has no measured cleanup duration.
                local lines={}
                local function emit(value)lines[#lines+1]=value end
                local function duration(value)
                    return type(value)=='number'and value==value and value>=0 and value<math.huge
                        and string.format('%.3f',value)or'unavailable'
                end
                emit(string.format('mode=%s callbacks=%d callback_avg_ms=%.3f callback_max_ms=%.3f camera_hz=%.1f camera_max_gap_ms=%.1f\n',
                    session and 'fpv' or 'character',perfCount,perfTotal/perfCount,perfMax,cameraTime>0 and cameraUpdates/cameraTime or 0,cameraGap*1000))
                    emit(string.format('scheduler_intervals=%d scheduler_gap_avg_ms=%.3f scheduler_gap_max_ms=%.3f\n',
                        schedulerGap.count,schedulerGap.count>0 and schedulerGap.total/schedulerGap.count or 0,schedulerGap.max))
                    -- Passive counts on the existing ten-second publication.
                    -- Do not collect, traverse the registry, or retain it.
                    local heapOK,heap=pcall(collectgarbage,'count')
                    local refsOK,sequence=pcall(function()return rawlen(debug.getregistry())end)
                    emit('lua_heap_kib='..(heapOK and duration(heap)or'unavailable')..'\n')
                    emit('lua_registry_sequence_length='..(refsOK and duration(sequence)or'unavailable')..'\n')
                    if lastVisionRestore then
                        emit(string.format('last_vision_restore_mode=%d last_vision_restore_ms=%s last_vision_update_max_ms=%s last_vision_restore_ok=%s\n',
                            lastVisionRestore.mode,duration(lastVisionRestore.ms),duration(lastVisionRestore.updateMaxMs),tostring(lastVisionRestore.ok)))
                        if type(lastVisionRestore.stats)=='table'then
                            local names={};for name,value in pairs(lastVisionRestore.stats)do
                                if type(value)=='number'then names[#names+1]=name end
                            end;table.sort(names)
                            for _,name in ipairs(names)do emit(string.format('vision_cleanup_%s=%.3f\n',name,lastVisionRestore.stats[name]))end
                        end
                    end
                    local names={};for name in pairs(stageStats)do names[#names+1]=name end;table.sort(names)
                    for _,name in ipairs(names)do local metric=stageStats[name]
                        emit(string.format('stage=%s calls=%d avg_ms=%.3f max_ms=%.3f\n',name,metric.count,metric.total/metric.count,metric.max))
                    end
                    emit(string.format('controller_discoveries=%d controller_cache_hits=%d controller_rebindings=%d\n',
                        localController.discoveries,localController.cacheHits,localController.rebindings))
                    emit(string.format('input_frame_reads=%d input_frame_parses=%d\n',inputFrameCounts.reads,inputFrameCounts.parses))
                    local resources=resourceGuard.sample
                    if resources then
                        emit(string.format('resource_ram_free_mb=%d resource_commit_free_mb=%d resource_sample_age_s=%.3f\n',
                            resources.ram,resources.commit,math.max(0,clock()-(resources.observed or clock()))))
                    end
                    if renderConfiguration then emit('render_configuration='..renderConfiguration..'\n')end
                    local metrics=session and session.worldExperiments and session.worldExperiments.performance
                    if metrics then for _,key in ipairs({'lookupMs','discoveryMs','refreshMs','hazardsMs','selectionMs'})do
                        if type(metrics[key])=='number' then emit(string.format('world_%s=%.3f\n',key,metrics[key])) end
                    end end
                    local scan=session and session.scannerPerformance
                    if scan then for _,key in ipairs({'setupMs','setupMaxMs','projectionMs','projectionMaxMs','geometryMs','geometryMaxMs','metadataMs','metadataMaxMs','rowsMs','rowsMaxMs','diagnosticsMs','diagnosticsMaxMs','viewMs','viewMaxMs','publicationMs','publicationMaxMs','totalMs','totalMaxMs','supersededSamples','supersededMaxMs','candidates','drawable','metadataActors','rows'})do
                        if type(scan[key])=='number'then emit(string.format('scanner_%s=%.3f\n',key,scan[key]))end
                        if key:match('MaxMs$')then scan[key]=0 end
                    end end
                    local scanView=session and session.scannerViewPerformance
                    if scanView then for _,key in ipairs({'ownershipMs','ownershipMaxMs','iconsMs','iconsMaxMs','poolMs','poolMaxMs','settersMs','settersMaxMs','totalMs','totalMaxMs','supersededSamples','supersededMaxMs'})do
                        local value=scanView[key]
                        if not key:match('MaxMs$')and key~='supersededSamples'and not(scan and scan.viewUpdated and scan.viewBreakdownFresh)then value=0 end
                        if type(value)=='number'then emit(string.format('scanner_view_%s=%.3f\n',key,value))end
                        if key:match('MaxMs$')then scanView[key]=0 end
                    end end
                    local particles=session and session.fpvParticles and session.fpvParticles.performance
                    if particles then for _,key in ipairs({'lookupMs','lookupMaxMs','discoveryMs','discoveryMaxMs','copyMs','copyMaxMs'})do
                        if type(particles[key])=='number'then emit(string.format('particles_%s=%.3f\n',key,particles[key]))end
                        if key:match('MaxMs$')then particles[key]=0 end
                    end end
                    if session and session.vision then
                        emit(string.format('vision_mode=%d vision_max_ms=%.3f\n',session.vision.mode,session.vision.maxMs or 0))
                        session.vision.maxMs=0
                    end
                local payload=table.concat(lines)
                local f=io.open(root..'performance.txt','w')
                if not f then return end
                local written,writeResult,writeError=pcall(f.write,f,payload)
                local closed,closeResult,closeError=pcall(f.close,f)
                if not written then error(writeResult)end
                if writeResult==nil and writeError then error(writeError)end
                if not closed then error(closeResult)end
                if closeResult==nil and closeError then error(closeError)end
            end)
            perfTotal,perfMax,perfCount=0,0,0
            schedulerGap.count,schedulerGap.total,schedulerGap.max=0,0,0
            stageStats={}
            cameraUpdates,cameraTime,cameraGap=0,0,0
        end
        stage='idle'
    return false
end
local scheduled=scheduler.start(pump,0.004)
log(scheduled and 'Camera scheduler: EngineTick only / one Lua callback per frame / 4 ms minimum' or 'Camera scheduler failed; install runtime settings and see dispatch error above')
log('Loaded. Configure pilot, reset and artifact collection actions in the menu. Input bridge required; physics 240 Hz.')
log('ZoneFPV 0.3.0 RC 4.2: thermal effects initialize during FPV flight.')
