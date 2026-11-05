-- Actual production Lua with loaded objects/native9ms/30Hz. No game/GPU claim.
local f=assert(io.open('tests/thermal_actor_capacity_test.lua','rb'));local source=f:read('*a');f:close()
local H=assert(load(assert(source:match("^(.-)\ntest%('full512"))..'return {E=E,remint=remint,hot=hot,wait=wait,assertCaps=assertCaps}','@tests/thermal_actor_capacity_test.lua'))()
local E,V=H.E,H.E.A.V.vision
local function check(v,m)assert(v,m or'check failed')end
local passed=0;local focus=os.getenv('ZONEFPV_REGION_CONTINUITY_FOCUS')
local function test(name,fn)if focus and not name:find(focus,1,true)then return end;fn();passed=passed+1;print('PASS '..name)end
local function publish(a,roots)
 local cache=a.session.worldExperiments;cache.byAddress={}
 for _,root in ipairs(roots)do cache.byAddress[root.body.entry.key]=root.body.entry end
end
local function bounds(a,n)
 H.assertCaps(a,n);local g=a.session.vision;check((g.workSteps or 0)<=16 and(g.arrayQueries or 0)<=1)
end
local function fixture(count,parts,x)
 local a,n,roots,rows=E.fixture(0,0,4);H.remint(a,n)
 for index=1,count do local root=a.addNPC(index,parts);root.body.entry.position.X=x or 4000 end
 publish(a,roots);a.session.cameraForward={X=-1,Y=0,Z=0}
 return a,n,roots,rows
