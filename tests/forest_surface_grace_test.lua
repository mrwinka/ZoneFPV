local source=arg[1]or'mod/Scripts/world_distance.lua'
local mode=arg[2]or'all'
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=true
local factory=dofile('tests/essential_ground_route_test.lua')
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=nil
local terrain='wp.Runtime.LoadingRangeTerrain';local trees='wp.Runtime.LoadingRangeTreesEnv'
local function healthy(extra)
 local q={used=400000,projectedObjects=400000,objectBudgetKnown=true,objectSettled=true,
  objectFallback=false,objectFallbackHard=false,objectPressureEpoch=1,objectIncreaseLimited=false,
  objectForecastConfirmed=false,objectGrowthSlotsPerSecond=0,commitDrainMBPerSecond=0,
  memoryFallback=false,memoryFallbackHard=false,memoryPressureEpoch=1,memoryForecastConfirmed=false}
 for k,v in pairs(extra or{})do q[k]=v end;return q
end
local function pressure(extra)
 local q=healthy({used=526020,projectedObjects=900000,objectFallback=true,objectIncreaseLimited=true,
  objectForecastConfirmed=true,objectGrowthSlotsPerSecond=37431.5,objectSettled=false,objectPressureEpoch=2})
 for k,v in pairs(extra or{})do q[k]=v end;return q
end
local function ready(selection)
 local f=factory();f.complete=true;local t
 for i=0,1800 do t=i/10;f.tick(t,healthy(),selection)
  if f.s.distanceRamp.selection==(selection or 6)and not f.s.worldDistance.pending then return f,t end
 end
 error('control did not reach selected completed plan')
