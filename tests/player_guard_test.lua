local guard=dofile('mod/Scripts/player_guard.lua')
guard.nativeGeiger=nil
local writes={}
local function wrote(name) writes[name]=(writes[name] or 0)+1 end
local function audio(id,volume)
 local a={VolumeMultiplier=volume}
 function a:IsValid()return not self.invalid end
 function a:GetAddress()return id end
 function a:SetVolumeMultiplier(v)wrote('audio');self.VolumeMultiplier=v end
 return a
end
local a=audio(1,.7)
local c={percent=.2,tick=true}
function c:IsValid()return true end
function c:GetAddress()return 3 end
function c:GetRadiationPercent()return self.percent end
function c:SetRadiationPercent(v)wrote('percent');self.percent=v end
function c:IsComponentTickEnabled()return self.tick end
function c:SetComponentTickEnabled(v)wrote('tick');self.tick=v end
local p={rad=12,env=2,steps=true,AudioGeiger=a,GeigerCounterComponent=c}
function p:GetRadiation()return self.rad end
function p:ForceSetRadiation(v)wrote('radiation');self.rad=v end
function p:GetCurrentEnvironmentRadiationValue()return self.env end
function p:SetCurrentEnvironmentRadiationValue(v)wrote('environment');self.env=v end
function p:AreFootstepsEnabled()return self.steps end
function p:SetFootstepsEnabled(v)wrote('footsteps');self.steps=v end
p.psy=17;p.bleed=3
p.sleep=60;p.poppy=420
function p:GetCurrentPsyPoints()return self.psy end
function p:SetCurrentPsyPoints(v)self.psy=v end
function p:GetBleeding()return self.bleed end
function p:ForceSetBleeding(v)self.bleed=v end
function p:GetCurrentSleepinessPoints()return self.sleep end
function p:SetCurrentSleepinessPoints(v)wrote('sleep');self.sleep=v end
function p:GetCurrentPoppyFieldSleepiness()return self.poppy end
function p:SetCurrentPoppyFieldSleepiness(v)wrote('poppy');self.poppy=v end
local s={pawn=p}
guard.update(s)
assert(p.rad==0 and p.env==0 and not p.steps and a.VolumeMultiplier==0 and c.percent==0 and not c.tick and p.sleep==0 and p.poppy==0)
for _,name in ipairs({'radiation','environment','footsteps','audio','percent','tick','sleep','poppy'}) do assert(writes[name]==1) end
for _=1,100 do guard.update(s) end
for _,name in ipairs({'radiation','environment','footsteps','audio','percent','tick','sleep','poppy'}) do
 assert(writes[name]==1,'unchanged '..name..' must not repeat its setter')