end
local function addPart(a,n,root,index,name)
 local row=E.A.V.fieldComponent(a,{type=3,actor=root.body.entry.actor,name=name or'LateRegionalWaist',assetName='/Game/SK_clo_regional.SK_clo_regional'})
 table.remove(a.session.worldExperiments.entries);row.entry=root.body.entry;row.mesh.parent=root.body.mesh
 row.mesh.bRenderCustomDepth=false;row.mesh.CustomDepthStencilValue=18;row.mesh.CustomDepthStencilWriteMask=4
 local handle='component-'..row.mesh:GetAddress()
 n.proofs[handle]={identity=n.identity(row.mesh),owner=n.identity(root.body.entry.actor),root='area-root-'..index,rootToken='area-root-'..index,world='world-1',path={},nativeToken=handle}
 root.rows[#root.rows+1]=row;root.components[#root.components+1]=row.mesh
 return row
end
local function all(roots)for _,root in ipairs(roots)do if not H.hot(root)then return false end end;return true end

test('regional40m late body refresh does not wait behind all35 full trees',function()
 local a,n,roots=fixture(35,8)
 for i,root in ipairs(roots)do root.body.entry.position.X=i==1 and 4000 or 4500+i*50 end
 E.advance(a,140);check(H.hot(roots[1]),'same already-hot8part boundary at update140')
 local row=addPart(a,n,roots[1],1);local offered
 local hot=H.wait(a,function()
  bounds(a,n);if not offered and a.session.vision.meshes[row.mesh:GetAddress()]then offered=a.frames-140 end
  return row.mesh.bRenderCustomDepth
 end,180)
 check(hot and hot<=90,'a loaded40m body must be refreshed without approaching10m')
 check(n.backend:status().componentCleanupDebt==0)
 print('MODEL regional35 late40m firstOffer='..offered..' hot='..hot)
end)

test('all35 due bodies receive their late pieces while full hierarchy FIFO still completes',function()
 local a,n,roots=fixture(35,8);E.ready(a,n);E.advance(a,45)
 local late={};for i,root in ipairs(roots)do root.body.entry.position.X=3500+i*100;late[i]=addPart(a,n,root,i)end
 local first,complete
 for frame=1,600 do
  a.tick();bounds(a,n);local count=0;for _,row in ipairs(late)do if row.mesh.bRenderCustomDepth then count=count+1 end end
  if count>0 and not first then first=frame end
  if count==35 then complete=frame;break end
 end
 local hotCount,recordCount=0,0;for _,row in ipairs(late)do if row.mesh.bRenderCustomDepth then hotCount=hotCount+1 end;if a.session.vision.meshes[row.mesh:GetAddress()]then recordCount=recordCount+1 end end
 print('TRACE late35 first='..tostring(first)..' all='..tostring(complete)..' hotCount='..hotCount..' recordCount='..recordCount..' area='..tostring(a.session.vision.nativeAreaPreparing)..' pending='..n.backend:status().pendingRecords..' failures='..n.backend:status().captureFailures)
 if not complete then local g=a.session.vision
  for i,root in ipairs(roots)do if not late[i].mesh.bRenderCustomDepth then local t=g.actors[root.body.entry.key];print('MISS '..i..' pending='..tostring(t and t.pending and t.pending.stage)..' bg='..tostring(t and t.backgroundPending and t.backgroundPending.stage)..' discovered='..tostring(t and t.areaDiscovered)..' next='..tostring(t and t.nextScan)..' now='..g.now)end end
  print('QUEUE primary='..#g.primaryWork..' bg='..#g.backgroundWork..' scanCursor='..g.cursor..' retained='..tostring(g.nativeScanWindow and #g.nativeScanWindow)..' auditcursor='..tostring(g.nativeScanAuditCursor))
 end
 check(complete and complete<=240,'nearest repeats cannot starve another due regional body')
 local completeTrees=H.wait(a,function()
  local g=a.session.vision;for _,root in ipairs(roots)do local t=g.actors[root.body.entry.key];if not t or not t.areaDiscovered then return false end end;return true
 end,600)
 check(completeTrees,'the original full hierarchy must retain finite FIFO progress')
 print('MODEL regional35 lateAll first='..first..' all='..complete..' fullTreesAfter='..completeTrees)
end)

test('healthy40m to170m to40m retains exact source and tickets without becoming cold',function()
 local a,n,roots=fixture(1,8);local root=roots[1];E.ready(a,n);E.advance(a,60)
 local tracked=a.session.vision.actors[root.body.entry.key];local sourceRoot=tracked.root;local captures=n.backend:status().captureCalls
 local first=#n.events+1;a.session.flight.p.x=210
 for _=1,120 do a.tick();bounds(a,n);check(H.hot(root),'healthy existing fields must not be restored and recaptured at100m')end
 check(a.session.vision.actors[root.body.entry.key]==tracked and tracked.root==sourceRoot and tracked.prefetched and tracked.prefetchBackground)
 a.session.flight.p.x=0;E.advance(a,30)
 check(a.session.vision.actors[root.body.entry.key]==tracked and not tracked.prefetchBackground and H.hot(root))
 local calls=E.actions(n,first);check(calls.capture==0 and calls.release==0 and calls.arm==0 and calls.refresh==0)
 check(n.backend:status().captureCalls==captures)
 print('MODEL healthyRetention transitions2 capture0 release0 arm0 refresh0')
end)

test('transient unrelated logical pending retries healthy demotion without retiring it',function()
 local a,n,roots=fixture(1,8);local root=roots[1];E.ready(a,n);E.advance(a,60)
 local set=n.backend.setRootBackground;local held=0
 n.backend.setRootBackground=function(self,r,value)if value and held<10 then held=held+1;return false,'pending'end;return set(self,r,value)end
 local captures=n.backend:status().captureCalls;a.session.flight.p.x=210
 for _=1,60 do a.tick();bounds(a,n);check(H.hot(root))end
 local t=a.session.vision.actors[root.body.entry.key];check(held==10 and t.prefetched and t.retentionPendingUntil==nil)
 check(n.backend:status().captureCalls==captures and n.backend:status().componentCleanupDebt==0)
end)

test('permanent pending does not extend the existing one-second grace forever',function()
 local a,n,roots=fixture(1,8);local root=roots[1];E.ready(a,n);E.advance(a,60)
 n.backend.setRootBackground=function(_,_,value)if value then return false,'pending'end;return false,'pending'end
 local tracked=a.session.vision.actors[root.body.entry.key];a.session.flight.p.x=210
 for _=1,29 do a.tick();check(not tracked.retired and H.hot(root))end
 check(H.wait(a,function()return tracked.retired end,10),'bounded grace expires even if a busy response never changes')
end)

test('background quota refusal cannot borrow foreground room as retention credit',function()
 local a,n,roots=fixture(49,8);E.ready(a,n);E.advance(a,90);local root=roots[#roots];local tracked=a.session.vision.actors[root.body.entry.key]
 check(n.backend:status().liveRecords==392);a.session.flight.p.x=210
 check(H.wait(a,function()bounds(a,n);return tracked.retired end,120))
 check(not tracked.prefetched and not tracked.retentionPendingUntil)
 check(n.backend:status().backgroundRecords<=384 and n.backend:status().backgroundRoots<=80)
end)

for _,kind in ipairs({'expired','world','root'})do
 test('retention does not preserve an '..kind..' source as a current field authority',function()
  local a,n,roots=fixture(1,8);local root=roots[1];E.ready(a,n);E.advance(a,60)
  local tracked=a.session.vision.actors[root.body.entry.key];local captures=n.backend:status().captureCalls
  if kind=='expired'then root.body.entry.expired=true
  elseif kind=='world'then local foreign=E.A.V.f.object();root.body.entry.actor.GetWorld=function()return foreign end
  else root.body.entry.actor.RootComponent=E.A.V.f.object()end
  a.session.flight.p.x=210
  check(H.wait(a,function()return tracked.retired end,120),'existing root/world/cache proof remains stronger than retention')
  check(n.backend:status().captureCalls==captures,'no new ordinary capture may borrow the stale source')
 end)
end

for _,distance in ipairs({17000,22000})do
 test('an existing prefetched root refreshes a late body at'..distance..'cm without approach',function()
  local a,n,roots=fixture(1,8,distance);E.ready(a,n);E.advance(a,60)
  local root=roots[1];local source=a.session.vision.actors[root.body.entry.key].root
  local row=addPart(a,n,root,1);local hot=H.wait(a,function()bounds(a,n);return row.mesh.bRenderCustomDepth end,120)
  check(hot and hot<=90,'retained background selection must refresh before100m arrival')
  check(a.session.vision.actors[root.body.entry.key].root==source and a.session.flight.p.x==0)
  print('MODEL retainedLate distance='..distance..' hot='..hot)
 end)
end
for _,case in ipairs({{count=10,parts=40,total=400},{count=81,parts=1,total=81}})do
 test('pure healthy demotion retains its tickets at total'..case.total..' without new background admission',function()
  local a,n,roots=fixture(case.count,case.parts);roots[1].body.entry.position.X=-4000
  E.ready(a,n);E.advance(a,120);local root=roots[1];local tracked=a.session.vision.actors[root.body.entry.key]
  local captures=n.backend:status().captureCalls;local first=#n.events+1;a.session.flight.p.x=130
  for _=1,90 do a.tick();bounds(a,n);check(H.hot(root))end
  check(tracked.prefetched and tracked.prefetchBackground and not tracked.retired)
  check(n.backend:status().captureCalls==captures and n.backend:status().backgroundRecords==case.parts)
  local calls=E.actions(n,first);check(calls.capture==0 and calls.arm==0 and calls.release==0 and calls.refresh==0)
  print('MODEL ownedDemotion total='..case.total..' BG='..case.parts..' RPCfield0')
 end)
end

test('metadata full trees stay pending while drained foreground fields permit an existing220m late part',function()
 local a,n,roots=fixture(1,8,22000);E.ready(a,n);E.advance(a,60)
 for index=2,36 do local root=a.addNPC(index,8);root.body.entry.position.X=4000+index*50 end
 publish(a,roots)
 -- Real non-renderer scene children cost hierarchy work but own no field lease.
 local actor=roots[2].body.entry.actor;local helpers={}
 for i=1,200 do
  local node=E.A.V.f.object();node.GetOwner=function()return actor end;node.GetWorld=function()return a.session.world end
  node.GetNumChildrenComponents=function()return 0 end;helpers[i]=node
 end
 roots[2].body.mesh.GetNumChildrenComponents=function()return #helpers end
 roots[2].body.mesh.GetChildComponent=function(_,index)return helpers[index+1]end
 local sawBarrier=false
 check(H.wait(a,function()
  local g=a.session.vision;sawBarrier=sawBarrier or g.nativeFieldPreparing
  return g.nativeAreaPreparing and not g.nativeFieldPreparing and(g.initialScans or 0)==0 and(n.backend:status().foregroundPendingRecords or 0)==0
 end,1200),'must distinguish a completed first field pass from unfinished metadata hierarchy')
 local row=addPart(a,n,roots[1],1);local metadataAtArm
 local hot=H.wait(a,function()
  bounds(a,n);if row.mesh.bRenderCustomDepth then metadataAtArm=a.session.vision.nativeAreaPreparing;return true end
 end,180)
 print('TRACE mixed220 hot='..tostring(hot)..' metadataAtArm='..tostring(metadataAtArm)..' area='..tostring(a.session.vision.nativeAreaPreparing)..' field='..tostring(a.session.vision.nativeFieldPreparing)..' queued='..n.backend:status().pendingRecords..' BG='..n.backend:status().backgroundRecords..' mesh='..tostring(a.session.vision.meshes[row.mesh:GetAddress()]~=nil))
 check(sawBarrier and hot and hot<180 and metadataAtArm,'new background part cannot wait behind the unrelated metadata-only tree')
 print('MODEL metadataOnly fieldBarrier0 late220mHot='..hot..' treeStillPending='..tostring(metadataAtArm))
end)

test('a larger unpublished regional census cannot be treated as a ready foreground snapshot',function()
 local a,n,roots=fixture(1,8,22000);E.ready(a,n);E.advance(a,60)
 check(a.session.vision.nativeArea.censusSize==1 and not a.session.vision.nativeFieldPreparing)
 for index=2,36 do local root=a.addNPC(index,8);root.body.entry.position.X=4000+index*50 end
 publish(a,roots);local first=#n.events+1;addPart(a,n,roots[1],1)
 a.tick();local g=a.session.vision
 check(g.nativeArea.counting and g.nativeArea.entryCount==36 and g.nativeFieldPreparing and g.nativeAreaPreparing,'a prior one-row snapshot cannot admit background before the36-row census')
 for index=first,#n.events do local event=n.events[index]
  if event.op=='componentCapture'then check(event.args[2].owner~=roots[1].body.entry.actor)
  elseif event.op=='componentCaptureBatch'then for _,candidate in ipairs(event.args[2])do check(candidate.owner~=roots[1].body.entry.actor)end end
 end -- Fresh foreground captures are allowed; an unread foreground census still blocks new background work.
end)

test('a retained background credit is not inherited after its fresh root proof fails at full new-admission reserve',function()
 local a,n,roots=fixture(1,8,22000);E.ready(a,n);E.advance(a,60)
 for i=2,36 do local r=a.addNPC(i,12);r.body.entry.position.X=4000+i*50 end
 publish(a,roots);E.ready(a,n);E.advance(a,90)
 check(n.backend:status().liveRecords==428)
 local g=a.session.vision;local target=roots[1];local actor=target.body.entry.actor;local oldTracked=g.actors[target.body.entry.key]
 local oldRoot=actor.RootComponent;local replacement=E.A.V.f.object()
 replacement.GetOwner=function()return actor end;replacement.GetWorld=function()return a.session.world end
 local changed=false;actor.RootComponent=nil
 setmetatable(actor,{__index=function(_,key)
  if key=='RootComponent'then
   for level=2,12 do local frame=debug.getinfo(level,'n');if not frame then break end;if frame.name=='startScan'then changed=true;break end end
   return changed and replacement or oldRoot
  end
 end})
 check(H.wait(a,function()return changed end,120),'fault must occur at the fresh selection proof')
 check(oldTracked.retired and g.actors[target.body.entry.key]==nil,'retired ownership cannot skip the NEW background admission gate')
 check(not g.nativeCapacityReservation and n.backend:status().liveRecords<=428)
end)

test('a loaded32NPC region is already hot from275m through100m arrival and near approach',function()
 local a,n,roots=fixture(32,8,27500)
 for i,root in ipairs(roots)do root.body.entry.position.X=27500+(i%4)*50 end
 local firstHot,complete,arrival,nearby,capturesAtReady
 for frame=1,410 do
  a.session.flight.p.x=frame/30*20;a.tick();bounds(a,n)
  if not firstHot and roots[1].body.mesh.bRenderCustomDepth then firstHot=frame end
  if not complete and all(roots)then complete=frame;capturesAtReady=n.backend:status().captureCalls end
  if not arrival and 27500-a.session.flight.p.x*100<=10000 then arrival=frame end
  if not nearby and 27500-a.session.flight.p.x*100<=1000 then nearby=frame end
  if complete then check(all(roots),'arrival/promotion cannot cool an already prepared region')end
 end
 check(complete and complete<arrival,'existing background lead time should prepare this loaded256part region before arrival')
 check(all(roots)and n.backend:status().captureCalls==capturesAtReady and n.backend:status().componentCleanupDebt==0)
 print('MODEL approach32x8 speed20 first='..firstHot..' all='..complete..' first100m='..arrival..' first10m='..nearby..' recaptures0')
end)
print('PASS all '..passed..' regional continuity contracts; injected only')
