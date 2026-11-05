-- Independent behavioral checks of real world Lua with the existing UMG-free
-- typed UE fixture. No production writes or actual residency/pixel assertion.
local source=arg[1]or'mod/Scripts/world_distance.lua'
local mode=arg[2]or'all'
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=true
local factory=dofile('tests/essential_ground_route_test.lua')
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=nil
local distant='fg.CullDistanceScale.DistantTrees'
local function healthy(extra)
 local q={used=400000,projectedObjects=400000,objectBudgetKnown=true,objectSettled=true,
  objectFallback=false,objectFallbackHard=false,objectForecastConfirmed=false,
  objectIncreaseLimited=false,objectPressureEpoch=1,objectGrowthSlotsPerSecond=0,commitDrainMBPerSecond=0}
 for k,v in pairs(extra or{})do q[k]=v end
 return q
end
local function pressure(used,growth)
 return {used=used or 550000,projectedObjects=900000,objectBudgetKnown=true,
  objectFallback=true,objectFallbackHard=false,objectPressureEpoch=1,
  objectForecastConfirmed=true,objectIncreaseLimited=true,objectSettled=false,
  objectGrowthSlotsPerSecond=growth or 30000,commitDrainMBPerSecond=0}
end
local function ready()
 local f=factory();f.complete=true
 local t=f.untilTrue(function()return f.s.farDistanceRamp.selection==6
  and not f.s.farDistanceInfo.pending and not f.s.worldDistance.pending end,0,90)
 return f,t
end
local function forest(f)return f.s.worldDistance and f.s.worldDistance.treeArea end
local function tickHealthy(f,first,last,extra)
 for i=0,math.floor((last-first)*10+.001)do f.tick(first+i/10,healthy(extra))end
end
local function soften(f,t,target)
 for i=1,150 do
  t=t+.1;f.tick(t,pressure(530000+i*500))
  if f.s.farDistanceRamp.selection==target then return t end
 end
 error('confirmed continuing forecast did not reach requested test backoff')
end
local function latestOptional(f,t)
 for i=1,600 do
  t=t+.1;f.tick(t,healthy())
  local r=f.s.distanceRamp
  if r and r.lastAttemptedLoadAt and r.lastAttemptedLoadAt>=t-.001 then return t end
 end
 error('no actual optional-family increasing attempt observed')
