-- Execute the actual main policy, call site and passive reporter blocks.
local f=assert(io.open('mod/Scripts/main.lua','rb'));local source=f:read('a');f:close()
local a=assert(source:find('local function canPrewarmScannerIcon(context)',1,true))
local b=assert(source:find('publishScan,abandonScan,prewarmScan=',a,true))
local block=source:sub(a,b-1)..'\nreturn canPrewarmScannerIcon'
local now=100
local function setup()
    local context={key='current',pc={}}
    local sample={known=true,observed=now,ram=2000,commit=6000,used=400000,maximum=786432}
    local calls=0
    local env={os={clock=function()return now end},type=type,resourceGuard={sample=sample,level=0},
        ownerEpoch={current=context},ownerContext={same=function(x,y)return x and y and x.key==y.key end},
        resourcePolicy={claimed=function(s)return s.used end}}
    env.localController={get=function()calls=calls+1;return context.pc end}
    env.ownerContext.matchesCurrent=function(c,pc)return c==context and pc==context.pc end
    local policy=assert(load(block,'@actual-main-optional-icon-policy','t',env))()
    return policy,env,context,sample,function()return calls end
end
do
 local policy,e,c,s,calls=setup();assert(policy(c)==true and calls()==1)
 for _,change in ipairs({function()e.session={}end,function()s.ram=0 end,function()s.commit=1535 end,
    function()s.observed=98.9 end,function()s.observed=101 end,function()s.known=false end,
    function()e.resourceGuard.level=2 end,
    function()s.maximum=s.used+32767 end,function()e.ownerEpoch.current={key='other'}end})do
    policy,e,c,s,calls=setup()
    change();assert(policy(c)==false and calls()==0,'blocked optional work must not query Unreal')
 end
 policy,e,c,s,calls=setup();e.resourceGuard.level=1;s.ram=1;s.commit=1536;s.maximum=s.used+32768
 s.memoryFallback=true;s.objectFallback=true;s.objectIncreaseLimited=true
 assert(policy(c)==true and calls()==1,'bounded essential atlas must remain available at the soft budget limit')
 print('PASS actual essential atlas policy accepts the soft budget limit and skips engine queries at hard limits')
end
do
 local policy,e,c,s,calls=setup()
 e.localController.get=function()e.session={};return c.pc end
 assert(policy(c)==false,'entry during backlink check must revoke the allocation')
 policy,e,c,s=setup();e.ownerContext.matchesCurrent=function()e.ownerEpoch.current={key=c.key};return true end
 assert(policy(c)==false,'same-key epoch replacement must revoke in-flight allocation')
 policy,e,c,s=setup();e.ownerContext.matchesCurrent=function()local copy={};for k,v in pairs(s)do copy[k]=v end;e.resourceGuard.sample=copy;return true end
 assert(policy(c)==false,'a new resource publication must be reconsidered next step')
 print('PASS actual native-boundary policy rechecks session, epoch and resource publication')
end
do
 a=assert(source:find("    if not session and type(prewarmScan)=='function'then",1,true))
 b=assert(source:find('    -- Reductions must precede',a,true))
 local run=source:sub(a,b-1);local calls=0
 local e={type=type,current={},tickNow=100,markStage=function()end}
 e.prewarmScan=function(c,t)assert(c==e.current and t==100);calls=calls+1 end
 local step=assert(load(run,'@actual-main-idle-icon-callsite','t',e));step();assert(calls==1)
 e.session={};step();assert(calls==1,'flight callback must never prewarm')
 e.session=nil;e.prewarmScan=nil;step();assert(calls==1,'older fixture/provider without optional API must remain valid')
 print('PASS actual call site makes at most one idle step and none in flight')
end
do
 local needle="    attempt('scanner',function()if abandonScan then abandonScan(current,current==nil)end end)"
 local start=assert(source:find(needle,1,true));local calls=0
 local e={attempt=function(_,fn)fn()end,current={key='fresh'}}
 e.abandonScan=function(c,park)calls=calls+1;assert(c==e.current and park==(e.current==nil))end
 local step=assert(load(source:sub(start,start+#needle-1),'@actual-main-scanner-disposal','t',e))
 step();e.current=nil;step();assert(calls==2)
 assert(not source:find('parkedScanner',1,true),'idle prewarm must not depend on an active-flight-only lease')
 print('PASS actual epoch disposal passes fresh authority or parks the private UI during loading')
end
do
 a=assert(source:find('                    local heapOK,heap=',1,true))
 b=assert(source:find('                    if lastVisionRestore then',a,true))
 local run=source:sub(a,b-1);local lines={};local reads=0
 local e={pcall=pcall,rawlen=rawlen,debug={getregistry=function()return {1,2,3}end},
    collectgarbage=function(mode)assert(mode=='count','reporter must never trigger collection');reads=reads+1;return 123.5 end,
    duration=function(n)return string.format('%.3f',n)end,emit=function(s)lines[#lines+1]=s end}
 local step=assert(load(run,'@actual-main-passive-heap-report','t',e));step()
 assert(reads==1 and lines[1]=='lua_heap_kib=123.500\n'and lines[2]=='lua_registry_sequence_length=3.000\n')
 e.collectgarbage=function()error('unavailable')end;e.debug.getregistry=function()error('unavailable')end;step()
 assert(lines[3]=='lua_heap_kib=unavailable\n'and lines[4]=='lua_registry_sequence_length=unavailable\n')
 print('PASS actual passive heap report reads counts only and preserves reporting on unsupported hosts')
end
