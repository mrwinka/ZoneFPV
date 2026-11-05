local source=arg[1]or'mod/Scripts/world_distance.lua'
local mode=arg[2]or'all'
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=true
local factory=dofile('tests/essential_ground_route_test.lua')
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=nil
local far='fg.CullDistanceScale.DistantTrees'
local n=0
local function test(name,fn)if mode=='all'or mode==name then fn();n=n+1;print('PASS '..name)end end
local function ready(options)
 local f=factory(options);f.complete=true
 local t=f.untilTrue(function()return f.s.farDistanceRamp.selection==6 and not f.s.farDistanceInfo.pending end,0,80)
 return f,t
end
test('forest-target-is-not-a-five-grid-burst',function()
 local f=factory();f.complete=false
 f.untilTrue(function()local g=f.s.worldDistance;return g and g.treeArea and g.treeArea.phase=='loading'end,0,10)
 local forest=f.s.worldDistance.treeArea.object.__raw
 assert(#forest.TargetGrids==1 and forest.TargetGrids[1].name=='BakedFoliageGrid',
  'actual first forest target must not expand allfive expensive grids together')
 assert(f.values['wp.Runtime.LoadingRangeTerrain']==-1 and f.values['wp.Runtime.LoadingRangeTreesEnv']==-1)
 f.close()
end)
test('baked-only-source-and-bounded-independent-support',function()
 local f,t=ready({near=2.8})
 t=f.untilTrue(function()return f.s.supportDistanceInfo and not f.s.supportDistanceInfo.pending
  and f.s.supportDistanceRamp.selection==5 end,t+.1,110)
 local g=f.s.worldDistance;local forest=g.treeArea.object.__raw;local ground=g.support.treeArea.object.__raw
 assert(#f.components==2 and forest~=ground)
 assert(#forest.TargetGrids==1 and forest.TargetGrids[1].name=='BakedFoliageGrid','actual forest source must target Baked only')
 assert(#ground.TargetGrids==4 and ground.TargetGrids[1].name=='Terrain'and ground.TargetGrids[2].name=='HLOD_Terrain'
  and ground.TargetGrids[3].name=='TreesEnv'and ground.TargetGrids[4].name=='HLOD_TreesEnv')
 for _,c in ipairs({forest,ground})do assert(c.Shapes[1].bUseGridLoadingRange and c.Shapes[1].LoadingRangeScale==1)end
 local expected={BakedFoliageGrid=500000,Terrain=127000,HLOD_Terrain=670560,TreesEnv=63500,HLOD_TreesEnv=228000}
 for name,value in pairs(expected)do assert(f.values['wp.Runtime.LoadingRange'..name]==value,name)end
 assert(f.values[far]==10 and f.values['fg.CullDistanceScale.Trees']==2.8 and f.values['r.ViewDistanceScale']==1)
 local packet=f.M.feedback(f.s,6);assert(packet.total==13 and packet.grids==13 and packet.farMilli==10000)
 assert(f.M.encodeFeedback(packet,1),'unchanged WD4 contract must accept the aggregate13 receipts')
 f.close();assert(forest.dead and ground.dead)
end)
test('support-pending-does-not-block-or-forge-forest-completion',function()
 local f=factory({completeByComponent=function(c)
  return #c.TargetGrids==1
 end});f.complete=true
 for i=0,800 do
  f.tick(i/10)
  if f.s.farDistanceRamp.selection==6 and not f.s.farDistanceInfo.pending and f.s.worldDistance.support.treeArea then break end
 end
 local g=f.s.worldDistance
 assert(g.treeArea.complete and f.values[far]==10 and f.s.farDistanceInfo.total==2)
 assert(f.s.supportDistanceInfo.pending and not g.support.treeArea.complete)
 local packet=f.M.feedback(f.s,6)
 assert(packet.total==13 and packet.grids<13 and packet.pending and packet.farMilli==10000,
  'Baked ready is not a synthetic combined ground receipt')
 f.close()
end)
test('shared-publication-token-and-requested-forest-priority',function()
 local f=factory();f.complete=true;local lanes={};local previous={}
 for name,value in pairs(f.values)do previous[name]=value end
 f.hook=function(label)
  local g=f.s.worldDistance;if not g then return end
  local name,value=label:match('^cvar%-write:([^=]+)=(.+)$');value=tonumber(value)
  local increasing=name and value and(type(previous[name])~='number'or value>previous[name])
  if name then previous[name]=value end
  local sourceCall=label=='call:camera:AddComponentByClass'or label=='call:camera:FinishAddComponent'
   or label=='call:component:EnableStreamingSource'
  if increasing or sourceCall then
   assert(g.increaseSeq and g.increaseLane,'actual increasing call must reserve authority first')
   local old=lanes[g.increaseSeq];assert(not old or old==g.increaseLane,'two allocationfamilies spent the same Native publication')
   lanes[g.increaseSeq]=g.increaseLane
   if g.increaseLane=='ground'then assert(f.values[far]==10,'significant support may not race requested Baked10')end
  end
 end
 for i=0,900 do local observed=math.floor(i/4)*.2;f.tick(i*.05,{seq=math.floor(i/4)+1,observed=observed})end
 assert(#f.components==2 and f.values[far]==10 and f.s.supportDistanceRamp.selection==5)
 f.hook=nil;f.close()
end)
test('pending-higher-forest-attempt-returns-to-proven-five',function()
 local f=factory();f.complete=true
 local t=f.untilTrue(function()return f.s.farDistanceRamp.selection==5 and not f.s.farDistanceInfo.pending end,0,40)
 local forest=f.s.worldDistance.treeArea.object.__raw
 t=f.untilTrue(function()return f.s.farDistanceRamp.selection==6 end,t+.1,60)
 f.complete=false;assert(f.s.worldDistance.confirmedFarStage==5)
 local count=#f.components
 local g=f.s.worldDistance;local a=g.treeArea
 local prior=table.concat({g.confirmedFarStage,a.stage,a.generation,g.confirmedFarGeneration,g.coverageGeneration,
  tostring(g.applied['wp.Runtime.LoadingRangeBakedFoliageGrid']),tostring(g.last['wp.Runtime.LoadingRangeBakedFoliageGrid'])},'/')
 f.tick(t+.1,{objectFallback=true,objectFallbackHard=false,objectPressureEpoch=1,objectBudgetKnown=true,
  objectForecastConfirmed=true,objectIncreaseLimited=true,objectSettled=false,used=550000,projectedObjects=900000,objectGrowthSlotsPerSecond=30000})
 assert(f.s.farDistanceRamp.selection==5 and not forest.dead and forest.enabled and #f.components==count,
  'owned pending10 must reduce to its prior confirmed5 without detaching the source; prior='..prior..'; now='..tostring(f.s.farDistanceRamp.selection))
 f.close()
end)
test('support-ambiguity-holds-new-work-and-hard-pressure-retires-known-peer',function()
 local f=factory();f.complete=true;local fault=false;local forest
 f.hook=function(label)
  local latest=f.components[#f.components]
  if label=='set:component:TargetGrids'and latest and #latest.TargetGrids==4 and not fault then
   fault=true;forest=f.s.worldDistance.treeArea.object.__raw;error('support populated target write became ambiguous')
  end
  if label=='call:component:DisableStreamingSource'and fault and forest.enabled then error('support cleanup temporarily unreadable')end
 end
 for i=0,600 do f.tick(i/10);if fault and f.M.hasRangeDebt()then break end end
 assert(fault and f.M.hasRangeDebt()and forest.enabled and not forest.dead)
 local count=#f.components;local writes=#f.events
 f.tick(f.now+.1,{objectFallback=true,objectFallbackHard=false,objectPressureEpoch=1,objectIncreaseLimited=true})
 assert(#f.components==count and forest.enabled,'ordinary failed-support debt must not destroy the admitted peer')
 f.tick(f.now+.1,{used=730000,objectFallback=true,objectFallbackHard=true,objectPressureEpoch=1,objectIncreaseLimited=true})
 assert(forest.dead and(not f.s.farDistanceRamp or f.s.farDistanceRamp.selection==0),
  'unresolved second-source debt must not strand the first source under actual hard pressure')
 assert(#f.components==count)
 f.hook=nil;assert(f.fresh()and not f.M.hasRangeDebt());f.close()
end)
test('either-provider-cancellation-recovers-pure-typed-debts',function()
 for _,target in ipairs({'call:camera:FinishAddComponent','call:component:EnableStreamingSource','call:component:IsStreamingCompleted'})do
  local options={}
  if target=='call:component:IsStreamingCompleted'then
   options.completeByComponent=function(c,f)if #c.TargetGrids==4 then f.cancel=target end;return true end
  end
  local f=factory(options);f.complete=true
  f.hook=function(label)
   local latest=f.components[#f.components]
   if target~='call:component:IsStreamingCompleted'and label==target and latest and #latest.TargetGrids==4 then f.cancel=target end
  end
  local retired=false
  for i=0,800 do local _,why=f.tick(i/10);if why=='owner_retired'then retired=true;break end end
  assert(retired and f.later==0 and f.M.hasRangeDebt(),target)
  f.hook=nil;assert(f.fresh()and not f.M.hasRangeDebt()and f.later==0)
  for _,c in ipairs(f.components)do assert(c.dead)end
 end
end)
test('legacy-five-grid-lease-retires-before-either-new-source',function()
 local f=factory();f.seedLegacy();local legacy=f.component;local g=f.s.worldDistance
 g.coverageProtocol=1;g.treeArea.mode='essential-coverage';g.treeAreaRequired=true
 g.treeArea.object.TargetGrids={FName('Terrain'),FName('HLOD_Terrain'),FName('TreesEnv'),FName('BakedFoliageGrid'),FName('HLOD_TreesEnv')}
 g.treeArea.object.Shapes={{bUseGridLoadingRange=true,LoadingRangeScale=1,Radius=0,bIsSector=false,SectorAngle=360,
  Location={X=0,Y=0,Z=0},Rotation={Pitch=0,Yaw=0,Roll=0}}}
 f.failNear=true;f.tick(26);assert(#f.components==1 and legacy.enabled and f.M.hasRangeDebt())
 f.failNear=false;f.events={};f.complete=true;f.tick(26.2)
 local nearAt,stopAt,addAt
 for i,event in ipairs(f.events)do
  if event=='cvar-write:fg.CullDistanceScale.Trees=1'then nearAt=i end
  if event=='call:component:DisableStreamingSource'and not stopAt then stopAt=i end
  if event=='call:camera:AddComponentByClass'and not addAt then addAt=i end
 end
 assert(legacy.dead and #legacy.TargetGrids==5 and nearAt and stopAt and addAt and nearAt<stopAt and stopAt<addAt)
 f.close()
end)
test('high-altitude-coarse-ack-is-not-full-landscape-visibility',function()
 local f,t=ready();f.s.origin={Z=0};f.s.pos={Z=150000}
 for i=1,300 do f.tick(t+i/10)end
 assert(f.values['wp.Runtime.LoadingRangeTerrain']==127000 and f.values['wp.Runtime.LoadingRangeHLOD_Terrain']==670560)
 local qualified=false
 for _,line in ipairs(f.logs)do
  if line:find('Landscape/material/instance/GPU readiness unverified',1,true)then qualified=true end
  assert(not line:find('full Landscape visible',1,true))
 end
 assert(qualified and not f.M.status(f.s).groundVisibilityConfirmed)
 for _,event in ipairs(f.events)do assert(not event:find('cvar-write:wp.Runtime.ForceRuntimeSpatialHashZCulling=',1,true))end
 f.close()
end)
test('actual-resource-shedding-recovery-retry-and-hard-escape',function()
 local R=dofile('mod/Scripts/resource_guard.lua');local f=factory();f.complete=true
 local ioOpen=io.open;local seq=0;local packet;local firstPressure
 local guard=R.new('split-resource/',function(line)f.logs[#f.logs+1]=line end,function(_,symbol)
  if symbol=='zonefpv_resources_poll'then return function()end end
 end)
 local function tick(t,used,reusable)
  seq=seq+1;packet=string.format('ZFPVR12 %d 4096 12000 1 %d 786432 %d 1',seq,used,reusable or 0)
  io.open=function(path,...)
   if path=='split-resource/native-resources-status.txt'then return{read=function()return packet end,close=function()end}end
   return ioOpen(path,...)
  end
  local ok,level,sample=pcall(guard.update,guard,t,true);io.open=ioOpen;assert(ok,level)
  local g=f.s.worldDistance
  if g and g.treeArea and g.treeArea.phase=='loading'then
   local c=g.treeArea.object.__raw
   assert(#c.TargetGrids==1 and c.TargetGrids[1].name=='BakedFoliageGrid',
    'actual R-backed forest admission must not request the legacy five-grid allocation burst')
  end
  if sample.objectFallback and not firstPressure then
   firstPressure={at=#f.events,values={}}
   for name,value in pairs(f.values)do firstPressure.values[name]=value end
  end
  f.tick(t,sample);return sample
 end
 local t=0
 for i=0,900 do t=i/10;tick(t,550000)
  if f.s.farDistanceRamp.selection==6 and not f.s.farDistanceInfo.pending
   and f.s.supportDistanceRamp.selection==5 and not f.s.supportDistanceInfo.pending then break end
 end
 assert(f.s.farDistanceRamp.selection==6 and f.s.supportDistanceRamp.selection==5)
 local forest=f.s.worldDistance.treeArea.object.__raw;local ground=f.s.worldDistance.support.treeArea.object.__raw
 local at,sample,used
 for i=1,80 do used=550000+i*1500;sample=tick(t+i/10,used)
  if sample.objectFallback then at=t+i/10;break end
 end
 assert(at and sample.objectFallbackHard==false and sample.maximum-R.claimed(sample)>65536)
 assert(f.s.farDistanceRamp.selection==6 and f.s.supportDistanceRamp.selection==4,
  'actual forecast after the latest support allocation must first shed support within the affordable grace')
 for i=1,25 do sample=tick(at+i/10,used+i*1500)end
 assert(f.s.farDistanceRamp.selection<=5 and forest.enabled and ground.enabled and #f.components==2)
 for i=firstPressure.at+1,#f.events do
  local name,value=f.events[i]:match('^cvar%-write:([^=]+)=(.+)$');value=tonumber(value)
  if name and value then
   assert(value<=firstPressure.values[name],'actual R fallback admitted an increasing setter')
   firstPressure.values[name]=value
  end
 end
 local recovered=false;local retried=false
 for i=1,650 do
  sample=tick(at+2.5+i/10,650000,170000)
  recovered=recovered or not sample.objectFallback
   if recovered and f.s.farDistanceRamp.selection==6 and not f.s.farDistanceInfo.pending
    and f.s.supportDistanceRamp.selection==4 and f.s.supportDistanceRamp.planBackoff==4
    and not f.s.supportDistanceInfo.pending then retried=true;break end
 end
  assert(recovered and retried and f.values[far]==10,
   'actual R recovery must requalify forest10x while preserving the attributed failed support-ring backoff')
 assert(#f.components==2 and f.s.worldDistance.treeArea.object.__raw==forest
  and f.s.worldDistance.support.treeArea.object.__raw==ground,'soft recovery must reuse both exact sources')
 sample=tick(f.now+.1,730000)
 assert(sample.objectFallbackHard and forest.dead and ground.dead
  and(not f.s.farDistanceRamp or f.s.farDistanceRamp.selection==0),'actual hard reserve still retires both sources')
 f.close();guard:close()
end)
test('unsafe-latest-support-pressure-sheds-support-without-affording-grace',function()
 local f,t=ready()
 t=f.untilTrue(function()return f.s.supportDistanceRamp.selection==5 and not f.s.supportDistanceInfo.pending end,t+.1,100)
 local forest=f.s.worldDistance.treeArea.object.__raw;local ground=f.s.worldDistance.support.treeArea.object.__raw
 f.tick(t+.1,{used=622824,projectedObjects=1186824,objectFallback=true,objectFallbackHard=false,objectPressureEpoch=1,
  objectIncreaseLimited=true,objectBudgetKnown=true,objectForecastConfirmed=true,objectGrowthSlotsPerSecond=56400,objectSettled=false})
 assert(f.s.farDistanceRamp.selection==5 and f.s.supportDistanceRamp.selection==4
  and f.s.supportDistanceRamp.softCeiling==4,'unfunded support-caused pressure must reduce BOTH support and far immediately')
 assert(forest.enabled and ground.enabled and not forest.dead and not ground.dead and #f.components==2)
 f.close()
end)
test('hard-support-burst-does-not-learn-a-forest-ceiling',function()
 local f,t=ready()
 t=f.untilTrue(function()return f.s.supportDistanceRamp.selection==5 and not f.s.supportDistanceInfo.pending end,t+.1,100)
 f.tick(t+.1,{used=730000,projectedObjects=730000,objectFallback=true,objectFallbackHard=true,objectPressureEpoch=1,
  objectIncreaseLimited=true,objectBudgetKnown=true,objectForecastConfirmed=false})
 assert(f.s.farDistanceRamp.selection==0 and f.s.farDistanceRamp.objectCeiling==nil
  and f.s.supportDistanceRamp.objectCeiling==4,'latest support demand must not permanently charge Baked forest for its hard burst')
 for i=2,600 do f.tick(t+i/10,{used=400000,projectedObjects=400000,objectFallbackHard=false,objectPressureEpoch=1})end
 assert(f.s.farDistanceRamp.selection==6 and f.s.supportDistanceRamp.selection==4 and f.s.supportDistanceRamp.objectCeiling==4)
 f.close()
end)
assert(n>0,'unknown forest budget group')
print('PASS '..n..' split forest/support groups; model receipts, no residency/GPU/high-altitude visibility claim')
