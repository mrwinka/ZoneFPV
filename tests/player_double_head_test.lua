-- Actual module with the existing owned-component/capsule fixture. No engine calls.
local f=assert(io.open('tests/player_double_body_collision_test.lua','rb'));local source=f:read('a');f:close()
local at=assert(source:find("\ntest('rendered real body wins",1,true))
local prefix=source:sub(1,at-1)
local body=[=[
local STA_SHADOW='/Game/_STALKER2/SkeletalMeshes/player/sta/sta_04/SK_pla_sta_04_SHA.SK_pla_sta_04_SHA'
local STA_FULL='/Game/_STALKER2/SkeletalMeshes/characters/sta/sta_04/SK_ful_sta_04.SK_ful_sta_04'
local STA_HEAD='/Game/_STALKER2/SkeletalMeshes/characters/sta/sta_04/SK_hea_sta_04_a.SK_hea_sta_04_a'
local function headFixture(options)
 options=options or{}
 local s,game,body,arms,capsule,reveal=fixture()
 body.asset.path='Object '..STA_SHADOW:gsub('%.([^%./]+)$',':%1')
 local fullColor,headColor=B.object({name='SEVABodyColor'}),B.object({name='SEVAHelmetColor'})
 local full=B.object({class=classes.SkeletalMesh,path='SkeletalMesh '..STA_FULL,boneCount=2,materials={fullColor}})
 local head=B.object({class=classes.SkeletalMesh,path='SkeletalMesh '..STA_HEAD,boneCount=options.count or 2,materials={headColor},names=options.names,parents=options.parents})
 if options.wrongClass then head.class=classes.Material end
 if options.wrongPath then head.path='SkeletalMesh /Game/Unrelated/Head.Head'end
 local find,load=StaticFindObject,LoadAsset;local lookups=0
 StaticFindObject=function(path,...)
  if path==STA_FULL then return full end
  if path==STA_HEAD then
   lookups=lookups+1
   if options.lookup then options.lookup(s,game)end
   if not options.missing then return head end
  end
  return find(path,...)
 end
 LoadAsset=function()return nil end
 if options.component or options.registration then
  local begin=game.BeginDeferredActorSpawnFromClass
  function game:BeginDeferredActorSpawnFromClass(...)
   local a=begin(self,...);local add=a.AddComponentByClass
   function a:AddComponentByClass(...)
    local c=add(self,...)
    if #self.components==2 and options.component then options.component(c,s,game,head)end
    return c
   end
   if options.registration then
    local finish=a.FinishAddComponent
    function a:FinishAddComponent(c,...)
     finish(self,c,...)
     if c.asset==head then options.registration(c,s,game)end
    end
   end
   return a
  end
 end
 local function finish()M.restore(s);StaticFindObject=find;LoadAsset=load end
 return s,game,body,full,head,headColor,reveal,finish,function()return lookups end
end
test('exact authored sta04 helmet preserves materials and captured pose through freeze',function()
 local s,game,source,full,head,color,reveal,finish=headFixture();local logs={}
 check(M.start(s,game,0,function(line)logs[#logs+1]=line end,true));local g=s.playerDouble
 local body,helmet=g.actor.components[1],g.actor.components[2]
 check(g.headParts==1 and helmet and helmet.asset==head,'exact sta04 body must gain its authored helmet')
 check(body.asset==full and helmet:GetMaterial(0)==color and helmet.materialWrites==nil,'helmet keeps its own asset materials')
 check(helmet.transform.Translation.Z==source.transform.Translation.Z and helmet.bones.Bone1.Translation.Z==source.bones[2].Translation.Z)
 check(g.parts==1 and g.headBones==2 and #g.components==3 and helmet.collision==0,'actual source parts stay distinct from authored additions and capsule')
 check(helmet.tick and helmet.visible and not g.actor.collision)
 reveal();check(not helmet.tick and not body.tick and not g.actor.hidden and g.actor.collision,'helmet shares the existing two-world-tick reveal/freeze')
 check(table.concat(logs,'\n'):find(STA_HEAD,1,true)and g.headRoute:find('captured body pose',1,true))
 finish();check(not source.destroyed)
end)
test('authored helmet accepts only a proven body-bone subset',function()
 local s,game,source,full,head,color,reveal,finish=headFixture({count=1})
 check(M.start(s,game,0));local g=s.playerDouble;local helmet=g.actor.components[2]
 check(g.headParts==1 and g.headBones==1 and helmet.bones.Bone0 and not helmet.bones.Bone1)
 finish()
end)
test('missing or wrong authored asset retains colored body without another face',function()
 for _,options in ipairs({{missing=true},{wrongClass=true},{wrongPath=true}})do
  local s,game,source,full,head,color,reveal,finish=headFixture(options)
  check(M.start(s,game,0));local g=s.playerDouble
  check(g.headParts==0 and g.actor.components[1].asset==full and #g.components==1 and g.headRoute=='authored helmet unavailable')
  reveal();check(g.status=='active'and not g.actor.hidden);finish()
 end
end)
test('incompatible authored helmet is hidden before pose writes while body survives',function()
 for _,options in ipairs({{count=3},{names={'OtherRoot','Bone1'}},{parents={Bone0='None',Bone1='OtherRoot'}}})do
  local s,game,source,full,head,color,reveal,finish=headFixture(options)
  check(M.start(s,game,0));local g=s.playerDouble;local helmet=g.actor.components[2]
  check(g.headParts==0 and g.actor.components[1].asset==full and helmet.visible==false and next(helmet.bones)==nil and not helmet.tick)
  reveal();check(g.status=='active'and not g.actor.hidden and not helmet.visible);finish()
 end
end)
test('captured real rendered head suppresses authored head lookup',function()
 local s,game,source,full,head,color,reveal,finish,lookups=headFixture()
 source.bVisible,source.bHiddenInGame,source.bRenderInMainPass=true,false,true;source.asset=full
 local actual=B.source(s.pawn,classes.SkeletalMeshComponent,'ActualPlayerHead');actual.asset=head
 s.pawn.components[#s.pawn.components+1]=actual
 check(M.start(s,game,0));local g=s.playerDouble
 check(g.parts==2 and g.headParts==0 and lookups()==0 and g.actor.components[2].asset==head,'actual owned head is retained without duplicate authored addition')
 finish()
end)
test('registration cannot replace qualified head asset before pose writes',function()
 local s,game,source,full,head,color,reveal,finish=headFixture({registration=function(c)
  c.SkinnedAsset=B.object({class=classes.SkeletalMesh,boneCount=2});c.asset=c.SkinnedAsset
 end})
 check(M.start(s,game,0));local g=s.playerDouble;local helmet=g.actor.components[2]
 check(g.headParts==0 and next(helmet.bones)==nil and not helmet.visible and g.actor.components[1].asset==full)
 reveal();check(g.status=='active'and not g.actor.hidden);finish()
end)
test('head lookup retirement cannot construct a stale head',function()
 local s,game,source,full,head,color,reveal,finish=headFixture({lookup=function(session)session.world=B.object({class=classes.World})end})
 check(not M.start(s,game,0));local a=game.spawned[1]
 check(a and #a.components==1 and a.destroyCalls==1,'source retirement during head lookup must stop before head construction')
 finish()
end)
test('head ownership transfer at assignment prevents later pose or visibility writes',function()
 local foreign
 local s,game,source,full,head,color,reveal,finish=headFixture({component=function(c,session,game,asset)
  local setter=c.SetSkinnedAssetAndUpdate
  c.SetSkinnedAssetAndUpdate=B.ufunction(c,'SetSkinnedAssetAndUpdate',function(target,value,reinit)
   setter(target,value,reinit);foreign=B.object({world=session.world});target.owner=foreign
   target.SetBoneTransformByName=function()error('foreign head pose write')end
   target.SetVisibility=function()error('foreign head visibility write')end
  end)
 end})
 check(M.start(s,game,0));local g=s.playerDouble;local helmet=g.actor.components[2]
 check(g.headParts==0 and #g.components==1 and helmet.owner==foreign and next(helmet.bones)==nil and helmet.visible==false)
 reveal();check(g.status=='active'and not g.actor.hidden,'failed transferred optional part cannot retire the qualified body')
 finish()
end)
check(passed>0);print('RESULT player double authored head '..passed..' groups passed')
]=]
assert(load(prefix..'\n'..body,'@tests/player_double_head_test.lua'))()
