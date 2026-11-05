-- Actual production Lua scheduler with injected loaded actors/native9ms calls.
-- No game streaming, render/GPU or wall-clock success claim.
ZONEFPV_THERMAL_AREA_FIXTURE_ONLY=true
local A=dofile('tests/thermal_area_preparation_test.lua');ZONEFPV_THERMAL_AREA_FIXTURE_ONLY=nil
local function check(v,m)assert(v,m or'check failed')end
local passed=0
local function test(name,fn)fn();passed=passed+1;print('PASS '..name)end
local function move(root,x)
 root.body.entry.position.X=x
end
local function run(a,n)for _=1,n do a.tick()end end
local function ready(a,n)
 for _=1,1200 do a.tick();if n.backend and n.backend:status().active then return end end
 error('active generation required')
end
local function generation(backend)
 for i=1,40 do local name,value=debug.getupvalue(backend.status,i);if name=='g'then return value end end
end
test('continuous flight prepares a loaded behind-camera NPC before100m arrival',function()
 local a,n=A.areaFixture(0,0);local root=a.addNPC(1,12);move(root,16000)
 a.session.cameraForward={X=-1,Y=0,Z=0};a.begin()
 local firstArm,arrival
 for frame=1,180 do
  a.session.flight.p.x=frame/30*10;a.tick()
  if not firstArm and a.allArmed()then firstArm=frame end
  if root.body.entry.position.X-a.session.flight.p.x*100<=10000 then arrival=frame;break end
 end
 check(firstArm and firstArm<arrival,'the existing100m gate must not leave an already-loaded approaching NPC cold until arrival')
 local status=n.backend:status();check(status.backgroundRecords<=64 and status.backgroundRoots<=4)
 print('TRACE continuous10mps target160m parts12 native9ms30Hz firstAllArm='..firstArm..' foregroundArrival='..arrival)
end)
test('prefetch promotes the same native root and leases without new captures releases or pulses',function()
 local a,n=A.areaFixture(0,0);local root=a.addNPC(1,12);move(root,15000);a.begin();run(a,240)
 check(a.allArmed(),'loaded background target must be primed')
 local tracked=a.session.vision.actors[root.body.entry.key];local sourceRoot=tracked.root
 local handles={};for _,entry in ipairs(generation(n.backend).records)do handles[entry.record.mesh]=entry.lease and entry.lease.token end
 local captures=n.backend:status().captureCalls;local refresh=n.backend:status().renderRefreshes
 a.session.flight.p.x=60;a.tick()
 check(a.session.vision.actors[root.body.entry.key]==tracked and tracked.root==sourceRoot and not tracked.prefetchBackground)
 check(n.backend:status().captureCalls==captures and a.allArmed(),'promotion must not release or recapture')
 for _,entry in ipairs(generation(n.backend).records)do check(handles[entry.record.mesh]==entry.lease.token,'captured handles remain exact')end
 check(n.backend:status().renderRefreshes==refresh,'promotion itself must not pulse rendering')
end)
test('background four roots and64parts caps include queued ownership and preserve foreground capacity',function()
 local a,n=A.areaFixture(0,0)
 for i=1,6 do move(a.addNPC(i,24),12000+i*1000)end
 a.begin();run(a,700)
 local s=n.backend:status();check(s.backgroundRoots<=4 and s.backgroundRecords<=64 and s.backgroundRecords>0)
 check(a.session.vision.nativePrefetchParts<=64 and a.session.vision.nativePrefetchRoots<=4)
 local foreground=a.addNPC(7,12);move(foreground,500)
 for _=1,150 do a.tick();local all=true;for _,r in ipairs(foreground.rows)do all=all and r.mesh.bRenderCustomDepth end;if all then break end end
 for _,r in ipairs(foreground.rows)do check(r.mesh.bRenderCustomDepth,'foreground new body must precede unstarted background jobs')end
 check(n.backend:status().backgroundRecords<=64)
end)
test('only prefetched provenance retains to275m and ordinary foreground still retires at100m',function()
 local a,n=A.areaFixture(0,0);local pref=a.addNPC(1,4);move(pref,15000)
 local fg=a.addNPC(2,4);move(fg,1000);a.begin();run(a,300)
 check(a.allArmed());move(pref,27000);move(fg,-11000);run(a,120)
 for _,r in ipairs(pref.rows)do check(r.mesh.bRenderCustomDepth,'valid prefetch stays primed inside275m')end
 for _,r in ipairs(fg.rows)do check(not r.mesh.bRenderCustomDepth,'ordinary departed foreground keeps100m cleanup')end
 move(pref,28000);run(a,120)
 for _,r in ipairs(pref.rows)do check(not r.mesh.bRenderCustomDepth,'prefetch beyond275m must restore exactly')end
 check(n.backend:status().componentCleanupDebt==0)
end)
test('a64part capped background root completes remaining foreground parts on promotion without duplicate leases',function()
 local a,n=A.areaFixture(0,0);local root=a.addNPC(1,80);move(root,15000);a.begin();run(a,450)
 check(n.backend:status().backgroundRecords==64,'one huge background root owns at most64parts')
 local before=n.backend:status().captureCalls;check(before==64)
 a.session.flight.p.x=60
 for _=1,500 do a.tick();if a.allArmed()then break end end
 check(a.allArmed(),'foreground promotion must reopen a partial discovery, not claim the root complete')
 check(n.backend:status().captureCalls==80,'only16 new captures; the original64 are retained')
end)
test('hidden suspended expired foreign-world nonNPC and outside250m candidates never prefetch',function()
 local a,n=A.areaFixture(0,0);local roots={}
 for i=1,6 do roots[i]=a.addNPC(i,2);move(roots[i],15000)end
 roots[1].body.entry.hiddenNPC=true;roots[2].body.entry.suspended=true;roots[3].body.entry.expired=true
 local foreignWorld=A.V.f.object();roots[4].body.entry.actor.GetWorld=function()return foreignWorld end
 roots[5].body.entry.type=3;move(roots[6],25100)
 a.begin();run(a,150)
 check(n.backend:status().backgroundRecords==0)
 for _,r in ipairs(roots)do for _,row in ipairs(r.rows)do check(not row.mesh.bRenderCustomDepth)end end
end)
test('an instantaneous300m teleport outside the prepared region remains honestly cold',function()
 local a,n=A.areaFixture(0,0);local far=a.addNPC(1,12);move(far,30000);a.begin();run(a,150)
 check(not a.allArmed()and n.backend:status().backgroundRecords==0)
 a.session.flight.p.x=300;a.tick();check(not a.allArmed(),'unprepared loaded teleport is not claimed instant')
 for _=1,200 do a.tick();if a.allArmed()then break end end
 check(a.allArmed(),'normal foreground route still completes after teleport')
end)
local function assigned(f,count)
 for _=1,5000 do f.step();if f.backend:status().assignedSlots==count and not f.backend:status().logicalPhasePending then return end end
 error('backend assignment did not close')
