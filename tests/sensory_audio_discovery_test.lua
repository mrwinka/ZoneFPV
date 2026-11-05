-- Real embedded guard + protected existing transport fixture, no native DLL.
local input=assert(io.open('tests/sensory_consumer_test.lua','rb'));local text=input:read('a');input:close()
local finish=assert(text:find("\ntest('actual embedded client",1,true))
local prefix=text:sub(1,finish-1)
local body=[[
local AUDIO='/Game/_STALKER2/Audio/WwiseAudio/Events/DLC-1/AudioScatterer/AS_IronForest/SFX_AS_IronForest_FaradayDetails_2D.SFX_AS_IronForest_FaradayDetails_2D'
local originalAttach=SENSORY_TEST_ATTACH
local observerMode='ready'
SENSORY_TEST_ATTACH=function(f)
 originalAttach(f)
 NotifyOnNewObject=function(class,callback)
  assert(class=='/Script/AkAudio.AkAudioEvent','only exact audio event construction notification')
  if observerMode=='unsupported'then error('notification unavailable')end
  f.notifications=(f.notifications or 0)+1;f.notify=callback
 end
end
local function setup(mode)
 observerMode=mode or 'ready';local f=fixture();local find=StaticFindObject
 f.available=false;f.audioLookups=0
 StaticFindObject=function(path)
  if path==AUDIO then f.audioLookups=f.audioLookups+1;return f.available and f.audioEvent or nil end
  return find(path)
 end
 return f
end
local groups=0
local function check(name,fn)
 local ok,why=pcall(fn)
 io.open,package.loadlib,os.clock,os.remove=realOpen,realLoadlib,realClock,realRemove
 assert(ok,why);groups=groups+1;print('PASS '..name)
end
check('missing optional event does not repeat negative global lookup while exact render pair remains active',function()
 local f=setup();f.update(0)
 for i=1,8 do f.update(i*.5)end
 assert(f.audioLookups==1,'missing optional audio must not trigger repeating half-second StaticFindObject during healthy flight')
 assert(f.native.active and f.native.count==2 and #f.writes==0)
 assert(f.calls['find:CameraManager']==1 and f.calls['find:WeatherController']==1)
 assert(f.notifications==1 and #f.audioStops==0)
end)
check('late exact event notification performs no construction reads and resumes bounded exact Stop',function()
 local f=setup();f.update(0);local count=#f.trace
 f.poison=true;f.notify(f.audioEvent);f.poison=false
 assert(#f.trace==count,'construct notification must queue without any UObject access')
 f.update(.1);assert(#f.audioStops==1 and f.audioLookups==1)
 for i=2,50 do f.update(i*.01+.1)end
 assert(#f.audioStops>=6 and #f.audioStops<=12)
 for _,v in ipairs(f.audioStops)do assert(v.action==0 and v.actor==nil and v.playingID==0 and v.transition==0 and v.curve==4)end
 assert(f.native.active and f.native.count==2 and #f.writes==0)
end)
check('uninitialized outer gets short deferred retries while foreign exact-name or wrong-package candidates reject',function()
 local f=setup();f.update(0)
 local wrong=f.object('wrong',{path=AUDIO,outer=f.object('foreignPackage',{path='/Foreign'},'Package')},'AkAudioEvent')
 local decoy=f.object('decoy',{path='/Foreign/SFX_AS_IronForest_FaradayDetails_2D',outer=f.audioPackage},'AkAudioEvent')
 f.notify(wrong);f.notify(decoy);f.update(.1);assert(#f.audioStops==0)
 f.states[f.audioEvent].fields.outer=nil;f.notify(f.audioEvent);f.update(.2);assert(#f.audioStops==0)
 f.states[f.audioEvent].fields.outer=f.audioPackage;f.update(.3);assert(#f.audioStops==1)
end)
check('notification queue is bounded with overflow using sparse recovery rather than losing a late event',function()
 local f=setup();f.update(0)
 for i=1,30 do f.notify(f.object('other'..i,{path='/Other/'..i},'AkAudioEvent'))end
 assert(#f.s.sensoryGuard.audioQueue==16 and f.s.sensoryGuard.audioOverflow)
 f.update(.1);assert(#f.s.sensoryGuard.audioQueue==14,'one EngineTick handles at most two queued wrappers')
 f.available=true;f.update(1.01);assert(#f.audioStops==1 and f.audioLookups==2)
 assert(#f.s.sensoryGuard.audioQueue==0 and not f.s.sensoryGuard.audioOverflow)
 local expired=setup();expired.update(0);expired.notify(expired.audioEvent);expired.available=true;expired.update(1.01)
 assert(expired.audioLookups==2 and #expired.audioStops==1,'expired notification must enable fresh sparse lookup rather than lose the only late-load signal')
end)
check('same-address changed name or outer never inherits old audio authority',function()
 local f=setup();f.available=true;f.update(0);local before=#f.audioStops
 f.states[f.audioEvent].name='recycled';f.states[f.audioEvent].fields.outer=f.object('foreign',{path='/Foreign'},'Package')
 f.update(.1);assert(#f.audioStops==before)
 f.notify(f.audioEvent);f.update(.2);assert(#f.audioStops==before)
 local old=f.audioEvent;local replacement=f.object('replacement',{path=AUDIO,outer=f.audioPackage,ExecuteAction=f.states[old].fields.ExecuteAction},'AkAudioEvent')
 f.states[replacement].id=f.states[old].id;f.audioEvent=replacement;f.notify(replacement);f.update(.3)
 assert(#f.audioStops==before+1,'new exact notified identity may be captured; stale identity cannot stop audio')
end)
check('abandon and reentry clear queued wrappers and notifications route only to fresh same-module session',function()
 local f=setup();f.update(0);local old=f.s.sensoryGuard;f.notify(f.audioEvent)
 local count=#f.trace;f.poison=true;f.module.abandon(f.s);f.notify(f.audioEvent);f.poison=false
 assert(#f.trace==count and #old.audioQueue==0 and not old.active)
 f.world=f.object('newWorld',{bIsTearingDown=false},'World');f.pawn=f.object('newPawn',{world=f.world},'Pawn')
 f.pcm=f.object('newPCM',{},'PlayerCameraManager');f.pc=f.object('newPC',{world=f.world,Pawn=f.pawn,PlayerCameraManager=f.pcm},'PlayerController')
 f.managerState.fields.PlayerCameraManager=f.pcm;f.weatherStateObject.fields.world=f.world
 f.s={world=f.world,pc=f.pc,pawn=f.pawn,camera=f.object('newCamera',{},'CameraActor')}
 f.update(2);assert(f.s.sensoryGuard~=old and f.notifications==1 and #f.audioStops==0)
 f.notify(f.audioEvent);f.update(2.1);assert(#f.audioStops==1 and #old.audioQueue==0)
end)
check('unavailable class notifications use sparse bounded lookup recovery',function()
 local f=setup('unsupported');f.update(0)
 for i=1,100 do f.update(i*.1+1e-6)end
 assert(f.audioLookups<=5 and f.audioLookups>=4,'fallback negative lookup must back off rather than remain2Hz')
 f.available=true;for i=101,171 do f.update(i*.1+1e-6)end
 assert(#f.audioStops>0 and f.native.active)
end)
check('owner retirement during deferred classification prevents audio and late render authority',function()
 local f=setup();f.update(0);f.notify(f.audioEvent);local fired=false
 f.onHit=function(label)
  if not fired and label=='faradayEvent.GetFullName'then fired=true;f.module.abandon(f.s)end
 end
 f.update(.1);assert(fired and #f.audioStops==0 and f.s.sensoryGuard==nil and not f.native.active)
 local replacement=setup();replacement.available=true;replacement.update(0);local before=#replacement.audioStops
 local changed=false
 replacement.onHit=function(label)
  if not changed and label=='faradayEvent.GetOuter'then
   changed=true;replacement.pcState.fields.Pawn=replacement.object('foreignPawn',{world=replacement.foreignWorld},'Pawn')
  end
 end
 replacement.update(.1)
 assert(changed and #replacement.audioStops==before,'last audio identity getter must not permit Stop after the local pawn changed')
end)
print('PASS sensory audio discovery groups='..groups)
]]
assert(load(prefix..body,'@tests/sensory_consumer_test.lua'))()
