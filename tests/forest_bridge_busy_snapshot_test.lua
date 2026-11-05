local source=arg[1]or'mod/Scripts/world_distance.lua'
local mode=arg[2]or'all'
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=true
local factory=dofile('tests/essential_ground_route_test.lua')
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=nil
local tree='wp.Runtime.LoadingRangeTreesEnv'
local function healthy(extra)
 local q={used=546740,reusable=143092,projectedObjects=403648,objectBudgetKnown=true,objectSettled=true,
  objectFallback=false,objectFallbackHard=false,objectPressureEpoch=1,objectIncreaseLimited=false,
  objectForecastConfirmed=false,objectGrowthSlotsPerSecond=0,commitDrainMBPerSecond=0,
  memoryFallback=false,memoryFallbackHard=false,memoryPressureEpoch=1,memoryForecastConfirmed=false}
 for k,v in pairs(extra or{})do q[k]=v end;return q
end
local function pressure()
 return healthy({used=669387,reusable=0,projectedObjects=887930,objectFallback=true,objectIncreaseLimited=true,
  objectForecastConfirmed=true,objectGrowthSlotsPerSecond=21854.3,objectSettled=false})
end
local function ready()
 local f=factory();f.complete=true;local t
 for i=0,1800 do t=i/10;f.tick(t,healthy())
  if f.s.farDistanceRamp.selection==6 and f.s.supportDistanceRamp.selection==5
   and not f.s.supportDistanceInfo.pending and not f.s.farDistanceInfo.pending then break end
 end
 assert(f.values[tree]==63500 and f.s.supportDistanceRamp.selection==5,'control must first own full support5')
 for i=1,15 do f.tick(t+i/10,pressure())end;t=t+1.5
 assert(f.s.worldDistance.supportTreeBridge and f.s.supportDistanceRamp.selection==4)
 f.tick(t+.1,healthy());return f,t+.1
end
local function busy(extra)
 local q=healthy({reusable=0,reusableKnown=false,capacityState=4,projectedObjects=546740,
  objectSettled=false,objectIncreaseLimited=true})
 for k,v in pairs(extra or{})do q[k]=v end;return q
