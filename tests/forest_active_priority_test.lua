local source=arg[1]or'mod/Scripts/world_distance.lua'
local mode=arg[2]or'all'
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=true
local factory=dofile('tests/essential_ground_route_test.lua')
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=nil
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
 local f=factory();f.complete=true;local t=0
 for i=0,1400 do t=i/10;f.tick(t,healthy())
  if f.s.distanceRamp.selection==6 and not f.s.worldDistance.pending then break end
 end
 assert(f.s.distanceRamp.selection==6 and f.s.supportDistanceRamp.selection==5)
 for i=1,300 do f.tick(t+i/10,healthy())end;t=t+30
 assert(t-f.s.distanceRamp.lastAttemptedLoadAt>10 and t-f.s.supportDistanceRamp.lastAttemptedLoadAt>10)
 return f,t
end
local function snapshot(f)local p={events=#f.events,values={}};for k,v in pairs(f.values)do p.values[k]=v end;return p end
local function noIncreases(f,p)
 for i=p.events+1,#f.events do
  local name,value=f.events[i]:match('^cvar%-write:([^=]+)=(.+)$');value=tonumber(value)
  if name then assert(value<=p.values[name],'pressure admitted '..name);p.values[name]=value end
  assert(f.events[i]~='call:camera:AddComponentByClass'and f.events[i]~='call:camera:FinishAddComponent'
   and f.events[i]~='call:component:EnableStreamingSource','pressure admitted a provider')
 end
end
local n=0
local function test(name,fn)if mode=='all'or mode==name then fn();n=n+1;print('PASS '..name)end end
test('old-range-writes-do-not-hide-active-low-priority-coverage',function()
 local f,t=ready();local a=f.s.worldDistance.treeArea.object.__raw;local ground=f.s.worldDistance.support.treeArea.object.__raw
 local p=snapshot(f);f.tick(t+.1,pressure())
 assert(f.s.supportDistanceRamp.selection==4 and f.s.distanceRamp.selection==0,
  'Moving pressure must shed still-active support5x to3x/native optional even when its range write is older than10s')
 assert(f.s.supportDistanceRamp.planBackoff==nil and f.s.supportDistanceRamp.softCeiling==4
  and f.s.distanceRamp.planBackoff==0,'held support rows learn only a transient cap; actual optional contraction stays durable')
 assert(f.s.farDistanceRamp.selection==6 and a.enabled and not a.dead,'both funded reserves may buy only the bounded initial grace')
 for i=2,25 do f.tick(t+i/10,pressure({used=550000+i*500}))end
 assert(f.s.farDistanceRamp.selection==5 and a.enabled and ground.enabled)
 assert(f.values['wp.Runtime.LoadingRangeHLOD_Terrain']==670560
  and f.values['wp.Runtime.LoadingRangeHLOD_TreesEnv']==228000,'priority must preserve existing3x HLOD coverage')
 noIncreases(f,p);f.close()
end)
test('actual-resource-optional-backoff-survives-reentry-held-support-recovers',function()
 local R=dofile('mod/Scripts/resource_guard.lua');local f=factory();f.complete=true
 local ioOpen=io.open;local seq=0;local packet
 local guard=R.new('active-priority/',function(line)f.logs[#f.logs+1]=line end,function(_,symbol)
  if symbol=='zonefpv_resources_poll'then return function()end end
 end)
 local function tick(t,used,reusable)
  seq=seq+1;packet=string.format('ZFPVR12 %d 4096 12000 1 %d 786432 %d 1',seq,used,reusable or 0)
  io.open=function(path,...)
   if path=='active-priority/native-resources-status.txt'then return{read=function()return packet end,close=function()end}end
   return ioOpen(path,...)
  end
  local ok,level,sample=pcall(guard.update,guard,t,true);io.open=ioOpen;assert(ok,level)
  f.tick(t,sample);return sample
 end
 local t=0
 for i=0,1400 do t=i/10;tick(t,400000)
  if f.s.distanceRamp.selection==6 and not f.s.worldDistance.pending then break end
 end
 for i=1,300 do tick(t+i/10,400000)end;t=t+30
 local a=f.s.worldDistance.treeArea.object.__raw;local at,sample
 for i=1,80 do sample=tick(t+i/10,400000+i*5000)
  if sample.objectFallback then at=t+i/10;break end
 end
 assert(at and sample.objectFallbackHard==false and f.s.supportDistanceRamp.selection==4
  and f.s.distanceRamp.selection==0 and f.s.farDistanceRamp.selection==6)
 for i=1,700 do tick(at+i/10,650000,250000)end;t=at+70
 assert(not guard.sample.objectFallback and f.s.farDistanceRamp.selection==6
  and f.s.supportDistanceRamp.selection==5 and f.s.supportDistanceRamp.planBackoff==nil and f.s.distanceRamp.selection==0)
 local previous=f.s;f.close();assert(a.dead)
 f.s={world=previous.world,camera=previous.camera,pc={}}
 for i=1,800 do tick(t+i/10,650000,250000)end
 assert(f.s.farDistanceRamp.selection==6 and f.s.supportDistanceRamp.selection==5
  and f.s.supportDistanceRamp.planBackoff==nil and f.s.distanceRamp.selection==0,
  'ordinary reentry preserves actual optional backoff while freshly financing held-but-never-failed support5')
 f.close();guard:close()
end)
test('no-further-support-step-is-sacrificed-and-no-work-grace-stays-bounded',function()
 local f,t=ready();f.tick(t+.1,pressure())
 for i=2,250 do f.tick(t+i/10,healthy())end;t=t+25
 assert(f.s.supportDistanceRamp.selection==4 and f.s.distanceRamp.selection==0)
 f.tick(t+.1,pressure({objectPressureEpoch=2}))
 assert(f.s.supportDistanceRamp.selection==4 and f.s.farDistanceRamp.selection==6,
  'support3x remains the preference floor while selected10 may spend the one funded forecast window')
 assert(f.s.farDistanceRamp.activePriority.work==false)
 for i=2,25 do f.tick(t+i/10,pressure({objectPressureEpoch=2,used=550000+i*500}))end
 assert(f.s.supportDistanceRamp.selection==4 and f.s.farDistanceRamp.selection==5,
  'continuing demand must reduce after the original2s window without sacrificing another support step')
 f.close()
end)
test('new-support-budget-preference-is-scoped-to-selected-ten',function()
 local f=factory();f.complete=true;local t=0
 for i=0,1400 do t=i/10;f.tick(t,healthy(),5)
  if f.s.supportDistanceRamp.selection==5 and not f.s.supportDistanceInfo.pending then break end
 end
 for i=1,300 do f.tick(t+i/10,healthy(),5)end;t=t+30
 f.tick(t+.1,pressure(),5)
 assert(f.s.supportDistanceRamp.planBackoff==nil and f.s.supportDistanceRamp.selection<=5,
  'the new old-write support preference must not teach a durable support backoff outside selected10x')
 f.close()
end)
test('grace-requires-both-official-two-second-budgets',function()
 for _,kind in ipairs({'objects','commit','unknown-growth','unknown-drain','publication-age'})do
  local f,t=ready();local q=pressure()
  if kind=='objects'then q.used=622824;q.objectGrowthSlotsPerSecond=56400
  elseif kind=='commit'then q.commit=2180;q.projectedCommit=0;q.commitDrainMBPerSecond=400
  elseif kind=='unknown-growth'then q.objectGrowthSlotsPerSecond=nil
  elseif kind=='unknown-drain'then q.commitDrainMBPerSecond=nil
  else
   q.used=660000;q.projectedObjects=1000000;q.objectGrowthSlotsPerSecond=25000;q.observed=t-.8
   assert(786432-q.used-q.objectGrowthSlotsPerSecond*2>=65536,
    'control must have enough unaged headroom but insufficient headroom from the actual grace call')
  end
  f.tick(t+.1,q)
  assert(f.s.supportDistanceRamp.selection==4 and f.s.distanceRamp.selection==0 and f.s.farDistanceRamp.selection==5,
   kind..' must shed active low-priority coverage but must not finance a grace')
  f.close()
 end
end)
test('decreases-epoch-switches-and-cached-polls-do-not-renew-grace',function()
 local f,t=ready();f.tick(t+.1,pressure());assert(f.s.farDistanceRamp.selection==6)
 local began=f.s.farDistanceRamp.pressureGrace.startedAt
 f.tick(t+1.1,pressure({objectPressureEpoch=2}))
 assert(f.s.farDistanceRamp.selection==6 and f.s.farDistanceRamp.pressureGrace.startedAt==began)
 local q=pressure({objectPressureEpoch=2,seq=math.floor((t+1.2)*10000)+1,observed=t+1.2})
 f.tick(t+1.2,q);f.tick(t+1.8,q)
 f.tick(t+2.2,pressure({objectPressureEpoch=2,used=560000}))
 assert(f.s.farDistanceRamp.selection==5 and f.s.farDistanceRamp.pressureGrace.startedAt==began,
  'new epoch/lane state cannot extend the original wall-clock allowance')
 f.close()
end)
test('actual-hard-stale-unknown-and-exit-remain-native',function()
 for _,kind in ipairs({'object-hard','memory-hard','commit-floor','object-floor','stale','unknown','exit'})do
  local f,t=ready();local a=f.s.worldDistance.treeArea.object.__raw;local q=pressure()
  if kind=='object-hard'then q.objectFallbackHard=true
  elseif kind=='memory-hard'then q.memoryFallback=true;q.memoryFallbackHard=true
  elseif kind=='commit-floor'then q.commit=1535
  elseif kind=='object-floor'then q.used=730000
  elseif kind=='stale'then q.observed=t-2
  elseif kind=='unknown'then q.known=false
  else f.s.exitRequestClock=t end
  f.tick(t+.1,q);for i=2,20 do f.tick(t+i/10,q)end
  assert(f.s.farDistanceRamp.selection==0 and a.dead,kind..' must keep the native hard escape')
  f.close()
 end
end)
assert(n>0,'Unknown active-priority selector')
print('PASS '..n..' active-priority groups; actual resource/native-method model, no allocation-price/residency/GPU guarantee')
