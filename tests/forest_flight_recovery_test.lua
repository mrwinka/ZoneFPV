-- Same immutable owned plans can have movement-only completion pulses.
-- Financial observations are scalar admission, never cell/GPU readiness.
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
local function backoff()
 local f=factory();f.complete=true;local t
 for i=0,1400 do t=i/10;f.tick(t,healthy())
  if f.s.distanceRamp.selection==6 and not f.s.worldDistance.pending then break end
 end
 assert(f.s.distanceRamp.selection==6)
 f.tick(t+.1,healthy({used=622824,projectedObjects=1186824,objectFallback=true,
  objectFallbackHard=false,objectIncreaseLimited=true,objectForecastConfirmed=true,
  objectGrowthSlotsPerSecond=56400,objectSettled=false}))
 t=t+.1;assert(f.s.farDistanceRamp.selection==5)
 for i=1,20 do f.tick(t+i/10,healthy())end;t=t+2
 assert(not f.s.farDistanceInfo.pending and not f.s.supportDistanceInfo.pending)
 return f,t
end
local n=0
local function test(name,fn)if mode=='all'or mode==name then fn();n=n+1;print('PASS '..name)end end

test('intermittent-movement-pending-does-not-erase-financial-recovery',function()
 local f,t=backoff();local g=f.s.worldDistance;local a=g.treeArea;local support=g.support
 local generation=g.coverageGeneration;local supportGeneration=support.coverageGeneration
 local promoted=false;local pendingSeen=false
 for i=1,600 do
  f.complete=i%20>=5
  local pending=f.s.farDistanceInfo.pending or f.s.supportDistanceInfo.pending
  pendingSeen=pendingSeen or pending
  local coherent=not pending and a.complete and (not support.treeArea or support.treeArea.complete)
  f.tick(t+i/10,healthy())
  assert(g.treeArea==a and g.support==support,'Movement must retain exact source identities')
  if f.s.farDistanceRamp.selection>5 then
   assert(coherent,'Financial dwell cannot grant from latest pending receipts')
   promoted=true;break
  end
  assert(g.coverageGeneration==generation and support.coverageGeneration==supportGeneration,
   'Control must use unchanged generations and no new physical attempt')
 end
 assert(pendingSeen)
 assert(promoted,
  'Intermittent same-plan streaming pending must not erase a fresh strong-budget recovery window forever; grant when current receipts close')
 f.complete=true;f.close()
end)

test('continuous-pending-holds-grant-until-current-cohort-closes',function()
 local f,t=backoff();f.complete=false
 for i=1,600 do f.tick(t+i/10,healthy());assert(f.s.farDistanceRamp.selection==5)end
 assert(f.s.farDistanceInfo.pending and f.s.supportDistanceInfo.pending)
 f.complete=true
 for i=601,630 do f.tick(t+i/10,healthy())end
 assert(f.s.farDistanceRamp.selection==6,
  'A later coherent receipt may spend the completed financial window without another10s static-camera wait')
 f.close()
end)

test('new-attempt-generation-gap-or-unsafe-budget-restarts-financial-dwell',function()
 for _,boundary in ipairs({'attempt','generation','gap','unsafe-projection'})do
  local f,t=backoff();f.complete=false
  for i=1,250 do f.tick(t+i/10,healthy())end;t=t+25
  if boundary=='attempt'then f.s.farDistanceRamp.lastAttemptedLoadAt=t+.1
  elseif boundary=='generation'then
   local g=f.s.worldDistance;g.coverageGeneration=g.coverageGeneration+1
   g.coverageChangedAt=t+.1;g.coverageChangedSeq=math.floor((t+.1)*10000)+1
  elseif boundary=='gap'then t=t+1.1
  else f.tick(t+.1,healthy({projectedObjects=600000}));t=t+.1 end
  f.complete=true
  for i=1,90 do f.tick(t+i/10,healthy());assert(f.s.farDistanceRamp.selection==5,boundary..' reused old financial time')end
  for i=91,145 do f.tick(t+i/10,healthy())end
  assert(f.s.farDistanceRamp.selection==6,boundary..' did not permit a full new qualified window')
  f.close()
 end
end)
assert(n>0,'Unknown movement recovery group')
print('PASS '..n..' moving-cohort recovery groups; actual world module, no residency/GPU claim')