end
print('PASS 100 stable updates avoid 600 redundant player-state setters')
p.sleep=700;p.poppy=990;p.rad=44;p.env=55
guard.suppress(s)
assert(p.sleep==0 and p.poppy==0 and p.rad==0 and p.env==0,'frame path suppresses exposure and sleep between slower audio updates')
p.psy=80;p.bleed=9;p.rad=50;p.env=60;p.steps=true;a.VolumeMultiplier=1;c.percent=.4;c.tick=true;guard.update(s)
assert(p.rad==0 and p.env==0 and not p.steps and a.VolumeMultiplier==0 and c.percent==0 and not c.tick and p.psy==17 and p.bleed==3)
local b=audio(2,.4);p.AudioGeiger=b;guard.update(s)
assert(a.VolumeMultiplier==.7 and not s.playerGuard.audio[1],'replaced audio must restore immediately')
p.psy=99;p.bleed=10
guard.restore(s)
assert(p.psy==17 and p.bleed==3)
assert(p.sleep==60 and p.poppy==420,'nonzero preflight sleep values restore exactly')
assert(p.rad==12 and p.env==2 and p.steps and a.VolumeMultiplier==.7 and b.VolumeMultiplier==.4 and c.percent==.2 and c.tick)
guard.restore(s)
s.experimentOptions={droneHP=true,radiationDamage=true,radiationEffects=false}
guard.update(s)
assert(p.rad==0 and p.env==2 and not c.tick and b.VolumeMultiplier==0)
assert(guard.radiationDamage(s,s.experimentOptions,.05)==.1)
s.experimentOptions.radiationEffects=true
guard.update(s)
assert(p.rad==12 and c.tick and b.VolumeMultiplier==.4)
s.experimentOptions.radiationDamage=false
s.playerGuard.pendingDose=7
assert(guard.radiationDamage(s,s.experimentOptions,.05)==0)
s.experimentOptions.radiationDamage=true
assert(guard.radiationDamage(s,s.experimentOptions,.05)==.1)
s.playerGuard.pendingDose=7
assert(guard.radiationDamage(s,s.experimentOptions,.05)==7)
s.experimentOptions.radiationEffects=false
guard.update(s)
assert(not c.tick and b.VolumeMultiplier==0)
guard.restore(s)
assert(c.tick and p.rad==12 and p.env==2 and b.VolumeMultiplier==.4)
s.experimentOptions=nil
print('PASS independent radiation toggles, no stale hits, exact exit restoration')
-- A failing optional sound setter must not strand exposure/footstep restoration.
p.rad=0;p.env=0;p.steps=false
guard.update(s)
function b:SetVolumeMultiplier()error('audio destroyed')end
guard.restore(s)
assert(p.rad==0 and p.env==0 and not p.steps and not s.playerGuard)
-- A transient getter failure must still allow the known setter to enforce FPV.
p.rad=9;guard.update(s)
local getRadiation=p.GetRadiation
p.GetRadiation=function()error('temporary getter failure')end
p.rad=10;guard.update(s);assert(p.rad==0)
p.GetRadiation=getRadiation;guard.restore(s);assert(p.rad==9)
-- Pawn replacement restores the captured pawn instead of applying its state to another.
p.rad=11;guard.update(s)
local other={rad=22,GetRadiation=p.GetRadiation,ForceSetRadiation=p.ForceSetRadiation}
s.pawn=other;guard.update(s)
assert(p.rad==11 and other.rad==0)
guard.restore(s);assert(other.rad==22)
print('PASS preflight radiation, replaced audio, tick and footsteps restore independently')
-- A reflected setter is guarded before execution; callbacks never inspect an
-- expired pawn after exit, including when UE4SS unregistration fails.
local oldRegister,oldUnregister=RegisterHook,UnregisterHook
local callbacks,removed,registrations={},0,0
RegisterHook=function(path,fn)
 assert(path=='/Script/Stalker2.Obj:SetCurrentSleepinessPoints' or path=='/Script/Stalker2.Obj:SetCurrentPoppyFieldSleepiness'
  or path=='/Script/Stalker2.Obj:ForceSetRadiation' or path=='/Script/Stalker2.Obj:SetCurrentEnvironmentRadiationValue')
 registrations=registrations+1;callbacks[path]=fn;return 10,11
end
UnregisterHook=function()removed=removed+1 end
function p:IsValid()return true end
function p:GetAddress()return 123 end
local hookClass={IsValid=function()return true end,GetAddress=function()return 10000 end}
local hookWorld={IsValid=function()return true end,GetAddress=function()return 20000 end,
 GetFName=function()return 'guard-world-1'end,GetClass=function()return hookClass end}