end
local function snapshot(f)
 local p={first=#f.events,values={}};for k,v in pairs(f.values)do p.values[k]=v end;return p
end
local function noIncreases(f,p)
 for i=p.first+1,#f.events do
  local name,value=f.events[i]:match('^cvar%-write:([^=]+)=(.+)$');value=tonumber(value)
  if name then assert(value<=p.values[name],'busy snapshot admitted '..name);p.values[name]=value end
  assert(f.events[i]~='call:camera:AddComponentByClass'and f.events[i]~='call:camera:FinishAddComponent'
   and f.events[i]~='call:component:EnableStreamingSource','busy snapshot added/enabled a source')
 end
end
local function release(f,t,q)
 for i=1,15 do f.tick(t+i/10,q)end
 assert(not f.s.worldDistance.supportTreeBridge,'unsafe/expired snapshot retained the bridge')
end
local n=0
local function test(name,fn)if mode=='all'or mode==name then fn();n=n+1;print('PASS '..name)end end

test('single104ms-busy-recycler-publication-preserves-only-owned-bridge',function()
 local f,t=ready();local p=snapshot(f);local a=f.s.worldDistance.support.treeArea
 f.tick(t+.104,busy())
 assert(f.s.worldDistance.supportTreeBridge and f.values[tree]==63500,
  'A known104ms busy available-list lock with239692 raw unused slots must not permanently cut the already-owned635m bridge')
 assert(f.s.farDistanceRamp.selection==6 and f.s.supportDistanceRamp.selection==4)
 assert(f.s.worldDistance.support.treeArea==a and f.s.worldDistance.applied[tree]==5)
 f.tick(t+.208,healthy());assert(f.values[tree]==63500 and f.s.worldDistance.supportTreeBridge)
 noIncreases(f,p);f.close()
end)

test('busy-publications-and-cached-polls-cannot-renew-the-one-second-deadline',function()
 for _,cached in ipairs({false,true})do
  local f,t=ready();local p=snapshot(f)
  for i=1,8 do
   local q=busy();if cached then q.seq=math.floor((t+.1)*10000)+1;q.observed=t+.1 end
   f.tick(t+i/10,q)
  end
  assert(f.s.worldDistance.supportTreeBridge,'funded busy interval expired too early')
  local q=busy();if cached then q.seq=math.floor((t+.1)*10000)+1;q.observed=t+.1 end
  release(f,t+.8,q);assert(f.values[tree]<=38100);noIncreases(f,p)
  for i=24,40 do f.tick(t+i/10,healthy())end
  assert(not f.s.worldDistance.supportTreeBridge and f.values[tree]<=38100,'qualified recovery created a new bridge request')
  f.close()
 end
 -- Only a fresh qualified1 publication resets the bounded busy interval.
 local f,t=ready()
 for i=1,20 do
  local p=snapshot(f);f.tick(t+i*.6-.2,busy());assert(f.s.worldDistance.supportTreeBridge);noIncreases(f,p)
  f.tick(t+i*.6,healthy());assert(f.s.worldDistance.supportTreeBridge)
 end
 f.close()
end)

test('raw-tail-and-conservative-prior-current-growth-fund-the-retention',function()
 for _,kind in ipairs({'raw-tail','prior-growth','current-growth','raw-growth','projected-commit','prior-projected-commit','commit-drain','unknown-growth','unknown-drain'})do
  local f,t=ready();local p=snapshot(f);local q=busy()
  if kind=='raw-tail'then q.used=655361;q.projectedObjects=655361
  elseif kind=='prior-growth'then f.tick(t+.1,healthy({objectGrowthSlotsPerSecond=100000}));t=t+.1
  elseif kind=='current-growth'then q.objectGrowthSlotsPerSecond=100000
  elseif kind=='raw-growth'then q.used=596740;q.projectedObjects=596740
  elseif kind=='projected-commit'then q.projectedCommit=1535
  elseif kind=='prior-projected-commit'then f.tick(t+.1,healthy({projectedCommit=1535}));t=t+.1
  elseif kind=='commit-drain'then q.commitDrainMBPerSecond=6000
  elseif kind=='unknown-growth'then q.objectGrowthSlotsPerSecond=false
  else q.commitDrainMBPerSecond=false end
  f.tick(t+.104,q);assert(not f.s.worldDistance.supportTreeBridge,kind..' falsely funded busy retention')
  noIncreases(f,p);f.close()
 end
 -- Exact131072 raw tail, no free-list credit, and zero rates are sufficient.
 local f,t=ready();f.tick(t+.1,healthy({used=655360,reusable=251712}));t=t+.1
 f.tick(t+.104,busy({used=655360,projectedObjects=655360}))
 assert(f.s.worldDistance.supportTreeBridge and f.values[tree]==63500);f.close()
end)

test('other-states-clock-capacity-and-unknown-boundaries-clear-the-bridge',function()
 for _,kind in ipairs({'state2','state3','state5','state6','known-false','future','stale','backward-seq','same-seq-new-time','capacity','raw-regression'})do
  local f,t=ready();local q=busy()
  local state=tonumber(kind:match('^state(%d)$'))
  if state then q.capacityState=state
  elseif kind=='known-false'then q.known=false
  elseif kind=='future'then q.observed=t+1
  elseif kind=='stale'then q.observed=t-2
  elseif kind=='backward-seq'then q.seq=1
  elseif kind=='same-seq-new-time'then q.seq=math.floor(t*10000)+1
  elseif kind=='capacity'then q.maximum=851968
  else q.used=546739;q.projectedObjects=546739 end
  f.tick(t+.104,q);assert(not f.s.worldDistance.supportTreeBridge,kind..' retained qualification exception');f.close()
 end
end)

test('busy-exception-cannot-mask-hard-memory-debt-foreign-or-exit',function()
 for _,kind in ipairs({'object-hard','object-floor','commit-floor','memory-soft','memory-unknown','debt','foreign','exit'})do
  local f,t=ready();local q=busy();local hasDebt,restore
  if kind=='object-hard'then q.objectFallback=true;q.objectFallbackHard=true
  elseif kind=='object-floor'then q.used=730000;q.projectedObjects=730000
  elseif kind=='commit-floor'then q.commit=1535;q.projectedCommit=1535
  elseif kind=='memory-soft'then q.memoryFallback=true
  elseif kind=='memory-unknown'then q.memoryFallback=true;q.memoryFallbackHard=nil
  elseif kind=='debt'then
   hasDebt,restore=f.M.hasRangeDebt,f.M.restoreRangesFresh
   f.M.hasRangeDebt=function()return true end;f.M.restoreRangesFresh=function()return false end
  elseif kind=='foreign'then f.values[tree]=12345
  else f.s.exitRequestClock=t end
  release(f,t,q)
  if kind=='foreign'then assert(f.values[tree]==12345)end
  if hasDebt then f.M.hasRangeDebt,f.M.restoreRangesFresh=hasDebt,restore end
  f.close()
 end
end)

test('busy-state-can-never-create-a-bridge-from-an-unconfirmed-plan',function()
 local f=factory();f.complete=true
 for i=0,1600 do f.tick(i/10,healthy())
  if f.s.supportDistanceRamp.selection==5 and not f.s.supportDistanceInfo.pending then break end
 end
 assert(f.values[tree]==63500 and not f.s.worldDistance.supportTreeBridge)
 local p=snapshot(f);local t=f.now
 for i=1,15 do local q=busy();q.objectFallback=true;q.objectFallbackHard=false;q.objectForecastConfirmed=true;f.tick(t+i/10,q)end
 assert(not f.s.worldDistance.supportTreeBridge);noIncreases(f,p);f.close()
end)
assert(n>0,'Unknown busy bridge selector')
print('PASS '..n..' bounded busy-snapshot retention groups; no new allocation/render completion claim')
