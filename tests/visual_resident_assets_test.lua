-- Actual embedded sensory client and protected-UObject/native-channel model.
-- Measures registry calls, not simulated milliseconds or actual game pixels.
local realOpen,realLoadlib,realClock,realRemove,realPrint=io.open,package.loadlib,os.clock,os.remove,print
local path='tests/sensory_consumer_test.lua'
local file=assert(realOpen(path,'rb'));local text=file:read('a');file:close()
local prefix=assert(text:match('^(.-)\ntest%('))
local factory=assert(load(prefix..'\nreturn fixture','@'..path))()
local CNPP='/Game/_Stalker_2/Materials/PostProcess/Archanomaly/MI_Archianomaly_Proto_Inst.MI_Archianomaly_Proto_Inst'
local FARADAY='/Game/_Stalker_2/Materials/PostProcess/Faraday/PPI_Faraday.PPI_Faraday'
local AUDIO='/Game/_STALKER2/Audio/WwiseAudio/Events/DLC-1/AudioScatterer/AS_IronForest/SFX_AS_IronForest_FaradayDetails_2D.SFX_AS_IronForest_FaradayDetails_2D'
local passed=0;local focus=os.getenv('ZONEFPV_VISUAL_RESIDENT_FOCUS')
local function test(name,fn)
 if focus and not name:find(focus,1,true)then return end
 local ok,why=pcall(fn)
 io.open,package.loadlib,os.clock,os.remove,print=realOpen,realLoadlib,realClock,realRemove,realPrint
 assert(ok,why);passed=passed+1;realPrint('PASS '..name)
