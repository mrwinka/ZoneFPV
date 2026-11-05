-- Actual runtime coordinator + frozen client; fake exports/files only.
local Diagnostic=dofile('mod/Scripts/thermal_diagnostics.lua')
local Client=dofile('mod/Scripts/thermal_diagnostic_client.lua')
local Owner=dofile('mod/Scripts/owner_context.lua')
local AssetLoader=dofile('mod/Scripts/asset_loader.lua')
local Resources=dofile('mod/Scripts/resource_guard.lua')
local function check(value,why)assert(value,why or'check')end
local function equal(a,b)assert(a==b,tostring(a)..' ~= '..tostring(b))end
local function response(op,id,status,seq)
    return string.format('{"schema":"ZFPVCG1","operation":"%s","request_id":%d,"status":"%s","outer_session_hi":"123456789abcdef0","outer_session_lo":"fedcba9876543210","outer_sequence":%d,"next_sequence":%d,"outer_active":%s,"current_camera_authority":"unavailable","engine_tick_attestation":"unavailable_calling_thread_only","mutation_allowed":false,"target_references_survive_call":false,"host_lifecycle":"fresh_host_per_export","binding_status":0,"report":null}\n',op,id,status,seq,op=='QUERY'and seq+1 or 1,tostring(op~='CLOSE'))
