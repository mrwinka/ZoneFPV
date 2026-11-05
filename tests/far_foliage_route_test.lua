local path=arg[1]or'mod/Scripts/world_distance.lua'
local mode=arg[2]or'all'
local names={'Terrain','Architecture','Props','TreesEnv','BakedFoliageGrid','HLOD_Terrain','HLOD_Architecture','HLOD_Architecture_HQ','HLOD_Props','HLOD_TreesEnv','MainGrid','HLOD_MainGrid'}
local far={TreesEnv=true,BakedFoliageGrid=true,HLOD_TreesEnv=true}
local function fixture(options)
 options=options or{}
 local f={now=0,clock=0,values={['r.ViewDistanceScale']=1,['fg.CullDistanceScale.Trees']=options.near or 1,['fg.CullDistanceScale.DistantTrees']=1},writes={},logs={},hooks={}}
 f.M=dofile(path);f.M.clock=function()return f.clock end
 local world={IsValid=function()return true end,GetAddress=function()return 77 end}
 local rows={};rows.GetArrayNum=function()return #rows end
 f.ranges={}
 for i,name in ipairs(names)do
  local n=name;local range=n=='BakedFoliageGrid'and 50000 or n=='HLOD_TreesEnv'and 76000 or i*1000
  rows[i]={GridName={ToString=function()return n end},LoadingRange=range};f.ranges[n]=range
  f.values['wp.Runtime.LoadingRange'..n]=-1
 end
 -- This retained named-family fixture deliberately has no ordinary-grid
 -- baseline. The separate normal_forest_route fixture covers that provider.
 FindAllOf=function(name)assert(name=='WorldPartitionRuntimeSpatialHash','no optional area discovery');return{{IsValid=function()return true end,GetWorld=function()return world end,StreamingGrids=rows}}end
 f.allocations=0;FName=function()error('no extra tree source names')end
 StaticFindObject=function()f.allocations=f.allocations+1;error('no extra full-tree provider')end
 f.s={world=world,pc={},camera={}}
 f.sys={}
 function f.sys:GetConsoleVariableFloatValue(name)
  if f.hooks.read then f.hooks.read(name)end
  return f.values[name]or 0
 end
 function f.sys:ExecuteConsoleCommand(_,command)
  local name,value=command:match('^(%S+) (%S+)$');value=assert(tonumber(value))
  f.values[name]=value;f.writes[#f.writes+1]={name=name,value=value,now=f.now,seq=f.seq}
  f.clock=f.clock+(options.cost or 0)
  if f.hooks.execute then f.hooks.execute(name,value)end
 end
 function f.tick(t,changes,selected)
  f.now=t;f.seq=math.floor(t*1000)+1
  local sample={known=true,seq=f.seq,observed=t,ram=4096,commit=12000,projectedCommit=12000,used=350000,projectedObjects=350000,maximum=786432,
   reusable=0,reusableKnown=true,capacityState=1,objectBudgetKnown=true,objectSettled=true,objectFallback=false,objectIncreaseLimited=false}
  for k,v in pairs(changes or{})do sample[k]=v end
  f.seq=sample.seq
  return f.M.update(f.s,f.sys,selected or 6,function(line)f.logs[#f.logs+1]=line end,t,false,sample,false)
 end
 function f.untilTrue(predicate,start,finish)
  for i=math.floor((start or 0)*10),math.floor((finish or 40)*10)do
   f.tick(i/10);if predicate()then return i/10 end
  end
  error('condition not reached: '..table.concat(f.logs,'\n'))
 end
 function f.count(suffix)
  local count=0;for _,w in ipairs(f.writes)do if w.name=='wp.Runtime.LoadingRange'..suffix then count=count+1 end end;return count
 end
 function f.close()
  options.cost=0;f.M.restore(f.s,function()end)
  for _=1,20 do if not f.M.hasRangeDebt()then break end;assert(f.M.restoreRangesFresh(f.sys,{},function()end,function()return true end))end
 end
 return f
end
if rawget(_G,'ZONEFPV_FAR_FIXTURE_ONLY')then return fixture end
local n=0
local function test(name,fn)if mode=='all'or mode==name then fn();n=n+1;print('PASS '..name)end end
test('far-priority-and-independent-ceiling',function()
 local f=fixture({near=3.5})
 local firstWorld=f.untilTrue(function()
  local s=f.M.status(f.s)
  for _,w in ipairs(f.writes)do
   if w.name=='wp.Runtime.LoadingRangeArchitecture'then
    assert(s.distantTrees and s.distantTrees.multiplier==10,'detailed actor loading must wait for the far forest target')
   end
  end
  return f.values['wp.Runtime.LoadingRangeArchitecture']==f.ranges.Architecture*3
 end)
 assert(f.s.farDistanceRamp.selection==6 and f.s.distanceRamp.selection==4)
 local stopped=f.tick(firstWorld+.1,{objectFallback=true})
 assert(stopped.requested==0 and f.s.distanceRamp.objectCeiling==3,'concrete latest broad burst learns2x ceiling')
 assert(f.s.farDistanceRamp.objectCeiling==nil,'stable10x far forest must not be blamed for a later Props burst')
 f.untilTrue(function()local s=f.M.status(f.s);return s.requested==3 and s.distantTrees and s.distantTrees.multiplier==10 and not s.pending end,firstWorld+.2,firstWorld+35)
 local s=f.M.status(f.s);local packet=f.M.feedback(f.s,6)
 assert(s.total==12 and s.grids==12 and s.multiplier==2 and s.limited)
 assert(packet.farMilli==10000 and packet.treeMilli==1000 and f.M.encodeFeedback(packet,10))
 assert(f.values['wp.Runtime.LoadingRangeBakedFoliageGrid']==500000 and f.values['wp.Runtime.LoadingRangeHLOD_TreesEnv']==760000)
 assert(f.values['fg.CullDistanceScale.Trees']==3.5 and f.allocations==0 and f.count('BakedFoliageGridNonDistantTrees')==0)
 f.close();for _,name in ipairs(names)do assert(f.values['wp.Runtime.LoadingRange'..name]==-1)end
 assert(f.values['fg.CullDistanceScale.Trees']==3.5 and f.values['fg.CullDistanceScale.DistantTrees']==1)
end)
test('native-world-wide-far',function()
 local f=fixture()
 local t=f.untilTrue(function()return f.count('Architecture')>0 end)
 assert(f.s.distanceRamp.selection==1)
 f.tick(t+.1,{objectFallback=true})
 assert(f.s.distanceRamp.objectCeiling==0 and f.s.farDistanceRamp.objectCeiling==nil)
 f.untilTrue(function()local s=f.M.status(f.s);return s.requested==0 and s.distantTrees and s.distantTrees.multiplier==10 and not s.pending end,t+.2,t+30)
 local status=f.M.status(f.s);local packet=f.M.feedback(f.s,6)
 assert(status.total==12 and status.grids==12 and status.multiplier==1 and status.limited)
 assert(packet.effective==0 and packet.farMilli==10000 and packet.cap==0 and f.M.encodeFeedback(packet,11))
 for _,name in ipairs(names)do if not far[name]then assert(f.values['wp.Runtime.LoadingRange'..name]==-1)end end
 f.close()
end)
test('one-publication-and-ambiguous-far-write',function()
 for _,failure in ipairs({'execute','readback'})do
  local f=fixture();local mutated=false
  f.hooks.execute=function(name)
   if name=='wp.Runtime.LoadingRangeBakedFoliageGrid'and not mutated then
    mutated=true
    if failure=='execute'then error('native queued then threw')end
    f.hooks.read=function(n)if n==name then error('ACK unavailable')end end
   end
  end
  f.tick(0,{objectBudgetKnown=false})
  assert(mutated and f.count('Architecture')==0,'lost far ACK must reserve its sample before native mutation')
  f.hooks.execute=nil;f.hooks.read=nil
  f.tick(.05,{seq=1,observed=0,objectBudgetKnown=false})
  assert(f.count('Architecture')==0,'same native publication cannot buy a second family')
  f.tick(.11,{objectBudgetKnown=false})
  assert(f.count('Architecture')==1,'fresh publication may finish the other coherent family')
  f.close()
 end
end)
test('post-write-warm-window-priority',function()
 local f=fixture();local t=f.untilTrue(function()return f.s.farDistanceRamp and f.s.farDistanceRamp.selection==4 end)
 local before=f.count('Architecture')
 for i=1,15 do f.tick(t+i*.1)end
 assert(f.s.farDistanceRamp.selection==4 and f.count('Architecture')==before,'far post-write quiet interval cannot be spent on optional detailed actors')
 f.tick(f.s.farDistanceRamp.lastAttemptedLoadAt+2.2);assert(f.s.farDistanceRamp.selection>=5,'healthy fresh post-write allocation observation permits larger far stage')
 f.close()
end)
test('last-target-proof-and-quiet-priority',function()
 local f=fixture();local t=f.untilTrue(function()return f.s.farDistanceRamp and f.s.farDistanceRamp.selection==6 end)
 assert(f.values['fg.CullDistanceScale.DistantTrees']<10 and f.count('Architecture')==0,'radius ACK alone cannot extend the outer cutoff or spend the final queue budget')
 f.tick(t+.1);assert(f.values['fg.CullDistanceScale.DistantTrees']<10 and f.count('Architecture')==0)
 f.tick(t+.5);assert(f.values['fg.CullDistanceScale.DistantTrees']==10 and f.count('Architecture')==0,'later coherent readbacks qualify the far cutoff only')
 local last=f.s.farDistanceRamp.lastAttemptedLoadAt
 f.tick(t+1.9);assert(f.count('Architecture')==0,'prior allocator quiet cannot settle the final far request before two post-write seconds')
 f.tick(last+2.1);assert(f.count('Architecture')>0,'fresh settled last far request, including OUT mutation, releases detailed geometry')
 f.close()
end)
test('cached-publication-cannot-borrow-pre-attempt-time',function()
 local f=fixture()
 f.tick(.9,{observed=0},1)
 assert(f.values['fg.CullDistanceScale.DistantTrees']==1 and f.count('Architecture')==0)
 f.tick(1.0,nil,1);assert(f.values['fg.CullDistanceScale.DistantTrees']==1,'cached native observation cannot predate the actual far loading attempt')
 f.tick(1.2,nil,1);assert(f.values['fg.CullDistanceScale.DistantTrees']==1.25)
 f.tick(2.0,nil,1);assert(f.count('Architecture')==0,'only1.1 actual post-attempt seconds have elapsed')
 f.tick(2.8,nil,1);assert(f.count('Architecture')==0)
 f.tick(3.1,nil,1);assert(f.count('Architecture')==0,'OUT at1.2 cannot borrow the earlier0.9 row-attempt clock')
 f.tick(3.3,nil,1);assert(f.count('Architecture')>0,'OUT attempt at1.2 must also earn two actual post-write seconds')
 f.close()
end)
test('global-pressure-and-stale-sample',function()
 local f=fixture();f.untilTrue(function()return f.M.status(f.s).distantTrees.multiplier==10 end)
 f.tick(20,{objectIncreaseLimited=true})
 local count=#f.writes;f.tick(20.2,{objectIncreaseLimited=true})
 assert(#f.writes==count,'global increase gate applies to both families')
 local s=f.tick(20.4,{objectFallback=true});assert(s.requested==0 and f.s.farDistanceRamp.selection==0)
 assert(f.values['fg.CullDistanceScale.DistantTrees']==1)
 f.tick(22,{observed=20.4});assert(f.s.distanceRamp.selection==0 and f.s.farDistanceRamp.selection==0)
 f.close()
end)
test('foreign-far-does-not-strand-broad-family',function()
 local f=fixture();local t=f.untilTrue(function()local s=f.M.status(f.s);return s.distantTrees and s.distantTrees.multiplier==10 end)
 f.values['wp.Runtime.LoadingRangeBakedFoliageGrid']=12345
 f.untilTrue(function()local s=f.M.status(f.s);return s.requested==6 and not s.pending end,t+.1,t+30)
 assert(f.values['wp.Runtime.LoadingRangeBakedFoliageGrid']==12345 and f.s.farDistanceRamp.selection==0)
 assert(f.values['wp.Runtime.LoadingRangeArchitecture']==f.ranges.Architecture*10,'a foreign far receipt cannot strand the separate broad family')
 assert(f.M.status(f.s).grids==11 and f.M.status(f.s).total==12 and f.M.status(f.s).limited)
 f.close();assert(f.values['wp.Runtime.LoadingRangeBakedFoliageGrid']==12345,'foreign far override must survive restore')
end)
test('unavailable-far-pair-and-owner-cancel',function()
 local f=fixture();f.values['wp.Runtime.LoadingRangeBakedFoliageGrid']=0
 f.untilTrue(function()return f.M.status(f.s).requested==6 and not f.M.status(f.s).pending end)
 assert(f.values['wp.Runtime.LoadingRangeBakedFoliageGrid']==0 and f.s.farDistanceRamp.selection==0,'unsupported far getter cannot create a CVar or strand broad geometry')
 f.close()
 f=fixture();local retired=false
 f.hooks.execute=function(name)if name=='wp.Runtime.LoadingRangeBakedFoliageGrid'then retired=true;f.M.detachRender(f.s)end end
 local _,why=f.tick(0);assert(retired and why=='owner_retired'and f.M.hasRangeDebt())
 local count=#f.writes;f.tick(.2);assert(#f.writes==count,'retired owner cannot continue either family')
 f.hooks.execute=nil
 assert(f.M.restoreRangesFresh(f.sys,{},function()end,function()return true end))
 assert(f.values['wp.Runtime.LoadingRangeBakedFoliageGrid']==-1)
end)
print('PASS '..n..' far-foliage route groups; injected bindings only, actual forest pixels and allocation cost unmeasured')