end
test('six fresh flights reuse qualified resident assets without six global registry walks',function()
 local f=factory()
 for i=0,5 do
  f.update(i*.1);assert(f.native.active and f.native.count==2)
  assert(f.native.consume(f.cnppMID,.8)==0 and f.native.consume(f.faradayMID,.7)==0)
  f.module.abandon(f.s);assert(not f.native.active and #f.writes==0)
 end
 assert(f.calls['lookup:'..CNPP]==1 and f.calls['lookup:'..FARADAY]==1 and f.calls['lookup:'..AUDIO]==1,
  'fresh flights must reuse resident parent/audio assets instead of repeating registry walks')
 assert(f.calls['find:CameraManager']==6 and f.calls['find:WeatherController']==6,
  'world actors must still be freshly qualified for every flight')
 realPrint('METRIC fresh_entries=6 fixed_asset_registry_lookups=3 baseline=18 WB_writes='..#f.writes)
end)
test('negative optional assets are bounded across reentry and late loading still reaches consumer',function()
 local f=factory();local find=StaticFindObject;local present=false
 StaticFindObject=function(path)
  if(path==FARADAY or path==AUDIO)and not present then
   f.calls['miss:'..path]=(f.calls['miss:'..path]or 0)+1;return nil
  end
  return find(path)
 end
 for i=0,3 do f.update(i*.1);assert(f.native.active and f.native.count==1);f.module.abandon(f.s)end
 assert(f.calls['miss:'..FARADAY]==1 and f.calls['miss:'..AUDIO]==1,'negative registry scans must not restart every entry')
 present=true;f.update(.81)
 assert(f.native.active and f.native.count==2 and f.native.consume(f.faradayMID,.9)==0,
  'bounded negative cache must permit late-loaded exact material')
 assert(#f.audioStops==1,'late-loaded exact event remains independently stopped')
 f.module.restore(f.s)
end)
test('asset identity invalidation forces fresh lookup instead of trusting retained wrapper',function()
 local f=factory();f.update(0);f.module.abandon(f.s)
 local old=f.cnpp;f.states[old].valid=false
 local replacement=f.object('replacementAsset',{path=CNPP},'MaterialInstanceConstant');f.cnpp=replacement
 f.states[f.cnppMID].fields.Parent=replacement
 f.update(.1)
 assert(f.calls['lookup:'..CNPP]==2 and f.native.active and f.native.count==2)
 assert(f.native.consume(f.cnppMID,.9)==0 and #f.writes==0)
 f.module.restore(f.s)
end)
test('same address class and leaf in a foreign package cannot inherit exact asset path',function()
 local f=factory();f.update(0);f.module.abandon(f.s)
 local previous=f.cnpp;local id=f.states[previous].id;local name=f.states[previous].name
 f.states[previous].fields.path='/ForeignPackage/MI_Archianomaly_Proto_Inst.MI_Archianomaly_Proto_Inst'
 local find=StaticFindObject
 StaticFindObject=function(path)
  if path==CNPP then f.calls['missing-original-path']=(f.calls['missing-original-path']or 0)+1;return nil end
  return find(path)
 end
 f.update(.1)
 assert(f.states[previous].id==id and f.states[previous].name==name,'fixture preserves pointer/class/leaf while changing only package')
 assert(f.calls['missing-original-path']==1 and f.native.active and f.native.count==1,
  'asset from changed package must not inherit the cached exact path')
 assert(f.native.consume(f.cnppMID,.8)==.8 and f.native.consume(f.faradayMID,.6)==0,'foreign package effect remains outside exclusion')
 f.module.restore(f.s)
end)
test('stable positive reuse retains identity checks and failed lookup retry',function()
 local f=factory();f.update(0);f.module.abandon(f.s)
 for i=1,5 do
  f.update(i*10.1)
  assert(f.calls['lookup:'..CNPP]==1 and f.native.active and f.native.count==2,
   'stable identity-qualified positive assets do not repeat timed registry walks')
  f.module.abandon(f.s)
 end
 local old=f.cnpp;f.states[old].valid=false
 f.cnpp=f.object('replacementAsset',{path=CNPP},'MaterialInstanceConstant')
 f.states[f.cnppMID].fields.Parent=f.cnpp
 local find=StaticFindObject;local failed=true
 StaticFindObject=function(path)if path==CNPP and failed then error('transient registry wrapper error')end;return find(path)end
 f.update(60.6);assert(f.native.active and f.native.count==1)
 f.module.abandon(f.s);failed=false;f.update(60.7)
 assert(f.native.active and f.native.count==2,'lookup error is not a negative asset observation')
 f.module.restore(f.s)
 local incomplete=factory();incomplete.states[incomplete.cnpp].id=nil
 incomplete.update(0);assert(incomplete.native.active and incomplete.native.count==1)
 incomplete.update(.6)
 assert(incomplete.calls['lookup:'..CNPP]==2 and incomplete.native.count==1,
  'a wrapper without a complete address identity stays uncached and cannot authorize a target')
 incomplete.module.restore(incomplete.s)
end)
test('retirement during cached identity query cannot arm old scope or write blendable rows',function()
 local f=factory();f.update(0);f.module.abandon(f.s)
 local arms=f.native.calls.arm or 0
 f.onHit=function(label)
  if label=='cnppAsset.GetFName'then f.onHit=nil;f.module.abandon(f.s)end
 end
 f.update(.1)
 assert((f.native.calls.arm or 0)==arms and not f.native.active and #f.writes==0)
end)
test('legacy camera discovery reuses only the current sensory-qualified local manager',function()
 local f=factory();local component=f.object('nativeCamera',{},'CameraComponent')
 f.managerState.fields.CameraComponent=component;f.update(0)
 local file=assert(realOpen(arg[1]or'mod/Scripts/visual_guard.lua','rb'));local text=file:read('a');file:close()
 local source=assert(text:match('(local function nativePlayerCamera%(g,s%).-)\nlocal function holdRadiationBlendables'))
 local function valid(o)return o and o:IsValid()end
 local function field(o,key)return o and o[key]end
 local function same(a,b)return a and b and a:GetAddress()==b:GetAddress()end
 local obtain=assert(load(source..'\nreturn nativePlayerCamera','@actual-legacy-camera-discovery','t',{
  sensoryGuard=f.module,valid=valid,field=field,same=same,FindAllOf=FindAllOf,
  type=type,math=math,print=function()end,attempt=function(_,_,fn)fn()end}))()
 local camera=obtain({camera=f.pcm},f.s)
 assert(camera==component and f.calls['find:CameraManager']==1,'same-session verified manager must avoid duplicate global inventory')
 local fallback=f.object('fallbackCamera',{},'CameraComponent')
 local other=f.object('secondLocalManager',{PlayerCameraManager=f.pcm,CameraComponent=fallback},'CameraManager')
 f.managerState.fields.CameraComponent=nil;f.managers[#f.managers+1]=other
 assert(obtain({camera=f.pcm},f.s)==fallback,'an incomplete shared manager must preserve the ordinary native-camera fallback')
 f.managers[#f.managers]=nil;f.managerState.fields.CameraComponent=component
 f.managerState.fields.PlayerCameraManager=f.foreignPCM
 assert(obtain({camera=f.pcm},f.s)==nil,'a changed player backlink cannot reuse prior manager authority')
 f.module.abandon(f.s)
end)
assert(passed>0);realPrint('PASS resident asset performance groups '..passed)
