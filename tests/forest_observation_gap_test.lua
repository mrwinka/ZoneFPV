local source=arg[1]or'mod/Scripts/world_distance.lua'
local mode=arg[2]or'all'
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=true
local factory=dofile('tests/essential_ground_route_test.lua')
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=nil
local far='fg.CullDistanceScale.DistantTrees'
local function healthy(extra)
 local q={used=400000,projectedObjects=400000,objectBudgetKnown=true,objectSettled=true,
  objectFallback=false,objectFallbackHard=false,objectPressureEpoch=1,objectIncreaseLimited=false,
  objectForecastConfirmed=false,objectGrowthSlotsPerSecond=0,commitDrainMBPerSecond=0,
  memoryFallback=false,memoryFallbackHard=false,memoryPressureEpoch=1,memoryForecastConfirmed=false}
 for k,v in pairs(extra or{})do q[k]=v end;return q
end
local function pressure(extra)
 local q=healthy({used=550000,projectedObjects=900000,objectFallback=true,objectFallbackHard=false,
  objectIncreaseLimited=true,objectForecastConfirmed=true,objectGrowthSlotsPerSecond=20000,objectSettled=false})
 for k,v in pairs(extra or{})do q[k]=v end;return q
end
local function ready()
 local f=factory();f.complete=true;local t
 for i=0,1400 do t=i/10;f.tick(t,healthy())
  if f.s.distanceRamp.selection==6 and not f.s.worldDistance.pending then break end
 end
 assert(f.s.distanceRamp.selection==6 and f.s.supportDistanceRamp.selection==5)
 return f,t
