-- Actual production Vision/Backend/Port/Lease with loaded-object/native9ms
-- injection. Every nearby outfit leaf matters; no GPU/live latency claim.
ZONEFPV_THERMAL_EVENT_FIXTURE_ONLY=true
local E=dofile('tests/thermal_event_repair_test.lua');ZONEFPV_THERMAL_EVENT_FIXTURE_ONLY=nil
local passed=0
local function check(v,m)assert(v,m or'check failed')end
local function test(name,fn)fn();passed=passed+1;print('PASS '..name)end
local function hot(rows)for _,r in ipairs(rows)do if not r.mesh.bRenderCustomDepth then return false end end;return true end
local function scene(count,nearActors)
 local a,n,roots,rows=E.fixture(0,0,4)
 for i=1,nearActors or 1 do local r=a.addNPC(i,count);r.body.entry.position.X=300+i*20 end
 for i=(nearActors or 1)+1,32 do local r=a.addNPC(i,8);r.body.entry.position.X=2000+(i-2)*250 end
 for i=33,40 do local r=a.addNPC(i,8);r.body.entry.position.X=11000+(i-32)*1500 end
 a.session.worldExperiments.byAddress={}
 for _,root in ipairs(roots)do a.session.worldExperiments.byAddress[root.body.entry.key]=root.body.entry end
 a.session.cameraForward={X=-1,Y=0,Z=0}
 E.ready(a,n);E.advance(a,180);return a,n,roots,rows