function p:GetFName()return self.hookName or'guard-pawn-1'end
function p:GetClass()return hookClass end
function p:GetWorld()return self.hookWorld or hookWorld end
function c:GetFName()return 'guard-geiger-1'end
function c:GetClass()return hookClass end
function c:GetOwner()return p end
s.pawn=p;s.world=hookWorld;p.sleep=77;p.poppy=321
guard.prepareHooks();assert(registrations==1,'idle prewarm registers at most one inert callback')
for _=1,10 do guard.prepareHooks()end
assert(registrations==4,'four static observers register once without any active pawn')
guard.update(s)
local param={value=999,get=function(self)return self.value end,set=function(self,v)self.value=v end}
local callback=callbacks['/Script/Stalker2.Obj:SetCurrentPoppyFieldSleepiness']
callback({get=function()return p end},param)
assert(param.value==0 and #s.playerGuard.hooks==4)
param.value=99;callbacks['/Script/Stalker2.Obj:ForceSetRadiation']({get=function()return p end},param);assert(param.value==0)
local foreign={IsValid=function()return true end,GetAddress=function()return 456 end}
param.value=888;callback({get=function()return foreign end},param);assert(param.value==888)
guard.restore(s)
assert(removed==0 and p.sleep==77 and p.poppy==321,'exit gates callbacks without tearing down/rebuilding native hooks')
callback({get=function()error('expired context must not be read')end},param)
for _=1,3 do
 guard.update(s);assert(registrations==4 and #s.playerGuard.hooks==4,'repeat entry reuses exact process observers')
 param.value=99;callback({get=function()return p end},param);assert(param.value==0)
 guard.restore(s)
end
guard.update(s)
local nameBefore=p.hookName;p.hookName='recycled-same-address'
param.value=91;callback({get=function()return p end},param);assert(param.value==91,'same address with changed full identity receives no suppression')
p.hookName=nameBefore
local foreignWorld={IsValid=function()return true end,GetAddress=function()return 30000 end,
 GetFName=function()return 'guard-world-2'end,GetClass=function()return hookClass end}
p.hookWorld=foreignWorld;param.value=92
callback({get=function()return p end},param);assert(param.value==92,'same pawn in a replaced world receives no suppression')
p.hookWorld=nil
local hookLease=guard.abandon(s)
callback({get=function()error('abandoned context must not be read')end},param)
assert(guard.restoreFresh(hookLease,{pawn=p,world=hookWorld,pawnID=hookLease.pawnID,worldID=hookLease.worldID}))
assert(registrations==4 and removed==0)
RegisterHook,UnregisterHook=oldRegister,oldUnregister
print('PASS four process observers prewarm inertly, reuse across three flights, reject reused identities/worlds and deactivate before restoration/abandonment')
do
 local savedRegister,savedUnregister=RegisterHook,UnregisterHook
 local attempted,uncertainCallbacks=0,{}
 RegisterHook=function(path,fn)
  attempted=attempted+1;uncertainCallbacks[path]=fn
  error('uncertain registration after callback publication')
 end
 UnregisterHook=function()error('inert process observers must not unregister through unknown IDs')end
 local isolated=dofile('mod/Scripts/player_guard.lua');isolated.nativeGeiger=nil
 for _=1,20 do isolated.prepareHooks()end
 assert(attempted==4,'unknown registration may never stack a retry')
 for _,fn in pairs(uncertainCallbacks)do fn({get=function()error('prewarmed callback has no active pawn')end},param)end
 RegisterHook,UnregisterHook=savedRegister,savedUnregister
end
print('PASS uncertain process observer registration is attempted once and inactive callbacks read no context')
s.combat={reactionReady=true};p.bleed=3
guard.update(s);assert(p.bleed==0,'pre-existing bleeding cannot drain the protected receiving proxy')
p.bleed=8;guard.suppress(s);assert(p.bleed==0)
guard.restore(s);assert(p.bleed==3,'original bleeding restores only after returning the player')
s.combat=nil
print('PASS protected receiving proxy suppresses ongoing bleeding and restores its original value')
-- Real Geiger uses Wwise on PlayerEffectsSFXComponent, not AudioGeiger volume.
local actions={}
local geigerEvent={IsValid=function()return true end}
function geigerEvent:ExecuteAction(action,actor,playingId,transition,curve)
    assert(actor==p and playingId==0 and transition==0 and curve==4)
    actions[#actions+1]=action;return 1
end
c.SFXStartEvent=geigerEvent;p.AudioGeiger=nil
s.pawn=p;guard.update(s)
assert(#actions==1 and actions[1]==1 and not c.tick and s.playerGuard.geiger[3].wwisePaused)
for _=1,100 do guard.update(s) end
assert(#actions==1,'stable flight must not stack Wwise pause actions')
guard.restore(s)
assert(#actions==2 and actions[2]==2 and c.tick,'one scoped resume restores the existing player event')
guard.restore(s);assert(#actions==2)
c.SFXStartEvent=nil
print('PASS Wwise Geiger event is paused once on its owner and resumed once after exit, without global audio changes')
local gateArms,gateTicks,gateStops=0,0,0
guard.nativeGeiger={new=function()
 return {arm=function(_,component,pawn)assert(component==c and pawn==p);gateArms=gateArms+1;return true end,
 tick=function()gateTicks=gateTicks+1;return true end,disarm=function()gateStops=gateStops+1 end}
end}
c.SFXStartEvent=geigerEvent
guard.update(s);guard.suppress(s);guard.suppress(s);guard.update(s)
assert(gateArms==1 and gateTicks==2,'component-specific native gate renews each game frame, arms only once')
assert(#actions==2,'native stop must not add a Pause on an already stopped event')
guard.restore(s);assert(gateStops==1 and #actions==2,'native stop must not Resume a loop on exit')
c.SFXStartEvent=nil
guard.nativeGeiger=nil
print('PASS native Geiger gate lifecycle follows the owned component and restores on exit')
guard.nativeGeiger={new=function()
 return {arm=function()return true end,tick=function()return true end,
 poll=function()return false,'injected stop failure' end,disarm=function()end}
end}
c.SFXStartEvent=geigerEvent
guard.update(s);s.playerGuard.geiger[3].nextNativePoll=0
guard.update(s)
assert(not s.playerGuard.geiger[3].nativeReady and s.playerGuard.geiger[3].wwisePaused and actions[3]==1,
 'a late native stop failure must become visible and use the scoped audio fallback')
guard.restore(s);assert(actions[4]==2 and c.tick)
c.SFXStartEvent=nil;guard.nativeGeiger=nil
print('PASS late native Geiger failure is reported and falls back to the owned Wwise event')

local identity=dofile('mod/Scripts/owner_context.lua').identity
local function epochFixture(native)
    local class={IsValid=function()return true end,GetAddress=function()return 900 end}
    local function object(id,name)
        local o={address=id,name=name}
        function o:IsValid()return true end
        function o:HasAnyFlags()return false end
        function o:GetAddress()return self.address end
        function o:GetFName()return self.name end
        function o:GetClass()return class end
        function o:GetOwner()return self.owner end
        return o
    end
    local values={radiation=17,environment=4,footsteps=true,sleep=63,poppy=412,volume=.65,percent=.35,tick=true,writes=0,resumes=0}
    local world=object(910,'World_1')
    local function body()
        local pawn=object(920,'Player_1')
        function pawn:GetWorld()return world end
        local setters={ForceSetRadiation='radiation',SetCurrentEnvironmentRadiationValue='environment',
            SetFootstepsEnabled='footsteps',SetCurrentSleepinessPoints='sleep',SetCurrentPoppyFieldSleepiness='poppy'}
        local getters={GetRadiation='radiation',GetCurrentEnvironmentRadiationValue='environment',
            AreFootstepsEnabled='footsteps',GetCurrentSleepinessPoints='sleep',GetCurrentPoppyFieldSleepiness='poppy'}
        for name,key in pairs(getters)do pawn[name]=function()return values[key]end end
        for name,key in pairs(setters)do pawn[name]=function(_,v)values[key]=v;values.writes=values.writes+1 end end
        return pawn
    end
    local oldPawn,freshPawn=body(),body()
    local function components(pawn)
        local audio=object(930,'Audio_1');audio.owner=pawn
        setmetatable(audio,{__index=function(_,key)if key=='VolumeMultiplier'then return values.volume end end})
        function audio:SetVolumeMultiplier(v)values.volume=v;values.writes=values.writes+1 end
        local counter=object(940,'Geiger_1');counter.owner=pawn
        function counter:GetRadiationPercent()return values.percent end
        function counter:SetRadiationPercent(v)values.percent=v;values.writes=values.writes+1 end
        function counter:IsComponentTickEnabled()return values.tick end
        function counter:SetComponentTickEnabled(v)values.tick=v;values.writes=values.writes+1 end
        local event=object(950,'GeigerEvent')
        function event:ExecuteAction(action,actor)
            assert(identity(actor)==identity(freshPawn))
            if action==2 then values.resumes=values.resumes+1 end
            return 1
        end
        counter.SFXStartEvent=event;pawn.AudioGeiger=audio;pawn.GeigerCounterComponent=counter
        return audio,counter,event
    end
    local oldAudio,oldCounter,oldEvent=components(oldPawn)
    local freshAudio,freshCounter,freshEvent=components(freshPawn)
    local stops=0
    guard.nativeGeiger=native and {new=function()
        return {arm=function()return true end,tick=function()return true end,disarm=function()stops=stops+1 end}
    end}or nil
    local current={pawn=freshPawn,world=world,pawnID=identity(freshPawn),worldID=identity(world)}
    local session={pawn=oldPawn,world=world,ownerContext=current}
    guard.update(session)
    local oldReads=0
    local function poisonOld()
        for _,o in ipairs({oldPawn,oldAudio,oldCounter,oldEvent})do
            for key,value in pairs(o)do if type(value)=='function'then
                o[key]=function()oldReads=oldReads+1;error('retired UObject accessed')end
            end end
            setmetatable(o,{__index=function()oldReads=oldReads+1;error('retired UObject property accessed')end})
        end
    end
    return {session=session,current=current,values=values,poison=poisonOld,freshAudio=freshAudio,freshCounter=freshCounter,
        freshEvent=freshEvent,reads=function()return oldReads end,stops=function()return stops end,object=object}
end
local function scalarLease(value)
    if type(value)=='table'then for key,row in pairs(value)do assert(type(key)=='string'or type(key)=='number');scalarLease(row)end
    else assert(type(value)=='number'or type(value)=='boolean'or type(value)=='string','recovery lease must not hold UObject wrappers/functions')end
end
local fixture=epochFixture(true)
fixture.poison()
local lease=guard.abandon(fixture.session)
scalarLease(lease)
assert(lease and not fixture.session.playerGuard and fixture.reads()==0 and fixture.stops()==1,
    'epoch abandonment disarms native scalar gate without querying retired objects')
assert(guard.restoreFresh(lease,fixture.current))
local values=fixture.values
assert(values.radiation==17 and values.environment==4 and values.footsteps and values.sleep==63 and values.poppy==412
    and values.volume==.65 and values.percent==.35 and values.tick and fixture.reads()==0)
local restoredWrites=values.writes
assert(not guard.restoreFresh(lease,fixture.current)and values.writes==restoredWrites,'fresh recovery consumes its lease once')
guard.abandon(fixture.session)
print('PASS epoch guard abandonment uses no retired UObjects; fresh same-body scalars, audio and Geiger restore once')

fixture=epochFixture(false);lease=guard.abandon(fixture.session)
fixture.freshAudio.name='Audio_Reused';fixture.freshCounter.owner=fixture.object(999,'ForeignPawn')
assert(guard.restoreFresh(lease,fixture.current))
assert(fixture.values.volume==0 and not fixture.values.tick and fixture.values.resumes==0,
    'reused and transferred native components must not receive the former guard restoration')
print('PASS fresh guard recovery rejects recycled component identities and transferred Geiger ownership')

fixture=epochFixture(false);fixture.poison();lease=guard.abandon(fixture.session)
assert(guard.restoreFresh(lease,fixture.current)and fixture.values.resumes==1 and fixture.reads()==0)
assert(not guard.restoreFresh(lease,fixture.current)and fixture.values.resumes==1,'owned Wwise Pause receives only one matching Resume')
print('PASS parked Wwise event resumes only its fresh exact component/event/player association once')

fixture=epochFixture(true);fixture.poison();lease=guard.abandon(fixture.session)
local foreign=setmetatable({pawnID='different pawn',worldID=fixture.current.worldID},{__index=function()error('foreign context must not be inspected')end})
assert(not guard.restoreFresh(lease,foreign)and fixture.reads()==0 and fixture.values.radiation==0)
guard.nativeGeiger=nil
print('PASS foreign-body guard recovery drops scalar lease without native calls')

do
 local savedFind,savedHook,savedDamage=StaticFindObject,RegisterHook,guard.nativeDamage
 local receive,armed,polls,disarmed
 StaticFindObject=function(path)
  local enum=path:match('^/Script/Stalker2%.(EDamage%w+)$')
  if not enum then return end
  local label={ToString=function()return enum..'::Radiation'end}
  return {IsValid=function()return true end,ForEachName=function(_,fn)fn(label,enum=='EDamageSource'and 17 or 4)end}
 end
 RegisterHook=function(path,callback)
  assert(path=='/Script/Stalker2.Obj:ReceiveDamage')
  receive=callback;return 31,32
 end
 guard.nativeDamage={new=function(_,_,source)
  assert(source==17)
  return {
   arm=function(_,pawn)assert(pawn==p);armed=true;return true end,
   update=function()polls=(polls or 0)+1;return {incoming=0}end,
   disarm=function()disarmed=true end
  }
 end}
 guard.update(s);guard.suppress(s);guard.restore(s)
 assert(armed and polls>=2 and disarmed and not receive)
 guard.nativeDamage=nil
 guard.update(s)
 local function hit(pawn,kind)
  local function arg(v)return {value=v,get=function(self)return self.value end,set=function(self,n)self.value=n end}end
  local damage,armor,bleed,chance=arg(100),arg(12),arg(3),arg(.2)
  receive({get=function()return pawn end},damage,arg(kind),armor,arg(0),bleed,chance)
  return damage.value,armor.value,bleed.value,chance.value
 end
 local damage,armor,bleed,chance=hit(p,4)
 assert(damage==0 and armor==0 and bleed==0 and chance==0)
 assert(hit(p,0)==100 and hit(foreign,4)==100)
 p.hookWorld=foreignWorld;assert(hit(p,4)==100);p.hookWorld=nil
 guard.restore(s);assert(hit(p,4)==100)
 StaticFindObject,RegisterHook,guard.nativeDamage=savedFind,savedHook,savedDamage
 print('PASS native radiation lease lifecycle and reflected fallback only protect the current FPV pawn from radiation damage')
end
