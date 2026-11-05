local source=arg[1]or'mod/Scripts/world_distance.lua'
local mode=arg[2]or'all'
ZONEFPV_TREE_AREA_FIXTURE_ONLY=true
local factory=dofile('tests/world_distance_tree_area_test.lua')
ZONEFPV_TREE_AREA_FIXTURE_ONLY=nil
local far={'TreesEnv','BakedFoliageGrid','HLOD_TreesEnv'}
local scales={1,1.25,1.5,2,3,5,10}
local near='fg.CullDistanceScale.Trees'
local function fixture(cost,options)
 options=options or{};local f=factory(options);f.complete=true
 local get=f.sys.GetConsoleVariableFloatValue;local execute=f.sys.ExecuteConsoleCommand
 f.clock=0;f.gets=0;f.writes=0;f.frames={};f.logs={}
 f.M.clock=function()return f.clock end
 f.sys.GetConsoleVariableFloatValue=function(self,name)
  f.clock=f.clock+cost;f.gets=f.gets+1
  local value=get(self,name)
  if f.readHook then f.readHook(name)end
  return value
 end
 f.sys.ExecuteConsoleCommand=function(self,...)
  f.writes=f.writes+1;return execute(self,...)
 end
 function f.tick(t,changes,selected)
  local sample={objectBudgetKnown=true,objectSettled=true,objectFallback=false,objectIncreaseLimited=false}
  for k,v in pairs(changes or{})do sample[k]=v end
  local clock,gets,writes=f.clock,f.gets,f.writes
  local status,why=f.update(t,sample,selected)
  f.frames[#f.frames+1]={time=t,elapsed=f.clock-clock,gets=f.gets-gets,writes=f.writes-writes}
  return status,why
 end
 function f.untilTrue(predicate,start,finish,period)
  period=period or .1
  for i=0,math.floor(((finish or 60)-(start or 0))/period)do
   local t=(start or 0)+i*period;local status=f.tick(t)
   if predicate(status,t)then return t end
  end
  local g=f.s.worldDistance or{};local w=f.s.distanceRamp or{};local r=f.s.farDistanceRamp or{}
  error('budgeted forest condition not reached: broad='..tostring(w.selection)..'/'..tostring(w.cap)..' '..tostring(w.reason)
   ..'; far='..tostring(r.selection)..'/'..tostring(r.cap)..' '..tostring(r.reason)..'; broad rows='..tostring(g.worldVerifiedCount)..'/'..tostring(g.worldTotal)
   ..'; pending='..tostring(g.pending)..'; restores='..tostring(g.restoreFar)..'/'..tostring(g.restoreWorld))
 end
 function f.receipts()
  local info=f.s.farDistanceInfo;local g=f.s.worldDistance;local r=f.s.farDistanceRamp
  if info and info.selection>0 and not info.pending and info.available then
   assert(g.treeArea and g.treeArea.complete and g.treeArea.stage==info.selection,'provider completion must be part of the coherent family')
   local last=math.max(r.lastAttemptedLoadAt,r.lastWriteObserved)
   for _,suffix in ipairs(far)do
    local p=g.rowReceipts['wp.Runtime.LoadingRange'..suffix]
    assert(p and p.stage==info.selection and p.seq~=r.lastWriteSeq and p.observed-last>=.2,'every far row must be a genuine later-publication post-attempt receipt')
   end
   local desired=math.max(1,math.min(scales[info.selection+1],g.treeArea.radius/60000))
   assert(math.abs(f.values[near]-desired)<.001 and math.abs(f.values['fg.CullDistanceScale.DistantTrees']-scales[info.selection+1])<.001,
    'a deferred coefficient phase may not reuse its previous stage ACK as current coherent completion')
  end
 end
 return f
end
local count=0
local function test(name,fn)if mode=='all'or mode==name then fn();count=count+1;print('PASS '..name)end end
test('slow-unchanged-getters-progress',function()
 for _,cost in ipairs({.001,.003})do
  local f=fixture(cost)
  local t=f.untilTrue(function()return f.component and f.component.enabled and f.s.worldDistance.treeArea.complete end,0,6)
  local firstProvider=t
  assert(t<=6,'unchanged acknowledged rows cannot starve the first normal provider')
  t=f.untilTrue(function(s)f.receipts();return f.component and f.component.Shapes[1].Radius==400000 and not s.pending end,t+.1,80)
  assert(f.s.farDistanceRamp.selection==6 and f.s.farDistanceInfo.verifiedCount==4)
  local fullReads=0
  for _,frame in ipairs(f.frames)do if frame.time>1 and frame.gets>=12 then fullReads=fullReads+1 end end
  assert(fullReads==0,'recurring callbacks must not repeatedly sweep all12 getters before another phase can run')
  local maximum,total,n=0,0,0
  for _,frame in ipairs(f.frames)do if frame.time>1 then maximum=math.max(maximum,frame.elapsed);total=total+frame.elapsed;n=n+1 end end
  print(string.format('MODEL full-update getters cost=%.0fms; first provider complete=%.1fs; final forest cohort=%.1fs; recurring mean=%.2fms max=%.2fms; soft atomic overshoot included',cost*1000,firstProvider,t,total/n*1000,maximum*1000))
  f.M.restore(f.s,function()end)
 end
end)
test('rapid-selection-and-exit-read-interleave',function()
 local f=fixture(.003)
 for i=1,6 do f.tick(i*.1,nil,i)end
 local t=f.untilTrue(function()return f.component and f.component.enabled and f.s.worldDistance.treeArea.complete end,.7,8)
 assert(#f.components==1,'a quick1x-to10x slider pulse must retain one first-stage provider, not restart its setup')
 f.untilTrue(function(s)return f.component.Shapes[1].Radius==400000 and not s.pending end,t+.1,65)
 f.values['fg.CullDistanceScale.Runtime']=2
 local lowered=false
 for i=1,6 do
  f.tick(66+i*.1)
  if f.values[near]*2*60000<=f.component.Shapes[1].Radius+.01 then lowered=true;break end
 end
 assert(lowered,'routine fair near audit must promptly cut an enlarged handoff after game Runtime changes')
 f.M.restore(f.s,function()end)
 f=fixture(.003)
 f.readHook=function(name)
  if name=='wp.Runtime.LoadingRangeTreesEnv'then f.readHook=nil;f.s.exitRequestClock=f.now end
 end
 for i=0,20 do f.tick(i/10)end
 assert(f.values['wp.Runtime.LoadingRangeTreesEnv']==-1,'exit arriving in an actual getter must stop the following increasing Execute')
 f.M.restore(f.s,function()end)
end)
test('cohort-partial-failure-and-gameplay-refresh',function()
 local f=fixture(.003);f.tick(0)
 assert(not f.M.status(f.s).restoring,'active far loading with native broad range is loading, not restoring')
 local missing='wp.Runtime.LoadingRangeBakedFoliageGrid'
 f.readHook=function(name)if name==missing then error('one actual post-write row read unavailable')end end
 for i=1,35 do f.tick(i/10);assert(f.s.farDistanceRamp.selection==1,'a failed real row cannot be replaced by a cached coherent ACK')end
 f.readHook=nil
 f.untilTrue(function(s)f.receipts();return f.component and f.component.Shapes[1].Radius>=80000 and not s.pending end,3.6,35,.05)
 -- The next target must invalidate earlier row receipts before it can close.
 local r=f.s.farDistanceRamp;local nextSeq=r.lastWriteSeq
 f.tick(35.1,{seq=nextSeq,observed=r.lastWriteObserved})
 assert(f.s.farDistanceRamp.selection==0,'a stale publication cannot finance another stage')
 f.M.restore(f.s,function()end)
end)
test('pressure-restore-fence-and-recovery',function()
 local f=fixture(.003)
 local t=f.untilTrue(function(s)return s.requested>=1 and not s.pending end,0,70)
 f.tick(t+.1,{objectFallback=true})
 local g=f.s.worldDistance
 assert(f.component.dead and f.values[near]==1,'near reduction and provider stop outrank optional phase work')
 assert(f.s.farDistanceRamp.selection==0 and f.s.distanceRamp.selection==0)
 assert(g.restoreFar or g.restoreWorld,'partial native restoration must remain an admission fence')
 local clean=false
 for i=2,100 do
  f.tick(t+i*.1)
  if not g.restoreFar and not g.restoreWorld then clean=true;break end
  assert(f.s.farDistanceRamp.selection==0 and f.s.distanceRamp.selection==0,'new fresh samples cannot bypass the unfinished reduction cursor')
 end
 assert(clean,'native restoration must eventually finish under slow unchanged getters')
 f.s.farDistanceRamp.objectCeiling=nil;f.s.distanceRamp.objectCeiling=nil
 f.untilTrue(function()return #f.components>=2 and f.component.enabled end,t+10.2,t+25)
 f.M.restore(f.s,function()end)
end)
test('cancellation-and-diagnostic-slice',function()
 local f=fixture(.003)
 f.readHook=function(name)if name=='wp.Runtime.LoadingRangeBakedFoliageGrid'then f.readHook=nil;f.M.detachRender(f.s);f.generation=f.generation+1 end end
 local retired=false
 for i=0,60 do local _,why=f.tick(i/10);if why=='owner_retired'then retired=true;break end end
 assert(retired and f.later==0 and f.M.hasRangeDebt(),'a yielded cursor may never resume through departed bindings')
 assert(f.fresh()and not f.M.hasRangeDebt())
 f=fixture(.003);local t=f.untilTrue(function(s)return s.requested==6 and not s.pending end,0,80)
 local before=f.gets
 for i=1,30 do f.tick(t+i*.1)end
 assert(f.s.worldDistance.factorStage==6,'incremental diagnostic snapshots must also get a turn')
 assert(f.gets-before<180,'stable callbacks should not read every grid plus eight diagnostics every pump')
 f.M.restore(f.s,function()end)
end)
assert(count>0,'unknown phase-budget group')
print('PASS '..count..' costed-getter scheduling groups;1ms/3ms injected getters, soft indivisible-transaction budget, no real frame-time/GPU claim')