end
local function snapshot(f)local p={first=#f.events,values={}};for k,v in pairs(f.values)do p.values[k]=v end;return p end
local function noIncreases(f,p)
 for i=p.first+1,#f.events do
  local name,value=f.events[i]:match('^cvar%-write:([^=]+)=(.+)$');value=tonumber(value)
  if name then assert(value<=p.values[name],'retention admitted '..name);p.values[name]=value end
  assert(f.events[i]~='call:camera:AddComponentByClass'and f.events[i]~='call:camera:FinishAddComponent'
   and f.events[i]~='call:component:EnableStreamingSource','retention admitted a source')
 end
end
local function retainedSetup()
 local f,t=ready();local a=f.s.worldDistance.treeArea.object.__raw
 for i=1,5 do f.tick(t+i/10,pressure())end;t=t+.5
 assert(f.s.farDistanceRamp.selection==6 and a.enabled and not a.dead)
 return f,t,a
end
local n=0
local function test(name,fn)if mode=='all'or mode==name then fn();n=n+1;print('PASS '..name)end end

test('fresh-funded-post-hitch-keeps-the-already-owned-forest',function()
 local f,t,a=retainedSetup();local p=snapshot(f)
 local hold=f.s.farDistanceRamp.forecastRetention
 local grace=f.s.farDistanceRamp.pressureGrace;local started=grace.startedAt
 f.tick(t+1.166,pressure({used=332937,projectedObjects=347788,objectGrowthSlotsPerSecond=1485.1}))
 assert(f.s.farDistanceRamp.selection==6 and f.values[far]==10 and a.enabled and not a.dead,
  'A fresh qualified post-hitch publication funding both reserves must retain the already confirmed10x source, not reset it to native1x')
 assert(f.s.farDistanceRamp.forecastRetention==hold and hold.grace==false)
 assert(f.s.farDistanceRamp.pressureGrace==grace and grace.startedAt==started and grace.closed==true,
  'A gap must close the old grace, never create or renew an allowance')
 noIncreases(f,p);f.close()
end)

test('post-gap-needs-fresh-qualified-both-current-and-projected-funds',function()
 for _,kind in ipairs({'stale','object-projection','commit-projection','object-current','commit-current',
  'thin-object-current','thin-object-projection','thin-commit-current','thin-commit-projection',
  'unqualified','object-hard','memory-hard','unknown-severity','exit'})do
  local f,t,a=retainedSetup();local q=pressure({used=332937,projectedObjects=347788,objectGrowthSlotsPerSecond=1485.1})
  if kind=='stale'then q.observed=t-1
  elseif kind=='object-projection'then q.projectedObjects=800000
  elseif kind=='commit-projection'then q.projectedCommit=1535
  elseif kind=='object-current'then q.used=721000;q.projectedObjects=721000
  elseif kind=='commit-current'then q.commit=1535;q.projectedCommit=1535
  elseif kind=='thin-object-current'then q.used=700000;q.projectedObjects=700000;q.objectGrowthSlotsPerSecond=0
  elseif kind=='thin-object-projection'then q.projectedObjects=600000;q.objectGrowthSlotsPerSecond=0
  elseif kind=='thin-commit-current'then q.commit=2200;q.projectedCommit=2200
  elseif kind=='thin-commit-projection'then q.projectedCommit=2200
  elseif kind=='unqualified'then q.reusableKnown=false;q.capacityState=4
  elseif kind=='object-hard'then q.objectFallbackHard=true
  elseif kind=='memory-hard'then q.memoryFallback=true;q.memoryFallbackHard=true
  elseif kind=='unknown-severity'then q.objectFallbackHard=nil
  else f.s.exitRequestClock=t end
  f.tick(t+1.166,q)
  assert(f.s.farDistanceRamp.selection==0,kind..' must retain the conservative native path')
  f.close()
 end
end)

test('movement-pending-retains-only-the-previously-confirmed-identical-plan',function()
 local f,t,a=retainedSetup();local p=snapshot(f);local g=f.s.worldDistance
 local generation=g.coverageGeneration;f.complete=false
 f.tick(t+.1,pressure({used=332937,projectedObjects=347788,objectGrowthSlotsPerSecond=1485.1}))
 f.tick(t+1.3,pressure({used=332937,projectedObjects=347788,objectGrowthSlotsPerSecond=1485.1}))
 assert(f.s.farDistanceRamp.selection==6 and a.enabled and not a.dead and g.coverageGeneration==generation)
 noIncreases(f,p);f.complete=true;f.close()
end)

test('post-gap-does-not-borrow-pre-gap-drain-or-renew-grace',function()
 local f,t,a=retainedSetup();local p=snapshot(f)
 f.tick(t+1.166,pressure({used=332937,projectedObjects=347788,objectGrowthSlotsPerSecond=1485.1}));t=t+1.166
 assert(f.s.farDistanceRamp.selection==6)
 for i=1,19 do f.tick(t+i/10,pressure({used=550000+i*500}))end
 assert(f.s.farDistanceRamp.selection==6,'A gap cannot borrow earlier demand time')
 for i=20,24 do f.tick(t+i/10,pressure({used=550000+i*500}))end
 assert(f.s.farDistanceRamp.selection==5 and a.enabled and not a.dead,'Fresh continuing drain still reduces after the full bounded observation')
 noIncreases(f,p);f.close()
end)

test('memory-and-joint-soft-holds-use-the-same-funded-gap-boundary',function()
 for _,kind in ipairs({'memory','joint'})do
  local f,t=ready()
  local q=healthy({memoryFallback=true,memoryFallbackHard=false,memoryForecastConfirmed=false})
  if kind=='joint'then q.objectFallback=true;q.objectIncreaseLimited=true end
  for i=1,8 do f.tick(t+i/10,q)end;t=t+.8
  local r=f.s.farDistanceRamp;local stage=r.selection;local a=f.s.worldDistance.treeArea.object.__raw
  assert(stage>0 and not f.s.farDistanceInfo.pending)
  local p=snapshot(f);f.tick(t+1.166,q)
  assert(r.selection==stage and a.enabled and not a.dead,kind..' must preserve only its identical funded owned plan')
  noIncreases(f,p);f.close()
 end
end)

test('changed-or-ambiguous-owned-plan-cannot-rebase-gap-proof',function()
 for _,kind in ipairs({'generation','foreign-row','attempted-row','confirmed-owner'})do
  local f,t=retainedSetup();local g=f.s.worldDistance;local name='wp.Runtime.LoadingRangeBakedFoliageGrid'
  if kind=='generation'then g.confirmedFarGeneration=g.confirmedFarGeneration-1
  elseif kind=='foreign-row'then g.foreign[name]=true
  elseif kind=='attempted-row'then g.attempted[name]=g.last[name]
  else g.confirmedFarArea={}end
  f.tick(t+1.166,pressure({used=332937,projectedObjects=347788,objectGrowthSlotsPerSecond=1485.1}))
  assert(f.s.farDistanceRamp.selection==0,kind..' cannot borrow the retired prior coverage proof')
  f.close()
 end
end)

test('brief-missing-reading-preserves-confirmed-selected-forest',function()
 local f,t=ready()
 t=t+.1;f.tick(t,healthy())
 local a=f.s.worldDistance.treeArea.object.__raw
 local p=snapshot(f)
 for _,dt in ipairs({1.1,1.9,2.8})do
  f.tick(t+dt,healthy({observed=t,seq=math.floor(t*10000)+1}))
  assert(f.s.farDistanceRamp.selection==6 and f.values[far]==10 and a.enabled and not a.dead)
  noIncreases(f,p)
 end
 f.tick(t+2.9,healthy())
 assert(f.s.farDistanceRamp.selection==6 and f.values[far]==10)
 f.tick(t+6.1,healthy({observed=t+2.9}))
 assert(f.s.farDistanceRamp.selection==0,'a stale sample cannot extend the confirmed reserve window')
 f.close()
end)

assert(n>0,'Unknown observation-gap case')
print('PASS '..n..' observation-gap groups; actual world module, no residency/GPU claim')
