-- Finite STRING512 transport only. No hooks/files/automatic activation. Native
-- Host/Service independently validates every candidate and owns all authority.
local M={MAX_INPUT=512,MAX_OUTPUT=4096}
local NULL={}
local function decode(text)
    if type(text)~='string'or #text>M.MAX_OUTPUT or text:find('\0',1,true)then return nil,'reply bound'end
    local at,nodes,counts=1,0,{};local value
    local function space()while text:sub(at,at):match('%s')do at=at+1 end end
    local function stringValue()
        if text:sub(at,at)~='"'then error('string')end;at=at+1;local out={};local start=at
        while at<=#text do
            local c=text:sub(at,at);local b=c:byte()
            if c=='"'then out[#out+1]=text:sub(start,at-1);at=at+1;return table.concat(out)end
            if b<32 or b>126 then error('ASCII')end
            if c=='\\'then
                out[#out+1]=text:sub(start,at-1);at=at+1;local escape=text:sub(at,at)
                if escape~='"'and escape~='\\'and escape~='/'then error('escape')end
                out[#out+1]=escape;at=at+1;start=at
            else at=at+1 end
        end;error('unterminated')
    end
    value=function(depth)
        if depth>16 then error('depth')end;nodes=nodes+1;if nodes>1024 then error('nodes')end
        space();local c=text:sub(at,at)
        if c=='"'then return stringValue()end
        if c=='{'then
            at=at+1;space();local t,keys={},{};if text:sub(at,at)=='}'then at=at+1;return t end
            while true do
                space();local key=stringValue();if keys[key]then error('duplicate key')end;keys[key]=true;space()
                if text:sub(at,at)~=':'then error('colon')end;at=at+1;t[key]=value(depth+1);space()
                c=text:sub(at,at);at=at+1;if c=='}'then return t elseif c~=','then error('object')end
            end
        end
        if c=='['then
            at=at+1;space();local t,n={},0;if text:sub(at,at)==']'then at=at+1;counts[t]=0;return t end
            while true do n=n+1;t[n]=value(depth+1);space();c=text:sub(at,at);at=at+1
                if c==']'then counts[t]=n;return t elseif c~=','then error('array')end
            end
        end
        for _,p in ipairs({{'true',true},{'false',false},{'null',NULL}})do
            if text:sub(at,at+#p[1]-1)==p[1]then at=at+#p[1];return p[2]end
        end
        local number=text:sub(at):match('^-?%d+');if not number or number:match('^-?0%d')then error('integer')end
        at=at+#number;local v=tonumber(number);if not v or v~=v or math.abs(v)>9007199254740991 then error('integer bound')end;return v
    end
    local ok,result=pcall(value,0);if not ok then return nil,'invalid JSON'end;space();if at~=#text+1 then return nil,'trailing JSON'end
    return result,counts
end
local function token(v)
    return type(v)=='string'and #v>=1 and #v<=128 and not v:find('[%s"\\]')and not v:find('[^\033-\126]')and v or nil
end
local function integer(v,lo,hi)
    if type(v)~='number'or v~=v or v%1~=0 or v<lo or v>hi then return nil end;return string.format('%.0f',v)
end
local function boolean(v)if type(v)~='boolean'then return nil end;return v and'1'or'0'end
local function address(v)
    if type(v)=='string'then if not v:match('^[0-9a-fA-F]+$')or #v>12 then return nil end;v=tonumber(v,16)end
    if not integer(v,0x10000,0x7fffffffffff)or v%8~=0 then return nil end;return string.format('%x',v)
end
local function candidate(v)
    if type(v)=='number'or type(v)=='string'then return address(v)end
    local ok,result=pcall(function()return v:GetAddress()end);return ok and address(result)or nil
end
local function handle(v,nullable)
    if v==nil and nullable then return'-'end
    if type(v)=='string'and(#v==17 and v:match('^[ocr][0-9a-f]+$')or v=='@system')then return token(v)end
    return nil
end
local function desc(v)return type(v)=='table'and token(v.key)or nil end
local function proof(v)return type(v)=='table'and token(v.generation),type(v)=='table'and token(v.rootLease)end
local fields={bRenderCustomDepth=true,CustomDepthStencilValue=true,CustomDepthStencilWriteMask=true}
local methods={GetNumMaterials=true,GetMaterial=true,GetConsoleVariableIntValue=true}
local cameras={stage=true,activate=true,verify=true,remove=true}
local function clean(v)
    if v==NULL then return nil end;if type(v)~='table'then return v end
    for k,x in pairs(v)do v[k]=clean(x)end
    local mask=v.stencilMask
    if type(mask)=='table'and type(mask.validValues)=='table'then
        local values={};for k,x in pairs(mask.validValues)do
            if type(k)~='string'or not(k=='0'or k:match('^[1-9]%d*$'))or tonumber(k)>255 or x~=true or values[tonumber(k)]then return nil end
            values[tonumber(k)]=true
        end;mask.validValues=values
    end
    return v
end
function M.normalizeScope(value)
    if type(value)~='table'then return nil end
    local epoch=type(value.epoch)=='string'and value.epoch or integer(value.epoch,1,9007199254740991)
    if not token(epoch)then return nil end
    local out={};for k,v in pairs(value)do out[k]=v end;out.epoch=epoch;return out
end
function M.new(native,extractScope)
    assert(type(native)=='function'and type(extractScope)=='function','native RPC and private scope extractor required')
    local nonce,seq,generation,busy,poisoned=nil,0,nil,false,false
    local self={}
    local restoreRetryHints=setmetatable({},{__mode='k'})
    function self:isRestoreRetryHint(hint,op,value,a)
        if type(hint)~='table'then return false end
        local saved=restoreRetryHints[hint];restoreRetryHints[hint]=nil
        if not saved or poisoned or saved.op~=op or saved.scope~=value or saved.generation~=generation
            or type(a)~='table'or a[1]~=generation then return false end
        local tail
        if op=='componentFields'and a.n==4 and a[3]=='release'and a[4]==0 and type(a[2])=='string'then tail=a[2]..' release 0'
        elseif op=='componentFieldsBatch'and a.n==4 and a[2]=='release'and a[3]==0
            and type(a[4])=='table'and getmetatable(a[4])==nil then
            if #a[4]<1 or #a[4]>8 then return false end
            for key in pairs(a[4])do if type(key)~='number'or key%1~=0 or key<1 or key>#a[4]then return false end end
            local handles={};for index=1,#a[4]do if type(a[4][index])~='string'then return false end;handles[index]=a[4][index]end
            tail='release 0 '..#handles..' '..table.concat(handles,' ')
        end
        return tail==saved.tail
    end
    local function scope(value)
        local ok,c,a,w=pcall(extractScope,value)
        if not ok then return nil end;c,a,w=address(c),address(a),address(w)
        local epoch=type(value)=='table'and(type(value.epoch)=='string'and value.epoch or integer(value.epoch,1,9007199254740991))
        if not c or not a or not w or not token(epoch)then return nil end
        return {epoch=epoch,camera=c,actor=a,world=w}
    end
    local function exchange(request,sequence,hello)
        if #request>M.MAX_INPUT then return nil,'request bound'end
        local result=table.pack(pcall(native,request))
        if result.n~=2 or result[1]~=true then poisoned=true;return nil,'native call/output uncertain'end
        local reply,counts=decode(result[2]);local n=type(reply)=='table'and type(reply.result)=='table'and counts[reply.result]
        if not n or n>4 or type(reply.nonce)~='string'or #reply.nonce~=32 or not reply.nonce:match('^[0-9a-f]+$')
            or reply.seq~=sequence or not hello and reply.nonce~=nonce then poisoned=true;return nil,'reply session/shape'end
        for key in pairs(reply)do if key~='nonce'and key~='seq'and key~='result'then poisoned=true;return nil,'reply envelope'end end
        if hello then
            if n~=1 or reply.result[1]~=true then poisoned=true;return nil,'hello rejected'end
            nonce=reply.nonce;return true
        end
        local values={};for i=1,n do values[i]=clean(reply.result[i])end
        return true,values,n
    end
    function self:hello(value)
        if busy then poisoned=true;return false,'reentry'end
        if poisoned or nonce then return false,'closed/already initialized'end
        busy=true
        if not scope(value)or poisoned then busy=false;return false,'outside private scope/reentry'end
        local ok,why=exchange('ZTW1 HELLO',0,true);busy=false;return ok==true and not poisoned,why
    end
    local function dispatch(op,value,...)
        if poisoned or not nonce then return nil,'handshake required/closed'end
        local s=scope(value);if not s or poisoned then return nil,'outside private scope/reentry'end
        local a=table.pack(...);local args={};local nextGeneration=generation
        local function put(...)local p=table.pack(...);for i=1,p.n do if p[i]==nil then return false end;args[#args+1]=p[i]end;return true end
        local function gen()return type(a[1])=='string'and a[1]==generation end
        local valid=false
        if op=='generationBegin'and a.n==1 then nextGeneration=token(a[1]);valid=nextGeneration~=nil and(not generation or nextGeneration==generation)
        elseif op=='generationPrepare'and a.n==1 and gen()then valid=true
        elseif(op=='generationQuarantine'or op=='quarantineReclaim')and a.n==1 and gen()then valid=true
        elseif(op=='componentRetire'or op=='componentSettleExtinct')and a.n==2 and gen()and type(a[2])=='string'and a[2]:sub(1,1)=='c'then valid=put(handle(a[2]))
        elseif(op=='contextCurrent'or op=='holderSnapshot')and a.n==0 then valid=generation~=nil
        elseif(op=='materialCandidate'or op=='identityCandidate')and a.n==1 then valid=put(handle(a[1]))
        elseif op=='identityCurrent'and a.n==2 and type(a[1])=='table'then
            local id=a[1];valid=put(handle(a[2]),address(id.address),address(id.class),type(id.name)=='string'and #id.name==16 and id.name:match('^[0-9a-f]+$')and id.name,integer(id.serial,1,2147483647))
        elseif op=='holderTransact'and a.n==6 then
            local generationProof,lease=proof(a[1]);local operation=a[3]
            local object=type(a[5])=='table'and a[5].object or nil
            valid=(operation=='hold'or operation=='verify'or operation=='clear')and put(integer(a[2],1,2177),operation,desc(a[4]),handle(object,nil==a[5]),a[6]==nil and'-'or token(a[6]),'-',generationProof,lease)
        elseif op=='materialCreateAndHold'and a.n==3 and type(a[3])=='table'then
            local g,p=proof(a[1]);local spec=a[3];local kind=spec.kind
            valid=(kind=='compositor'or kind=='encoder')and put(integer(a[2],2049,2177),kind,kind=='encoder'and({skin=true,clothing=true,gear=true,metal=true})[spec.tier]and spec.tier or kind=='compositor'and'-',kind=='encoder'and handle(spec.rootToken)or'-','-',g,p)
        elseif(op=='materialConfigure'or op=='neutralizeEncoder')and a.n==2 and gen()then valid=put(handle(a[2]))
        elseif op=='componentCapture'and a.n==2 and gen()and type(a[2])=='table'then valid=put(candidate(a[2].component),candidate(a[2].owner))
        elseif op=='componentCaptureBatch'and a.n==2 and gen()and type(a[2])=='table'and getmetatable(a[2])==nil then
            local count=#a[2];local values={tostring(count)};local seen={};valid=count>=1 and count<=8
            for key in pairs(a[2])do if type(key)~='number'or key%1~=0 or key<1 or key>count then valid=false end end
            if valid then for index=1,count do
                local row=rawget(a[2],index)
                if type(row)~='table'or getmetatable(row)~=nil then valid=false;break end
                local component,owner=candidate(rawget(row,'component')),candidate(rawget(row,'owner'))
                if not component or not owner or seen[component]then valid=false;break end
                seen[component]=true;values[#values+1]=component;values[#values+1]=owner
            end end
            if valid then valid=put(table.unpack(values))end
        elseif op=='componentCurrent'and a.n==3 and gen()then valid=put(handle(a[2]),boolean(a[3]))
        elseif op=='componentRead'and a.n==3 and gen()and fields[a[3]]then valid=put(handle(a[2]),a[3])
        elseif op=='componentFields'and a.n==4 and gen()and(a[3]=='arm'or a[3]=='refresh'or a[3]=='release')then
            local tag=a[3]~='release'and integer(a[4],241,244)or nil
            if a[3]=='release'then tag=a[4]==0 and'0'or nil end
            valid=put(handle(a[2]),a[3],tag)
        elseif op=='componentFieldsBatch'and a.n==4 and gen()
            and(a[2]=='arm'or a[2]=='refresh'or a[2]=='release')and type(a[4])=='table'and getmetatable(a[4])==nil then
            local tag=a[2]~='release'and integer(a[3],241,244)or a[2]=='release'and a[3]==0 and'0'or nil
            local count=#a[4];local seen={};local handles={}
            valid=tag~=nil and count>=1 and count<=8
            if valid then
                local keys=0
                for k in pairs(a[4])do
                    keys=keys+1
                    if keys>count or type(k)~='number'or k%1~=0 or k<1 or k>count then valid=false;break end
                end
                for i=1,count do
                    local value=handle(a[4][i])
                    if not value or value:sub(1,1)~='c'or seen[value]then valid=false end
                    if value then seen[value]=true end
                    handles[i]=value
                end
            end
            if valid then valid=put(a[2],tag,tostring(count),table.unpack(handles,1,count))end
        elseif op=='componentInvoke'and(a.n==3 or a.n==4)and gen()and methods[a[3]]then
            local arg=a[3]=='GetMaterial'and integer(a[4],0,127)or a[3]=='GetConsoleVariableIntValue'and a[4]=='r.CustomDepth'and a[4]or a[3]=='GetNumMaterials'and a.n==3 and'-'
            valid=put(handle(a[2]),a[3],arg)
        elseif op=='componentReplaceField'and a.n==6 and gen()and fields[a[3]]then
            local function fieldValue(v)return a[3]=='bRenderCustomDepth'and boolean(v)or integer(v,0,255)end
            valid=put(handle(a[2]),a[3],fieldValue(a[4]),fieldValue(a[5]),boolean(a[6]))
        elseif op=='componentReplaceMaterial'and a.n==7 and gen()and type(a[4])=='table'and type(a[5])=='table'and type(a[7])=='table'then
            local b=a[7];valid=put(handle(a[2]),integer(a[3],0,127),handle(a[4].object,a[4].null),handle(a[5].object,a[5].null),boolean(a[6]),b.null and'0'or integer(b.index,1,2048),b.null and'-'or token(b.nativeTicket),boolean(b.null==true))
        elseif op=='camera'and a.n==4 and gen()and cameras[a[2]]then valid=put(a[2],handle(a[3]),integer(a[4],0,255))
        elseif op=='generationEnd'and a.n==2 and gen()then valid=put(boolean(a[2]))end
        if not valid or not nextGeneration or seq>=9007199254740991 then return nil,'operation/argument schema'end
        local header={'ZTW1',nonce,integer(seq+1,1,9007199254740991),s.epoch,nextGeneration,op,s.camera,s.actor,s.world}
        for _,arg in ipairs(args)do if not token(arg)then return nil,'argument token'end;header[#header+1]=arg end
        local request=table.concat(header,' ');if #request>M.MAX_INPUT then return nil,'request bound'end
        seq=seq+1;generation=nextGeneration;local ok,values,n=exchange(request,seq,false)
        if not ok or poisoned then return nil,values end
        if n==2 and values[1]==false and type(values[2])=='string'and values[2]:match(';host=12$')
            and(op=='componentFields'and a[3]=='release'or op=='componentFieldsBatch'and a[2]=='release')then
            local hint={};restoreRetryHints[hint]={op=op,scope=value,generation=generation,tail=table.concat(args,' ')}
            return false,values[2],hint
        end
        if op=='generationEnd'and values[1]==true or op=='generationQuarantine'and type(values[1])=='table'
            and values[1].closed==true and values[1].quarantined==true and integer(values[1].fieldDebt,1,512)then generation=nil end
        return table.unpack(values,1,n)
    end
    function self:dispatch(op,value,...)
        if busy then poisoned=true;return nil,'reentry'end
        busy=true;local result=table.pack(pcall(dispatch,op,value,...));busy=false
        if not result[1]then poisoned=true;return nil,'marshal exception'end
        return table.unpack(result,2,result.n)
    end
    function self:ready()return nonce~=nil and not poisoned end -- transport only
    return self
end
function M.load(root,extractScope,loader)
    assert(type(root)=='string'and root:match('^%a:[/\\]')and not root:find('\0',1,true),'absolute owned DLL directory required')
    if not root:match('[/\\]$')then root=root..'/'end
    local fn;loader=loader or package.loadlib
    -- M.new calls this only after the private scope extractor succeeded. No
    -- import-time load, filesystem probe, fallback export or activation exists.
    return M.new(function(request)
        if not fn then fn=loader(root..'ZoneFPVNative.dll','zonefpv_thermal_rpc');if type(fn)~='function'then error('native RPC unavailable')end end
        return fn(request)
    end,extractScope)
end
return M
