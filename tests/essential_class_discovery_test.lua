-- Native class lookup can be temporarily unavailable on a fresh/repeated view.
-- Model the real five-grid route; this fixture does not call the game/loader.
local source=arg[1]or'mod/Scripts/world_distance.lua'
local mode=arg[2]or'all'
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=true
local factory=dofile('tests/essential_ground_route_test.lua')
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=nil
local path='/Script/Engine.WorldPartitionStreamingSourceComponent'
local colon='/Script/Engine:WorldPartitionStreamingSourceComponent'
local n=0
local function test(name,fn)if mode=='all'or mode==name then fn();n=n+1;print('PASS '..name)end end
local function fixture()
 local f=factory();f.complete=true;f.lookup=StaticFindObject;f.find=FindAllOf
 f.lookupCalls={};f.scanCalls={};f.class=f.lookup(path)
 function f.sample(t,changes)
  local s={known=true,seq=math.floor(t*10000)+1,observed=t,ram=4096,commit=12000,projectedCommit=12000,
   used=550000,maximum=786432,reusable=0,reusableKnown=true,capacityState=1,projectedObjects=550000,
   objectBudgetKnown=true,objectSettled=true,objectFallback=false,objectIncreaseLimited=false}
  for k,v in pairs(changes or{})do s[k]=v end;return s
 end
 function f.step(t,changes,owner,selection)
  f.now=t;f.currentSample=f.sample(t,changes)
  return f.M.update(f.s,f.sys,selection or 6,function(line)f.logs[#f.logs+1]=line end,t,false,f.currentSample,false,owner)
 end
 function f.run(a,b,changes)
  for i=math.floor(a*10+.5),math.floor(b*10+.5)do f.step(i/10,changes)end
 end
 function f.record(name)
  assert(name==path or name==colon,'lookup must remain exact native class only')
  f.lookupCalls[#f.lookupCalls+1]={at=f.now,name=name}
 end
 function f.recovered(a,b)
  local at
  for i=math.floor(a*10+.5),math.floor(b*10+.5)do
   f.step(i/10);f.proof()
   if f.s.farDistanceRamp.selection==6 and not f.s.farDistanceInfo.pending then at=i/10;break end
  end
  assert(at,'A transient native class miss must recover the exact essential provider without restarting FPV')
  assert(f.values['wp.Runtime.LoadingRangeTerrain']==254000 and f.values['fg.CullDistanceScale.DistantTrees']==10)
  assert(f.values['fg.CullDistanceScale.Trees']==1)
  return at
 end
 function f.bounded()
  local rounds,last={},nil
  for _,c in ipairs(f.lookupCalls)do
   local key=string.format('%.4f',c.at);rounds[key]=(rounds[key]or 0)+1
   assert(rounds[key]<=2,'At most the exact dot/colon pair per lookup attempt')
   if last and c.at~=last then assert(c.at-last>=.999,'Class retry must wait at least one second')end
   last=c.at
  end
 end
 function f.existing(overrides)
  local c=f.s.camera:AddComponentByClass(f.class,false,{},true)
  local proxy=setmetatable({},{__index=function(_,key)
   if overrides and overrides[key]then return overrides[key]end
   if key=='GetClass'then return function()f.classReads=(f.classReads or 0)+1;return f.class end end
   return c[key]
  end})
  return proxy
 end
 function f.scopedMetadata()
  local function object(id,full,any)
   return{IsValid=function()return true end,HasAnyFlags=function()return false end,
    GetAddress=function()return id end,GetFullName=function()return full end,IsAnyClass=function()return any==true end}
  end
  local meta=object(810,'Class /Script/CoreUObject.Class',true)
  local packageClass=object(811,'Class /Script/CoreUObject.Package',true)
  local package=object(812,'Package /Script/Engine',false)
  local actor=object(813,'Class /Script/Engine.Actor',true)
  local cameraClass=object(814,'Class /Script/Engine.CameraActor',true)
  meta.GetClass=function()return meta end;packageClass.GetClass=function()return meta end
  package.GetClass=function()return packageClass end
  actor.GetOuter=function()return package end;actor.GetClass=function()return meta end
  actor.GetSuperStruct=function()return nil end
  cameraClass.GetSuperStruct=function()return actor end
  f.cameraRecord.GetClass=function()return cameraClass end
  f.class.__raw.GetOuter=function()return package end;f.class.__raw.GetClass=function()return meta end
  return{meta=meta,packageClass=packageClass,package=package,actor=actor,cameraClass=cameraClass}
 end
 return f
end
test('missing-class-later-ready',function()
 local f=fixture();local detailBeforeReady=false
 StaticFindObject=function(name)f.record(name);if f.now<2.05 then return nil end;return f.class end
 for i=0,20 do f.step(i/10);detailBeforeReady=detailBeforeReady or f.s.distanceRamp.selection>0 end
 local at=f.recovered(2.1,45)
 assert(not detailBeforeReady,'Required provider lookup pending cannot release optional detail ahead of ground/forest')
 assert(#f.components==1 and #f.component.TargetGrids==5)
 f.bounded();print(string.format('MODEL transient class lookup recovers essential10x at %.1fs; no native/GPU assertion',at));f.close()
end)
test('colon-class-and-existing-instance-class-fallback',function()
 do
  local f=fixture()
  StaticFindObject=function(name)f.record(name);return name==colon and f.class or nil end
  f.recovered(0,45);assert(#f.components==1);f.bounded();f.close()
 end
 do
  local f=fixture();local existing=f.existing()
  local wrong=setmetatable({},{__index=function(_,key)
   if key=='IsAnyClass'then return function()return false end end
   return f.class[key]
  end})
  StaticFindObject=function(name)f.record(name);return wrong end
  FindAllOf=function(name)
   if name~='WorldPartitionStreamingSourceComponent'then return f.find(name)end
   f.scanCalls[#f.scanCalls+1]=f.now;return{existing}
  end
  f.recovered(0,45);assert(#f.components==2 and(f.classReads or 0)>0)
  assert(f.component~=f.components[1],'Fallback class source is not the newly owned provider')
  f.bounded();f.close()
 end
end)
test('scoped-resident-class-and-exact-owner-metadata',function()
 for _,bad in ipairs({false,'package','metaclass','result-outer','result-meta'})do
  local f=fixture();local metadata=f.scopedMetadata();local scoped=0
  local foreign={IsValid=function()return true end,HasAnyFlags=function()return false end,
   GetAddress=function()return 999 end,GetFullName=function()return'Package /Script/Foreign'end}
  local restored=false
  if bad=='package'then
   metadata.package.GetFullName=function()return restored and'Package /Script/Engine'or'Package /Script/Foreign'end
  elseif bad=='metaclass'then
   metadata.meta.GetFullName=function()return restored and'Class /Script/CoreUObject.Class'or'Class /Script/Foreign.Class'end
  elseif bad=='result-outer'then
   f.class.__raw.GetOuter=function()return restored and metadata.package or foreign end
  elseif bad=='result-meta'then
   f.class.__raw.GetClass=function()return restored and metadata.meta or foreign end
  end
  StaticFindObject=function(a,b,c,d)
   if type(a)=='string'then f.record(a);return nil end
   scoped=scoped+1
   assert(a==metadata.meta and b==metadata.package and c=='WorldPartitionStreamingSourceComponent'and d==true,
    'Scoped lookup must use actual Engine package/metaclass and exact short name')
   return f.class
  end
  if bad then
   f.run(0,2);assert(#f.components==0,'Invalid scoped '..bad..' cannot authorize allocation')
   assert(f.s.distanceRamp.selection==0)
   restored=true;f.recovered(2.1,45)
  else f.recovered(0,45)end
  assert(#f.components==1 and scoped>0);f.bounded();f.close()
 end
end)
test('wrong-class-world-and-retiring-components-cannot-authorize-add',function()
 for _,kind in ipairs({'class','world','retiring','invalid','oversized'})do
  local f=fixture();local reads=0
  local badWorld={IsValid=function()return true end,HasAnyFlags=function()return false end,GetAddress=function()return 999 end}
  local badClass={IsValid=function()return true end,IsAnyClass=function()return true end,
   GetFullName=function()return'Class /Script/Foreign.WorldPartitionStreamingSourceComponent'end}
  local overrides={GetClass=function()reads=reads+1;return kind=='class'and badClass or f.class end}
  if kind=='world'then overrides.GetWorld=function()return badWorld end end
  if kind=='retiring'then overrides.HasAnyFlags=function()return true end end
  if kind=='invalid'then overrides.IsValid=function()return false end end
  local existing=f.existing(overrides)
  StaticFindObject=function(name)f.record(name);return nil end
  FindAllOf=function(name)
   if name~='WorldPartitionStreamingSourceComponent'then return f.find(name)end
   f.scanCalls[#f.scanCalls+1]=f.now
   if kind=='oversized'then local list={};for i=1,65 do list[i]=existing end;return list end
   return{existing}
  end
  f.run(0,3)
  assert(#f.components==1,'Rejected '..kind..' metadata cannot allocate an owned provider')
  assert(f.s.distanceRamp.selection==0,'Missing qualified essential class cannot release expensive detail')
  if kind~='class'then assert(reads==0,'Reject scope/retirement/cardinality before class inspection: '..kind)end
  f.bounded();assert(#f.scanCalls<=4,'Bounded retry scans only')
  StaticFindObject=function(name)f.record(name);return f.class end
  f.recovered(3.1,45);assert(#f.components==2);f.close()
 end
end)
test('current-resource-and-exit-authority-at-preallocation',function()
 for _,fault in ipairs({'objectFallback','objectIncreaseLimited','memoryFallback','exit'})do
  local f=fixture()
  StaticFindObject=function(name)
   f.record(name)
   if fault=='exit'then f.s.exitRequestClock=f.now else f.currentSample[fault]=true end
   return f.class
  end
  f.step(0)
  assert(#f.components==0,'Changed '..fault..' after lookup must stop that actual Add transaction')
  f.run(.1,2,fault~='exit'and{[fault]=true}or nil)
  assert(#f.components==0,'Class resolution cannot bypass changed '..fault..' authority before Add')
  f.s.exitRequestClock=nil
  StaticFindObject=function(name)f.record(name);return f.class end
  f.recovered(2.1,45);assert(#f.components==1);f.close()
 end
end)
test('retired-owner-stops-class-discovery-without-old-binding-access',function()
 local f=fixture();local live=true;local later=0
 StaticFindObject=function(name)
  f.record(name);live=false;return f.class
 end
 -- External authority is independent of the internal s.worldDistance key.
 local original=f.sys.GetConsoleVariableFloatValue
 f.sys.GetConsoleVariableFloatValue=function(self,name)if not live then later=later+1 end;return original(self,name)end
 local _,why
 for i=0,20 do _,why=f.step(i/10,nil,function()return live end);if not live then break end end
 assert(not live and why=='owner_retired'and #f.components==0 and later==0)
 -- An explicit caller detach hands the pure range journal to fresh recovery.
 f.M.detachRender(f.s);live=true;assert(f.fresh())
end)
test('scoped-metadata-and-lookup-callbacks-respect-retired-owner',function()
 for _,boundary in ipairs({'metadata','lookup'})do
  local f=fixture();local metadata=f.scopedMetadata();local live=true;local later=0
  for name,object in pairs(metadata)do
   for key,fn in pairs(object)do if type(fn)=='function'then
    local objectName,methodName,original=name,key,fn
    object[key]=function(...)
     if not live then later=later+1 end
     local value=original(...)
     if boundary=='metadata'and objectName=='package'and methodName=='GetClass'then live=false end
     return value
    end
   end end
  end
  StaticFindObject=function(a,b,c,d)
   if not live then later=later+1 end
   if type(a)=='string'then f.record(a);return nil end
   assert(a==metadata.meta and b==metadata.package and c=='WorldPartitionStreamingSourceComponent'and d==true)
   if boundary=='lookup'then live=false end
   return f.class
  end
  local _,why=f.step(0,nil,function()return live end)
  assert(not live and why=='owner_retired'and later==0 and #f.components==0,
   'Scoped '..boundary..' retirement must stop old metadata/lookup calls before allocation')
  f.M.detachRender(f.s);live=true;assert(f.fresh())
 end
end)
test('ambiguous-add-never-retries-an-untracked-allocation',function()
 local f=fixture();local added=0
 f.hook=function(label)
  if label=='call:camera:AddComponentByClass'then added=added+1;error('Add allocated but returned ambiguously')end
 end
 f.run(0,4)
 assert(added==1 and #f.components==1,'An ambiguous Add must not allocate another component on retry')
 assert(f.s.distanceRamp.selection==0,'An unresolved required provider cannot fund broad loading')
 f.hook=nil;f.close()
end)
test('healthy-five-and-ten-are-distinct-completed-essential-cohorts',function()
 local f=fixture();local atFive,atTen
 for i=0,450 do
  local t=i/10;f.step(t,nil,nil,5);f.proof()
  if f.s.farDistanceRamp.selection==5 and not f.s.farDistanceInfo.pending then atFive=t;break end
 end
 assert(atFive,'Healthy selected5x must reach its actual complete essential cohort')
 local atFiveValues={}
 for name,expected in pairs({Terrain=127000,HLOD_Terrain=1117600,TreesEnv=63500,BakedFoliageGrid=250000,HLOD_TreesEnv=380000})do
  local cvar='wp.Runtime.LoadingRange'..name
  assert(f.values[cvar]==expected,'Actual5x loading radius '..name);atFiveValues[cvar]=expected
 end
 assert(f.values['fg.CullDistanceScale.DistantTrees']==5 and #f.components==1)
 for i=1,450 do
  local t=atFive+i/10;f.step(t);f.proof()
  if f.s.farDistanceRamp.selection==6 and not f.s.farDistanceInfo.pending then atTen=t;break end
 end
 assert(atTen,'Healthy selected10x must reach a later actual essential cohort')
 for cvar,value in pairs(atFiveValues)do assert(f.values[cvar]==value*2,'10x must double5x radius: '..cvar)end
 assert(f.values['fg.CullDistanceScale.DistantTrees']==10 and f.values['fg.CullDistanceScale.Trees']==1
  and f.values['r.ViewDistanceScale']==1 and #f.components==1)
 local packet=f.M.feedback(f.s,6)
 assert(packet.selected==6 and packet.farKnown and packet.farMilli==10000,
  'Public telemetry must report actual10x foliage separately from selected preference and optional details')
 print(string.format('MODEL actual5x cohort %.1fs, actual10x cohort %.1fs; all five radii doubled; WP/model only',atFive,atTen))
 f.close()
end)
assert(n>0,'unknown essential class discovery group')
print('PASS '..n..' essential native-class recovery groups; exact metadata/authority model only, no game load or streaming/GPU proof')
