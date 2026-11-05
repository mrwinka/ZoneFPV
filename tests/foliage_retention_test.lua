local source=arg[1]or'mod/Scripts/world_distance.lua'
local resource=arg[2]or'mod/Scripts/resource_guard.lua'
local mode=arg[3]or'all'
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=true
local factory=dofile('tests/essential_ground_route_test.lua')
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=nil
local far='fg.CullDistanceScale.DistantTrees'
local function ready(options)
 local f=factory(options);f.complete=true
 local t=f.untilTrue(function()return f.s.farDistanceRamp.selection==6 and not f.s.farDistanceInfo.pending end,0,65)
 return f,t
end
local function pressure(epoch,used)
 return {objectFallback=true,objectFallbackHard=false,objectPressureEpoch=epoch or 1,
  objectForecastConfirmed=true,objectIncreaseLimited=true,objectSettled=false,
  used=used or 570000,projectedObjects=900000,objectBudgetKnown=true}
end
local function noNewSource(f,provider,events)
 assert(#f.components==1 and f.component==provider and provider.enabled and not provider.dead,'retention must preserve the existing enabled source')
 for i=events+1,#f.events do
  local e=f.events[i]
  assert(e~='call:camera:AddComponentByClass'and e~='call:camera:FinishAddComponent'
   and e~='call:component:EnableStreamingSource'and e~='call:component:DisableStreamingSource'
   and e~='call:component:K2_DestroyComponent','retention must not allocate, detach or reenable its source: '..e)
 end
end
local function writeSnapshot(f)
 local s={at=#f.events,values={}};for name,value in pairs(f.values)do s.values[name]=value end;return s
end
local function noIncreases(f,snapshot)
 for i=snapshot.at+1,#f.events do
  local name,value=f.events[i]:match('^cvar%-write:([^=]+)=(.+)$');value=tonumber(value)
  if name and value then
   assert(type(snapshot.values[name])=='number'and value<=snapshot.values[name],
    'pressure must not admit an increasing setter: '..f.events[i])
   snapshot.values[name]=value
  end
 end
end
local n=0
local function test(name,fn)if mode=='all'or mode==name then fn();n=n+1;print('PASS '..name)end end
test('forecast-retains-and-learns-one-step-per-epoch',function()
 local f,t=ready();local provider=f.component;local events=#f.events;local writes=writeSnapshot(f)
 f.tick(t+.1,pressure())
 assert(f.s.farDistanceRamp.selection==5,'forecast-only pressure must retain5x instead of restoring the entire forest')
 assert(f.s.distanceRamp.selection==0 and f.values[far]==5)
 for i=2,35 do f.tick(t+i/10,pressure())end
 assert(f.s.farDistanceRamp.selection==5 and f.s.farDistanceRamp.objectCeiling==5)
 noNewSource(f,provider,events);noIncreases(f,writes)
 local packet=f.M.feedback(f.s,6)
 assert(packet.selected==6 and packet.farMilli==5000 and not packet.restoring)
 for i=36,100 do f.tick(t+i/10,{used=500000,projectedObjects=500000,objectFallbackHard=false,objectPressureEpoch=1})end
 assert(f.s.farDistanceRamp.selection==5,'recovery must not repeat the failed10x burst')
 noNewSource(f,provider,events);f.close()
end)
test('moving-pending-cells-retain-previously-confirmed-cohort',function()
 local f,t=ready();local provider=f.component;f.complete=false;f.tick(t+.1)
 assert(f.s.farDistanceInfo.pending and not f.s.worldDistance.treeArea.complete)
 local events=#f.events;local writes=writeSnapshot(f);f.tick(t+.2,pressure())
 assert(f.s.farDistanceRamp.selection==5,'movement must not erase the prior admitted cohort proof')
 noNewSource(f,provider,events);noIncreases(f,writes);f.close()
end)
test('retained-1.25-floor-survives-normal-recovery',function()
 local f=factory();f.complete=true
 local t=f.untilTrue(function()return f.s.farDistanceRamp.selection==1 and not f.s.farDistanceInfo.pending end,0,10)
 local provider=f.component;f.tick(t+.1,pressure())
 assert(f.s.farDistanceRamp.selection==1 and f.s.farDistanceRamp.objectCeiling==1,
  'qualified soft pressure at1.25x must not learn the native0 ceiling')
 for i=2,35 do f.tick(t+i/10,{used=500000,projectedObjects=500000,objectFallbackHard=false,objectPressureEpoch=1})end
 assert(f.s.farDistanceRamp.selection==1 and not provider.dead,'normal recovery must preserve the learned1.25x coverage')
 f.s.farDistanceRamp.objectCeiling=0;f.tick(t+3.6,pressure(2))
 assert(f.s.farDistanceRamp.selection==0 and provider.dead,'a preexisting stricter ceiling must never be raised by retention')
 f.close()
end)
test('continued-drain-escalates-after-fresh-two-second-windows',function()
 local f,t=ready();local provider=f.component;local events=#f.events;local writes=writeSnapshot(f)
 f.tick(t+.1,pressure(1,550000))
 for i=2,20 do f.tick(t+i/10,pressure(1,550000+i*100));assert(f.s.farDistanceRamp.selection==5,'no early repeated decrement')end
 for i=21,120 do f.tick(t+i/10,pressure(1,550000+i*100))end
 assert(f.s.farDistanceRamp.selection==1 and f.values[far]==1.25,'continuing confirmed drain must converge to the retained1.25x floor')
 noNewSource(f,provider,events);noIncreases(f,writes)
 f.tick(t+12.1,pressure(1,730000))
 assert(f.s.farDistanceRamp.selection==0 and provider.dead,'actual reserve must still force native cleanup')
 f.close()
end)
test('stale-clock-capacity-and-severity-are-conservative',function()
 for _,kind in ipairs({'missing','hard','stale','gap','clock','epoch','capacity','commit','exit'})do
  local f,t=ready();local p=pressure();f.tick(t+.1,p);assert(f.s.farDistanceRamp.selection==5)
  local q=pressure();local nextTime=t+.2
  if kind=='missing'then q.objectFallbackHard=nil
  elseif kind=='hard'then q.objectFallbackHard=true
  elseif kind=='stale'then q.observed=t-2
  elseif kind=='gap'then nextTime=t+1.5
  elseif kind=='clock'then q.observed=t+.05
  elseif kind=='epoch'then q.objectPressureEpoch=0
  elseif kind=='capacity'then q.maximum=780000
  elseif kind=='commit'then q.commit=1000
  elseif kind=='exit'then f.s.exitRequestClock=t+.2 end
  f.tick(nextTime,q)
  assert(f.s.farDistanceRamp.selection==0 and f.component.dead,'unsafe retention boundary: '..kind)
  f.close()
 end
end)
test('never-confirmed-or-reentered-source-does-not-retain',function()
 local f=factory();f.complete=false
 for i=0,30 do f.tick(i/10)end
 f.tick(3.1,pressure())
 assert(f.s.farDistanceRamp.selection==0 and f.component.dead,'unfinished source setup is not retained coverage')
 f.close()
 f=factory();f.tick(0,pressure())
 assert(f.s.farDistanceRamp.selection==0 and #f.components==0,'latched forecast cannot finance reentry')
 f.close()
end)
test('broad-restoration-does-not-demolish-retained-forest',function()
 local f,t=ready()
 for i=1,350 do local now=t+i/10;f.tick(now,{used=400000,projectedObjects=400000});if f.s.distanceRamp.selection>=2 then t=now;break end end
 assert(f.s.distanceRamp.selection>=2)
 local provider=f.component;local events=#f.events;local get=f.sys.GetConsoleVariableFloatValue
 f.sys.GetConsoleVariableFloatValue=function(self,name)
  if name=='wp.Runtime.LoadingRangeArchitecture'and f.s.worldDistance.restoreWorld then error('temporary broad restore read unavailable')end
  return get(self,name)
 end
 for i=1,12 do f.tick(t+i/10,pressure())end
 assert(f.s.worldDistance.restoreWorld and f.s.farDistanceRamp.selection==5)
 noNewSource(f,provider,events)
 f.sys.GetConsoleVariableFloatValue=get;for i=13,25 do f.tick(t+i/10,pressure())end
 assert(not f.s.worldDistance.restoreWorld and f.s.farDistanceRamp.selection==5)
 f.close()
end)
test('actual-resource-forecast-then-sticky-hard-cleanup',function()
 local R=dofile(resource);local f=factory();f.complete=true
 local ioOpen=io.open;local seq=0;local packet
 local guard=R.new('retention-resource/',function(line)f.logs[#f.logs+1]=line end,function(_,symbol)
  if symbol=='zonefpv_resources_poll'then return function()end end
 end)
 local function tick(t,used,reusable)
  seq=seq+1;packet=string.format('ZFPVR12 %d 4096 12000 1 %d 786432 %d 1',seq,used,reusable or 0)
  io.open=function(path,...)
   if path=='retention-resource/native-resources-status.txt'then return{read=function()return packet end,close=function()end}end
   return ioOpen(path,...)
  end
  local ok,level,sample=pcall(guard.update,guard,t,true);io.open=ioOpen;assert(ok,level)
  if sample.objectFallback and not f.firstPressure then f.firstPressure=writeSnapshot(f)end
  f.tick(t,sample);return sample
 end
 local t=0
 for i=0,300 do t=i/10;tick(t,400000);if f.s.farDistanceRamp.selection==6 and not f.s.farDistanceInfo.pending then break end end
 assert(f.s.farDistanceRamp.selection==6 and not f.s.farDistanceInfo.pending)
 local provider=f.component;local events=#f.events;local at,sample
 for i=1,120 do
  local now=t+i/10;sample=tick(now,400000+math.floor(i/10*18000))
  if sample.objectFallback then at=now;break end
 end
 assert(at and sample.objectFallbackHard==false and sample.maximum-R.claimed(sample)>65536)
 assert(f.s.farDistanceRamp.selection==5 and f.s.distanceRamp.selection==0,'actual R forecast must downshift the owned forest')
 noNewSource(f,provider,events);noIncreases(f,f.firstPressure)
 sample=tick(at+.1,730000)
 assert(sample.objectFallback and sample.objectFallbackHard==true and f.s.farDistanceRamp.selection==0 and provider.dead)
 sample=tick(at+.2,730000,220000)
 assert(sample.objectFallbackHard==true and f.s.farDistanceRamp.selection==0,'a later soft reason/free-list gain cannot downgrade sticky actual severity')
 local latestSoft=false
 for i=1,60 do
  sample=tick(at+.2+i/10,730000,220000-i*3000)
  if sample.objectFallbackReason=='sustained projected object reserve'then latestSoft=true;break end
 end
 assert(latestSoft and sample.objectFallbackHard==true and f.s.farDistanceRamp.selection==0 and #f.components==1,
  'formerly hard epoch remains native even when its latest descriptive reason becomes forecast-only')
 f.close();guard:close()
end)
assert(n>0,'unknown retention group')
print('PASS '..n..' foliage-retention groups; injected Native counters, no game/pixel/allocation-cost claim')
