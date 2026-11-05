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
local function soft(extra)
 local q=healthy({used=622824,projectedObjects=1186824,objectFallback=true,objectFallbackHard=false,
  objectIncreaseLimited=true,objectForecastConfirmed=true,objectGrowthSlotsPerSecond=56400,objectSettled=false})
 for k,v in pairs(extra or{})do q[k]=v end;return q
end
local function fullReady()
 local f=factory();f.complete=true;local t
 for i=0,1400 do t=i/10;f.tick(t,healthy())
  if f.s.distanceRamp.selection==6 and f.s.worldDistance and not f.s.worldDistance.pending then return f,t end
 end
 error('healthy maximum detail setup did not close')
end
local function tickHealthy(f,t,seconds,selection)
 for i=1,math.floor(seconds*10)do f.tick(t+i/10,healthy(),selection)end;return t+seconds
end
local n=0
local function test(name,fn)if mode=='all'or mode==name then fn();n=n+1;print('PASS '..name)end end
test('actual-resource-failed-detail-burst-does-not-repeat-after-forest-recovery',function()
 local R=dofile('mod/Scripts/resource_guard.lua');local f=factory();f.complete=true
 local ioOpen=io.open;local packet;local seq=0
 local guard=R.new('flight-priority/',function(line)f.logs[#f.logs+1]=line end,function(_,symbol)
  if symbol=='zonefpv_resources_poll'then return function()end end
 end)
 local function tick(t,used,reusable)
  seq=seq+1;packet=string.format('ZFPVR12 %d 4096 12000 1 %d 786432 %d 1',seq,used,reusable or 0)
  io.open=function(path,...)
   if path=='flight-priority/native-resources-status.txt'then return{read=function()return packet end,close=function()end}end
   return ioOpen(path,...)
  end
  local ok,level,sample=pcall(guard.update,guard,t,true);io.open=ioOpen;assert(ok,level)
  f.tick(t,sample);return sample
 end
 local t=0
 for i=0,1600 do t=i/10;tick(t,400000)
  if f.s.distanceRamp.selection==6 and not f.s.worldDistance.pending then break end
 end
 assert(f.s.distanceRamp.selection==6 and f.s.farDistanceRamp.selection==6)
 local forest=f.s.worldDistance.treeArea.object.__raw;local at,sample
 for i=1,40 do sample=tick(t+i/10,400000+i*10000)
  if sample.objectFallback then at=t+i/10;break end
 end
 assert(at and sample.objectFallbackHard==false and at-t<4)
 assert(f.s.farDistanceRamp.selection==5 and forest.enabled and not forest.dead)
 local highest=0;local recovered=false
 for i=1,1600 do sample=tick(at+i/10,650000,250000)
  recovered=recovered or not sample.objectFallback
  if recovered then highest=math.max(highest,f.s.distanceRamp.selection)end
 end
 assert(recovered and f.s.farDistanceRamp.selection==6 and not f.s.farDistanceInfo.pending)
 assert(highest==0 and f.s.distanceRamp.selection==0,
  'failed optional10x must not automatically reopen and consume the recovered forest budget again')
 assert(f.s.distanceRamp.planBackoff==0 and f.s.distanceRamp.planBackoffSelection==6)
 assert(f.s.worldDistance.treeArea.object.__raw==forest and not forest.dead)
 local packetOut=f.M.feedback(f.s,6)
 assert(packetOut.selected==6 and packetOut.farMilli==10000 and packetOut.requested==0
  and packetOut.cap==0 and packetOut.effective==0 and packetOut.limited)
 f.close();guard:close()
end)
test('failed-support-ring-stays-backed-off-within-selected-forest-plan',function()
 local f=factory();f.complete=true;local t=0
 for i=0,1000 do t=i/10;f.tick(t,healthy())
  if f.s.supportDistanceRamp.selection==5 and not f.s.supportDistanceInfo.pending then break end
 end
 assert(f.s.supportDistanceRamp.selection==5)
 f.tick(t+.1,soft());assert(f.s.supportDistanceRamp.selection==4)
 local forest=f.s.worldDistance.treeArea.object.__raw
 t=tickHealthy(f,t+.1,150)
 assert(f.s.farDistanceRamp.selection==6 and f.s.supportDistanceRamp.selection==4
  and f.s.supportDistanceRamp.planBackoff==4,'failed support must not re-spend the same ring automatically')
 assert(f.s.worldDistance.treeArea.object.__raw==forest and not forest.dead)
 -- An actual user slider-plan change may reconsider the optional allocation.
 t=tickHealthy(f,t,30,5)
 assert(f.s.forestBudgetSelection==5 and f.s.supportDistanceRamp.planBackoff==nil
  and f.s.supportDistanceRamp.selection==5)
 f.close()
end)
test('new-plan-clears-only-soft-backoff-and-preserves-hard-ceiling',function()
 local f,t=fullReady();f.tick(t+.1,soft())
 assert(f.s.distanceRamp.planBackoff==0)
 f.s.distanceRamp.objectCeiling=3
 t=tickHealthy(f,t+.1,60)
 assert(f.s.distanceRamp.selection<=3)
 t=tickHealthy(f,t,30,5)
 assert(f.s.distanceRamp.planBackoff==nil and f.s.distanceRamp.objectCeiling==3
  and f.s.distanceRamp.selection<=3,'changing slider must never clear a real hard allocation ceiling')
 f.close()
end)
test('unrelated-memory-shedding-remains-temporary',function()
 local f,t=fullReady()
 f.s.distanceRamp.lastAttemptedLoadAt=t-20;f.s.distanceRamp.lastWriteObserved=t-20
 f.s.supportDistanceRamp.lastAttemptedLoadAt=t-20;f.s.supportDistanceRamp.lastWriteObserved=t-20
 f.s.farDistanceRamp.lastAttemptedLoadAt=t-20;f.s.farDistanceRamp.lastWriteObserved=t-20
 f.tick(t+.1,healthy({memoryFallback=true,memoryFallbackHard=false,memoryPressureEpoch=2,
  memoryForecastConfirmed=true,commit=2180,projectedCommit=0,commitDrainMBPerSecond=400}))
 assert(f.s.distanceRamp.planBackoff==nil and f.s.supportDistanceRamp.planBackoff==nil)
 for i=2,2000 do f.tick(t+i/10,healthy({memoryPressureEpoch=2}))end
 assert(f.s.farDistanceRamp.selection==6 and f.s.supportDistanceRamp.selection==5
  and f.s.distanceRamp.selection==6,'unrelated temporary emergency shedding must not permanently suppress ground support')
 f.close()
end)
test('ordinary-reentry-retains-scalar-failed-ring-backoff',function()
 local f,t=fullReady();f.tick(t+.1,soft())
 assert(f.s.distanceRamp.planBackoff==0)
 local previous=f.s;f.close()
 f.s={world=previous.world,camera=previous.camera,pc={}}
 t=tickHealthy(f,t+.1,180)
 assert(f.s.farDistanceRamp.selection==6 and f.s.distanceRamp.selection==0
  and f.s.distanceRamp.planBackoff==0,'ordinary FPV restart must not forget the selected forest budget preference')
 -- A genuinely different captured world identity retires the scalar policy.
 f.close();previous=f.s
 f.s={world=previous.world,camera=previous.camera,pc={},ownerContext={worldID='other-world',key='other-owner'}}
 t=tickHealthy(f,t,40)
 assert(f.s.distanceRamp.planBackoff==nil and f.s.distanceRamp.selection==6)
 f.close()
end)
assert(n>0,'unknown flight-priority group')
print('PASS '..n..' flight-priority groups; actual R/native-method model, no allocation-cost/residency/GPU assertion')