end
local function verifyIndex(g)
 local nodes,seen,total={},{},0
 for _,r in ipairs(g.meshOrder)do
  check(r.nativeAuditOwner,'current native record has an index owner')
  nodes[r.nativeAuditOwner]=true
 end
 for owner in pairs(nodes)do for _,r in ipairs(owner.nativeAuditParts)do
  check(g.meshes[r.id]==r and not seen[r],'each live/retiring indexed reference is current and unique')
  seen[r]=true;total=total+1
 end end
 check(total==#g.meshOrder and total<=512,'index has one reference per current tracked mesh, no hidden historical tail')
 for _,owner in ipairs(g.nativeNearAuditActors or{})do
  check(not owner.retired and g.actors[owner.root.identity.address]==owner,'retired/replaced actors cannot remain urgent candidates')
 end
end
local function repair(a,rows,limit)
 local first,all
 for frame=1,limit do
  a.tick();for _,r in ipairs(rows)do if r.mesh.bRenderCustomDepth then first=first or frame end end
  if hot(rows)then all=frame;break end
 end
 return first,all
end

for _,count in ipairs({8,16})do
 test('all'..count..'near outfit parts repair among a dense loaded foreground/background crowd',function()
  local a,n,roots=scene(count);local near=roots[1].rows
  for _,r in ipairs(near)do r.mesh.bRenderCustomDepth=false end
  local at=#n.events+1;local first,all=repair(a,near,60)
  check(first and all and all<=45,'noncore clothing/head/vest cannot wait for the global mesh rotation')
  local c=E.actions(n,at);check(c.refresh==0 and c.arm<=count,'ordinary typed repair, no blind render pulse')
  check(a.maxActiveCalls()<=1);verifyIndex(a.session.vision)
  print('MODEL nearOutfit parts='..count..' firstAnyUpdate='..first..' allUpdate='..all..' fieldRPC='..c.arm)
 end)
end

test('two near outfits rotate fairly while more distant eligible parts still progress',function()
 local a,n,roots=scene(8,2);local targets={}
 for i=1,2 do for _,r in ipairs(roots[i].rows)do r.mesh.bRenderCustomDepth=false;targets[#targets+1]=r end end
 local far=roots[31].rows[8];far.mesh.bRenderCustomDepth=false
 local _,all=repair(a,targets,90);check(all,'one nearby actor cannot monopolize the urgent index')
 local _,farAt=repair(a,{far},600);check(farAt,'separate global-oldest cursor must still observe farther rows')
 print('MODEL twoNearOutfits allUpdate='..all..' farAdditionalUpdate='..farAt)
end)

test('repair cohort admits at most two additional fresh same-actor leaves and four total observations',function()
 local a,n,roots=scene(16);local g=a.session.vision;local expected=roots[1].body.entry.actor
 for _,r in ipairs(roots[1].rows)do r.mesh.bRenderCustomDepth=false end
 local observe=n.backend.fieldExpectation;local peerCalls,peerPerFrame={},{}
 n.backend.fieldExpectation=function(self,r)
  if g.workJob and g.workJob.nearRepairCohort then
   check(r.actor==expected,'cohort cannot switch actors')
   peerPerFrame[a.frames]=(peerPerFrame[a.frames]or 0)+1
   check(peerPerFrame[a.frames]<=2,'first dirty leaf plus at most two peers')
   peerCalls[r]=true
  end
  return observe(self,r)
 end
 for _=1,80 do a.tick();check((g.nativeAuditChecksThisUpdate or 0)<=4);if hot(roots[1].rows)then break end end
 check(next(peerCalls)and hot(roots[1].rows),'fixture must actually exercise guarded peer observations')
end)

test('elapsed1ms prevents another peer and discards an unfinished same-frame cohort',function()
 local a,n,roots,rows=scene(8);local g=a.session.vision;local started,frameStart={},n.clock
 for _,r in ipairs(roots[1].rows)do r.mesh.bRenderCustomDepth=false end
 for _,r in ipairs(rows)do local getter=r.mesh.GetOwner
  r.mesh.GetOwner=function(self,...)
   local job=g.workJob
   if job and job.kind=='nativeAudit'and job.record.mesh==self and not started[job]then
    check(n.clock-frameStart<.001,'no new leaf phase starts after the shared1ms deadline')
    started[job]=true
   end
   if r.entry==roots[1].body.entry then n.clock=n.clock+.0006 end
   return getter(self,...)
  end
 end
 for _=1,60 do frameStart=n.clock;a.tick()
  check(not(g.workJob and g.workJob.nearRepairCohort),'no repair cohort survives the update boundary')
  for _,queue in ipairs({g.primaryWork,g.backgroundWork,g.cleanupWork})do for _,job in ipairs(queue)do check(not job.nearRepairCohort,'cohort cannot enter a later-frame work queue')end end
 end
end)

test('a pending native request at slice entry forbids additional near-cohort observations',function()
 local a,n,roots=scene(8);local g=a.session.vision;local r=g.meshes[roots[32].rows[8].mesh:GetAddress()]
 check(n.backend:auditComponent(r,r.nativeTier,1))
 for _,row in ipairs(roots[1].rows)do row.mesh.bRenderCustomDepth=false end
 local observe=n.backend.fieldExpectation;local peer=false
 n.backend.fieldExpectation=function(self,row)if g.workJob and g.workJob.nearRepairCohort then peer=true end;return observe(self,row)end
 a.tick();check(not peer,'existing unclosed scheduling work cannot be grouped with a new repair cohort')
end)

test('a peer changing owner receives no ordinary repair and stops the remaining peers',function()
 local a,n,roots=scene(8);local g=a.session.vision;local foreign=E.A.V.f.object();local changed,peers=nil,0
 for _,r in ipairs(roots[1].rows)do r.mesh.bRenderCustomDepth=false end
 local observe=n.backend.fieldExpectation;local audit=n.backend.auditComponent
 n.backend.fieldExpectation=function(self,r)
  if g.workJob and g.workJob.nearRepairCohort then peers=peers+1;if not changed then changed=r;r.mesh.owner=foreign end end
  return observe(self,r)
 end
 n.backend.auditComponent=function(self,r,...)check(r~=changed,'changed owner cannot queue an ARM');return audit(self,r,...)end
 for _=1,60 do a.tick();if changed then break end end
 check(changed and peers==1,'owner loss ends this exact cohort before the next peer')
end)

test('a renderer transition is left for its own fresh event instead of joining a tuple repair',function()
 local a,n,roots=scene(8);local g=a.session.vision;local changed,peers=nil,0
 for _,r in ipairs(roots[1].rows)do r.mesh.bRenderCustomDepth=false end
 local observe=n.backend.fieldExpectation;local audit=n.backend.auditComponent
 n.backend.fieldExpectation=function(self,r)
  if g.workJob and g.workJob.nearRepairCohort then
   peers=peers+1;if not changed then changed=r;local asset=E.A.V.f.object();asset.GetFullName=function()return'/Game/SK_clo_changed.SK_clo_changed'end;r.mesh.GetSkinnedAsset=function()return asset end end
  end
  return observe(self,r)
 end
 n.backend.auditComponent=function(self,r,...)check(r~=changed,'changed renderer does not borrow a tuple-cohort classification');return audit(self,r,...)end
 for _=1,60 do a.tick();if changed then break end end
 check(changed and peers==1)
end)

test('an unknown typed tuple stops the peer cohort without a fallback request',function()
 local a,n,roots=scene(8);local g=a.session.vision;local unknown,peers=nil,0
 for _,r in ipairs(roots[1].rows)do r.mesh.bRenderCustomDepth=false end
 local observe=n.backend.fieldExpectation;local audit=n.backend.auditComponent
 n.backend.fieldExpectation=function(self,r)
  if g.workJob and g.workJob.nearRepairCohort then peers=peers+1;if not unknown then unknown=r;r.mesh.CustomDepthStencilValue=nil end end
  return observe(self,r)
 end
 n.backend.auditComponent=function(self,r,...)check(r~=unknown,'unknown peer tuple is reserved for the ordinary guarded fallback');return audit(self,r,...)end
 for _=1,60 do a.tick();if unknown then break end end
 check(unknown and peers==1)
end)

test('cancellation inside a peer cannot enter the third leaf or retain a cohort continuation',function()
 local a,n,roots=scene(8);local g=a.session.vision;local cancelled,peers=false,0
 for _,r in ipairs(roots[1].rows)do r.mesh.bRenderCustomDepth=false end
 local observe=n.backend.fieldExpectation
 n.backend.fieldExpectation=function(self,r)
  if g.workJob and g.workJob.nearRepairCohort then
   peers=peers+1;if not cancelled then cancelled=true;E.A.V.vision.stop(a.session,'near peer cancellation')end
  end
  return observe(self,r)
 end
 for _=1,60 do
  local before=#n.events;a.frames=a.frames+1;E.A.V.vision.update(a.session,a.frames/30)
  check(#n.events-before<=2,'existing stop aggregate RPC allowance remains unchanged')
  if cancelled then break end
 end
 check(cancelled and peers==1 and not(g.workJob and g.workJob.nearRepairCohort))
end)

test('index membership follows late parts forgotten records retired roots and region movement',function()
 local a,n,roots=scene(8);local g=a.session.vision;verifyIndex(g)
 local old=roots[1].body.entry;old.expired=true;E.advance(a,90);verifyIndex(g)
 local fresh=a.addNPC(41,12);fresh.body.entry.position.X=350
 a.session.worldExperiments.byAddress[fresh.body.entry.key]=fresh.body.entry
 local _,all=repair(a,fresh.rows,150);check(all);verifyIndex(g)
 fresh.body.entry.position.X=2500;E.advance(a,90);verifyIndex(g)
 check(not g.nativeNearAuditSet[g.actors[fresh.body.entry.key]],'a cached root leaving10m loses urgent membership')
 fresh.body.entry.position.X=400;E.advance(a,30);verifyIndex(g)
 check(g.nativeNearAuditSet[g.actors[fresh.body.entry.key]],'the existing metadata distance lane admits a newly approaching tracked root')
end)

print('PASS all '..passed..' near whole-outfit contracts; injected only')
