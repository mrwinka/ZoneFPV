-- SOURCE-ONLY v2 ticket-aware reflected component boundary. Historical v1 is frozen. Never imported
-- by the mod. A trusted, epoch-specific reflection snapshot is REQUIRED; this
-- file deliberately does not invent a UEnum/UFunction discovery implementation.
local M={MAX_COMPONENTS=512,MAX_MATERIALS=4096,MAX_SLOTS=128}
local prefix='/Script/Engine.PrimitiveComponent:'
local signatures={
    SetRenderCustomDepth={path=prefix..'SetRenderCustomDepth',args={'bool'},result='void'},
    SetCustomDepthStencilValue={path=prefix..'SetCustomDepthStencilValue',args={'int32'},result='void'},
    SetCustomDepthStencilWriteMask={path=prefix..'SetCustomDepthStencilWriteMask',args={'ERendererStencilMask'},result='void'},
    GetNumMaterials={path=prefix..'GetNumMaterials',args={},result='int32'},
    GetMaterial={path=prefix..'GetMaterial',args={'int32'},result='UMaterialInterface*'},
    SetMaterial={path=prefix..'SetMaterial',args={'int32','UMaterialInterface*'},result='void'},
    GetConsoleVariableIntValue={path='/Script/Engine.KismetSystemLibrary:GetConsoleVariableIntValue',args={'FString'},result='int32'},
}
local fieldMethods={bRenderCustomDepth='SetRenderCustomDepth',CustomDepthStencilValue='SetCustomDepthStencilValue',
    CustomDepthStencilWriteMask='SetCustomDepthStencilWriteMask'}
local function integer(n,a,b)return type(n)=='number'and n==n and n%1==0 and n>=a and n<=b end
local function idEqual(a,b)
    if not a or not b or a.address~=b.address or a.class~=b.class or a.serial~=b.serial then return false end
    local ok,equal=pcall(function()return a.name~=nil and b.name~=nil and a.name==b.name end)
    return ok and equal
end
local function sameProof(a,b)
    if not a or not b or a.root~=b.root or not idEqual(a.identity,b.identity)or not idEqual(a.owner,b.owner)then return false end
    local x,y=a.path or{},b.path or{};if #x~=#y or #x>16 then return false end
    for i=1,#x do
        if not idEqual(x[i].identity,y[i].identity)or not idEqual(x[i].owner,y[i].owner)then return false end
        local p,q=x[i].actors or{},y[i].actors or{};if #p~=#q or #p>16 then return false end
        for n=1,#p do if not idEqual(p[n],q[n])then return false end end
    end
    return true
end
local function snapshotValid(snapshot,scope)
    if type(snapshot)~='table'or snapshot.trusted~=true or snapshot.epoch~=scope.epoch
        or snapshot.targetProfile~=scope.targetProfile or type(snapshot.functions)~='table'then return false end
    for name,wanted in pairs(signatures)do
        local actual=snapshot.functions[name]
        if type(actual)~='table'or actual.source~='target_reflection'or actual.path~=wanted.path
            or actual.result~=wanted.result or type(actual.args)~='table'or #actual.args~=#wanted.args then return false end
        for index,value in ipairs(wanted.args)do if actual.args[index]~=value then return false end end
    end
    local enum=snapshot.stencilMask
    if type(enum)~='table'or enum.source~='target_reflection'or enum.path~='/Script/Engine.ERendererStencilMask'
        or enum.name~='ERSM_Default'or enum.representation~='integer'or enum.bindingVerified~=true
        or not integer(enum.value,0,255)or type(enum.validValues)~='table'or enum.validValues[enum.value]~=true then return false end
    for value,enabled in pairs(enum.validValues)do if enabled~=true or not integer(value,0,255)then return false end end
    return true
end
function M.specification()
    local result={};for name,spec in pairs(signatures)do
        local args={};for i,v in ipairs(spec.args)do args[i]=v end
        result[name]={path=spec.path,args=args,result=spec.result}
    end;return result
