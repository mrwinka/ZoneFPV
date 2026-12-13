-- Production Vision/Backend/Port/Lease with loaded metadata/native9ms/30Hz.
-- Capacity replacement and exact cleanup are tested; no GPU/game assertion.
ZONEFPV_THERMAL_EVENT_FIXTURE_ONLY=true
local E=dofile('tests/thermal_event_repair_test.lua');ZONEFPV_THERMAL_EVENT_FIXTURE_ONLY=nil
local V=E.A.V.vision
local function check(v,m)assert(v,m or'check failed')end
local passed=0;local focus=os.getenv('ZONEFPV_ACTOR_CAPACITY_FOCUS')
local function test(name,fn)if focus and not name:find(focus,1,true)then return end;fn();passed=passed+1;print('PASS '..name)end
local function hot(root)for _,r in ipairs(root.rows)do if not r.mesh.bRenderCustomDepth then return false end end;return true end
local function wait(a,fn,limit)for i=1,limit or 180 do a.tick();if fn()then return i end end end
local function copy(t)local r={};for k,v in pairs(t)do r[k]=v end;return r end
local function remint(a,n)
 local dispatch=n.dispatch;local bases,records={},{};local gen,serial;serial=0
 n.dispatch=function(op,scope,...)
  if op~='componentCapture'then return dispatch(op,scope,...)end
  local generation,candidate=...
  if not n.inBatch then n.events[#n.events+1]={op=op,args=table.pack(...),scope=scope};if n.hook then n.hook(op,...)end end
  local mesh,owner=candidate.component,candidate.owner
  if not mesh or not owner or mesh:GetOwner()~=owner or owner:GetWorld()~=a.session.world then return nil end
  local base=bases[mesh]
  if not base then for _,p in pairs(n.proofs)do if p.identity.object==mesh and p.owner.object==owner then base=p;bases[mesh]=p;break end end end
  if not base or not n.matches(base.identity,mesh)or not n.matches(base.owner,owner)then return nil end
  if gen~=generation then gen=generation;records={}end
  local record=records[mesh]
  if not record or n.nativeRetired[record.ownership.nativeToken]then
   serial=serial+1;local p=copy(base);p.nativeToken='capacity-token-'..serial;p.identity=n.identity(mesh);p.owner=n.identity(owner)
   n.proofs[p.nativeToken]=p;record={mesh=mesh,ownership=p};records[mesh]=record
  end
  return record
 end
end
local function crowded(count,parts,lastCount,position,captureMax)
 local a,n,roots,rows=E.fixture(0,0,captureMax or 4);remint(a,n)
 for i=1,count do local root=a.addNPC(i,i==count and(lastCount or parts)or parts);root.body.entry.position.X=position and position(i)or 2000+i*150 end
 local frame=E.ready(a,n);E.advance(a,90)
 return a,n,roots,rows,frame
end
local function assertCaps(a,n)
 local st=n.backend:status();local g=a.session.vision;check(st.liveRecords<=512 and st.liveRoots<=96 and #g.meshOrder<=512 and g.actorCount<=96 and #g.actorOrder==g.actorCount)
 check(a.maxActiveCalls()<=1,'9ms active RPC still stops the second dispatch under existing4ms guard')
end
local function near(a,index,count,x)local root=a.addNPC(index,count);root.body.entry.position.X=x or 300;return root end

local function child97Fixture()
 local a,n,roots,rows=E.fixture(0,0,4);remint(a,n)
 local target=a.addNPC(1,96);target.body.entry.position.X=300
 for index=2,27 do local root=a.addNPC(index,16);root.body.entry.position.X=2000+index*150 end
 E.ready(a,n);E.advance(a,90);check(n.backend:status().assignedSlots==512)
 local row=E.A.V.fieldComponent(a,{type=3,actor=target.body.entry.actor,name='AreaNPC1:LateCloth97',assetName='/Game/SK_clo_late97.SK_clo_late97'})
 table.remove(a.session.worldExperiments.entries);row.entry=target.body.entry;row.mesh.parent=target.body.mesh
 row.mesh.bRenderCustomDepth=false;row.mesh.CustomDepthStencilValue=18;row.mesh.CustomDepthStencilWriteMask=4
 local handle='component-'..row.mesh:GetAddress()
 n.proofs[handle]={identity=n.identity(row.mesh),owner=n.identity(target.body.entry.actor),root='area-root-1',rootToken='area-root-1',world='world-1',path={},nativeToken=handle}
 target.rows[#target.rows+1]=row;target.components[#target.components+1]=row.mesh;rows[#rows+1]=row
 function target.body.mesh:GetNumChildrenComponents()return 1 end
 function target.body.mesh:GetChildComponent(index)if index==0 then return row.mesh end end
 a.session.cameraForward={X=-1,Y=0,Z=0}
 return a,n,target,row,roots
end

test('full512 foreground parts yield a whole farther actor for the late3m16part NPC',function()
 local a,n,roots,rows,initial=crowded(32,16);local before=n.backend:status();check(before.assignedSlots==512)
 local late=near(a,33,16);local first,complete
 a.session.cameraForward={X=-1,Y=0,Z=0}
 local function noGaze()error('capacity reservation must not depend on camera projection or render recency')end
 a.session.controller={ProjectWorldLocationToScreen=noGaze};late.body.entry.actor.WasRecentlyRendered=noGaze
 for _,row in ipairs(late.rows)do row.mesh.WasRecentlyRendered=noGaze end
 for i=1,180 do a.tick();assertCaps(a,n);if not first and late.rows[1].mesh.bRenderCustomDepth then first=i end;if hot(late)then complete=i;break end end
 check(complete and complete<=120,'late whole outfit must not stay excluded behind full farther foreground capacity')
 local st=n.backend:status();check(st.componentCleanupDebt==0 and st.rootCleanupDebt==0)
 check(a.session.vision.nativeCapacityReplacements==1,'one whole16part victim reserves the entire16part arrival')
 check(st.assignedSlots==512 and st.liveRecords==512)
 print('MODEL capacity512 initialReady='..initial..' lateFirst='..tostring(first)..' lateAll='..tostring(complete)..' newParts=16 peakRPC='..a.maxActiveCalls())
 for _,row in ipairs(rows)do E.A.V.untouched(row)end
end)
test('one spare slot cannot strand the remaining15parts of a nearby outfit',function()
 local a,n=crowded(32,16,15);check(n.backend:status().assignedSlots==511)
 local late=near(a,33,16);local complete=wait(a,function()assertCaps(a,n);return hot(late)end,240)
 if not complete then
  local g=a.session.vision;local tracked=g.actors[late.body.entry.actor:GetAddress()];local res=g.nativeCapacityReservation;local st=n.backend:status();local count=0
  for _,r in ipairs(late.rows)do if r.mesh.bRenderCustomDepth then count=count+1 end end
  print('TRACE partial511 hot='..count..' tracked='..tostring(tracked~=nil)..' denied='..tostring(tracked and tracked.nativeCapacityDenied)..' discovered='..tostring(tracked and tracked.areaDiscovered)..' reservation='..tostring(res~=nil)..' stage='..tostring(res and res.job.stage)..' required='..tostring(res and res.required)..' live='..st.liveRecords..' pending='..st.pendingRecords..' area='..tostring(g.nativeAreaPreparing)..' replaces='..tostring(g.nativeCapacityReplacements))
 end
 check(complete and complete<=180,'the existing partial actor must request whole remaining-body capacity')
 check(n.backend:status().componentCleanupDebt==0)
 print('MODEL partial511 lateAll='..complete)
end)
test('a complete cleanly retired victim can return under a new discovery without mode cycle',function()
 local a,n,roots=crowded(32,16);local late=near(a,33,16);check(wait(a,function()return hot(late)end,180))
 local victim
 for _,candidate in ipairs(roots)do
  if not hot(candidate)then check(not victim,'exactly one whole actor supplies this16part reservation');victim=candidate end
 end
 check(victim,'a real eligible farther actor was restored, not silently left owned')
 for _,row in ipairs(victim.rows)do check(not row.mesh.bRenderCustomDepth,'every old leaf closed before reserved admission')end
 a.session.flight.p.x=victim.body.entry.position.X/100 -- Return to the observed victim, whose full discovery was actually eligible.
 local captureCount=n.backend:status().captureCalls
 local complete=wait(a,function()assertCaps(a,n);return hot(victim)end,240)
 check(complete,'exact old releaseACK plus fresh native tokens must permit victim return')
 check(n.backend:status().captureCalls>captureCount and n.backend:status().componentCleanupDebt==0)
 print('MODEL cleanVictimReturn all='..complete)
end)
test('marginal radial differences below3m cannot churn nearby whole outfits',function()
 local a,n=crowded(32,16,nil,function(i)return 200+i*4 end);local late=near(a,33,16,180)
 E.advance(a,150);assertCaps(a,n);check(not hot(late));check((a.session.vision.nativeCapacityReplacements or 0)==0)
 check(n.backend:status().assignedSlots==512,'all nearby existing leases stay intact under the hysteresis bound')
end)
test('root quota is reserved and released before admitting the97th near actor',function()
 local a,n=crowded(96,2,nil,function(i)return 2000+i*60 end);check(n.backend:status().liveRoots==96)
 local late=near(a,97,4);local complete=wait(a,function()assertCaps(a,n);return hot(late)end,240)
 check(complete,'the farthest complete actor can release its root budget for the nearby arrival')
 print('MODEL capacity96Roots lateAll='..complete)
end)
test('96near roots cannot be churned for a marginally nearer97th root',function()
 local a,n=crowded(96,2,nil,function(i)return 200+i end);local late=near(a,97,4,180)
 E.advance(a,150);check(not hot(late));assertCaps(a,n);check(n.backend:status().liveRoots==96)
 check((a.session.vision.nativeCapacityReplacements or 0)==0)
end)
test('a hidden candidate at96roots cannot evict a valid farther actor before positive classification',function()
 local a,n=crowded(96,2,nil,function(i)return 2000+i*60 end);local late=near(a,97,4)
 late.body.entry.actor.bHidden=true -- Keep published metadata false to require the actual renderer observation.
 local first=#n.events+1
 for _=1,90 do a.tick();assertCaps(a,n)end
 check((a.session.vision.nativeCapacityReplacements or 0)==0 and n.backend:status().assignedSlots==192)
 check(not hot(late)and a.session.vision.actorCount==96)
 for index=first,#n.events do local event=n.events[index]
  if event.op=='componentCapture'then check(event.args[2].owner~=late.body.entry.actor)
  elseif event.op=='componentCaptureBatch'then for _,candidate in ipairs(event.args[2])do check(candidate.owner~=late.body.entry.actor)end end
 end
end)
test('foreign leaf ownership during cleanup wait never becomes a new capture or field write',function()
 local a,n=crowded(32,16);local late=near(a,33,16)
 check(wait(a,function()local g=a.session.vision;return g.nativeCapacityReservation and g.nativeCapacityReservation.victimRoot end,90))
 local row=late.rows[4];local foreign=E.A.V.f.object();row.mesh.GetOwner=function()return foreign end
 E.advance(a,180);check(not row.mesh.bRenderCustomDepth);assertCaps(a,n)
 for _,e in ipairs(n.events)do if e.op=='componentCapture'then check(e.args[2].component~=row.mesh,'fresh owner guard must reject the stale candidate before native capture')end end
end)
test('world loss during preflight cannot consume the reserved actor budget',function()
 local a,n=crowded(32,16);local late=near(a,33,16)
 check(wait(a,function()return a.session.vision.nativeCapacityReservation~=nil end,60))
 local foreign=E.A.V.f.object();late.body.entry.actor.GetWorld=function()return foreign end
 E.advance(a,180);check(not hot(late));for _,row in ipairs(late.rows)do check(not row.mesh.bRenderCustomDepth)end
 assertCaps(a,n)
end)
test('stop while an actor awaits capacity clears the advisory reservation and allows no ordinary work',function()
 local a,n=crowded(32,16);local late=near(a,33,16)
 check(wait(a,function()return a.session.vision.nativeCapacityReservation~=nil end,60))
 local first=#n.events+1;V.stop(a.session,'capacity cancelled');check(a.session.vision.nativeCapacityReservation==nil)
 E.advance(a,240);local calls=E.actions(n,first);check(calls.arm==0 and calls.capture==0 and calls.refresh==0)
 check(not hot(late))
end)
test('two new nearby actors consume independent reserved whole-outfit room in finite order',function()
 local a,n=crowded(32,16);local first=near(a,33,16,300);local second=near(a,34,16,900)
 local complete=wait(a,function()assertCaps(a,n);return hot(first)and hot(second)end,360)
 check(complete,'the one-reservation bound cannot permanently starve another nearby outfit')
 check((a.session.vision.nativeCapacityReplacements or 0)==2)
 print('MODEL twoCapacityArrivals all='..complete)
end)
test('an unacknowledged victim root cannot mint capacity merely from lower live counts',function()
 local a,n,roots=crowded(32,16);local actual=n.backend.sourceRootClosed;check(type(actual)=='function')
 local late=near(a,33,16);n.backend.sourceRootClosed=function()return false end
 check(wait(a,function()local r=a.session.vision.nativeCapacityReservation;return r and r.victimRoot end,90))
 local victim=a.session.vision.nativeCapacityReservation.victimRoot.actor
 for _,root in ipairs(roots)do if root.body.entry.actor==victim then root.body.entry.suspended=true end end -- Isolate the actual victim's ACK from legitimate rediscovery.
 E.advance(a,150);check(not hot(late));local st=n.backend:status();check(st.liveRecords==496,'victim can be physically clean while its scheduling acknowledgment is withheld')
 check(a.session.vision.nativeCapacityReplacements==1,'a missing exactACK cannot trigger endless victim churn')
 n.backend.sourceRootClosed=actual;check(wait(a,function()return hot(late)end,150))
end)
test('permanent victim identity debt stays charged and cannot be used as admission credit',function()
 local a,n,roots=crowded(32,16);local objects={};for _,root in ipairs(roots)do for _,r in ipairs(root.rows)do objects[r.mesh]=true end end
 local dispatch=n.dispatch
 n.dispatch=function(op,scope,...)
  local generation,token,action=...
  if op=='componentFields'and action=='release'and n.proofs[token]and objects[n.proofs[token].identity.object]then
   return {ok=false,reason='injected exact Identity9 restoration unavailable',owned=7,retryable=true}
  end
  return dispatch(op,scope,...)
 end
 local captures=n.backend:status().captureCalls;local late=near(a,33,16);E.advance(a,180)
 local st=n.backend:status();check(not hot(late));check(st.componentCleanupDebt>0 and st.liveRecords==512)
 check(st.captureCalls==captures,'unclosed owned originals cannot produce fresh near captures')
 check(a.session.vision.nativeCapacityReplacements==1,'the retained victim cannot be hidden by replacing the rest of the crowd')
 assertCaps(a,n)
end)
test('a replaced source cache row cancels only the old advisory reservation',function()
 local a,n=crowded(32,16);local late=near(a,33,16)
 check(wait(a,function()return a.session.vision.nativeCapacityReservation~=nil end,60))
 local old=late.body.entry;old.expired=true
 E.advance(a,120);check(a.session.vision.nativeCapacityReservation==nil and not hot(late))
 for _,r in ipairs(late.rows)do check(not r.mesh.bRenderCustomDepth)end
 assertCaps(a,n)
end)
test('capacity reservation also progresses under the verified legacy2capture prefix',function()
 local a,n=crowded(32,16,nil,nil,2);local late=near(a,33,16)
 local complete=wait(a,function()assertCaps(a,n);return hot(late)end,180)
 check(complete and complete<=90,'fallback2cannot lose exact whole-actor reservation progress')
 print('MODEL captureCap2 lateAll='..complete)
end)
test('finite Lua metadata cost still respects work and array limits while preparing the whole nearby outfit',function()
 local a,n,roots,rows=crowded(32,16);local late=near(a,33,16);local depth=0;local dispatch=n.dispatch
 n.dispatch=function(...)
  depth=depth+1;local result=table.pack(pcall(dispatch,...));depth=depth-1
  if not result[1]then error(result[2])end;return table.unpack(result,2,result.n)
 end
 local seen={}
 local function cost(object)
  if seen[object]then return end;seen[object]=true
  for _,name in ipairs({'GetClass','GetFName','GetWorld','GetOwner','GetAttachParent','GetSkinnedAsset','K2_GetComponentsByClass'})do
   local fn=object[name];if type(fn)=='function'then object[name]=function(self,...)if depth==0 then n.clock=n.clock+.0001 end;return fn(self,...)end end
  end
 end
 for _,root in ipairs(roots)do cost(root.body.entry.actor);for _,row in ipairs(root.rows)do cost(row.mesh);cost(row.asset)end end
 local complete=wait(a,function()
  assertCaps(a,n);local g=a.session.vision;check((g.workSteps or 0)<=16 and(g.arrayQueries or 0)<=1,'existing cooperative work/array limits')
  return hot(late)
 end,180)
 check(complete and complete<=120,'metadata cost is finite; no whole-area cache pass is required for reserved nearby actor')
 print('MODEL metadata0.1ms lateAll='..complete)
end)
test('a palette change during reserved capture preserves the generation until thermal is disabled',function()
 local a,n=crowded(32,16);local late=near(a,33,16);local captures=n.backend:status().captureCalls
 check(wait(a,function()return n.backend:status().captureCalls>captures and not hot(late)end,120),'switch during actual capture')
 local old=a.session.vision;check(V.apply(a.session,14,E.A.V.f.log))
 local complete=wait(a,function()
  check(a.session.vision==old,'a palette switch must keep the original capture and compositor')
  return V.applied(a.session,14) and hot(late)
 end,180)
 check(complete,'the requested palette and reserved actor must apply in the original generation')
 local st=n.backend:status();check(st.componentCleanupDebt==0 and st.rootCleanupDebt==0 and st.quarantineLedgerDebt==0)
 assertCaps(a,n)
 check(V.apply(a.session,0,E.A.V.f.log))
 check(wait(a,function()return a.session.vision==nil end,1200),'disabling thermal must still retire every ticket')
 st=n.backend:status()
 check(st.cleanupAcknowledged and st.cameraRowRemoved and st.claims==0 and st.quarantineLedgerDebt==0)
 print('MODEL capacityPaletteCycle nearHot='..complete)
end)
test('a tight20m crowd can yield to its closest1m actor without a25m gap',function()
 local a,n=crowded(32,16,nil,function(i)return 1200+i*25 end);local late=near(a,33,16,100)
 local complete=wait(a,function()assertCaps(a,n);return hot(late)end,180)
 check(complete and complete<=90,'adaptive inner-radius hysteresis must admit the clearly closest actor')
 check(a.session.vision.nativeCapacityReplacements==1)
 print('MODEL tight20m closest1mAll='..complete)
end)
test('an ineligible25.1m outer victim cannot hide an eligible20m inner victim',function()
 local a,n=crowded(32,16,nil,function(i)return i==32 and 2510 or 2000 end)
 local late=near(a,33,16,100)
 local complete=wait(a,function()assertCaps(a,n);return hot(late)end,120)
 check(complete,'choose the farthest among eligible victims across the adaptive threshold')
 check(a.session.vision.nativeCapacityReplacements==1)
 print('MODEL adaptiveBoundary nearAll='..complete)
end)
test('a blocked3m requester cannot hide a later2m candidate with a valid farther victim',function()
 local a,n=crowded(32,16,nil,function(i)return i==1 and 200 or 2750 end)
 local blocked=near(a,33,16,300);E.advance(a,60)
 check(not hot(blocked)and(a.session.vision.nativeCapacityReplacements or 0)==0,'27.5m minus3m is below outer25m gap')
 local later=near(a,34,16,200)
 local complete=wait(a,function()assertCaps(a,n);return hot(later)end,180)
 check(complete and complete<=90,'the rejected observation must yield discovery to the closer candidate')
 print('MODEL blockedThenCloser all='..complete)
end)
test('an unfulfillable request releases initial barriers so an active near16part outfit repairs',function()
 local a,n,roots=crowded(32,16,nil,function(i)return i==1 and 200 or 2750 end)
 local blocked=near(a,33,16,300)
 check(wait(a,function()local g=a.session.vision;return g.nativeCapacityBlocked and g.nativeCapacityBlocked[blocked.body.entry]and not g.nativeCapacityReservation and(g.initialScans or 0)==0 and not g.nativeFieldPreparing end,120),'blocked admission must not masquerade as active FIELD preparation while the metadata FIFO continues')
 local target=roots[1];for _,row in ipairs(target.rows)do row.mesh.bRenderCustomDepth=false end
 local complete=wait(a,function()assertCaps(a,n);return hot(target)end,120)
 check(complete and complete<=60,'blocked admission cannot indefinitely disable the existing same-actor repair cohort')
 check(not hot(blocked)and(a.session.vision.nativeCapacityReplacements or 0)==0)
 print('MODEL blockedAdmission active16Repair='..complete)
end)
test('a permanently unclosed parked root cannot starve the next parked root with a valid ACK',function()
 local a,n,roots=crowded(32,16);local failedMesh,heldActor;local oldMeshes={};for _,root in ipairs(roots)do for _,row in ipairs(root.rows)do oldMeshes[row.mesh]=true end end;local dispatch=n.dispatch
 n.dispatch=function(op,scope,...)
  local generation,token,action=...
  if op=='componentFields'and action=='release'and n.proofs[token]and oldMeshes[n.proofs[token].identity.object]then
   if not failedMesh then failedMesh=n.proofs[token].identity.object;heldActor=n.proofs[token].owner.object end
   if n.proofs[token].identity.object==failedMesh then return {ok=false,reason='injected retained Identity9',owned=7,retryable=true}end
  end
  return dispatch(op,scope,...)
 end
 local blockedA=near(a,33,16,300)
 check(wait(a,function()local g=a.session.vision;return g.nativeCapacityBlocked and g.nativeCapacityBlocked[blockedA.body.entry]and not g.nativeCapacityReservation end,180))
 check(n.backend:status().componentCleanupDebt>=1);for _,root in ipairs(roots)do if root.body.entry.actor==heldActor then root.body.entry.suspended=true end end
 local filling=near(a,34,14,600);check(wait(a,function()return hot(filling)end,180),'other actors may use actual spare slots without borrowing retained debt')
 local actual=n.backend.sourceRootClosed;local blockedB=near(a,35,32,200);local rootB;local permit=false
 n.backend.sourceRootClosed=function(self,root)if rootB and root==rootB and not permit then return false end;return actual(self,root)end
 check(wait(a,function()
  local res=a.session.vision.nativeCapacityReservation
  if res and res.tracked.entry==blockedB.body.entry and res.victimRoot then rootB=res.victimRoot;return true end
 end,180))
 for _,root in ipairs(roots)do if root.body.entry.actor==rootB.actor then root.body.entry.suspended=true end end
 check(wait(a,function()local g=a.session.vision;return g.nativeCapacityBlocked and g.nativeCapacityBlocked[blockedB.body.entry]and not g.nativeCapacityReservation end,180))
 permit=true
 local complete=wait(a,function()assertCaps(a,n);return hot(blockedB)end,240)
 check(complete and complete<=120,'the earliest failed closure must not consume every observation turn')
 check(not hot(blockedA)and n.backend:status().componentCleanupDebt>=1 and hot(filling),'the first debt remains charged and unrelated actors remain hot')
 print('MODEL parkedAUnclosed parkedBAckToAll32='..complete)
end)
for _,kind in ipairs({'excluded','skin'})do
 test('preflight renderer becomes '..kind..' while waiting and is freshly classified before publication',function()
  local a,n=crowded(32,16);local late=near(a,33,16);local row=late.rows[4]
  check(wait(a,function()local r=a.session.vision.nativeCapacityReservation;return r and r.victimRoot~=nil end,90))
  local asset=E.A.V.f.object();asset.GetFullName=function()return kind=='excluded'and'/Game/SK_cornea.SK_cornea'or'/Game/SK_fac_head.SK_fac_head'end
  row.mesh.GetSkinnedAsset=function()return asset end
  local first=#n.events+1
  if kind=='excluded'then
   check(wait(a,function()for index,r in ipairs(late.rows)do if index~=4 and not r.mesh.bRenderCustomDepth then return false end end;return true end,150))
   check(not row.mesh.bRenderCustomDepth and not a.session.vision.meshes[row.mesh:GetAddress()],'old positive classification cannot admit an optical card')
   for index=first,#n.events do local e=n.events[index]
    if e.op=='componentCapture'then check(e.args[2].component~=row.mesh)
    elseif e.op=='componentCaptureBatch'then for _,candidate in ipairs(e.args[2])do check(candidate.component~=row.mesh)end end
   end
  else
   check(wait(a,function()return hot(late)end,150));check(row.mesh.CustomDepthStencilValue==241,'current head asset selects current skin tag before first ARM')
   check(a.session.vision.meshes[row.mesh:GetAddress()].nativeRendererIdentity.object==asset)
   check(E.actions(n,first).refresh==0,'no second repair is needed to correct a stale preflight baseline')
  end
  assertCaps(a,n);E.A.V.untouched(row)
 end)
end

test('a fresh same-Agent97th child is hot from addition without waiting for the old96part hierarchy',function()
 local a,n,target,row,roots=child97Fixture();local hint,preflight,published,complete;local farReads,farRoots=0,{}
 for rootIndex=2,#roots do
  for _,r in ipairs(roots[rootIndex].rows)do
   local old=r.mesh.GetNumChildrenComponents
   r.mesh.GetNumChildrenComponents=function(self,...)farReads=farReads+1;farRoots[rootIndex]=true;if old then return old(self,...)end;return 0 end
  end
 end
 for i=1,180 do
  a.tick();assertCaps(a,n);local g=a.session.vision;local tracked=g.actors[target.body.entry.actor:GetAddress()]
  check((g.workSteps or 0)<=16 and(g.arrayQueries or 0)<=1)
  if not hint and tracked.nativeCapacityMiss then hint=i end
  if not preflight and g.nativeCapacityReservation and g.nativeCapacityReservation.items[1]then preflight=i end
  if not published and g.meshes[row.mesh:GetAddress()]then published=i end
  if row.mesh.bRenderCustomDepth then complete=i;break end
 end
 check(complete and complete<=40,'known96component body repeats cannot delay a newly added nearby direct child beyond40updates')
 check(hint and hint<complete and n.backend:status().componentCleanupDebt==0,'positive discovery must precede the<=40update heat deadline')
 E.advance(a,180);local rootCount=0;for _ in pairs(farRoots)do rootCount=rootCount+1 end
 check(farReads>20 and rootCount>=8,'alternating urgent selection must retain real distant FIFO hierarchy progress')
 local known=0;for _,r in ipairs(a.session.vision.meshOrder)do if r.mesh==row.mesh then known=known+1 end end
 check(known==1 and row.mesh.bRenderCustomDepth,'periodic direct child refresh cannot duplicate or remove a discovered child')
 -- A subsequent actual CPU reset still enters the existing guarded repair.
 row.mesh.bRenderCustomDepth=false;local repaired=wait(a,function()assertCaps(a,n);return row.mesh.bRenderCustomDepth end,90)
 check(repaired and repaired<=60,'direct child discovery cannot block ordinary active repair')
 print('MODEL child97 addedToHint='..hint..' preflight='..preflight..' published='..published..' hot='..complete..' farRoots='..rootCount..' farChildReads='..farReads..' dirtyRepair='..repaired)
 E.A.V.untouched(row)
end)
for _,kind in ipairs({'foreign','excluded','reused'})do
 test('a denied97th child becoming '..kind..' cannot borrow the earlier positive hint',function()
  local a,n,target,row=child97Fixture()
  check(wait(a,function()local r=a.session.vision.nativeCapacityReservation;return r and r.victimRoot end,120))
  if kind=='foreign'then local foreign=E.A.V.f.object();row.mesh.GetOwner=function()return foreign end
  elseif kind=='excluded'then local asset=E.A.V.f.object();asset.GetFullName=function()return '/Game/SK_cornea.SK_cornea'end;row.mesh.GetSkinnedAsset=function()return asset end
  else row.mesh.GetFName=function()return 'Recycled97thChild'end end
  local first=#n.events+1;E.advance(a,120);check(not row.mesh.bRenderCustomDepth);assertCaps(a,n)
  if kind=='excluded'then
   for index=first,#n.events do local e=n.events[index]
    if e.op=='componentCapture'then check(e.args[2].component~=row.mesh)
    elseif e.op=='componentCaptureBatch'then for _,candidate in ipairs(e.args[2])do check(candidate.component~=row.mesh)end end
   end
  else
   -- A later fresh ordinary hierarchy observation may ask native again; the
   -- foreign/recycled identity still cannot mint a successful native lease.
   check(n.backend:status().captureFailures<=4,'existing3ordinary+onequalified bound remains finite')
   local record=a.session.vision.meshes[row.mesh:GetAddress()]
   local _,_,state=record and n.backend:fieldExpectation(record)
   check(state~='active')
  end
 end)
end
test('cancellation in a nearby direct child callback performs no later capture or ordinary field work',function()
 local a,n,target,row=child97Fixture();local cancelled=false
 target.body.mesh.GetChildComponent=function(_,index)
  if index==0 then cancelled=true;V.stop(a.session,'direct child callback cancelled');return row.mesh end
 end
 local first=#n.events+1
 for _=1,180 do
  -- The callback changes this update from active to stopping. The existing
  -- stop pump allows2RPC; the active9ms lane still allows1 before transition.
  local before=#n.events;local wasCancelled=cancelled;a.frames=a.frames+1;V.update(a.session,a.frames/30)
  local calls=#n.events-before;check(calls<=2)
  if not wasCancelled and not cancelled then check(calls<=1)end
 end
 check(cancelled and not row.mesh.bRenderCustomDepth)
 local c=E.actions(n,first);check(c.capture==0 and c.arm==0 and c.refresh==0)
end)

print('PASS all '..passed..' whole-actor capacity contracts; injected only')
