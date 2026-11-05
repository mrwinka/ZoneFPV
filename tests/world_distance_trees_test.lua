local path=arg[1]or'mod/Scripts/world_distance.lua'
local healthy={used=450000,projectedObjects=450000,objectBudgetKnown=true,objectSettled=true}
local names={'Terrain','Architecture','Props','TreesEnv','BakedFoliageGrid','HLOD_Terrain','HLOD_Architecture','HLOD_Architecture_HQ','HLOD_Props','HLOD_TreesEnv'}
local tree='fg.CullDistanceScale.Trees'
local extra='wp.Runtime.LoadingRangeBakedFoliageGridNonDistantTrees'
local function fixture(options)
 options=options or{};local M=dofile(path);local elapsed=0;M.clock=function()return elapsed end;options.reads={}
 local world={IsValid=function()return true end,GetAddress=function()return 1 end};local items={}
 local values={['r.ViewDistanceScale']=1,[tree]=options.tree==nil and .7 or options.tree}
 for i,n in ipairs(names)do local name=n;items[#items+1]={GridName={ToString=function()return name end},LoadingRange=i*1000};values['wp.Runtime.LoadingRange'..name]=-1 end
 if options.treeGrid then
  items[#items+1]={GridName={ToString=function()return'BakedFoliageGridNonDistantTrees'end},LoadingRange=options.treeGridRange or 40000}
  values[extra]=options.unsupportedGrid and 0 or(options.gridValue or -1)
 end
 items.GetArrayNum=function()return #items end
 FindAllOf=function()return{{IsValid=function()return true end,GetWorld=function()return world end,StreamingGrids=items}}end
 local s={pc={},world=world};local writes={};local sys={}
 function sys:GetConsoleVariableFloatValue(n)
  options.reads[n]=(options.reads[n]or 0)+1
  if options.read then options.read(n,values)end
  return values[n]or 0
 end
 function sys:ExecuteConsoleCommand(pc,command,owner)
  assert(pc==owner);local n,v=command:match('^(%S+) (%S+)$');v=tonumber(v);values[n]=v;elapsed=elapsed+(options.cost or 0);writes[#writes+1]={name=n,value=v}
  if options.execute then options.execute(n,v,values,s,M)end
 end
 local function update(now,change,selected)
  local sample={known=true,seq=math.floor(now*100)+1,observed=now,ram=2048,commit=5000,projectedCommit=5000,used=567518,maximum=720896}
  for k,v in pairs(change or{})do sample[k]=v end
  return M.update(s,sys,selected or 6,function()end,now,false,sample,false)
 end
 local function count(name)local n=0;for _,r in ipairs(writes)do if r.name==name then n=n+1 end end;return n end
 return M,s,sys,values,writes,update,count,options
end
local function near(a,b)assert(math.abs(a-b)<.00001,tostring(a)..' differs from '..tostring(b))end

do
 local M,s,sys,v,w,u,count=fixture();u(0)
 near(v[tree],.7)
 for i=1,250 do u(i*.1,healthy)end
 assert(M.status(s).requested==6 and M.status(s).grids==10)
 near(v[tree],.7);assert(M.status(s).trees.clamped and count(tree)==0)
 assert(count('fg.CullDistanceScale.Grass')==0 and count('foliage.CullDistanceScale')==0 and count('foliage.LODDistanceScale')==0)
 M.restore(s,function()end);near(v[tree],.7)
 print('PASS confirmedWP10x preserves the ordinary-tree coefficient and distant fade-in handoff without a qualified owned provider; no other foliage controls')
end
do
 local M,s,sys,v,w,u,count=fixture({tree=0});for i=0,250 do u(i*.1,healthy)end
 assert(count(tree)==0 and M.status(s).requested==6 and not M.status(s).trees.available)
 print('PASS unsupported/nonpositive tree getter cannot mint a setting or block the ten supported geometry grids')
end
do
 local M,s,sys,v,w,u,count=fixture({treeGrid=true});u(0);u(.11)
 assert(M.status(s).total==11 and M.status(s).grids==11 and M.status(s).treeGridState==1)
 near(v[extra],50000);for i=1,250 do u(i*.1,healthy)end;near(v[extra],400000)
 M.restore(s,function()end);assert(v[extra]==-1);near(v[tree],.7)
 print('PASS exact same-world optional tree grid plus registered-1 getter enables an eleven-grid receipt and exact sentinel restoration')
end
do
 local M,s,sys,v,w,u,count=fixture({treeGrid=true,unsupportedGrid=true});for i=0,250 do u(i*.1,healthy)end
 assert(M.status(s).total==11 and M.status(s).grids==11 and M.status(s).requested==6 and M.status(s).treeGridState==1)
 assert(count(extra)==0 and M.feedback(s,6).treeGridState==1 and s.farDistanceInfo.available==false)
 print('PASS normal grid has a native receipt but no usable provider: no invented CVar, native foliage retained, independent detailed geometry still progresses')
end
do
 local M,s,sys,v,w,u,count=fixture();u(0);u(1);near(v[tree],.7)
 u(1.2,{memoryFallback=true});near(v[tree],.7);assert(M.status(s).requested==0)
 u(1.4,{memoryFallback=true});near(v[tree],.7)
 print('PASS current memory fallback reduces world cells while the tree handoff stays at baseline')
end
do
 local M,s,sys,v,w,u,count=fixture();u(0);v[tree]=1.8;u(1)
 assert(M.status(s).trees.available and count(tree)==0);near(v[tree],1.8)
 M.restore(s,function()end);near(v[tree],1.8)
 print('PASS external tree quality change is observed without acquiring a scalar lease; later stages and exit preserve it')
end
do
 local M,s,sys,v,w,u,count,options=fixture()
 options.read=function(n)if n==tree then M.detachRender(s)end end
 local _,reason=u(0);assert(reason=='owner_retired'and M.hasRangeDebt())
 local fresh={GetConsoleVariableFloatValue=function(_,n)return v[n]end,ExecuteConsoleCommand=function(_,_,cmd)local n,value=cmd:match('^(%S+) (%S+)$');v[n]=tonumber(value)end}
 assert(M.restoreRangesFresh(fresh,{},function()end,function()return true end));near(v[tree],.7);assert(not M.hasRangeDebt())
 print('PASS cancellation during tree getter stops all later work; fresh exact restoration closes world-grid debt')
end
do
 local fail=true
 local M,s,sys,v,w,u,count,options=fixture()
 options.read=function(key)if fail and key==tree then error('readback temporarily unavailable')end end
 u(0);assert(not M.status(s).trees.available)
 options.read=nil;u(.2);assert(M.status(s).trees.available);near(v[tree],.7)
 M.restore(s,function()end);near(v[tree],.7)
 print('PASS failed tree getter publishes unavailable until fresh confirmation; it never writes or shifts the handoff')
end
do
 local M,s,sys,v,w,u,count=fixture({tree=150});for i=0,250 do u(i*.1,healthy)end
 near(v[tree],150);assert(count(tree)==0 and M.status(s).trees.available and M.status(s).trees.clamped)
 near(M.status(s).trees.multiplier,1);M.restore(s,function()end);near(v[tree],150)
 print('PASS a custom original above engine100 is never reduced by an increasing world slider; actual/base remains1 with truthful limit')
end
do
 local M,s,sys,v,w,u,count,options=fixture({cost=.006});u(0)
 assert((options.reads[tree]or 0)==0 and count(tree)==0 and(not M.status(s).trees or M.status(s).trees.pending))
 local completed
 for i=1,30 do u(i*.1);if M.status(s).grids==10 then completed=i*.1;break end;assert(count(tree)==0)end
 assert(completed and count(tree)==0,'the completing slow transaction still yields before tree work')
 u(completed+.11);assert(count(tree)==0 and M.status(s).trees.available,'a later safe callback observes the baseline handoff')
 print('PASS tree work does not stack an extra reflected getter after the world batch soft budget is spent')
end
do
 for _,bad in ipairs({-1,0,math.huge,0/0})do
  local M,s,sys,v,w,u,count=fixture({tree=bad});for i=0,250 do u(i*.1,healthy)end
  assert(count(tree)==0 and not M.status(s).trees.available)
 end
 print('PASS missing, disabled and nonfinite tree coefficient never create a new override')
end
do
 local M,s,sys,v,w,u,count,options=fixture({treeGrid=true})
 options.read=function(n)if n==extra then M.detachRender(s)end end
 local _,why=u(0);assert(why=='owner_retired'and count(extra)==0 and count(tree)==0)
 print('PASS optional tree-grid getter cancellation cannot publish the eleventh grid or issue later tree writes')
end
do
 for _,change in ipairs({{treeGridRange=math.huge},{treeGridRange=10000000},{gridValue=math.huge},{gridValue=10000000}})do
  change.treeGrid=true;local M,s,sys,v,w,u,count=fixture(change)
  for i=0,250 do u(i*.1,healthy)end
  local baselineValid=not change.treeGridRange
  assert(M.status(s).total==(baselineValid and 11 or 10)and M.status(s).requested==6
   and M.status(s).treeGridState==(baselineValid and 1 or 2)and count(extra)==0)
 end
 print('PASS invalid metadata never joins a normal grid; an unusable getter creates no override or provider and never strands independent geometry')
end
print('PASS13 tree-specific distance behavior groups; injected bindings, no forest pixel/GPU claim')
