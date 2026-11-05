-- Actual player_double + collision modules. Native asset/shape wrappers only
-- are modeled; no game calls or screenshot-derived asset identity claim.
local sourcePath=arg[1]or'mod/Scripts/player_double.lua';local focus=arg[2]
local h=assert(io.open(sourcePath,'rb'));local bytes=h:read('*a');h:close()
local M=assert(load(bytes,'@mod/Scripts/player_double.lua'))()
h=assert(io.open('tests/player_double_test.lua','rb'));local template=h:read('*a');h:close()
template=assert(template:match('^(.-)local function test%(name,fn%)'))
template=template:gsub('local M=dofile%(modulePath%)','local M=SelectedModule',1)
local env=setmetatable({SelectedModule=M},{__index=_G,__newindex=_G})
local B=assert(load(template..'\nreturn {fixture=fixture,source=source,object=object,classes=classes,ufunction=ufunction,t=t}',
 '@tests/player_double_test.lua','t',env))()
local C=dofile('mod/Scripts/drone_collision.lua')
local classes=B.classes
classes.CapsuleComponent=B.object({name='CapsuleComponent',isClass=true,path='/Script/Engine.CapsuleComponent'})
classes.SkeletalMesh=B.object({name='SkeletalMesh',isClass=true,path='/Script/Engine.SkeletalMesh'})
local SHADOW='/Game/_STALKER2/SkeletalMeshes/player/sel/sel_07/SK_pla_sel_07_SHA.SK_pla_sel_07_SHA'
local FULL='/Game/_STALKER2/SkeletalMeshes/characters/sel/sel_07/SK_ful_sel_07.SK_ful_sel_07'
local passed=0
local function check(v,m)assert(v,m or'check failed')end
local function test(name,fn)
 if focus and not name:find(focus,1,true)then return end
 fn();passed=passed+1;print('PASS '..name)