end
local function fixture()
    local f={tick=true,marker='RUN_ONCE\n',probes=0,consumes=0,outputs=0,loads=0,exports={},files={},getters={},removeOK=true,stringProbes={},ownerReads=0,
        polls=0,assetLoads={},assetClients={},moduleLoads={}}
    local nextAddress=0x10000
    local function event(object,method)
        check(not f.retired,'old UObject getter after scope loss: '..object.name..'.'..method)
        f.getters[#f.getters+1]=object.name..'.'..method
        if f.hook then f.hook(object,method)end
    end
    local function object(name)
        nextAddress=nextAddress+0x100;local obj={name=name,address=nextAddress}
        function obj:IsValid()event(self,'IsValid');return not self.invalid end
        function obj:HasAnyFlags()event(self,'HasAnyFlags');return false end
        function obj:GetAddress()event(self,'GetAddress');return self.address end
        function obj:GetFName()event(self,'GetFName');return self.name end
        function obj:GetClass()event(self,'GetClass');return self.klass or f.class end
        function obj:GetFullName()event(self,'GetFullName');return self.fullName or self.name end
        return obj
    end
    f.class=object('class');f.pawn=object('pawn');f.world=object('world');f.pc=object('pc')
    f.actor=object('cameraActor');f.component=object('cameraComponent')
    f.pc.Pawn=f.pawn;f.pc.view=f.actor
    function f.pc:GetWorld()event(self,'GetWorld');return f.world end
    function f.pc:GetViewTarget()event(self,'GetViewTarget');return self.view end
    function f.pawn:GetWorld()event(self,'GetWorld');return f.world end
    function f.actor:GetOwner()event(self,'GetOwner');return f.actorOwner or f.pawn end
    function f.actor:GetWorld()event(self,'GetWorld');return f.actorWorld or f.world end
    function f.component:GetOwner()event(self,'GetOwner');return f.componentOwner or f.actor end
    function f.component:GetWorld()event(self,'GetWorld');return f.componentWorld or f.world end
    setmetatable(f.actor,{__index=function(self,key)if key=='CameraComponent'then event(self,key);return f.component end end})
    f.current=assert(Owner.capture(f.pc))
    f.session={ownerContext=f.current,experimentEpoch={},camera=f.actor,cameraIdentity=assert(Owner.identity(f.actor))}
    f.active=f.session
    f.model=Diagnostic.new('C:/owned/',{
        client=Client,inEngineTick=function()if f.scopeHook then f.scopeHook()end;return f.tick end,currentSession=function()return f.active end,
        currentOwner=function()f.ownerReads=f.ownerReads+1;return f.current end,sameOwner=Owner.same,
        trigger=function(path,cap)equal(path,'C:/owned/'..Diagnostic.TRIGGER);equal(cap,65);f.probes=f.probes+1;return f.marker,f.marker and'present'or'absent'end,
        consume=function()f.consumes=f.consumes+1;if f.consumeHook then f.consumeHook()end;if f.removeOK then f.marker=nil;return true end;return false end,
        output=function(path,text)equal(path,'C:/owned/'..Diagnostic.RESULT);f.outputs=f.outputs+1;f.result=text;if f.outputHook then f.outputHook()end;return not f.outputFailed end,
        log=function()if f.logHook then f.logHook()end end,
        clock=function()f.elapsedClock=(f.elapsedClock or 0)+.01;return f.elapsedClock end,
        load=function(path,name)
            equal(path,'C:/owned/ZoneFPVNative.dll');f.loads=f.loads+1
            if f.loadHook then f.loadHook()end
            if name=='zonefpv_resources_poll'then
                if not f.resources then return nil end
                return function()
                    check(not f.nativeActive,'resource poll before native QUERY host returned')
                    f.polls=f.polls+1;if f.pollHook then f.pollHook()end
                    if not f.resourceStale then f.resources.seq=f.resources.seq+1 end
                    f.publishResource()
                end
            end
            if name=='zonefpv_thermal_string_probe'then
                if f.noStringExport then return nil end
                return function(...)
                    equal(select('#',...),1);local value=...;equal(type(value),'string')
                    equal(#f.exports,2);equal(f.exports[2],'zonefpv_camera_diagnostic_query')
                    check(not f.nativeActive,'Lua probe before UE host return')
                    equal(f.ownerReads,f.probeOwnerReads)
                    if not f.probeGetterCount then f.probeGetterCount=#f.getters end
                    equal(#f.getters,f.probeGetterCount)
                    f.stringProbes[#f.stringProbes+1]=value
                    if f.stringProbeHook then return f.stringProbeHook(value)end
                    if #value<=512 and not value:find('\0',1,true)then return value end
                    -- Return no values, not one nil.
                end
            end
            return function(...)
                equal(select('#',...),0);check(f.tick and f.active==f.session and f.current==f.session.ownerContext,'stale native export')
                f.nativeActive=true
                f.exports[#f.exports+1]=name
                local text=assert(f.files['C:/owned/native-camera-diagnostic-control.txt'])
                local op,id,tail=text:match('^ZFPVCG1 ([A-Z]+) (%d+)(.-)\n$');id=tonumber(id)
                equal(name,'zonefpv_camera_diagnostic_'..op:lower())
                f.files['C:/owned/native-camera-diagnostic-control.txt']=nil
                if f.exportHook then f.exportHook(op)end
                if not(f.noQueryReply and op=='QUERY')then
                    local seq=op=='QUERY'and tonumber(tail:match('^ %x+ %x+ (%d+) '))or 0
                    local status=op=='OPEN'and'opened'or op=='QUERY'and(f.queryStatus or'query_complete')or'closed'
                    local reply=response(op,id,status,seq)
                    if op=='QUERY'and f.nativeReport then reply=reply:gsub('"report":null',function()return '"report":'..f.nativeReport end)end
                    f.files['C:/owned/native-camera-diagnostic-status.json']=reply
                end
                f.nativeActive=false
                if op=='QUERY'then f.probeOwnerReads=f.ownerReads end
            end
        end,
        write=function(path,text)f.files[path]=text;if f.writeHook then f.writeHook(path,text)end;return true end,
        read=function(path,cap)
            if path=='C:/owned/native-resources-status.txt'then equal(cap,161);if f.resourceReadHook then f.resourceReadHook()end end
            return f.files[path]
        end,
        module=function(path)
            f.moduleLoads[#f.moduleLoads+1]=path
            if path=='C:/owned/Scripts/resource_guard.lua'then return Resources end
            equal(path,'C:/owned/Scripts/asset_loader.lua')
            return {new=function(guard)local loader=AssetLoader.new(guard);f.assetClients[#f.assetClients+1]=loader;return loader end}
        end,
    })
    function f.arm(serial)return f.model:arm(f.active,serial or 1)end
    function f.step(serial)return f.model:step(f.active,f.current,serial)end
    function f.has(text)check(f.result and f.result:find(text,1,true),'missing result '..text)end
    function f.publishResource()
        local r=f.resources;f.files['C:/owned/native-resources-status.txt']=string.format('ZFPVR11 %d %d %d %d %d %d\n',
            r.seq,r.ram,r.commit,r.known and 1 or 0,r.used,r.maximum)
    end
    function f.enableAssets()
        f.resources={seq=10,ram=4096,commit=8192,known=true,used=100000,maximum=720896};f.publishResource()
        f.assetObjects={}
        for _,row in ipairs({
            {'/ZoneFPVThermal/Thermal/M_PP_ThermalComposite.M_PP_ThermalComposite','Material'},
            {'/ZoneFPVThermal/Thermal/M_ThermalEncoder.M_ThermalEncoder','Material'},
            {'/ZoneFPVThermal/Thermal/BP_ThermalRetentionHolder.BP_ThermalRetentionHolder_C','BlueprintGeneratedClass'},
        })do
            local asset=object('asset'..tostring(#f.assetObjects+1));asset.fullName=row[2]..' '..row[1]
            asset.klass=object('assetClass');asset.klass.fullName='Class /Script/Engine.'..row[2];f.assetObjects[row[1]]=asset
        end
        f.library=object('assetLibrary')
        function f.library:MakeSoftObjectPath(path)event(self,'MakeSoftObjectPath');return {path=path}end
        function f.library:Conv_SoftObjPathToSoftObjRef(path)event(self,'Conv_SoftObjPathToSoftObjRef');return path end
        function f.library:LoadAsset_Blocking(ref)
            event(self,'LoadAsset_Blocking');f.assetLoads[#f.assetLoads+1]={kind='soft',path=ref.path,poll=f.polls}
            if f.assetHook then f.assetHook('soft',ref.path)end
            return f.assetObjects[ref.path]
        end
        StaticFindObject=function(path)
            check(not f.nativeActive,'asset find before native QUERY host return')
            if f.findHook then f.findHook(path)end
            if path:find('KismetSystemLibrary',1,true)then return f.library end
            if f.findDirect then return f.assetObjects[path]end
        end
        LoadAsset=function(path)
            check(not f.nativeActive,'asset load before native QUERY host return')
            f.assetLoads[#f.assetLoads+1]={kind='registry',path=path,poll=f.polls}
            if f.assetHook then f.assetHook('registry',path)end
            if not f.forceSoft then return f.assetObjects[path],true,true end
            return nil,false,false
        end
    end
    f.getters={}
    return f
end
local passed=0
local function test(name,fn)fn();passed=passed+1;print('PASS '..name)end
test('no session and absent trigger cause no native/status I/O or repeated probe',function()
    local f=fixture();f.active=nil;check(not f.arm());equal(f.probes,0)
    f.active=f.session;f.marker=nil;check(not f.arm());equal(f.probes,1)
    for serial=2,100 do check(not f.step(serial));check(not f.arm(serial))end
    equal(f.probes,1);equal(f.loads,0);equal(#f.exports,0);equal(f.outputs,0);check(next(f.files)==nil);equal(#f.getters,0)
end)
test('one consumed marker yields OPEN one QUERY CLOSE on three later ticks only',function()
    local f=fixture();check(f.arm(10));equal(f.consumes,1);check(not f.step(10));equal(#f.exports,0)
    check(f.step(11));equal(#f.exports,1);check(not f.step(11));equal(#f.exports,1)
    check(f.step(12));equal(#f.exports,2);check(f.step(13));equal(#f.exports,3)
    equal(f.exports[1],'zonefpv_camera_diagnostic_open');equal(f.exports[2],'zonefpv_camera_diagnostic_query');equal(f.exports[3],'zonefpv_camera_diagnostic_close')
    check(not f.model:pending());check(f.model.complete);f.has('"outcome":"completed"');f.has('ZFPVCG1 QUERY ');f.has('"captures"');f.has('"mutationAllowed":false')
    for serial=14,30 do check(not f.step(serial));check(not f.arm(serial))end
    equal(f.probes,1);equal(#f.exports,3);equal(f.outputs,1)
end)
test('malformed or unconsumed marker never loads diagnostic exports',function()
    for _,which in ipairs({'bad','remove'})do local f=fixture();if which=='bad'then f.marker=string.rep('x',65)else f.removeOK=false end
        check(not f.arm());for serial=2,10 do check(not f.step(serial))end
        equal(f.loads,0);equal(#f.exports,0);equal(f.outputs,1);equal(f.probes,1)
        f.has(which=='bad'and'trigger_invalid'or'trigger_consume_failed')
    end
end)
test('missing actual EngineTick scope neither consumes request nor runs phase',function()
    local f=fixture();f.tick=false;check(not f.arm());equal(f.probes,0);f.tick=true;check(f.arm());f.tick=false
    check(not f.step(2));equal(#f.exports,0);equal(#f.getters,0);f.has('owner_scope_changed')
end)
test('owner loss after OPEN cancels with zero old UObject getters or stale CLOSE',function()
    local f=fixture();check(f.arm());check(f.step(2));local count=#f.getters
    f.current=nil;f.retired=true;check(not f.step(3));equal(#f.getters,count);equal(#f.exports,1);f.has('owner_scope_changed')
    check(not f.model:cancel());check(not f.step(4));equal(#f.getters,count)
end)
test('plain exit cancellation after OPEN has no old wrapper access',function()
    local f=fixture();check(f.arm());check(f.step(2));f.retired=true;local count=#f.getters
    check(f.model:cancel('fpv_exit'));equal(#f.getters,count);equal(#f.exports,1);f.has('fpv_exit')
end)
test('same address names on changed Lua session or epoch never resume a job',function()
    for _,which in ipairs({'session','epoch'})do local f=fixture();check(f.arm());check(f.step(2));local count=#f.getters
        if which=='session'then f.active={ownerContext=f.current,experimentEpoch=f.session.experimentEpoch,camera=f.actor,cameraIdentity=f.session.cameraIdentity}else f.session.experimentEpoch={}end
        check(not f.step(3));equal(#f.exports,1);equal(#f.getters,count)
    end
end)
test('foreign actor component world and view target backlinks stop before exports',function()
    for _,which in ipairs({'actorOwner','actorWorld','componentOwner','componentWorld','view'})do local f=fixture();check(f.arm())
        if which=='view'then f.pc.view=f.pawn else f[which]=which:find('World',1,true)and f.pawn or f.world end
        check(not f.step(2));equal(#f.exports,0);equal(f.loads,0)
    end
end)
test('owner transition inside camera getter prevents the next old getter',function()
    local f=fixture();check(f.arm());local stopped
    f.hook=function(object,method)if object==f.actor and method=='GetFName'then stopped=#f.getters;f.current=nil;f.retired=true end end
    check(not f.step(2));check(stopped);equal(#f.getters,stopped);equal(#f.exports,0)
end)
test('scope loss during request publication prevents actual zero ABI call',function()
    local f=fixture();check(f.arm())
    f.writeHook=function(path)if path:find('control',1,true)then f.current=nil;f.retired=true end end
    check(not f.step(2));equal(#f.exports,0);f.has('owner_scope_changed_after_OPEN')
end)
test('scope loss during export lookup prevents actual zero ABI call',function()
    local f=fixture();check(f.arm());f.loadHook=function()f.current=nil;f.retired=true end
    check(not f.step(2));equal(#f.exports,0)
end)
test('request I/O replacing component view target or native owner cannot publish stale candidates',function()
    for _,which in ipairs({'component','view','owner'})do local f=fixture();check(f.arm())
        f.writeHook=function(path)
            if path:find('control',1,true)then
                if which=='component'then f.component.name='replacement'
                elseif which=='view'then f.pc.view=f.pawn else f.componentOwner=f.world end
            end
        end
        check(not f.step(2));equal(#f.exports,0);equal(f.outputs,1)
        f.has(which=='component'and'component_identity_changed_before_OPEN'or which=='view'and'view_target_changed_before_OPEN'or'component_owner_world_changed_before_OPEN')
    end
end)
test('failed QUERY never retries and schedules only a later scoped CLOSE',function()
    local f=fixture();f.noQueryReply=true;check(f.arm());check(f.step(2));check(f.step(3));equal(#f.exports,2)
    check(not f.step(3));equal(#f.exports,2);check(f.step(4));equal(#f.exports,3);f.has('completed_query_failed');f.has('invalid_status')
end)
test('lost scope after failed QUERY drops metadata without stale CLOSE',function()
    local f=fixture();f.noQueryReply=true;check(f.arm());check(f.step(2));check(f.step(3));f.current=nil;f.retired=true
    check(not f.step(4));equal(#f.exports,2);f.has('owner_scope_changed')
end)
test('reentrant phase call cannot use a fabricated later serial to advance',function()
    local f=fixture();check(f.arm());f.exportHook=function()local ok,why=f.step(999);check(not ok);equal(why,'reentry')end
    check(f.step(2));equal(#f.exports,1);equal(f.model.phase,'QUERY')
end)
test('explicit cancellation from a file callback cannot issue a native call',function()
    local f=fixture();check(f.arm());f.writeHook=function(path)if path:find('control',1,true)then f.model:cancel('callback_cancel')end end
    check(not f.step(2));equal(#f.exports,0);f.has('callback_cancel')
end)
test('fresh component identity change after OPEN is rejected without QUERY',function()
    local f=fixture();check(f.arm());check(f.step(2));f.component.name='replacedComponent';check(not f.step(3));equal(#f.exports,1);f.has('component_identity_changed')
end)
test('arm scope callback and finish output log callbacks cannot recursively enter',function()
    local f=fixture();local scopeCalls=0
    f.scopeHook=function()scopeCalls=scopeCalls+1;local ok,why=f.arm();check(not ok);equal(why,'reentry')end
    check(f.arm());check(scopeCalls>0);f.scopeHook=nil
    f.outputHook=function()check(not f.model:cancel('nested_output'));local ok,why=f.arm(100);check(not ok);equal(why,'reentry')end
    f.logHook=function()check(not f.model:cancel('nested_log'))end
    check(f.step(2));check(f.step(3));check(f.step(4));equal(f.outputs,1);equal(#f.exports,3)
end)
test('pure string probe runs after QUERY with exact nonce echo and zero-result rejection',function()
    local f=fixture();check(f.arm());check(f.step(2));equal(#f.stringProbes,0)
    check(f.step(3));equal(#f.stringProbes,3)
    equal(f.stringProbes[1],'ZFPVL1 123456789abcdef0:fedcba9876543210:1')
    equal(f.stringProbes[2],'\0');equal(#f.stringProbes[3],513)
    check(f.step(4));equal(#f.exports,3);f.has('"state":"bounded_string_echo_verified"')
    f.has('"echoRoundTrip":true');f.has('"nulRejected":true');f.has('"oversizeRejected":true')
end)
test('wrong positive probe shape or exception stops negative probes without retry',function()
    for _,mode in ipairs({'nil','extra','bytes','throw'})do
        local f=fixture();f.stringProbeHook=function(value)
            if mode=='nil'then return nil elseif mode=='extra'then return value,'extra'
            elseif mode=='bytes'then return 'wrong'else error('fixture native exception')end
        end
        check(f.arm());check(f.step(2));check(f.step(3));equal(#f.stringProbes,1)
        check(f.step(4));f.has('"state":"probe_failed"');equal(#f.exports,3)
    end
end)
test('one nil or extra negative result does not count as native rejection',function()
    for _,mode in ipairs({'nul_nil','nul_extra','large_nil','large_extra'})do
        local f=fixture();f.stringProbeHook=function(value)
            if value:sub(1,7)=='ZFPVL1 'then return value end
            local selected=mode:sub(1,3)=='nul'and value=='\0'or mode:sub(1,5)=='large'and #value==513
            if selected then if mode:find('extra',1,true)then return nil,nil else return nil end end
        end
        check(f.arm());check(f.step(2));check(f.step(3));equal(#f.stringProbes,mode:sub(1,3)=='nul'and 2 or 3)
        check(f.step(4));f.has('"state":"probe_failed"')
    end
end)
test('missing optional probe export preserves camera protocol and no probe calls',function()
    local f=fixture();f.noStringExport=true;check(f.arm());check(f.step(2));check(f.step(3));check(f.step(4))
    equal(#f.stringProbes,0);equal(#f.exports,3);f.has('"state":"native_unavailable"');f.has('"outcome":"completed"')
end)
test('probe callbacks cannot reenter coordinator and scope loss prevents later native calls',function()
    local f=fixture();f.stringProbeHook=function(value)
        local ok,why=f.step(999);check(not ok);equal(why,'reentry')
        f.current=nil;f.active=nil;f.retired=true;return value
    end
    check(f.arm());check(f.step(2));check(not f.step(3));equal(#f.stringProbes,1)
    equal(#f.exports,2);equal(#f.getters,f.probeGetterCount);f.has('owner_scope_changed_after_QUERY')
    check(not f.step(4));equal(#f.exports,2)
end)
test('fixed exact three assets load only after QUERY return with fresh native reserve and scalar readbacks',function()
    local f=fixture();f.enableAssets();check(f.arm());check(f.step(2));equal(#f.assetLoads,0)
    check(f.step(3));equal(#f.assetLoads,3);equal(f.polls,6);equal(#f.assetClients,3)
    for index,row in ipairs(f.assetLoads)do
        equal(row.kind,'registry');equal(row.poll,index*2);check(f.assetObjects[row.path],'fixed owned asset path only')
    end
    for _,loader in ipairs(f.assetClients)do check(next(loader.cache)==nil,'no asset wrapper cache after scope')end
    check(f.step(4));f.has('"state":"exact_asset_load_attempts_recorded"');f.has('"attempts":3')
    f.has('"classFullName":"Class /Script/Engine.Material"');f.has('"isValid":true');f.has('"shaderReadiness":"unverified"')
    f.has('"elapsedSeconds":');f.has('"nativeLoadLatencyBounded":false')
    for serial=5,20 do check(not f.step(serial))end;equal(#f.assetLoads,3)
end)
test('supported soft fallback renews native resources before its blocking load',function()
    local f=fixture();f.enableAssets();f.forceSoft=true;check(f.arm());check(f.step(2));check(f.step(3))
    equal(#f.assetLoads,6);equal(f.polls,9)
    for i=1,6,2 do equal(f.assetLoads[i].kind,'registry');equal(f.assetLoads[i+1].kind,'soft');check(f.assetLoads[i+1].poll>f.assetLoads[i].poll)end
    check(f.step(4));f.has('"attempts":3')
end)
test('unknown stale malformed and every existing pressure reserve skip optional loading',function()
    for _,mode in ipairs({'unknown','stale','missing','malformed','commit','ram','objects','critical'})do
        local f=fixture();f.enableAssets()
        if mode=='unknown'then f.resources.known=false
        elseif mode=='stale'then f.resourceStale=true
        elseif mode=='commit'then f.resources.commit=2047
        elseif mode=='ram'then f.resources.ram=255
        elseif mode=='objects'then f.resources.used=math.ceil(f.resources.maximum*.80)
        elseif mode=='critical'then f.resources.commit=255 end
        f.publishResource()
        if mode=='missing'then f.files['C:/owned/native-resources-status.txt']=nil
        elseif mode=='malformed'then f.files['C:/owned/native-resources-status.txt']=string.rep('x',161)end
        check(f.arm());check(f.step(2));check(f.step(3));equal(#f.assetLoads,0);equal(#f.assetClients,0)
        check(f.step(4));f.has('"attempts":0');f.has('"mutationAllowed":false')
        f.has(mode=='stale'and'resource_stale'or(mode=='unknown'or mode=='missing'or mode=='malformed')and'resource_unknown'or'resource_pressure')
    end
end)
test('exact commit and RAM floors admit while a fresh fallback pressure drop stops before allocation',function()
    local f=fixture();f.enableAssets();f.resources.commit=2048;f.resources.ram=256;f.publishResource()
    check(f.arm());check(f.step(2));check(f.step(3));equal(#f.assetLoads,3);check(f.step(4))
    f.has('"minimumRAMMB":256');f.has('"minimumCommitMB":2048')
    local g=fixture();g.enableAssets();g.forceSoft=true
    g.pollHook=function()if g.polls==3 then g.resources.commit=2047 end end
    check(g.arm());check(g.step(2));check(g.step(3));equal(#g.assetLoads,1);equal(g.assetLoads[1].kind,'registry')
    check(g.step(4));g.has('resource_pressure');g.has('"attempts":1')
end)
test('actual healthy commit sample with 780 MB RAM uses the existing physical reserve',function()
    local f=fixture();f.enableAssets();f.resources.commit=6418;f.resources.ram=780;f.resources.used=393770;f.publishResource()
    equal(Resources.level(f.resources),0);equal(Resources.streamingLimited(f.resources),false)
    check(f.arm());check(f.step(2));check(f.step(3));equal(#f.assetLoads,3);equal(f.polls,6)
    check(f.step(4));f.has('"attempts":3');f.has('"minimumRAMMB":256');f.has('"ramMB":780')
end)
test('fresh physical reserve loss before soft blocking fallback prevents that load',function()
    local f=fixture();f.enableAssets();f.forceSoft=true;f.resources.ram=256;f.publishResource()
    f.pollHook=function()if f.polls==3 then f.resources.ram=255 end end
    check(f.arm());check(f.step(2));check(f.step(3));equal(#f.assetLoads,1);equal(f.assetLoads[1].kind,'registry')
    check(f.step(4));f.has('resource_pressure');f.has('"attempts":1')
end)
test('fresh resource decline before a later asset stops all remaining path attempts',function()
    local f=fixture();f.enableAssets();f.pollHook=function()if f.polls==3 then f.resources.ram=255 end end
    check(f.arm());check(f.step(2));check(f.step(3));equal(#f.assetLoads,1);equal(#f.assetClients,1)
    check(f.step(4));f.has('resource_pressure');f.has('"attempts":1')
end)
test('asset callback scope loss drops returned wrappers without a single old getter or CLOSE',function()
    local f=fixture();f.enableAssets();local last
    f.assetHook=function()last=#f.getters;f.current=nil;f.active=nil;f.retired=true end
    check(f.arm());check(f.step(2));check(not f.step(3));equal(#f.assetLoads,1);equal(#f.getters,last)
    equal(#f.exports,2);f.has('owner_scope_changed_after_asset_preflight')
    for _,loader in ipairs(f.assetClients)do check(next(loader.cache)==nil)end
    check(not f.step(4))
end)
test('asset readback exceptions stop remaining loads and release only Lua caches',function()
    local f=fixture();f.enableAssets();local count=0
    f.hook=function(object,method)
        if object.fullName and object.fullName:find('/ZoneFPVThermal/',1,true)and method=='GetFullName'then count=count+1;error('readback failure')end
    end
    check(f.arm());check(f.step(2));check(f.step(3));equal(#f.assetLoads,1);equal(count,1)
    check(f.step(4));f.has('callback_exception');f.has('"mutationAllowed":false')
    for _,loader in ipairs(f.assetClients)do check(next(loader.cache)==nil)end
end)
test('native report path and mutation fields never select assets or grant loading authority',function()
    local f=fixture();f.enableAssets();f.nativeReport='{"assetPath":"/Game/Foreign.Foreign","mutation_allowed":true}'
    check(f.arm());check(f.step(2));check(f.step(3));equal(#f.assetLoads,3)
    for _,row in ipairs(f.assetLoads)do check(f.assetObjects[row.path],'only fixed3 asset paths may be attempted')end
    check(f.step(4));f.has('"mutationAllowed":false');f.has('"shaderReadiness":"unverified"')
end)
test('resource and asset callbacks cannot reenter one-shot coordinator and cancellation prevents asset work',function()
    local f=fixture();f.enableAssets()
    f.assetHook=function()local ok,why=f.step(999);check(not ok);equal(why,'reentry')end
    check(f.arm());check(f.step(2));check(f.step(3));equal(#f.assetLoads,3);check(f.step(4))
    local g=fixture();g.enableAssets();g.pollHook=function()g.model:cancel('resource_callback_cancel')end
    check(g.arm());check(g.step(2));check(not g.step(3));equal(#g.assetLoads,0);equal(#g.exports,2)
    g.has('resource_callback_cancel');check(not g.step(4))
end)
print('PASS all '..passed..' runtime opt-in diagnostic contracts; actual coordinator/frozen client, fake exports only, no target execution')
