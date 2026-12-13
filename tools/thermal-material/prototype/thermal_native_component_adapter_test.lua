-- Isolated NativePort-minted adapter contracts. Injected dispatch only: no UE,
-- native writer, process memory, holder mutation or rendered-pixel execution.
local here=assert(debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])'))
local runtime=here..'../../../mod/Scripts/'
local Native=dofile(runtime..'thermal_native_port.lua')
local Generic=dofile(runtime..'thermal_component_adapter.lua')
local function check(value,message)assert(value,message or 'check failed')end
local function eq(actual,expected,message)assert(actual==expected,(message or 'different')..': '..tostring(actual)..' ~= '..tostring(expected))end
local function copy(value)if type(value)~='table'then return value end;local result={};for key,item in pairs(value)do result[key]=copy(item)end;return result end
local function fixture()
    local f={scope={epoch='world-1',targetProfile='injected'},events={},objects={},proofs={},current=true,nextID=100,
        fieldWrites=0,materialWrites=0,customDepth=3,retainedBindings={},nativeOwned={},retentionCalls={acquire=0,verify=0,release=0}}
    function f.object(name)
        f.nextID=f.nextID+1;local object={address=f.nextID,class=2,serial=f.nextID+1000,name=name,alive=true}
        f.objects[object.address]=object;return object
    end
    function f.identity(object)
        check(object and object.alive,'fixture identity must be live')
        return {address=object.address,class=object.class,serial=object.serial,name=object.name,object=object}
    end
    function f.matches(identity,object)
        return object and object.alive and identity and identity.address==object.address and identity.class==object.class
            and identity.serial==object.serial and identity.name==object.name
    end
    f.system=f.object('system');f.original=f.object('original');f.encoder=f.object('private-encoder')
    f.mesh=f.object('mesh');f.mesh.materials={[0]=f.original};f.mesh.bRenderCustomDepth=false
    f.mesh.CustomDepthStencilValue=18;f.mesh.CustomDepthStencilWriteMask=4;f.owner=f.object('npc')
    local proof={identity=f.identity(f.mesh),owner=f.identity(f.owner),root='root-A',rootToken='root-A',
        world='world-1',path={},nativeToken='component-'..f.mesh.address}
    f.record={mesh=f.mesh,ownership=proof};f.proofs[proof.nativeToken]=proof
    local tickets={};local serial=0
    f.retention={trusted=true,available=true}
    function f.retention:acquire(material)
        f.retentionCalls.acquire=f.retentionCalls.acquire+1;serial=serial+1;local ticket={}
        tickets[ticket]={material=material,serial=serial};f.retainedBindings[serial]=material;return ticket,true
    end
    function f.retention:owns(ticket)return tickets[ticket]~=nil end
    function f.retention:verify(ticket)
        f.retentionCalls.verify=f.retentionCalls.verify+1;local value=tickets[ticket]
        return f.retentionVerifyOK~=false and value~=nil and f.retainedBindings[value.serial]==value.material
    end
    function f.retention:binding(ticket)
        local value=tickets[ticket];if not value then return nil end
        if value.material.null then return {null=true}end
        return {role='original',index=value.serial+(f.bindingIndexDelta or 0),nativeTicket='held-'..value.serial..(f.bindingTicketSuffix or ''),
            descriptor={key='object-'..value.material.identity.address,identity=value.material.identity}}
    end
    function f.retention:release(ticket)
        f.retentionCalls.release=f.retentionCalls.release+1;local present=tickets[ticket]~=nil
        if present then f.retainedBindings[tickets[ticket].serial]=nil end;tickets[ticket]=nil
        return {consumed=present,clean=present}
    end
    function f.retention:abandon()tickets={};return true end
    local functions=Generic.specification();for _,spec in pairs(functions)do spec.source='target_reflection'end
    f.adapterScope={epoch='world-1',targetProfile='injected',system=f.system,systemIdentity=f.identity(f.system),retention=f.retention,
        reflection={trusted=true,epoch='world-1',targetProfile='injected',functions=functions,
            stencilMask={source='target_reflection',path='/Script/Engine.ERendererStencilMask',name='ERSM_Default',representation='integer',
                bindingVerified=true,value=7,validValues={[4]=true,[7]=true}}}}
    function f.dispatch(operation,scope,...)
        local args=table.pack(...);f.events[#f.events+1]={op=operation,args=args,scope=scope}
        local context=f.current and scope and scope.epoch==f.scope.epoch and scope.targetProfile==f.scope.targetProfile
        if operation=='contextCurrent'then return context end
        if operation=='identityCandidate'then return context and f.identity(args[1])or nil end
        if operation=='identityCurrent'then return context and f.matches(args[1],args[2])or false end
        local generation,token=args[1],args[2];eq(generation,'generation-1','factory binds the exact native generation')
        if operation=='componentCapture'then
            if not context or f.rejectComponent then return nil end
            local result={mesh=f.mesh,ownership={identity=f.identity(f.mesh),owner=f.identity(f.owner),root='root-A',rootToken='root-A',
                world='world-1',path={},nativeToken='component-'..f.mesh.address}}
            if f.captureHook then f.captureHook()end
            return result
        end
        if operation=='componentFieldsBatch'then
            if f.batchHook then f.batchHook(args)end
            if f.batchReplySet then return f.batchReply end
            local handles=args[4];local consumed=math.min(3,#handles);local result={consumed=consumed,items={},deferred=consumed<#handles}
            for index=1,consumed do result.items[index]={handle=handles[index],ok=true,reason='verified',owned=args[2]=='release'and 0 or 7,
                changed=true,retired=args[2]=='release',fallback=false}end
            return result
        end
        if operation=='componentRetire'then return true end
        if operation=='componentCurrent'then return context and f.proofs[token]~=nil and not f.rejectComponent end
        if not context or f.rejectComponent or token~='@system'and not f.proofs[token]then
            if operation=='componentReplaceField'or operation=='componentReplaceMaterial'then return {ok=false,reason='native context/token rejected'}end
            return false,nil
        end
        if operation=='componentRead'then return true,f.readReply~=nil and f.readReply or f.mesh[args[3]] end
        if operation=='componentFields'then
            if f.tupleHook then f.tupleHook(args)end
            if f.tupleReplySet or f.tupleReply then return f.tupleReply end
            return {ok=true,reason='verified',owned=args[3]=='release'and 0 or 7}
        end
        if operation=='componentInvoke'then
            local name=args[3]
            if name=='GetConsoleVariableIntValue'then eq(token,'@system');eq(args[4],'r.CustomDepth');return true,f.customDepth end
            if name=='GetNumMaterials'then return true,1 end
            if name=='GetMaterial'then
                local material=f.mesh.materials[args[4]]
                if f.materialReadFail or material and not material.alive then return false,nil end
                return true,material
            end
            error('unsupported fixture component method '..tostring(name))
        end
        if operation=='componentReplaceField'then
            local name,expected,value=args[3],args[4],args[5]
            if f.mesh[name]~=expected then return {ok=false,reason='field changed',actual=f.mesh[name]}end
            f.fieldWrites=f.fieldWrites+1;f.mesh[name]=value
            if f.unknownField=='throw'then error('field applied then dispatch failed')end
            if f.unknownField=='missing'then return nil end
            return {ok=true}
        end
        if operation=='componentReplaceMaterial'then
            local index,expected,value,restoring,binding=args[3],args[4],args[5],args[6],args[7]
            check(binding and(binding.null or binding.role=='original'and type(binding.nativeTicket)=='string'),'exact retained-original binding required')
            if not binding.null then local retained=f.retainedBindings[binding.index]
                check(retained and binding.nativeTicket=='held-'..binding.index and binding.descriptor.identity.address==retained.identity.address
                    and binding.descriptor.identity.serial==retained.identity.serial,'native coarse transaction reproves the exact retained original')
            end
            if not restoring and f.nativeOwned[index]then return {ok=false,reason='component:status=0;host=0'}end
            if f.mesh.materials[index]~=expected.object then return {ok=false,reason='source changed',actual=f.mesh.materials[index]}end
            if not restoring then check(value.object==f.encoder,'only private fixture encoder may be installed')end
            f.materialWrites=f.materialWrites+1;f.mesh.materials[index]=value.object;f.nativeOwned[index]=not restoring or nil
            if f.unknownMaterial=='throw'then error('material applied then dispatch failed')end
            if f.unknownMaterial=='missing'then return nil end
            return {ok=true}
        end
        error('unsupported fixture RPC '..tostring(operation))
    end
    f.port=Native.new(f.dispatch);check(f.port:setScope(f.scope));f.port.ordinaryAllowed=true
    check(type(f.port.componentAdapter)=='function','NativePort must privately mint the component adapter')
    f.adapter=f.port:componentAdapter('generation-1',f.adapterScope);check(f.adapter and f.adapter.available,'valid fixture metadata/retention must be admitted')
    function f.reset()f.events={}end
    function f.count(operation)local count=0;for _,event in ipairs(f.events)do if event.op==operation then count=count+1 end end;return count end
    function f.bind()
        local token=assert(f.adapter:bind(f.record));local manager={};check(f.adapter:claimRetention(manager,'cohort-1'));check(f.adapter:claim(token,manager));return token
    end
    function f.materials(token)
        local ok,original=f.adapter:getMaterial(token,0,false);check(ok and original)
        local encoder=assert(f.adapter:materialToken(f.encoder));check(f.adapter:registerSensor(encoder,'cohort-1'))
        local ticket,held=f.adapter:retain(original);check(ticket and held);return original,encoder,ticket
    end
    return f
end
local passed=0
local function test(name,fn)fn();passed=passed+1;print('PASS '..name)end

test('private field capture adopts bookkeeping once without exporting current or ready authority',function()
    local f=fixture();f.adapterScope.fieldOnly=true;f.adapter=f.port:componentAdapter('generation-1',f.adapterScope)
    local record=assert(f.port:capture('generation-1',f.record));eq(f.count('componentCapture'),1);f.reset()
    local token=assert(f.adapter:bind(record));eq(#f.events,0,'exact native capture only skips redundant binding query')
    check(f.adapter:transactFields(token,242,false));eq(f.count('componentFields'),1);eq(f.count('componentCurrent'),0)
    f.reset();eq(f.adapter:bind(record),token);eq(f.count('componentCurrent'),1,'repeat binding cannot reuse one-use adoption')
    f.reset();check(f.adapter:ready(token));eq(f.count('componentCurrent'),1);eq(f.count('componentInvoke'),1,'explicit readiness retains its real proofs')
end)

test('copied or preprovided capture records use the original current proof and generic binding stays unchanged',function()
    local f=fixture();f.adapterScope.fieldOnly=true;f.adapter=f.port:componentAdapter('generation-1',f.adapterScope)
    local record=assert(f.port:capture('generation-1',f.record));f.reset()
    check(f.adapter:bind({mesh=record.mesh,ownership=record.ownership}));eq(f.count('componentCurrent'),1,'copied table cannot select private capture path')
    local g=fixture();local canonical=assert(g.port:capture('generation-1',g.record));g.reset()
    check(g.adapter:bind(canonical));eq(g.count('componentCurrent'),1,'material adapter still queries current')
end)

test('changed private capture tuple cannot adopt or fall back to authority',function()
    for _,fault in ipairs({'address','class','serial','name','owner','root','nativeToken','rootToken','path','world'})do
        local f=fixture();f.adapterScope.fieldOnly=true;f.adapter=f.port:componentAdapter('generation-1',f.adapterScope)
        local record=assert(f.port:capture('generation-1',f.record));local p=record.ownership
        if fault=='address'then p.identity.address=p.identity.address+1 elseif fault=='class'then p.identity.class=p.identity.class+1
        elseif fault=='serial'then p.identity.serial=p.identity.serial+1 elseif fault=='name'then p.identity.name='changed'
        elseif fault=='owner'then p.owner.serial=p.owner.serial+1 elseif fault=='path'then p.path={}
        else p[fault]='changed'end
        f.reset();check(not f.adapter:bind(record),fault);eq(#f.events,0,'known changed candidate cannot mint a local lease or current proof')
    end
end)

test('captured bookkeeping cannot cross generation view tuple epoch cancellation or detachment',function()
    for _,fault in ipairs({'generation','camera','actor','world','epoch','profile','cancel','detach'})do
        local f=fixture();f.scope.camera=1;f.scope.actor=2;f.scope.world=3;f.adapterScope.fieldOnly=true
        f.adapter=f.port:componentAdapter(fault=='generation'and'generation-2'or'generation-1',f.adapterScope)
        local record=assert(f.port:capture('generation-1',f.record))
        if fault=='cancel'then f.port.cancelled=true elseif fault=='detach'then f.port:detach()
        elseif fault=='generation'then -- private recorded generation differs from this adapter
        else local fresh={epoch=f.scope.epoch,targetProfile=f.scope.targetProfile,camera=1,actor=2,world=3}
            if fault=='epoch'then fresh.epoch='other'elseif fault=='profile'then fresh.targetProfile='other'else fresh[fault]=99 end
            check(f.port:setScope(fresh))end
        f.reset();check(not f.adapter:bind(record),fault);eq(#f.events,0)
    end
end)

test('capture callback cannot relabel an old result using replaced or mutated selected scope',function()
    for _,mode in ipairs({'replace','mutate'})do for _,field in ipairs({'epoch','targetProfile','camera','actor','world'})do
        local f=fixture();f.scope.camera=1;f.scope.actor=2;f.scope.world=3
        f.adapterScope.fieldOnly=true;f.adapter=f.port:componentAdapter('generation-1',f.adapterScope)
        f.captureHook=function()
            if mode=='replace'then local nextScope={epoch=f.scope.epoch,targetProfile=f.scope.targetProfile,camera=1,actor=2,world=3}
                nextScope[field]=type(nextScope[field])=='number'and 99 or'changed';check(f.port:setScope(nextScope))
            else f.scope[field]=type(f.scope[field])=='number'and 99 or'changed'end
        end
        check(not f.port:capture('generation-1',f.record),mode..' '..field)
        eq(f.count('componentCapture'),1);eq(f.count('componentFields'),0);eq(f.fieldWrites,0)
    end end
    for _,action in ipairs({'cancel','detach'})do
        local f=fixture();f.captureHook=function()if action=='cancel'then f.port.cancelled=true else f.port:detach()end end
        check(not f.port:capture('generation-1',f.record),action);eq(f.count('componentFields'),0)
    end
end)

test('reentrant callback cannot locally adopt a previously minted field capture',function()
    local f=fixture();f.adapterScope.fieldOnly=true;f.adapter=f.port:componentAdapter('generation-1',f.adapterScope)
    local prior=assert(f.port:capture('generation-1',f.record));local attempted=false
    f.captureHook=function()attempted=true;check(not f.adapter:bind(prior),'busy native call cannot mint even a local claim')end
    f.reset();check(f.port:capture('generation-1',f.record));check(attempted);eq(f.count('componentCapture'),1);eq(f.count('componentCurrent'),0)
    f.captureHook=nil;f.reset();check(f.adapter:bind(prior),'denied reentry did not consume the original intact capture');eq(#f.events,0)
end)

test('native ownership drift after local adoption still fails first arm with no setter authority',function()
    local f=fixture();f.adapterScope.fieldOnly=true;f.adapter=f.port:componentAdapter('generation-1',f.adapterScope)
    local record=assert(f.port:capture('generation-1',f.record));local token=assert(f.adapter:bind(record));f.reset()
    f.rejectComponent=true;check(not f.adapter:transactFields(token,242,false));eq(f.count('componentFields'),1)
    eq(f.fieldWrites,0);eq(f.materialWrites,0);check(token.ordinaryRevoked,'native rejection still revokes further ordinary work')
end)
test('native-minted bind and readiness use only their guarded component operations',function()
    local f=fixture();f.reset();local token=f.bind();eq(#f.events,1);eq(f.events[1].op,'componentCurrent')
    f.reset();check(f.adapter:ready(token));eq(#f.events,2);eq(f.count('componentCurrent'),1);eq(f.count('componentInvoke'),1)
    eq(f.events[2].args[3],'GetConsoleVariableIntValue');eq(f.count('contextCurrent'),0);eq(f.count('identityCurrent'),0)
end)
test('field read and exact field replacement each use one real NativePort RPC',function()
    local f=fixture();local token=f.bind();f.reset();local ok,value=f.adapter:readField(token,'CustomDepthStencilValue',false)
    check(ok);eq(value,18);eq(#f.events,1);eq(f.events[1].op,'componentRead')
    f.reset();check(f.adapter:replaceField(token,'CustomDepthStencilValue',18,241,false));eq(#f.events,1);eq(f.events[1].op,'componentReplaceField');eq(f.fieldWrites,1)
end)
test('component tuple arm audit and release each use one guarded native RPC',function()
    local f=fixture();local token=f.bind()
    for _,tag in ipairs({241,242,243,244})do f.reset();local ok,why,owned=f.adapter:transactFields(token,tag,false)
        check(ok);eq(why,'verified');eq(owned,7);eq(#f.events,1);eq(f.events[1].op,'componentFields');eq(f.events[1].args[3],'arm');eq(f.events[1].args[4],tag)end
    f.reset();local ok,_,owned=f.adapter:transactFields(token,0,true);check(ok);eq(owned,0);eq(#f.events,1);eq(f.events[1].args[3],'release')
    eq(f.count('componentRead'),0);eq(f.count('componentInvoke'),0);eq(f.count('componentReplaceField'),0)
end)
test('component tuple invalid schema and stale local scope never dispatch ordinary work',function()
    local f=fixture();local token=f.bind();f.reset()
    for _,tag in ipairs({0,240,245,241.5})do check(not f.adapter:transactFields(token,tag,false))end
    check(not f.adapter:transactFields(token,241,true));eq(#f.events,0)
    f.port.cancelled=true;check(not f.adapter:transactFields(token,241,false));eq(#f.events,0)
    check(f.adapter:transactFields(token,0,true));eq(#f.events,1)
    f.port:detach();f.reset();check(not f.adapter:transactFields(token,0,true));eq(#f.events,0)
end)
test('unknown tuple replies revoke ordinary work while preserving exact release access',function()
    for _,reply in ipairs({{}, {ok=true,owned=8},{ok='true',owned=7},{ok=false,reason='native partial write',owned=4}})do
        local f=fixture();local token=f.bind();f.tupleReply=reply;f.reset();check(not f.adapter:transactFields(token,241,false));eq(#f.events,1)
        check(not f.adapter:transactFields(token,242,false));eq(#f.events,1)
        f.tupleReply={ok=true,owned=0};check(f.adapter:transactFields(token,0,true));eq(#f.events,2)
    end
    local f=fixture();local token=f.bind();f.tupleHook=function()f.port.cancelled=true end;f.reset()
    check(not f.adapter:transactFields(token,241,false));eq(#f.events,1);f.tupleHook=nil
    check(f.adapter:transactFields(token,0,true));eq(#f.events,2)
end)
test('only an admitted native release mints the exact empty field ledger acknowledgment',function()
    local f=fixture();local token=f.bind();f.tupleReply={ok=false,reason='no setter attempted',owned=0};f.reset()
    local ok,why,owned,empty=f.adapter:transactFields(token,241,false)
    check(not ok);eq(why,'no setter attempted');eq(owned,0);check(empty~=true,'failed arm is not a release acknowledgment');eq(#f.events,1)
    check(not f.adapter:transactFields(token,242,false));eq(#f.events,1,'ordinary failure stays revoked')
    f.port.cancelled=true;f.port.ordinaryAllowed=false;f.tupleReply={ok=false,reason='stale component; empty ledger',owned=0}
    ok,why,owned,empty=f.adapter:transactFields(token,0,true)
    check(not ok);eq(why,'stale component; empty ledger');eq(owned,0);eq(empty,true)
    eq(#f.events,2);eq(f.events[2].args[3],'release','release must actually dispatch despite ordinary cancellation')
    check(token.ordinaryRevoked,'empty acknowledgment cannot revive ordinary authority')
    eq(f.fieldWrites,0);eq(f.materialWrites,0)
end)
test('malformed nonzero and outer rejected tuple replies cannot acknowledge an empty ledger',function()
    local cases={{}, {ok=false}, {ok='false',owned=0}, {ok=false,owned='0'}, {ok=false,owned=-1},
        {ok=false,owned=.5}, {ok=false,owned=8}, {ok=false,owned=0/0}, {ok=true,owned=7}, false, 0}
    for owned=1,7 do cases[#cases+1]={ok=false,reason='native field intent remains',owned=owned}end
    for index,reply in ipairs(cases)do
        local f=fixture();local token=f.bind();f.tupleReplySet=true;f.tupleReply=reply;f.reset()
        local ok,_,_,empty=f.adapter:transactFields(token,0,true)
        check(not ok,'invalid/nonzero release case '..index);check(empty~=true,'invalid/nonzero case '..index..' cannot grant proof');eq(#f.events,1)
    end
    for _,kind in ipairs({'missing','outerFalseZero','rejected','throw'})do
        local f=fixture();local token=f.bind();f.reset()
        if kind=='missing'then f.tupleReplySet=true
        elseif kind=='outerFalseZero'then local dispatch=f.dispatch;f.port=Native.new(function(op,...)
            if op=='componentFields'then return false,0 end;return dispatch(op,...)end)
            check(f.port:setScope(f.scope));f.port.ordinaryAllowed=true
            f.adapter=f.port:componentAdapter('generation-1',f.adapterScope);token=assert(f.adapter:bind(f.record));f.reset()
        elseif kind=='rejected'then f.rejectComponent=true
        else f.tupleHook=function()error('release reply lost')end end
        local ok,_,_,empty=f.adapter:transactFields(token,0,true)
        check(not ok);check(empty~=true,kind..' cannot grant proof')
    end
end)
test('release acknowledgment requires local admission both before and after the RPC',function()
    for _,when in ipairs({'before','after'})do for _,kind in ipairs({'epoch','profile','detach','abandon','retire'})do
        local f=fixture();local token=f.bind();f.tupleReply={ok=false,reason='empty',owned=0}
        local function revoke()
            if kind=='detach'then f.port:detach()
            elseif kind=='abandon'then f.adapter.abandoned=true
            elseif kind=='retire'then token.retired=true
            else local changed=copy(f.scope);changed[kind=='epoch'and'epoch'or'targetProfile']='changed';check(f.port:setScope(changed))end
        end
        if when=='before'then revoke()else f.tupleHook=revoke end;f.reset()
        local ok,_,_,empty=f.adapter:transactFields(token,0,true)
        check(not ok);check(empty~=true,when..' '..kind..' loss cannot grant proof');eq(#f.events,when=='before'and 0 or 1)
    end end
end)
test('generic false zero and cancelled arm paths never mint a release acknowledgment',function()
    local f=fixture();local token=f.bind();f.port.cancelled=true;f.reset()
    local ok,_,_,empty=f.adapter:transactFields(token,241,false)
    check(not ok);check(empty~=true);eq(#f.events,0,'cancelled arm does not dispatch')
    local scope=f.adapterScope;local generic=Generic.new(f.port:boundary('generation-1'),scope)
    check(generic.transactFields==nil,'generic adapter cannot mint the private proof')
end)
test('material getter uses one guarded read plus identity only for a new handle',function()
    local f=fixture();local token=f.bind();f.reset();local ok,material=f.adapter:getMaterial(token,0,false)
    check(ok and material);eq(#f.events,2);eq(f.count('componentInvoke'),1);eq(f.count('identityCandidate'),1)
    eq(f.events[1].args[3],'GetMaterial');eq(f.count('componentCurrent'),0);eq(f.count('contextCurrent'),0)
    f.reset();local again,same=f.adapter:getMaterial(token,0,false);check(again);eq(same,material);eq(#f.events,1);eq(f.events[1].args[3],'GetMaterial')
end)
test('null material getter does not invent an identity RPC or retention object',function()
    local f=fixture();local token=f.bind();f.mesh.materials[0]=nil;f.reset();local ok,material=f.adapter:getMaterial(token,0,false)
    check(ok and material and material.null);eq(#f.events,1);eq(f.count('identityCandidate'),0)
end)
test('material current uses one identity RPC and replacement retains exact ticket binding',function()
    local f=fixture();local token=f.bind();local original,encoder,ticket=f.materials(token)
    f.reset();check(f.adapter:materialCurrent(encoder));eq(#f.events,1);eq(f.events[1].op,'identityCurrent')
    f.reset();check(f.adapter:replaceMaterial(token,0,original,encoder,false,ticket,original))
    eq(#f.events,1);eq(f.events[1].op,'componentReplaceMaterial');eq(f.materialWrites,1);eq(f.retentionCalls.verify,0,'native transaction owns closing binding proof')
    eq(f.mesh.materials[0],f.encoder)
end)
test('missing or malformed native token and root proof cannot bind',function()
    for index,change in ipairs({
        function(record)record.ownership.nativeToken=nil end,function(record)record.ownership.nativeToken=''end,
        function(record)record.ownership.root=nil end,function(record)record.ownership.rootToken=nil end,
        function(record)record.ownership.rootToken=''end,
    })do local f=fixture();local record={mesh=f.mesh,ownership={}};for key,value in pairs(f.record.ownership)do record.ownership[key]=value end
        change(record);f.reset();check(not f.adapter:bind(record),'malformed proof case '..index..' must not bind');eq(f.count('componentReplaceField')+f.count('componentReplaceMaterial'),0)
    end
end)
test('native token rejection and foreign adapter tokens fail without setters',function()
    local f=fixture();f.rejectComponent=true;f.reset();check(not f.adapter:bind(f.record));eq(f.count('componentCurrent'),1)
    local a,b=fixture(),fixture();local token=a.bind();b.reset();check(not b.adapter:readField(token,'CustomDepthStencilValue',false));eq(#b.events,0)
end)
test('missing scope and stale epoch or profile cannot authorize field operations',function()
    for _,kind in ipairs({'missing','epoch','profile'})do local f=fixture();local token=f.bind()
        if kind=='missing'then f.port:detach()else local changed=copy(f.scope);changed[kind=='epoch'and'epoch'or'targetProfile']='changed';check(f.port:setScope(changed))end
        f.reset();check(not f.adapter:readField(token,'CustomDepthStencilValue',false));check(#f.events<=1)
        check(not f.adapter:replaceField(token,'CustomDepthStencilValue',18,241,false));eq(f.fieldWrites,0)
    end
end)
test('cancelled ordinary field writes remain blocked while restoration is allowed',function()
    local f=fixture();local token=f.bind();f.port.cancelled=true;f.port.ordinaryAllowed=false;f.reset()
    check(not f.adapter:replaceField(token,'bRenderCustomDepth',false,true,false));eq(f.fieldWrites,0);eq(#f.events,0)
    check(f.adapter:replaceField(token,'bRenderCustomDepth',false,true,true));eq(f.fieldWrites,1);eq(#f.events,1);eq(f.events[1].args[6],true)
end)
test('cancelled ordinary material writes remain blocked while exact original restoration is allowed',function()
    local f=fixture();local token=f.bind();local original,encoder,ticket=f.materials(token);f.mesh.materials[0]=f.encoder
    f.port.cancelled=true;f.port.ordinaryAllowed=false;f.reset()
    check(not f.adapter:replaceMaterial(token,0,encoder,original,false,ticket,original));eq(f.materialWrites,0);eq(#f.events,0)
    check(f.adapter:replaceMaterial(token,0,encoder,original,true,ticket,original));eq(f.materialWrites,1);eq(#f.events,1);eq(f.mesh.materials[0],f.original)
end)
test('unknown field setter outcomes fail closed without an internal second setter',function()
    for _,kind in ipairs({'throw','missing'})do local f=fixture();local token=f.bind();f.unknownField=kind;f.reset()
        check(not f.adapter:replaceField(token,'bRenderCustomDepth',false,true,false));eq(f.fieldWrites,1);eq(f.count('componentReplaceField'),1);eq(#f.events,1)
        f.reset();check(not f.adapter:replaceField(token,'bRenderCustomDepth',false,true,false));eq(f.fieldWrites,1);eq(#f.events,0)
    end
end)
test('unknown material setter outcomes fail closed without an internal second setter',function()
    for _,kind in ipairs({'throw','missing'})do local f=fixture();local token=f.bind();local original,encoder,ticket=f.materials(token);f.unknownMaterial=kind;f.reset()
        check(not f.adapter:replaceMaterial(token,0,original,encoder,false,ticket,original));eq(f.materialWrites,1);eq(f.count('componentReplaceMaterial'),1);eq(#f.events,1)
        f.reset();check(not f.adapter:replaceMaterial(token,0,original,encoder,false,ticket,original));eq(f.materialWrites,1);eq(#f.events,0)
    end
end)
test('invalid field values slots and unowned original tickets never reach setters',function()
    local f=fixture();local token=f.bind();local original,encoder=f.materials(token);f.reset()
    check(not f.adapter:replaceField(token,'CustomDepthStencilValue',18,256,false))
    check(not f.adapter:replaceField(token,'CustomDepthStencilWriteMask',4,255,false))
    check(not f.adapter:readField(token,'ArbitraryField',false));check(not f.adapter:getMaterial(token,-1,false));check(not f.adapter:getMaterial(token,128,false))
    check(not f.adapter:replaceMaterial(token,0,original,encoder,false,{},original));eq(#f.events,0)
end)
test('exact repeated assignment verifies ticket and current material without a second ordinary setter',function()
    local f=fixture();local token=f.bind();local original,encoder,ticket=f.materials(token)
    check(f.adapter:replaceMaterial(token,0,original,encoder,false,ticket,original));eq(f.materialWrites,1);check(f.nativeOwned[0])
    local verified=f.retentionCalls.verify;f.reset()
    check(f.adapter:replaceMaterial(token,0,encoder,encoder,false,ticket,original))
    eq(f.retentionCalls.verify,verified+1,'no-op must freshly verify its original claim')
    eq(f.count('componentReplaceMaterial'),0);eq(f.count('componentInvoke'),1);eq(f.events[1].args[3],'GetMaterial')
    eq(#f.events,1,'fixture retention verification is pure Lua; production Pool adds its three guarded RPCs')
    eq(f.materialWrites,1);eq(f.mesh.materials[0],f.encoder)
end)
test('an already marked slot or an unknown first write cannot mint no-op authority',function()
    for _,kind in ipairs({'noMemo','unknownWrite'})do
        local f=fixture();local token=f.bind();local original,encoder,ticket=f.materials(token)
        if kind=='noMemo'then f.mesh.materials[0]=f.encoder;f.nativeOwned[0]=true
        else f.unknownMaterial='missing';check(not f.adapter:replaceMaterial(token,0,original,encoder,false,ticket,original));f.unknownMaterial=nil end
        local writes=f.materialWrites;f.reset();check(not f.adapter:replaceMaterial(token,0,encoder,encoder,false,ticket,original))
        eq(f.materialWrites,writes);check(f.count('componentReplaceMaterial')<=1,'no authority may trigger an internal setter retry')
    end
end)
test('changed claim ticket or native binding cannot reuse a prior assignment memo',function()
    for _,kind in ipairs({'ticket','index','nativeTicket','lostClaim'})do
        local f=fixture();local token=f.bind();local original,encoder,ticket=f.materials(token)
        check(f.adapter:replaceMaterial(token,0,original,encoder,false,ticket,original))
        if kind=='ticket'then local held;ticket,held=f.adapter:retain(original);check(ticket and held)
        elseif kind=='index'then f.bindingIndexDelta=1
        elseif kind=='nativeTicket'then f.bindingTicketSuffix='-changed'
        else f.retentionVerifyOK=false end
        f.reset();check(not f.adapter:replaceMaterial(token,0,encoder,encoder,false,ticket,original))
        eq(f.materialWrites,1,'changed claim/binding never authorizes another actual setter')
    end
end)
test('source drift stale material or failed fresh read cannot report a verified no-op',function()
    for _,kind in ipairs({'source','stale','readFailure'})do
        local f=fixture();local token=f.bind();local original,encoder,ticket=f.materials(token)
        check(f.adapter:replaceMaterial(token,0,original,encoder,false,ticket,original))
        if kind=='source'then f.mesh.materials[0]=f.object('foreign-outfit')
        elseif kind=='stale'then f.encoder.alive=false
        else f.materialReadFail=true end
        local verified=f.retentionCalls.verify;f.reset();check(not f.adapter:replaceMaterial(token,0,encoder,encoder,false,ticket,original))
        eq(f.retentionCalls.verify,verified+1);eq(f.count('componentReplaceMaterial'),0);eq(f.materialWrites,1)
    end
end)
test('no-op requires the memoized desired material to remain an owned sensor',function()
    local f=fixture();local token=f.bind();local original,encoder,ticket=f.materials(token)
    check(f.adapter:replaceMaterial(token,0,original,encoder,false,ticket,original));f.adapter.sensors[encoder]=nil;f.reset()
    check(not f.adapter:replaceMaterial(token,0,encoder,encoder,false,ticket,original));eq(f.materialWrites,1)
end)
test('successful original restoration clears the old assignment memo',function()
    local f=fixture();local token=f.bind();local original,encoder,ticket=f.materials(token)
    check(f.adapter:replaceMaterial(token,0,original,encoder,false,ticket,original))
    check(f.adapter:replaceMaterial(token,0,encoder,original,true,ticket,original));eq(f.mesh.materials[0],f.original);eq(f.materialWrites,2)
    -- A later native-owned state without another successful adapter write must
    -- not inherit the cleared private memo, even with the same strict handles.
    f.mesh.materials[0]=f.encoder;f.nativeOwned[0]=true;f.reset()
    check(not f.adapter:replaceMaterial(token,0,encoder,encoder,false,ticket,original));eq(f.materialWrites,2)
    check(f.count('componentReplaceMaterial')<=1,'cleared memo must reject without any internal setter retry')
end)
test('JSON-shaped coarse flags leave the generic adapter on its original guarded path',function()
    local f=fixture();local scope=f.adapterScope;scope.nativeCoarse=true;scope.coarse=true;scope.nativeVerified=true
    scope.reflection.nativeCoarse=true;scope.reflection.coarse=true;local boundary=f.port:boundary('generation-1');boundary.nativeCoarse=true
    local generic=Generic.new(boundary,scope);check(generic.available);local token=assert(generic:bind(f.record));f.reset()
    local ok,value=generic:readField(token,'CustomDepthStencilValue',false);check(ok);eq(value,18)
    eq(#f.events,7);eq(f.count('contextCurrent'),4);eq(f.count('componentCurrent'),2);eq(f.count('componentRead'),1)
end)
test('actual cooperative backend first slot stays below40 RPCs with fresh capture and all stencil writes',function()
    local path=here..'thermal_backend_test.lua'
    local file=assert(io.open(path,'rb'));local source=file:read('*a');file:close()
    source=source:sub(1,assert(source:find('local passed=0',1,true))-1)..'\nreturn fixture'
    local make=assert(load(source,'@'..path))()
    local f=make(true);f.active();local native=f.record(1,'native-root')
    local record={mesh=native.mesh,ownership={identity=native.ownership.identity,owner=native.ownership.owner,root='lua-root',path={}}}
    check(f.backend:offer(record,0,'skin'));f.events={};local pumps,zero=0,0
    for _=1,1000 do
        local before=#f.events;f.step();pumps=pumps+1;if #f.events==before then zero=zero+1 end
        local status=f.backend:status();if status.assignedSlots==1 and not status.logicalPhasePending then break end
    end
    eq(f.backend:status().assignedSlots,1);eq(#f.events,35);eq(pumps,38);eq(zero,3)
    eq(f.count('contextCurrent'),0);eq(f.count('componentCurrent'),2);eq(f.count('componentCapture'),1)
    eq(f.count('componentReplaceField'),3);eq(f.count('componentReplaceMaterial'),1)
    eq(f.count('materialCreateAndHold'),1);eq(f.count('materialConfigure'),1)
    print('TRACE firstslot35RPC/38pumps including1camera;34RPC/37pumps excludingcamera; generic baseline194RPC/197pumps')
end)
test('only current canonical failed owned release can expose inert native retry permission',function()
    for _,kind in ipairs({'release','arm','empty','malformed','unknown','scope'})do
        local f=fixture();local token=f.bind();f.tupleReply={ok=false,reason='component_field:status=9;host=0',owned=3,retryable=true}
        if kind=='empty'then f.tupleReply.owned=0 end
        if kind=='malformed'then f.tupleReply.retryable=1 end
        if kind=='unknown'then f.tupleReply=nil;f.tupleReplySet=true end
        if kind=='scope'then f.tupleHook=function()f.scope.epoch='foreign' end end
        local ok,_,owned,empty,retry=f.adapter:transactFields(token,kind=='arm'and 241 or 0,kind~='arm')
        check(not ok)
        if kind=='release'then eq(owned,3);check(retry==true and not empty)
        else check(not retry,'ordinary empty malformed unknown or scope loss cannot authorize recovery scheduling')end
        if kind=='empty'then check(empty==true,'existing empty-ledger acknowledgment remains independent')end
    end
end)
local function batchFixture(count)
    local f=fixture();f.adapterScope.fieldOnly=true;f.adapter=f.port:componentAdapter('generation-1',f.adapterScope)
    local manager={};check(f.adapter:claimRetention(manager,'batch-cohort'));local tokens={}
    for index=1,count do
        local mesh=f.object('mesh-'..index);local owner=f.object('owner-'..index)
        local proof={identity=f.identity(mesh),owner=f.identity(owner),root='batch-root',rootToken='batch-root',world='world-1',path={},nativeToken='component-'..mesh.address}
        f.proofs[proof.nativeToken]=proof;tokens[index]=assert(f.adapter:bind({mesh=mesh,ownership=proof}))
        check(f.adapter:claim(tokens[index],manager))
    end
    f.reset();return f,tokens,manager
end

test('private batch adapter validates complete prefix before adopting exact native release retirements',function()
    local f,tokens,owner=batchFixture(5)
    local result=assert(f.adapter:transactFieldsBatch(tokens,0,true))
    eq(result.consumed,3);check(result.deferred and #result.items==3);eq(f.count('componentFieldsBatch'),1)
    for index=1,3 do check(f.adapter:releaseClaim(tokens[index],owner,true))end
    eq(f.count('componentRetire'),0,'valid exact native retirement receipts do not need another RPC')
    check(not tokens[4].ordinaryRevoked and not tokens[5].ordinaryRevoked,'unconsumed suffix receives no failure or retirement')
    tokens[4].batchRetired=true;check(f.adapter:releaseClaim(tokens[4],owner,true));eq(f.count('componentRetire'),1,'public token fields cannot forge the private ACK')
end)

test('malformed truncated repeated reordered and contradictory batch replies grant no retirement receipt',function()
    for _,fault in ipairs({'count','truncated','hole','order','duplicate','handle','owned','retiredOwned','changed','fallback','reason','metatable','missingDeferred'})do
        local f,tokens,owner=batchFixture(3);local result={consumed=3,items={},deferred=false}
        for index=1,3 do result.items[index]={handle=tokens[index].ownership.nativeToken,ok=true,reason='verified',owned=0,changed=true,retired=true,fallback=false}end
        if fault=='count'then result.consumed=4 elseif fault=='truncated'then result.items[3]=nil
        elseif fault=='hole'then result.items[2]=nil elseif fault=='order'then result.items[1],result.items[2]=result.items[2],result.items[1]
        elseif fault=='duplicate'then result.items[2]=result.items[1] elseif fault=='handle'then result.items[3].handle='foreign'
        elseif fault=='owned'then result.items[3].owned=8 elseif fault=='retiredOwned'then result.items[3].owned=1
        elseif fault=='changed'then result.items[3].changed=1 elseif fault=='fallback'then result.items[3].fallback=true
        elseif fault=='reason'then result.items[3].reason=string.rep('x',257)elseif fault=='metatable'then setmetatable(result.items[3],{})
        else result.deferred=nil end
        f.batchReplySet=true;f.batchReply=result
        check(not f.adapter:transactFieldsBatch(tokens,0,true),fault)
        check(f.adapter:releaseClaim(tokens[1],owner,true));eq(f.count('componentRetire'),1,'no partial adoption before malformed suffix: '..fault)
    end
end)

test('batch retirement cannot survive a replaced or mutated same-epoch selected view tuple',function()
    for _,field in ipairs({'camera','actor','world','epoch','targetProfile'})do
        for _,change in ipairs({'replace','mutate'})do
            local f,tokens=batchFixture(2);f.scope.camera=1;f.scope.actor=2;f.scope.world=3
            f.batchHook=function()
                if change=='mutate'then f.scope[field]=field=='epoch'and'foreign'or field=='targetProfile'and'foreign'or 99
                else local fresh={};for key,value in pairs(f.scope)do fresh[key]=value end;fresh[field]=field=='epoch'and'foreign'or field=='targetProfile'and'foreign'or 99;check(f.port:setScope(fresh))end
            end
            check(not f.adapter:transactFieldsBatch(tokens,0,true),field..' '..change)
        end
    end
end)

test('zero-consumed batch and explicit deep-path fallback preserve ordinary candidate authority',function()
    local f,tokens=batchFixture(2);f.batchReplySet=true;f.batchReply={consumed=0,items={},deferred=true}
    local empty=assert(f.adapter:transactFieldsBatch(tokens,242,false));eq(empty.consumed,0)
    check(not tokens[1].ordinaryRevoked and not tokens[2].ordinaryRevoked)
    f.batchReply={consumed=1,items={{handle=tokens[1].ownership.nativeToken,ok=false,reason='ordinary path required',owned=0,changed=false,retired=false,fallback=true}},deferred=true}
    local fallback=assert(f.adapter:transactFieldsBatch(tokens,242,false));check(fallback.items[1].fallback)
    check(not tokens[1].ordinaryRevoked and not tokens[2].ordinaryRevoked)
    check(f.adapter:transactFields(tokens[1],242,false));eq(f.count('componentFields'),1)
end)

test('private refresh capability gates exact serial and batch action without revoking a healthy old adapter',function()
    for _,enabled in ipairs({false,true})do
        local f=fixture();f.adapterScope.fieldOnly=true;f.adapterScope.componentRenderRefresh=enabled
        f.adapter=f.port:componentAdapter('generation-1',f.adapterScope)
        local record=assert(f.port:capture('generation-1',f.record));local token=assert(f.adapter:bind(record));f.reset()
        check(not f.adapter:transactFields(token,242,false,'true'))
        check(not f.adapter:transactFieldsBatch({token},242,true,true));eq(#f.events,0)
        if enabled then
            check(f.adapter:transactFields(token,242,false,true));eq(f.events[1].args[3],'refresh')
            check(f.adapter:transactFieldsBatch({token},242,false,true));eq(f.events[2].args[2],'refresh')
        else
            check(not f.adapter:transactFields(token,242,false,true))
            check(not f.adapter:transactFieldsBatch({token},242,false,true));eq(#f.events,0)
            check(not token.ordinaryRevoked,'unsupported optional scheduling cannot poison the ordinary field lease')
            check(f.adapter:transactFields(token,242,false));eq(f.events[1].args[3],'arm')
        end
    end
end)
print('PASS '..passed..' native component adapter contracts (injected only; no native target execution)')
