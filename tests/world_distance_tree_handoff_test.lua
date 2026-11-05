local path=arg[1]or'mod/Scripts/world_distance.lua'
local mode=arg[2]or'all'
local scales={1,1.25,1.5,2,3,5,10}
local names={'Terrain','Architecture','Props','TreesEnv','BakedFoliageGrid','HLOD_Terrain','HLOD_Architecture','HLOD_Architecture_HQ','HLOD_Props','HLOD_TreesEnv','MainGrid','HLOD_MainGrid'}
local nearName='fg.CullDistanceScale.Trees'
local farName='fg.CullDistanceScale.DistantTrees'
local optionalName='wp.Runtime.LoadingRangeBakedFoliageGridNonDistantTrees'
local function close(a,b,message)assert(type(a)=='number'and math.abs(a-b)<.00001,(message or'value mismatch')..': '..tostring(a)..' / '..tostring(b))end
local function clamp(x)return math.max(0,math.min(100,x))end

local function fixture(options)
 options=options or{};local M=dofile(path);local elapsed=0;M.clock=function()return elapsed end
 local world={IsValid=function()return true end,GetAddress=function()return 100 end}
 local values={['r.ViewDistanceScale']=1,[nearName]=options.near==nil and 1 or options.near,[farName]=options.far or 1,
  ['fg.CullDistanceScale.DistantTrees.Runtime']=.5,['fg.CullDistanceScale.DistantFoliage']=1,['fg.CullDistanceScale.DistantFoliage.Runtime']=1}
 local baseline={};for n,v in pairs(values)do baseline[n]=v end
 local grids={};local ranges={};local supported={}
 local function add(name,range,value)
  grids[#grids+1]={GridName={ToString=function()return name end},LoadingRange=range}
  local key='wp.Runtime.LoadingRange'..name;values[key]=value or -1;baseline[key]=values[key];ranges[key]=range
  if values[key]~=0 then supported[#supported+1]=key end
 end
 for i,n in ipairs(names)do add(n,i*1000)end
 if options.optional then add('BakedFoliageGridNonDistantTrees',40000,options.optional=='unsupported'and 0 or -1)end
 grids.GetArrayNum=function()return #grids end
 FindAllOf=function()return{{IsValid=function()return true end,GetWorld=function()return world end,StreamingGrids=grids}}end
 local s={world=world,pc={}};local writes={};local retired=false;local laterCalls=0;local sys={}
 local function live()
  if retired then laterCalls=laterCalls+1;error('old binding entered after retirement')end
 end
 function sys:GetConsoleVariableFloatValue(name)
  live();if options.read then options.read(name,s,M,values)end;return values[name]or 0
 end
 function sys:ExecuteConsoleCommand(pc,cmd,owner)
  live();assert(pc==owner);local name,value=cmd:match('^(%S+) (%S+)$');value=assert(tonumber(value))
  if name==farName and value>baseline[farName]then
   -- Far expansion must have an acknowledged range for every supported grid.
   -- This is only a range receipt: the visibility model below deliberately
   -- keeps ordinary-tree residency unchanged even when all13 grids ACK.
   for _,key in ipairs(supported)do
    if key=='wp.Runtime.LoadingRangeBakedFoliageGrid'or key=='wp.Runtime.LoadingRangeHLOD_TreesEnv'then
    assert(values[key]>0 and values[key]/ranges[key]+.00001>=value/baseline[farName],
     'far cutoff expanded ahead of coherent far-foliage pair admission: '..key)
    end
   end
  end
  values[name]=value;writes[#writes+1]={name=name,value=value}
  elapsed=elapsed+(options.costFor and options.costFor(name)or options.cost or 0)
  if options.execute then options.execute(name,s,M,values,function()retired=true end)end
 end
 local function update(t,changes,selection)
  local sample={known=true,seq=math.floor(t*1000)+1,observed=t,ram=4000,commit=7000,projectedCommit=7000,
   used=500000,maximum=786432,reusable=0,reusableKnown=true,capacityState=1}
  for k,v in pairs(changes or{})do sample[k]=v end
  return M.update(s,sys,selection==nil and 6 or selection,function()end,t,false,sample,false)
 end
 local function count(name)local n=0;for _,w in ipairs(writes)do if w.name==name then n=n+1 end end;return n end
 local function settle(selection)for i=0,250 do update(i*.1,nil,selection)end end
 local function freshRestore()
  local fresh={GetConsoleVariableFloatValue=function(_,name)return values[name]or 0 end,
   ExecuteConsoleCommand=function(_,_,cmd)local name,v=cmd:match('^(%S+) (%S+)$');values[name]=assert(tonumber(v))end}
  return M.restoreRangesFresh(fresh,{},function()end,function()return true end)
 end
 return{M=M,s=s,sys=sys,values=values,baseline=baseline,writes=writes,update=update,count=count,
  settle=settle,options=options,freshRestore=freshRestore,later=function()return laterCalls end}
end

-- Exact four argument roles from the current PE, not the old mistaken
-- interpretation of the final pair as another maximum cutoff:
-- 6bc/6c0 = InstanceStartCullDistance/InstanceEndCullDistance.
-- 6c4/6c8 = InstanceStartFadeInDistance/InstanceEndFadeInDistance.
-- A distant instance routes the combined far factor to the first pair and
-- the combined near factor to the fade-IN pair. A non-distant instance routes
-- the near factor to its first pair and unit factor to its fade-IN pair.
-- See CURRENT_TREE_FADEIN_GAP_PROOF.json; these authored centimetre distances
-- are synthetic. No test claims actual asset residency, GPU pixels or timing.
local function visibilityModel(f)
 local initialNear=clamp(f.baseline[nearName]);local initialFar=clamp(f.baseline[farName]*.5)
 assert(initialNear>0 and initialFar>0)
 local authored={nearStart=35000/initialNear,nearEnd=40000/initialNear,
  farStart=90000/initialFar,farEnd=100000/initialFar,
  fadeStart=30000/initialNear,fadeEnd=40000/initialNear}
 local function args(nearValue,farValue,distant)
  local n=clamp(nearValue);local d=clamp(math.max(0,farValue*.5))
  local c=distant and d or n;local fade=distant and n or 1
  return{math.floor((distant and authored.farStart or authored.nearStart)*c),
   math.floor((distant and authored.farEnd or authored.nearEnd)*c),
   math.floor(authored.fadeStart*fade),math.floor(authored.fadeEnd*fade)}
 end
 local originalNear=args(f.baseline[nearName],f.baseline[farName],false)
 local originalFar=args(f.baseline[nearName],f.baseline[farName],true)
 local residentNearEnd=originalNear[2]
 local function visible(distance,n,d,farResidentEnd)
  return distance<=math.min(residentNearEnd,n[2])or
   distance>d[3]and distance<math.min(d[2],farResidentEnd)
 end
 return function()
  local currentNear=args(f.values[nearName],f.values[farName],false)
  local currentFar=args(f.values[nearName],f.values[farName],true)
  local farResidentEnd=currentFar[2] -- Independently injected expanded far-cell residency.
  for distance=0,math.max(originalFar[2],currentFar[2]),100 do
   if visible(distance,originalNear,originalFar,farResidentEnd)then
    assert(visible(distance,currentNear,currentFar,farResidentEnd),
     'visible tree lost at '..distance..'cm: fixed ordinary residency ends '..residentNearEnd..
     'cm, distant fade-in moved from '..originalFar[3]..' to '..currentFar[3]..'cm')
   end
  end
  close(currentFar[3],originalFar[3],'distant minimum start must retain baseline')
  close(currentFar[4],originalFar[4],'distant minimum end must retain baseline')
  assert(currentFar[2]+1>=originalFar[2],'outer cutoff must never contract under increased distance')
 end
end

local passed=0
local function test(name,fn)if mode=='all'or mode==name then fn();passed=passed+1;print('PASS '..name)end end

test('coverage',function()
 local cases=0
 for _,optional in ipairs({'absent','unsupported','supported'})do
  for _,baseline in ipairs({.35,.7,1,2.8,30,150})do
   -- Start the first increase at1.5x: on old production its minimum fade
   -- starts450m out while ordinary residency still ends400m. This makes
   -- the red fail for a lost visible tree, before the scalar assertion.
   for _,selection in ipairs({0,2,1,3,4,5,6})do
    local f=fixture({near=baseline,optional=optional~='absent'and optional or nil})
    local preserves=visibilityModel(f);f.settle(selection)
    -- Check the actual visible-set counterexample before the scalar assertion,
    -- so the identical test on old production fails for disappearing trees.
    preserves();close(f.values[nearName],baseline,'all slider stages must preserve custom near baseline')
    close(f.values[farName],optional=='unsupported'and 1 or scales[selection+1],'far cutoff needs its complete available foliage family')
    assert(f.count(nearName)==0,'unchanged handoff must not create a near scalar journal')
    if selection>0 then
     local status=f.M.status(f.s)
     assert(status.total==(optional~='absent'and 13 or 12))
     assert(status.trees.available and status.trees.clamped and status.trees.multiplier==1)
     assert(status.treeGridState==(optional~='absent'and 1 or 0))
    end
    assert(f.count('fg.CullDistanceScale.DistantTrees.Runtime')==0)
    assert(f.count('fg.CullDistanceScale.DistantFoliage')==0 and f.count('fg.CullDistanceScale.DistantFoliage.Runtime')==0)
    assert(f.count('foliage.ForceLOD')==0 and f.count('fg.DensityScale.DistantTrees')==0)
    f.M.restore(f.s,function()end);close(f.values[nearName],baseline);close(f.values[farName],1)
    cases=cases+1
   end
  end
 end
 assert(cases==126)
 print('PASS126 synthetic visible-set cases: all7 scales,6 custom near baselines,12/unsupported-provider13/supported13 receipts; unavailable normal provider retains native far appearance')
end)

test('partial-batch',function()
 local f=fixture({costFor=function(name)return name:find('wp.Runtime.LoadingRange',1,true)and .006 or 0 end})
 f.update(0);assert(f.count(farName)==0 and f.M.status(f.s).pending)
 local preserves=visibilityModel(f)
 for i=1,250 do f.update(i*.1);preserves();close(f.values[nearName],1)end
 close(f.values[farName],10);assert(f.M.status(f.s).grids==12)
 -- The injected6ms setter also exceeds the4ms restore budget. One restore
 -- must leave debt, which a fresh bounded owner then closes explicitly.
 f.M.restore(f.s,function()end);assert(f.M.hasRangeDebt())
 f.options.costFor=nil;assert(f.freshRestore());assert(not f.M.hasRangeDebt())
 close(f.values[farName],1);close(f.values[nearName],1)
 for _,name in ipairs(names)do assert(f.values['wp.Runtime.LoadingRange'..name]==-1)end
end)

test('memory-fallback',function()
 local f=fixture();f.update(0);f.update(1);f.update(1.1);assert(f.values[farName]>1)
 f.update(1.2,{memoryFallback=true});close(f.values[farName],1);close(f.values[nearName],1)
 for i=14,20,2 do f.update(i/10,{commit=1800});close(f.values[farName],1)end
 f.M.restore(f.s,function()end);close(f.values[nearName],1)
end)

test('exit-intent',function()
 local f=fixture();f.update(0);f.update(.2);f.update(.31);local admitted=f.values[farName];assert(admitted>1)
 f.s.exitRequestClock=.4
 for t=1,8 do f.update(t);close(f.values[farName],admitted);close(f.values[nearName],1)end
 f.M.restore(f.s,function()end);close(f.values[farName],1)
 for _,name in ipairs(names)do assert(f.values['wp.Runtime.LoadingRange'..name]==-1)end
end)

test('foreign-far',function()
 local f=fixture();f.update(0);f.update(.2);f.update(.31);f.values[farName]=1.8
 for t=1,8 do f.update(t);close(f.values[farName],1.8);close(f.values[nearName],1)end
 assert(f.M.status(f.s).distantTrees.foreign)
 f.M.restore(f.s,function()end);close(f.values[farName],1.8);close(f.values[nearName],1)
end)

test('cancel-far-write',function()
 local f=fixture({execute=function(name,s,M,_,retire)if name==farName then retire();M.detachRender(s)end end})
 f.update(0);f.update(.2);local _,why=f.update(.31)
 assert(why=='owner_retired'and f.M.hasRangeDebt()and f.later()==0)
 assert(f.freshRestore());assert(not f.M.hasRangeDebt());close(f.values[farName],1);close(f.values[nearName],1)
 for _,name in ipairs(names)do assert(f.values['wp.Runtime.LoadingRange'..name]==-1)end
end)

test('ambiguous-far-write',function()
 local f=fixture()
 f.options.execute=function(name)
  if name==farName then f.options.read=function(n)if n==farName then error('far readback unavailable')end end end
 end
 f.update(0);f.update(.2);f.update(.31);assert(f.M.status(f.s).distantTrees.pending);close(f.values[nearName],1)
 f.options.execute=nil;f.options.read=nil;f.update(.42)
 assert(f.M.status(f.s).distantTrees.available);close(f.values[farName],1.25)
 f.M.restore(f.s,function()end);close(f.values[farName],1);close(f.values[nearName],1)
end)

test('unsupported-near',function()
 local f=fixture({near=0});f.settle(6)
 assert(not f.M.status(f.s).trees.available and f.count(nearName)==0)
 close(f.values[farName],10);f.M.restore(f.s,function()end);close(f.values[nearName],0);close(f.values[farName],1)
end)

assert(passed>0,'unknown test group: '..mode)
print('PASS '..passed..' tree handoff regression groups; offline bindings and synthetic residency only')
