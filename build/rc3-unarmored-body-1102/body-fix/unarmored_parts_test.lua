-- Actual module, exact extracted native reference arrays and owned native-shaped
-- components. This verifies geometry/ownership; it is not a live rendering test.
local f=assert(io.open('tests/player_double_body_collision_test.lua','rb'));local source=f:read('a');f:close()
local at=assert(source:find("\ntest('rendered real body wins",1,true))
local prefix=source:sub(1,at-1)
local body=[=[
local DATA=dofile('build/rc3-unarmored-body-1102/body-fix/actual_reference_fixture.lua')
local FACE='/Game/_STALKER2/SkeletalMeshes/characters/_fac/fac_30_19/SK_fac_30_19.SK_fac_30_19'
local HANDS='/Game/_STALKER2/SkeletalMeshes/characters/_han/SK_han_01_b.SK_han_01_b'
local ARMS='/Game/_STALKER2/SkeletalMeshes/player/skif/skif_01/SK_pla_skif_01.SK_pla_skif_01'
local function copy(v)if type(v)~='table'then return v end;local r={};for k,x in pairs(v)do r[k]=copy(x)end;return r end
local function multiply(a,b)return {X=a.W*b.X+a.X*b.W+a.Y*b.Z-a.Z*b.Y,Y=a.W*b.Y-a.X*b.Z+a.Y*b.W+a.Z*b.X,Z=a.W*b.Z+a.X*b.Y-a.Y*b.X+a.Z*b.W,W=a.W*b.W-a.X*b.X-a.Y*b.Y-a.Z*b.Z}end
local function rotate(q,v)local x=multiply(multiply(q,{X=v.X,Y=v.Y,Z=v.Z,W=0}),{X=-q.X,Y=-q.Y,Z=-q.Z,W=q.W});return{X=x.X,Y=x.Y,Z=x.Z}end
local function point(t,v)local p=rotate(t.Rotation,v);for _,k in ipairs({'X','Y','Z'})do p[k]=p[k]+t.Translation[k]end;return p end
local function near(a,b,tolerance)for _,k in ipairs({'X','Y','Z'})do check(math.abs(a[k]-b[k])<(tolerance or .01),'measured face/hand coordinate mismatch '..k)end end
local function fixtureBare(options)
 options=options or{}
 local s,game,source,arms,capsule,reveal=fixture()
 local raw=DATA.SK_pla_sel_07_SHA
 source.asset.path='Object '..SHADOW:gsub('%.([^%./]+)$',':%1');source.asset.boneCount=#raw.names
 source.poses=copy(raw.refs);source.bones={}
 local move={X=0,Y=math.sin(.31),Z=0,W=math.cos(.31)}
 local oldHead=source.poses.jnt_head
 local head=copy(oldHead);head.Rotation=multiply(move,oldHead.Rotation);head.Translation.X=head.Translation.X+3;head.Translation.Y=head.Translation.Y-2;head.Translation.Z=head.Translation.Z+5
 source.poses.jnt_head=head
 for _,name in ipairs(raw.names)do source.bones[#source.bones+1]=source.poses[name]end
 function source:GetBoneName(i)return raw.names[i+1]end
 function source:GetParentBone(name)return raw.parents[name]end
 function source:GetSocketTransform(name,space)check(space==2);return self.poses[name]end
 arms.asset.path='SkeletalMesh '..(options.unknownArms and '/Game/UnknownArms.UnknownArms'or ARMS)
 local function asset(name,path)
  local d=DATA[name];local v=B.object({class=classes.SkeletalMesh,path='SkeletalMesh '..path,boneCount=#d.names,names=copy(d.names),parents=copy(d.parents),refs=copy(d.refs),materials={B.object({name=name..'OwnColor'})}})
  return v
 end
 local full,face,hands=asset('SK_ful_sel_07',FULL),asset('SK_fac_30_19',FACE),asset('SK_han_01_b',HANDS)
 if options.badFaceAnchor then face.refs.neck.Translation.X=face.refs.neck.Translation.X+1 end
 if options.badBodyAnchor then full.refs.jnt_neck.Translation.Z=full.refs.jnt_neck.Translation.Z+1 end
 if options.badHands then hands.parents.jnt_head='jnt_root'end
 local find,load=StaticFindObject,LoadAsset
 StaticFindObject=function(path,...)
  if path==FULL then return full end
  if path==FACE then if options.faceLookup then options.faceLookup(s,game,arms)end;if not options.noFace then return face end end
  if path==HANDS then if not options.noHands then return hands end end
  return find(path,...)
 end
 LoadAsset=function()return nil end
 local begin=game.BeginDeferredActorSpawnFromClass
 function game:BeginDeferredActorSpawnFromClass(...)
  local a=begin(self,...);local add=a.AddComponentByClass
  function a:AddComponentByClass(...)
   local c=add(self,...)
   if c.class==classes.PoseableMeshComponent then
    function c:GetBoneTransformByName(name,space)check(space==1 and self.registered,'reference poses are read only after registration');return self.bones[name]or self.asset.refs[name]end
    function c:K2_GetComponentToWorld()return self.transform end
    local set=c.SetBoneTransformByName
    function c:SetBoneTransformByName(name,t,space)check(self.asset~=face,'facial reference axes must never receive body bone writes');return set(self,name,t,space)end
    if options.component then options.component(c,s,game,face,hands)end
   end
   return c
  end
  local finish=a.FinishAddComponent
  function a:FinishAddComponent(c,...)
   finish(self,c,...)
   if options.registration then options.registration(c,s,game,face,hands)end
  end
  return a
 end
 return s,game,source,full,face,hands,reveal,function()M.restore(s);StaticFindObject=find;LoadAsset=load end,move
end

test('missing unarmored parts gain named Skif face and bare hands with measured noncommuting head delta',function()
 local s,game,source,full,face,hands,reveal,finish,move=fixtureBare();local logs={}
 check(M.start(s,game,0,function(x)logs[#logs+1]=x end,true));local g=s.playerDouble
 check(g.headParts==1 and g.handsParts==1,'unarmored sel07 must gain named Skif face and authored bare hands')
 local c,h=g.actor.components[2],g.actor.components[3]
 check(c.asset==face and h.asset==hands and c:GetMaterial(0)==face.materials[1]and h:GetMaterial(0)==hands.materials[1])
 check(c.materialWrites==nil and h.materialWrites==nil and next(c.bones)==nil,'face keeps every native facial reference bone and asset materials')
 local actual=point(c.transform,face.refs.head.Translation)
 near(actual,point(source.transform,source.poses.jnt_head.Translation))
 local expected=multiply(multiply(source.transform.Rotation,move),face.refs.head.Rotation)
 local got=multiply(c.transform.Rotation,face.refs.head.Rotation)
 check(math.abs(math.abs(got.X*expected.X+got.Y*expected.Y+got.Z*expected.Z+got.W*expected.W)-1)<.00001,'facial native axes follow head delta rather than body quaternion assignment')
 near(h.bones.jnt_r_hand.Translation,source.poses.jnt_r_hand.Translation,.001)
 check(g.parts==1 and g.headBones==120 and g.handsBones==110 and #g.components==4,'source, authored parts and capsule retain distinct accounting')
 check(c.tick and h.tick and not g.actor.collision)
 reveal();check(not c.tick and not h.tick and g.actor.collision and not g.actor.hidden,'new parts share existing world-tick reveal/freeze')
 check(table.concat(logs,'\n'):find(FACE,1,true)and table.concat(logs,'\n'):find(HANDS,1,true))
 local actor=g.actor;finish();check(actor.destroyCalls==1 and not source.destroyed)
end)

test('missing face or hands preserves the other qualified part and full body',function()
 for _,options in ipairs({{noFace=true},{noHands=true}})do
  local s,game,source,full,face,hands,reveal,finish=fixtureBare(options)
  check(M.start(s,game,0));local g=s.playerDouble
  check(g.actor.components[1].asset==full and g.headParts==(options.noFace and 0 or 1)and g.handsParts==(options.noHands and 0 or 1))
  reveal();check(not g.actor.hidden and g.status=='active');finish()
 end
end)

test('wrong actual body or facial reference anchor rejects face while qualified hands survive',function()
 for _,options in ipairs({{badFaceAnchor=true},{badBodyAnchor=true}})do
  local s,game,source,full,face,hands,reveal,finish=fixtureBare(options)
  check(M.start(s,game,0));local g=s.playerDouble
  check(g.headParts==0 and g.handsParts==1 and g.actor.components[1].asset==full)
  for _,c in ipairs(g.actor.components)do if c.asset==face then check(not c.visible and not c.tick)end end
  reveal();check(g.status=='active'and not g.actor.hidden);finish()
 end
end)

test('hand ancestry mismatch stays hidden and cannot remove qualified face',function()
 local s,game,source,full,face,hands,reveal,finish=fixtureBare({badHands=true})
 check(M.start(s,game,0));local g=s.playerDouble
 check(g.headParts==1 and g.handsParts==0 and not g.actor.components[3].visible and next(g.actor.components[3].bones)==nil)
 reveal();check(g.status=='active');finish()
end)

test('unknown actual first person asset cannot authorize bare body additions',function()
 local s,game,source,full,face,hands,reveal,finish=fixtureBare({unknownArms=true})
 check(M.start(s,game,0));local g=s.playerDouble
 check(g.headParts==0 and g.handsParts==0 and #g.actor.components==1,'shared shadow alone must not authorize a head or hands')
 finish()
end)

test('registration swaps are rejected before new part becomes visible',function()
 local s,game,source,full,face,hands,reveal,finish=fixtureBare({registration=function(c,s,game,face)
  if c.asset==face then c.asset=B.object({class=classes.SkeletalMesh,boneCount=120});c.SkinnedAsset=c.asset end
 end})
 check(M.start(s,game,0));local g=s.playerDouble
 check(g.headParts==0 and g.handsParts==1 and not g.actor.components[2].visible)
 finish()
end)

test('actual arms rebind during lookup prevents both stale additions',function()
 local s,game,source,full,face,hands,reveal,finish=fixtureBare({faceLookup=function(s,game,arms)arms.asset=B.object()end})
 check(M.start(s,game,0));local g=s.playerDouble
 check(g.headParts==0 and g.handsParts==0 and #g.actor.components==1,'stale outfit cannot construct parts after lookup')
 finish()
end)

test('transferred facial component receives no pose reveal or freeze writes',function()
 local foreign
 local s,game,source,full,face,hands,reveal,finish=fixtureBare({component=function(c,s,game,face)
  local setter=c.SetSkinnedAssetAndUpdate
  c.SetSkinnedAssetAndUpdate=B.ufunction(c,'SetSkinnedAssetAndUpdate',function(target,asset,reinit)
   setter(target,asset,reinit)
   if asset==face then
    foreign=B.object({world=s.world});target.owner=foreign
    target.SetVisibility=function()error('foreign facial visibility write')end
    target.SetComponentTickEnabled=function()error('foreign facial tick write')end
    target.K2_SetWorldTransform=function()error('foreign facial transform write')end
   end
  end)
 end})
 check(M.start(s,game,0));local g=s.playerDouble
 check(g.headParts==0 and g.handsParts==1 and g.actor.components[2].owner==foreign and #g.components==2)
 reveal();check(g.status=='active');finish()
end)
test('world retirement during face lookup destroys only the old owned carrier',function()
 local s,game,source,full,face,hands,reveal,finish=fixtureBare({faceLookup=function(s)s.world=B.object({class=classes.World})end})
 check(not M.start(s,game,0));local a=game.spawned[1]
 check(a and #a.components==1 and a.destroyCalls==1,'retired world cannot construct or reveal new parts')
 finish();check(a.destroyCalls==1)
end)
test('repeated entry restore keeps one carrier per entry and retires every authored assembly',function()
 local s,game,source,full,face,hands,reveal,finish=fixtureBare()
 for i=1,3 do
  check(M.start(s,game,i));local g=s.playerDouble;local a=g.actor
  check(g.headParts==1 and g.handsParts==1 and #game.spawned==i and #a.components==3)
  game.time=game.time+.01;M.update(s,i+.3);game.time=game.time+.01;M.update(s,i+.5)
  M.restore(s);check(a.destroyCalls==1 and s.playerDouble==nil)
 end
 for _,a in ipairs(game.spawned)do check(a.destroyCalls==1)end
 finish();check(not source.destroyed)
end)
test('body reference callback transfer stops before the next read or copy write',function()
 local foreign,writes,reads=nil,0,0
 local s,game,source,full,face,hands,reveal,finish=fixtureBare({component=function(c,s)
  local getter=c.GetBoneTransformByName
  function c:GetBoneTransformByName(name,space)
   local result=getter(self,name,space)
   if self.asset.path=='SkeletalMesh '..FULL then
    reads=reads+1
    if not foreign then
     foreign=B.object({world=s.world});self.owner=foreign
     self.K2_SetWorldTransform=function()writes=writes+1;error('foreign body transform write')end
     self.SetBoneTransformByName=function()writes=writes+1;error('foreign body pose write')end
    end
   end
   return result
  end
 end})
 check(not M.start(s,game,0))
 check(writes==0 and reads==1,'body reference reentry must stop before foreign body reads or writes')
 check(game.spawned[1].destroyCalls==1 and #game.spawned[1].components==1)
 finish()
end)
check(passed>0);print('RESULT unarmored body '..passed..' actual-module groups passed')
]=]
assert(load(prefix..'\n'..body,'@build/rc3-unarmored-body-1102/body-fix/unarmored_parts_test.lua'))()
