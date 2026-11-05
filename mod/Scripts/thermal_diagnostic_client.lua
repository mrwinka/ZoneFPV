-- TOOLS ONLY. Explicit caller-owned EngineTick scope; no hook/auto-start/install.
-- Addresses are candidates. This helper grants no current-camera/mutation proof.
local M={MAX_STATUS=65536}
local serial=0
local statuses={opened=true,closed=true,already_open=true,wrong_session=true,wrong_thread=true,
    wrong_sequence=true,query_limit=true,expired_or_closed=true,host_unavailable=true,
    missing_loaded_modules=true,profile_rejected=true,nonce_unavailable=true,game_thread_rejected=true,
    operation_exception=true,invalid_request=true,query_complete=true,host_reply_mismatch=true,runtime_ambiguous=true}
local authority=',"current_camera_authority":"unavailable","engine_tick_attestation":"unavailable_calling_thread_only"'
    ..',"mutation_allowed":false,"target_references_survive_call":false,"host_lifecycle":"fresh_host_per_export"'
local function hex(value)
    return type(value)=='string'and #value>=1 and #value<=16 and value:match('^[0-9a-f]+$')and not value:match('^0+$')
end
function M.parse(text,operation,token,hi,lo,sequence)
    if type(text)~='string'or #text>M.MAX_STATUS or text:find('\0',1,true)then return nil,'invalid_status'end
    local op,id,status,a,b,seq,nextSequence,active,rest=text:match('^{"schema":"ZFPVCG1","operation":"([A-Z]+)","request_id":(%d+),"status":"([a-z_]+)","outer_session_hi":"([0-9a-f]+)","outer_session_lo":"([0-9a-f]+)","outer_sequence":(%d+),"next_sequence":(%d+),"outer_active":(%a+)(.*)$')
    id,seq,nextSequence=tonumber(id),tonumber(seq),tonumber(nextSequence)
    if op~=operation or id~=token or not statuses[status]or not seq or not nextSequence or nextSequence<1 or nextSequence>9
        or active~='true'and active~='false'or not rest or rest:sub(1,#authority)~=authority then return nil,'invalid_status'end
    rest=rest:sub(#authority+1)
    local binding,report=rest:match('^,"binding_status":(%d+),"report":(.*)}\n$')
    if not binding or not report or #binding>10 then return nil,'invalid_status'end
    if hi and(a~=hi or b~=lo)or sequence and seq~=sequence then return nil,'stale_status'end
    if status=='opened'and(not hex(a)or not hex(b)or seq~=0 or nextSequence~=1 or active~='true')then return nil,'invalid_open'end
    if status=='closed'and active~='false'then return nil,'invalid_close'end
    -- Inner JSON is diagnostic data only, returned intact. Do not convert its
    -- metadata snapshots into a signature policy, lease or mutation capability.
    return {status=status,hi=a,lo=b,sequence=seq,nextSequence=nextSequence,active=active=='true',
        bindingStatus=tonumber(binding),report=report,json=text,mutationAllowed=false}
end
local function candidate(value)
    if type(value)=='string'then if #value>12 or not value:match('^[0-9a-fA-F]+$')then return end;value=tonumber(value,16)end
    if type(value)~='number'or value~=value or value%1~=0 or value<0x10000 or value>=0x800000000000 or value%8~=0 then return end
    return string.format('%x',value)
end
function M.new(root,port)
    assert(type(root)=='string'and(root:match('^%a:[/\\]')or root:match('^\\\\'))and not root:find('\0',1,true),'absolute owned DLL directory required')
    assert(type(port)=='table'and type(port.inEngineTick)=='function','explicit private EngineTick scope gate required')
    if not root:match('[/\\]$')then root=root..'/'end
    local load=port.load or package.loadlib
    local function write(path,text)
        if port.write then return port.write(path,text)end
        local file=io.open(path,'wb');if not file then return false end
        local ok=file:write(text);local closed=file:close();return not not(ok and closed)
    end
    local function read(path)
        if port.read then return port.read(path,M.MAX_STATUS+1)end
        local file=io.open(path,'rb');if not file then return end
        local text=file:read(M.MAX_STATUS+1);file:close();return text
    end
    local functions={};local session,sequence,poisoned,busy=nil,1,false,false
    local probing=false
    local self={}
    local function probeBoundary(result)
        -- This runs only after the native QUERY returned and released every
        -- UE host/reference. Output allocation can invoke Lua GC callbacks.
        local evidence={state='unavailable',maxInput=512,mutationAllowed=false,
            echoRoundTrip=false,nulRejected=false,oversizeRejected=false}
        if port.probeStringBoundary~=true then return evidence end
        probing=true
        local ok,observed=pcall(function()
            if not functions.stringProbe then
                functions.stringProbe=load(root..'ZoneFPVNative.dll','zonefpv_thermal_string_probe')
            end
            if type(functions.stringProbe)~='function'then evidence.state='native_unavailable';return evidence end
            local payload='ZFPVL1 '..result.hi..':'..result.lo..':'..result.sequence
            -- Exact result counts distinguish native rejection (zero values)
            -- from one nil value. Stop on the first failed contract; a native
            -- exception or malformed response never authorizes another probe.
            local echo=table.pack(pcall(functions.stringProbe,payload))
            evidence.echoRoundTrip=echo.n==2 and echo[1]==true and type(echo[2])=='string'and echo[2]==payload
            if not evidence.echoRoundTrip then evidence.state='probe_failed';return evidence end
            local nul=table.pack(pcall(functions.stringProbe,'\0'))
            evidence.nulRejected=nul.n==1 and nul[1]==true
            if not evidence.nulRejected then evidence.state='probe_failed';return evidence end
            local large=table.pack(pcall(functions.stringProbe,string.rep('x',513)))
            evidence.oversizeRejected=large.n==1 and large[1]==true
            evidence.state=evidence.echoRoundTrip and evidence.nulRejected and evidence.oversizeRejected
                and 'bounded_string_echo_verified'or'probe_failed'
            return evidence
        end)
        probing=false
        if not ok then evidence.state='probe_exception';return evidence end
        return observed
    end
    local function exchange(operation,tail,expectedSequence)
        if busy then return nil,'reentry'end
        busy=true
        local scopeOK,inScope=pcall(port.inEngineTick)
        if not scopeOK or inScope~=true then busy=false;return nil,'outside_engine_tick'end
        local ok,result,why=pcall(function()
            if not functions[operation]then
                local callable=load(root..'ZoneFPVNative.dll','zonefpv_camera_diagnostic_'..operation:lower())
                if type(callable)~='function'then return nil,'native_unavailable'end
                functions[operation]=callable
            end
            if serial>=9007199254740991 then return nil,'request_limit'end
            serial=serial+1;local token=serial
            -- Mandatory even for OPEN: a Lua reload can restart other state;
            -- failed reset MUST NOT leave an old matching native success.
            if not write(root..'native-camera-diagnostic-status.json','')then return nil,'reset_failed'end
            if not write(root..'native-camera-diagnostic-control.txt','ZFPVCG1 '..operation..' '..token..(tail~=''and(' '..tail)or'')..'\n')then return nil,'request_failed'end
            functions[operation]() -- zero Lua arguments/results; synchronous
            return M.parse(read(root..'native-camera-diagnostic-status.json'),operation,token,
                operation~='OPEN'and session and session.hi or nil,operation~='OPEN'and session and session.lo or nil,expectedSequence)
        end)
        busy=false
        if not ok then return nil,'exchange_exception'end
        return result,why
    end
    function self:open()
        if probing then return nil,'reentry'end
        if session then return nil,'session_exists'end
        local result,why=exchange('OPEN','',0)
        if not result then return nil,why end
        if result.status~='opened'then return nil,result.status end
        session={hi=result.hi,lo=result.lo};sequence=1;poisoned=false;return result
    end
    function self:query(values)
        if probing then return nil,'reentry'end
        if not session or poisoned then return nil,'session_unavailable'end
        if sequence>8 then return nil,'query_limit'end
        if type(values)~='table'then return nil,'invalid_candidates'end
        local camera,actor,world=candidate(values.camera),candidate(values.cameraActor),candidate(values.world)
        if not camera or not actor or not world then return nil,'invalid_candidates'end
        local result,why=exchange('QUERY',session.hi..' '..session.lo..' '..sequence..' '..camera..' '..actor..' '..world,sequence)
        -- Any unconfirmed result may already have consumed the attempt. Never
        -- retry it automatically. Preserve nonce ONLY for explicit CLOSE.
        if not result or result.status~='query_complete'then poisoned=true;return nil,why or(result and result.status)or'unconfirmed_result'end
        if result.nextSequence~=sequence+1 then poisoned=true;return nil,'invalid_sequence'end
        sequence=result.nextSequence
        if port.probeStringBoundary==true then result.luaStringBoundary=probeBoundary(result)end
        return result
    end
    function self:close()
        if probing then return nil,'reentry'end
        if not session then return nil,'session_unavailable'end
        local result,why=exchange('CLOSE',session.hi..' '..session.lo,nil)
        if not result or result.status~='closed'then poisoned=true;return nil,why or(result and result.status)or'unconfirmed_result'end
        session=nil;sequence=1;poisoned=false;return result
    end
    function self:status()return {open=session~=nil,poisoned=poisoned,nextSequence=sequence,mutationAllowed=false}end
    return self
end
return M
