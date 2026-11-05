-- Actual owner/context/controller/main/Wire hot scope contracts; injected objects only.
local Owner=dofile('mod/Scripts/owner_context.lua')
local Local=dofile('mod/Scripts/local_controller.lua')
local Wire=dofile('mod/Scripts/thermal_wire.lua')
local counts,properties={},{}
local function bump(key)counts[key]=(counts[key]or 0)+1 end
local names={__eq=function(a,b)return a.index==b.index and a.number==b.number end}
local nextID=0x100000
local function object(label,fields)
 nextID=nextID+8;local data=fields or{};data.address=nextID;data.fname=nextID;data.number=0
 local o={}
 local methods={
  IsValid=function()return not data.invalid end,HasAnyFlags=function()return data.flags==true end,
  GetAddress=function()return data.address end,GetClass=function()return data.class end,
  GetFName=function()return setmetatable({index=data.fname,number=data.number,ToString=function(n)bump('FName.ToString');return 'N'..n.index..'_'..n.number end},names)end,
  GetWorld=function()return data.world end,IsActorBeingDestroyed=function()return data.destroying==true end,
  IsLocalPlayerController=function()return data.localPC~=false end}
 return setmetatable(o,{__index=function(_,key)
  if methods[key]then return function(...)bump(key);if data.hooks and data.hooks[key]then data.hooks[key](data)end;return methods[key](...)end end
  properties[key]=(properties[key]or 0)+1;return data[key]
 end}),data
