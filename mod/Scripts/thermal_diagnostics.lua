-- Explicit one-shot candidate metadata diagnostic. No material/stencil/camera
-- writes, hooks or periodic trigger polling. Native hosts are per-call only.
local M={TRIGGER='thermal-diagnostics-request.txt',RESULT='thermal-diagnostics-result.json',MAX_RESULT=262144}
local function quoted(value)
    return '"'..tostring(value):gsub('[%z\1-\31\\"]',function(c)
        if c=='"'then return '\\"'elseif c=='\\'then return '\\\\'end
        return string.format('\\u%04x',c:byte())
    end)..'"'
end
local function json(value)
    if type(value)=='string'then return quoted(value)end
    if type(value)=='number'or type(value)=='boolean'then return tostring(value)end
    if type(value)~='table'then return 'null'end
    local keys={};for key in pairs(value)do keys[#keys+1]=key end;table.sort(keys,function(a,b)return tostring(a)<tostring(b)end)
    local fields={};for _,key in ipairs(keys)do fields[#fields+1]=quoted(key)..':'..json(value[key])end
    return '{'..table.concat(fields,',')..'}'
end
local function address(value)return type(value)=='number'and value==value and value%1==0 and value>=0x10000 and value<0x800000000000 and value%8==0 end
local function tickNumber(value)return type(value)=='number'and value==value and value%1==0 and value>=0 and value<9007199254740991 end
-- Fixed diagnostic vocabulary, never taken from native JSON or a request file.
local assets={
    {key='compositor',path='/ZoneFPVThermal/Thermal/M_PP_ThermalComposite.M_PP_ThermalComposite'},
    {key='encoder',path='/ZoneFPVThermal/Thermal/M_ThermalEncoder.M_ThermalEncoder'},
    {key='holderClass',path='/ZoneFPVThermal/Thermal/BP_ThermalRetentionHolder.BP_ThermalRetentionHolder_C'},
}
function M.new(root,port)
    assert(type(root)=='string'and type(port)=='table'and type(port.client)=='table','explicit diagnostic client required')
    for _,name in ipairs({'inEngineTick','currentSession','currentOwner','sameOwner'})do assert(type(port[name])=='function','missing '..name)end
    local self={checked=false,phase=nil,complete=false}
    local run,client,insideClient,stepping,arming,phaseCapture=nil,nil,false,false,false,nil
    local function output(trace)
        local text=json(trace)..'\n';if #text>M.MAX_RESULT then return false end
        if port.output then return port.output(root..M.RESULT,text)end
        local path=root..M.RESULT;local temporary=path..'.tmp'
        local file=io.open(temporary,'wb');if not file then return false end
        local wrote=file:write(text);local closed=file:close()
        if not wrote or not closed then os.remove(temporary);return false end
        -- This is a human diagnostic record, never runtime authority. Replace
        -- only our fixed reserved result; failed replacement is not success.
        local previous=io.open(path,'rb')
        if previous then previous:close();if not os.remove(path)then os.remove(temporary);return false end end
        if not os.rename(temporary,path)then os.remove(temporary);return false end
        return true
    end
    local function finish(reason)
        local trace=run and run.trace
        -- Detach the session/native-client graph BEFORE any output/log callback.
        run=nil;client=nil;phaseCapture=nil;self.phase=nil;self.complete=true;insideClient=false
        if not trace then return end
        trace.outcome=reason;trace.complete=true
        local ok,written=pcall(output,trace)
        if port.log then pcall(port.log,'Thermal diagnostic '..reason..(ok and written and '; result recorded' or '; result write failed'))end
    end
    local function pureScope()
        if not run or not port.inEngineTick()or port.currentSession()~=run.session
            or run.session.experimentEpoch~=run.epoch or run.session.cameraIdentity~=run.cameraID then return nil end
        return true
    end
    local function scope()
        if not pureScope()then return nil end
        local current=port.currentOwner()
        if not current or not port.sameOwner(run.owner,current)then return nil end
        return current
    end
    local function guarded(object,key,isRead,...)
        if not scope()then return false end
        local ok,value=pcall(function(...)if isRead then return object[key]end;return object[key](object,...)end,...)
        if not scope()then return false end
        return ok,value
    end
    local function assetPreflight()
        local report={state='not_started',mutationAllowed=false,shaderReadiness='unverified',minimumCommitMB=2048,
            minimumRAMMB=256,attempts=0,assets={},clockSource='injected_or_os_clock',nativeLoadLatencyBounded=false}
        local stopped,lastSequence
        local function time()
            local ok,value=pcall(port.clock or os.clock)
            if not ok then stopped=stopped or'clock_exception';return nil end
            if type(value)~='number'or value~=value or math.abs(value)==math.huge then return nil end
            return value
        end
        local started=time()
        local function elapsed(row,before)
            local now=time()
            if before and now and now>=before then row.elapsedSeconds=now-before end
        end
        local function done()
            elapsed(report,started);report.state=stopped or report.state;return report
        end
        local function current()
            local ok,value=pcall(scope)
            if not ok then stopped='scope_exception';return false end
            if not value then stopped='scope_changed';return false end
            return true
        end
        local function call(fn,...)
            if stopped or not current()then return false end
            local ok,a,b,c=pcall(fn,...)
            if not current()then return false end
            if not ok then stopped='callback_exception';return false end
            return true,a,b,c
        end
        local function method(object,key)
            local ok,fn=call(function()return object[key]end)
            if not ok then return false end
            if fn==nil then stopped='method_unavailable';return false end
            return call(fn,object)
        end
        local function module(name)
            return call(port.module or dofile,root..'Scripts/'..name..'.lua')
        end
        local function readResource()
            if port.read then return call(port.read,root..'native-resources-status.txt',161)end
            return call(function()
                local file=io.open(root..'native-resources-status.txt','rb');if not file then return nil end
                local ok,text=pcall(file.read,file,161);local closed=file:close()
                if not ok or not closed then return nil end
                return text
            end)
        end
        local ok,resources=module('resource_guard')
        if not ok or type(resources)~='table'or type(resources.parse)~='function'or type(resources.level)~='function'
            or type(resources.streamingLimited)~='function'then report.state=stopped or'resource_provider_unavailable';return done()end
        local loaded,poll=call(port.load or package.loadlib,root..'ZoneFPVNative.dll','zonefpv_resources_poll')
        if not loaded or type(poll)~='function'then report.state=stopped or'native_resource_unavailable';return done()end
        local function sample()
            local read,text=readResource()
            if not read or type(text)~='string'or #text>160 then return nil,stopped or'resource_unknown'end
            local parsed,value=call(resources.parse,text)
            if not parsed or type(value)~='table'then return nil,stopped or'resource_unknown'end
            return value
        end
        local function admit(row)
            -- Establish a baseline before every synchronous publication. A
            -- successful zero-result native call alone cannot prove freshness.
            local before,why=sample();if not before then return false,why end
            if lastSequence and before.seq<lastSequence then return false,'resource_stale'end
            local polled=call(poll);if not polled then return false,stopped or'resource_poll_failed'end
            local fresh;fresh,why=sample();if not fresh then return false,why end
            if fresh.seq<=before.seq or lastSequence and fresh.seq<=lastSequence then return false,'resource_stale'end
            lastSequence=fresh.seq
            row.resources={sequence=fresh.seq,commitMB=fresh.commit,ramMB=fresh.ram,known=fresh.known,
                objectHighWater=fresh.used,objectMaximum=fresh.maximum}
            if fresh.known~=true then return false,'resource_unknown'end
            local levelOK,level=call(resources.level,fresh)
            local limitedOK,limited=call(resources.streamingLimited,fresh)
            if not levelOK or not limitedOK then return false,stopped or'resource_provider_failed'end
            -- Physical admission follows resource_guard.streamingLimited's
            -- existing 256 MB reserve; commit has its separate 2048 MB floor.
            if level~=0 or limited~=false or fresh.commit<2048 then return false,'resource_pressure'end
            return true
        end
        local assetModule
        for _,spec in ipairs(assets)do
            local row={path=spec.path};report.assets[spec.key]=row;local rowStarted=time()
            local allowed,why=admit(row)
            if not allowed then row.failure=why;report.state=why;elapsed(row,rowStarted);return done()end
            if not assetModule then
                local got;got,assetModule=module('asset_loader')
                if not got or type(assetModule)~='table'or type(assetModule.new)~='function'then
                    report.state=stopped or'asset_provider_unavailable';row.failure=report.state;elapsed(row,rowStarted);return done()
                end
            end
            report.attempts=report.attempts+1
            local loader,object,klass
            local worked,failure=pcall(function()
                local created;created,loader=call(assetModule.new,function(stage)
                    if not current()then return false end
                    if stage=='load'then
                        local admitted,why=admit(row)
                        if not admitted then stopped=stopped or why;return false end
                    end
                    return true
                end)
                if not created or type(loader)~='table'or type(loader.load)~='function'then return 'asset_provider_unavailable'end
                local called,why,fatal
                called,object,why,fatal=call(loader.load,loader,spec.path)
                -- Drop the supported loader's only wrapper cache immediately.
                loader.cache={}
                if not called then return stopped or'asset_load_exception'end
                if not object then
                    row.failure=stopped or(type(why)=='string'and why:sub(1,256)or'asset_unavailable')
                    if fatal then stopped=stopped or row.failure end
                    return row.failure
                end
                local read,value=method(object,'IsValid');if not read then return stopped end
                row.isValid=value==true;if not row.isValid then return 'asset_invalid'end
                read,value=method(object,'GetFullName');if not read then return stopped end
                if type(value)~='string'or #value>1024 or value:find('\0',1,true)then return 'asset_full_name_unavailable'end
                row.fullName=value
                read,klass=method(object,'GetClass');if not read then return stopped end
                if not klass then return 'asset_class_unavailable'end
                read,value=method(klass,'IsValid');if not read then return stopped end
                row.classIsValid=value==true;if not row.classIsValid then return 'asset_class_invalid'end
                read,value=method(klass,'GetFullName');if not read then return stopped end
                if type(value)~='string'or #value>1024 or value:find('\0',1,true)then return 'asset_class_name_unavailable'end
                row.classFullName=value;return nil
            end)
            -- Pure Lua reference disposal only, also on scope loss/exception.
            if loader then loader.cache={}end
            loader,object,klass=nil,nil,nil
            elapsed(row,rowStarted)
            if not worked then stopped='asset_readback_exception';row.failure=stopped
            elseif failure then row.failure=failure end
            if stopped then report.state=stopped;return done()end
        end
        report.state='exact_asset_load_attempts_recorded';return done()
    end
    local function identity(object)
        local ok,value=guarded(object,'IsValid',false);if not ok or value~=true then return end
        ok,value=guarded(object,'HasAnyFlags',false,0x18030);if not ok or value~=false then return end
        local a,name,klass,classAddress
        ok,a=guarded(object,'GetAddress',false);if not ok or not address(a)then return end
        ok,name=guarded(object,'GetFName',false);if not ok then return end
        if type(name)~='string'then ok,name=guarded(name,'ToString',false);if not ok then return end end
        if type(name)~='string'or name==''or #name>1024 then return end
        ok,klass=guarded(object,'GetClass',false);if not ok then return end
        ok,value=guarded(klass,'IsValid',false);if not ok or value~=true then return end
        ok,value=guarded(klass,'HasAnyFlags',false,0x18030);if not ok or value~=false then return end
        ok,classAddress=guarded(klass,'GetAddress',false);if not ok or not address(classAddress)then return end
        return {address=a,key=tostring(a)..':'..name..':'..tostring(classAddress)}
    end
    local function linked(object,key,expected)
        local ok,value=guarded(object,key,false);if not ok then return false end
        local id=identity(value);return id and id.key==expected
    end
    local function capture()
        local current=scope();if not current then return nil,'owner_scope_changed'end
        local actor=run.session.camera -- current Lua session link, never saved component wrapper
        local actorID=identity(actor)
        if not actorID or actorID.key~=run.cameraID then return nil,'camera_identity_changed'end
        if not linked(actor,'GetOwner',current.pawnID)or not linked(actor,'GetWorld',current.worldID)then return nil,'camera_owner_world_changed'end
        local ok,component=guarded(actor,'CameraComponent',true);if not ok then return nil,'component_unavailable'end
        local componentID=identity(component)
        if not componentID or not linked(component,'GetOwner',actorID.key)or not linked(component,'GetWorld',current.worldID)then return nil,'component_owner_world_changed'end
        if run.componentID and run.componentID~=componentID.key then return nil,'component_identity_changed'end
        if not linked(current.pc,'GetViewTarget',actorID.key)then return nil,'view_target_changed'end
        local worldID=identity(current.world)
        if not worldID or worldID.key~=current.worldID or not scope()then return nil,'owner_scope_changed'end
        run.componentID=componentID.key
        return {camera=componentID.address,cameraActor=actorID.address,world=worldID.address,
            componentIdentity=componentID.key,actorIdentity=actorID.key,worldIdentity=worldID.key,ownerKey=current.key}
    end
    local function readTrigger()
        if port.trigger then return port.trigger(root..M.TRIGGER,65)end
        local file=io.open(root..M.TRIGGER,'rb');if not file then return nil,'absent'end
        local ok,text=pcall(file.read,file,65);local closed=file:close()
        if not ok or not closed then return nil,'read_failed'end
        return text or'','present'
    end
    local function arm(session,serial)
        if self.checked or self.complete then return false,'already_checked'end
        if not port.inEngineTick()or port.currentSession()~=session or not tickNumber(serial)
            or type(session)~='table'or type(session.experimentEpoch)~='table'or type(session.cameraIdentity)~='string'
            or type(session.ownerContext)~='table'or type(session.ownerContext.key)~='string'then return false,'session_unavailable'end
        self.checked=true -- one probe per loaded module, including absent/error
        local ok,text,why=pcall(readTrigger)
        if ok and text==nil and why=='absent'then return false,'absent'end
        local owner={key=session.ownerContext.key,pawnID=session.ownerContext.pawnID,worldID=session.ownerContext.worldID,pcID=session.ownerContext.pcID}
        run={session=session,epoch=session.experimentEpoch,owner=owner,cameraID=session.cameraIdentity,lastTick=serial,
            trace={schema='ZFPV_THERMAL_DIAGNOSTIC_1',mutationAllowed=false,currentCameraAuthority='unavailable',
                engineTickAttestation='coordinator_unattested_see_native_observation',complete=false,armedTick=serial,
                ownerKey=session.ownerContext.key,cameraIdentity=session.cameraIdentity,operations={},captures={}}}
        if not ok or text==nil then finish('trigger_read_failed');return false,'trigger_read_failed'end
        if #text>64 or not(text=='RUN_ONCE'or text=='RUN_ONCE\n'or text=='RUN_ONCE\r\n')then finish('trigger_invalid');return false,'trigger_invalid'end
        if not scope()then finish('owner_scope_changed');return false,'owner_scope_changed'end
        local removed=port.consume and port.consume(root..M.TRIGGER)or(not port.consume and os.remove(root..M.TRIGGER))
        if removed~=true then finish('trigger_consume_failed');return false,'trigger_consume_failed'end
        run.trace.triggerConsumed=true;self.phase='OPEN';return true
    end
    function self:arm(session,serial)
        if arming or stepping then return false,'reentry'end
        arming=true;local ok,value,why=pcall(arm,session,serial);arming=false
        if not ok then finish('arm_exception');return false,'arm_exception'end
        return value,why
    end
    function self:pending()return self.phase~=nil end
    function self:cancel(reason)
        if not run then return false end
        -- Pure Lua cancellation + bounded record I/O. No old native CLOSE or
        -- camera query: ephemeral native hosts already released their refs.
        finish(reason or'cancelled');return true
    end
    local function step(session,current,serial)
        if not self.phase or not run then return false,'inactive'end
        if not tickNumber(serial)or serial<=run.lastTick then return false,'same_or_old_tick'end
        run.lastTick=serial
        if session~=run.session or not current or not port.sameOwner(run.owner,current)then finish('owner_scope_changed');return false,'owner_scope_changed'end
        local snapshot,why=capture()
        if not snapshot then finish(why);return false,why end
        local phase=self.phase;run.trace.captures[phase]={tick=serial,candidates=snapshot}
        if not client then
            client=port.client.new(root,{inEngineTick=function()return insideClient and scope()~=nil end,probeStringBoundary=true,
                load=function(path,name)
                    -- currentOwner() is a native capture in production. The
                    -- pure transport path must use only session/epoch/Tick
                    -- state, since Lua output may allocate and run callbacks.
                    local currentScope=name=='zonefpv_thermal_string_probe'and pureScope or scope
                    if not currentScope()then return nil end
                    local callable=(port.load or package.loadlib)(path,name)
                    if type(callable)~='function'or not currentScope()then return nil end
                    return function(...)
                        -- Renew after request publication, immediately before
                        -- the zero-Lua-ABI export. File I/O is not authority.
                        if not insideClient or not currentScope()then error('diagnostic scope changed')end
                        -- Pure Lua transport probe: every native UE host was
                        -- already destroyed. Avoid recapturing UE candidates
                        -- immediately before error-capable Lua allocations.
                        if name=='zonefpv_thermal_string_probe'then return callable(...)end
                        local fresh,captureError=capture()
                        if not fresh then run.preExportError=captureError;error('diagnostic candidates changed')end
                        for _,key in ipairs({'camera','cameraActor','world','componentIdentity','actorIdentity','worldIdentity','ownerKey'})do
                            if not phaseCapture or fresh[key]~=phaseCapture[key]then
                                run.preExportError='candidate_snapshot_changed';error('diagnostic candidates changed')
                            end
                        end
                        return callable(...)
                    end
                end,read=port.read,
                write=function(path,text)
                    if not scope()then return false end
                    if path==root..'native-camera-diagnostic-control.txt'then run.request=text end
                    if port.write then local wrote=port.write(path,text);return wrote and scope()~=nil end
                    local file=io.open(path,'wb');if not file then return false end
                    local wrote=file:write(text);local closed=file:close();return not not(wrote and closed)
                end})
        end
        run.request=nil;run.preExportError=nil;phaseCapture=snapshot;insideClient=true
        local ok,result,errorCode=pcall(function()
            if phase=='OPEN'then return client:open()elseif phase=='QUERY'then return client:query(snapshot)else return client:close()end
        end)
        insideClient=false
        if not run then return false,'cancelled'end
        run.trace.operations[phase]={tick=serial,request=run.request or'',status=ok and(result and result.status or errorCode)or'client_exception',
            nativeEnvelope=result and result.json or nil,luaStringBoundary=result and result.luaStringBoundary or nil}
        if run.preExportError then local changed=run.preExportError;finish(changed..'_before_'..phase);return false,changed end
        if not scope()then finish('owner_scope_changed_after_'..phase);return false,'owner_scope_changed'end
        if phase=='OPEN'then
            if not ok or not result then finish(ok and(errorCode or'open_failed')or'client_exception');return false,errorCode end
            self.phase='QUERY'
        elseif phase=='QUERY'then
            run.trace.queryOutcome=ok and(result and result.status or errorCode)or'client_exception'
            run.queryOK=ok and result~=nil
            if run.queryOK then
                -- QUERY and its optional pure string probes have fully
                -- returned: no C++ diagnostic host survives these loads.
                local observed=assetPreflight()
                if not run then return false,'cancelled'end
                run.trace.assetPreflight=observed
                if not scope()then finish('owner_scope_changed_after_asset_preflight');return false,'owner_scope_changed'end
            end
            self.phase='CLOSE' -- explicit next eligible tick only; never retry QUERY
        else finish(ok and result and(run.queryOK and'completed'or'completed_query_failed')or(ok and(errorCode or'close_failed')or'client_exception'))end
        return true,phase
    end
    function self:step(session,current,serial)
        if stepping then return false,'reentry'end
        stepping=true;local ok,value,why=pcall(step,session,current,serial);stepping=false
        if not ok then finish('lua_exception');return false,'lua_exception'end
        return value,why
    end
    return self
end
return M
