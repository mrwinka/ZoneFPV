-- Pending production writer ABI. No globals, loadlib, files, UObject methods,
-- diagnostic booleans or fallback to the legacy visual boost grant authority.
-- dispatch must be root's protected native marshal; EVERY operation independently
-- renews actual native owner/phase/view/identity and permission inside HostCall.
local M={CONTRACT='ZoneFPV.ThermalWriter/1',CAPACITY=2177,PARAMETER='EncodedTemperature'}
local bindComponentAdapter
do
-- Private NativePort factory. Cached Lua tokens are candidates, never live
-- authority: every read/write below enters its own guarded native HostCall.
local here=assert(debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])'))
local Generic=dofile(here..'thermal_component_adapter.lua')
local fields={bRenderCustomDepth=true,CustomDepthStencilValue=true,CustomDepthStencilWriteMask=true}
local function integer(v,a,b)return type(v)=='number'and v==v and v%1==0 and v>=a and v<=b end
local function idEqual(a,b)return a and b and a.address==b.address and a.class==b.class and a.serial==b.serial and a.name~=nil and a.name==b.name end
local function sameProof(a,b)
    if not a or not b or a.root~=b.root or a.nativeToken~=b.nativeToken or a.rootToken~=b.rootToken
        or not idEqual(a.identity,b.identity)or not idEqual(a.owner,b.owner)then return false end
    local x,y=a.path or{},b.path or{};if #x~=#y or #x>16 then return false end
    for i=1,#x do
        if not idEqual(x[i].identity,y[i].identity)or not idEqual(x[i].owner,y[i].owner)then return false end
        local p,q=x[i].actors or{},y[i].actors or{};if #p~=#q or #p>16 then return false end
        for n=1,#p do if not idEqual(p[n],q[n])then return false end end
    end
    return true
