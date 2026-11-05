-- Actual production Vision/Backend/Port/Lease with loaded-object/native-clock
-- injection. Native RPC duration9ms and30Hz model; no game/GPU timing claim.
local originalDofile=dofile
local before=os.getenv('ZONEFPV_FOLLOWUP_VISION_SOURCE')
if before then _G.dofile=function(path)
 if path=='mod/Scripts/vision.lua'then
  local file=assert(io.open(before,'rb'));local source=file:read('*a');file:close()
  return assert(load(source,'@'..path))()
 end
 return originalDofile(path)
end end
ZONEFPV_THERMAL_AREA_FIXTURE_ONLY=true
local A=dofile('tests/thermal_area_preparation_test.lua')
ZONEFPV_THERMAL_AREA_FIXTURE_ONLY=nil
_G.dofile=originalDofile
local function check(value,message)assert(value,message or'check failed')end
local passed=0;local focus=os.getenv('ZONEFPV_FOLLOWUP_FOCUS')
local function test(name,fn)
 if focus and not name:find(focus,1,true)then return end
 fn();passed=passed+1;print('PASS '..name)
end
local function cacheRows(a,count)
 local entries=a.session.worldExperiments.entries
 for index=1,count do entries[#entries+1]={type=3,key='non-agent-'..index,position={X=0,Y=0,Z=0}}end
end
local function countArmed(root)
 local n=0;for _,row in ipairs(root.rows)do if row.mesh.bRenderCustomDepth then n=n+1 end end;return n
end
local function tick(a)
 local before=a.session.vision and a.session.vision.stats.scans or 0
 a.tick()
 check(a.session.vision.stats.scans-before<=1,'one existing NPC scan start per update is preserved')
end
local function run(a,count)for _=1,count do tick(a)end end

test('one metadata window retains its four nearby NPCs instead of losing them for a whole cache rotation',function()
 local a,n=A.areaFixture(0,0)
 for index=1,4 do a.addNPC(index,1,nil,index%2+1)end
 cacheRows(a,1024);a.session.cameraForward={X=-1,Y=0,Z=0};a.begin()
 local finished
 for frame=1,600 do tick(a);if a.allArmed()then finished=frame;break end end
 print('MODEL static4NPC1024otherRows native9ms30Hz allArmedFrame='..tostring(finished))
 check(finished and finished<=60,'nearby actors from one16-row window cannot wait5+seconds through repeated1028-row rotations')
 check(n.backend:status().captureCalls==4,'retained advisory choices must not duplicate native captures')
end)

test('moving regional census completes while a loaded human and mutant prepare before approaching100m',function()
 local a,n=A.areaFixture(0,0);local human=a.addNPC(1,6,nil,1);local mutant=a.addNPC(2,6,nil,2)
 human.body.entry.position.X=20000;mutant.body.entry.position.X=20100
 cacheRows(a,1024);a.session.cameraForward={X=-1,Y=0,Z=0};a.begin()
 local finished,censusAt,arrival
 for frame=1,150 do
  a.session.flight.p.x=frame*(20/30);tick(a)
  if not censusAt and a.session.vision.nativeArea and a.session.vision.nativeArea.censusReady then censusAt=frame end
  if not finished and a.allArmed()then finished=frame end
  if human.body.entry.position.X-a.session.flight.p.x*100<=10000 then arrival=frame;break end
 end
 print('MODEL moving20mps1026Rows censusFrame='..tostring(censusAt)..' allArmedFrame='..tostring(finished)..' foregroundArrival='..tostring(arrival))
 check(censusAt,'travel25metres must not continually restart a longer bounded regional census')
 check(finished and finished<arrival,'loaded eligible human/mutant parts must prepare before entering100m in this bounded model')
 check(n.backend:status().backgroundRecords<=64 and n.backend:status().backgroundRoots<=4)
end)

test('regional census finishes a fixed snapshot despite continuous cache appends and table replacement',function()
 for _,replace in ipairs({false,true})do
  local a,n=A.areaFixture(0,0);local root=a.addNPC(1,4);root.body.entry.position.X=15000
  cacheRows(a,256);a.begin();local ready
  for frame=1,150 do
   local old=a.session.worldExperiments.entries;local entries=old
   if replace then entries={};for i,v in ipairs(old)do entries[i]=v end;a.session.worldExperiments.entries=entries end
   entries[#entries+1]={type=3,key='new-non-agent-'..frame,position={X=0,Y=0,Z=0}}
   tick(a);if a.allArmed()then ready=frame;break end
  end
  print('MODEL cacheChurn replace='..tostring(replace)..' allArmedFrame='..tostring(ready))
  check(ready,'cache publication changes cannot reset a finite advisory census forever')
  check(n.backend:status().backgroundRecords==4)
 end
end)

test('retained candidates recheck expired moved and replaced cache rows before discovery',function()
 local a,n=A.areaFixture(0,0);local roots={}
 for i=1,4 do roots[i]=a.addNPC(i,1)end
 cacheRows(a,128);a.begin()
 for _=1,100 do tick(a);if a.session.vision.actorCount==1 then break end end
 check(a.session.vision.actorCount==1,'fixture needs one chosen row with retained siblings')
 roots[2].body.entry.expired=true;roots[3].body.entry.position.X=30000
 local old=roots[4].body.entry;local replacement={};for k,v in pairs(old)do replacement[k]=v end
 old.expired=true;a.session.worldExperiments.byAddress={[replacement.key]=replacement}
 for i,v in ipairs(a.session.worldExperiments.entries)do if v==old then a.session.worldExperiments.entries[i]=replacement end end
 run(a,160)
 check(countArmed(roots[1])==1 and countArmed(roots[2])==0 and countArmed(roots[3])==0)
 check(countArmed(roots[4])==1,'canonical replacement row remains eligible through current root proof')
 check(n.backend:status().captureCalls==2,'expired/out-of-range carried choices cannot acquire tokens')
end)

test('retained choices rerank current distance and reject a now foreign actor before capture',function()
 local a,n=A.areaFixture(0,0);local roots={}
 for i=1,4 do roots[i]=a.addNPC(i,1)end
 cacheRows(a,128);a.begin()
 for _=1,100 do tick(a);if a.session.vision.actorCount==1 then break end end
 local foreign=A.V.f.object();roots[2].body.entry.actor.GetWorld=function()return foreign end
 roots[3].body.entry.position.X=50;roots[4].body.entry.type=3
 run(a,30)
 check(countArmed(roots[1])==1 and countArmed(roots[3])==1)
 check(countArmed(roots[2])==0 and countArmed(roots[4])==0,'a retained advisory row cannot skip fresh actor world/type qualification')
 check(n.backend:status().captureCalls==2)
end)

test('four old background roots release one exact reservation for a nearer approaching actor',function()
 local a,n=A.areaFixture(0,0);local old={}
 for i=1,4 do old[i]=a.addNPC(i,8);old[i].body.entry.position.X=-20000-i*100 end
 local foreground=a.addNPC(20,1);foreground.body.entry.position.X=1000
 a.begin();run(a,350);check(n.backend:status().backgroundRoots==4 and a.allArmed())
 local target=a.addNPC(9,12);target.body.entry.position.X=15000
 local farthest=old[4];local originalHook=n.hook;local targetMesh={}
 for _,row in ipairs(target.rows)do targetMesh[row.mesh]=true end
 n.hook=function(op,generation,rows)
  originalHook(op,generation,rows)
  if op=='componentCaptureBatch'then for _,candidate in ipairs(rows)do if targetMesh[candidate.component]then
   for _,row in ipairs(farthest.rows)do check(n.nativeRetired['component-'..row.mesh:GetAddress()],'all old root journals must ACK before the new root capture')end
  end end end
 end
 local finished
 for frame=1,150 do
  a.session.flight.p.x=frame/3;tick(a)
  local s=n.backend:status();check(s.backgroundRoots<=4 and s.backgroundRecords<=64,'replacement never raises reserved quota')
  check(countArmed(foreground)==1,'foreground can never be an eviction victim')
  if countArmed(target)==12 then finished=frame;break end
 end
 print('MODEL backgroundReplacement nearer12Parts allArmedFrame='..tostring(finished)..' foregroundArrival=150')
 check(finished and finished<150,'four retained old roots cannot indefinitely fence a nearer loaded prefetch')
 for _,row in ipairs(farthest.rows)do check(n.nativeRetired['component-'..row.mesh:GetAddress()])end
 check(n.backend:status().componentCleanupDebt==0)
end)

test('background replacement has25metre hysteresis and cannot churn similar distances',function()
 local a,n=A.areaFixture(0,0)
 for i=1,4 do local root=a.addNPC(i,4);root.body.entry.position.X=15000+i*100 end
 a.begin();run(a,250);check(a.allArmed())
 local before=n.backend:status().captureCalls;local target=a.addNPC(9,4);target.body.entry.position.X=14900
 run(a,240)
 check(countArmed(target)==0,'a small distance change does not replace a valid prepared root')
 check(n.backend:status().captureCalls==before,'similar distances cannot cause repeated restore/recapture')
 check(n.backend:status().backgroundRoots==4 and n.backend:status().componentCleanupDebt==0)
end)

test('hysteresis rejection cannot keep reinjecting a blocked choice ahead of a nearer later cache window',function()
 local a,n=A.areaFixture(0,0)
 for i=1,4 do local root=a.addNPC(i,4);root.body.entry.position.X=15000+i*100 end
 local foreground=a.addNPC(20,1);foreground.body.entry.position.X=1000
 a.begin();run(a,350);check(a.allArmed())
 local rejected=a.addNPC(9,4);rejected.body.entry.position.X=14900
 cacheRows(a,32)
 local nearer=a.addNPC(10,4);nearer.body.entry.position.X=11000
 local finished
 for frame=1,400 do tick(a);if countArmed(nearer)==4 then finished=frame;break end end
 print('MODEL hysteresisRejected149m thenLater110m allArmedFrame='..tostring(finished))
 check(finished and finished<=90,'a rejected background choice cannot repeatedly renew itself and delay later cache discovery')
 check(n.backend:status().backgroundRoots<=4 and n.backend:status().backgroundRecords<=64)
end)

test('background replacement waits out pending native phases and preserves retained cleanup debt',function()
 local a,n=A.areaFixture(0,0);local old={}
 for i=1,4 do old[i]=a.addNPC(i,4);old[i].body.entry.position.X=-20000-i*100 end
 a.begin();run(a,250);check(a.allArmed())
 local target=a.addNPC(9,4);target.body.entry.position.X=14000
 local status=n.backend.status
 n.backend.status=function(self)local s=status(self);s.logicalPhasePending=true;return s end
 run(a,60)
 for _,root in ipairs(old)do check(a.session.vision.actors[root.body.entry.key],'pending native phase cannot be preempted by eviction')end
 n.backend.status=function(self)local s=status(self);s.componentCleanupDebt=1;return s end
 run(a,60)
 for _,root in ipairs(old)do check(a.session.vision.actors[root.body.entry.key],'unknown retained cleanup debt cannot be dropped to free quota')end
 n.backend.status=status
 for _=1,180 do tick(a);if countArmed(target)==4 then break end end
 check(countArmed(target)==4,'the same advisory candidate resumes once ordinary safe conditions return')
end)

print('PASS all '..passed..' followup loaded-area preload contracts; injected timing only')
