local here=assert(debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])'))
local Wire=dofile(here..'../../../mod/Scripts/thermal_wire.lua')
local NativePort=dofile(here..'../../../mod/Scripts/thermal_native_port.lua')
local function check(v,m)assert(v,m or'check failed')end
local function eq(a,b)assert(a==b,tostring(a)..' ~= '..tostring(b))end
local nonce=string.rep('a',32)
local function fixture()
    local f={calls={},inside=true,scope=Wire.normalizeScope({epoch=17,targetProfile='test'}),result='true'}
    function f.rpc(request)
        f.calls[#f.calls+1]=request
        if f.hook then f.hook(request)end
        if f.throw then error('native output uncertain')end
        if f.zero then return end
        local seq=request=='ZTW1 HELLO'and'0'or request:match('^ZTW1 %x+ (%d+) ')
        if f.raw then return f.raw end
        return '{"nonce":"'..nonce..'","seq":'..seq..',"result":['..f.result..']}'
    end
    function f.extract()if not f.inside then return end;return 0x10000,0x20000,0x30000 end
    f.driver=Wire.new(f.rpc,f.extract)
    function f.hello()check(f.driver:hello(f.scope));eq(#f.calls,1)end
    function f.begin()eq(f.driver:dispatch('generationBegin',f.scope,'thermal-1'),true)end
    function f.send(op,...)return f.driver:dispatch(op,f.scope,...)end
    function f.tail()return f.calls[#f.calls]:match('^ZTW1 %x+ %d+ 17 thermal%-1 %w+ 10000 20000 30000 ?(.*)$')end
    return f
end
local count=0
local function test(name,fn)fn();count=count+1;print('PASS '..name)end
test('import and outside-tick handshake never load DLL or call native',function()
    local loads=0;local scope=Wire.normalizeScope({epoch=1});local d=Wire.load('C:/owned/',function()end,function()loads=loads+1;return function()error('not called')end end)
    check(not d:hello(scope));eq(loads,0)
    local f=fixture();eq(f.scope.epoch,'17');local old=f.scope;local normalized=Wire.normalizeScope(old);check(normalized~=old);eq(normalized.epoch,'17')
end)
test('explicit hello is exactly one call and operation requires handshake',function()
    local f=fixture();check(not f.send('generationBegin','thermal-1'));eq(#f.calls,0);f.hello();eq(f.calls[1],'ZTW1 HELLO');check(not f.driver:hello(f.scope));eq(#f.calls,1)
    f.begin();eq(f.calls[2],'ZTW1 '..nonce..' 1 17 thermal-1 generationBegin 10000 20000 30000')
end)
test('all finite operations marshal exact service argument order and reserved tokens',function()
    local f=fixture();f.hello();f.begin();local p={generation='holder-generation',rootLease='root-lease'}
    local cases={
        {'contextCurrent',{},''},{'holderSnapshot',{},''},{'materialCandidate',{'o0000000000000007'},'o0000000000000007'},{'identityCandidate',{'@system'},'@system'},
        {'identityCurrent',{{address=0x40000,class=0x50000,name='0123456789abcdef',serial=44},'o0000000000000007'},'o0000000000000007 40000 50000 0123456789abcdef 44'},
        {'holderTransact',{p,2049,'hold',{key='descriptor'},{object='o0000000000000007'}},'2049 hold descriptor o0000000000000007 - - holder-generation root-lease',n=6},
        {'holderTransact',{p,2049,'verify',{key='descriptor'},nil,'native-ticket'},'2049 verify descriptor - native-ticket - holder-generation root-lease',n=6},
        {'materialCreateAndHold',{p,2177,{kind='compositor'}},'2177 compositor - - - holder-generation root-lease'},
        {'materialCreateAndHold',{p,2049,{kind='encoder',tier='skin',rootToken='r0000000000000009'}},'2049 encoder skin r0000000000000009 - holder-generation root-lease'},
        {'materialConfigure',{'thermal-1','o0000000000000007'},'o0000000000000007'},{'neutralizeEncoder',{'thermal-1','o0000000000000007'},'o0000000000000007'},
        {'componentCapture',{'thermal-1',{component={GetAddress=function()return 0x60000 end},owner=0x70000}},'60000 70000'},
        {'componentCurrent',{'thermal-1','c0000000000000008',true},'c0000000000000008 1'},{'componentRead',{'thermal-1','c0000000000000008','bRenderCustomDepth'},'c0000000000000008 bRenderCustomDepth'},
        {'componentFields',{'thermal-1','c0000000000000008','arm',241},'c0000000000000008 arm 241'},
        {'componentFields',{'thermal-1','c0000000000000008','release',0},'c0000000000000008 release 0'},
        {'componentRetire',{'thermal-1','c0000000000000008'},'c0000000000000008'},
        {'componentInvoke',{'thermal-1','c0000000000000008','GetNumMaterials'},'c0000000000000008 GetNumMaterials -'},
        {'componentInvoke',{'thermal-1','c0000000000000008','GetMaterial',3},'c0000000000000008 GetMaterial 3'},
        {'componentInvoke',{'thermal-1','@system','GetConsoleVariableIntValue','r.CustomDepth'},'@system GetConsoleVariableIntValue r.CustomDepth'},
        {'componentReplaceField',{'thermal-1','c0000000000000008','bRenderCustomDepth',false,true,false},'c0000000000000008 bRenderCustomDepth 0 1 0'},
        {'componentReplaceMaterial',{'thermal-1','c0000000000000008',2,{object='o0000000000000007'},{object='o0000000000000008'},true,{index=8,nativeTicket='ticket'}},'c0000000000000008 2 o0000000000000007 o0000000000000008 1 8 ticket 0'},
        {'componentReplaceMaterial',{'thermal-1','c0000000000000008',2,{object='o0000000000000007'},{null=true},true,{null=true}},'c0000000000000008 2 o0000000000000007 - 1 0 - 1'},
        {'camera',{'thermal-1','activate','o0000000000000007',9},'activate o0000000000000007 9'},
        {'generationEnd',{'thermal-1',true},'1'},
    }
    for _,c in ipairs(cases)do local before=#f.calls;local result,why=f.send(c[1],table.unpack(c[2],1,c.n or #c[2]));check(result==true,c[1]..': '..tostring(why));eq(#f.calls,before+1);eq(f.tail(),c[3])end
end)
test('result arrays preserve nil positions and exact Lua return counts',function()
    local f=fixture();f.hello();f.result='false,null';local r=table.pack(f.send('generationBegin','thermal-1'));eq(r.n,2);eq(r[1],false);eq(r[2],nil)
end)
test('component tuple schema rejects unknown action tags and cross-generation tokens before dispatch',function()
    local f=fixture();f.hello();f.begin();local before=#f.calls
    for _,tag in ipairs({0,240,245,255,241.5})do check(not f.send('componentFields','thermal-1','c0000000000000008','arm',tag))end
    check(not f.send('componentFields','thermal-1','c0000000000000008','release',241))
    check(not f.send('componentFields','thermal-1','c0000000000000008','write',241))
    check(not f.send('componentFields','wrong','c0000000000000008','arm',241))
    eq(#f.calls,before)
end)
test('ready stencil validValues string keys become bounded numeric keys',function()
    local f=fixture();f.hello();f.result='{"reflection":{"stencilMask":{"validValues":{"0":true,"9":true}}}}'
    local r=f.send('generationBegin','thermal-1');check(r.reflection.stencilMask.validValues[0]);check(r.reflection.stencilMask.validValues[9]);eq(r.reflection.stencilMask.validValues['9'],nil)
end)
test('real Wire and NativePort accept correlated Pending progress0 0 1 1 2 without granting readiness',function()
    local f=fixture();f.hello()
    local port=NativePort.new(function(op,scope,...)return f.driver:dispatch(op,scope,...)end)
    check(port:setScope(f.scope))
    for sequence,step in ipairs({0,0,1,1,2})do
        f.result='{"contract":"'..NativePort.CONTRACT..'","status":"Pending","step":'..step..'}'
        local result,why=port:begin('thermal-1');check(type(result)=='table',why)
        eq(result.contract,NativePort.CONTRACT);eq(result.status,'Pending');eq(result.step,step)
        eq(result.ready,nil);eq(result.writerPermission,nil);eq(port.ordinaryAllowed,false)
        eq(#f.calls,sequence+1)
        eq(f.calls[#f.calls],'ZTW1 '..nonce..' '..sequence..' 17 thermal-1 generationBegin 10000 20000 30000')
        check(f.driver:ready(),'repeated progress must leave the correlated transport open')
    end
end)
test('identical Pending payload cannot bypass stale nonce or replayed response sequence',function()
    for _,fault in ipairs({'nonce','sequence'})do
        local f=fixture();f.hello()
        local port=NativePort.new(function(op,scope,...)return f.driver:dispatch(op,scope,...)end)
        check(port:setScope(f.scope))
        local pending='{"contract":"'..NativePort.CONTRACT..'","status":"Pending","step":0}'
        f.result=pending;local first=port:begin('thermal-1');eq(first.step,0)
        f.raw='{"nonce":"'..(fault=='nonce'and string.rep('b',32)or nonce)..'","seq":'..(fault=='sequence'and'1'or'2')..',"result":['..pending..']}'
        local result,why=port:begin('thermal-1');eq(result,nil);eq(why,'reply session/shape')
        check(not f.driver:ready(),'correlation failure must poison transport despite matching progress')
        local calls=#f.calls;check(not port:begin('thermal-1'));eq(#f.calls,calls)
    end
end)
test('stale nonce sequence duplicate keys and malformed envelope poison transport',function()
    for _,raw in ipairs({
        '{"nonce":"'..string.rep('b',32)..'","seq":1,"result":[true]}',
        '{"nonce":"'..nonce..'","seq":0,"result":[true]}',
        '{"nonce":"'..nonce..'","seq":1,"seq":1,"result":[true]}',
        '{"nonce":"'..nonce..'","seq":1,"result":{}}',
        '{"nonce":"'..nonce..'","seq":1,"result":[true],"extra":1}',
    })do local f=fixture();f.hello();f.raw=raw;check(not f.send('generationBegin','thermal-1'));local n=#f.calls;check(not f.send('generationBegin','thermal-1'));eq(#f.calls,n);check(not f.driver:ready())end
end)
test('bounded parser rejects oversized NUL deep noninteger nonASCII and executable suffix',function()
    for _,value in ipairs({string.rep('x',4097),'{}\0','{"result":'..string.rep('[',18)..'true'..string.rep(']',18)..'}',
        '{"nonce":"'..nonce..'","seq":1,"result":[1e99]}','{"nonce":"'..nonce..'","seq":1,"result":[01]}',
        '{"nonce":"'..nonce..'","seq":1,"result":["\195\169"]}','{};os.execute("bad")'})do
        local f=fixture();f.hello();f.raw=value;check(not f.send('generationBegin','thermal-1'));check(not f.driver:ready())
    end
end)
test('uncertain native throw or zero returns is terminal with no automatic retry',function()
    for _,kind in ipairs({'throw','zero'})do local f=fixture();f.hello();f[kind]=true;check(not f.send('generationBegin','thermal-1'));local n=#f.calls;check(not f.send('generationBegin','thermal-1'));eq(#f.calls,n)end
end)
test('native callback reentry invalidates outer reply and never sends nested work',function()
    local f=fixture();f.hello();f.hook=function()check(not f.send('generationBegin','thermal-1'))end;check(not f.send('generationBegin','thermal-1'));eq(#f.calls,2);check(not f.driver:ready())
end)
test('scope extractor reentry is rejected before any nested native call',function()
    local d;local calls=0;d=Wire.new(function()calls=calls+1 end,function()check(not d:hello({epoch='x'}));return 0x10000,0x20000,0x30000 end)
    check(not d:hello({epoch='x'}));eq(calls,0)
end)
test('wrong generation generic setter borrowed serial and token injection never dispatch',function()
    local f=fixture();f.hello();f.begin();local before=#f.calls
    check(not f.send('componentCurrent','other','c0000000000000008',true));check(not f.send('componentInvoke','thermal-1','c0000000000000008','SetMaterial',1));
    check(not f.send('identityCurrent',{address=0x40000,class=0x50000,name='0123456789abcdef',serial=0},'o0000000000000007'))
    check(not f.send('camera','thermal-1','activate','o0000000000000007\nother',9));check(not f.send('arbitraryOperation'));eq(#f.calls,before)
end)
test('oversized compact command is rejected before native call',function()
    local f=fixture();f.hello();f.begin();local before=#f.calls
    check(not f.send('holderTransact',{generation=string.rep('g',128),rootLease=string.rep('l',128)},2049,'verify',{key=string.rep('k',128)},nil,string.rep('t',128)));eq(#f.calls,before)
end)
test('lazy loader uses only owned DLL and exact export after private scope',function()
    local f=fixture();local n=0;local d=Wire.load('C:/owned',f.extract,function(path,name)n=n+1;eq(path,'C:/owned/ZoneFPVNative.dll');eq(name,'zonefpv_thermal_rpc');return f.rpc end)
    check(d:hello(f.scope));eq(n,1);eq(d:dispatch('generationBegin',f.scope,'thermal-1'),true);eq(n,1)
end)
test('opaque handles retain exact 16 lower hex digits including10 15 and16',function()
    local f=fixture();f.hello();f.begin()
    for _,id in ipairs({10,15,16})do local h='o'..string.format('%016x',id);eq(f.send('materialCandidate',h),true);eq(f.tail(),h)end
    local before=#f.calls;check(not f.send('materialCandidate','o10'));check(not f.send('materialCandidate','o000000000000000A'));eq(#f.calls,before)
end)
test('actual wire plus backend cancel before generationBegin uses zero cleanup RPC',function()
    local f=fixture();f.hello()
    local Backend=dofile(here..'../../../mod/Scripts/thermal_backend.lua')
    local backend=Backend.new(function(op,scope,...)return f.driver:dispatch(op,scope,...)end)
    check(backend:start(f.scope,3));local before=#f.calls;check(backend:stop('cancel queued start'))
    local s=backend:status();check(s.state=='idle'and s.cleanupAcknowledged and s.emptyGeneration and s.encodersNeutralized and s.cameraRowRemoved)
    backend:step(f.scope,0);eq(#f.calls,before)
    check(backend:start(f.scope,4));eq(#f.calls,before)
end)
test('generationPrepare uses only existing exact generation and scope without creating one',function()
    local f=fixture();f.hello();local before=#f.calls
    check(not f.send('generationPrepare','thermal-1'));eq(#f.calls,before)
    f.begin();before=#f.calls;f.result='{"contract":"ZoneFPV.ThermalWriter/1","status":"Pending","step":4,"prepareOnly":true}'
    local value=f.send('generationPrepare','thermal-1');check(value.prepareOnly and value.step==4)
    eq(f.calls[#f.calls],'ZTW1 '..nonce..' 2 17 thermal-1 generationPrepare 10000 20000 30000')
    check(not f.send('generationPrepare','other'));check(not f.send('generationPrepare','thermal-1',1));eq(#f.calls,before+1)
    f.inside=false;check(not f.send('generationPrepare','thermal-1'));eq(#f.calls,before+1)
end)
test('component retirement preserves exact generation token schema and lost reply poisons further acquisition',function()
    local f=fixture();f.hello();f.begin();local before=#f.calls
    check(not f.send('componentRetire','other','c0000000000000008'))
    check(not f.send('componentRetire','thermal-1','c0000000000000008',true))
    check(not f.send('componentRetire','thermal-1','o0000000000000008'));eq(#f.calls,before)
    eq(f.send('componentRetire','thermal-1','c0000000000000008'),true);eq(f.tail(),'c0000000000000008')
    f.zero=true;check(not f.send('componentRetire','thermal-1','c0000000000000009'))
    local lost=#f.calls;f.zero=false
    check(not f.send('componentCapture','thermal-1',{component=0x60000,owner=0x70000}));eq(#f.calls,lost)
    check(not f.driver:ready(),'uncertain retirement delivery cannot continue evicting or acquiring tokens')
end)
test('terminal quarantine has an explicit finite opcode and releases only a correlated nonclean generation receipt',function()
    local f=fixture();f.hello();local before=#f.calls
    check(not f.send('generationQuarantine','thermal-1'));eq(#f.calls,before);f.begin();before=#f.calls
    check(not f.send('generationQuarantine','other'));check(not f.send('generationQuarantine','thermal-1',true));eq(#f.calls,before)
    f.result='{"closed":true,"quarantined":true,"fieldDebt":7}'
    local result=f.send('generationQuarantine','thermal-1');check(result.closed and result.quarantined);eq(result.fieldDebt,7)
    eq(f.calls[#f.calls],'ZTW1 '..nonce..' 2 17 thermal-1 generationQuarantine 10000 20000 30000')
    f.result='true';eq(f.send('generationBegin','thermal-2'),true)
    for _,bad in ipairs({'{"closed":true,"quarantined":false,"fieldDebt":1}',
        '{"closed":true,"quarantined":true,"fieldDebt":0}','{"closed":true,"quarantined":true,"fieldDebt":513}',
        '{"closed":false,"quarantined":true,"fieldDebt":1}'})do
        local b=fixture();b.hello();b.begin();b.result=bad;b.send('generationQuarantine','thermal-1');local calls=#b.calls
        check(not b.send('generationBegin','thermal-2'));eq(#b.calls,calls)
    end
end)
test('field batch marshals exact ordered unique component prefix with fixed limits',function()
    local f=fixture();f.hello();f.begin()
    local handles={};for i=1,8 do handles[i]='c'..string.format('%016x',i)end
    f.result='{"consumed":3,"items":[{"handle":"'..handles[1]..'","ok":true,"owned":3,"changed":true,"retired":false}],"deferred":true}'
    local result=f.send('componentFieldsBatch','thermal-1','arm',242,handles)
    eq(result.consumed,3);check(result.deferred)
    eq(f.tail(),'arm 242 8 '..table.concat(handles,' '))
    f.result='true';eq(f.send('componentFieldsBatch','thermal-1','release',0,{handles[1]}),true)
    eq(f.tail(),'release 0 1 '..handles[1])
    check(#f.calls[#f.calls]<=Wire.MAX_INPUT)
end)
test('field batch rejects malformed lists and scope before any native dispatch',function()
    local f=fixture();f.hello();f.begin();local h='c0000000000000001';local before=#f.calls
    for _,v in ipairs({{}, {h,h},{'o0000000000000001'},{'c1'}, {[1]=h,[3]='c0000000000000003'},
        {h,extra=true},setmetatable({h},{__index=function()error('must not enter')end})})do
        check(not f.send('componentFieldsBatch','thermal-1','arm',242,v))
    end
    local big={};for i=1,9 do big[i]='c'..string.format('%016x',i)end
    check(not f.send('componentFieldsBatch','thermal-1','arm',242,big))
    check(not f.send('componentFieldsBatch','thermal-1','arm',240,{h}))
    check(not f.send('componentFieldsBatch','thermal-1','release',241,{h}))
    check(not f.send('componentFieldsBatch','other','release',0,{h}))
    check(not f.send('componentFieldsBatch','thermal-1','audit',0,{h}))
    check(not f.send('componentFieldsBatch','thermal-1','arm',242,{h},true))
    eq(#f.calls,before)
    f.inside=false;check(not f.send('componentFieldsBatch','thermal-1','release',0,{h}));eq(#f.calls,before)
end)
test('lost field-batch delivery poisons transport without clearing its generation',function()
    local f=fixture();f.hello();f.begin();f.zero=true
    check(not f.send('componentFieldsBatch','thermal-1','release',0,{'c0000000000000001'}))
    local before=#f.calls;f.zero=false
    check(not f.send('generationBegin','thermal-2'));check(not f.send('componentCapture','thermal-1',{component=0x60000,owner=0x70000}))
    eq(#f.calls,before);check(not f.driver:ready())
end)
test('render refresh preserves exact field schema and rejects malformed refresh requests before dispatch',function()
    local f=fixture();f.hello();f.begin();local h='c0000000000000001'
    check(f.send('componentFields','thermal-1',h,'refresh',242));eq(f.tail(),h..' refresh 242')
    check(f.send('componentFieldsBatch','thermal-1','refresh',241,{h}));eq(f.tail(),'refresh 241 1 '..h)
    local before=#f.calls
    for _,tag in ipairs({0,240,245,241.5})do
        check(not f.send('componentFields','thermal-1',h,'refresh',tag))
        check(not f.send('componentFieldsBatch','thermal-1','refresh',tag,{h}))
    end
    check(not f.send('componentFieldsBatch','thermal-1','refresh',242,{h,h}))
    check(not f.send('componentFieldsBatch','other','refresh',242,{h}));eq(#f.calls,before)
end)
print('PASS '..count..' thermal wire contracts; injected RPC only, no target DLL/game execution')
