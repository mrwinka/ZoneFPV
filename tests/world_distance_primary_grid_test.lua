local path=arg[1]or'mod/Scripts/world_distance.lua'
local mode=arg[2]or'all'
local healthy={used=500000,projectedObjects=500000,objectBudgetKnown=true,objectSettled=true}
local base={'Terrain','Architecture','Props','TreesEnv','BakedFoliageGrid','HLOD_Terrain','HLOD_Architecture','HLOD_Architecture_HQ','HLOD_Props','HLOD_TreesEnv'}
local pair={'MainGrid','HLOD_MainGrid'}
local function fixture(options)
 options=options or{};local M=dofile(path);local clock=0;M.clock=function()return clock end
 local world={IsValid=function()return true end,GetAddress=function()return 77 end}
 local values={['r.ViewDistanceScale']=1,['fg.CullDistanceScale.Trees']=1};local grids={};local writes,logs={},{}
 local function add(name,range)
  grids[#grids+1]={GridName={ToString=function()return name end},LoadingRange=range}
  values['wp.Runtime.LoadingRange'..name]=-1
 end
 for i,n in ipairs(base)do add(n,1000*i)end
 if not options.noMetadata then add(pair[1],6300);add(pair[2],21590)end
 if options.optionalTree then add('BakedFoliageGridNonDistantTrees',40000)end
 grids.GetArrayNum=function()return #grids end
 if options.latePrimary then grids[1].LoadingRange=0 end
 if options.unsupported then values['wp.Runtime.LoadingRange'..options.unsupported]=0 end
 if options.badValue then values['wp.Runtime.LoadingRange'..pair[2]]=options.badValue end
 local queries=0
 FindAllOf=function(name)
  assert(name=='WorldPartitionRuntimeSpatialHash');queries=queries+1
  if options.latePrimary and queries==2 then grids[1].LoadingRange=1000;add(pair[1],6300);add(pair[2],21590)end
  return{{IsValid=function()return true end,GetWorld=function()return options.foreign and{IsValid=function()return true end,GetAddress=function()return 78 end}or world end,StreamingGrids=grids}}
 end
 local s={pc={},world=world};local sys={}
 function sys:GetConsoleVariableFloatValue(n)
  if options.get then options.get(n,s,M)end
  return values[n]or 0
 end
 function sys:ExecuteConsoleCommand(pc,cmd,owner)
  assert(pc==owner);local n,v=cmd:match('^(%S+) (%S+)$');v=assert(tonumber(v));values[n]=v
  writes[#writes+1]={name=n,value=v};clock=clock+(options.cost or 0)
  if options.execute then options.execute(n,s,M)end
 end
 local function update(t,change,selection)
  local sample={known=true,seq=math.floor(t*100)+1,observed=t,ram=2048,commit=5000,projectedCommit=5000,used=500000,maximum=786432,reusable=0,reusableKnown=true,capacityState=1}
  for k,v in pairs(change or{})do sample[k]=v end
  return M.update(s,sys,selection or 6,function(l)logs[#logs+1]=l end,t,false,sample,false)
 end
 local function count(n)local x=0;for _,r in ipairs(writes)do if not n or r.name==n then x=x+1 end end;return x end
 return M,s,sys,values,writes,update,count,logs,function()return queries end
end
local n=0
local function test(name,fn)if mode=='all'or mode==name then fn();n=n+1;print('PASS '..name)end end
test('qualified-primary-pair',function()
 local M,s,sys,v,w,u,count,logs,queries=fixture();u(0);u(.11)
 assert(M.status(s).grids==12 and M.status(s).total==12,'same-world supported MainGrid/HLOD_MainGrid must join the existing geometry receipt')
 assert(v['wp.Runtime.LoadingRangeMainGrid']==7875 and v['wp.Runtime.LoadingRangeHLOD_MainGrid']==26987.5)
 assert(queries()==1,'extra supported grids reuse the existing same-world census')
 for i=1,250 do u(i*.1,healthy)end
 assert(v['wp.Runtime.LoadingRangeMainGrid']==63000 and v['wp.Runtime.LoadingRangeHLOD_MainGrid']==215900)
 assert(not M.status(s).pending and M.status(s).grids==12)
 local f=M.feedback(s,6);assert(f.total==12 and f.grids==12 and f.treeGridState==0)
 assert(M.encodeFeedback(f,10),'bounded twelve-grid status must remain serializable')
 M.restore(s,function()end)
 for _,name in ipairs(pair)do assert(v['wp.Runtime.LoadingRange'..name]==-1,'exact original override sentinel must restore')end
end)
test('sparse-unsupported-pair',function()
 for _,opts in ipairs({{unsupported='MainGrid'},{unsupported='HLOD_MainGrid'},{badValue=math.huge},{noMetadata=true},{foreign=true}})do
  local M,s,sys,v,w,u,count=fixture(opts);u(0)
  assert(M.status(s).total==10,'a partial, absent or foreign-world pair cannot receive extra admission credit')
  assert(count('wp.Runtime.LoadingRangeMainGrid')==0 and count('wp.Runtime.LoadingRangeHLOD_MainGrid')==0)
 end
end)
test('thirteen-grid-optional-tree',function()
 local M,s,sys,v,w,u=fixture({optionalTree=true});u(0);u(.11)
 local f=M.feedback(s,6);assert(f.total==13 and f.grids==13 and f.treeGridState==1 and M.encodeFeedback(f,11))
end)
test('late-primary-preserves-tree',function()
 local M,s,sys,v,w,u,count,logs,queries=fixture({optionalTree=true,noMetadata=true,latePrimary=true});u(0)
 assert(M.status(s).total==11 and M.status(s).treeGridState==1 and M.status(s).pending)
 u(.2)
 local f=M.feedback(s,6)
 assert(queries()==2 and f.total==13 and f.grids==13 and f.treeGridState==1 and M.encodeFeedback(f,12),'a later primary pair must retain the previously admitted tree grid and its status parity')
 assert(v['wp.Runtime.LoadingRangeBakedFoliageGridNonDistantTrees']==50000)
 M.restore(s,function()end);assert(v['wp.Runtime.LoadingRangeBakedFoliageGridNonDistantTrees']==-1)
end)
test('exit-request-no-increase',function()
 local M,s,sys,v,w,u,count=fixture();u(0);u(1)
 local before=count();local old=v['wp.Runtime.LoadingRangeArchitecture']
 s.exitRequestClock=1.1 -- Actual main.exit sets this before thermalExitReason.
 for t=2,6 do u(t)end
 assert(count()==before and v['wp.Runtime.LoadingRangeArchitecture']==old,'a requested exit must not admit a later increasing cell stage')
 assert(M.status(s).selected==6,'safety gating never rewrites the saved selection')
 u(7,nil,1);assert(v['wp.Runtime.LoadingRangeArchitecture']==2500,'requested reductions remain permitted during cleanup')
 u(8,{memoryFallback=true},6);assert(v['wp.Runtime.LoadingRangeArchitecture']==-1,'fresh pressure still restores exact native ranges')
 M.restore(s,function()end);assert(not s.worldDistance)
 local M2,s2,_,v2,_,u2=fixture()
 for i=0,200 do u2(i*.1,healthy);if v2['wp.Runtime.LoadingRangeArchitecture']==4000 then break end end
 assert(M2.status(s2).requested==3 and v2['wp.Runtime.LoadingRangeArchitecture']==4000,'a fresh session is not latched by an earlier exit')
end)
test('exit-before-first-stage-and-partial-stage',function()
 local M,s,sys,v,w,u,count=fixture();s.exitRequestClock=0;u(0)
 assert(count()==0 and v['r.ViewDistanceScale']==1,'an exit requested before the first update cannot admit renderer or world increases')
 local M2,s2,sys2,v2,w2,u2,count2=fixture({cost=.006});u2(0)
 local before=count2();s2.exitRequestClock=.1
 for i=1,5 do u2(i*.2)end
 assert(count2()==before,'pending rows in a partially entered stage cannot keep allocating during exit')
 for i=1,20 do M2.restore(s2,function()end)end
 assert(v2['wp.Runtime.LoadingRangeTerrain']==-1 and not s2.worldDistance,'the one physically changed row still restores exactly')
end)
test('pair-owner-cancel',function()
 local M,s,sys,v,w,u,count=fixture({get=function(name,s,M)if name=='wp.Runtime.LoadingRangeMainGrid'then M.detachRender(s)end end})
 local _,why=u(0);assert(why=='owner_retired'and count('wp.Runtime.LoadingRangeMainGrid')==0 and count('wp.Runtime.LoadingRangeHLOD_MainGrid')==0)
end)
test('pair-foreign-restore',function()
 local M,s,sys,v,w,u,count=fixture();u(0);u(.11)
 v['wp.Runtime.LoadingRangeMainGrid']=19000;u(2)
 M.restore(s,function()end);assert(v['wp.Runtime.LoadingRangeMainGrid']==19000 and v['wp.Runtime.LoadingRangeHLOD_MainGrid']==-1)
end)
test('pair-slow-budget-and-pressure',function()
 local M,s,sys,v,w,u,count=fixture({cost=.006});u(0)
 local wp=0;for _,r in ipairs(w)do if r.name:find('wp.Runtime.',1,true)then wp=wp+1 end end
 assert(wp<=1 and M.status(s).pending,'the full update, including render, admits at most one slow transaction in a soft slice')
 for i=1,250 do u(i*.11,healthy)end
 assert(M.status(s).grids==12 and M.status(s).requested==6)
 u(28,{commit=1535})
 for i=1,15 do u(28+i*.11,{commit=1535})end
 assert(v['wp.Runtime.LoadingRangeMainGrid']==-1 and v['wp.Runtime.LoadingRangeHLOD_MainGrid']==-1)
end)
print('PASS '..n..' primary geometry/exit boundary groups; injected console/metadata, no engine-residency or GPU claim')
