local path=arg[1]or'mod/Scripts/world_distance.lua'
local mode=arg[2]or'all'
local gridNames={'Terrain','Architecture','Props','TreesEnv','BakedFoliageGrid','HLOD_Terrain','HLOD_Architecture','HLOD_Architecture_HQ','HLOD_Props','HLOD_TreesEnv','MainGrid','HLOD_MainGrid'}
local nearName='fg.CullDistanceScale.Trees';local farName='fg.CullDistanceScale.DistantTrees'
local function eq(a,b,msg)assert(type(a)=='number'and math.abs(a-b)<.00001,(msg or'mismatch')..': '..tostring(a)..' / '..tostring(b))end
local function fixture(options)
 options=options or{}
 local f={generation=0,events={},stages={},components={},complete=false,now=0,later=0,values={['r.ViewDistanceScale']=1,[nearName]=options.near or 1,[farName]=1,
  ['fg.CullDistanceScale']=1,['fg.CullDistanceScale.Runtime']=1,['fg.CullDistanceScale.DistantTrees.Runtime']=1,
  ['fg.CullDistanceScale.DistantFoliage']=1,['fg.CullDistanceScale.DistantFoliage.Runtime']=1,['fg.DensityScale.DistantTrees']=1}}
 local M=dofile(path);f.M=M;M.clock=function()return 0 end
 local rawWorld={kind='world',id=100,fullName='World /Game/TestWorld'}
 local rawCamera={kind='camera',id=200,fullName='CameraActor /Game/TestWorld.ZoneFPVCamera'}
 f.cameraRecord=rawCamera
 local rawClass={kind='class',id=300,fullName='Class /Script/Engine.WorldPartitionStreamingSourceComponent'}
 local wrap
 local function touched(g,label)
  if g~=f.generation then f.later=f.later+1;error('retired binding '..label)end
  f.events[#f.events+1]=label
 end
 local function after(label)
  if f.hook then f.hook(label)end
  if f.cancel==label then f.cancel=nil;M.detachRender(f.s);f.generation=f.generation+1 end
 end
 local methods={}
 function methods.IsValid(o)return not o.dead end
 function methods.HasAnyFlags(o,flags)return((o.flags or 0)&flags)~=0 end
 function methods.GetAddress(o)return o.id end
 function methods.GetFullName(o)return o.fullName end
 function methods.IsAnyClass(o)return o.kind=='class'end
 function methods.GetWorld()return rawWorld end
 function methods.GetOwner()return rawCamera end
 function methods.AddComponentByClass(_,class,manual,transform,deferred)
  assert(deferred==true and manual==false)
  local c={kind='component',id=400+#f.components,fullName='WorldPartitionStreamingSourceComponent /Game/TestWorld.ZoneFPVCamera.TreeArea'..#f.components,
   enabled=true,registered=false,TargetBehavior=0,TargetState=1,TargetGrids={array=true},Shapes={array=true}}
  f.components[#f.components+1]=c;f.component=c;return c
 end
 function methods.DisableStreamingSource(o)o.enabled=false end
 function methods.EnableStreamingSource(o)o.enabled=true end
 function methods.IsStreamingSourceEnabled(o)return o.enabled end
 function methods.FinishAddComponent(_,component)
  -- The test wrapper exposes its raw record only to this own fixture.
  component.__raw.registered=true
 end
 function methods.IsStreamingCompleted(o)
  assert(o.registered and o.enabled,'unregistered provider cannot certify cells')
  if options.completeByComponent then return options.completeByComponent(o,f)end
  return f.complete
 end
 function methods.K2_DestroyComponent(o)o.enabled=false;o.registered=false;o.dead=true end
 function methods.GetArrayNum(o)return #o end
 function methods.ToString(o)return o.name end
 local function record(value,key)
  if key=='TargetGrids'or key=='Shapes'then
   local out={array=true};for i,v in ipairs(value)do
    if key=='Shapes'then local s={kind='shape'};for k,x in pairs(v)do s[k]=type(x)=='table'and setmetatable(x,{})or x end;out[i]=s
    else out[i]=v.__raw or v end
   end
   return out
  end
  return type(value)=='table'and(value.__raw or value)or value
 end
 wrap=function(raw,g)
  if type(raw)~='table'then return raw end
  local kind=raw.kind or(raw.array and'array'or'struct')
  return setmetatable({__raw=raw},{__index=function(_,key)
   touched(g,'get:'..kind..':'..tostring(key))
   if methods[key]then return function(_, ...)
    local label='call:'..kind..':'..key;touched(g,label)
    local result=methods[key](raw,...);after(label);return wrap(result,g)
   end end
   return wrap(raw[key],g)
  end,__newindex=function(_,key,value)
   local label='set:'..kind..':'..tostring(key);touched(g,label);raw[key]=record(value,key);after(label)
  end})
 end
 local makeName=function(name)return wrap({kind='name',name=name},f.generation)end
 if options.userdataFactory then
  local handle=assert(io.tmpfile());local original=debug.getmetatable(handle)
  debug.setmetatable(handle,{__call=function(_,name)return makeName(name)end});FName=handle
  f.closeFactory=function()debug.setmetatable(handle,original);handle:close()end
 else FName=makeName end
 StaticFindObject=function(name)assert(name=='/Script/Engine.WorldPartitionStreamingSourceComponent');return wrap(rawClass,f.generation)end
 local grids={array=true}
 for i,name in ipairs(gridNames)do
  grids[i]={GridName={kind='name',name=name},LoadingRange=options.ranges and options.ranges[name]or i*1000}
  f.values['wp.Runtime.LoadingRange'..name]=-1
 end
 grids[#grids+1]={GridName={kind='name',name='BakedFoliageGridNonDistantTrees'},LoadingRange=40000}
 f.values['wp.Runtime.LoadingRangeBakedFoliageGridNonDistantTrees']=0
 local hash={kind='hash',id=500,StreamingGrids=grids}
 FindAllOf=function(name)
  if name=='WorldPartitionRuntimeSpatialHash'then return{wrap(hash,f.generation)}end
  assert(name=='WorldPartitionStreamingSourceComponent');local out={}
  for _,c in ipairs(f.components)do if not c.dead then out[#out+1]=wrap(c,f.generation)end end;return out
 end
 f.s={world=wrap(rawWorld,0),camera=wrap(rawCamera,0),pc={}}
 local function system(g)
  return{GetConsoleVariableFloatValue=function(_,name)
   touched(g,'cvar-read:'..name);if f.failNear and name==nearName then error('injected near readback unavailable')end
   return f.values[name]or 0
  end,ExecuteConsoleCommand=function(_,_,command)
   local name,value=command:match('^(%S+) (%S+)$');touched(g,'cvar-write:'..name..'='..value)
   assert(name~='wp.Runtime.LoadingRangeBakedFoliageGridNonDistantTrees','unsupported named tree CVar must never be written')
   f.values[name]=assert(tonumber(value))
   if name==nearName and f.values[name]>1 then f.stages[#f.stages+1]={at=f.now,factor=f.values[name]}end
   after('cvar-write:'..name..'='..value)
  end}
 end
 f.sys=system(0)
 function f.update(now,changes,selection)
  f.now=now;local sample={known=true,seq=math.floor(now*1000)+1,observed=now,ram=4000,commit=7000,projectedCommit=7000,used=500000,projectedObjects=500000,maximum=786432,reusable=0,reusableKnown=true,capacityState=1}
  for k,v in pairs(changes or{})do sample[k]=v end
  return M.update(f.s,f.sys,selection or 6,function()end,now,false,sample,false)
 end
 function f.run(first,last)for i=first,last do f.update(i/10)end end
 function f.dense()f.complete=true;f.run(0,350);assert(f.component and f.component.enabled and f.component.registered,'ordinary-tree400m grid needs its own active provider');eq(f.component.Shapes[1].Radius,400000);eq(f.values[nearName],20/3)end
 function f.fresh()return M.restoreRangesFresh(system(f.generation),{},function()end,function()return true end)end
 function f.visible(distance)
  -- Ordinary authored trees at these positions have NO distant impostor.
  -- Cell availability is independently controlled by completion, not ACK.
  local c=f.component
  return c and c.registered and c.enabled and f.complete and distance<=c.Shapes[1].Radius and distance<=40000*f.values[nearName]
 end
 function f.seedLegacy()
  -- Construct the old owned lease in the fixture, not through new production.
  local class=StaticFindObject('/Script/Engine.WorldPartitionStreamingSourceComponent')
  local c=f.s.camera:AddComponentByClass(class,false,{},true)
  c.TargetGrids={FName('BakedFoliageGridNonDistantTrees')}
  c.Shapes={{bUseGridLoadingRange=false,LoadingRangeScale=1,Radius=400000,bIsSector=false,SectorAngle=360,
   Location={X=0,Y=0,Z=0},Rotation={Pitch=0,Yaw=0,Roll=0}}}
  f.s.camera:FinishAddComponent(c,false,{});c:EnableStreamingSource()
  local g={original={[nearName]=1,[farName]=1},last={[nearName]=10,[farName]=10},attempted={},foreign={},applied={},errors={},
   names=gridNames,selection=6,system=f.sys,ranges={},baseline={},primaryGridChecked=true,treeGridChecked=true,
   treeGridState=1,treeAreaPriorGridState=2,treeAreaCounted=true}
  f.values[nearName]=10;f.values[farName]=10
  for i,name in ipairs(gridNames)do
   local key='wp.Runtime.LoadingRange'..name;g.original[key]=-1;g.last[key]=i*10000
   g.baseline[key]=i*1000;g.ranges[name:lower()]=i*1000;g.applied[key]=6;f.values[key]=i*10000
  end
  g.ranges.bakedfoliagegridnondistanttrees=40000
  g.treeArea={object=c,ownerID=200,worldID=100,componentID=f.component.id,fullName=f.component.fullName,
   phase='loading',stage=6,radius=400000,complete=true,changedAt=0,changedSeq=1}
  f.s.worldDistance=g;f.events={}
 end
 return f
end
if rawget(_G,'ZONEFPV_TREE_AREA_FIXTURE_ONLY')then return fixture end
local count=0
local function test(name,fn)if mode=='all'or mode==name then fn();count=count+1;print('PASS '..name)end end
test('completed-normal-forest-and-capped-handoff',function()
 local f=fixture({near=2.8});f.complete=true;f.run(0,250)
 assert(#f.components==1 and f.component.enabled,'normal cooked forest requires its one targeted provider')
 eq(f.component.Shapes[1].Radius,400000);eq(f.values[nearName],20/3);eq(f.values[farName],10)
 assert(f.M.status(f.s).total==13 and f.M.status(f.s).grids==13)
 f.M.restore(f.s,function()end);eq(f.values[nearName],2.8);eq(f.values[farName],1)
end)
test('seeded-legacy-ordered-retirement',function()
 for _,normalRestore in ipairs({false,true})do
  local f=fixture();f.seedLegacy();f.failNear=true
  if normalRestore then f.M.restore(f.s,function()end)else f.update(26,nil,0)end
  eq(f.values[nearName],10);assert(f.component.enabled and f.component.registered)
  for i,name in ipairs(gridNames)do eq(f.values['wp.Runtime.LoadingRange'..name],i*10000)end
  f.failNear=false;f.events={}
  if normalRestore then assert(f.fresh())else f.update(26.2,nil,0)end
  eq(f.values[nearName],1);assert(not f.component.enabled)
  local nearAt,disableAt
  for i,event in ipairs(f.events)do
   if event=='cvar-write:'..nearName..'=1'then nearAt=i end
   if event=='call:component:DisableStreamingSource'then disableAt=i end
  end
  assert(nearAt and disableAt and nearAt<disableAt,'legacy minimum must restore before its provider unloads')
  for _,name in ipairs(gridNames)do assert(f.values['wp.Runtime.LoadingRange'..name]==-1)end
 end
end)
test('seeded-legacy-cancel-and-fresh-debt',function()
 local f=fixture();f.seedLegacy();f.cancel='call:component:DisableStreamingSource'
 local _,why=f.update(26,nil,0)
 assert(why=='owner_retired'and f.generation==1 and f.later==0,'retired binding must stop at the callback boundary')
 assert(f.M.hasRangeDebt()and f.fresh()and not f.M.hasRangeDebt())
 assert(not f.component.enabled and f.component.dead and f.later==0)
end)
test('seeded-legacy-foreign-and-retiring-owner',function()
 local f=fixture();f.seedLegacy();f.component.fullName='WorldPartitionStreamingSourceComponent /Game/ForeignCamera.Other'
 f.update(26,nil,0);eq(f.values[nearName],1);assert(f.component.enabled)
 assert(f.fresh()and f.component.enabled,'reused identity cannot authorize changing foreign component')
 for _,event in ipairs(f.events)do assert(event~='call:component:DisableStreamingSource'and event~='call:component:K2_DestroyComponent')end
 f=fixture();f.seedLegacy();f.cameraRecord.flags=0x18030;f.update(26,nil,0)
 for _,event in ipairs(f.events)do assert(event~='call:camera:GetAddress'and event~='call:camera:GetFullName','retiring camera dereferenced beyond flags')end
 f.cameraRecord.flags=0;assert(f.fresh());assert(not f.component.enabled)
end)
assert(count>0,'unknown test group')
print('PASS '..count..' normal-forest/seeded legacy cleanup groups; actual cooked density and performance remain unmeasured')
