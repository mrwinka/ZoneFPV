-- Actual Backend/Port/Lease with injected9ms RPC, no game or native call.
ZONEFPV_THERMAL_BACKEND_FIXTURE_ONLY=true
local B=dofile('tools/thermal-material/prototype/thermal_backend_test.lua')
ZONEFPV_THERMAL_BACKEND_FIXTURE_ONLY=nil
local path=arg[1]or'mod/Scripts/thermal_backend.lua'
local passed,failed=0,0
local function check(v,m)assert(v,m or'check failed')end
local function generation(b)for i=1,40 do local k,v=debug.getupvalue(b.status,i);if k=='g'then return v end end;error('generation missing')end
local function fixture(configure)
 local f=B.fixture(true,true);f.ready.componentFieldsBatch=true;f.ready.componentCaptureBatch=true;f.ready.componentCaptureBatchMax=4
 f.hook=function()f.clock=f.clock+.009 end
 if configure then configure(f)end
 local module
 if arg[1]then local h=assert(io.open(path,'rb'));local raw=h:read('*a');h:close();module=assert(load(raw,'@mod/Scripts/thermal_backend.lua'))()else module=dofile(path)end
 f.backend=module.new(f.dispatch,{cooperative=true,fieldOnly=true,eventDrivenFields=true,nativeCandidateQueue=true,clock=function()return f.clock end})
 f.active();f.peak=0
 function f.tick()f.now=(f.now or 0)+1/30;local before=#f.events;local active=f.backend:status().state=='active';f.step(f.now);f.peak=math.max(f.peak,#f.events-before);check(#f.events-before<=2,'global serial RPC cap');if active then check(#f.events-before<=1,'9ms first active RPC must defer second under4ms soft cap')end end
 function f.wait(fn,limit)for i=1,limit or 180 do f.tick();if fn()then return i end end end
 return f
end
local function offer(f,row,bg)
 local d=f.discovery(row);check(f.backend:offerComponent(d,'clothing',bg and 20000^2 or 300^2));if bg then check(f.backend:setComponentBackground(d,true))end;return d
end
local function pair(f)
 local old=f.record(1,'old-background');local near=f.record(1,'new-foreground');local d=offer(f,old,true);offer(f,near)
 check(f.backend:retireComponent(d,'departed before capture'));f.backend:setAreaPreparing(true);return old,near
end
local function test(name,fn)local ok,why=pcall(fn);if ok then passed=passed+1;print('PASS '..name)else failed=failed+1;print('FAIL '..name..': '..tostring(why))end end

