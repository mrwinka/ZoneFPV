-- Actual production Lua/NativePort; injected native replies only.
ZONEFPV_THERMAL_BACKEND_FIXTURE_ONLY=true
local B=dofile('tools/thermal-material/prototype/thermal_backend_test.lua');ZONEFPV_THERMAL_BACKEND_FIXTURE_ONLY=nil
local passed,failed=0,0
local function check(v,m)assert(v,m or'check failed')end
local function test(name,fn)local ok,why=pcall(fn);if ok then passed=passed+1;print('PASS '..name)else failed=failed+1;print('FAIL '..name..': '..tostring(why))end end
local function canonical(state)for _=1,16 do if not state.parent then return state end;state=state.parent end;error('canonical depth')end
local function generation(b)for i=1,40 do local k,v=debug.getupvalue(b.status,i);if k=='g'then return v end end end
local function module()if not arg[1]then return dofile('mod/Scripts/thermal_backend.lua')end;local h=assert(io.open(arg[1],'rb'));local raw=h:read('*a');h:close();return assert(load(raw,'@mod/Scripts/thermal_backend.lua'))()end
local function fixture(scalar)
 local f=B.fixture(true,true);f.ready.componentFieldsBatch=true;f.ready.componentCaptureBatch=true
 f.hook=function()f.clock=f.clock+.009 end;local dispatch=f.dispatch
 f.dispatch=function(op,scope,...)
  local a=table.pack(...)
  if op=='componentFields'and a[2]==f.oldToken and a[3]=='release'and f.held then
   if not f.inBatch then f.events[#f.events+1]={op=op,scope=scope,args=a};f.hook()end
   return{ok=false,reason='injected Identity9',owned=7,retryable=true}
  end
  if op=='componentCapture'and f.freshRow and a[2].component==f.freshRow.mesh then
   if f.cancelFresh then f.backend:stop('cancel fresh capture')end
   if f.rejectFresh then if not f.inBatch then f.events[#f.events+1]={op=op,scope=scope,args=a};f.hook()end;return nil end
  end
  local value=dispatch(op,scope,...)
  if op=='componentFields'and a[2]==f.oldToken and a[3]=='release'and f.lost then return nil,'lost exact reply'end
  return value
 end
 f.backend=module().new(f.dispatch,{cooperative=true,fieldOnly=true,eventDrivenFields=true,nativeCandidateQueue=true,clock=function()return f.clock end});f.active()
 function f.tick()f.now=(f.now or 0)+1/30;local n=#f.events;local active=f.backend:status().state=='active';f.step(f.now);check(#f.events-n<=2);if active then check(#f.events-n<=1,'9ms/4ms active quota')end end
 function f.wait(fn,n)for i=1,n or 180 do if fn()then return i-1 end;f.tick()end end
 f.rootA=scalar and'native-alias-scalar-source'or{};f.old=f.record(1,f.rootA)
 check(f.backend:offerComponent(f.discovery(f.old),'clothing',300^2))
 check(f.wait(function()return f.old.mesh.bRenderCustomDepth and not f.backend:status().logicalPhasePending end))
 f.oldEntry=generation(f.backend).records[1];f.oldProof=f.oldEntry.record.ownership;f.oldToken=f.oldProof.nativeToken
 function f.retire(clean)
  check(f.backend:retireRoot(f.rootA,'old source departed'))
  if clean then check(f.wait(function()return f.backend:sourceRootClosed(f.rootA)end,300),'all old exact leases must close')
  else check(f.wait(function()return f.backend:status().rootCleanupDebt>0 and not f.backend:status().logicalPhasePending end,180),'held old root')end
 end
 function f.fresh()
  f.rootB={};local row=f.record(1,f.rootB);row.ownership.owner=f.old.ownership.owner
  for _,proof in pairs(f.proofs)do if proof.identity.object==row.mesh then proof.owner=f.oldProof.owner;proof.root=f.oldProof.root;proof.rootToken=f.oldProof.rootToken end end
  f.freshRow=row;check(f.backend:offerComponent(f.discovery(row),'clothing',300^2));return row
 end
 function f.assertNoFreshARM(from)
  local token
  for _,e in ipairs(generation(f.backend).records)do if e.record.mesh==f.freshRow.mesh then token=e.record.ownership.nativeToken end end
  for index=from or 1,#f.events do local e=f.events[index]
   if e.op=='componentFields'then check(not(e.args[2]==token and e.args[3]=='arm'),'denied alias must not arm')end
   if e.op=='componentFieldsBatch'and e.args[2]=='arm'then for _,t in ipairs(e.args[4])do check(t~=token,'denied alias must not batch arm')end end
  end
 end
 return f
end

test('clean table-source A remains revoked while distinct fresh B reaches fields',function()
 local f=fixture();f.retire(true);local row=f.fresh();local frame=f.wait(function()return row.mesh.bRenderCustomDepth end)
 check(frame,'new positive ticket cannot inherit an ACK-clean old fence');check(not f.backend:offerComponent(f.discovery(f.old),'skin',1))
 check(f.backend:sourceRootClosed(f.rootA));print('MODEL cleanAlias freshHotUpdate='..frame)
end)
test('held Identity9 leaf does not revoke a distinct positive fresh leaf',function()
 local f=fixture();f.held=true;f.retire(false);local row=f.fresh()
 check(f.wait(function()return row.mesh.bRenderCustomDepth end,120),'different positively captured leaf reaches its own fields')
 check(f.old.mesh.bRenderCustomDepth and not f.nativeRetired[f.oldToken])
 check(not f.backend:sourceRootClosed(f.rootA)and f.backend:status().rootCleanupDebt>0)
 check(not f.backend:offerComponent(f.discovery(f.old),'skin',1),'old source remains revoked')
end)
test('a positive different leaf cannot discharge a lost old release ACK',function()
 local f=fixture();f.lost=true;f.retire(false);local row=f.fresh()
 check(f.wait(function()return row.mesh.bRenderCustomDepth end,120))
 check(not f.backend:sourceRootClosed(f.rootA)and not f.nativeRetired[f.oldToken])
 check(f.backend:status().rootCleanupDebt>0,'unknown old closure remains charged')
end)
test('same held address cannot be reoffered under a fresh source table',function()
 local f=fixture();f.held=true;f.retire(false);local captures=f.backend:status().captureCalls
 check(not f.backend:offerComponent(f.discovery(f.old,{}),'skin',1),'an address is not an independent leaf')
 for _=1,90 do f.tick()end
 check(f.backend:status().captureCalls==captures and not f.nativeRetired[f.oldToken]and f.old.mesh.bRenderCustomDepth)
end)
test('same held native token in a different-address envelope cannot split revocation',function()
 local f=fixture();f.held=true;f.retire(false);local from=#f.events+1;local row=f.fresh();local token
 for k,p in pairs(f.proofs)do if p.identity.object==row.mesh then token=k;p.nativeToken=f.oldToken end end
 for _=1,120 do f.tick()end
 check(token and not row.mesh.bRenderCustomDepth and not f.backend:sourceRootClosed(f.rootA))
 f.assertNoFreshARM(from)
end)
test('old source retirement cannot retire the current independent group',function()
 local f=fixture();f.held=true;f.retire(false);local row=f.fresh()
 check(f.wait(function()return row.mesh.bRenderCustomDepth and not f.backend:status().logicalPhasePending end,120))
 local g=generation(f.backend);local oldGroup=f.oldEntry.group;local newEntry
 for _,e in ipairs(g.records)do if e.record.mesh==row.mesh then newEntry=e end end
 check(newEntry and newEntry.group~=oldGroup and newEntry.group.state=='active')
 check(f.backend:retireRoot(f.rootA,'repeat old source retirement'))
 for _=1,90 do f.tick()end
 check(row.mesh.bRenderCustomDepth and newEntry.group.state=='active'and not f.nativeRetired[newEntry.record.ownership.nativeToken])
end)
test('retiring the fresh group preserves the old held debt and source fence',function()
 local f=fixture();f.held=true;f.retire(false);local row=f.fresh()
 check(f.wait(function()return row.mesh.bRenderCustomDepth and not f.backend:status().logicalPhasePending end,120))
 check(f.backend:retireRoot(f.rootB,'new source departed'))
 check(f.wait(function()return f.backend:sourceRootClosed(f.rootB)end,180),'new exact lease closes independently')
 check(f.old.mesh.bRenderCustomDepth and not f.nativeRetired[f.oldToken]and not f.backend:sourceRootClosed(f.rootA))
 check(not f.backend:offerComponent(f.discovery(f.old),'skin',1))
end)
test('legacy scalar source fence never becomes the native alias renewal shortcut',function()
 local f=fixture(true);f.retire(true);local row=f.fresh();for _=1,120 do f.tick()end
 check(not row.mesh.bRenderCustomDepth and not f.backend:offerComponent(f.discovery(f.old),'skin',1));f.assertNoFreshARM()
end)
test('foreign fresh capture envelope cannot rotate an old native alias',function()
 local f=fixture();f.retire(true);local oldState=canonical(generation(f.backend).rootStates[f.oldProof.root]);local row=f.fresh()
 for _,proof in pairs(f.proofs)do if proof.identity.object==row.mesh then proof.owner=f.identity(f.object('foreign-owner'))end end
 for _=1,120 do f.tick()end
 check(not row.mesh.bRenderCustomDepth and canonical(generation(f.backend).rootStates[f.oldProof.root])==oldState)
end)
test('stale native capture rejection cannot rotate an old native alias',function()
 local f=fixture();f.retire(true);local oldState=canonical(generation(f.backend).rootStates[f.oldProof.root]);f.rejectFresh=true;local row=f.fresh()
 for _=1,120 do f.tick()end
 check(not row.mesh.bRenderCustomDepth and canonical(generation(f.backend).rootStates[f.oldProof.root])==oldState)
end)
test('callback cancellation of fresh capture grants no fields or alias renewal',function()
 local f=fixture();f.retire(true);f.cancelFresh=true;local row=f.fresh()
 check(f.wait(function()return f.backend:status().state=='idle'end,600),'normal cancellation closes generation')
 check(not row.mesh.bRenderCustomDepth and not f.old.mesh.bRenderCustomDepth)
end)
test('old closed-group compaction preserves current B alias and joined C revocation',function()
 local f=fixture();f.retire(true);local b=f.fresh();check(f.wait(function()return b.mesh.bRenderCustomDepth and not f.backend:status().logicalPhasePending end))
 local g=generation(f.backend);local state=canonical(g.rootStates[f.rootB]);check(canonical(g.rootStates[f.oldProof.root])==state)
 for i=1,510 do check(f.backend:offerComponent(f.discovery(f.record(1,'filler-root')),'skin',100000000+i))end
 local cRoot={};local c=f.record(1,cRoot);c.ownership.owner=f.old.ownership.owner
 for _,p in pairs(f.proofs)do if p.identity.object==c.mesh then p.owner=f.oldProof.owner;p.root=f.oldProof.root;p.rootToken=f.oldProof.rootToken end end
 check(f.backend:offerComponent(f.discovery(c),'clothing',300^2),'compaction admits next record')
 check(g.rootStates[f.oldProof.root]and canonical(g.rootStates[f.oldProof.root])==state,'old A cleanup cannot erase current native B alias')
 check(f.wait(function()return c.mesh.bRenderCustomDepth and not f.backend:status().logicalPhasePending end,180))
 check(canonical(g.rootStates[cRoot])==state,'fresh C must join the current B alias')
 check(f.backend:retireRoot(f.rootB,'retire joined current alias'))
 check(f.wait(function()return not b.mesh.bRenderCustomDepth and not c.mesh.bRenderCustomDepth end,300))
 check(not f.backend:offerComponent(f.discovery(f.old),'skin',1),'old A fence survives compaction')
end)

test('compaction preserves a scalar-source fence mixed with a table native alias',function()
 local f=fixture();local scalar=f.record(1,f.oldProof.root);scalar.ownership.owner=f.old.ownership.owner
 for _,proof in pairs(f.proofs)do if proof.identity.object==scalar.mesh then proof.owner=f.oldProof.owner end end
 check(f.backend:offerComponent(f.discovery(scalar),'clothing',1))
 check(f.wait(function()return scalar.mesh.bRenderCustomDepth and not f.backend:status().logicalPhasePending end))
 f.retire(true);local b=f.fresh();for _=1,120 do f.tick()end;check(not b.mesh.bRenderCustomDepth)
 local g=generation(f.backend);local count=#g.records
 for i=1,512-count do check(f.backend:offerComponent(f.discovery(f.record(1,'mixed-fill')),'skin',100000000+i))end
 check(f.backend:offerComponent(f.discovery(f.record(1,'trigger-compaction')),'skin',1))
 local again=f.record(1,f.oldProof.root)
 check(not f.backend:offerComponent(f.discovery(again),'skin',1),'a scalar source identity stays permanently retired after compaction')
end)

print(string.format('RESULT fresh-source-alias passed=%d failed=%d',passed,failed));assert(failed==0,'source alias contracts failed')
