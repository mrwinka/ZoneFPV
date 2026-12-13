-- Production Backend/Port/Lease; injected native replies and9ms calls only.
ZONEFPV_THERMAL_BACKEND_FIXTURE_ONLY=true
local B=dofile('tools/thermal-material/prototype/thermal_backend_test.lua');ZONEFPV_THERMAL_BACKEND_FIXTURE_ONLY=nil
local Leases=dofile('mod/Scripts/thermal_component_lease.lua')
local function prefix(path,tail)local f=assert(io.open(path,'rb'));local raw=f:read('*a');f:close();return assert(load(assert(raw:match('^(.-)local passed=0'))..tail,'@'..path))()end
local P=prefix('tools/thermal-material/prototype/thermal_native_component_adapter_test.lua','return {fixture=fixture}')
local passed,failed=0,0
local function check(v,m)assert(v,m or'check failed')end
local function test(name,fn)local ok,why=pcall(fn);if ok then passed=passed+1;print('PASS '..name)else failed=failed+1;print('FAIL '..name..': '..tostring(why))end end
local function generation(b)for i=1,40 do local k,v=debug.getupvalue(b.status,i);if k=='g'then return v end end;error('generation missing')end
local function module()
 if not arg[1]then return dofile('mod/Scripts/thermal_backend.lua')end
 local f=assert(io.open(arg[1],'rb'));local raw=f:read('*a');f:close();return assert(load(raw,'@mod/Scripts/thermal_backend.lua'))()