test('closed background head cannot park fresh3m foreground admission',function()
 local f=fixture();local old,near=pair(f);local frame=f.wait(function()return near.mesh.bRenderCustomDepth end)
 local s=f.backend:status();print('MODEL closed-head foregroundUpdate='..tostring(frame)..' captures='..s.captureCalls..' pending='..s.pendingRecords)
 check(frame,'live foreground stayed behind terminal background');check(not old.mesh.bRenderCustomDepth and s.captureCalls==1);check(s.componentCleanupDebt==0)
end)
test('capture-skipped background sibling cannot park a later foreground',function()
 local f=fixture();local first,bad=f.record(1,'same-background'),nil
 bad=f.record(1,'same-background');bad.ownership.owner=first.ownership.owner
 offer(f,first,true);offer(f,bad,true)
 f.captureBatchReply=function(result,candidates)for i,c in ipairs(candidates)do if result.items[i]and c.component==bad.mesh then result.items[i]={index=i,ok=false,providerStatus=9,fallback=false}end end;return result end
 local failedSibling=f.wait(function()local g=generation(f.backend);return g.records[2]and g.records[2].state=='skipped'end,120)
 check(failedSibling,'fixture must observe a real failed capture sibling')
 f.backend:setAreaPreparing(true)
 check(f.wait(function()return first.mesh.bRenderCustomDepth and not f.backend:status().logicalPhasePending end,120),'entered first sibling must finish')
 local near=f.record(1,'later-foreground');offer(f,near)
 local frame=f.wait(function()return near.mesh.bRenderCustomDepth end,180)
 print('MODEL skipped-head foregroundUpdate='..tostring(frame));check(frame,'skipped background sibling parked foreground')
end)
test('genuine unstarted background remains paused during foreground preparation',function()
 local f=fixture();local old=f.record(1,'waiting-background');offer(f,old,true);f.backend:setAreaPreparing(true)
 for _=1,90 do f.tick()end;check(f.backend:status().captureCalls==0 and not old.mesh.bRenderCustomDepth,'new background may not acquire authority')
 f.backend:setAreaPreparing(false);check(f.wait(function()return old.mesh.bRenderCustomDepth end,90),'normal background resumes when preparation closes')
end)
test('charged Identity9 debt stays owned while independent foreground progresses',function()
 local f=fixture(function(n)
  n.ready.componentFieldsBatch=false;local dispatch=n.dispatch
  n.dispatch=function(op,scope,...)
   local args=table.pack(...)
   if op=='componentFields'and args[3]=='release'then n.events[#n.events+1]={op=op,scope=scope,args=args};n.hook();return{ok=false,reason='injected Identity9',owned=7,retryable=true}end
   return dispatch(op,scope,...)
  end
 end)
 local old=f.record(1,'owned-background');local d=offer(f,old,true);check(f.wait(function()return old.mesh.bRenderCustomDepth end,120))
 check(f.backend:retireComponent(d,'owned held identity'))
 check(f.wait(function()return f.backend:status().componentCleanupDebt==1 and not f.backend:status().logicalPhasePending end,180),'exact failed debt must be retained')
 local near=f.record(1,'independent-foreground');offer(f,near);f.backend:setAreaPreparing(true)
 check(f.wait(function()return near.mesh.bRenderCustomDepth end,120),'foreign foreground admission remains live')
 check(old.mesh.bRenderCustomDepth and f.backend:status().componentCleanupDebt==1,'skip cannot restore or erase held ownership')
end)
test('cancellation while background is blocked cannot arm foreground later',function()
 local f=fixture();local old,near=pair(f);f.backend:stop('fixture cancel')
 check(f.wait(function()return f.backend:status().state=='idle'end,300),'normal bounded cleanup must finish')
 check(not old.mesh.bRenderCustomDepth and not near.mesh.bRenderCustomDepth and f.backend:status().captureCalls==0)
end)
test('pending capture callback keeps public retirement gated and continuation exact',function()
 local fg,attempts
 local f=fixture(function(n)local dispatch=n.dispatch;n.dispatch=function(op,scope,...)
  if op=='componentCapture'and fg then
   local ok,why=n.backend:retireComponent(n.discovery(fg),'callback mutation');check(not ok and why=='logical phase pending','pending public mutation remains refused');attempts=(attempts or 0)+1
  end
  return dispatch(op,scope,...)
 end end)
 local old;old,fg=pair(f);check(f.wait(function()return fg.mesh.bRenderCustomDepth end,180),'exact entered capture resumes after skip')
 check((attempts or 0)>0 and not old.mesh.bRenderCustomDepth and f.backend:status().componentCleanupDebt==0)
end)
test('multiple terminal background rows advance without recapture or cap changes',function()
 local f=fixture();local old={}
 for i=1,12 do old[i]=f.record(1,'terminal-'..i);offer(f,old[i],true)end
 local near=f.record(1,'tail-near');offer(f,near)
 for _,row in ipairs(old)do check(f.backend:retireComponent(f.discovery(row),'departed cohort'))end
 f.backend:setAreaPreparing(true);local frame=f.wait(function()return near.mesh.bRenderCustomDepth end,180)
 print('MODEL twelve-terminal foregroundUpdate='..tostring(frame));check(frame);check(f.backend:status().captureCalls==1)
 for _,row in ipairs(old)do check(not row.mesh.bRenderCustomDepth)end
end)
print(string.format('RESULT terminal-background-head passed=%d failed=%d',passed,failed))
assert(failed==0,'terminal background head contracts failed')