end
local function snapshot(f)local p={first=#f.events,values={}};for k,v in pairs(f.values)do p.values[k]=v end;return p end
local function noIncreases(f,p)
 for i=p.first+1,#f.events do
  local name,value=f.events[i]:match('^cvar%-write:([^=]+)=(.+)$');value=tonumber(value)
  if name then assert(value<=p.values[name],'pressure admitted '..name);p.values[name]=value end
  assert(f.events[i]~='call:camera:AddComponentByClass'and f.events[i]~='call:camera:FinishAddComponent'
   and f.events[i]~='call:component:EnableStreamingSource','pressure allocated/enabled a source')
 end
end
local function noOtherFamily()
 local f,t=ready();f.tick(t+.1,pressure({objectPressureEpoch=1}))
 -- Stop the first burst. Its conservative logical backoff remains, while
 -- qualified fresh publications clear only the resource-latch observation.
 for i=2,120 do f.tick(t+i/10,healthy())end;t=t+12
 assert(f.s.farDistanceRamp.selection==6 and f.s.distanceRamp.selection==0 and f.s.supportDistanceRamp.selection==4)
 return f,t
end
local n=0
local function test(name,fn)if mode=='all'or mode==name then fn();n=n+1;print('PASS '..name)end end

test('already-admitted-full-surface-and-tree-rows-remain-honest',function()
 local f,t=ready();local p=snapshot(f);local g=f.s.worldDistance
 f.tick(t+.1,pressure())
 assert(f.values[terrain]==127000,
  'Soft support preference must not replace the already-admitted1270m full surface with762m while Baked10 remains retained')
 for i=2,15 do f.tick(t+i/10,pressure({objectForecastConfirmed=false}))end
 assert(f.values[trees]==63500 and f.values[terrain]==127000 and f.s.supportDistanceRamp.selection==4)
 assert(g.applied[terrain]==5 and g.rowReceipts[terrain].stage==5 and g.rowReceipts[terrain].value==127000)
 assert(g.applied[trees]==5 and g.rowReceipts[trees].stage==5 and g.rowReceipts[trees].value==63500)
 assert(f.values['wp.Runtime.LoadingRangeHLOD_Terrain']==670560 and f.values['wp.Runtime.LoadingRangeHLOD_TreesEnv']==228000)
 assert(not f.s.supportDistanceInfo.pending and f.M.feedback(f.s,6).grids==13)
 noIncreases(f,p);f.close();assert(f.values[terrain]==-1 and f.values[trees]==-1)
end)

test('selected-ten-short-forecast-does-not-require-a-new-shedding-family',function()
 local f,t=noOtherFamily();local p=snapshot(f);f.tick(t+.1,pressure())
 assert(f.s.farDistanceRamp.selection==6,
  'A fresh funded short forecast on the exact confirmed selected10 plan must use the existing bounded grace even without another family to shed')
 assert(f.s.farDistanceRamp.activePriority.work==false,'unchanged four-row support footprint is not released-memory work')
 for i=2,15 do f.tick(t+i/10,pressure({used=526020+i*1000}))end
 -- The destructive demand ends before2s; keep the latch active for its
 -- normal15s recovery, without treating the latch itself as continued demand.
 for i=16,150 do f.tick(t+i/10,pressure({used=541020,projectedObjects=541020,objectGrowthSlotsPerSecond=0,objectForecastConfirmed=false}))end
 assert(f.s.farDistanceRamp.selection==6 and f.values['fg.CullDistanceScale.DistantTrees']==10)
 assert(f.s.farDistanceRamp.pressureGrace.closed and f.s.farDistanceRamp.pressureGrace.startedAt==t+.1)
 noIncreases(f,p);f.close()
end)

test('continued-fresh-demand-reduces-at-the-original-two-second-deadline',function()
 local f,t=noOtherFamily();local p=snapshot(f);f.tick(t+.1,pressure())
 assert(f.s.farDistanceRamp.selection==6)
 for i=2,19 do f.tick(t+i/10,pressure({used=526020+i*500}))end
 assert(f.s.farDistanceRamp.selection==6)
 for i=20,24 do f.tick(t+i/10,pressure({used=526020+i*500}))end
 assert(f.s.farDistanceRamp.selection==5 and not f.s.worldDistance.supportTreeBridge)
 for i=25,45 do f.tick(t+i/10,pressure({used=526020+i*500}))end
 assert(f.s.farDistanceRamp.selection<5,'continuing demand must still escalate after a fresh post-reduction window')
 noIncreases(f,p);f.close()
end)

test('both-budgets-qualification-and-exact-confirmed-plan-are-required',function()
 for _,kind in ipairs({'objects','commit','unknown-growth','unknown-drain','busy','unconfirmed','selected-five'})do
  local f,t
  if kind=='selected-five'then
   f,t=ready(5);f.tick(t+.1,pressure({objectPressureEpoch=1}),5)
   for i=2,120 do f.tick(t+i/10,healthy(),5)end;t=t+12
   assert(f.s.distanceRamp.selection==0 and f.s.farDistanceRamp.selection==5)
  else f,t=noOtherFamily()end
  local q=pressure();local selection
  if kind=='objects'then q.used=622824;q.projectedObjects=1186824;q.objectGrowthSlotsPerSecond=56400
  elseif kind=='commit'then q.commit=2180;q.projectedCommit=0;q.commitDrainMBPerSecond=400
  elseif kind=='unknown-growth'then q.objectGrowthSlotsPerSecond=false
  elseif kind=='unknown-drain'then q.commitDrainMBPerSecond=false
  elseif kind=='busy'then q.reusableKnown=false;q.capacityState=4
  elseif kind=='unconfirmed'then f.s.worldDistance.confirmedFarGeneration=-1
  else selection=5 end
  f.tick(t+.1,q,selection)
  assert(f.s.farDistanceRamp.selection<(selection or 6),kind..' borrowed an unavailable no-work grace')
  f.close()
 end
end)

test('cached-publications-epochs-and-family-switches-do-not-renew-grace',function()
 local f,t=noOtherFamily();f.tick(t+.1,pressure());local began=f.s.farDistanceRamp.pressureGrace.startedAt
 f.tick(t+1.1,pressure({objectPressureEpoch=3}));assert(f.s.farDistanceRamp.pressureGrace.startedAt==began)
 local q=pressure({objectPressureEpoch=3,seq=math.floor((t+1.3)*10000)+1,observed=t+1.3})
 f.tick(t+1.3,q);f.tick(t+2.2,q)
 assert(f.s.farDistanceRamp.pressureGrace.closed and f.s.farDistanceRamp.pressureGrace.startedAt==began,
  'a cached but fresh token must close permission by wall time')
 f.tick(t+2.3,pressure({objectPressureEpoch=3,used=540000}));assert(f.s.farDistanceRamp.selection==5)
 f.close()
 local f,t=noOtherFamily();f.tick(t+.1,pressure());local began=f.s.farDistanceRamp.pressureGrace.startedAt
 f.tick(t+1.1,pressure({memoryFallback=true,memoryFallbackHard=false}))
 assert(f.s.farDistanceRamp.pressureGrace.closed and f.s.farDistanceRamp.pressureGrace.startedAt==began)
 f.tick(t+1.2,pressure({objectPressureEpoch=3}));assert(f.s.farDistanceRamp.selection<6)
 assert(f.s.farDistanceRamp.pressureGrace.startedAt==began);f.close()
end)

test('surface-retention-cannot-mask-hard-stale-debt-exit-or-foreign-controls',function()
 for _,kind in ipairs({'object-hard','object-floor','memory-hard','commit-floor','stale','unknown','debt','exit','foreign-terrain'})do
  local f,t=noOtherFamily();assert(f.s.worldDistance.supportTreeBridge);local q=pressure();local h,r
  if kind=='object-hard'then q.objectFallbackHard=true
  elseif kind=='object-floor'then q.used=730000;q.projectedObjects=730000
  elseif kind=='memory-hard'then q.memoryFallback=true;q.memoryFallbackHard=true
  elseif kind=='commit-floor'then q.commit=1535;q.projectedCommit=1535
  elseif kind=='stale'then q.observed=t-2
  elseif kind=='unknown'then q.known=false
  elseif kind=='debt'then h,r=f.M.hasRangeDebt,f.M.restoreRangesFresh;f.M.hasRangeDebt=function()return true end;f.M.restoreRangesFresh=function()return false end
  elseif kind=='exit'then f.s.exitRequestClock=t
  else f.values[terrain]=12345 end
  for i=1,20 do f.tick(t+i/10,q)end
  assert(not f.s.worldDistance.supportTreeBridge,kind..' retained surface exception')
  if kind=='foreign-terrain'then assert(f.values[terrain]==12345)end
  if h then f.M.hasRangeDebt,f.M.restoreRangesFresh=h,r end
  f.close()
 end
end)
assert(n>0,'Unknown surface/grace selector')
print('PASS '..n..' owned surface and bounded selected10 grace groups; no far-water/material pixel guarantee')
