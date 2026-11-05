-- Actual Backend/Port/Lease. Native replies model the independently executed
-- actual Provider old-index19 free-slot/new-index26 same-address contract.
ZONEFPV_THERMAL_BACKEND_FIXTURE_ONLY=true
local B=dofile('tools/thermal-material/prototype/thermal_backend_test.lua')
ZONEFPV_THERMAL_BACKEND_FIXTURE_ONLY=nil
local passed=0;local focus=os.getenv('ZONEFPV_EXTINCTION_FOCUS')
local function check(v,m)assert(v,m or'check failed')end
local function test(name,fn)if focus and not name:find(focus,1,true)then return end;fn();passed=passed+1;print('PASS '..name)end
local function backend()
 local path=os.getenv('ZONEFPV_EXTINCTION_BACKEND');if not path then return dofile('mod/Scripts/thermal_backend.lua')end
 local h=assert(io.open(path,'rb'));local text=h:read('*a');h:close();return assert(load(text,'@mod/Scripts/thermal_backend.lua'))()
end
local function generation(f)for index=1,40 do local key,value=debug.getupvalue(f.backend.status,index);if key=='g'then return value end end end
local function fixture(cap)
 local f=B.fixture(true,true);f.ready.componentFieldsBatch=true;f.ready.componentSettleExtinct=cap~=false
 f.backend=backend().new(f.dispatch,{cooperative=true,fieldOnly=true,eventDrivenFields=true,clock=function()return f.clock end})
 f.hook=function()f.clock=f.clock+.009 end;f.active()
 f.sourceA={};f.old=f.record(1,f.sourceA);check(f.backend:offerComponent(f.discovery(f.old),'clothing',300^2))
 function f.tick()
  f.now=(f.now or 0)+1/30;local before=#f.events;local active=f.backend:status().active;f.step(f.now)
  local calls=#f.events-before;check(calls<=(active and 1 or 2),'9ms active/4ms soft boundary remains unchanged')
 end
 for _=1,120 do if f.old.mesh.bRenderCustomDepth and not f.backend:status().logicalPhasePending then break end;f.tick()end
 check(f.old.mesh.bRenderCustomDepth);f.entry=generation(f).records[1];f.oldToken=f.entry.record.ownership.nativeToken
 f.releaseCalls=0;f.settleCalls=0;f.ackCount=0;f.rpcReplies={};f.batchFallback={[f.oldToken]=true}
 f.hook=function(op,...)
  f.clock=f.clock+.009;local a=table.pack(...)
  if op=='componentFields'and a[2]==f.oldToken and a[3]=='release'then
   f.releaseCalls=f.releaseCalls+1;f.rpcReplies.componentFields=table.pack({ok=false,reason='component_field:status=9;host=0',owned=7,retryable=true})
  elseif op=='componentFields'or op=='componentFieldsBatch'and a[2]=='arm'then f.rpcReplies.componentFields=nil
  elseif op=='componentSettleExtinct'then
   check(a[2]==f.oldToken,'probe must retain exact OLD token');f.settleCalls=f.settleCalls+1
   local result={settled=false,owned=7,retired=false,reason='old weak slot not yet extinct'}
   if f.extinct then
    -- This is the native private ledger commit, never an old UObject setter.
    for _,field in pairs(f.tupleNative[f.oldToken])do field.owned=false end
    f.nativeReleased[f.oldToken]=true;f.nativeRetired[f.oldToken]=true;f.ackCount=f.ackCount+1
    result={settled=true,owned=0,retired=true,reason='exact old weak slot extinct; retired'}
   end
   if f.result then result=f.result(result)end
   f.rpcReplies.componentSettleExtinct=table.pack(result)
  end
 end
 check(f.backend:retireRoot(f.sourceA,'old discovery departed'))
 for _=1,600 do f.tick()end
 check(f.entry.activeDebtRetries==3 and f.entry.lease.compoundIntent and f.releaseCalls==4,'three ordinary retries stay exhausted with exact debt held')
 function f.publish()
  f.backend:updateComponentDistance(f.discovery(f.old),300^2,false)
 end
 function f.fresh()
  local sourceB={};local row=f.record(1,sourceB);local id=row.ownership.identity
  id.address=f.old.mesh.address;row.mesh.address=f.old.mesh.address
  id.serial=f.old.mesh.serial+1;row.mesh.serial=id.serial;id.name=f.old.mesh.name;row.mesh.name=id.name
  row.ownership.owner=f.entry.record.ownership.owner
  for _,proof in pairs(f.proofs)do if proof.identity.object==row.mesh then
   proof.owner=f.entry.record.ownership.owner;proof.root=f.entry.record.ownership.root;proof.rootToken=f.entry.record.ownership.rootToken
  end end
  f.freshRow=row;f.freshSource=sourceB;return row
 end
 function f.reoffer()
  return f.backend:offerComponent(f.discovery(f.freshRow,f.freshSource),'clothing',300^2)
 end
 return f
