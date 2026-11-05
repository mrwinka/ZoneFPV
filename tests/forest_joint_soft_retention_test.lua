local source=arg[1]or'mod/Scripts/world_distance.lua'
local mode=arg[2]or'all'
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=true
local factory=dofile('tests/essential_ground_route_test.lua')
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=nil
local function healthy(extra)
 local q={used=400000,projectedObjects=400000,objectBudgetKnown=true,objectSettled=true,
  objectFallback=false,objectFallbackHard=false,objectPressureEpoch=1,objectIncreaseLimited=false,
  memoryFallback=false,memoryFallbackHard=false,memoryPressureEpoch=1}
 for k,v in pairs(extra or{})do q[k]=v end;return q
end
local function object(extra)
 local q=healthy({used=622824,projectedObjects=1186824,objectFallback=true,objectFallbackHard=false,
  objectIncreaseLimited=true,objectForecastConfirmed=true,objectGrowthSlotsPerSecond=56400,objectSettled=false})
 for k,v in pairs(extra or{})do q[k]=v end;return q
end
local function joint(extra)
 local q=object({used=500000,projectedObjects=900000,objectGrowthSlotsPerSecond=10000,
  commit=2294,ram=916,projectedCommit=0,commitDrainMBPerSecond=348.1,
  memoryFallback=true,memoryFallbackHard=false,memoryForecastConfirmed=true})
 for k,v in pairs(extra or{})do q[k]=v end;return q
end
local function ready()
 local f=factory();f.complete=true;local t
 for i=0,1500 do t=i/10;f.tick(t,healthy())
  if f.s.distanceRamp.selection==6 and not f.s.worldDistance.pending then break end
 end
 assert(f.s.distanceRamp.selection==6)
 f.tick(t+.1,object());t=t+.1
 for i=1,8 do f.tick(t+i/10,object())end;t=t+.8
 assert(f.s.farDistanceRamp.selection==5 and not f.s.farDistanceInfo.pending)
 return f,t
end
local function snapshot(f)local p={events=#f.events,values={}};for k,v in pairs(f.values)do p.values[k]=v end;return p end
local function noIncreases(f,p)
 for i=p.events+1,#f.events do
  local name,value=f.events[i]:match('^cvar%-write:([^=]+)=(.+)$');value=tonumber(value)
  if name then assert(value<=p.values[name],'joint pressure increased '..name);p.values[name]=value end
  assert(f.events[i]~='call:camera:AddComponentByClass'and f.events[i]~='call:camera:FinishAddComponent'
   and f.events[i]~='call:component:EnableStreamingSource','joint pressure admitted a source')
 end
end
local n=0
local function test(name,fn)if mode=='all'or mode==name then fn();n=n+1;print('PASS '..name)end end

test('funded-joint-soft-pressure-reduces-owned-coverage-without-native-reset',function()
 local f,t=ready();local a=f.s.worldDistance.treeArea.object.__raw;local p=snapshot(f)
 local q=joint();assert(q.commit-q.commitDrainMBPerSecond*2>=1536 and 786432-q.used-q.objectGrowthSlotsPerSecond*2>=65536)
 f.tick(t+.1,q)
 assert(f.s.farDistanceRamp.selection==4 and a.enabled and not a.dead,
  'Funded explicit joint-soft pressure must reduce prior5x to3x, not destroy the confirmed owned source')
 assert(f.s.distanceRamp.selection==0 and f.s.supportDistanceRamp.selection==0)
 for i=2,25 do f.tick(t+i/10,joint({used=500000+i*50,commit=2294-i*2}))end
 assert(f.s.farDistanceRamp.selection<=3 and f.s.farDistanceRamp.selection>=1 and a.enabled and not a.dead,
  'Continuing fresh demand must reduce further after the latest mutation while both budgets stay funded')
 noIncreases(f,p);f.close()
end)

test('joint-retention-requires-both-funded-budgets-and-explicit-soft-authority',function()
 for _,kind in ipairs({'commit-unfunded','objects-unfunded','commit-actual','objects-actual',
  'memory-hard','object-hard','missing-severity','stale','unqualified','exit'})do
  local f,t=ready();local a=f.s.worldDistance.treeArea.object.__raw;local q=joint()
  if kind=='commit-unfunded'then q.commit=2180;q.commitDrainMBPerSecond=400
  elseif kind=='objects-unfunded'then q.used=622824;q.objectGrowthSlotsPerSecond=56400
  elseif kind=='commit-actual'then q.commit=1535
  elseif kind=='objects-actual'then q.used=721000
  elseif kind=='memory-hard'then q.memoryFallbackHard=true
  elseif kind=='object-hard'then q.objectFallbackHard=true
  elseif kind=='missing-severity'then q.memoryFallbackHard=nil
  elseif kind=='stale'then q.observed=t-2
  elseif kind=='unqualified'then q.reusableKnown=false;q.capacityState=4
  else f.s.exitRequestClock=t end
  f.tick(t+.1,q)
  for i=2,15 do f.tick(t+i/10,q)end
  assert(f.s.farDistanceRamp.selection==0 and a.dead,kind..' must preserve the conservative native path')
  f.close()
 end
end)

test('cached-pair-and-single-family-transitions-never-renew-an-allowance',function()
 local f,t=ready();local p=snapshot(f)
 local q=joint({seq=900000,observed=t+.1});f.tick(t+.1,q)
 assert(f.s.farDistanceRamp.selection==4)
 for i=2,8 do f.tick(t+i/10,q)end
 assert(f.s.farDistanceRamp.selection==4,'Cached joint token cannot repeat reductions or finance increases')
 f.tick(t+.9,joint({memoryPressureEpoch=2}))
 assert(f.s.farDistanceRamp.selection<=3,'A changed pressure pair must not renew the former larger allowance')
 local ceiling=f.s.farDistanceRamp.selection
 f.tick(t+1,joint({objectFallback=false,memoryPressureEpoch=2}))
 assert(f.s.farDistanceRamp.selection<=ceiling,'Clearing one family cannot raise retained coverage')
 f.tick(t+1.1,joint({memoryPressureEpoch=2}))
 assert(f.s.farDistanceRamp.selection<=ceiling,'Rejoining the pair cannot renew a grace or raise the ceiling')
 noIncreases(f,p);f.close()
end)
assert(n>0,'Unknown joint-soft selector')
print('PASS '..n..' joint-soft retention groups; actual world module, scalar budgets only, no GPU/residency guarantee')
