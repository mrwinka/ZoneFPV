-- Actual embedded resident lookup + protected UObject/native consumer fixture.
-- Retail names are copied from saved Lua diagnostics, not guessed from UE's
-- usual Class /Package.Asset display. Counts are registry calls, never ms.
local realOpen,realLoadlib,realClock,realRemove,realPrint=io.open,package.loadlib,os.clock,os.remove,print
local path='tests/sensory_consumer_test.lua'
local file=assert(realOpen(path,'rb'));local text=file:read('a');file:close()
local prefix=assert(text:match('^(.-)\ntest%('))
local factory=assert(load(prefix..'\nreturn fixture','@'..path))()
local CNPP='/Game/_Stalker_2/Materials/PostProcess/Archanomaly/MI_Archianomaly_Proto_Inst.MI_Archianomaly_Proto_Inst'
local FARADAY='/Game/_Stalker_2/Materials/PostProcess/Faraday/PPI_Faraday.PPI_Faraday'
local LIBRARY='/Script/Engine.Default__KismetMaterialLibrary'
local passed=0
local function test(name,fn)
 local ok,why=pcall(fn)
 io.open,package.loadlib,os.clock,os.remove,print=realOpen,realLoadlib,realClock,realRemove,realPrint
 assert(ok,why);passed=passed+1;realPrint('PASS '..name)
end
local function retailNames(f)
 local objects={};for object in pairs(f.states)do objects[#objects+1]=object end
 for _,object in ipairs(objects)do object:GetClass()end
 for object,state in pairs(f.states)do
  state.fields.GetFullName=function()
   if state.kind=='Class'and state.name=='AkAudioEventClass'then return 'Object /Script/AkAudio:AkAudioEvent'end
   if state.kind=='Class'and state.name=='PackageClass'then return 'Object /Script/CoreUObject:Package'end
   return 'Object '..(state.fields.path or state.name):gsub('%.',':')
  end
 end
end
test('retail Object package colon display arms exact render pair and reuses registry results',function()
 local f=factory();retailNames(f)
 for i=0,5 do
  f.update(i*.1)
  assert(f.native.active and f.native.count==2,
   'exact StaticFindObject results must not be rejected by retail GetFullName display grammar')
  assert(f.native.consume(f.cnppMID,.8)==0 and f.native.consume(f.faradayMID,.7)==0)
  assert(#f.audioStops==i+1,'exact retail-format audio event retains its scoped Stop')
  f.module.abandon(f.s)
 end
 assert(f.calls['lookup:'..CNPP]==1 and f.calls['lookup:'..FARADAY]==1,
  'valid retail-name assets must cache across fresh entries')
 assert(#f.writes==0)
 realPrint('METRIC entries=6 exact_parent_registry_calls=2 native_pairs=6 WB_writes=0')
end)
test('generic Object audio display still rejects wrong asset class path and outer package',function()
 for _,wrong in ipairs({'class','path','package'})do
  local f=factory();retailNames(f)
  local state=f.states[f.audioEvent]
  if wrong=='class'then
   local c=f.object('wrongClass',{GetFullName=function()return 'Object /Script/Engine:Texture2D'end},'Class')
   state.fields.GetClass=function()return c end
  elseif wrong=='path'then state.fields.path='/Foreign/SFX_AS_IronForest_FaradayDetails_2D.SFX_AS_IronForest_FaradayDetails_2D'
  else f.states[f.audioPackage].fields.path='/ForeignPackage'end
  f.update(0);assert(f.native.active and f.native.count==2 and #f.audioStops==0,
   'retail Object prefix must not weaken exact event class/path/package ownership')
  f.module.abandon(f.s)
 end
end)
test('retirement inside retail audio class getters stops before old asset outer traversal',function()
 for _,where in ipairs({'GetClass','GetFullName'})do
  local f=factory();retailNames(f)
  local state=f.states[f.audioEvent];local class=f.audioEvent:GetClass()
  if where=='GetClass'then
   local calls=0
   state.fields.GetClass=function()
    calls=calls+1;if calls==2 then f.module.abandon(f.s)end
    return class
   end
  else
   f.states[class].fields.GetFullName=function()
    f.module.abandon(f.s);return 'Object /Script/AkAudio:AkAudioEvent'
   end
  end
  f.update(0)
  assert(not f.native.active and not f.s.sensoryGuard and #f.audioStops==0)
  assert(not f.calls['faradayEvent.GetOuter'],
   'retirement during new audio class validation must stop before another old UObject query')
 end
end)
test('same-frame library users share exact lookup despite retail Object script colon display',function()
 local f=factory();retailNames(f)
 local library=f.object('KismetMaterialLibrary',{path=LIBRARY},'KismetMaterialLibrary')
 local state=f.states[library];state.fields.GetFullName=function()return 'Object '..LIBRARY:gsub('%.',':')end
 local find=StaticFindObject;local lookups=0
 StaticFindObject=function(path)if path==LIBRARY then lookups=lookups+1;return library end;return find(path)end
 for i=1,40 do assert(f.module.resident(LIBRARY,i*.001,function()return true end)==library,
  'exact default library lookup must accept its current retail full-name representation')end
 assert(lookups==1,'same-frame collection/camera clients must not repeat the default-library registry lookup')
end)
test('opaque full-name package change still revokes same-address class and leaf cache',function()
 local f=factory();retailNames(f);f.update(0);f.module.abandon(f.s)
 local old=f.cnpp;local state=f.states[old];local address,name=state.id,state.name
 state.fields.path='/ForeignPackage/MI_Archianomaly_Proto_Inst.MI_Archianomaly_Proto_Inst'
 local find=StaticFindObject;local attempts=0
 StaticFindObject=function(path)if path==CNPP then attempts=attempts+1;return nil end;return find(path)end
 f.update(.1)
 assert(state.id==address and state.name==name,'only package changed')
 assert(attempts==1 and f.native.active and f.native.count==1,
  'opaque name mismatch must force exact path lookup and exclude recycled foreign assets')
 assert(f.native.consume(old,.8)==.8 and f.native.consume(f.faradayMID,.7)==0)
 f.module.abandon(f.s)
end)
realPrint('PASS retail lookup format groups '..passed)
