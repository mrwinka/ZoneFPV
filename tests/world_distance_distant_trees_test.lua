local path=arg[1]or'mod/Scripts/world_distance.lua'
local names={'Terrain','Architecture','Props','TreesEnv','BakedFoliageGrid','HLOD_Terrain','HLOD_Architecture','HLOD_Architecture_HQ','HLOD_Props','HLOD_TreesEnv','MainGrid','HLOD_MainGrid'}
local nearName='fg.CullDistanceScale.Trees'
local farName='fg.CullDistanceScale.DistantTrees'
local function near(a,b)assert(type(a)=='number'and math.abs(a-b)<.00001,tostring(a)..' differs from '..tostring(b))end
local function fixture(options)
 options=options or{};local M=dofile(path);local elapsed=0;M.clock=function()return elapsed end
 local world={IsValid=function()return true end,GetAddress=function()return 100 end};local grids={}
 local values={['r.ViewDistanceScale']=1,[nearName]=1,[farName]=options.baseline==nil and 1 or options.baseline,
  ['fg.CullDistanceScale.DistantTrees.Runtime']=.5,['fg.CullDistanceScale.DistantFoliage']=1,['fg.CullDistanceScale.DistantFoliage.Runtime']=1}
 for i,n in ipairs(names)do local name=n;grids[i]={GridName={ToString=function()return name end},LoadingRange=i*1000};values['wp.Runtime.LoadingRange'..name]=-1 end
 grids.GetArrayNum=function()return #grids end
 FindAllOf=function()return{{IsValid=function()return true end,GetWorld=function()return world end,StreamingGrids=grids}}end
 local s={world=world,pc={}};local writes={};local sys={}
 function sys:GetConsoleVariableFloatValue(name)
  if options.read then options.read(name,s,M,values)end
  elapsed=elapsed+(options.readCostFor and options.readCostFor(name)or 0)
  return values[name]or 0
 end
 function sys:ExecuteConsoleCommand(pc,cmd,owner)
  assert(pc==owner);local name,value=cmd:match('^(%S+) (%S+)$');value=tonumber(value)
  writes[#writes+1]={name=name,value=value};values[name]=value;elapsed=elapsed+(options.costFor and options.costFor(name)or options.cost or 0)
  if options.execute then options.execute(name,s,M,values)end
 end
 local function update(t,changes,selected)
  local sample={known=true,seq=math.floor(t*1000)+1,observed=t,ram=4000,commit=7000,projectedCommit=7000,used=550000,maximum=720896}
  for k,v in pairs(changes or{})do sample[k]=v end
  return M.update(s,sys,selected or 6,function()end,t,false,sample,false)
 end
 local function count(name)local n=0;for _,w in ipairs(writes)do if w.name==name then n=n+1 end end;return n end
 -- Exact far-tree coefficient operations established in current PE at
 -- 0x22dc640..675 / 0x5013a70..ac8. Loaded tree cells alone cannot alter it.
 local function farCull()
  local tree=math.max(0,values[farName]*values['fg.CullDistanceScale.DistantTrees.Runtime'])
  local foliage=math.max(0,values['fg.CullDistanceScale.DistantFoliage']*values['fg.CullDistanceScale.DistantFoliage.Runtime'])
  return 100000*math.max(0,math.min(100,tree*foliage))
 end
 return M,s,sys,values,writes,update,count,options,farCull
end

do
 local M,s,sys,v,w,u,count,options,farCull=fixture();local originalCull=farCull()
 for i=0,150 do u(i*.1)end
 near(farCull(),originalCull*10)
 near(v[farName],10);near(v[nearName],1)
 assert(M.status(s).trees.clamped and count(nearName)==0)
 assert(M.status(s).grids==12 and M.status(s).distantTrees.available)
 near(M.status(s).distantTrees.multiplier,10)
 assert(count(farName)>0 and count('fg.CullDistanceScale.DistantTrees.Runtime')==0)
 assert(count('fg.CullDistanceScale.DistantFoliage')==0 and count('fg.CullDistanceScale.DistantFoliage.Runtime')==0)
 assert(count('foliage.LODDistanceScale')==0 and count('foliage.ForceLOD')==0 and count('fg.DensityScale.DistantTrees')==0)
 M.restore(s,function()end);near(v[farName],1);near(farCull(),originalCull)
 print('PASS engine far-tree consumer scales10x while near-only baseline leaves it unchanged; volume/runtime, foliage, density and LOD remain game-owned; exact restore')
end
do
 local M,s,sys,v,w,u,count=fixture();u(0);u(1);u(1.1);assert(v[farName]>1)
 u(1.2,{memoryFallback=true});near(v[farName],1)
 for t=1.4,2,.2 do u(t,{commit=1800})end
 near(v[farName],1)
 print('PASS distant-tree expansion shares native memory fallback and increase reserve with geometry')
end
do
 local M,s,sys,v,w,u,count=fixture();u(0);s.exitRequestClock=.1
 for t=1,7 do u(t)end
 near(v[farName],1)
 print('PASS exit intent prevents further far-tree increases')
end
do
 local M,s,sys,v,w,u,count=fixture();u(0);u(.2);u(.31);v[farName]=1.8
 for t=1,7 do u(t)end
 near(v[farName],1.8);assert(M.status(s).distantTrees.foreign)
 M.restore(s,function()end);near(v[farName],1.8)
 print('PASS external distant-tree quality edits release only their owned scalar and survive exit')
end
do
 local M,s,sys,v,w,u,count,options=fixture()
 options.execute=function(name,_,_,values)if name==farName then options.read=function(n)if n==farName then error('readback unavailable')end end end end
 u(0);u(.2);u(.31);assert(M.status(s).distantTrees.pending)
 options.execute=nil;options.read=nil;u(.42);assert(M.status(s).distantTrees.available)
 near(v[farName],1.25);M.restore(s,function()end);near(v[farName],1)
 print('PASS ambiguous far-tree setter keeps attempted journal and needs exact fresh confirmation')
end
do
 local M,s,sys,v,w,u,count,options=fixture({execute=function(name,s,M)if name==farName then M.detachRender(s)end end})
 u(0);u(.2);local _,why=u(.31);assert(why=='owner_retired'and M.hasRangeDebt())
 options.execute=nil
 assert(M.restoreRangesFresh(sys,{},function()end,function()return true end));near(v[farName],1)
 print('PASS owner retirement during far-tree write leaves pure restore debt; fresh library restores exact original')
end
do
 local M,s,sys,v,w,u,count,options=fixture({baseline=0})
 for i=0,150 do u(i*.1)end
 assert(M.status(s).grids==12 and not M.status(s).distantTrees.available and count(farName)==0)
 print('PASS unavailable/disabled far-tree getter never creates a setting or blocks supported geometry')
end
do
 local M,s,sys,v,w,u,count=fixture({baseline=30});for i=0,150 do u(i*.1)end
 near(v[farName],100);near(M.status(s).distantTrees.multiplier,100/30)
 assert(M.status(s).distantTrees.clamped);M.restore(s,function()end);near(v[farName],30)
 local M,s,sys,v,w,u,count=fixture({baseline=150});for i=0,150 do u(i*.1)end
 near(v[farName],150);assert(count(farName)==0 and M.status(s).distantTrees.clamped)
 print('PASS far-tree scalar respects the proven engine100 ceiling and preserves preexisting out-of-range custom values')
end
do
 local M,s,sys,v,w,u,count,options=fixture({readCostFor=function(name)return name==nearName and .006 or 0 end})
 u(0)
 assert(M.status(s).total==12 and count(farName)==0 and M.status(s).pending)
 local first
 for i=1,10 do u(i*.1);if count(farName)>0 then first=i*.1;break end end
 assert(first and count(farName)==1 and v[farName]==1.25 and M.status(s).grids==12)
 options.readCostFor=nil;u(1.1);assert(M.status(s).total==12)
 print('PASS a slow near-tree getter yields its slice without starving the next far phase; actual scalar readback and geometry denominator remain correct')
end
print('PASS9 distant-tree consumer and lifecycle groups; offline injected bindings, no game residency or pixel claim')
