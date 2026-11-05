local resources=dofile('mod/Scripts/resource_guard.lua')
local distance=dofile('mod/Scripts/world_distance.lua')
local names={'Terrain','Architecture','Props','TreesEnv','BakedFoliageGrid','HLOD_Terrain','HLOD_Architecture','HLOD_Architecture_HQ','HLOD_Props','HLOD_TreesEnv'}
local values,writes={},{}
local world={IsValid=function()return true end,GetAddress=function()return 77 end}
local grids={GetArrayNum=function()return #names end}
for i,name in ipairs(names)do
 values['wp.Runtime.LoadingRange'..name]=-1
 grids[i]={GridName={ToString=function()return name end},LoadingRange=10000+i*100}
end
FindAllOf=function(name)
 assert(name=='WorldPartitionRuntimeSpatialHash')
 return {{IsValid=function()return true end,GetWorld=function()return world end,StreamingGrids=grids}}
end
local system={GetConsoleVariableFloatValue=function(_,name)return values[name]end,
 ExecuteConsoleCommand=function(_,_,command)
  local name,value=command:match('^(%S+) (%S+)$');assert(values[name])
  values[name]=assert(tonumber(value));writes[#writes+1]={name=name,value=values[name]}
 end}
local session={world=world,pc={}}
distance.update(session,system,3,function()end)
assert(#writes==10 and distance.status(session).multiplier==2,'fixture owns all ten previously increased grids')
local rawOpen=io.open
local packet,seq='',0
io.open=function()return {read=function()return packet end,close=function()end}end
local guard=resources.new('fixture/',function()end,function(_,symbol)
 if symbol=='zonefpv_resources_poll'then return function()end end
end)
for i=0,8 do
 seq=seq+1;packet=string.format('ZFPVR11 %d 4096 %d 1 444320 720896',seq,5000-i*250)
 guard:update(i*.5,true)
end
io.open=rawOpen
assert(guard.sample.commit==3000 and guard.level==0,'no invented critical FPV memory level')
assert(guard.sample.memoryFallback,'sustained depletion must roll back optional ranges before actual reserve falls below2304MiB')
local originalCount=#writes
distance.update(session,system,6,function()end,4,false,guard.sample)
assert(#writes-originalCount==10,'existing owned range increases must all restore in the same ordinary bounded reduction pass')
for _,name in ipairs(names)do assert(values['wp.Runtime.LoadingRange'..name]==-1,'exact original sentinel restored')end
local state=distance.status(session)
assert(state.selected==6 and state.multiplier==1 and state.limited,'selected10x is retained while effective native range is1x')
assert(session.worldDistance and next(session.worldDistance.original)==nil,'restored grids release ownership')
print('PASS sustained fresh commit drain at3000MiB restores all ten owned ranges, keeps saved10x selection and FPV level0')
