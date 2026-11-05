local source=arg[1]or'mod/Scripts/world_distance.lua'
local mode=arg[2]or'all'
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=true
local factory=dofile('tests/essential_ground_route_test.lua')
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=nil
local tree='wp.Runtime.LoadingRangeTreesEnv';local terrain='wp.Runtime.LoadingRangeTerrain'
local function healthy(extra)
 local q={used=400000,projectedObjects=400000,objectBudgetKnown=true,objectSettled=true,
  objectFallback=false,objectFallbackHard=false,objectPressureEpoch=1,objectIncreaseLimited=false,
  objectForecastConfirmed=false,objectGrowthSlotsPerSecond=0,commitDrainMBPerSecond=0,
  memoryFallback=false,memoryFallbackHard=false,memoryPressureEpoch=1,memoryForecastConfirmed=false}
 for k,v in pairs(extra or{})do q[k]=v end;return q
end
local function pressure(extra)
 local q=healthy({used=669387,projectedObjects=887930,objectFallback=true,objectIncreaseLimited=true,
  objectForecastConfirmed=true,objectGrowthSlotsPerSecond=21854.3,objectSettled=false})
 for k,v in pairs(extra or{})do q[k]=v end;return q
end
local function ready(stage)
 local f=factory();f.complete=true;local t
 for i=0,1800 do t=i/10;f.tick(t,healthy())
  if f.s.farDistanceRamp.selection==6 and f.s.supportDistanceRamp.selection==(stage or 5)
   and not f.s.supportDistanceInfo.pending and not f.s.farDistanceInfo.pending then return f,t end
 end
 error('control did not reach coherent working forest/support')
