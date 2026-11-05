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
local function ready()
 local f=factory();f.complete=true;local t
 for i=0,1400 do t=i/10;f.tick(t,healthy())
  if f.s.distanceRamp.selection==6 and not f.s.worldDistance.pending then break end
 end
 assert(f.s.distanceRamp.selection==6)
 f.tick(t+.1,healthy({used=622824,projectedObjects=1186824,objectFallback=true,
  objectFallbackHard=false,objectIncreaseLimited=true,objectForecastConfirmed=true,
  objectGrowthSlotsPerSecond=56400,objectSettled=false}));t=t+.1
 assert(f.s.farDistanceRamp.selection==5)
 return f,t
end
local function latch(extra)
 local q=healthy({objectFallback=true,objectFallbackHard=false,objectIncreaseLimited=true,objectSettled=false})
 for k,v in pairs(extra or{})do q[k]=v end;return q
end
local function noNewSource(f,first)
 for i=first+1,#f.events do assert(f.events[i]~='call:camera:AddComponentByClass'
  and f.events[i]~='call:camera:FinishAddComponent'and f.events[i]~='call:component:EnableStreamingSource')end
end
local n=0
local function test(name,fn)if mode=='all'or mode==name then fn();n=n+1;print('PASS '..name)end end

test('same-financial-window-overlaps-latch-without-authorizing-loading',function()
 local f,t=ready();local first=#f.events
 for i=1,350 do f.tick(t+i/10,latch());assert(f.s.farDistanceRamp.selection==5,'an active guard latch cannot grant loading')end
 noNewSource(f,first);t=t+35
 f.tick(t+.1,healthy())
 for i=2,12 do f.tick(t+i/10,healthy())end
 assert(f.s.farDistanceRamp.selection==6,
  'The same completed10s strong financial window must not be charged again after a soft resource latch clears beyond the existing30s cooldown')
 f.close()
end)

test('actual-resource-guard-clearing-does-not-start-a-second-ten-second-tax',function()
 local R=dofile('mod/Scripts/resource_guard.lua');local f=factory();f.complete=true
 local ioOpen=io.open;local packet;local seq=0
 local guard=R.new('parallel-recovery/',function(line)f.logs[#f.logs+1]=line end,function(_,symbol)
  if symbol=='zonefpv_resources_poll'then return function()end end
 end)
 local function tick(t,used,reusable)
  seq=seq+1;packet=string.format('ZFPVR12 %d 4096 12000 1 %d 786432 %d 1',seq,used,reusable or 0)
  io.open=function(path,...)
   if path=='parallel-recovery/native-resources-status.txt'then return{read=function()return packet end,close=function()end}end
   return ioOpen(path,...)
  end
  local ok,level,q=pcall(guard.update,guard,t,true);io.open=ioOpen;assert(ok,level)
  f.tick(t,q);return q
 end
 local t
 for i=0,1400 do t=i/10;tick(t,400000)
  if f.s.distanceRamp.selection==6 and not f.s.worldDistance.pending then break end
 end
 assert(f.s.distanceRamp.selection==6)
 local pressureAt
 for i=1,70 do
  local q=tick(t+i/10,400000+i*5000)
  if q.objectFallback then pressureAt=t+i/10;break end
 end
 assert(pressureAt and guard.sample.objectFallbackHard==false,'control must establish a forecast-only resource latch')
 -- The initial soft event may afford the existing2s shedding grace. This
 -- test needs a settled lower owned plan before its financial observation.
 if f.s.farDistanceRamp.selection==6 then
  for i=1,30 do
   tick(pressureAt+i/10,700000,100000-i*1000)
   if f.s.farDistanceRamp.selection<6 then pressureAt=pressureAt+i/10;break end
  end
 end
 assert(f.s.farDistanceRamp.selection==5,'control must establish the lower confirmed forest stage; got '..tostring(f.s.farDistanceRamp.selection)..' / '..tostring(guard.sample.objectFallbackHard)..' / '..tostring(guard.sample.projectedObjects))
 for i=1,350 do
  local q=tick(pressureAt+i/10,750000,i%2==0 and 150000 or 149800)
  assert(q.objectFallback and q.objectFallbackHard==false and f.s.farDistanceRamp.selection==5)
 end
 t=pressureAt+35;local clearedAt,promotedAt
 for i=1,130 do
  local now=t+i/10;local q=tick(now,750000,350000)
  if not q.objectFallback then clearedAt=clearedAt or now end
  if f.s.farDistanceRamp.selection==6 then promotedAt=now;break end
 end
 assert(clearedAt,'control must observe the real resource latch clearing')
 assert(promotedAt and promotedAt-clearedAt<2,
  'Real formatted Native packets must reuse the qualified financial dwell after R clears, without another10s loading tax')
 print(string.format('METRIC real_R_clear_to_far10_stage_seconds=%.3f',promotedAt-clearedAt))
 f.close();guard:close()
end)

test('cooldown-current-coherence-and-single-stage-grant-remain-required',function()
 local f,t=ready()
 for i=1,150 do f.tick(t+i/10,latch());assert(f.s.farDistanceRamp.selection==5)end
 for i=151,295 do f.tick(t+i/10,healthy());assert(f.s.farDistanceRamp.selection==5,'the30s cooldown is unchanged')end
 f.complete=false
 for i=296,350 do f.tick(t+i/10,healthy());assert(f.s.farDistanceRamp.selection==5,'pending cells cannot spend financial time')end
 f.complete=true
 for i=351,365 do f.tick(t+i/10,healthy())end
 assert(f.s.farDistanceRamp.selection==6)
 f.close()
end)

test('unsafe-hard-dual-or-discontinuous-observations-cannot-bank-time',function()
 for _,kind in ipairs({'projection','commit','dual','hard','missing','gap','critical'})do
  local f,t=ready()
  for i=1,350 do f.tick(t+i/10,latch())end;t=t+35
  local q=latch()
  if kind=='projection'then q.projectedObjects=600000
  elseif kind=='commit'then q.projectedCommit=2303
  elseif kind=='dual'then q.memoryFallback=true;q.memoryFallbackHard=false
  elseif kind=='hard'then q.objectFallbackHard=true
  elseif kind=='missing'then q.objectFallbackHard=nil
  elseif kind=='gap'then t=t+1.2
  else q.capacityState=4;q.reusableKnown=false end
  f.tick(t+.1,q);t=t+.1
  local stopped=f.s.farDistanceRamp.selection;local native=stopped==0
  for i=1,90 do f.tick(t+i/10,healthy())
   if not native then assert(f.s.farDistanceRamp.selection<=stopped,kind..' banked invalid financial observations')end
  end
  f.close()
 end
end)

assert(n>0,'Unknown parallel-recovery case')
print('PASS '..n..' parallel financial-recovery groups; no residency/GPU claim')