end
local function fixture()
 local f=B.fixture(true,true);f.ready.componentFieldsBatch=true;f.ready.componentCaptureBatch=true;f.ready.componentCaptureBatchMax=4
 f.hook=function()f.clock=f.clock+.009 end
 local dispatch=f.dispatch
 f.dispatch=function(op,scope,...)
  local args=table.pack(...)
  if f.observeClosure and f.backend then
   check(f.backend:sourceRootClosed(f.observeClosure)==false,'busy callback cannot acknowledge root closure');f.busyChecks=(f.busyChecks or 0)+1
  end
  if f.failBind and op=='componentCurrent'and args[2]==f.victimToken and args[3]==true then
   f.events[#f.events+1]={op=op,scope=scope,args=args};f.hook();return false,'injected Identity9'
  end
  local result=dispatch(op,scope,...)
  if f.dropRelease and(op=='componentFields'and args[2]==f.victimToken and args[3]=='release'
   or op=='componentFieldsBatch'and args[2]=='release')then return nil,'injected lost reply'end
  if f.wrongRelease and op=='componentFieldsBatch'and args[2]=='release'then
   for _,item in ipairs(result.items or{})do if item.handle==f.victimToken then item.handle=item.handle..'-foreign'end end
  end
  return result
 end
 f.captureBatchReply=function(result,candidates)
  for i=result.consumed+1,math.min(4,#candidates)do
   f.inBatch=true;local record=f.dispatch('componentCapture',f.scope,f.backend:status().generation,candidates[i]);f.inBatch=nil
   result.items[i]={index=i,ok=record~=nil,providerStatus=record and 2 or 9,fallback=false,record=record};result.consumed=i
  end
  result.deferred=result.consumed<#candidates;return result
 end
 -- Stop at the capture boundary even when the normal pump coalesces
 -- capture and assignment. Restore the normal budget before cleanup.
 local backend=module();local limit=backend.MAX_PURE_PHASES
 backend.MAX_PURE_PHASES=1
 f.backend=backend.new(f.dispatch,{cooperative=true,fieldOnly=true,eventDrivenFields=true,nativeCandidateQueue=true,clock=function()return f.clock end});f.active()
 function f.tick()
  f.now=(f.now or 0)+1/30;local before=#f.events;local active=f.backend:status().state=='active';f.step(f.now)
  check(#f.events-before<=2,'global serial RPC cap');if active then check(#f.events-before<=1,'9ms active call defers next beyond4ms')end
 end
 function f.wait(fn,cap)for i=1,cap or 240 do if fn()then return i-1 end;f.tick()end end
 f.root={kind='source-actor-generation'};f.rows={}
 for i=1,4 do
  local row=f.record(1,f.root)
  if i>1 then row.ownership.owner=f.rows[1].ownership.owner end
  local proof
  for _,p in pairs(f.proofs)do if p.identity.object==row.mesh then proof=p;break end end
  proof.owner=row.ownership.owner;proof.root='one-native-actor';proof.rootToken='one-native-actor'
  f.rows[i]=row;check(f.backend:offerComponent(f.discovery(row),'clothing',i))
 end
 check(f.wait(function()
  if f.backend:status().logicalPhasePending then return false end
  for _,entry in ipairs(generation(f.backend).records)do if entry.captured and not entry.lease and not entry.closed then f.victim=entry;return true end end
 end,90),'positive4-prefix must expose a safe captured/no-lease boundary')
 backend.MAX_PURE_PHASES=limit
 for _,row in ipairs(f.rows)do if row.mesh==f.victim.record.mesh then f.victimSource=row end end
 check(f.victimSource);f.victimToken=f.victim.record.ownership.nativeToken
 function f.retireVictim()check(f.backend:retireComponent(f.discovery(f.victimSource),'streamed after capture before lease'))end
 function f.victimClosed()return f.victim.closed and f.victim.lease and generation(f.backend).closedLeases[f.victim.lease]end
 return f
end
local function noVictimARM(f,first)
 for i=first or 1,#f.events do local e=f.events[i]
  if e.op=='componentFields'then check(not(e.args[2]==f.victimToken and e.args[3]=='arm'),'orphan cannot ARM')end
  if e.op=='componentFieldsBatch'and e.args[2]=='arm'then for _,t in ipairs(e.args[4])do check(t~=f.victimToken,'orphan cannot join ARM batch')end end
  check(e.op~='componentReplaceMaterial','orphan cleanup never replaces a surface')
 end
end

test('captured no-lease component reaches exact release and retirement ACK with zero ARM',function()
 local f=fixture();local first=#f.events+1;f.retireVictim();check(f.wait(function()return f.victimClosed()end),'orphan must use native release/retire')
 check(f.nativeRetired[f.victimToken]and f.victim.cleanupOnlyLease and f.victim.lease.poisoned and f.victim.lease.token.ordinaryRevoked)
 noVictimARM(f,first);check(not f.victimSource.mesh.bRenderCustomDepth and f.backend:status().componentCleanupDebt==0)
end)
test('ACK-clean captured orphan frees a real512-record admission slot',function()
 local f=fixture();f.retireVictim();check(f.wait(function()return f.victim.closed and not f.backend:status().logicalPhasePending end))
 for i=1,508 do check(f.backend:offerComponent(f.discovery(f.record(1,'fill-root')),'skin',100000+i))end
 local nextrow=f.record(1,'last-root');check(f.backend:offerComponent(f.discovery(nextrow),'skin',300^2),'closed captured slot must compact at cap')
 local found=false;for _,e in ipairs(generation(f.backend).records)do if e==f.victim then found=true end end
 check(not found and f.nativeRetired[f.victimToken],'capacity reuse requires actual retirement ACK')
end)
test('Identity9 before cleanup binding keeps captured capacity and root unclosed',function()
 local f=fixture();f.failBind=true;f.retireVictim();check(f.wait(function()return f.victim.componentDebt and not f.backend:status().logicalPhasePending end))
 check(not f.victim.closed and not f.victim.lease and not f.nativeRetired[f.victimToken]);check(not f.backend:sourceRootClosed(f.root))
 noVictimARM(f)
end)
test('wrong retirement reply cannot be substituted for an exact captured ACK',function()
 local f=fixture();f.wrongRelease=true;f.retireVictim();check(f.wait(function()return f.victim.componentDebt and not f.backend:status().logicalPhasePending end))
 check(not f.victim.closed and f.victim.lease and f.victim.lease.compoundIntent);check(not f.backend:sourceRootClosed(f.root));noVictimARM(f)
end)
test('lost native reply retains debt even if native already retired its slot',function()
 local f=fixture();f.dropRelease=true;f.retireVictim();check(f.wait(function()return f.victim.componentDebt and not f.backend:status().logicalPhasePending end))
 check(not f.victim.closed and f.victim.lease.compoundIntent and not f.backend:sourceRootClosed(f.root));noVictimARM(f)
end)
test('stop binds captured orphan only for existing whole-flight restoration',function()
 local f=fixture();local first=#f.events+1;f.backend:stop('cancel after prefix')
 check(not f.backend:sourceRootClosed(f.root),'stopping root never grants reuse')
 check(f.wait(function()return f.backend:status().state=='idle'end,600),'whole-flight cleanup closes generation')
 check(f.nativeReleased[f.victimToken]and(f.ends or 0)>0);noVictimARM(f,first)
 for _,row in ipairs(f.rows)do check(not row.mesh.bRenderCustomDepth)end
end)
test('sourceRootClosed is pure and waits for every exact captured lease ACK',function()
 local f=fixture();check(type(f.backend.sourceRootClosed)=='function')
 local first=#f.events;check(not f.backend:sourceRootClosed({})and not f.backend:sourceRootClosed(f.root));check(#f.events==first)
 check(f.wait(function()return not f.backend:status().logicalPhasePending end))
 check(f.backend:retireRoot(f.root,'victim release'))
 check(f.wait(function()return f.backend:sourceRootClosed(f.root)end,600),'all prior root leases must close')
 for _,row in ipairs(f.rows)do check(not row.mesh.bRenderCustomDepth)end
 local count=#f.events;for _=1,30 do check(f.backend:sourceRootClosed(f.root))end;check(#f.events==count,'pure closure observer may not dispatch')
 check(not f.backend:offerComponent(f.discovery(f.rows[1]),'skin',1),'observer never un-retires old source root')
end)
test('a historical closed flag without private lease ACK is never closure proof',function()
 local f=fixture();f.victim.closed=true -- Reproduce the exact old restore(no lease) result.
 check(not f.backend:sourceRootClosed(f.root),'captured/no-lease false-closed flag must stay fenced')
end)
test('uncaptured revoked root is safely known without any native acquisition',function()
 local f=fixture();check(f.wait(function()return not f.backend:status().logicalPhasePending end))
 local root={};local row=f.record(1,root);check(f.backend:offerComponent(f.discovery(row),'skin',1));check(f.backend:retireRoot(root,'uncaptured gone'))
 check(f.wait(function()return f.backend:sourceRootClosed(root)end),'uncaptured reservation closes locally first');local before=#f.events;check(f.backend:sourceRootClosed(root)and not f.backend:sourceRootClosed({}));check(#f.events==before)
end)
test('closure observer rejects an in-progress callback despite prior clean root',function()
 local f=fixture();check(f.backend:retireRoot(f.root,'all old captured'))
 check(f.wait(function()return f.backend:sourceRootClosed(f.root)end,600));f.observeClosure=f.root
 local row=f.record(1,{});check(f.backend:offerComponent(f.discovery(row),'skin',1));check(f.wait(function()return(f.busyChecks or 0)>0 end))
 f.observeClosure=nil
end)
test('cleanup acquire crosses poisoned field manager only with fresh restoring proof',function()
 local p=P.fixture();p.adapterScope.fieldOnly=true;p.adapter=p.port:componentAdapter('generation-1',p.adapterScope)
 local record=assert(p.port:capture('generation-1',p.record));local manager=Leases.new(p.adapter,{root='g',generation='g',fieldOnly=true});manager:stopAssignments()
 p.port.ordinaryAllowed=false;p.port.cancelled=true;p.reset();check(not manager:acquire(record))
 local lease=assert(manager:acquire(record,true));check(p.count('componentCurrent')==1,'capture stamp cannot replace restoring proof')
 check(lease.poisoned and lease.token.ordinaryRevoked and not manager:requestFields(lease,242))
 check(manager:requestFieldsRelease(lease));manager:step(lease);check(p.materialWrites==0 and p.fieldWrites==0)
end)
test('existing cleanup token is freshly checked and can never regain ordinary fields',function()
 local p=P.fixture();p.adapterScope.fieldOnly=true;p.adapter=p.port:componentAdapter('generation-1',p.adapterScope)
 local token=assert(p.adapter:bind(p.record));p.port.cancelled=true;p.port.ordinaryAllowed=false;p.reset()
 check(p.adapter:bind(p.record,true)==token and token.ordinaryRevoked and p.count('componentCurrent')==1)
 check(not p.adapter:ready(token));local ok=p.adapter:transactFields(token,242,false);check(not ok and p.count('componentFields')==0)
end)
test('restoring acquire cannot bypass a generic material manager',function()
 local binds=0;local adapter={claimRetention=function()return true end,bind=function()binds=binds+1;error('unexpected bind')end}
 local manager=Leases.new(adapter,{root='material-root',generation='g'});manager:stopAssignments()
 check(not manager:acquire({},true)and binds==0)
 local p=P.fixture();p.reset();check(not p.adapter:bind(p.record,true)and p.count('componentCurrent')==0)
end)

test('one transient grouped read-only bind failure recovers after bounded backoff',function()
 local f=fixture();f.failBind=true;check(f.backend:retireRoot(f.root,'retired grouped orphan'))
 check(f.wait(function()return f.victim.cleanupBindFailed and not f.backend:status().logicalPhasePending end))
 check(not f.backend:sourceRootClosed(f.root)and(f.victim.cleanupBindAttempts or 0)==1)
 f.failBind=false;local start=f.now
 check(f.wait(function()return f.backend:sourceRootClosed(f.root)end,180),'fresh proof must rejoin exact cleanup after a read-only failure')
 check(f.victim.cleanupBindAttempts==2 and f.nativeRetired[f.victimToken]);noVictimARM(f)
 print('MODEL transientBind recoverySeconds='..string.format('%.3f',f.now-start)..' attempts='..f.victim.cleanupBindAttempts)
end)
test('three permanent read-only bind failures remain charged without an extra attempt',function()
 local f=fixture();f.failBind=true;f.retireVictim()
 check(f.wait(function()return(f.victim.cleanupBindAttempts or 0)==3 and not f.backend:status().logicalPhasePending end,300),'same existing three-attempt bound')
 f.failBind=false;for _=1,120 do f.tick()end
 check(f.victim.cleanupBindAttempts==3 and not f.victim.closed and not f.nativeRetired[f.victimToken])
 check(not f.backend:sourceRootClosed(f.root));noVictimARM(f)
end)
test('read-only cleanup backoff does not monopolize independent foreground admission',function()
 local f=fixture();f.failBind=true;f.retireVictim()
 check(f.wait(function()return f.victim.componentDebt and not f.backend:status().logicalPhasePending end))
 local row=f.record(1,{});check(f.backend:offerComponent(f.discovery(row),'skin',300^2))
 check(f.wait(function()return row.mesh.bRenderCustomDepth end,90),'foreground shares original RPC/time quota')
 check(not f.victim.closed and not f.nativeRetired[f.victimToken]);noVictimARM(f)
end)
test('world abandonment cancels any future read-only bind retry without old callbacks',function()
 local f=fixture();f.failBind=true;f.retireVictim()
 check(f.wait(function()return f.victim.componentDebt and not f.backend:status().logicalPhasePending end))
 check(f.backend:abandon('fixture world changed'));local before=#f.events
 for _=1,120 do f.tick()end
 check(#f.events==before and not f.backend:sourceRootClosed(f.root),'stale world cannot supply retry authority')
end)

print(string.format('RESULT captured-cleanup passed=%d failed=%d',passed,failed));assert(failed==0,'captured cleanup contracts failed')