end
local function snapshot(f)local p={first=#f.events,values={}};for k,v in pairs(f.values)do p.values[k]=v end;return p end
local function noIncreases(f,p)
 for i=p.first+1,#f.events do
  local name,value=f.events[i]:match('^cvar%-write:([^=]+)=(.+)$');value=tonumber(value)
  if name then assert(value<=p.values[name],'retention admitted '..name);p.values[name]=value end
  assert(f.events[i]~='call:camera:AddComponentByClass'and f.events[i]~='call:camera:FinishAddComponent'
   and f.events[i]~='call:component:EnableStreamingSource','retention added/enabled a source')
 end
end
local function soften(f,t)
 for i=1,15 do f.tick(t+i/10,pressure())end;return t+1.5
end
local n=0
local function test(name,fn)if mode=='all'or mode==name then fn();n=n+1;print('PASS '..name)end end

test('prior-confirmed-tree-support-does-not-open-a-new-handoff-gap',function()
 local f,t=ready();assert(f.values[tree]==63500)
 local p=snapshot(f);local a=f.s.worldDistance.treeArea;local ground=f.s.worldDistance.support.treeArea
 t=soften(f,t)
 assert(f.s.farDistanceRamp.selection==6 and f.s.supportDistanceRamp.selection==4)
 assert(f.values[tree]==63500,
  'Soft shedding may reduce Terrain but must retain the already-owned635m TreesEnv bridge while confirmed Baked10 stays active')
 assert(f.values[terrain]==127000 and f.values['wp.Runtime.LoadingRangeHLOD_Terrain']==670560
  and f.values['wp.Runtime.LoadingRangeHLOD_TreesEnv']==228000)
 local g=f.s.worldDistance;local si=f.s.supportDistanceInfo
 assert(g.treeArea==a and g.support.treeArea==ground and g.supportTreeBridge)
 assert(g.applied[tree]==5 and g.rowReceipts[tree].stage==5 and g.rowReceipts[tree].value==63500)
 assert(g.applied[terrain]==5 and g.rowReceipts[terrain].stage==5 and g.rowReceipts[terrain].value==127000)
 assert(si.selection==4 and si.confirmedSelection==4 and not si.pending)
 local status=f.M.feedback(f.s,6);assert(status.total==13 and status.grids==13 and status.farMilli==10000)
 noIncreases(f,p);f.close();assert(f.values[tree]==-1)
end)

test('never-admitted-five-cannot-create-a-new-bridge-request',function()
 local f,t=ready(4);assert(f.values[tree]==38100)
 local p=snapshot(f);t=soften(f,t)
 assert(not f.s.worldDistance.supportTreeBridge and f.values[tree]<=38100)
 noIncreases(f,p);f.close()
end)

test('foreign-actual-value-cannot-borrow-a-cached-owned-receipt',function()
 local f,t=ready();f.values[tree]=12345;local p=snapshot(f);t=soften(f,t)
 assert(f.values[tree]==12345,'a cached old journal must not force a foreign TreesEnv value back to635m')
 assert(not f.s.worldDistance.supportTreeBridge and f.s.worldDistance.foreign[tree])
 assert(f.s.supportDistanceInfo.pending and f.M.feedback(f.s,6).grids<13,'foreign support cannot count as coherent coverage')
 noIncreases(f,p);f.close();assert(f.values[tree]==12345)
end)

test('hard-stale-memory-exit-and-forest-reduction-release-the-bridge',function()
 for _,kind in ipairs({'object-hard','object-floor','commit-floor','memory-soft','stale','known-false','unqualified','debt','exit','forest-reduction'})do
  local f,t=ready();t=soften(f,t);assert(f.s.worldDistance.supportTreeBridge)
  local q=pressure({used=400000,projectedObjects=400000,objectGrowthSlotsPerSecond=0})
  if kind=='object-hard'then q.objectFallbackHard=true
  elseif kind=='object-floor'then q.used=730000;q.projectedObjects=730000
  elseif kind=='commit-floor'then q.commit=1535;q.projectedCommit=1535
  elseif kind=='memory-soft'then q.memoryFallback=true;q.memoryFallbackHard=false
  elseif kind=='stale'then q.observed=t-2
  elseif kind=='known-false'then q.known=false
  elseif kind=='unqualified'then q.reusableKnown=false;q.capacityState=4
  elseif kind=='debt'then
   f.restoreHasDebt,f.restoreFresh=f.M.hasRangeDebt,f.M.restoreRangesFresh
   f.M.hasRangeDebt=function()return true end;f.M.restoreRangesFresh=function()return false end
  elseif kind=='exit'then f.s.exitRequestClock=t
  else q=pressure({used=680000,projectedObjects=1200000,objectGrowthSlotsPerSecond=52000})end
  for i=1,35 do f.tick(t+i/10,q)end
  assert(not f.s.worldDistance.supportTreeBridge,kind..' cannot retain the bridge exception')
  if kind~='exit'and kind~='unqualified'and kind~='debt'then assert(f.s.farDistanceRamp.selection<6)end
  if f.restoreHasDebt then f.M.hasRangeDebt=f.restoreHasDebt;f.M.restoreRangesFresh=f.restoreFresh end
  f.close();assert(f.values[tree]==-1)
 end
end)

test('movement-pending-cannot-forge-a-completed-support-plan',function()
 local f,t=ready();t=soften(f,t);local p=snapshot(f)
 f.complete=false
 for i=1,25 do f.tick(t+i/10,pressure({used=400000,projectedObjects=400000,objectGrowthSlotsPerSecond=0}))end
 assert(f.values[tree]==63500 and f.s.farDistanceRamp.selection==6)
 assert(f.s.supportDistanceInfo.pending and f.M.feedback(f.s,6).grids<13)
 f.complete=true
 for i=26,40 do f.tick(t+i/10,healthy())end
 assert(not f.s.supportDistanceInfo.pending and f.M.feedback(f.s,6).grids==13)
 noIncreases(f,p);f.close()
end)
assert(n>0,'Unknown support-bridge selector')
print('PASS '..n..' already-owned support bridge groups; no generated-tree/pixel guarantee')