end
local function fixture()
 local s,game,body,arms=B.fixture()
 local capsule=B.object({owner=s.pawn,world=s.world,class=classes.CapsuleComponent,transform=B.t(1200,2300,100),radius=34,half=90,profile='Pawn'})
 function capsule:GetUnscaledCapsuleRadius()return self.radius end
 function capsule:GetUnscaledCapsuleHalfHeight()return self.half end
 function capsule:GetCollisionProfileName()return self.profile end
 function capsule:K2_GetComponentToWorld()return self.transform end
 s.pawn.CapsuleComponent=capsule
 local begin=game.BeginDeferredActorSpawnFromClass
 function game:BeginDeferredActorSpawnFromClass(...)
  local a=begin(self,...)
  function a:SetActorEnableCollision(v)check(type(v)=='boolean');self.collision=v end
  local add=a.AddComponentByClass
  function a:AddComponentByClass(kind,manual,relative,deferred)
   if kind==classes.CapsuleComponent then
    check(manual==false and deferred==true)
    local c=B.object({owner=self,world=s.world,class=kind});self.components[#self.components+1]=c
    function c:SetMobility(v)check(v==2)end
    function c:SetCapsuleSize(r,hh,overlap)check(overlap==false);self.radius=r;self.half=hh end
    function c:SetCollisionProfileName(p,overlap)check(overlap==false);self.profile=p;self.responses={[3]=0,Player=p=='Player'and 0 or 2} end
    function c:GetCollisionProfileName()return self.profile end
    function c:SetCollisionEnabled(v)check(v==3);self.collision=v end
    function c:GetCollisionEnabled()return self.owner.collision and self.collision or 0 end
    function c:SetCollisionResponseToChannel(channel,value)check(self.registered and channel==3 and value==2,'only registered owned Visibility response changes');self.responses[channel]=value end
    function c:GetCollisionResponseToChannel(channel)return self.responses[channel]or 2 end
    function c:SetGenerateOverlapEvents(v)check(v==false)end
    function c:SetHiddenInGame(v,p)check(v==true and p==false)end
    function c:SetVisibility(v,p)check(v==false and p==false)end
    function c:K2_SetWorldTransform(t,sweep,out,teleport)check(sweep==false and teleport);self.transform=t end
    function c:SetComponentTickEnabled(v)check(v==false);self.tick=v end
    return c
   end
   local c=add(self,kind,manual,relative,deferred)
   function c:GetBoneName(i)return self.asset.names and self.asset.names[i+1]or'Bone'..i end
   function c:GetParentBone(name)return self.asset.parents and self.asset.parents[name]or(name=='Bone0'and'None'or'Bone0')end
   function c:GetMaterial(i)return self.materials[i+1]or(self.asset and self.asset.materials and self.asset.materials[i+1])end
   function c:GetNumMaterials()return self.asset and self.asset.materials and #self.asset.materials or #self.materials end
   return c
  end
  return a
 end
 local function reveal()
  game.time=.001;M.update(s,.3);game.time=.002;M.update(s,.5)
 end
 return s,game,body,arms,capsule,reveal
end
local function assetFixture(s,body,full)
 body.asset.path='SkeletalMesh '..SHADOW;body.materials={B.object({name='GrayShadowMaterial'})}
 local find=StaticFindObject;local loads=0
 StaticFindObject=function(path,...)
  if path==FULL then return full end
  return find(path,...)
 end
 LoadAsset=function(path)loads=loads+1;return nil end
 return function()StaticFindObject=find;LoadAsset=nil;return loads end
end
test('rendered real body wins over gray native shadow and keeps outfit colors',function()
 local s,game,gray=fixture()
 local real=B.source(s.pawn,classes.SkeletalMeshComponent,'RenderedThirdPerson')
 s.pawn.ShadowMesh=real;s.pawn.components={gray,s.pawn.Mesh,real}
 check(M.start(s,game,0));local g=s.playerDouble;local c=g.actor.components[1]
 check(c.asset==real.asset and c.materials[1]==real.materials[1]and g.parts==1,
  'forced gray native shadow must not replace actual rendered full body')
 check(g.bodySource=='rendered body');M.restore(s)
end)
test('only configured generic shadow gets full default materials and same bone pose',function()
 local s,game,body=fixture();local color=B.object({name='AuthoredColoredBodyMaterial'})
 local full=B.object({class=classes.SkeletalMesh,path='SkeletalMesh '..FULL,boneCount=2,materials={color}})
 local finish=assetFixture(s,body,full)
 check(M.start(s,game,0));local g=s.playerDouble;local c=g.actor.components[1]
 check(c.asset==full and c:GetMaterial(0)==color and c.materials[1]==nil,'full body must not inherit gray shadow overrides')
 check(c.bones.Bone1.Translation.Z==body.bones[2].Translation.Z and g.bodySource:find('configured full body',1,true))
 check(finish()==0,'resident authored body needs no blocking load');M.restore(s)
end)
test('real modular parts prevent generic outfit replacement and unknown shadows stay exact',function()
 for _,modular in ipairs({false,true})do
  local s,game,body=fixture();body.asset.path='SkeletalMesh '..(modular and SHADOW or'/Game/UnknownShadow.UnknownShadow')
  if modular then s.pawn.components[#s.pawn.components+1]=B.source(s.pawn,classes.SkeletalMeshComponent,'ActualCoat')end
  local find=StaticFindObject;local lookups=0
  StaticFindObject=function(path,...)if path==FULL then lookups=lookups+1 end;return find(path,...)end
  check(M.start(s,game,0));check(s.playerDouble.actor.components[1].asset==body.asset and lookups==0)
  StaticFindObject=find;M.restore(s)
 end
end)
test('current Object colon asset spelling accepts only the exact configured pair',function()
 local s,game,body=fixture();local full=B.object({class=classes.SkeletalMesh,
  path='Object '..FULL:gsub('%.([^%./]+)$',':%1'),boneCount=2,materials={B.object()}})
 local finish=assetFixture(s,body,full);body.asset.path='Object '..SHADOW:gsub('%.([^%./]+)$',':%1')
 check(M.start(s,game,0));check(s.playerDouble.actor.components[1].asset==full,'current colon path must not be rejected as a different asset')
 finish();M.restore(s)
end)
test('incompatible full bone names or parents retain captured body before pose writes',function()
 for _,fault in ipairs({'name','parent','duplicate'})do
  local s,game,body=fixture();local full=B.object({class=classes.SkeletalMesh,path='SkeletalMesh '..FULL,boneCount=2,materials={B.object()}})
  if fault=='name'then full.names={'Bone0','ForeignBone'}elseif fault=='duplicate'then full.names={'Bone0','Bone0'}else full.parents={Bone0='None',Bone1='ForeignParent'}end
  local finish=assetFixture(s,body,full);local logs={}
  check(M.start(s,game,0,function(x)logs[#logs+1]=x end));local c=s.playerDouble.actor.components[1]
  check(c.asset==body.asset and c.materials[1]==body.materials[1]and c.bones.Bone1~=nil)
  check(table.concat(logs,'\n'):find('bone names or parents differ',1,true));finish();M.restore(s)
 end
end)
test('owned capsule is frozen at entry and collision follows explicit policy',function()
 local s,game,body,arms,source,reveal=fixture()
 check(M.start(s,game,0,nil,true));local g=s.playerDouble;local a=g.actor
 check(g.collider,'collision ON must create an owned stationary capsule');local c=g.collider.object
 check(a.collision==false and c.radius==34 and c.half==90 and c.profile=='Pawn'and c.registered)
 source.transform.Translation.X=900000;source.radius=1;source.half=1
 reveal();check(a.collision==true and c.transform.Translation.X==1200 and c.radius==34)
 M.update(s,.51,false);check(a.collision==false,'noclip/collisionOFF disables double immediately')
 M.update(s,.52,true);check(a.collision==true,'collisionON reenables same owned entry shape')
 M.restore(s);check(a.destroyCalls==1 and not source.destroyed and source.radius==1)
end)
test('nearest sweep hits physical double but ignores hidden pawn and noclip double',function()
 local s,game,body,arms,capsule,reveal=fixture();s.camera=B.object({world=s.world})
 function capsule:IsValid()return true end
 function capsule:GetCollisionProfileName()return'Pawn'end
 check(M.start(s,game,0,nil,true));reveal();local g=s.playerDouble;local double=g.actor
 local native={}
 local function trace(self,pawn,a,b,r,profile,complex,ignore,debug,out)
  check(pawn==s.pawn and ignore[1]==s.pawn and ignore[2]==s.camera and ignore[3]==nil,'only actual player/camera are self ignored')
  local bodyHit=double.collision and profile=='Pawn'
  local x=bodyHit and g.collider.object.transform.Translation.X-g.collider.object.radius or 1350
  out.Time=(x-a.X)/(b.X-a.X);out.Location={X=x,Y=a.Y,Z=a.Z};out.Normal={X=-1,Y=0,Z=0}
  out.PenetrationDepth=0;out.bStartPenetrating=false;out.Actor=bodyHit and double or'wall'
  return true
 end
 native.SphereTraceSingle=trace;native.SphereTraceSingleByProfile=trace
 local a,b={X=1100,Y=2300,Z=100},{X=1400,Y=2300,Z=100}
 local yes,hit=C.trace(native,s,a,b,5);check(yes and hit.Actor==double and hit.Location.X==1166)
 M.update(s,.6,false);yes,hit=C.trace(native,s,a,b,5)
 check(yes and hit.Actor=='wall'and hit.Location.X==1350,'double is passable without suppressing other world hits')
 M.restore(s)
end)
test('invalid capsule is optional off and a transferred carrier is never enabled or destroyed',function()
 local s,game,body,arms,capsule,reveal=fixture();capsule.profile='None';local logs={}
 check(M.start(s,game,0,function(x)logs[#logs+1]=x end,true));local g=s.playerDouble;reveal()
 check(g.status=='active'and g.actor.collision==false and not g.collider and table.concat(logs,'\n'):find('physical capsule',1,true))
 M.update(s,.6,true);check(g.actor.collision==false);M.restore(s)
 s,game,body,arms,capsule,reveal=fixture();check(M.start(s,game,0,nil,true));reveal();local a=s.playerDouble.actor
 a.owner=B.object({world=s.world});M.update(s,1,false);check(not a.destroyCalls,'foreign carrier cannot receive owned cleanup')
end)
test('asset lookup retirement cannot spawn or write a stale player copy',function()
 local s,game,body=fixture();local full=B.object({class=classes.SkeletalMesh,path='SkeletalMesh '..FULL,boneCount=2,materials={B.object()}})
 body.asset.path='SkeletalMesh '..SHADOW
 local find=StaticFindObject
 StaticFindObject=function(path,...)
  if path==FULL then M.restore(s);return full end
  return find(path,...)
 end
 local ok=M.start(s,game,0);check(not ok and #game.spawned==0 and s.playerDouble==nil)
 StaticFindObject=find
end)
test('live sta04 shadow selects the exact authored SEVA full body',function()
 local s,game,body=fixture()
 local shadow='/Game/_STALKER2/SkeletalMeshes/player/sta/sta_04/SK_pla_sta_04_SHA.SK_pla_sta_04_SHA'
 local fullPath='/Game/_STALKER2/SkeletalMeshes/characters/sta/sta_04/SK_ful_sta_04.SK_ful_sta_04'
 body.asset.path='Object '..shadow:gsub('%.([^%./]+)$',':%1')
 local gray=body.materials[1];local color=B.object({name='SEVAAuthoredBodyColor'})
 local full=B.object({class=classes.SkeletalMesh,path='Object '..fullPath:gsub('%.([^%./]+)$',':%1'),boneCount=2,materials={color}})
 local find=StaticFindObject;local lookups=0;local logs={}
 StaticFindObject=function(path,...)
  if path==fullPath then lookups=lookups+1;return full end
  return find(path,...)
 end
 check(M.start(s,game,0,function(line)logs[#logs+1]=line end));local g=s.playerDouble;local c=g.actor.components[1]
 check(c.asset==full and c:GetMaterial(0)==color and c.materials[1]==nil,
  'actual sta04 shadow must select exact fullsta04 and retain its authored materials instead of gray shadow overrides')
 check(lookups==1 and body.materials[1]==gray and body.asset.path:find('SK_pla_sta_04_SHA',1,true))
 check(table.concat(logs,'\n'):find(shadow:gsub('%.([^%./]+)$',':%1'),1,true)
  and table.concat(logs,'\n'):find('exact authored shadow/full pair',1,true),'observed source and exact route must be logged')
 check(c.bones.Bone1.Translation.Z==body.bones[2].Translation.Z,'exact bone pose path is retained')
 M.restore(s);StaticFindObject=find
end)
test('unmapped shadow identity is explicit and does not select an arbitrary body',function()
 local s,game,body=fixture();body.asset.path='SkeletalMesh /Game/Unknown/Proxy.Proxy';local logs={}
 check(M.start(s,game,0,function(line)logs[#logs+1]=line end));local c=s.playerDouble.actor.components[1]
 check(c.asset==body.asset and table.concat(logs,'\n'):find('/Game/Unknown/Proxy.Proxy',1,true)
  and table.concat(logs,'\n'):find('unmapped shadow source',1,true),'unmatched full-body route must expose exact source identity')
 M.restore(s)
end)
test('owned Visibility blocks the real query while inherited Player ignores remain',function()
 local s,game,body,arms,source,reveal=fixture();source.profile='Player';source.responses={[3]=0,Player=0}
 s.camera=B.object({world=s.world});local sourceProfile=source.profile
 local begin=game.BeginDeferredActorSpawnFromClass
 function game:BeginDeferredActorSpawnFromClass(...)
  local a=begin(self,...);local finish=a.FinishAddComponent
  function a:FinishAddComponent(c,...)
   finish(self,c,...)
   if c.class==classes.CapsuleComponent then c.collision=1;c.responses[3]=0 end
  end
  return a
 end
 check(M.start(s,game,0,nil,true));local g=s.playerDouble;local c=g.collider.object;local double=g.actor
 check(c.profile=='Player'and c.responses.Player==0 and source.profile==sourceProfile and source.responses[3]==0 and source.responses.Player==0)
 reveal();check(double.collision==true)
 local system={}
 function system:SphereTraceSingle(context,a,b,r,traceType,complex,ignore,debug,out)
  check(traceType==0 and ignore[1]==s.pawn and ignore[2]==s.camera)
  if double.collision and c:GetCollisionResponseToChannel(3)==2 then
   out.Time=.2;out.Location={X=1166,Y=2300,Z=100};out.Normal={X=-1,Y=0,Z=0};out.PenetrationDepth=0;out.bStartPenetrating=false;out.Actor=double;return true
  end
  return false
 end
 function system:SphereTraceSingleByProfile(context,a,b,r,profile,complex,ignore,debug,out)
  check(profile=='Player'and c.responses.Player==0) -- The actual authored Player/Player self-ignore.
  out.Time=.8;out.Location={X=1340,Y=2300,Z=100};out.Normal={X=-1,Y=0,Z=0};out.PenetrationDepth=0;out.bStartPenetrating=false;out.Actor='wall';return true
 end
 local a,b={X=1100,Y=2300,Z=100},{X=1400,Y=2300,Z=100}
 local yes,hit=C.trace(system,s,a,b,5)
 check(yes and hit.Actor==double,'owned VisibilityBlock must make the actual collision module choose the body before the wall despite Player-profile Ignore')
 check(c:GetCollisionEnabled()==3,'registered owned capsule keeps QueryAndPhysics after construction resets')
 M.update(s,.6,false);yes,hit=C.trace(system,s,a,b,5)
 check(yes and hit.Actor=='wall'and not double.collision,'raw noclip policy removes only the body and preserves the world wall')
 M.update(s,.7,true);yes,hit=C.trace(system,s,a,b,5);check(hit.Actor==double and source.responses[3]==0)
 M.restore(s)
end)
check(passed>0);print('RESULT player double source/collider '..passed..' groups passed')