end
local klass,kd=object('Class');kd.class=klass
local player,pd=object('Player',{class=klass})
local world,wd=object('World',{class=klass})
local pawn,nd=object('Pawn',{class=klass,world=world})
local pc,cd=object('PC',{class=klass,world=world,Pawn=pawn,Player=player})
pd.PlayerController=pc
local camera,ad=object('Camera',{class=klass,world=world})
local component,md=object('CameraComponent',{class=klass,world=world});ad.CameraComponent=component
local cache=Local.new(function()bump('global_discover');return pc end)
assert(cache:get(0)==pc);local reference=assert(Owner.capture(pc))
local session={ownerContext=reference,camera=camera,world=world,thermalScopeEpoch='17',thermalViewTick=1}
local file=assert(io.open('mod/Scripts/main.lua','rb'));local main=file:read('*a');file:close()
local a=assert(main:find('scope=function(s)',1,true));local z=assert(main:find('admit=function(s,allocation)',a,true))
local functionCode=main:sub(a+#'scope=',z-1):gsub(',%s*$','')
local env=setmetatable({diagnosticEngineTick=true,session=session,sensorFrame=2,ownerContext=Owner,localController=cache,clock=function()return 1 end,
 valid=function(o)local ok,v=pcall(function()return o and o:IsValid()end);return ok and v end},{__index=_G})
local scope=assert(load('return '..functionCode,'@actual-main-scope','t',env))()
local function reset()counts={};properties={}end
local function report(label)
 local total=0;local ptotal=0;local row={}
 for k,v in pairs(counts)do total=total+v;row[#row+1]=k..'='..v end;table.sort(row)
 local pr={};for k,v in pairs(properties)do ptotal=ptotal+v;pr[#pr+1]=k..'='..v end;table.sort(pr)
 print('COUNTS '..label..' total='..total..' property_reads='..ptotal..' '..table.concat(row,',')..' properties:'..table.concat(pr,','))
end
reset();assert(cache:get(1)==pc);report('actual-local-controller-steady')
reset();assert(Owner.same(reference,Owner.capture(pc)));report('actual-owner-capture-same')
reset();local value=assert(scope(session));report('actual-main-scope')
local nonce=string.rep('a',32);local rawCalls,scopeCalls=0,0
local driver=Wire.new(function(request)
 rawCalls=rawCalls+1;local seq=request=='ZTW1 HELLO'and 0 or assert(request:match('^ZTW1 %x+ (%d+) '))
 return '{"nonce":"'..nonce..'","seq":'..seq..',"result":[true]}'
end,function(value)
 scopeCalls=scopeCalls+1;local fresh=value and scope(value.session)
 if not fresh or fresh.epoch~=value.epoch then return end
 return fresh.camera,fresh.actor,fresh.world
end)
assert(driver:hello(value));assert(driver:dispatch('generationBegin',value,'g'))
rawCalls=0;scopeCalls=0;reset();assert(driver:dispatch('componentCurrent',value,'g','c0000000000000001',false))
assert(rawCalls==1 and scopeCalls==1);report('actual-wire-dispatch-extractor')

assert((counts['FName.ToString']or 0)==0,'hot actual main/Wire scope must not format copied FName values')
local total=0;for _,v in pairs(counts)do total=total+v end
assert(total==73,'scope must retain the same remaining getter proof')
assert(type(Owner.matchesCurrent)=='function'and Owner.matchesCurrent(reference,pc))
assert(select('#',Owner.identity(pc))==1 and Owner.identity(pc)==reference.pcID,'public identity remains exactly one original string')
local oldKey=reference.key;reference.key='changed'
assert(not Owner.matchesCurrent(reference,pc),'private proof must stay bound to its original public keys');reference.key=oldKey
local injected={key=reference.key,pcID=reference.pcID,pawnID=reference.pawnID,worldID=reference.worldID}
reset();assert(Owner.matchesCurrent(injected,pc),'unknown injected reference retains original fallback')
assert(counts['FName.ToString']==4,'unknown proof uses the legacy full identity path')
for _,fault in ipairs({'pc-fname-instance','pawn-fname-instance','world-fname-instance','pc-class','world-teardown','pawn-destroying','pawn-world','player-backlink','pc-owner','callback-session-swap','callback-world-swap','callback-epoch-swap'})do
 local restore
 if fault=='pc-fname-instance'then cd.number=1;restore=function()cd.number=0 end
 elseif fault=='pawn-fname-instance'then nd.number=1;restore=function()nd.number=0 end
 elseif fault=='world-fname-instance'then wd.number=1;restore=function()wd.number=0 end
 elseif fault=='pc-class'then cd.class=world;restore=function()cd.class=klass end
 elseif fault=='world-teardown'then wd.bIsTearingDown=true;restore=function()wd.bIsTearingDown=nil end
 elseif fault=='pawn-destroying'then nd.destroying=true;restore=function()nd.destroying=nil end
 elseif fault=='pawn-world'then nd.world=klass;restore=function()nd.world=world end
 elseif fault=='player-backlink'then pd.PlayerController=nil;restore=function()pd.PlayerController=pc end
 elseif fault=='pc-owner'then cd.Player=world;restore=function()cd.Player=player end
 elseif fault=='callback-session-swap'then cd.hooks={GetWorld=function()env.session={}end};restore=function()cd.hooks=nil;env.session=session end
 elseif fault=='callback-world-swap'then cd.hooks={GetFName=function()nd.world=klass end};restore=function()cd.hooks=nil;nd.world=world end
 elseif fault=='callback-epoch-swap'then cd.hooks={GetWorld=function()session.thermalScopeEpoch='18'end};restore=function()cd.hooks=nil;session.thermalScopeEpoch='17'end end
 rawCalls=0;reset();local result=driver:dispatch('componentCurrent',value,'g','c0000000000000001',false)
 assert(not result and rawCalls==0,fault..' must stop before the thermal native boundary')
 restore();cache:invalidate();assert(cache:get(2)==pc)
 print('PASS no thermal call after '..fault)
end
-- Current backlinks may point at replacement owners; saved old wrappers are
-- forbidden as authority, even if their methods would still claim validity.
local nextWorld,nwd=object('NextWorld',{class=klass})
local nextPawn,nnd=object('NextPawn',{class=klass,world=nextWorld})
local oldReads=0
nd.hooks={IsValid=function()oldReads=oldReads+1;error('saved pawn wrapper queried')end};wd.hooks={IsValid=function()oldReads=oldReads+1;error('saved world wrapper queried')end}
cd.Pawn=nextPawn;cd.world=nextWorld;rawCalls=0;reset()
assert(not driver:dispatch('componentCurrent',value,'g','c0000000000000001',false)and rawCalls==0)
assert(not Owner.matchesCurrent(reference,pc),'replacement pawn/world must revoke prior proof')
assert(oldReads==0,'retired owner wrappers must never be queried')
print('PASS private capture proof, unchanged legacy keys/unknown fallback,73 getter hot scope, copied instance/class identity, fresh backlinks, callback swap and no saved-owner wrapper reads; actual Lua only')