end
local function backendFixture()
 local f=A.B.fixture(true,true);f.active();return f
end
local function offer(f,root,background)
 local row=f.record(1,root);local record=f.discovery(row);record.nativeBackground=background
 return f.backend:offerComponent(record,'clothing',background and 15000^2 or 1),row,record
end
test('backend reserves128components at383/384 and16roots at79/80 after foreground work drains',function()
 local f=backendFixture()
 for _=1,383 do check(offer(f,'foreground',false))end
 assigned(f,383);check(f.backend:status().liveRecords==383)
 check(offer(f,'background',true));check(f.backend:status().liveRecords==384)
 check(not offer(f,'background',true),'the385th live record cannot be background')
 local roots=backendFixture()
 for index=1,79 do check(offer(roots,'foreground-'..index,false))end
 assigned(roots,79);check(roots.backend:status().liveRoots==79)
 check(offer(roots,'background',true));check(roots.backend:status().liveRoots==80)
 check(not offer(roots,'another-background',true),'an81st live root cannot be background')
 check(offer(roots,'background',true),'existing80th root may finish within the64part budget')
end)
test('queued foreground blocks background even without a fresh area hint and pending background counts toward64',function()
 local f=backendFixture();check(offer(f,'fg',false));check(not offer(f,'bg',true),'unstarted foreground is live pending capacity')
 assigned(f,1)
 for _=1,64 do check(offer(f,'bg',true))end
 check(f.backend:status().backgroundRecords==64 and not offer(f,'bg',true),'uncaptured queued background parts are charged')
end)
test('failed background restoration retains quota debt until exact release acknowledgement',function()
 local f=backendFixture();local rows={}
 for index=1,64 do local ok,row,record=offer(f,'bg',true);check(ok);rows[index]=record end
 assigned(f,64);f.rpcReplies={componentFields=table.pack({ok=false,reason='injected unacknowledged restore',owned=7,changed=false})}
 for _,row in ipairs(rows)do check(f.backend:retireComponent(row,'capacity pressure'))end
 for _=1,400 do f.step()end
 local s=f.backend:status();check(s.componentCleanupDebt==64 and s.backgroundRecords==64,'owned uncertain restoration stays charged')
 check(not offer(f,'next-bg',true),'foreground reservation cannot be recovered by dropping failed journals')
end)
test('replacement scanner tables preserve prefetched root and handles after ordinary current-source proof',function()
 local a,n=A.areaFixture(0,0);local root=a.addNPC(1,8);move(root,15000);a.begin();run(a,180)
 check(a.allArmed());local tracked=a.session.vision.actors[root.body.entry.key];local source=tracked.root
 local old=root.body.entry;local replacement={};for k,v in pairs(old)do replacement[k]=v end
 old.expired=true;a.session.worldExperiments.entries[1]=replacement
 a.session.worldExperiments.byAddress={[replacement.key]=replacement}
 local captures=n.backend:status().captureCalls;run(a,80)
 check(a.session.vision.actors[replacement.key]==tracked and tracked.root==source and tracked.entry==replacement)
 check(n.backend:status().captureCalls==captures and a.allArmed(),'new cache publication does not revoke an exact current actor')
end)
test('an80part promoted root retires exactly instead of demoting beyond64background parts',function()
 local a,n=A.areaFixture(0,0);local root=a.addNPC(1,80);move(root,15000);a.begin();run(a,420)
 a.session.flight.p.x=60;run(a,320);check(a.allArmed())
 a.session.flight.p.x=0;root.body.entry.suspended=true;a.tick()
 check(not a.session.vision.actors[root.body.entry.key],'quota demotion retires immediately, before ordinary1s suspension grace')
 run(a,200)
 check(n.backend:status().backgroundRecords<=64)
 for index,row in ipairs(root.rows)do
  check(n.nativeRetired['component-'..row.mesh:GetAddress()],'all80 prior journals must retire before a new bounded prefetch')
  check(not row.mesh.bRenderCustomDepth,'all80 exact foreground journals restore on rejected demotion')
 end
 check(n.backend:status().componentCleanupDebt==0)
end)
test('stopping with a pending background transaction completes ordinary exact cleanup',function()
 local a,n=A.areaFixture(0,0);a.addNPC(1,12);a.session.worldExperiments.entries[1].position.X=15000;a.begin()
 for _=1,120 do a.tick();if n.backend and n.backend:status().backgroundRecords>0 and n.backend:status().logicalPhasePending then break end end
 check(A.V.vision.stop(a.session,'prefetch stop'))
 for _=1,500 do a.tick();if a.session.vision.cleanupDone then break end end
 local s=n.backend:status();check(s.cleanupAcknowledged and not s.detachedAcknowledged and s.componentCleanupDebt==0)
end)
print('PASS all '..passed..' bounded loaded-background prefetch contracts; injected objects/native timing only')
