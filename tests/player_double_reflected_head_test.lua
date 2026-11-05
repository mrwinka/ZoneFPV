-- Reuse exact-reference geometry fixtures, run actual player_double and loader.
local function read(path)local f=assert(io.open(path,'rb'));local s=f:read('a');f:close();return s end
local collision=read('tests/player_double_body_collision_test.lua')
local prefix=collision:sub(1,assert(collision:find("\ntest('rendered real body wins",1,true))-1)
local reference=read('build/rc3-unarmored-body-1102/body-fix/unarmored_parts_test.lua')
local start=assert(reference:find('local body=[=[',1,true))+#'local body=[=['
local finish=assert(reference:find("\ntest('missing unarmored parts",start,true))-1
local fixtureSource=reference:sub(start,finish)
local body=[=[
local PACKAGE,ASSET=FACE:match('^(.*)%.([^%.]+)$')
local function cold(options)
 options=options or{}
 local s,game,source,full,face,hands,reveal,finish=fixtureBare()
 local find,load,makeName=StaticFindObject,LoadAsset,FName
 local calls={query=0,load=0,old=0};local helper,registry
 local function name(value)
  local base,digits=value:match('^(.*)_(%d+)$');local n=0
  if digits and(#digits==1 or digits:sub(1,1)~='0')then n=tonumber(digits)+1 else base=value end
  return{type=function()return'FName'end,GetNumber=function()return n end,ToString=function()return base..(n>0 and'_'..(n-1)or'')end}
 end
 local function fn(owner,key,call)
  return setmetatable({type=function()return'UFunction'end,IsValid=function()return true end,
   GetFullName=function()return'Function /Script/AssetRegistry.'..owner..':'..key end},{__call=function(_,...)return call(...)end})
 end
 local class={IsValid=function()return true end,GetFullName=function()return'Class /Script/AssetRegistry.AssetRegistryHelpers'end}
 registry={IsValid=function()return true end}
 helper={IsValid=function()return true end,GetClass=function()return class end}
 helper.GetAssetRegistry=fn('AssetRegistryHelpers','GetAssetRegistry',function(self)check(self==helper);return registry end)
 registry.GetAssetByObjectPath=fn('AssetRegistry','GetAssetByObjectPath',function(self,path,onDisk)
  calls.query=calls.query+1;check(self==registry and not onDisk and path:GetNumber()==20 and path:ToString()==FACE)
  if options.query then options.query(s,game,source,face,hands)end
  return{PackageName=name(PACKAGE),AssetName=name(ASSET)}
 end)
 helper.GetAsset=fn('AssetRegistryHelpers','GetAsset',function(self,data)
  calls.load=calls.load+1;check(self==helper and data.PackageName:GetNumber()==20 and data.PackageName:ToString()==PACKAGE)
  if options.error then error('cold head load failed')end
  if options.wrongClass then face.class=classes.Material end
  return face
 end)
 StaticFindObject=function(path,...)
  if path==FACE then return nil end
  if path:find('AssetRegistryHelpers',1,true)then return helper end
  return find(path,...)
 end
 LoadAsset=function(path)calls.old=calls.old+1;if path==FACE then return nil end;return load(path)end
 FName=function(value)if value==FACE then return name(value)end;return makeName(value)end
 return s,game,source,full,face,hands,reveal,function()finish();StaticFindObject=find;LoadAsset=load;FName=makeName end,calls
end
test('cold numbered Skif face uses reflected asset data while body and hands retain resident paths',function()
 local s,game,source,full,face,hands,reveal,finish,calls=cold()
 check(M.start(s,game,0));local g=s.playerDouble
 check(g.headParts==1 and g.handsParts==1,'cold numbered face must be added with visible hands preserved')
 check(calls.query==1 and calls.load==1 and calls.old==0,'only face opts into one reflected acquisition')
 check(g.headRoute:find('reflected AssetRegistry FNames',1,true))
 check(g.actor.components[2].asset==face and g.actor.components[3].asset==hands)
 reveal();check(not g.actor.hidden and not g.actor.components[2].tick)
 local actor=g.actor;finish();check(actor.destroyCalls==1 and not source.destroyed)
end)
test('cold face callback retirement prevents acquisition and preserves original player',function()
 local s,game,source,full,face,hands,reveal,finish,calls=cold({query=function(s)M.abandon(s)end})
 check(not M.start(s,game,0));check(calls.query==1 and calls.load==0 and calls.old==0)
 check(not source.destroyed);finish()
end)
test('cold face load failure or wrong class keeps full body and bare hands',function()
 for _,options in ipairs({{error=true},{wrongClass=true}})do
  local s,game,source,full,face,hands,reveal,finish,calls=cold(options)
  check(M.start(s,game,0));local g=s.playerDouble
  check(g.headParts==0 and g.handsParts==1 and g.actor.components[1].asset==full)
  check(calls.query==1 and calls.load==1 and calls.old==0,'uncertain face load never falls through old numeric soft path')
  reveal();check(not g.actor.hidden);finish()
 end
end)
check(passed==3);print('PASS '..passed..' cold numbered actual-body groups')
]=]
assert(load(prefix..'\n'..fixtureSource..'\n'..body,'@tests/player_double_reflected_head_test.lua'))()