end
bindComponentAdapter=function(capability)
    assert(type(capability)=='table','private NativePort capability required')
    local captures=setmetatable({},{__mode='k'});local slots=setmetatable({},{__mode='v'});local cursor=0
    local function identity(value)
        if type(value)~='table'then return end
        return {address=value.address,class=value.class,serial=value.serial,name=value.name,object=value.object}
    end
    local function mintCapture(record,generation,scope)
        local proof=type(record)=='table'and record.ownership
        if type(proof)~='table'or type(proof.path)~='table'or next(proof.path)~=nil or not scope then return end
        cursor=cursor%512+1;local old=slots[cursor];if old then captures[old]=nil end;slots[cursor]=record
        captures[record]={generation=generation,epoch=scope.epoch,profile=scope.targetProfile,camera=scope.camera,actor=scope.actor,viewWorld=scope.world,mesh=record.mesh,table=proof,
            idTable=proof.identity,ownerTable=proof.owner,pathTable=proof.path,worldTable=proof.world,world=identity(proof.world)or proof.world,
            proof={identity=identity(proof.identity),owner=identity(proof.owner),root=proof.root,nativeToken=proof.nativeToken,rootToken=proof.rootToken,path={}}}
    end
    local function consumeCapture(record,generation,scope)
        local captured=captures[record];if not captured then return false end
        captures[record]=nil -- one local bookkeeping adoption; never current/Ready authority
        local proof=record.ownership
        if not scope or captured.generation~=generation or captured.epoch~=scope.epoch or captured.profile~=scope.targetProfile
            or captured.camera~=scope.camera or captured.actor~=scope.actor or captured.viewWorld~=scope.world
            or record.mesh~=captured.mesh or proof~=captured.table or proof.identity~=captured.idTable or proof.owner~=captured.ownerTable
            or proof.path~=captured.pathTable or next(proof.path)~=nil or proof.world~=captured.worldTable
            or not sameProof(captured.proof,proof)or proof.identity.object~=captured.proof.identity.object
            or proof.owner.object~=captured.proof.owner.object
            or(type(captured.world)=='table'and(not idEqual(captured.world,proof.world)or captured.world.object~=proof.world.object)
                or type(captured.world)~='table'and captured.world~=proof.world)then return nil end
        return true
    end
    return function(key,boundary,scope,localState,retireIndividually,generation,currentScope)
        assert(key==capability and type(localState)=='function','private NativePort factory required')
        -- Reuse the generic schema/retention validation and pure claim/sensor
        -- bookkeeping. GenericAdapter.new itself keeps its full callback checks.
        local self=Generic.new(boundary,scope)
        local renderRefreshEnabled=scope.componentRenderRefresh==true
        function self:renderRefreshEnabled()return renderRefreshEnabled end
        local retention=scope.retention
        local claims,byHandle,assignments,retentionManager={},{},{},nil
        local batchRetired=setmetatable({},{__mode='k'})
        local enumValues={};if self.available then for value in pairs(scope.reflection.stencilMask.validValues)do enumValues[value]=true end end
        local function admitted(token,restoring)
            if not self.available or self.abandoned or self.revoked or not localState(restoring==true)then return false end
            return token==nil or token.adapter==self and not token.retired and(restoring==true or not token.ordinaryRevoked)
        end
        local function failed(token,restoring)
            if token and not restoring then token.ordinaryRevoked=true end
            return false
        end
        local function fieldValid(name,value)
            if name=='bRenderCustomDepth'then return type(value)=='boolean'end
            if name=='CustomDepthStencilValue'then return integer(value,0,255)end
            return name=='CustomDepthStencilWriteMask'and integer(value,0,255)
                and enumValues[value]==true
        end
        function self:alive()
            if not admitted()then return false end
            local ok,value=pcall(boundary.contextCurrent,scope.epoch)
            if not ok or value~=true or not admitted()then self.revoked=true;return false end
            return true
        end
        function self:current(token,restoring)
            if not token or not admitted(token,restoring)then return false end
            local ok,value=pcall(boundary.current,token.ownership,restoring==true)
            if not ok or value~=true or not admitted(token,restoring)then return failed(token,restoring)end
            return true
        end
        function self:bind(record,restoring)
            restoring=restoring==true
            if restoring and scope.fieldOnly~=true or not admitted(nil,restoring)
                or type(record)~='table'or type(record.ownership)~='table'then return nil,'unavailable'end
            local proof=record.ownership;local id=proof.identity
            if not id or not integer(id.address,1,math.maxinteger or 9007199254740991)
                or not integer(id.class,1,math.maxinteger or 9007199254740991)or not integer(id.serial,1,9007199254740991)
                or id.name==nil or not id.object or record.mesh~=id.object or proof.root==nil
                or type(proof.nativeToken)~='string'or #proof.nativeToken==0 or #proof.nativeToken>128
                or type(proof.rootToken)~='string'or #proof.rootToken==0 or #proof.rootToken>128 then return nil,'identity snapshot'end
            local token=self.components[id.address]
            if token and not token.retired then
                if not sameProof(token.ownership,proof)then return nil,'generation conflict'end
                if restoring then token.ordinaryRevoked=true end
                if self:current(token,restoring)then return token end;return nil,'lease'
            end
            if self.componentCount>=Generic.MAX_COMPONENTS then return nil,'component cap'end
            token={adapter=self,mesh=id.object,ownership=proof,identity=id,root=proof.root}
            if restoring then token.ordinaryRevoked=true end
            local adopted=scope.fieldOnly==true and consumeCapture(record,generation,currentScope())
            if adopted==nil then return nil,'changed capture bookkeeping'end
            -- Cleanup never borrows the ordinary same-call adoption fast path.
            if (restoring or not adopted)and not self:current(token,restoring)then return nil,'lease'end
            self.componentCount=self.componentCount+1;self.components[id.address]=token;return token
        end
        local releaseClaim=self.releaseClaim
        function self:releaseClaim(token,owner,retire)
            if not token or token.adapter~=self or token.claim~=owner then return false end
            if scope.fieldOnly==true and retire and not batchRetired[token]and retireIndividually()then
                if not admitted(token,true)then return false end
                local ok,value=pcall(boundary.retire,token.ownership)
                if not ok or value~=true or not admitted(token,true)then return false end
            end
            if not releaseClaim(self,token,owner,retire)then return false end
            if scope.fieldOnly==true and retire and self.components[token.identity.address]==token then
                self.components[token.identity.address]=nil;self.componentCount=self.componentCount-1
            end
            return true
        end
        function self:ready(token)
            if not self:current(token,false)then return false,'lease'end
            if not scope.system or not scope.systemIdentity or not admitted(token,false)then return false,'system identity'end
            -- The @system endpoint validates the pinned Kismet function and
            -- selected native world itself; no Lua system wrapper is invoked.
            local ok,value=pcall(boundary.invoke,scope.system,'GetConsoleVariableIntValue','r.CustomDepth')
            if not ok or not admitted(token,false)then failed(token,false);return false,'system/target changed'end
            if value~=3 then return false,'custom depth3 required'end
            return true
        end
        function self:readField(token,name,restoring)
            if not fields[name]or not admitted(token,restoring)then return false,'field/lease'end
            local ok,value=pcall(boundary.read,token.mesh,name)
            if not ok or not fieldValid(name,value)or not admitted(token,restoring)then failed(token,restoring);return false,'field read'end
            return true,value
        end
        function self:writeField()return false,'exact native compare/write required'end
        function self:replaceField(token,name,expected,value,restoring)
            if not fields[name]or not fieldValid(name,expected)or not fieldValid(name,value)
                or not admitted(token,restoring)then return false,'field/lease'end
            local ok,wrote,why,actual=pcall(boundary.replaceField,token.ownership,name,expected,value,restoring==true)
            if not ok or not admitted(token,restoring)then failed(token,restoring);return false,'field operation uncertain',actual end
            if wrote~=true and why~='field changed'then failed(token,restoring)end
            return wrote==true,why,actual
        end
        function self:transactFields(token,stencil,restoring,refreshing)
            if refreshing~=nil and type(refreshing)~='boolean'or refreshing and(restoring or not renderRefreshEnabled)then return false,'render refresh capability'end
            if not admitted(token,restoring)or not integer(stencil,restoring and 0 or 241,restoring and 0 or 244)then return false,'field tuple/lease'end
            local selected=currentScope();local before=selected and{epoch=selected.epoch,targetProfile=selected.targetProfile,camera=selected.camera,actor=selected.actor,world=selected.world}
            local ok,result,why,hint=pcall(boundary.transactFields,token.ownership,stencil,restoring==true,refreshing==true)
            selected=currentScope()
            if ok and result==false and restoring and admitted(token,true)and before and selected
                and selected.epoch==before.epoch and selected.targetProfile==before.targetProfile and selected.camera==before.camera
                and selected.actor==before.actor and selected.world==before.world and boundary.consumeRestoreRetryHint(hint)then
                return false,why,nil,nil,true
            end
            if not ok or not admitted(token,restoring)or type(result)~='table'or type(result.ok)~='boolean'
                or not integer(result.owned,0,7)or restoring and result.ok and result.owned~=0
                or result.retryable~=nil and type(result.retryable)~='boolean'then
                failed(token,restoring);return false,'field tuple outcome uncertain'
            end
            if not result.ok then failed(token,restoring)end
            -- Only an admitted release reaches the native ledger endpoint;
            -- ordinary cancellation's synthetic owned=0 is never this proof.
            return result.ok,result.reason,result.owned,restoring==true and result.owned==0 or nil,
                restoring==true and not result.ok and result.owned>0 and result.retryable==true or nil
        end
        function self:settleExtinct(token)
            -- This endpoint can only retire an exact extinct native ticket.
            -- It never restores a still-live UObject or clears a Lua debt on
            -- an owned=0 observation without the private closed retirement.
            if scope.fieldOnly~=true or scope.componentSettleExtinct~=true or not admitted(token,true)then return nil,'extinction capability/lease'end
            local selected=currentScope();if not selected then return nil,'extinction scope'end
            local before={epoch=selected.epoch,profile=selected.targetProfile,camera=selected.camera,actor=selected.actor,world=selected.world}
            local proof=token.ownership;local handle=proof.nativeToken;local id=proof.identity;local owner=proof.owner
            local saved={root=proof.root,rootToken=proof.rootToken,nativeToken=handle,path=proof.path,
                identity={address=id.address,class=id.class,serial=id.serial,name=id.name,object=id.object},
                owner={address=owner.address,class=owner.class,serial=owner.serial,name=owner.name,object=owner.object}}
            local ok,result=pcall(boundary.settleExtinct,proof)
            selected=currentScope()
            if not ok or not admitted(token,true)or not selected or selected.epoch~=before.epoch or selected.targetProfile~=before.profile
                or selected.camera~=before.camera or selected.actor~=before.actor or selected.world~=before.world
                or token.ownership~=proof or proof.identity~=id or proof.owner~=owner or not sameProof(saved,proof)
                or id.object~=saved.identity.object or owner.object~=saved.owner.object
                or type(result)~='table'or getmetatable(result)~=nil then return nil,'extinction outcome uncertain'end
            local settled,retired,owned,reason=rawget(result,'settled'),rawget(result,'retired'),rawget(result,'owned'),rawget(result,'reason')
            if type(settled)~='boolean'or type(retired)~='boolean'or not integer(owned,0,7)
                or type(reason)~='string'or #reason>256 or settled~=retired or settled and owned~=0 then return nil,'extinction result shape'end
            if not settled then return false,reason end
            batchRetired[token]=true -- private correlated ACK; public flags grant no closure
            return true,reason
        end
        function self:transactFieldsBatch(tokens,stencil,restoring,refreshing)
            if refreshing~=nil and type(refreshing)~='boolean'or refreshing and(restoring or not renderRefreshEnabled)then return nil,'render refresh capability'end
            if scope.fieldOnly~=true or type(tokens)~='table'or getmetatable(tokens)~=nil or #tokens<1 or #tokens>8
                or not integer(stencil,restoring and 0 or 241,restoring and 0 or 244)then return nil,'batch tuple'end
            local selected=currentScope()
            if not selected then return nil,'batch scope'end
            local selectedBefore={epoch=selected.epoch,profile=selected.targetProfile,camera=selected.camera,actor=selected.actor,world=selected.world}
            local proofs,handles,seen={},{},{}
            for index,token in ipairs(tokens)do
                if not admitted(token,restoring)or batchRetired[token]then return nil,'batch lease'end
                local proof=token.ownership;local handle=proof and proof.nativeToken
                if type(handle)~='string'or #handle<1 or #handle>128 or seen[handle]then return nil,'batch handle'end
                proofs[index]=proof;handles[index]=handle;seen[handle]=true
            end
            local ok,result,why,hint=pcall(boundary.transactFieldsBatch,proofs,stencil,restoring==true,refreshing==true)
            selected=currentScope()
            local retryAdmitted=true
            for _,token in ipairs(tokens)do if not admitted(token,true)then retryAdmitted=false;break end end
            if ok and result==false and restoring and retryAdmitted and selected and selected.epoch==selectedBefore.epoch
                and selected.targetProfile==selectedBefore.profile and selected.camera==selectedBefore.camera
                and selected.actor==selectedBefore.actor and selected.world==selectedBefore.world
                and boundary.consumeRestoreRetryHint(hint)then return nil,why,true end
            local function uncertain(reason)
                for _,token in ipairs(tokens)do failed(token,restoring)end
                return nil,reason or'batch field outcome uncertain'
            end
            if not ok or type(result)~='table'or getmetatable(result)~=nil then return uncertain()end
            local consumed,items,deferred=rawget(result,'consumed'),rawget(result,'items'),rawget(result,'deferred')
            if not integer(consumed,0,math.min(3,#tokens))or type(items)~='table'or getmetatable(items)~=nil
                or #items~=consumed or type(deferred)~='boolean'or consumed<#tokens and deferred~=true then return uncertain()end
            for key in pairs(items)do if not integer(key,1,consumed)then return uncertain()end end
            local normalized={consumed=consumed,items={},deferred=deferred}
            for index=1,consumed do
                local token=tokens[index];local item=rawget(items,index)
                if not admitted(token,restoring)or type(item)~='table'or getmetatable(item)~=nil then return uncertain()end
                local handle,good,owned,retired,fallback=rawget(item,'handle'),rawget(item,'ok'),rawget(item,'owned'),rawget(item,'retired'),rawget(item,'fallback')
                local reason,retryable,changed=rawget(item,'reason'),rawget(item,'retryable'),rawget(item,'changed')
                local providerStatus=rawget(item,'providerStatus')
                if handle~=handles[index]or type(good)~='boolean'or not integer(owned,0,7)or type(retired)~='boolean'
                    or type(changed)~='boolean'or fallback==true and(good or changed or retired)
                    or type(fallback)~='boolean'or retryable~=nil and type(retryable)~='boolean'
                    or type(reason)~='string'or #reason>256 or providerStatus~=nil and not integer(providerStatus,0,20)
                    or retired and(not restoring or not good or owned~=0 or fallback==true)
                    or restoring and good and owned~=0 or not restoring and retired then return uncertain()end
                normalized.items[index]={ok=good,reason=reason,owned=owned,retired=retired,fallback=fallback==true,retryable=retryable==true,providerStatus=providerStatus}
            end
            -- Validate the complete response before adopting any retirement.
            -- This table is private; caller-minted token fields grant no ACK.
            selected=currentScope()
            if not selected or selected.epoch~=selectedBefore.epoch or selected.targetProfile~=selectedBefore.profile
                or selected.camera~=selectedBefore.camera or selected.actor~=selectedBefore.actor or selected.world~=selectedBefore.world then return uncertain('batch selected scope changed')end
            for index,item in ipairs(normalized.items)do
                if item.retired then batchRetired[tokens[index]]=true end
                if not item.ok and not item.fallback then failed(tokens[index],restoring)end
            end
            return normalized
        end
        function self:materialToken(object,restoring)
            if not admitted(nil,restoring)then return nil,'epoch'end
            if object==nil then self.nullMaterial=self.nullMaterial or{adapter=self,null=true};return self.nullMaterial end
            -- Service handles are unique to a full native identity. Cache only
            -- this canonical candidate; setters reprove its full ID themselves.
            if byHandle[object]then return byHandle[object]end
            local ok,id=pcall(boundary.identity,object)
            if not ok or type(id)~='table'or not integer(id.address,1,math.maxinteger or 9007199254740991)
                or not integer(id.class,1,math.maxinteger or 9007199254740991)or not integer(id.serial,1,9007199254740991)
                or id.name==nil or id.object~=nil and id.object~=object or not admitted(nil,restoring)then return nil,'material identity'end
            local previous=self.materials[id.address]
            if previous and idEqual(previous.identity,id)then byHandle[object]=previous;return previous end
            if self.materialCount>=Generic.MAX_MATERIALS then return nil,'material cap'end
            local material={adapter=self,object=object,identity=id};self.materials[id.address]=material;byHandle[object]=material
            self.materialCount=self.materialCount+1;return material
        end
        function self:materialCurrent(material)
            if not material or material.adapter~=self or not admitted()then return false end
            if material.null then return material==self.nullMaterial end
            local ok,value=pcall(boundary.matches,material.identity,material.object)
            return ok and value==true and admitted()
        end
        function self:getMaterial(token,slot,restoring)
            if not integer(slot,0,Generic.MAX_SLOTS-1)or not admitted(token,restoring)then return false,'slot/lease'end
            -- Native material() proves slot bounds, current source ownership,
            -- reflected getter equality and full IDs within this one Call.
            local ok,object=pcall(boundary.invoke,token.mesh,'GetMaterial',slot)
            if not ok or not admitted(token,restoring)then failed(token,restoring);return false,'material read'end
            local material,why=self:materialToken(object,restoring)
            if not material then failed(token,restoring);return false,why end
            return true,material
        end
        function self:replaceMaterial(token,slot,expected,material,restoring,originalTicket,originalMaterial)
            local claim=claims[originalTicket]
            if not integer(slot,0,Generic.MAX_SLOTS-1)or not admitted(token,restoring)or not expected or not material
                or expected.adapter~=self or material.adapter~=self or not claim or claim.material~=originalMaterial
                or not claim.held or restoring and material~=originalMaterial
                or not restoring and not self:isSensor(expected)and expected~=originalMaterial then return false,'claim/lease'end
            local binding=type(retention.binding)=='function'and retention:binding(originalTicket)or nil
            if not binding or(binding.null~=true or not originalMaterial.null)and binding.role~='original'then return false,'coarse cell binding unavailable'end
            if not restoring and expected==material then
                local owned=assignments[token]and assignments[token][slot]
                if not self:isSensor(material)or not owned or owned.ticket~=originalTicket or owned.original~=originalMaterial
                    or owned.written~=material or owned.index~=binding.index or owned.nativeTicket~=binding.nativeTicket then
                    return false,'owned assignment required'
                end
                -- An audit must not replay an ordinary setter against the
                -- already owned native lease. Renew its exact original hold,
                -- then close the current physical slot through GetMaterial.
                if not self:verifyTicket(originalTicket,originalMaterial)then failed(token,false);return false,'retention'end
                local ok,actual=self:getMaterial(token,slot,false)
                if not ok then return false,'material read'end
                if actual~=expected then return false,'source changed',actual end
                return true,'verified owned no-op'
            end
            -- The exact native acquisition cell/ticket, current source and
            -- desired root-private encoder are renewed together by this RPC.
            local ok,wrote,why,object=pcall(boundary.replaceMaterial,token.ownership,slot,expected,material,restoring==true,binding)
            if not ok or not admitted(token,restoring)then failed(token,restoring);return false,'material operation uncertain'end
            if wrote~=true and why~='source changed'then failed(token,restoring)end
            if why=='source changed'then
                local actual=self:materialToken(object,restoring)
                if not actual then failed(token,restoring);return false,'material identity'end
                return false,why,actual
            end
            if wrote==true then
                if restoring then if assignments[token]then assignments[token][slot]=nil end
                else
                    assignments[token]=assignments[token]or{}
                    assignments[token][slot]={ticket=originalTicket,original=originalMaterial,written=material,
                        index=binding.index,nativeTicket=binding.nativeTicket}
                end
            end
            return wrote==true,why
        end
        function self:retain(material)
            if not self:materialCurrent(material)then return nil,false,'material not current'end
            local ok,ticket,held,why,uncertain=pcall(retention.acquire,retention,material)
            if not ok then return nil,false,'acquisition threw without ticket',true end
            if ticket==nil then return nil,false,why,uncertain==true end
            local ownOK,owned=pcall(retention.owns,retention,ticket)
            if not ownOK or owned~=true or claims[ticket]then return nil,false,'unowned/duplicate acquisition ticket',true end
            claims[ticket]={material=material,held=held==true}
            -- Cancellation stops new ordinary work, but an already entered
            -- exact hold must finish adopting its ticket for owned cleanup.
            if not admitted(nil,true)then return ticket,false,'epoch changed after acquisition',true end
            return ticket,held==true,why,uncertain==true
        end
        function self:verifyTicket(ticket,material)
            local claim=claims[ticket]
            if not claim or not material or claim.material~=material or not claim.held or not admitted(nil,true)then return false,'claim/epoch'end
            local ok,value,why=pcall(retention.verify,retention,ticket)
            if not ok or value~=true or not admitted(nil,true)then return false,why or 'claim not verified'end
            return true
        end
        function self:releaseTicket(ticket)
            if not claims[ticket]or not admitted(nil,true)then return {consumed=false,clean=false,reason='claim/epoch'}end
            local ok,result=pcall(retention.release,retention,ticket)
            if not ok or type(result)~='table'or type(rawget(result,'consumed'))~='boolean'
                or type(rawget(result,'clean'))~='boolean'then return {consumed=false,clean=false,reason='release result uncertain'}end
            if result.consumed then claims[ticket]=nil end
            if not admitted(nil,true)then return {consumed=result.consumed,clean=false,reason='epoch changed after release'}end
            return {consumed=result.consumed,clean=result.clean,reason=result.reason}
        end
        function self:claimRetention(owner,generation)
            if self.abandoned or retentionManager or generation==nil then return false end
            retentionManager=owner;return true
        end
        function self:abandonRetention(owner)
            if retentionManager~=owner then return false end
            self.abandoned=true;self.revoked=true;claims={};byHandle={};assignments={}
            return retention:abandon() -- exact owner handoff remains pure Lua
        end
        local abandon=self.abandon
        function self:abandon()
            if retentionManager then self:abandonRetention(retentionManager)end
            claims={};byHandle={};assignments={};return abandon(self)
        end
        return self
    end,mintCapture
end

end
local fields={bRenderCustomDepth=true,CustomDepthStencilValue=true,CustomDepthStencilWriteMask=true}
local methods={GetNumMaterials=true,GetMaterial=true,GetConsoleVariableIntValue=true}
local cameraActions={stage=true,activate=true,verify=true,remove=true}
local function scalar(v)return type(v)=='string'and #v>0 and #v<=128 or type(v)=='number'and v==v and v%1==0 and math.abs(v)<9007199254740992 end
local function ticket(v)return type(v)=='string'and #v>0 and #v<=128 end
function M.new(dispatch,options)
    options=options or{}
    local self={available=type(dispatch)=='function',ordinaryAllowed=false,cancelled=false}
    local scope,busy
    local archiveReclaimEnabled=false
    local function archiveInteger(v,a,b)return type(v)=='number'and v==v and v%1==0 and v>=a and v<=b end
    local captureBatchMax=2 -- raised only by this generation's verified Ready
    local requestMarker={}
    local adapterCapability={}
    local restoreRetryHints=setmetatable({},{__mode='k'})
    local componentAdapter,mintCapture=bindComponentAdapter(adapterCapability)
    local function nativeCall(op,...)
        if not self.available or not scope or busy then return nil,'native writer unavailable/reentry'end
        local a=table.pack(...)
        if self.cancelled then
            if op=='camera'and(a[2]=='stage'or a[2]=='activate')then return false,'cancelled before camera write'end
            if op=='componentCurrent'and a[3]~=true then return false,'cancelled before ordinary proof'end
            if(op=='componentReplaceField'or op=='componentReplaceMaterial')and a[6]~=true then
                return {ok=false,reason='cancelled before ordinary write'}
            end
            if op=='componentFields'and a[3]~='release'then return {ok=false,reason='cancelled before ordinary write',owned=0}end
            if op=='componentFieldsBatch'and a[2]~='release'then return nil,'cancelled before batch ordinary write'end
        end
        local arguments=a
        busy=true;local ok,a,b,c,d=pcall(dispatch,op,scope,...);busy=false
        if not ok then return nil,'native operation threw; outcome uncertain'end
        if a==false and type(options.restoreRetryHint)=='function'and c~=nil then
            local verified,allowed=pcall(options.restoreRetryHint,c,op,scope,arguments)
            if verified and allowed==true then local hint={};restoreRetryHints[hint]=true;c=hint end
        end
        return a,b,c,d
    end
    local function call(op,...)
        if not options.cooperative then return nativeCall(op,...)end
        -- No native call, scope extraction, UObject method or native RAII is
        -- entered on this coroutine. The original EngineTick state dispatches
        -- this opaque request and resumes us with data only.
        if not coroutine.isyieldable()then return nil,'cooperative worker required'end
        return coroutine.yield(requestMarker,op,table.pack(...))
    end
    function self:isRequest(marker,op,args)
        return marker==requestMarker and type(op)=='string'and type(args)=='table'
            and type(args.n)=='number'and args.n>=0 and args.n<=8 and args.n%1==0
    end
    function self:dispatchRequest(marker,op,args)
        if not self:isRequest(marker,op,args)then return nil,'invalid cooperative request'end
        return nativeCall(op,table.unpack(args,1,args.n))
    end
    function self:setScope(value)
        if type(value)~='table'or not scalar(value.epoch)or type(value.targetProfile)~='string'
            or #value.targetProfile==0 or #value.targetProfile>128 then scope=nil;return false end
        scope=value;return true
    end
    function self:detach()scope=nil;self.ordinaryAllowed=false;captureBatchMax=2;archiveReclaimEnabled=false end -- pure Lua
    local function prepareReply(value,why)
        if type(value)~='table'or value.contract~=M.CONTRACT or value.status~='Pending'
            or type(value.step)~='number'or value.step%1~=0 or value.step<0 or value.step>256
            or type(value.prepareOnly)~='boolean'then return nil,why or'invalid prepare-only reply'end
        return value -- no ready/holder/asset/writer authority
    end
    function self:prepare(generation)
        if self.cancelled then return nil,'cancelled before preparation'end
        return prepareReply(nativeCall('generationPrepare',generation))
    end
    function self:prepareStep(generation)
        if self.cancelled then return nil,'cancelled before preparation'end
        -- The existing cooperative dispatcher executes this one request on
        -- EngineTick. Preparation never invokes native code on the coroutine.
        return prepareReply(call('generationPrepare',generation))
    end
    function self:begin(generation)
        local value,why=call('generationBegin',generation)
        if type(value)=='table'and value.contract==M.CONTRACT and value.status=='Pending'
            and type(value.step)=='number'and value.step%1==0 and value.step>=0 and value.step<=256 then
            return value -- progress only; no writer/asset/holder readiness
        end
        if type(value)~='table'or value.contract~=M.CONTRACT or value.writerPermission~='Verified'
            or value.ready~=true or value.holderCapacity~=M.CAPACITY or value.encoderParameter~=M.PARAMETER
            or type(value.reflection)~='table'or value.system==nil or type(value.systemIdentity)~='table'then
            return nil,why or 'production writer/assets not ready'
        end
        if value.quarantineReclaim~=nil and type(value.quarantineReclaim)~='boolean'
            or value.quarantineReclaim==true and not archiveInteger(value.quarantineArchiveCount,0,512)then return nil,'archive capability shape'end
        archiveReclaimEnabled=value.quarantineReclaim==true
        local offered=value.componentCaptureBatchMax
        captureBatchMax=type(offered)=='number'and offered%1==0 and offered>=2 and offered<=4 and offered or 2
        return value
    end
    function self:camera(generation,action,material,mode)
        if not cameraActions[action]then return false,'camera action'end
        local value,why=call('camera',generation,action,material,mode)
        return value==true,why
    end
    function self:neutralize(generation,material)
        -- Native fixes EncodedTemperature to (.5,.5,.5,1), removing BOTH marker
        -- channels. It must renew its exact private MID/cell before set/readback.
        local value,why=call('neutralizeEncoder',generation,material)
        return value==true,why
    end
    function self:configure(generation,material)
        local result=call('materialConfigure',generation,material)
        if type(result)~='table'or(result.status~='Pending'and result.status~='Verified')
            or type(result.step)~='number'or result.step%1~=0 or result.step<1 or result.step>16 then return nil end
        return result
    end
    function self:capture(generation,record)
        local proof=type(record)=='table'and record.ownership
        if self.cancelled or not scope or type(proof)~='table'or type(proof.identity)~='table'or type(proof.owner)~='table'then return nil end
        local before={epoch=scope.epoch,targetProfile=scope.targetProfile,camera=scope.camera,actor=scope.actor,world=scope.world}
        local value=call('componentCapture',generation,{component=proof.identity.object,owner=proof.owner.object,root=proof.root})
        if self.cancelled or not scope or scope.epoch~=before.epoch or scope.targetProfile~=before.targetProfile
            or scope.camera~=before.camera or scope.actor~=before.actor or scope.world~=before.world then return nil end
        if type(value)~='table'or type(value.ownership)~='table'or not ticket(value.ownership.nativeToken)
            or not ticket(value.ownership.rootToken)then return nil end
        mintCapture(value,generation,before)
        return value
    end
    function self:captureBatch(generation,records)
        if self.cancelled or not scope or type(records)~='table'or getmetatable(records)~=nil or #records<1 or #records>8 then return nil end
        for key in pairs(records)do if type(key)~='number'or key%1~=0 or key<1 or key>#records then return nil end end
        local before={epoch=scope.epoch,targetProfile=scope.targetProfile,camera=scope.camera,actor=scope.actor,world=scope.world}
        local candidates,addresses,ownerAddresses,seen={},{},{},{}
        for index,record in ipairs(records)do
            local proof=type(record)=='table'and record.ownership
            local identity=type(proof)=='table'and proof.identity
            if type(identity)~='table'or type(proof.owner)~='table'or type(identity.address)~='number'or seen[identity.address]then return nil end
            seen[identity.address]=true;addresses[index]=identity.address;ownerAddresses[index]=proof.owner.address
            candidates[index]={component=identity.object,owner=proof.owner.object}
        end
        local value=call('componentCaptureBatch',generation,candidates)
        if self.cancelled or not scope or scope.epoch~=before.epoch or scope.targetProfile~=before.targetProfile
            or scope.camera~=before.camera or scope.actor~=before.actor or scope.world~=before.world
            or type(value)~='table'or getmetatable(value)~=nil then return nil end
        local consumed,items,deferred=rawget(value,'consumed'),rawget(value,'items'),rawget(value,'deferred')
        if type(consumed)~='number'or consumed%1~=0 or consumed<0 or consumed>math.min(captureBatchMax,#records)
            or type(items)~='table'or getmetatable(items)~=nil or #items~=consumed or type(deferred)~='boolean'
            or consumed<#records and not deferred then return nil end
        for key in pairs(items)do if type(key)~='number'or key%1~=0 or key<1 or key>consumed then return nil end end
        local normalized={consumed=consumed,items={},deferred=deferred}
        for index=1,consumed do
            local item=rawget(items,index)
            if type(item)~='table'or getmetatable(item)~=nil then return nil end
            local at,ok,fallback,status,record=rawget(item,'index'),rawget(item,'ok'),rawget(item,'fallback'),rawget(item,'providerStatus'),rawget(item,'record')
            if at~=index or type(ok)~='boolean'or type(fallback)~='boolean'or type(status)~='number'or status%1~=0 or status<0 or status>20
                or fallback and ok or not ok and record~=nil then return nil end
            if ok then
                local proof=type(record)=='table'and getmetatable(record)==nil and rawget(record,'ownership')
                local identity=type(proof)=='table'and getmetatable(proof)==nil and rawget(proof,'identity')
                local owner=type(proof)=='table'and rawget(proof,'owner')
                local path=type(proof)=='table'and rawget(proof,'path')
                local function validID(id)
                    if type(id)~='table'or getmetatable(id)~=nil then return false end
                    for _,key in ipairs({'address','class','serial'})do
                        local n=rawget(id,key);if type(n)~='number'or n%1~=0 or n<1 or n>9007199254740991 then return false end
                    end
                    return rawget(id,'name')~=nil and rawget(id,'object')~=nil
                end
                if status~=2 or not validID(identity)or rawget(identity,'address')~=addresses[index]
                    or rawget(record,'mesh')~=rawget(identity,'object')
                    or not validID(owner)or rawget(owner,'address')~=ownerAddresses[index]
                    or type(path)~='table'or getmetatable(path)~=nil or next(path)~=nil
                    or not ticket(rawget(proof,'nativeToken'))or not ticket(rawget(proof,'rootToken'))then return nil end
            end
            normalized.items[index]={ok=ok,fallback=fallback,providerStatus=status,record=record}
        end
        -- Whole prefix and selected tuple close before any one-use adoption.
        for _,item in ipairs(normalized.items)do if item.ok then mintCapture(item.record,generation,before)end end
        return normalized
    end
    function self:finish(generation,abandoned)
        local value,why=call('generationEnd',generation,abandoned==true)
        return value==true,why
    end
    function self:reclaimArchive(generation)
        if not archiveReclaimEnabled or not scope then return nil,'archive capability unavailable'end
        local selected={epoch=scope.epoch,profile=scope.targetProfile,camera=scope.camera,actor=scope.actor,world=scope.world}
        local value,why=call('quarantineReclaim',generation)
        if not scope or scope.epoch~=selected.epoch or scope.targetProfile~=selected.profile
            or scope.camera~=selected.camera or scope.actor~=selected.actor or scope.world~=selected.world
            or type(value)~='table'or getmetatable(value)~=nil then return nil,why or'archive outcome uncertain'end
        local inspected,reclaimed,before,remaining,capacity=rawget(value,'inspected'),rawget(value,'reclaimed'),rawget(value,'before'),rawget(value,'remaining'),rawget(value,'capacity')
        local activeOwned,reclaimedTotal=rawget(value,'activeOwned'),rawget(value,'reclaimedTotal')
        if not archiveInteger(before,0,512)or not archiveInteger(remaining,0,512)or capacity~=512
            or not archiveInteger(inspected,0,1)or type(reclaimed)~='boolean'
            or not archiveInteger(activeOwned,0,512)or not archiveInteger(reclaimedTotal,0,9007199254740991)
            or inspected~=(before>0 and 1 or 0)or reclaimed and inspected~=1
            or remaining~=before-(reclaimed and 1 or 0)then return nil,'archive result shape'end
        return {inspected=inspected,reclaimed=reclaimed,before=before,remaining=remaining,activeOwned=activeOwned,reclaimedTotal=reclaimedTotal}
    end
    function self:quarantine(generation)
        local value=call('generationQuarantine',generation)
        return type(value)=='table'and value.closed==true and value.quarantined==true
            and type(value.fieldDebt)=='number'and value.fieldDebt%1==0 and value.fieldDebt>=1 and value.fieldDebt<=512,
            type(value)=='table'and value.fieldDebt or nil
    end
    function self:contextCurrent(epoch)
        if not scope or scope.epoch~=epoch then return false end
        return call('contextCurrent')==true
    end
    self.pool={trusted=self.available,
        -- Service closes the native Host/view/ticket/readback before delivering
        -- a clear acknowledgement. This applies only to completed local release,
        -- never to a future native operation or an uncertain/malformed response.
        closedClearAcknowledgements=true,
        snapshot=function()return call('holderSnapshot')end,
        capture=function(object)
            -- Preliminary canonical descriptor + opaque scalar object handle.
            -- NOT a native CaptureToken or authority across HostCall epochs.
            return call('materialCandidate',object)
        end,
        transact=function(proof,index,operation,expected,value,nativeTicket)
            if operation~='hold'and operation~='clear'and operation~='verify'then return nil end
            if operation~='hold'and not ticket(nativeTicket)then return nil end
            -- Native hold MUST capture(value.object) anew and compare expected
            -- descriptor, then transact in the SAME Call without Lua output.
            local result=call('holderTransact',proof,index,operation,expected,value,nativeTicket)
            if type(result)~='table'or not ticket(result.nativeTicket)then return nil end
            return result
        end,
        createAndHold=function(proof,index,spec)
            -- One Call: fixed typed parent/spec, native constructor+fresh
            -- capture+hold+readback. No unretained MID crosses Lua output.
            if spec.kind=='encoder'and not ticket(spec.rootToken)then return nil end
            local result=call('materialCreateAndHold',proof,index,spec)
            if spec.kind=='compositor'and index==2177 and type(result)=='table'and result.status=='Deferred'
                and result.index==2177 and result.allocationAttempted==false and result.nativeTicket==nil
                and result.created==nil and result.writeAttempted==nil then return result end
            if type(result)~='table'or not ticket(result.nativeTicket)then return nil end
            return result
        end}
    function self:boundary(generation)
        local byObject={}
        local function component(proof)
            return type(proof)=='table'and ticket(proof.nativeToken)and proof.nativeToken or nil
        end
        return {
            consumeRestoreRetryHint=function(hint)if type(hint)~='table'then return false end;local allowed=restoreRetryHints[hint];restoreRetryHints[hint]=nil;return allowed==true end,
            contextCurrent=function(epoch)return self:contextCurrent(epoch)end,
            current=function(proof,restoring)
                if not restoring and not self.ordinaryAllowed then return false end
                local token=component(proof);if not token then return false end
                local good=call('componentCurrent',generation,token,restoring==true)==true
                if good and type(proof.identity)=='table'then byObject[proof.identity.object]=token end
                return good
            end,
            identity=function(object)return call('identityCandidate',object)end,
            matches=function(id,object)return call('identityCurrent',id,object)==true end,
            read=function(object,name)
                if not fields[name]then error('unsupported component field')end
                local token=byObject[object];if not token then error('native component token required')end
                local ok,value=call('componentRead',generation,token,name)
                if ok~=true then error('component read unavailable')end;return value
            end,
            invoke=function(object,name,...)
                if not methods[name]then error('unsupported component method')end
                local token=name=='GetConsoleVariableIntValue'and '@system'or byObject[object]
                if not token then error('native component token required')end
                local ok,value=call('componentInvoke',generation,token,name,...)
                if ok~=true then error('component operation unavailable')end;return value
            end,
            replaceField=function(proof,name,expected,value,restoring)
                local token=component(proof)
                if not token or not fields[name]or not restoring and not self.ordinaryAllowed then return false,'field/ordinary guard'end
                local result=call('componentReplaceField',generation,token,name,expected,value,restoring)
                if type(result)~='table'then return false,'field transaction uncertain'end
                return result.ok==true,result.reason,result.actual
            end,
            transactFields=function(proof,stencil,restoring,refreshing)
                local token=component(proof)
                if not token or not restoring and not self.ordinaryAllowed then return nil end
                return call('componentFields',generation,token,restoring and'release'or refreshing and'refresh'or'arm',stencil)
            end,
            settleExtinct=function(proof)
                local token=component(proof);if not token then return nil end
                return call('componentSettleExtinct',generation,token)
            end,
            transactFieldsBatch=function(proofs,stencil,restoring,refreshing)
                if not restoring and not self.ordinaryAllowed then return nil end
                local handles={}
                for index,proof in ipairs(proofs)do local token=component(proof);if not token then return nil end;handles[index]=token end
                return call('componentFieldsBatch',generation,restoring and'release'or refreshing and'refresh'or'arm',stencil,handles)
            end,
            retire=function(proof)
                local token=component(proof);if not token then return false end
                local result=call('componentRetire',generation,token)
                if result==true and byObject[proof.identity.object]==token then byObject[proof.identity.object]=nil end
                return result==true
            end,
            replaceMaterial=function(proof,index,expected,value,restoring,binding)
                local token=component(proof)
                if not token or not restoring and not self.ordinaryAllowed then return false,'ordinary guard'end
                if not binding.null and not ticket(binding.nativeTicket)then return false,'native acquisition ticket required'end
                local function candidate(m)return {object=m.null and nil or m.object,null=m.null==true}end
                local result=call('componentReplaceMaterial',generation,token,index,candidate(expected),candidate(value),restoring,binding)
                if type(result)~='table'then return false,'material transaction uncertain'end
                return result.ok==true,result.reason,result.actual
            end}
    end
    function self:componentAdapter(generation,adapterScope)
        assert(type(adapterScope)=='table','explicit adapter scope required')
        local epoch,profile=adapterScope.epoch,adapterScope.targetProfile
        -- Local scheduling/cancellation admission only. This never claims a
        -- live UObject/view proof; each endpoint still enters its own HostCall.
        local function localState(restoring)
            return self.available and not busy and scope~=nil and scope.epoch==epoch and scope.targetProfile==profile
                and(restoring or self.ordinaryAllowed and not self.cancelled)
        end
        -- Whole-flight cleanup closes the native generation once, after all
        -- exact releases. Only active streaming retirement needs individual
        -- native capacity reclamation and its acknowledged receipt.
        return componentAdapter(adapterCapability,self:boundary(generation),adapterScope,localState,function()return not self.cancelled end,generation,function()return scope end)
    end
    return self
end
return M
