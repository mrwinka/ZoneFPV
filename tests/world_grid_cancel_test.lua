local path=arg[1]or'mod/Scripts/world_distance.lua'
local cases={'world.IsValid','world.GetAddress','session.GetAddress','hash.StreamingGrids',
 'grid.GridName','name.ToString','grid.LoadingRange','world.GetAddress.lookup','ref.type','ref.get'}
local passed=0
for _,target in ipairs(cases)do
 local M=dofile(path);local session={pc={}};local retired,later=false,0;local calls={};local handles={}
 local function touch(label)
  if retired then later=later+1;error('old binding after cancellation: '..label)end
  calls[#calls+1]=label
  if label==target then retired=true;M.detachRender(session)end
 end
 local function object(prefix,fields)
  return setmetatable({},{__index=function(_,key)
   touch(prefix..'.'..tostring(key)..'.lookup')
   local value=fields[key]
   if type(value)=='function'then return function(self,...)touch(prefix..'.'..key);return value(self,...)end end
   touch(prefix..'.'..tostring(key));return value
  end})
 end
 local world=object('world',{IsValid=function()return true end,GetAddress=function()return 1 end})
 session.world=object('session',{GetAddress=function()return 1 end})
 local name=object('name',{ToString=function()return'Terrain'end})
 local grid=object('grid',{GridName=name,LoadingRange=1000})
 local cell=grid
 if target=='ref.type'or target=='ref.get'then
  local file=assert(io.tmpfile());local old=debug.getmetatable(file);handles[#handles+1]={file,old}
  debug.setmetatable(file,{__index={type=function()touch('ref.type');return'RemoteUnrealParam'end,
   get=function()touch('ref.get');return grid end}})
  cell=file
 end
 local grids=object('grids',{[1]=cell,GetArrayNum=function()return 1 end})
 local hash=object('hash',{IsValid=function()return true end,GetWorld=function()return world end,StreamingGrids=grids})
 FindAllOf=function()return{hash}end
 local values={['r.ViewDistanceScale']=1,['wp.Runtime.LoadingRangeTerrain']=-1};local writes=0
 local sys={GetConsoleVariableFloatValue=function(_,key)
  if retired then later=later+1;error('old CVar read after cancellation')end
  return values[key]or -1
 end,ExecuteConsoleCommand=function(_,pc,cmd)
  if retired then later=later+1;error('old CVar write after cancellation')end
  local name,value=cmd:match('^(%S+) (%S+)$');values[name]=tonumber(value)
  if name:find('wp.Runtime.',1,true)then writes=writes+1 end
 end}
 local sample={known=true,seq=1,observed=0,ram=2048,commit=4096,projectedCommit=4096,used=586944,maximum=720896}
 local _,reason=M.update(session,sys,6,function()end,0,true,sample,false)
 for _,h in ipairs(handles)do debug.setmetatable(h[1],h[2]);h[1]:close()end
 assert(retired and reason=='owner_retired'and later==0 and writes==0,
  target..' must stop after the entered binding: retired='..tostring(retired)..' reason='..tostring(reason)..' later='..later..' writes='..writes)
 passed=passed+1;print('PASS discovery cancellation at '..target..': zero later old bindings/CVar calls')
end
print('PASS '..passed..' grid-discovery cancellation contracts; injected bindings only')