end
local function snapshot(f)
 local p={events=#f.events,values={}}
 for k,v in pairs(f.values)do p.values[k]=v end
 return p
end
local function noIncreases(f,p)
 for i=p.events+1,#f.events do
  local k,v=f.events[i]:match('^cvar%-write:([^=]+)=(.+)$');v=tonumber(v)
  if k and v then
   assert(type(p.values[k])=='number'and v<=p.values[k],'pressure admitted increasing setter: '..f.events[i])
   p.values[k]=v
  end
 end
end
local n=0
local function test(name,fn)if mode=='all'or mode==name then fn();n=n+1;print('PASS '..name)end end

test('soft-ceiling-retries-one-stage-after-healthy-window',function()
 local f,t=ready();t=soften(f,t,3)
 local stopped=t;local r=f.s.farDistanceRamp;local pressureAt=r.softPressureAt or stopped
 local permitted=math.max(stopped+10,pressureAt+30)
 tickHealthy(f,stopped+.1,permitted-.1)
 assert(r.selection<=3,'soft backoff cannot retry before30s pressure cooldown and10s fresh recovery')
 tickHealthy(f,permitted,permitted+3)
 assert(r.selection==4,'Recovered soft pressure must permit one higher3x stage, rather than a permanent2x flight ceiling')
 assert(r.softCeiling==4,'A single recovery grant cannot restore the entire selected10x ceiling')
 tickHealthy(f,permitted+3.1,permitted+6)
 assert(r.selection==4,'The same healthy window cannot finance another higher stage')
 f.close()
end)

test('requested-forest-priority-survives-recovered-soft-cap',function()
 local f,t=ready();t=soften(f,t,5)
 assert(f.s.farDistanceRamp.selection==5)
 tickHealthy(f,t+.1,t+24)
 assert(f.s.farDistanceRamp.selection==5,'Control must remain below requested10x before retry cooldown')
 assert(f.s.distanceRamp.selection==0,'Optional geometry cannot spend headroom merely because the learned5x soft cap is fulfilled')
 f.close()
end)

test('optional-shedding-grace-needs-an-affordable-two-second-reserve',function()
 -- The exact recent log counterexample:163608 spare at56400 slots/s cannot
 -- finance2s plus the unchanged65536 reserve. Latest-writer attribution alone
 -- is not evidence of affordable unloading.
 local f,t=ready();t=latestOptional(f,t)
 local p=snapshot(f);f.tick(t+.1,pressure(622824,56400))
 assert(786432-622824-56400*2<65536)
 assert(f.s.distanceRamp.selection==0 and f.s.farDistanceRamp.selection==5,
  'Unfunded optional-first grace must not hold forest10x for an unconditional2s')
 noIncreases(f,p);f.close()
 local g,u=ready();u=latestOptional(g,u)
 local before=snapshot(g);g.tick(u+.1,pressure(532940,27269))
 assert(786432-532940-27269*2>=65536)
 assert(g.s.distanceRamp.selection==0 and g.s.farDistanceRamp.selection==6,
  'Fresh affordable latest-optional pressure may first shed detail while preserving the admitted forest')
 for i=2,18 do g.tick(u+i/10,pressure(532940+i*100,27269))end
 assert(g.s.farDistanceRamp.selection==6,'The bounded optional grace must not spend cached time before its actual reduction')
 for i=19,35 do g.tick(u+i/10,pressure(532940+i*100,27269))end
 assert(g.s.farDistanceRamp.selection<=5,'Continuing severe official demand must not retain10x indefinitely after optional grace')
 noIncreases(g,before);g.close()
end)

test('hard-and-legacy-ceilings-never-requalify-upward',function()
 for _,hard in ipairs({false,true})do
  local f,t=ready()
  if hard then
   local q=pressure(730000);q.objectFallbackHard=true;f.tick(t+.1,q)
   assert(f.s.farDistanceRamp.selection==0 and f.s.farDistanceRamp.objectCeiling~=nil)
  else f.s.farDistanceRamp.objectCeiling=3;f.tick(t+.1,healthy())end
  local r=f.s.farDistanceRamp;local ceiling=r.objectCeiling
  tickHealthy(f,t+.2,t+95)
  assert(r.objectCeiling==ceiling and r.selection<=ceiling,'Actual or unknown legacy ceiling must remain monotonic under later healthy soft-retry observations')
  f.close()
 end
end)

test('freshness-qualification-and-capacity-reset-soft-recovery',function()
 for _,kind in ipairs({'gap','qualification','capacity','weak-projection'})do
  local f,t=ready();t=soften(f,t,5)
  local r=f.s.farDistanceRamp;local start=math.max(t,r.softPressureAt or t)+25
  tickHealthy(f,start,start+8)
  assert(r.selection==5)
  local boundary=start+8.1
  if kind=='gap'then boundary=start+9.5;f.tick(boundary,healthy())
  elseif kind=='qualification'then f.tick(boundary,healthy({capacityState=4,reusableKnown=false}))
  elseif kind=='capacity'then f.tick(boundary,healthy({maximum=800000}))
  else f.tick(boundary,healthy({projectedObjects=530000}))end
  local reset=boundary+.1
  tickHealthy(f,reset,reset+9.5)
  assert(r.selection<=5,'A boundary cannot reuse an earlier nearly complete10s healthy window: '..kind)
  assert(not r.softCeiling or r.softCeiling<=5,'A boundary must not grant an unseen higher soft ceiling: '..kind)
  f.close()
 end
end)

test('changed-provider-plan-cannot-borrow-old-recovery-time',function()
 local f,t=ready();t=soften(f,t,5)
 local r=f.s.farDistanceRamp;local start=math.max(t,r.softPressureAt or t)+25
 tickHealthy(f,start,start+8)
 local g=f.s.worldDistance;local a=forest(f);assert(a)
 -- A stale receipt for this same physical provider must be recollected, rather
 -- than using its previous plan's almost-complete recovery authorization.
 a.generation=(a.generation or 0)-1
 f.tick(start+8.1,healthy())
 tickHealthy(f,start+8.2,start+17.5)
 assert(r.selection<=5 and(not r.softCeiling or r.softCeiling<=5),
  'A replaced/stale provider-plan receipt cannot authorize retry from the old recovery clock')
 f.close()
end)
test('slow-native-support-receipts-do-not-strand-soft-retry',function()
 local f=factory({getCost=.003});f.complete=true
 local t=f.untilTrue(function()return f.s.farDistanceRamp.selection==5 and not f.s.farDistanceInfo.pending end,0,90)
 assert(f.s.supportDistanceRamp and f.s.supportDistanceRamp.selection==0,'Control must keep support native until requested forest10x closes')
 f.tick(t+.1,pressure());t=t+.1
 local r=f.s.farDistanceRamp;local reduced=r.selection
 assert(reduced>0 and reduced<5)
 tickHealthy(f,t+.1,t+75)
 assert(r.selection>reduced,'Fair3ms row-read slices must eventually prove native support and requalify a soft forest retry; requiring all4reads inside1s cannot strand it')
 f.close()
end)
assert(n>0,'unknown soft-retry group')
print('PASS '..n..' independent forest soft-retry groups; injected public-resource authority, no game/pixel/cost claim')
