-- Actual Backend/Port/Lease, plus an actual Vision metadata-path case.
-- Injected Identity9 and9ms RPC cost; no game/CPU/GPU cause is asserted.
ZONEFPV_THERMAL_BACKEND_FIXTURE_ONLY=true
local B=dofile('tools/thermal-material/prototype/thermal_backend_test.lua')
ZONEFPV_THERMAL_BACKEND_FIXTURE_ONLY=nil
local passed=0
local function check(v,m)assert(v,m or'check failed')end
local function test(name,fn)fn();passed=passed+1;print('PASS '..name)end
local function generation(backend)
 for i=1,40 do local name,value=debug.getupvalue(backend.status,i);if name=='g'then return value end end
 error('fixture generation unavailable')
end
local function fixture(nearCount,legacy)
 local f=B.fixture(true,true);local dispatch=f.dispatch
 local allow={} -- exact tokens only; no native ownership is manufactured
 local failed={};local nearTokens={};local nearRows={};local calls={}
 f.hook=function()f.clock=f.clock+.009 end
 local function fault(op,scope,args)
  f.events[#f.events+1]={op=op,scope=scope,args=args};f.hook()
 end
 f.dispatch=function(op,scope,...)
  local args=table.pack(...);local token,action=args[2],args[3]
  if op=='componentFields'and action=='release'and not allow[token]then
   fault(op,scope,args);calls[#calls+1]={token=token,now=f.now or 0};failed[token]=(failed[token]or 0)+1
   return {ok=false,reason='fixture native Identity9; exact owned lease',owned=7,retryable=true}
  elseif op=='componentFields'and action=='release'then calls[#calls+1]={token=token,now=f.now or 0}
  elseif op=='componentFieldsBatch'and token=='release'then
   fault(op,scope,args);local items={};local handles=args[4]
   for i=1,math.min(3,#handles)do
    local handle=handles[i];failed[handle]=(failed[handle]or 0)+1
    items[i]={handle=handle,ok=false,reason='fixture native Identity9; exact owned lease',owned=7,
     retryable=true,changed=false,retired=false,fallback=false,providerStatus=9}
   end
   return {consumed=#items,items=items,deferred=#items<#handles}
  end
  return dispatch(op,scope,...)
 end
 f.ready.componentFieldsBatch=true
 f.backend=dofile('mod/Scripts/thermal_backend.lua').new(f.dispatch,
  {cooperative=true,fieldOnly=true,eventDrivenFields=not legacy,clock=function()return f.clock end})
 f.active();local rows={};local owner
 for i=1,31+nearCount do
  rows[i]=f.record(1,i<=31 and'far-debt-'..i or'near-one-actor')
  if i>31 then owner=owner or rows[i].ownership.owner;rows[i].ownership.owner=owner
   nearRows[#nearRows+1]=rows[i];nearTokens[rows[i].ownership.nativeToken]=true end
  check(f.backend:offerComponent(f.discovery(rows[i]),'clothing',100000000+i))
 end
 local peak=0
 function f.tick(jump)
  f.now=(f.now or 0)+(jump or 1/30);local before=#f.events;f.step(f.now)
  local n=#f.events-before;peak=math.max(peak,n)
  check(n<=1,'a9ms first RPC still defers every second active RPC beyond4ms')
  local g=generation(f.backend)
  check((g.nearDebtLastCohort or 0)<=3,'urgent restoring cohort cannot exceed3existing leases')
  return g
 end
 for _=1,2200 do if f.backend:status().assignedSlots==#rows and not f.backend:status().logicalPhasePending then break end;f.tick()end
 check(f.backend:status().assignedSlots==#rows,'fixture initial complete native-owned tuples')
 for _,row in ipairs(rows)do check(f.backend:retireComponent(f.discovery(row),'fixture internal transient Identity9'))end
 for _=1,2200 do local s=f.backend:status()
  if s.componentCleanupDebt==#rows and s.pendingComponentCleanup==0 and not s.logicalPhasePending then break end;f.tick()
 end
 check(f.backend:status().componentCleanupDebt==#rows,'failed release keeps every exact original charged')
 local g=generation(f.backend)
 for _,entry in ipairs(g.records)do check(entry.lease.compoundIntent and entry.lease.forceSingleRelease,'native retry qualifier retains forced single-release')end
 function f.publish()
  local accepted=true
  for _,row in ipairs(nearRows)do accepted=f.backend:updateComponentDistance(f.discovery(row),300^2,false)and accepted end
  return accepted
 end
 f.rows,f.nearRows,f.nearTokens,f.allow,f.calls,f.failed=rows,nearRows,nearTokens,allow,calls,failed
 function f.peakRPC()return peak end
 return f
end

test('four3m held outfit leases restore ahead of31far debts through separate guarded operations',function()
 local f=fixture(4);local before=#f.events;local writes=f.stencilWrites;local start=f.now
 for token in pairs(f.nearTokens)do f.allow[token]=true end
 local complete
 f.publish()
 for frame=1,90 do
  f.publish();f.tick();local ready=true
  for _,row in ipairs(f.nearRows)do ready=ready and not row.mesh.bRenderCustomDepth end
  if ready and f.backend:status().componentCleanupDebt==31 and not f.backend:status().logicalPhasePending then complete=f.now-start;break end
 end
 check(complete and complete<=2,'whole four-part near debt target, not just first leaf')
 check(f.backend:status().componentCleanupDebt==31,'unrelated permanent debts remain charged')
 local singles=0
 for i=before+1,#f.events do local e=f.events[i]
  if e.op=='componentFields'and e.args[3]=='release'and f.nearTokens[e.args[2]]then singles=singles+1 end
  if e.op=='componentFieldsBatch'and e.args[2]=='release'then
   for _,token in ipairs(e.args[4])do check(not f.nearTokens[token],'Identity9 forceSingleRelease cannot be batched')end
  end
  check(e.op~='componentCapture'and e.op~='componentCaptureBatch','debt scheduling never recaptures or reopens ordinary ownership')
 end
 check(singles==4 and f.stencilWrites>writes and f.peakRPC()==1)
 print('MODEL fourNearHeldDebt allRestoredSeconds='..complete..' separateReleases='..singles..' remainingDebt=31 peakRPC=1')
end)

test('actual permanent leaf identity loss performs no setter and retains charged debt',function()
 local f=fixture(4);local writes=f.stencilWrites
 for _,row in ipairs(f.nearRows)do f.allow[row.ownership.nativeToken]=true;row.mesh.serial=row.mesh.serial+1 end
 for _=1,120 do f.publish();f.tick()end
 for _,row in ipairs(f.nearRows)do check(row.mesh.bRenderCustomDepth,'lost identity is never restored through an old pointer')end
 check(f.stencilWrites==writes and f.backend:status().componentCleanupDebt==35)
end)

test('permanent retryable failures stop at three attempts per lease and oldest far retries continue',function()
 local f=fixture(4);local initial={};local g=generation(f.backend)
 for _,entry in ipairs(g.records)do initial[entry]=entry.activeDebtRetries or 0 end
 local start=f.now;local cohorts={};local lastCohort=g.nearDebtCohorts or 0
 for _=1,360 do
  f.publish();g=f.tick()
  if (g.nearDebtCohorts or 0)~=lastCohort then cohorts[#cohorts+1]=f.now;lastCohort=g.nearDebtCohorts end
 end
 local far=0
 for _,entry in ipairs(g.records)do
  check((entry.activeDebtRetries or 0)<=3,'no hint or timer resets the existing3retry limit')
  if entry.sourceRoot~='near-one-actor'and(entry.activeDebtRetries or 0)>initial[entry]then far=far+1 end
 end
 -- Entry.token is an adapter handle; inspect exact discovery identity instead.
 for _,entry in ipairs(g.records)do if entry.sourceRoot=='near-one-actor'then
  check(entry.activeDebtRetries==3,'each near permanent lease reaches, but never exceeds, the fixed cap')end end
 for i=2,#cohorts do check(cohorts[i]-cohorts[i-1]>=.5-.000001,'no urgent catch-up burst')end
 check(far>=3 and f.backend:status().componentCleanupDebt==35,'far1/sec opportunity survives urgent failures; no debt counter is erased')
 print('MODEL permanentNearDebt cohorts='..#cohorts..' farRetryProgress='..far..' remainingDebt=35 elapsed='..(f.now-start))
end)

test('hint publication is read-only and stale hints do not grant urgent scheduling',function()
 local f=fixture(4);local count=#f.events;local writes=f.stencilWrites
 check(f.publish()and #f.events==count and f.stencilWrites==writes,'metadata publication cannot dispatch or write')
 f.tick(2)
 for _=1,45 do f.tick()end
 check((generation(f.backend).nearDebtCohorts or 0)==0 and f.backend:status().componentCleanupDebt==35)
end)

test('wrong discovery and nonfinite distances cannot supply an urgent hint',function()
 local f=fixture(4);local row=f.discovery(f.nearRows[1]);local old=row.ownership.owner
 row.ownership.owner={address=old.address,class=old.class,serial=old.serial+1,name=old.name,object=old.object}
 check(not f.backend:updateComponentDistance(row,300^2,false))
 for _,distance in ipairs({-1,math.huge,0/0})do check(not f.backend:updateComponentDistance(f.discovery(f.nearRows[1]),distance,false))end
 for _=1,60 do f.tick()end
 check((generation(f.backend).nearDebtCohorts or 0)==0)
end)

test('an entered or nonretryable lease cannot be reprioritized by a metadata hint',function()
 local f=fixture(4);check(f.publish());f.tick();local g=generation(f.backend);local entered
 for _,entry in ipairs(g.records)do if entry.debtRetryQueued or entry.lease.pendingFields then entered=entry;break end end
 check(entered and not f.backend:updateComponentDistance(entered.record,300^2,false),'pending exact continuation is not preempted')
 for _,entry in ipairs(g.records)do if entry.sourceRoot=='near-one-actor'and not entry.debtRetryQueued then
  entry.lease.lastFieldsRetryable=nil
  check(not f.backend:updateComponentDistance(entry.record,300^2,false),'unknown provenance cannot gain restoring permission')
 end end
end)

test('legacy scheduling never adopts the new urgent cadence',function()
 local f=fixture(4,true);f.publish()
 for _=1,75 do f.publish();f.tick()end
 check((generation(f.backend).nearDebtCohorts or 0)==0,'legacy remains on original retry lane')
end)

test('foreground work progresses while permanent urgent retries retain exact debt',function()
 local f=fixture(4);local fresh=f.record(1,'new-foreground')
 check(f.backend:offerComponent(f.discovery(fresh),'clothing',100^2))
 local ready
 for frame=1,90 do f.publish();f.tick();if fresh.mesh.bRenderCustomDepth then ready=frame;break end end
 check(ready and f.backend:status().componentCleanupDebt==35,'urgent cleanup does not erase debt or starve new ordinary admission')
 print('MODEL nearPermanentDebt foregroundReadyUpdate='..ready..' retainedDebt=35')
end)

test('existing Vision64record metadata path reaches an internally retired held lease',function()
 ZONEFPV_THERMAL_EVENT_FIXTURE_ONLY=true
 local E=dofile('tests/thermal_event_repair_test.lua');ZONEFPV_THERMAL_EVENT_FIXTURE_ONLY=nil
 local a,n,roots=E.fixture(8,4,4);E.ready(a,n);E.advance(a,60)
 local g=a.session.vision;local target=roots[8].rows[1].mesh;local token
 for key,proof in pairs(n.proofs)do if proof.identity.object==target then token=key end end
 check(token,'exact target native proof token')
 for i,root in ipairs(roots)do root.body.entry.position.X=i==8 and 300 or 6000 end
 for _,record in ipairs(g.meshOrder)do record.nextAudit=1000000000 end -- isolate the existing metadata lane
 local dispatch=n.dispatch;local permitted=false
 n.dispatch=function(op,scope,...)
  local args=table.pack(...)
  if op=='componentFields'and args[3]=='release'and not(permitted and args[2]==token)then
   n.events[#n.events+1]={op=op,scope=scope,args=args};n.hook()
   return {ok=false,reason='fixture held Identity9',owned=7,retryable=true}
  elseif op=='componentFieldsBatch'and args[2]=='release'then
   n.events[#n.events+1]={op=op,scope=scope,args=args};n.hook()
   local items={};for i=1,math.min(3,#args[4])do items[i]={handle=args[4][i],ok=false,
    reason='fixture held Identity9',owned=7,retryable=true,changed=false,retired=false,fallback=false,providerStatus=9}end
   return {consumed=#items,items=items,deferred=#items<#args[4]}
  end
  return dispatch(op,scope,...)
 end
 for _,record in ipairs(g.meshOrder)do check(n.backend:retireComponent(record,'fixture internal held debt'))end
 for _=1,1200 do local s=n.backend:status()
  if s.componentCleanupDebt==32 and s.pendingComponentCleanup==0 and not s.logicalPhasePending then break end;a.tick()
 end
 check(n.backend:status().componentCleanupDebt==32 and g.meshes[target:GetAddress()]~=nil,'held record is still in Vision, not forgotten')
 local observed=n.backend.updateComponentDistance;local hints=0
 n.backend.updateComponentDistance=function(self,record,...)
  if record.mesh==target then hints=hints+1 end;return observed(self,record,...)
 end
 local cache={};for _,tracked in pairs(g.actors)do
  tracked.entry.key=tracked.root.identity.address;cache[tracked.root.identity.address]=tracked.entry
 end
 a.session.worldExperiments.byAddress=cache;permitted=true
 local complete
 for frame=1,60 do a.tick();if not target.bRenderCustomDepth and n.backend:status().componentCleanupDebt==31 then complete=frame;break end end
 check(hints>0 and complete,'actual64record metadata path must reach the existing exact restoring retry')
 print('MODEL Vision64metadata heldNearRestoredUpdate='..complete..' metadataHints='..hints..' remainingDebt=31')
end)

test('missing positive group cannot form a same-root urgent cohort through nil equality',function()
 local f=fixture(4);local g=generation(f.backend);local target
 for _,entry in ipairs(g.records)do if entry.sourceRoot=='near-one-actor'then target=entry;break end end
 check(target);local group=target.group;local attempts=target.activeDebtRetries or 0;target.group=nil
 check(f.backend:updateComponentDistance(target.record,300^2,false),'advisory metadata alone grants no group')
 for _=1,10 do f.tick()end
 check((g.nearDebtCohorts or 0)==0 and(target.activeDebtRetries or 0)==attempts,'urgent eligibility requires positive group/manager/root')
 target.group=group
end)

test('idle phases without a near hint do not repeatedly scan held lease records',function()
 local f=fixture(4);local g=generation(f.backend);g.nextDebtRetry=f.now+10;g.nextAudit=f.now+10
 local reads,leases,metas=0,{},{}
 for _,entry in ipairs(g.records)do
  leases[entry]=entry.lease;metas[entry]=getmetatable(entry);entry.lease=nil
  setmetatable(entry,{__index=function(_,key)if key=='lease'then reads=reads+1;return leases[entry]end end})
 end
 for _=1,3 do f.tick()end
 for entry,lease in pairs(leases)do rawset(entry,'lease',lease);setmetatable(entry,metas[entry])end
 print('MODEL noNearHint idleLeaseReads='..reads)
 check(reads==0,'no accepted near hint means no urgent full-record scan on each idle pure phase')
end)

test('a single cached publication retains the fourth near lease across cohort cooldown',function()
 local f=fixture(4);for token in pairs(f.nearTokens)do f.allow[token]=true end
 check(f.publish());local started=f.now;local complete
 for _=1,60 do
  f.tick();local hot=true;for _,row in ipairs(f.nearRows)do hot=hot and not row.mesh.bRenderCustomDepth end
  if hot and f.backend:status().componentCleanupDebt==31 and not f.backend:status().logicalPhasePending then complete=f.now-started;break end
 end
 check(complete and complete<=2,'no extra publication is needed for fourth still-fresh held lease')
 print('MODEL oneHintFourLeases completeSeconds='..complete)
end)

print('PASS all '..passed..' near-debt restoring scheduler contracts; injected only')