end
function M.new(boundary,scope)
    assert(type(scope)=='table'and scope.epoch~=nil and type(scope.targetProfile)=='string','explicit epoch/profile required')
    for _,name in ipairs({'contextCurrent','current','identity','matches'})do
        assert(type(boundary[name])=='function','missing boundary '..name)
    end
    local retention=assert(scope.retention,'explicit ticket retention port required')
    assert(retention.trusted==true,'trusted ticket retention port required')
    for _,name in ipairs({'acquire','verify','release','owns','abandon'})do
        assert(type(retention[name])=='function','missing ticket port '..name)
    end
    local claims,retentionManager={},nil
    local read=boundary.read or function(object,name)return object[name]end
    local invoke=boundary.invoke or function(object,name,...)return object[name](object,...)end
    local self={epoch=scope.epoch,available=snapshotValid(scope.reflection,scope)and retention.available==true,abandoned=false,revoked=false,
        components={},componentCount=0,materials={},materialCount=0,sensors={}}
    local enum=scope.reflection and scope.reflection.stencilMask
    local enumValues={};if self.available then for value in pairs(enum.validValues)do enumValues[value]=true end end
    self.writeMask=self.available and enum.value or nil
    local function alive()
        if not self.available or self.abandoned or self.revoked then return false end
        local ok,current=pcall(boundary.contextCurrent,scope.epoch)
        if not ok or current~=true then self.revoked=true;return false end;return true
    end
    local function current(token,restoring)
        if not self.available or not alive()or not token or token.retired or token.adapter~=self
            or token.ordinaryRevoked and not restoring then return false end
        -- Existing vision_parts:current already proves component identity,
        -- native owner, world and bounded ancestry. Do not scan other records.
        local ok,value=pcall(boundary.current,token.ownership,restoring==true)
        if not ok or value~=true then if not restoring then token.ordinaryRevoked=true end;return false end
        return alive()
    end
    local function target(token,restoring,fn,...)
        if not current(token,restoring)then return false,'lease'end
        local ok,value=pcall(fn,token.mesh,...)
        if not current(token,restoring)then return false,'lease'end
        return ok,value
    end
    local function fieldValid(name,value)
        if name=='bRenderCustomDepth'then return type(value)=='boolean' end
        if name=='CustomDepthStencilValue'then return integer(value,0,255)end
        return name=='CustomDepthStencilWriteMask'and integer(value,0,255)and enumValues[value]==true
    end
    function self:claimRetention(owner,generation)
        if self.abandoned or retentionManager or generation==nil then return false end
        retentionManager=owner;return true
    end
    function self:abandonRetention(owner)
        if retentionManager~=owner then return false end
        self.abandoned=true;self.revoked=true;claims={}
        return retention:abandon() -- pure Lua owner queue; never a saved material release
    end
    function self:alive()return alive()end
    function self:current(token,restoring)return current(token,restoring)end
    function self:bind(record)
        if not self.available or not alive()or type(record)~='table'or type(record.ownership)~='table'then return nil,'unavailable'end
        local proof=record.ownership;local id=proof.identity
        if not id or not integer(id.address,1,math.maxinteger or 9007199254740991)
            or not integer(id.class,1,math.maxinteger or 9007199254740991)or not integer(id.serial,1,9007199254740991)or id.name==nil or not id.object or not proof.root then return nil,'identity snapshot'end
        if record.mesh~=id.object then
            local ok,same=pcall(boundary.matches,id,record.mesh)
            if not ok or same~=true or not alive()then return nil,'component mismatch'end
        end
        local token=self.components[id.address]
        if token and not token.retired then
            if not sameProof(token.ownership,proof)then return nil,'generation conflict'end
            if current(token,false)then return token end;return nil,'lease'
        end
        if self.componentCount>=M.MAX_COMPONENTS then return nil,'component cap'end
        token={adapter=self,mesh=id.object,ownership=proof,identity=id,root=proof.root}
        if not current(token,false)then return nil,'lease'end
        self.componentCount=self.componentCount+1;self.components[id.address]=token;return token
    end
    function self:claim(token,owner)
        if self.abandoned or self.revoked or token.adapter~=self or token.retired then return false end
        if token.claim and token.claim~=owner then return false end;token.claim=owner;return true
    end
    function self:releaseClaim(token,owner,retire)
        if token.adapter~=self or token.claim~=owner then return false end
        token.claim=nil;if retire then token.retired=true end;return true
    end
    function self:ready(token)
        if not current(token,false)then return false,'lease'end
        if not scope.system or not scope.systemIdentity or not alive()then return false,'system identity'end
        local ok,match=pcall(boundary.matches,scope.systemIdentity,scope.system)
        if not ok or match~=true or not alive()then return false,'system identity'end
        local readOK,value=pcall(invoke,scope.system,'GetConsoleVariableIntValue','r.CustomDepth')
        if not alive()then return false,'epoch'end
        local after,still=pcall(boundary.matches,scope.systemIdentity,scope.system)
        if not after or still~=true or not current(token,false)then return false,'system/target changed'end
        if readOK and value==3 then return true end;return false,'custom depth3 required'
    end
    function self:readField(token,name,restoring)
        if not fieldMethods[name]then return false,'field'end
        local ok,value=target(token,restoring,read,name)
        if not ok or not fieldValid(name,value)then return false,'field read'end;return true,value
    end
    function self:writeField(token,name,value,restoring)
        if not self.available or self.abandoned or self.revoked then return false,'unavailable'end
        local method=fieldMethods[name]
        if not method or not fieldValid(name,value)then return false,'field value'end
        return target(token,restoring,invoke,method,value)
    end
    function self:replaceField(token,name,expected,value,restoring)
        if type(boundary.replaceField)=='function'then
            if not fieldMethods[name]or not fieldValid(name,expected)or not fieldValid(name,value)
                or not current(token,restoring)then return false,'field/lease'end
            local ok,wrote,why,actual=pcall(boundary.replaceField,token.ownership,name,expected,value,restoring==true)
            if not current(token,restoring)then return false,'lease'end
            return ok and wrote==true,ok and why or 'field operation uncertain',actual
        end
        local ok,actual=self:readField(token,name,restoring)
        if not ok then return false,'field read'end
        if actual~=expected then return false,'field changed',actual end
        return self:writeField(token,name,value,restoring)
    end
    function self:materialToken(object)
        if not alive()then return nil,'epoch'end
        if object==nil then self.nullMaterial=self.nullMaterial or{adapter=self,null=true};return self.nullMaterial end
        local ok,id=pcall(boundary.identity,object)
        if not ok or not id or not integer(id.address,1,math.maxinteger or 9007199254740991)
            or not integer(id.class,1,math.maxinteger or 9007199254740991)or not integer(id.serial,1,9007199254740991)or id.name==nil or not alive()then return nil,'material identity'end
        local previous=self.materials[id.address]
        if previous and idEqual(previous.identity,id)then return previous end
        if self.materialCount>=M.MAX_MATERIALS then return nil,'material cap'end
        local material={adapter=self,object=object,identity=id};self.materials[id.address]=material
        self.materialCount=self.materialCount+1;return material
    end
    function self:materialCurrent(material)
        if not material or material.adapter~=self or not alive()then return false end
        if material.null then return material==self.nullMaterial end
        local ok,match=pcall(boundary.matches,material.identity,material.object)
        return ok and match==true and alive()
    end
    function self:registerSensor(material,generation)
        if self.abandoned or self.revoked or not material or material.adapter~=self or material.null then return false end
        local owner=self.sensors[material];if owner and owner~=generation then return false end
        self.sensors[material]=generation;return true
    end
    function self:isSensor(material)return self.sensors[material]~=nil end
    local function slotValid(token,slot,restoring)
        if not integer(slot,0,M.MAX_SLOTS-1)then return false end
        local ok,n=target(token,restoring,invoke,'GetNumMaterials')
        return ok and integer(n,1,M.MAX_SLOTS)and slot<n
    end
    function self:getMaterial(token,slot,restoring)
        if not slotValid(token,slot,restoring)then return false,'slot'end
        local ok,object=target(token,restoring,invoke,'GetMaterial',slot)
        if not ok then return false,'material read'end
        local material,why=self:materialToken(object)
        if not material or not current(token,restoring)then return false,why or 'lease'end
        return true,material
    end
    function self:replaceMaterial(token,slot,expected,material,restoring,originalTicket,originalMaterial)
        if type(boundary.replaceMaterial)=='function'then
            local claim=claims[originalTicket]
            if not integer(slot,0,M.MAX_SLOTS-1)or not current(token,restoring)or not expected or not material
                or expected.adapter~=self or material.adapter~=self or not claim or claim.material~=originalMaterial
                or not claim.held or restoring and material~=originalMaterial
                or not restoring and not self:isSensor(expected)and expected~=originalMaterial then return false,'claim/lease'end
            if not self:verifyTicket(originalTicket,originalMaterial)then return false,'retention'end
            local binding=type(retention.binding)=='function'and retention:binding(originalTicket)or nil
            if not binding or(binding.null~=true or not originalMaterial.null)and binding.role~='original'then return false,'coarse cell binding unavailable'end
            -- The native operation independently checks the exact binding,
            -- actual slot source and desired identity inside ONE HostCall.
            local ok,wrote,why,object=pcall(boundary.replaceMaterial,token.ownership,slot,expected,material,restoring==true,binding)
            if not current(token,restoring)then return false,'lease'end
            if not ok then return false,'material operation uncertain'end
            if why=='source changed'then
                local actual=self:materialToken(object)
                if not actual or not current(token,restoring)then return false,'lease'end
                return false,why,actual
            end
            return wrote==true,why
        end
        -- Re-read in the SAME scheduler phase as the setter. A previous
        -- frame's baseline cannot authorize overwriting a new game outfit.
        local ok,actual=self:getMaterial(token,slot,restoring)
        if not ok then return false,'material read'end
        if actual~=expected then return false,'source changed',actual end
        if restoring and material~=originalMaterial or not restoring and not self:isSensor(expected)and expected~=originalMaterial then return false,'claim material mismatch'end
        -- Renew the retained-original cell before touching its saved wrapper,
        -- and in the same phase as a possible material setter.
        if not self:verifyTicket(originalTicket,originalMaterial)then return false,'retention'end
        if not self:materialCurrent(material)then return false,'material identity'end
        return target(token,restoring,invoke,'SetMaterial',slot,not material.null and material.object or nil)
    end
    function self:retain(material)
        -- NO ticket and NO provider call if this gate rejects. In particular,
        -- no manager attempt may later release by this material's shared key.
        if not self:materialCurrent(material)then return nil,false,'material not current'end
        local ok,ticket,held,why,uncertain=pcall(retention.acquire,retention,material)
        if not ok then return nil,false,'acquisition threw without ticket',true end
        if ticket==nil then return nil,false,why,uncertain==true end
        local ownOK,owned=pcall(retention.owns,retention,ticket)
        if not ownOK or owned~=true or claims[ticket]then return nil,false,'unowned/duplicate acquisition ticket',true end
        claims[ticket]={material=material,held=held==true}
        if not alive()then return ticket,false,'epoch changed after acquisition',true end
        return ticket,held==true,why,uncertain==true
    end
    function self:verifyTicket(ticket,material)
        local claim=claims[ticket]
        if not claim or not material or claim.material~=material or not claim.held or not alive()then return false,'claim/epoch'end
        local ok,value,why=pcall(retention.verify,retention,ticket)
        if not ok or value~=true or not alive()then return false,why or 'claim not verified'end
        return true
    end
    function self:releaseTicket(ticket)
        if not claims[ticket]or not alive()then return {consumed=false,clean=false,reason='claim/epoch'}end
        local ok,result=pcall(retention.release,retention,ticket)
        if not ok or type(result)~='table'or type(rawget(result,'consumed'))~='boolean'
            or type(rawget(result,'clean'))~='boolean'then return {consumed=false,clean=false,reason='release result uncertain'}end
        if result.consumed then claims[ticket]=nil end
        if not alive()then return {consumed=result.consumed,clean=false,reason='epoch changed after release'}end
        return {consumed=result.consumed,clean=result.clean,reason=result.reason}
    end
    function self:abandon()
        if retentionManager then self:abandonRetention(retentionManager)end
        self.abandoned=true;self.revoked=true
        self.components={};self.materials={};self.sensors={};self.nullMaterial=nil
    end
    return self
end
return M
