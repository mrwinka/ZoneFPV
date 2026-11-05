-- Actual production Lua lifecycle/regions/leases with seeded injected native.
-- The fake native remints monotonic component tickets per generation exactly as
-- Service does; it does not reuse retired handles or grant cross-generation leases.
ZONEFPV_THERMAL_EVENT_FIXTURE_ONLY=true
local E=dofile('tests/thermal_event_repair_test.lua');ZONEFPV_THERMAL_EVENT_FIXTURE_ONLY=nil
local V=E.A.V.vision;local function check(v,m)assert(v,m or'check failed')end
local function copy(t)local r={};for k,v in pairs(t)do r[k]=v end;return r end
local function json(v)
 if type(v)=='string'then return string.format('%q',v):gsub('\\\n','\\n')end
 if type(v)=='number'or type(v)=='boolean'then return tostring(v)end
 if v==nil then return'null'end
 local r={};if #v>0 then for i,x in ipairs(v)do r[i]=json(x)end;return'['..table.concat(r,',')..']'end
 local keys={};for k in pairs(v)do keys[#keys+1]=k end;table.sort(keys)
 for _,k in ipairs(keys)do r[#r+1]=json(k)..':'..json(v[k])end;return'{'..table.concat(r,',')..'}'
end
local modes={3,4,15,11,13,5}
local scenarios={
 {seed=11,cap=4,cycles=7,kind='CPU overwrites'}, {seed=29,cap=2,cycles=7,kind='CPU overwrites'},
 {seed=47,cap=4,cycles=6,kind='late hierarchy parts'}, {seed=61,cap=2,cycles=6,kind='late hierarchy parts'},
 {seed=79,cap=4,cycles=6,kind='regional moves'}, {seed=97,cap=2,cycles=6,kind='regional moves'},
 {seed=113,cap=4,cycles=6,kind='resource admission'}, {seed=131,cap=2,cycles=6,kind='resource admission'},
}
local report={scope='Actual Lua modules with seeded loaded objects/native9ms/30Hz; not game/GPU/native C++ timing',scenarioTemplates=4,seededScenarios=8,lifecycleCycles=0,results={},unexpectedStuckCPU=0}
for _,scenario in ipairs(scenarios)do
 local seed=scenario.seed
 local function random(n)seed=(seed*48271)%2147483647;return seed%n+1 end
 local a,n,roots,allRows=E.fixture(2,6,scenario.cap);n.ready.componentRenderRefreshNoToggle=true
 local dispatch=n.dispatch;local ticketSerial=0;local currentGeneration;local captured={};local bases={}
 local metrics={seed=scenario.seed,cap=scenario.cap,kind=scenario.kind,cycles=scenario.cycles,frames=0,rpc=0,
  peakQueue=0,peakLive=0,peakClaims=0,peakDebt=0,peakActiveRPC=0,maxRepairUpdates=0,maxNewAreaUpdates=0,lateParts=0,admissionParkedUpdates=0}
 n.dispatch=function(op,scope,...)
  if op~='componentCapture'then return dispatch(op,scope,...)end
  local generation,candidate=...
  if not n.inBatch then n.events[#n.events+1]={op=op,scope=scope,args=table.pack(...)};if n.hook then n.hook(op,...)end end
  if not n.current or scope.epoch~=n.scope.epoch then return nil end
  local mesh,owner=candidate.component,candidate.owner
  if not mesh or not owner or mesh:GetOwner()~=owner or owner:GetWorld()~=a.session.world then return nil end
  local base=bases[mesh]
  if not base then for _,p in pairs(n.proofs)do if p.identity.object==mesh and p.owner.object==owner then base=p;bases[mesh]=p;break end end end
  if not base or not n.matches(base.identity,mesh)or not n.matches(base.owner,owner)then return nil end
  for _,q in ipairs(n.fieldQuarantineLedger or{})do if n.matches(q.identity,mesh)then return nil end end
  if currentGeneration~=generation then currentGeneration=generation;captured={}end
  local record=captured[mesh]
  if not record or n.nativeRetired[record.ownership.nativeToken]then
   ticketSerial=ticketSerial+1;local proof=copy(base);proof.nativeToken='stress-component-'..scenario.seed..'-'..ticketSerial
   proof.identity=n.identity(mesh);proof.owner=n.identity(owner);record={mesh=mesh,ownership=proof}
   n.proofs[proof.nativeToken]=proof;captured[mesh]=record
  end
  return record
 end
 local tick=a.tick
 a.tick=function()
  local count=#n.events;local active=n.backend and n.backend:status().active;tick();metrics.frames=metrics.frames+1
  local calls=#n.events-count;metrics.rpc=metrics.rpc+calls
  if active then metrics.peakActiveRPC=math.max(metrics.peakActiveRPC,calls);check(calls<=1,'9ms active pump must not dispatch secondRPC')end
  local st=n.backend and n.backend:status()
  if st then metrics.peakQueue=math.max(metrics.peakQueue,st.pendingRecords);metrics.peakLive=math.max(metrics.peakLive,st.liveRecords)
   metrics.peakClaims=math.max(metrics.peakClaims,st.claims);metrics.peakDebt=math.max(metrics.peakDebt,st.componentCleanupDebt+st.rootCleanupDebt)
   check(st.liveRecords<=512 and st.liveRoots<=96 and st.backgroundRecords<=384 and st.backgroundRoots<=80,'unchanged global limits and shared regional admission reserve')
  end
 end
 local targets=allRows
 local function hot(rows)
  for _,r in ipairs(rows)do if not r.mesh.bRenderCustomDepth then return false end end;return true
 end
 local function untilHot(rows,limit)
  for frame=1,limit or 150 do a.tick();if hot(rows)and not n.backend:status().logicalPhasePending then return frame end end
  report.unexpectedStuckCPU=report.unexpectedStuckCPU+1;error('seed'..scenario.seed..' '..scenario.kind..' eligible CPU fields stuck')
 end
 local nextIndex=2
 for cycle=1,scenario.cycles do
  if cycle>1 then check(V.apply(a.session,modes[(cycle+random(#modes)-1)%#modes+1],E.A.V.f.log))end
  untilHot(targets,180)
  E.advance(a,35) -- establish positive local renderer observations, not an arbitrary readiness proxy
  if scenario.kind=='CPU overwrites'then
   local changes={}
   for _,field in ipairs({'bRenderCustomDepth','CustomDepthStencilValue','CustomDepthStencilWriteMask'})do
    local row=targets[random(#targets)];changes[#changes+1]={row=row,field=field,wanted=row.mesh[field]}
    if field=='bRenderCustomDepth'then row.mesh[field]=false else row.mesh[field]=0 end
   end
   local fixed
   for frame=1,60 do a.tick();local yes=true;for _,c in ipairs(changes)do if c.row.mesh[c.field]~=c.wanted then yes=false end end;if yes then fixed=frame;break end end
   check(fixed,'fresh mismatched CPU fields must be repaired in same generation');metrics.maxRepairUpdates=math.max(metrics.maxRepairUpdates,fixed)
  elseif scenario.kind=='late hierarchy parts'then
   local root=roots[random(#roots)];local row=E.A.V.fieldComponent(a,{type=3,actor=root.body.entry.actor,name='NPC:LateCloth'..cycle,assetName='/Game/SK_clo_late.SK_clo_late'})
   table.remove(a.session.worldExperiments.entries);row.entry=root.body.entry;row.mesh.parent=root.body.mesh
   row.mesh.bRenderCustomDepth=false;row.mesh.CustomDepthStencilValue=18;row.mesh.CustomDepthStencilWriteMask=4
   root.components[#root.components+1]=row.mesh;root.rows[#root.rows+1]=row;allRows[#allRows+1]=row
   local parent=bases[root.body.mesh];check(parent,'primary body must have a current native proof')
   local proof={identity=n.identity(row.mesh),owner=n.identity(root.body.entry.actor),root=parent.root,rootToken=parent.rootToken,world='world-1',path={},nativeToken='late-base-'..scenario.seed..'-'..cycle}
   n.proofs[proof.nativeToken]=proof
   local frame=untilHot({row},100);metrics.maxNewAreaUpdates=math.max(metrics.maxNewAreaUpdates,frame);metrics.lateParts=metrics.lateParts+1
  elseif scenario.kind=='regional moves'then
   local destination=cycle*320;a.session.flight.p.x=destination;targets={}
   for _=1,2 do nextIndex=nextIndex+1;local root=a.addNPC(nextIndex,6);root.body.entry.position.X=destination*100+200+random(100)
    for _,row in ipairs(root.rows)do targets[#targets+1]=row end
   end
   a.session.cameraForward={X=cycle%2==0 and -1 or 1,Y=0,Z=0}
   local frame=untilHot(targets,100);metrics.maxNewAreaUpdates=math.max(metrics.maxNewAreaUpdates,frame)
  else
   local admit=a.options.admit;a.options.admit=function()return false,'resource_sample_stale' end
   local first=#n.events;local frames=3+random(4);E.advance(a,frames);check(#n.events==first,'denied admission must issue0nativeRPC')
   metrics.admissionParkedUpdates=metrics.admissionParkedUpdates+frames;a.options.admit=admit;untilHot(targets,90)
  end
  check(hot(targets),'no silent assigned-but-cold CPU tuple');check(n.backend:status().componentCleanupDebt==0 and n.backend:status().rootCleanupDebt==0)
  V.stop(a.session,'seeded repeat-flight/mode cycle');local closed=false
  for _=1,500 do a.tick();if a.session.vision.cleanupDone then closed=true;break end end
  check(closed,'exact cleanup acknowledgement must close before next generation')
  local restored=V.restore(a.session);check(restored and restored.pending==false and restored.restored==true)
  check(n.backend:status().claims==0 and next(n.cells)==nil and a.session.vision==nil,'all private retention claims released')
  report.lifecycleCycles=report.lifecycleCycles+1
 end
 check(metrics.peakDebt==0 and metrics.peakClaims==1,'clean cycles cannot accumulate journals or perNPC MIDs')
 report.results[#report.results+1]=metrics
 print('PASS seeded '..scenario.seed..' cap'..scenario.cap..' '..scenario.kind..' '..scenario.cycles..'lifecycles maxRepair='..metrics.maxRepairUpdates..' maxArea='..metrics.maxNewAreaUpdates..' peakQueue='..metrics.peakQueue..' claims='..metrics.peakClaims)
end
check(report.lifecycleCycles==50 and report.unexpectedStuckCPU==0)
report.cleanupFaultScenarios={}
for _,cap in ipairs({2,4})do for _,held in ipairs({false,true})do
 local a,n,rows,interrupted=E.partialArmFixture(held,cap);local recovered
 for frame=1,330 do a.tick();if interrupted()and rows[1].mesh.bRenderCustomDepth and n.backend:status().captureCalls==2 then recovered=frame;break end end
 local s=n.backend:status()
 if held then check(not recovered and s.captureCalls==1 and s.componentCleanupDebt>0,'held exact originals cannot be reset or ordinary-recaptured')
 else check(recovered and s.captureCalls==2 and s.componentCleanupDebt==0 and s.rootCleanupDebt==0,'exact cleanup closure permits fresh same-generation capture')end
 report.cleanupFaultScenarios[#report.cleanupFaultScenarios+1]={cap=cap,restorationWithheld=held,partialARMSeen=interrupted(),recoveredFrame=recovered or false,captureCalls=s.captureCalls,retainedComponentDebt=s.componentCleanupDebt,claims=s.claims,expected=held and'retained debt, no ordinary recapture'or'exact restoration ACK then fresh capture in same generation'}
 print('PASS cleanup fault cap'..cap..' held='..tostring(held)..' recovered='..tostring(recovered)..' debt='..s.componentCleanupDebt)
end end
report.cleanupFaultScenarioCount=4
report.captureFaultScenarios={}
for _,cap in ipairs({2,4})do for _,budget in ipairs({1,2,3,100})do
 local a,n=E.fixture(1,1,cap);local dispatch=n.dispatch;local failed=0;local recovered
 n.dispatch=function(op,scope,...)
  if op=='componentCapture'and failed<budget then failed=failed+1;return nil end
  return dispatch(op,scope,...)
 end
 for frame=1,330 do a.tick();if a.allArmed()and not recovered then recovered=frame end end
 local st=n.backend:status()
 if budget==100 then check(not recovered and st.captureCalls==4,'endless pre-capture failure must remain bounded without field intent')
 else check(recovered and st.captureCalls==budget+1,'a stable fresh capture must not be hidden behind false pending state')end
 check(st.componentCleanupDebt==0 and st.rootCleanupDebt==0,'failed pre-capture work owns no fields')
 report.captureFaultScenarios[#report.captureFaultScenarios+1]={cap=cap,injectedFailureBudget=budget,captureCalls=st.captureCalls,recoveredFrame=recovered or false,discoveryRecovery=st.discoveryRecoveryAdmissions,componentDebt=st.componentCleanupDebt}
 print('PASS capture fault cap'..cap..' failures='..budget..' recovered='..tostring(recovered)..' captures='..st.captureCalls)
end end
report.captureFaultScenarioCount=8
print('STRESS_REPORT_JSON='..json(report))
print('PASS8seeded scenarios50actual lifecycle cycles; no game/native/GPU claim')
