-- Actual production modules with loaded-object/native9ms injection only.
-- Observer fairness is not a screenshot/GPU cause or wall-clock claim.
ZONEFPV_THERMAL_EVENT_FIXTURE_ONLY=true
local E=dofile('tests/thermal_event_repair_test.lua')
ZONEFPV_THERMAL_EVENT_FIXTURE_ONLY=nil
local passed=0
local function check(v,m)assert(v,m or 'check failed')end
local function test(name,fn)fn();passed=passed+1;print('PASS '..name)end
local function untilTrue(a,predicate,limit)
 for frame=1,limit do a.tick();if predicate()then return frame end end
end
local function fixture(npc,parts,reverse)
 local a,n,roots,rows=E.fixture(npc,parts,4);E.ready(a,n);E.advance(a,180)
 if reverse then for i,root in ipairs(roots)do root.body.entry.position.X=(#roots-i+1)*30+300 end;E.advance(a,90)end
 return a,n,roots,rows
end

for _,case in ipairs({{11,3},{8,8},{13,5},{32,8}})do
 for _,reverse in ipairs({false,true})do
  test('all due leaves progress with '..case[1]*case[2]..' records reverse='..tostring(reverse),function()
   local a,n,roots=fixture(case[1],case[2],reverse);local dirty={}
   for _,root in ipairs(roots)do local row=root.rows[#root.rows];row.mesh.bRenderCustomDepth=false;dirty[#dirty+1]=row end
   local first=#n.events+1
   local repaired=untilTrue(a,function()for _,row in ipairs(dirty)do if not row.mesh.bRenderCustomDepth then return false end end;return true end,math.max(180,case[1]*case[2]*3))
   check(repaired,'distance cannot indefinitely supersede an older eligible deadline in a32-row window')
   local calls=E.actions(n,first);check(calls.refresh==0,'CPU mismatch repairs ordinary ARM, not renderer pulses')
   local s=n.backend:status();check(s.componentCleanupDebt==0 and s.rootCleanupDebt==0)
   check(a.maxActiveCalls()<=1,'same9ms soft-bound dispatch policy')
   print('MODEL auditFairness records='..case[1]*case[2]..' reverse='..tostring(reverse)..' allDirtyRepairedUpdate='..repaired..' arm='..calls.arm)
  end)
 end
end

test('suspended retiring expired busy and future-due rows do not enter observer repair',function()
 local a,n,roots=fixture(8,8);local g=a.session.vision;local blocked={};local selected={}
 for _,r in ipairs(g.meshOrder)do if not selected[r.actorId]then selected[r.actorId]=true;blocked[#blocked+1]=r end end
 local now=a.frames/30
 blocked[1].entry.suspended=true;blocked[2].retiring=true;blocked[3].entry.expired=true;blocked[4].busy=true;blocked[5].nextAudit=now+100
 local forbidden={};for i=1,5 do forbidden[blocked[i]]=true end
 local observation=n.backend.fieldExpectation;local calls=0
 n.backend.fieldExpectation=function(self,record)check(not forbidden[record],'ineligible record reached tuple observer');calls=calls+1;return observation(self,record)end
 E.advance(a,90);check(calls>0,'unblocked actual records still progress')
end)

test('queued native repair retains one entered intent while the observer continues other actors',function()
 local a,n,roots=fixture(8,8);local g=a.session.vision;local r
 for _,row in ipairs(g.meshOrder)do if row.entry==roots[8].body.entry then r=row;break end end
 check(r);r.mesh.bRenderCustomDepth=false
 local accepted=n.backend:auditComponent(r,r.nativeTier,1);check(accepted,'actual existing lease queues a repair')
 local _,_,state=n.backend:fieldExpectation(r);check(state=='pending','pure observer sees actual queued work')
 local first=#n.events+1;local fixed=untilTrue(a,function()return r.mesh.bRenderCustomDepth and not n.backend:status().logicalPhasePending end,120)
 check(fixed);local c=E.actions(n,first);check(c.arm==1 and c.refresh==0,'pending observations do not duplicate native field requests')
end)

test('new foreground and late hierarchy parts progress while old dirty leaves receive finite audits',function()
 local a,n,roots=fixture(24,8);local old=roots[24].rows[8];old.mesh.bRenderCustomDepth=false
 local late=E.A.V.fieldComponent(a,{type=3,actor=roots[2].body.entry.actor,name='NPC:LateAuditCloth',assetName='/Game/SK_clo_audit_late.SK_clo_audit_late'})
 table.remove(a.session.worldExperiments.entries);late.entry=roots[2].body.entry;late.mesh.parent=roots[2].body.mesh
 late.mesh.bRenderCustomDepth=false;late.mesh.CustomDepthStencilValue=18;late.mesh.CustomDepthStencilWriteMask=4
 roots[2].components[#roots[2].components+1]=late.mesh
 local parent=n.proofs['component-'..roots[2].body.mesh:GetAddress()];check(parent)
 n.proofs['audit-late']={identity=n.identity(late.mesh),owner=n.identity(roots[2].body.entry.actor),root=parent.root,rootToken=parent.rootToken,world='world-1',path={},nativeToken='audit-late'}
 local fresh=a.addNPC(33,3);fresh.body.entry.position.X=100
 local firstHot,lateHot,oldHot
 for frame=1,650 do
  a.tick();local hot=true;for _,row in ipairs(fresh.rows)do hot=hot and row.mesh.bRenderCustomDepth end
  if hot and not firstHot then firstHot=frame end
  if late.mesh.bRenderCustomDepth and not lateHot then lateHot=frame end
  if old.mesh.bRenderCustomDepth and not oldHot then oldHot=frame end
 end
 check(firstHot and firstHot<=90,'initial foreground discovery keeps its separate progress lane')
 check(lateHot and lateHot<=150,'late attachment discovery is not replaced by healthy audits')
 check(oldHot,'an existing farther leaf cannot be suppressed by the new foreground actor')
 print('MODEL mixedAudit foreground='..firstHot..' late='..lateHot..' oldDirty='..oldHot)
end)

test('spare local phases repair one farther leaf among255healthy parts without more native allowance',function()
 local a,n,roots=fixture(32,8);local g=a.session.vision;local row=roots[31].rows[8]
 row.mesh.bRenderCustomDepth=false;local first=#n.events+1;local peak=0
 local repaired
 for frame=1,480 do
  local before=g.nativeLocalChecks or 0;a.tick();peak=math.max(peak,(g.nativeLocalChecks or 0)-before)
  check((g.nativeAuditChecksThisUpdate or 0)<=4,'local cohort is fixed at most4fresh leaves')
  if row.mesh.bRenderCustomDepth then repaired=frame;break end
 end
 print('TRACE oneDirtyAmong256 repairedUpdate='..tostring(repaired)..' peakLocalChecks='..peak..' checks='..tostring(g.nativeLocalChecks))
 check(repaired and repaired<=160,'healthy observations may use spare existing16step/1ms phases')
 check(peak>=2 and peak<=4,'the fixture exercises real bounded local continuation')
 local c=E.actions(n,first);check(c.arm==1 and c.refresh==0,'one mismatch causes only one ordinary native repair')
 print('MODEL oneDirtyAmong256 repairedUpdate='..repaired..' peakLocalChecks='..peak..' arm='..c.arm)
end)

test('a queued repair outside the near-outfit cohort stops local continuation in the same update',function()
 local a,n,roots=fixture(16,8);local g=a.session.vision;local row=roots[16].rows[8];row.mesh.bRenderCustomDepth=false
 for i,root in ipairs(roots)do root.body.entry.position.X=2000+i*100 end;E.advance(a,90)
 row.mesh.bRenderCustomDepth=false
 local audit=n.backend.auditComponent;local queuedAt,checksAt
 n.backend.auditComponent=function(self,record,...)
  local accepted,reason=audit(self,record,...)
  if accepted and record.mesh==row.mesh then queuedAt=a.frames;checksAt=g.nativeLocalChecks or 0 end
  return accepted,reason
 end
 local observed=false
 for _=1,180 do a.tick();if queuedAt then
  check(queuedAt==a.frames and(g.nativeLocalChecks or 0)==checksAt,'no second local tuple read after successful native repair enqueue')
  observed=true;break
 end end
 check(observed)
end)

test('elapsed1ms boundary stops the next local leaf instead of forcing a four item cohort',function()
 local a,n,roots,rows=fixture(8,8);local g=a.session.vision
 for _,row in ipairs(rows)do local getter=row.mesh.GetOwner
  row.mesh.GetOwner=function(self,...)n.clock=n.clock+.0006;return getter(self,...)end
 end
 local checked=0
 for _=1,120 do local before=g.nativeLocalChecks or 0;a.tick();local delta=(g.nativeLocalChecks or 0)-before
  check(delta<=1,'one entered fresh observation may overrun1ms; no next leaf can start')
  checked=checked+delta
 end
 check(checked>0,'the clock-bound test actually enters native tuple observations')
end)

test('changed owner during tuple observation ends continuation without a repair write',function()
 local a,n,roots=fixture(8,8);local g=a.session.vision;local foreign=E.A.V.f.object();local tripped=false;local checksAt
 for _,root in ipairs(roots)do for _,row in ipairs(root.rows)do
  local tag=row.mesh.CustomDepthStencilValue;row.mesh.CustomDepthStencilValue=nil
  setmetatable(row.mesh,{__index=function(_,key)
   if key=='CustomDepthStencilValue'then
    if not tripped then tripped=true;row.mesh.owner=foreign;checksAt=g.nativeLocalChecks or 0 end
    return tag
   end
  end})
 end end
 local first=#n.events+1
 for _=1,90 do a.tick();if tripped then break end end
 check(tripped and(g.nativeLocalChecks or 0)==checksAt,'changed exact owner cannot start a second observer in the cohort')
 check(E.actions(n,first).arm==0,'changed owner cannot authorize ordinary repair')
end)

test('cancellation cannot start another local observer after the current callback',function()
 local a,n=fixture(8,8);local observe=n.backend.fieldExpectation;local seen,stopped=0,false
 n.backend.fieldExpectation=function(self,record)
  seen=seen+1
  if not stopped then stopped=true;E.A.V.vision.stop(a.session,'audit continuation cancellation')end
  return observe(self,record)
 end
 for _=1,120 do
  -- This callback changes active to stopping inside the update. The existing
  -- stop lane may use two RPCs, unlike the fixture's healthy-active1RPC guard.
  local first=#n.events;a.frames=a.frames+1;E.A.V.vision.update(a.session,a.frames/30)
  check(#n.events-first<=2,'cancellation retains the existing aggregate2RPC limit')
  if stopped then break end
 end
 check(stopped and seen==1,'cancelled generation cannot feed another leaf into a local continuation')
end)

test('a3m main body remains prompt among foreground and prefetched crowds',function()
 local a,n,roots=E.fixture(0,0,4)
 for i=1,32 do local r=a.addNPC(i,8);r.body.entry.position.X=i==1 and 300 or 2000+(i-2)*250 end
 for i=33,40 do local r=a.addNPC(i,8);r.body.entry.position.X=11000+(i-32)*1500 end
 E.ready(a,n);E.advance(a,180);roots[1].body.mesh.bRenderCustomDepth=false
 local repaired=untilTrue(a,function()return roots[1].body.mesh.bRenderCustomDepth end,15)
 check(repaired,'nearby core scheduling must coexist with the oldest leaf lane')
 print('MODEL near3mBody others20to230m repairedUpdate='..repaired)
end)

test('window growth and removal cannot produce consecutive priority turns or starve an old leaf',function()
 local a,n,roots=fixture(13,5);local g=a.session.vision;local old=roots[12].rows[5];old.mesh.bRenderCustomDepth=false
 roots[2].body.entry.expired=true;a.addNPC(20,4)
 local observe=n.backend.fieldExpectation;local priority=false;local checks=0
 n.backend.fieldExpectation=function(self,record)
  if not(g.workJob and g.workJob.nearRepairCohort)then
   check(not(priority and g.nativeAuditLastPriority),'at least half of normal candidate selections retain the oldest lane')
   priority=g.nativeAuditLastPriority==true
  end
  checks=checks+1;return observe(self,record)
 end
 local repaired=untilTrue(a,function()return old.mesh.bRenderCustomDepth end,300)
 check(repaired and checks>0)
 check(#g.meshOrder<=69 and #g.meshOrder~=65,'fixture actually changes the window population')
end)

print('PASS all '..passed..' actual-module audit fairness cases; injected only')