end
local function held(f)
 check(f.backend:status().rootCleanupDebt==1 and not f.backend:sourceRootClosed(f.sourceA))
 check(f.entry.lease.compoundIntent and not f.entry.closed,'no unknown response may erase the original held lease')
 check(f.entry.activeDebtRetries==3 and f.releaseCalls==4,'read-only settlement cannot increase write retries')
end

test('late exact old-slot extinction closes exhausted debt before a fresh same-address body captures',function()
 local f=fixture();local row=f.fresh();local writes=f.stencilWrites;f.old.mesh.alive=false;f.extinct=true
 local at=#f.events+1;local complete,admitted
 for frame=1,90 do f.publish();if not admitted then admitted=f.reoffer()end;f.tick()
  if row.mesh.bRenderCustomDepth and not f.backend:status().logicalPhasePending then complete=frame;break end
 end
 check(complete and complete<=60,'930update permanent cold fence must resolve after private positive old-ticket ACK')
 check(f.backend:sourceRootClosed(f.sourceA)and f.backend:status().componentCleanupDebt==0)
 check(f.entry.activeDebtRetries==3 and f.releaseCalls==4 and f.ackCount==1)
 check(f.stencilWrites==writes+3,'only fresh new incarnation fields may be written')
 for index=at,#f.events do local e=f.events[index]
  check(not(e.op=='componentFields'and e.args[2]==f.oldToken),'settlement cannot send another old live-leaf field transaction')
 end
 check(f.count('componentRetire')==0,'the private closed native settlement ACK avoids a second retire RPC')
 print('MODEL delayedExtinction newBodyHotUpdates='..complete..' ordinaryRetries='..f.entry.activeDebtRetries..' oldReleaseCalls='..f.releaseCalls..' nativeExtinctionACKs='..f.ackCount)
end)
test('still allocated old weak slot performs no setter and retains every charged lease',function()
 local f=fixture();local writes=f.stencilWrites;local before=f.settleCalls
 for _=1,300 do f.publish();f.tick()end;held(f)
 check(f.settleCalls>before and f.settleCalls-before<=11,'read-only observations reuse the existing one-second per-lease cadence')
 check(f.stencilWrites==writes and not f.nativeRetired[f.oldToken])
end)
test('negative zero-owned observation without positive retired ACK cannot close debt',function()
 local f=fixture();f.result=function()return{settled=false,owned=0,retired=false,reason='no positive extinction proof'}end
 local writes=f.stencilWrites;for _=1,90 do f.publish();f.tick()end;held(f);check(f.stencilWrites==writes)
end)
test('contradictory settlement result cannot mint private retirement or admit a replacement',function()
 local f=fixture();f.result=function()return{settled=true,owned=0,retired=false,reason='invalid closed proof'}end
 local row=f.fresh();local before=f.settleCalls
 for _=1,120 do f.publish();f.reoffer();f.tick()end
 held(f);check(not row.mesh.bRenderCustomDepth and f.settleCalls>before and f.settleCalls-before<=5,'uncertain replies retain ownership under the same bounded read-only cadence')
end)
test('lost positive retirement delivery retains local intent and cannot reopen the address',function()
 local f=fixture();f.extinct=true;f.old.mesh.alive=false;f.result=function()return nil end;local row=f.fresh()
 for _=1,120 do f.publish();f.reoffer();f.tick()end
 held(f);check(f.nativeRetired[f.oldToken]and not row.mesh.bRenderCustomDepth,'a native commit alone is not a delivered Lua retirement ACK')
end)
test('one transient unknown or deferred reply can later accept only a fresh positive ACK',function()
 for _,fault in ipairs({'missing','budget','malformed','expiredview'})do
  local f=fixture();f.extinct=true;f.old.mesh.alive=false;local failed=false;local preserved=false;local row=f.fresh()
  f.result=function(value)
   if not failed then failed=true
    if fault=='missing'then return nil end
    if fault=='malformed'then return{settled=true,owned=0,retired=false,reason='incomplete retirement'}end
    return{settled=false,owned=7,retired=false,reason=fault=='budget'and'host:status=12'or'view temporarily unavailable'}
   end
   return value
  end
  local complete
  for frame=1,150 do
   f.publish();f.reoffer();f.tick()
   if failed and f.entry.lease.compoundIntent and not f.entry.closed then preserved=true end
   if row.mesh.bRenderCustomDepth then complete=frame;break end
  end
  check(failed and preserved and complete and complete<=90,'transient '..fault..' cannot permanently fence a later positive old-slot retirement')
  check(f.entry.activeDebtRetries==3 and f.releaseCalls==4 and f.backend:sourceRootClosed(f.sourceA))
 end
end)
test('scope changes during a positive reply cannot consume the old lease',function()
 local f=fixture();f.extinct=true;f.old.mesh.alive=false
 f.result=function(value)f.scope.epoch='different-world';return value end
 for _=1,90 do f.publish();f.tick()end
 check(f.entry.lease.compoundIntent and not f.entry.closed,'a new epoch cannot adopt an old-scope response')
 check(not f.backend:sourceRootClosed(f.sourceA)and not f.backend:status().cleanupAcknowledged)
 check(f.releaseCalls==4 and f.entry.activeDebtRetries==3,'old world neither regains setter permission nor additional retries')
end)
test('a token proof changed inside the native callback cannot adopt a different retirement',function()
 local f=fixture();f.extinct=true;f.old.mesh.alive=false
 f.result=function(value)f.entry.record.ownership.nativeToken='different-native-token';return value end
 for _=1,90 do f.publish();f.tick()end;held(f)
end)
test('caller supplied retired flags cannot substitute for a private positive native ACK',function()
 local f=fixture();f.entry.lease.nativeRetired=true;f.entry.lease.token.batchRetired=true;f.entry.nativeExtinct=true
 for _=1,90 do f.publish();f.tick()end;held(f);check(not f.nativeRetired[f.oldToken])
end)
test('cancellation after positive exact settlement does not replay old token writes',function()
 local f=fixture();f.extinct=true;f.old.mesh.alive=false
 f.result=function(value)check(f.backend:stop('cancel inside exact settlement'));return value end
 local before=f.releaseCalls
 for _=1,180 do if f.backend:status().state=='idle'then break end;f.publish();f.tick()end
 check(f.backend:status().cleanupAcknowledged,'the delivered private closed ACK remains valid during cancellation cleanup')
 check(f.releaseCalls==before,'retired old token cannot be sent to a new live-leaf release')
end)
test('old DLL without the verified capability retains its exact fence and sends no probe',function()
 local f=fixture(false);f.extinct=true;f.old.mesh.alive=false;local row=f.fresh()
 for _=1,120 do f.publish();f.reoffer();f.tick()end;held(f)
 check(f.settleCalls==0 and not row.mesh.bRenderCustomDepth)
end)
test('new foreground admission progresses beside permanent read-only extinction observations',function()
 local f=fixture();local row=f.record(1,{});check(f.backend:offerComponent(f.discovery(row),'skin',400^2));local complete
 for frame=1,30 do f.publish();f.tick();if row.mesh.bRenderCustomDepth then complete=frame;break end end
 check(complete and complete<=15,'read-only old-debt observation cannot monopolize fresh body admission');held(f)
end)
test('actual Vision rediscovers a streamed clothing replacement after delayed old-ticket extinction',function()
 ZONEFPV_THERMAL_EVENT_FIXTURE_ONLY=true
 local E=dofile('tests/thermal_event_repair_test.lua');ZONEFPV_THERMAL_EVENT_FIXTURE_ONLY=nil
 local a,n,roots=E.fixture(1,2,4);n.ready.componentSettleExtinct=true
 E.ready(a,n);E.advance(a,60);local root=roots[1];local old=root.rows[2]
 local g
 for i=1,40 do local k,v=debug.getupvalue(n.backend.status,i);if k=='g'then g=v;break end end
 local entry
 for _,value in ipairs(g.records)do if value.record.mesh==old.mesh then entry=value;break end end
 check(entry);local token=entry.record.ownership.nativeToken;local dispatch=n.dispatch;local expired=false;local releases=0;local acks=0
 n.batchFallback={[token]=true}
 n.dispatch=function(op,scope,...)
  local args=table.pack(...)
  if op=='componentFields'and args[2]==token and args[3]=='release'then
   if not n.inBatch then n.events[#n.events+1]={op=op,args=args,scope=scope};n.hook()end
   releases=releases+1;return{ok=false,reason='component_field:status=9;host=0',owned=7,retryable=true}
  elseif op=='componentSettleExtinct'then
   n.events[#n.events+1]={op=op,args=args,scope=scope};n.hook();check(args[2]==token)
   if not expired then return{settled=false,owned=7,retired=false,reason='old slot allocated'}end
   for _,field in pairs(n.tupleNative[token])do field.owned=false end
   n.nativeReleased[token]=true;n.nativeRetired[token]=true;acks=acks+1
   return{settled=true,owned=0,retired=true,reason='exact old weak slot extinct'}
  end
  return dispatch(op,scope,...)
 end
 old.mesh.IsValid=function()return false end;root.components[2]=nil
 for _=1,600 do a.tick()end
 check(entry.activeDebtRetries==3 and entry.lease.compoundIntent and releases==4)
 local address=old.mesh:GetAddress();local name=old.mesh:GetFName()
 local fresh=E.A.V.fieldComponent(a,{type=3,actor=root.body.entry.actor,name=name,assetName='/Game/SK_clo_streamed.SK_clo_streamed'})
 table.remove(a.session.worldExperiments.entries);fresh.entry=root.body.entry;fresh.mesh.parent=root.body.mesh
 fresh.mesh.GetAddress=function()return address end;fresh.mesh.GetFName=function()return name end
 fresh.mesh.bRenderCustomDepth=false;fresh.mesh.CustomDepthStencilValue=18;fresh.mesh.CustomDepthStencilWriteMask=4
 local identity=n.identity;local freshID=identity(fresh.mesh);freshID.serial=freshID.serial+1000
 n.identity=function(object)if object==fresh.mesh then return freshID end;return identity(object)end
 local proof={identity=freshID,owner=n.identity(root.body.entry.actor),root=entry.record.ownership.root,rootToken=entry.record.ownership.rootToken,
  world='world-1',path={},nativeToken='new-streamed-cloth-token'}
 n.proofs[proof.nativeToken]=proof;root.components[2]=fresh.mesh;root.rows[2]=fresh;expired=true
 local generation=n.backend:status().generation;local hot
 for frame=1,150 do a.tick();check(root.body.mesh.bRenderCustomDepth,'independent healthy body must stay hot')
  if fresh.mesh.bRenderCustomDepth then hot=frame;break end
 end
 check(hot and hot<=90,'actual discovery/audit path, not a manual Backend reoffer, must recover the loaded replacement')
 check(n.backend:status().generation==generation and n.backend:status().componentCleanupDebt==0 and releases==4 and acks==1)
 check(a.maxActiveCalls()<=1);E.A.V.untouched(fresh)
 print('MODEL actualVision streamedClothingHotUpdates='..hot..' paletteRestarts=0 ordinaryRetries='..entry.activeDebtRetries..' oldReleaseCalls='..releases)
end)
print('PASS all '..passed..' delayed-extinction settlement contracts; injected except independent Provider bridge')
