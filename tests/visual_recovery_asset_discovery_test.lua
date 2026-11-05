-- Real visual guard, exact optional recovery assets. No game/native process.
local source=arg[1]or'mod/Scripts/visual_guard.lua'
local PATHS={
 '/Game/GameLite/Resources/CameraShake/CamShakeConcussion.CamShakeConcussion_C',
 '/Game/GameLite/Resources/CameraShake/CamShakeConcussion_2.CamShakeConcussion_2_C',
 '/Game/_STALKER2/Audio/WwiseAudio/Events/Effects/Concussion/SFX_Concussion_Start.SFX_Concussion_Start',
}
local count=0
local function fixture(supported)
 local now,id,poison=0,0,false;local f={notify={},lookups={},stops={},available={}}
 local function access()if poison then f.retiredReads=(f.retiredReads or 0)+1;error('retired/constructor UObject access')end end
 local names={};FName=function(s)names[s]=names[s]or(#names+1);return{GetComparisonIndex=function()return s end}end
 local function object(fields)
  id=id+1;local o=fields or{};o.address=id
  function o:IsValid()access();return not self.invalid end
  function o:GetAddress()access();return self.address end
  function o:GetFName()access();return FName(self.name)end
  function o:GetFullName()access();if self.onFull then self.onFull()end;return self.full end
  function o:GetOuter()access();if self.onOuter then self.onOuter()end;return self.outer end
  function o:GetWorld()access();return self.world end
  return o
 end
 f.object=object
 f.world=object();f.pawn=object({world=f.world});f.cm=object({ModifierList={}})
 function f.cm:StopAllInstancesOfCameraShake(a,immediate)assert(immediate);f.stops[#f.stops+1]={object=a,cm=self}end
 f.pc=object({world=f.world,Pawn=f.pawn,PlayerCameraManager=f.cm})
 for i,path in ipairs(PATHS)do
  local package=path:match('^(.-)%.');local outer=object({name=package,full='Package '..package})
  local a=object({name=path:match('%.([^%.]+)$'),full=(i<=2 and'BlueprintGeneratedClass 'or'AkAudioEvent ')..path,outer=outer})
  function a:ExecuteAction(action,pawn,playing,duration,curve)
   assert(action==0 and pawn==f.pawn and playing==0 and duration==0 and curve==4)
   f.stops[#f.stops+1]={object=self,pawn=pawn};return 1
  end
  f[i]=a
 end
 NotifyOnNewObject=function(class,callback)
  if not supported then error('notification unavailable')end
  assert(class=='/Script/Engine.BlueprintGeneratedClass'or class=='/Script/AkAudio.AkAudioEvent')
  f.notify[class]=callback
 end
 StaticFindObject=function(path)
  access()
  for i,p in ipairs(PATHS)do if p==path then f.lookups[i]=(f.lookups[i]or 0)+1;return f.available[i]and f[i]or nil end end
 end
 FindAllOf=function()return{}end;RegisterHook=nil;LoadAsset=function()error('LoadAsset forbidden')end
 local input=assert(io.open(source,'rb'));local body=input:read('a');input:close()
 f.guard=assert(load(body,'@mod/Scripts/visual_guard.lua'))();f.guard.nativeBridge=nil
 function f.tick(t)now=t;return f.guard.updateRecovery(t,f.world,f.pc)end
 function f.begin(t)now=t;f.s={world=f.world,pc=f.pc,pawn=f.pawn};return f.guard.beginRecovery(f.s,t)end
 function f.event(i)
  poison=true;f.notify[i<=2 and'/Script/Engine.BlueprintGeneratedClass'or'/Script/AkAudio.AkAudioEvent'](f[i]);poison=false
 end
 function f.total()local n=0;for _,v in pairs(f.lookups)do n=n+v end;return n end
 function f.poison(v)poison=v end
 return f
end
local function check(name,fn)fn();count=count+1;print('PASS '..name)end
check('registered missing assets are probed once, staggered, not every recovery second or reentry',function()
 local f=fixture(true);assert(f.begin(0));local previous=f.total()
 for n=1,99 do assert(f.tick(n*.05));local t=f.total();assert(t-previous<=1,'at most one registry lookup per scheduled tick');previous=t end
 assert(f.total()==3,'registered optional misses must not repeat negative global searches at 1Hz')
 assert(not f.tick(5));assert(f.begin(6));for n=1,99 do f.tick(6+n*.05)end
 assert(f.total()==3,'ordinary reentry must not restart the same negative global searches');assert(not f.tick(11))
end)
check('late notifications do zero construction reads and classify at most two per tick',function()
 local f=fixture(true);f.begin(0);for n=1,6 do f.tick(n*.05)end
 for i=1,3 do f.event(i)end
 local before=f.total();f.tick(.4);assert(#f.stops==2,'only two queued assets per tick')
 f.tick(.45);assert(#f.stops==5 and f.total()==before,'exact late audio and both shakes stop without lookup/load')
 assert(not f.tick(5),'late game loads never renew the five-second deadline')
end)
check('inactive load signal permits next recovery discovery without retaining departed wrappers',function()
 local f=fixture(true);f.begin(0);for n=1,99 do f.tick(n*.05)end;f.tick(5)
 for i=1,3 do f.available[i]=true;f.event(i)end
 assert(f.begin(6));for n=1,10 do f.tick(6+n*.05)end
 assert(#f.stops>0 and f.total()==6,'later recovery must find assets loaded while no recovery was active')
end)
check('queue is bounded; wrong package/reused address cannot inherit positive asset scope',function()
 local f=fixture(true);for i=1,3 do f.available[i]=true end;f.begin(0);for n=1,10 do f.tick(n*.05)end
 local old=f[1];old.outer=f.object({name='/Foreign',full='Package /Foreign'});old.full='BlueprintGeneratedClass /Foreign.CamShakeConcussion_C'
 local before=#f.stops;f.tick(.6)
 for i=before+1,#f.stops do assert(f.stops[i].object~=old)end
 for i=1,30 do f.event(1)end
 f.tick(.7);assert(f.total()<=4,'overflow cannot cause a registry burst')
end)
check('unsupported observer uses sparse staggered fallback and still finds later game loads',function()
 local f=fixture(false);f.begin(0);for n=1,99 do if n==25 then for i=1,3 do f.available[i]=true end end;f.tick(n*.05)end
 assert(f.total()<=9 and #f.stops>0,'fallback retains late-load cleanup without three misses each second')
 assert(not f.tick(5))
end)
check('world/controller/pawn retirement cancels before positive cleanup and abandon performs no UObject reads',function()
 local f=fixture(true);for i=1,3 do f.available[i]=true end;f.begin(0);for n=1,10 do f.tick(n*.05)end
 local before=#f.stops;f.pc.Pawn=f.object({world=f.world});assert(not f.tick(.6));assert(#f.stops==before)
 f.pc.Pawn=f.pawn;f.begin(1);f.event(1);f.poison(true);f.guard.abandon(f.s);f.event(2);f.poison(false)
 before=#f.stops;assert(not f.tick(1.1));assert(#f.stops==before)
 f.world=f.object();f.pawn=f.object({world=f.world});f.pc=f.object({world=f.world,Pawn=f.pawn,PlayerCameraManager=f.cm})
 assert(f.begin(2));f.tick(2.1);assert(not f.tick(7))
end)
check('retirement inside classification cannot issue old-camera cleanup',function()
 local f=fixture(true);f.begin(0);for n=1,8 do f.tick(n*.05)end
 f[1].onFull=function()f.guard.abandon(f.s)end;f.event(1)
 local before=#f.stops;assert(not f.tick(.5));assert(#f.stops==before,'classification callback retired receiver lease')
end)
check('cached identity getter retirement stops all later old-asset reads and effect writes',function()
 local f=fixture(true);for i=1,3 do f.available[i]=true end;f.begin(0);for n=1,10 do f.tick(n*.05)end
 local before=#f.stops;f[1].onOuter=function()f.guard.abandon(f.s);f.poison(true)end
 assert(not f.tick(.6));f.poison(false);assert(#f.stops==before,'cached asset getter cannot authorize old camera/audio cleanup');assert((f.retiredReads or 0)==0,'retired cache getter must stop all later old binding accesses')
end)
print('PASS recovery asset discovery '..count..' groups')
