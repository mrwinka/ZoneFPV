local source=arg[1]or'mod/Scripts/world_distance.lua'
local mode=arg[2]or'all'
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=true
local factory=dofile('tests/essential_ground_route_test.lua')
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=nil
local distant='fg.CullDistanceScale.DistantTrees'
local function healthy(extra)
 local q={used=400000,projectedObjects=400000,objectBudgetKnown=true,objectSettled=true,
  objectFallback=false,objectFallbackHard=false,objectPressureEpoch=1,objectIncreaseLimited=false,objectGrowthSlotsPerSecond=0,
  memoryFallback=false,memoryFallbackHard=false,memoryPressureEpoch=1,memoryForecastConfirmed=false}
 for k,v in pairs(extra or{})do q[k]=v end;return q
end
local function pressure(extra)
 local q=healthy({commit=2260,projectedCommit=1053.2,commitDrainMBPerSecond=120.7,
  memoryFallback=true,memoryFallbackHard=false,memoryPressureEpoch=1,memoryForecastConfirmed=true})
 for k,v in pairs(extra or{})do q[k]=v end;return q
end
local function ready()
 local f=factory();f.complete=true
 local t=0
 for i=0,1000 do t=i/10;f.tick(t,healthy())
  if f.s.farDistanceRamp.selection==6 and not f.s.farDistanceInfo.pending
   and f.s.supportDistanceRamp.selection==5 and not f.s.supportDistanceInfo.pending then return f,t end
 end
 error('healthy forest/support setup did not complete')
end
local function forest(f)return f.s.worldDistance and f.s.worldDistance.treeArea end
local function noIncreases(f,first,values)
 for i=first+1,#f.events do
  local name,value=f.events[i]:match('^cvar%-write:([^=]+)=(.+)$');value=tonumber(value)
  if name then assert(value<=values[name],'memory pressure increased '..name);values[name]=value end
  assert(f.events[i]~='call:camera:AddComponentByClass'and f.events[i]~='call:camera:FinishAddComponent'
   and f.events[i]~='call:component:EnableStreamingSource','memory pressure admitted source allocation')
 end
