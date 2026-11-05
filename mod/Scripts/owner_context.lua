-- Compare scalar identities captured from the CURRENT local-player backlink.
-- Never inspect saved world/pawn/controller wrappers to decide if an epoch
-- survived travel, possession or UObject address reuse.
local M={}
local proofs=setmetatable({},{__mode='k'})
local function call(o,k,...)
    local ok,value=pcall(function(...)return o[k](o,...)end,...)
    if ok then return value end
end
local function read(o,k)local ok,value=pcall(function()return o[k]end);if ok then return value end end
local function valid(o)
    return call(o,'IsValid')==true and call(o,'HasAnyFlags',0x18030)~=true
end
local function identityWithValue(o,copyValue)
    if not valid(o)then return end
    local address,name=call(o,'GetAddress'),call(o,'GetFName')
    local copiedName=name
    name=type(name)=='string'and name or call(name,'ToString')
    if type(address)~='number'or address<=0 or type(name)~='string'or name==''then return end
    local class=call(o,'GetClass');local classAddress=valid(class)and call(class,'GetAddress')or 0
    local key=tostring(address)..':'..name..':'..tostring(classAddress)
    if copyValue then return key,{address=address,name=copiedName,class=classAddress}end
    return key
end
local function identity(o)
    local key=identityWithValue(o);return key
end
M.identity=identity
function M.capture(controller)
    local pcID,pcValue=identityWithValue(controller,true)
    if not pcID or call(controller,'IsActorBeingDestroyed')==true then return end
    local pawn,world=read(controller,'Pawn'),call(controller,'GetWorld')
    local pawnID,pawnValue=identityWithValue(pawn,true)
    local worldID,worldValue=identityWithValue(world,true)
    if not pawnID or not worldID or call(pawn,'IsActorBeingDestroyed')==true
        or read(world,'bIsTearingDown')==true then return end
    local pawnWorld=call(pawn,'GetWorld')
    if pawnWorld~=nil and identity(pawnWorld)~=worldID then return end
    local value={pc=controller,pawn=pawn,world=world,pcID=pcID,pawnID=pawnID,worldID=worldID,
        key=pcID..'|'..pawnID..'|'..worldID}
    proofs[value]={pc=pcValue,pawn=pawnValue,world=worldValue,pcID=pcID,pawnID=pawnID,worldID=worldID,key=value.key}
    return value
end
function M.same(left,right)return left~=nil and right~=nil and left.key==right.key end
local function matchesValue(saved,o)
    if not saved or not valid(o)then return false end
    local address,name=call(o,'GetAddress'),call(o,'GetFName')
    if type(address)~='number'or address<=0 or address~=saved.address or name==nil then return false end
    local class=call(o,'GetClass');local classAddress=valid(class)and call(class,'GetAddress')or 0
    local ok,equal=pcall(function()return name==saved.name end)
    return ok and equal and classAddress==saved.class
end
function M.matchesCurrent(reference,controller)
    if type(reference)~='table'then return false end
    local proof=proofs[reference]
    if not proof then return M.same(reference,M.capture(controller))end
    if reference.key~=proof.key or reference.pcID~=proof.pcID or reference.pawnID~=proof.pawnID
        or reference.worldID~=proof.worldID or not matchesValue(proof.pc,controller)
        or call(controller,'IsActorBeingDestroyed')==true then return false end
    -- Only fresh current backlinks are queried. Copied FName values are
    -- compared directly; legacy keys and restoration aliases stay unchanged.
    local pawn,world=read(controller,'Pawn'),call(controller,'GetWorld')
    if not matchesValue(proof.pawn,pawn)or not matchesValue(proof.world,world)
        or call(pawn,'IsActorBeingDestroyed')==true or read(world,'bIsTearingDown')==true then return false end
    local pawnWorld=call(pawn,'GetWorld')
    return pawnWorld==nil or matchesValue(proof.world,pawnWorld)
end
function M.sameBodyWorld(left,right)
    return left~=nil and right~=nil and left.pawnID==right.pawnID and left.worldID==right.worldID
end
function M.new()
    local self={observed=false,generation=0}
    function self:update(controller,restart)
        local current=M.capture(controller)
        local key=current and current.key or false
        local changed=restart~=nil or self.observed and self.key~=key
        self.observed=true;self.key=key;self.current=current
        if changed then self.generation=self.generation+1 end
        return current,changed,restart or(current and 'local player context changed'or 'local player context unavailable')
    end
    return self
end
return M
