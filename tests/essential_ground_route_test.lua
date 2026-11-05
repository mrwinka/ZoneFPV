local source=arg[1]or'mod/Scripts/world_distance.lua'
local mode=arg[2]or'all'
ZONEFPV_TREE_AREA_FIXTURE_ONLY=true
local factory=dofile('tests/world_distance_tree_area_test.lua')
ZONEFPV_TREE_AREA_FIXTURE_ONLY=nil
local essential={'Terrain','HLOD_Terrain','TreesEnv','BakedFoliageGrid','HLOD_TreesEnv'}
local ranges={Terrain=25400,HLOD_Terrain=223520,TreesEnv=12700,BakedFoliageGrid=50000,HLOD_TreesEnv=76000,
 MainGrid=6300,HLOD_MainGrid=21590,Architecture=6300,Props=6300,HLOD_Architecture=100000,HLOD_Architecture_HQ=12600,HLOD_Props=25000}
local near='fg.CullDistanceScale.Trees';local far='fg.CullDistanceScale.DistantTrees'
local function fixture(options)
 options=options or{};options.ranges=ranges
 local f=factory(options);f.logs={};f.clock=0;f.frames={}
 local get=f.sys.GetConsoleVariableFloatValue
 f.M.clock=function()return f.clock end
 f.sys.GetConsoleVariableFloatValue=function(self,name)
  f.clock=f.clock+(options.getCost or 0)
  local value=get(self,name);if f.readHook then f.readHook(name)end;return value
 end
 function f.tick(t,changes,selection)
  f.now=t
  local sample={known=true,seq=math.floor(t*10000)+1,observed=t,ram=4096,commit=12000,projectedCommit=12000,
   used=550000,maximum=786432,reusable=0,reusableKnown=true,capacityState=1,projectedObjects=550000,
   objectBudgetKnown=true,objectSettled=true,objectFallback=false,objectIncreaseLimited=false}
  for k,v in pairs(changes or{})do sample[k]=v end
  local clock=f.clock
  local status,why=f.M.update(f.s,f.sys,selection or 6,function(line)f.logs[#f.logs+1]=line end,t,false,sample,false)
  f.frames[#f.frames+1]={time=t,elapsed=f.clock-clock}
  return status,why
 end
 function f.untilTrue(predicate,start,finish)
  for i=0,math.floor(((finish or 50)-(start or 0))*10)do
   local t=(start or 0)+i/10;local status=f.tick(t);if predicate(status,t)then return t end
  end
  error('essential condition not reached: '..table.concat(f.logs,'\n'))
 end
 function f.proof()
  local g=f.s.worldDistance;local info=f.s.farDistanceInfo;local r=f.s.farDistanceRamp;local a=g.treeArea
  if info and info.selection>0 and info.available and not info.pending then
   assert(a and a.mode=='essential-coverage'and a.complete and a.stage==info.selection and a.generation==g.coverageGeneration)
   assert(a.changedSeq~=r.lastWriteSeq or a.changedAt>=r.lastAttemptedLoadAt)
   local last=math.max(r.lastAttemptedLoadAt,r.lastWriteObserved)
   for _,suffix in ipairs(essential)do
    local receipt=g.rowReceipts['wp.Runtime.LoadingRange'..suffix]
    assert(receipt and receipt.stage==info.selection and receipt.seq~=r.lastWriteSeq and receipt.observed-last>=.2,
     'every essential row needs its own later post-attempt receipt')
   end
  end
 end
 function f.close()f.M.restore(f.s,function()end)end
 return f
end
if rawget(_G,'ZONEFPV_ESSENTIAL_FIXTURE_ONLY')then return fixture end
local n=0
local function test(name,fn)if mode=='all'or mode==name then fn();n=n+1;print('PASS '..name)end end
test('ground-shape-native-normal-and-old-billboard-handoff',function()
 local f=fixture({near=2.8});f.tick(0)
 assert(#f.components==1 and not f.component.registered)
 for i=1,35 do f.tick(i/10)end
 assert(f.component.registered and f.component.enabled and f.s.farDistanceRamp.selection==1)
 assert(#f.component.TargetGrids==5)
 for i,name in ipairs(essential)do assert(f.component.TargetGrids[i].name==name)end
 local shape=f.component.Shapes[1]
 assert(shape.bUseGridLoadingRange==true and shape.LoadingRangeScale==1 and shape.Radius==0)
 assert(f.values[near]==2.8 and f.values[far]==1 and f.values['wp.Runtime.LoadingRangeTerrain']==31750)
 f.complete=true
 f.untilTrue(function()f.proof();return f.s.farDistanceRamp.selection==6 and not f.s.farDistanceInfo.pending end,3.6)
 for _,name in ipairs(essential)do assert(f.values['wp.Runtime.LoadingRange'..name]==ranges[name]*10)end
 assert(f.values['wp.Runtime.LoadingRangeArchitecture']==-1 and f.values['wp.Runtime.LoadingRangeMainGrid']==-1)
 assert(#f.components==1 and f.values[near]==2.8 and f.values[far]==10)
 local feedback=f.M.feedback(f.s,6)
 assert(feedback.total==13 and feedback.grids==13 and feedback.treeKnown and feedback.treeMilli==1000
  and feedback.treeState==1 and not feedback.treeClamped and feedback.farMilli==10000 and not feedback.restoring)
 for _,event in ipairs(f.events)do
  assert(not event:find('cvar-write:'..near..'=',1,true),'near baseline must not be acquired/enlarged')
 end
 local z=0;for _,line in ipairs(f.logs)do if line:find('Z-culling readbacks:',1,true)then z=z+1 end end;assert(z==1)
 f.close();assert(f.values[near]==2.8 and f.values[far]==1 and f.component.dead)
end)
test('slow-getters-and-exact-five-row-cohort',function()
 for _,cost in ipairs({.001,.003})do
  local f=fixture({getCost=cost});f.complete=true
  local first=f.untilTrue(function()return f.s.worldDistance.treeArea and f.s.worldDistance.treeArea.complete end,0,8)
  local finished=f.untilTrue(function()f.proof();return f.s.farDistanceRamp.selection==6 and not f.s.farDistanceInfo.pending end,first+.1,65)
  local maximum=0;for _,frame in ipairs(f.frames)do if frame.time>1 then maximum=math.max(maximum,frame.elapsed)end end
  assert(finished<65 and #f.components==1 and f.component.Shapes[1].LoadingRangeScale==1 and f.values[near]==1)
  print(string.format('MODEL essential getter%.0fms firstWP%.1fs finalcohort%.1fs maxcallback%.1fms; soft indivisible overshoot, no generation/GPU timing claim',cost*1000,first,finished,maximum*1000))
  f.close()
 end
end)
test('old-provider-completion-cannot-ack-new-ground-attempt',function()
 local f=fixture();f.complete=true
 local t=f.untilTrue(function()return f.s.farDistanceRamp.selection==1 and not f.s.farDistanceInfo.pending end,0,10)
 t=f.untilTrue(function()return f.s.farDistanceRamp.selection==2 end,t+.1,12)
 f.complete=false
 for i=1,35 do f.tick(t+i/10);f.proof()end
 assert(f.s.farDistanceRamp.selection==2 and f.s.farDistanceInfo.pending and f.values[far]==1.25)
 f.complete=true;f.untilTrue(function()f.proof();return f.s.farDistanceRamp.selection>=3 end,t+3.6,25)
 f.close()
end)
test('ambiguous-populated-array-retires-without-rewrite',function()
 local f=fixture();local thrown=false
 f.hook=function(label)if label=='set:component:TargetGrids'and not thrown then thrown=true;error('after populated target write')end end
 f.complete=true;for i=0,30 do f.tick(i/10)end
 assert(thrown and #f.components==1 and f.components[1].dead and #f.components[1].TargetGrids==5)
 local targets=0;for _,event in ipairs(f.events)do if event=='set:component:TargetGrids'then targets=targets+1 end end;assert(targets==1)
 f.hook=nil;f.close();for i=31,90 do f.tick(i/10)end
 assert(#f.components==2 and f.component.enabled and #f.component.TargetGrids==5)
 f.close()
end)
test('legacy-normal-restores-before-new-coverage-admission',function()
 local f=fixture();f.seedLegacy();local legacy=f.component;f.failNear=true
 f.tick(26);assert(legacy.enabled and #f.components==1 and f.M.hasRangeDebt())
 f.failNear=false;f.events={};f.tick(26.2)
 assert(legacy.dead and f.values[near]==1 and #f.components==2)
 local nearAt,disableAt,addAt
 for i,event in ipairs(f.events)do
  if event=='cvar-write:'..near..'=1'then nearAt=i end
  if event=='call:component:DisableStreamingSource'and not disableAt then disableAt=i end
  if event=='call:camera:AddComponentByClass'then addAt=i end
 end
 assert(nearAt and disableAt and addAt and nearAt<disableAt and disableAt<addAt)
 f.close()
end)
test('callback-cancellation-fresh-debt-and-no-exit-increase',function()
 for _,label in ipairs({'call:camera:FinishAddComponent','call:component:EnableStreamingSource','call:component:IsStreamingCompleted'})do
  local f=fixture();f.complete=true;f.cancel=label;local retired
  for i=0,40 do local _,why=f.tick(i/10);if why=='owner_retired'then retired=true;break end end
  assert(retired and f.later==0 and f.M.hasRangeDebt()and f.fresh()and not f.M.hasRangeDebt())
  assert(f.component.dead and f.later==0)
 end
 local f=fixture();f.readHook=function(name)if name=='wp.Runtime.LoadingRangeTerrain'then f.readHook=nil;f.s.exitRequestClock=f.now end end
 for i=0,30 do f.tick(i/10)end
 assert(f.values['wp.Runtime.LoadingRangeTerrain']==-1,'exit in the actual getter must stop the following increasing setter')
 f.close()
end)
test('foreign-component-shape-and-current-pressure',function()
 local f=fixture();f.complete=true;local t=f.untilTrue(function()return f.s.farDistanceRamp.selection==6 and not f.s.farDistanceInfo.pending end)
 f.component.Shapes[1].LoadingRangeScale=2
 for i=1,20 do f.tick(t+i/10)end
 assert(f.component.dead and f.s.farDistanceInfo.available==false,'changed shape must not buy a larger/double-scaled completion receipt')
 f.close()
 f=fixture({near=3.25});f.complete=true;t=f.untilTrue(function()return f.s.farDistanceRamp.selection==6 and not f.s.farDistanceInfo.pending end)
 f.tick(t+.1,{objectFallback=true})
 assert(f.s.farDistanceRamp.selection==0 and f.component.dead and f.values[near]==3.25)
 f.close()
end)
assert(n>0,'unknown essential test group')
print('PASS '..n..' essential coverage/lifecycle groups; WP completion is not procedural generation or rendered ground/forest proof')