end
local function snapshot(f)local v={};for k,n in pairs(f.values)do v[k]=n end;return #f.events,v end
local n=0
local function test(name,fn)if mode=='all'or mode==name then fn();n=n+1;print('PASS '..name)end end
test('actual-resource-commit-cycle-retains-confirmed-forest',function()
 local R=dofile('mod/Scripts/resource_guard.lua');local f=factory();f.complete=true
 local ioOpen=io.open;local packet;local seq=0
 local guard=R.new('memory-cycle/',function(line)f.logs[#f.logs+1]=line end,function(_,symbol)
  if symbol=='zonefpv_resources_poll'then return function()end end
 end)
 local function tick(t,commit,ram)
  seq=seq+1;packet=string.format('ZFPVR12 %d %d %d 1 400000 786432 0 1',seq,ram or 1407,math.floor(commit))
  io.open=function(path,...)
   if path=='memory-cycle/native-resources-status.txt'then return{read=function()return packet end,close=function()end}end
   return ioOpen(path,...)
  end
  local ok,level,sample=pcall(guard.update,guard,t,true);io.open=ioOpen;assert(ok,level)
  f.tick(t,sample);return sample
 end
 local t=0
 for i=0,1000 do t=i/10;tick(t,12000,4096)
  if f.s.farDistanceRamp.selection==6 and not f.s.farDistanceInfo.pending
   and f.s.supportDistanceRamp.selection==5 and not f.s.supportDistanceInfo.pending then break end
 end
 assert(f.s.farDistanceRamp.selection==6 and forest(f).complete)
 local original=forest(f).object.__raw;local count=#f.components
 local first,values=snapshot(f);local at,sample
 for i=1,80 do sample=tick(t+i/10,3200-i*20)
  if sample.memoryFallback then at=t+i/10;break end
 end
 assert(at and sample.memoryFallbackHard==false and sample.commit>=1536)
 assert(original.enabled and not original.dead and forest(f).object.__raw==original
  and f.s.farDistanceRamp.selection>0,'forecast-only commit event must retain the confirmed owned forest instead of full source reset')
 for i=1,35 do sample=tick(at+i/10,2200-i*3)end
 assert(original.enabled and not original.dead and f.s.farDistanceRamp.selection>=1 and #f.components==count)
 noIncreases(f,first,values)
 local cleared=false
 for i=1,800 do sample=tick(at+3.5+i/10,6000,4096)
  cleared=cleared or not sample.memoryFallback
  if cleared and f.s.farDistanceRamp.selection==6 and not f.s.farDistanceInfo.pending then break end
 end
 assert(cleared and f.s.farDistanceRamp.selection==6 and f.values[distant]==10)
 assert(forest(f).object.__raw==original and not original.dead,'recovery must reuse the exact retained forest source')
 sample=tick(f.now+.1,1535,4096)
 assert(sample.memoryFallbackHard and original.dead and f.s.farDistanceRamp.selection==0,
  'real actual commit floor still retires the source immediately')
 f.close();guard:close()
end)
test('forecast-only-memory-sheds-detail-support-with-bounded-grace',function()
 local f,t=ready();local original=forest(f).object.__raw;local first,values=snapshot(f)
 f.tick(t+.1,pressure())
 assert(f.s.farDistanceRamp.selection==6 and f.s.supportDistanceRamp.selection==0 and f.s.distanceRamp.selection==0)
 for i=2,35 do f.tick(t+i/10,pressure({commit=2260-i,projectedCommit=900}))end
 assert(f.s.farDistanceRamp.selection<=5 and f.s.farDistanceRamp.selection>0 and original.enabled and not original.dead)
 assert(f.s.supportDistanceRamp.softCeiling==0 and f.s.supportDistanceRamp.softPressureKind=='memory')
 noIncreases(f,first,values);f.close()
end)
test('unsafe-commit-grace-downshifts-immediately-without-new-source',function()
 local f,t=ready();local original=forest(f).object.__raw;local count=#f.components
 f.tick(t+.1,pressure({commit=2180,projectedCommit=0,commitDrainMBPerSecond=400}))
 assert(f.s.farDistanceRamp.selection==5 and f.s.supportDistanceRamp.selection==0
  and original.enabled and #f.components==count,'unfunded2s commit window must reduce far immediately')
 for i=2,85 do f.tick(t+i/10,pressure({commit=2180-i*2,projectedCommit=0,commitDrainMBPerSecond=400}))end
 assert(f.s.farDistanceRamp.selection<=2 and f.s.farDistanceRamp.selection>=1 and original.enabled)
 f.close()
end)
test('actual-memory-hard-unknown-stale-and-unfunded-dual-pressure-remain-native',function()
 for _,kind in ipairs({'actual','sticky','unknown','stale','dual','exit'})do
  local f,t=ready();local original=forest(f).object.__raw;local q=pressure()
  if kind=='actual'then q.commit=1535;q.objectFallback=true;q.objectFallbackHard=false
  elseif kind=='sticky'then q.commit=5000;q.memoryFallbackHard=true
  elseif kind=='unknown'then q.memoryFallbackHard=nil
  elseif kind=='stale'then q.observed=t-2
  elseif kind=='dual'then
   q.objectFallback=true;q.objectFallbackHard=false;q.objectIncreaseLimited=true
   q.used=622824;q.objectGrowthSlotsPerSecond=56400;q.projectedObjects=1186824
  else f.s.exitRequestClock=t end
  f.tick(t+.1,q)
  for i=2,20 do f.tick(t+i/10,q)end
  assert(f.s.farDistanceRamp.selection==0 and original.dead,kind..' must retain native hard escape')
  f.close()
 end
end)
test('cached-soft-memory-polls-cannot-repeat-downshift-or-extend-grace',function()
 local f,t=ready();local original=forest(f).object.__raw
 local q=pressure({seq=900000,observed=t+.1,commit=2180,projectedCommit=0,commitDrainMBPerSecond=400})
 f.tick(t+.1,q);assert(f.s.farDistanceRamp.selection==5)
 for i=2,9 do f.tick(t+i/10,q)end
 assert(f.s.farDistanceRamp.selection==5 and original.enabled)
 f.tick(t+1.2,q);assert(f.s.farDistanceRamp.selection==0 and original.dead,'cached publication must age out conservatively')
 f.close()
end)
test('memory-backoff-does-not-reuse-object-epoch-or-refill-on-first-clear',function()
 local f,t=ready();local original=forest(f).object.__raw
 f.tick(t+.1,pressure({commit=2180,projectedCommit=0,commitDrainMBPerSecond=400,memoryPressureEpoch=2}))
 assert(f.s.farDistanceRamp.selection==5 and f.s.farDistanceRamp.softPressureKind=='memory'
  and f.s.farDistanceRamp.softPressureEpoch==2)
 -- A cleared memory latch is necessary but never an immediate higher burst.
 for i=2,202 do f.tick(t+i/10,healthy({memoryPressureEpoch=2}))end
 assert(f.s.farDistanceRamp.selection==5 and original.enabled and not original.dead)
 for i=203,700 do f.tick(t+i/10,healthy({memoryPressureEpoch=2}))
  if f.s.farDistanceRamp.selection==6 and not f.s.farDistanceInfo.pending then break end
 end
 assert(f.s.farDistanceRamp.selection==6 and forest(f).object.__raw==original)
 -- Same unsettled epoch cannot buy another10x grace after mode/receipt reset.
 f.s.farDistanceRamp.memoryRetention=nil;f.s.farDistanceRamp.memoryGraceEpoch=2
 f.tick(f.now+.1,pressure({memoryPressureEpoch=2}))
 assert(f.s.farDistanceRamp.selection==5,'same pressure epoch must not renew an expired grace')
 f.close()
end)
assert(n>0,'unknown memory retention group')
print('PASS '..n..' memory-retention groups; resource/native-method model, no actual allocation/residency/pixel guarantee')
