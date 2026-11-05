-- Production Vision/Backend/Port/Lease; advisory identity renewal and native
-- transport time are injected. No renderer, streaming or game timing claim.
local source=arg[1]
if source then
 local original=dofile
 function dofile(path)
  if path=='mod/Scripts/vision.lua'then
   local f=assert(io.open(source,'rb'));local s=f:read('*a');f:close()
   return assert(load(s,'@mod/Scripts/vision.lua'))()
  end
  return original(path)
 end
end
ZONEFPV_THERMAL_EVENT_FIXTURE_ONLY=true
local E=dofile('tests/thermal_event_repair_test.lua');ZONEFPV_THERMAL_EVENT_FIXTURE_ONLY=nil
local function check(v,m)assert(v,m or'check failed')end
if arg[2]=='capacity'then
 local a,n=E.fixture(8,52,4);E.ready(a,n);E.advance(a,45)
 check(n.backend:status().assignedSlots==416)
 local target=a.addNPC(9,16);target.body.entry.position.X=300
 local phases=0
 for _,object in ipairs({target.body.entry.actor,target.body.mesh})do
  local fn=object.GetClass
  object.GetClass=function(self,...)
   local g=a.session.vision;local job=g and g.workJob
   if job and job.kind=='scan'and job.stage=='capacity-items'then n.clock=n.clock+.0006;phases=phases+1 end
   return fn(self,...)
  end
 end
 local allAt
 for frame=1,100 do
  a.tick();local hot=true
  for _,row in ipairs(target.rows)do hot=hot and row.mesh.bRenderCustomDepth end
  if hot then allAt=frame;break end
 end
 print('MODEL capacityRenewal1.2ms hotUpdate='..tostring(allAt)..' renewalCalls='..phases)
 check(phases>0 and allAt,'the first preflight cell must advance despite its exact root renewal consuming the slice')
 check(n.backend:status().liveRecords<=512 and a.maxActiveCalls()<=1)
 print('PASS costly root renewal cannot strand the first native capacity preflight cell')
 return
end
local a,n,roots,rows=E.fixture(8,12,4)
a.session.worldExperiments.byAddress={}
for i,root in ipairs(roots)do
 root.body.entry.position.X=22000+i
 a.session.worldExperiments.byAddress[root.body.entry.key]=root.body.entry
 -- RootReady renews the exact actor and root-component identities. Their
 -- two class calls consume1.2ms, independently of fresh leaf inspection.
 for _,object in ipairs({root.body.entry.actor,root.body.mesh})do
  local fn=object.GetClass
  object.GetClass=function(self,...)
   local g=a.session.vision;local job=g and g.workJob
   if job and job.kind=='scan'and job.stage=='body-items'then n.clock=n.clock+.0006 end
   return fn(self,...)
  end
 end
end
a.session.cameraForward={X=-1,Y=0,Z=0}
local allAt,renewedSlices= nil,0
for frame=1,360 do
 a.session.flight.p.x=frame/30*10
 a.tick()
 local g=a.session.vision
 check((g.workSteps or 0)<=16 and(g.arrayQueries or 0)<=1,'existing local-step and array-query limits remain')
 for _,queue in ipairs({g.primaryWork,g.backgroundWork})do for _,job in ipairs(queue)do
  if job.stage=='body-items'and job.bodyIndex==1 then renewedSlices=renewedSlices+1 end
 end end
 if a.allArmed()then allAt=frame;break end
end
print('MODEL atApproach armed='..n.backend:status().assignedSlots..'/96 offered='..n.backend:status().records..' stalledKnownPrefixSlices='..renewedSlices)
check(allAt and allAt<360,'all96 already-loaded regional parts must prepare before100m approach despite a costly root renewal; stalled slices='..renewedSlices)
check(n.backend:status().captureFailures==0 and a.maxActiveCalls()<=1,'root renewal cannot bypass native capture or the9ms one-RPC lane')
for _,row in ipairs(rows)do E.A.V.untouched(row)end
print('MODEL rootRenewal1.2ms region8NPC96parts allHot='..allAt..' arrival100m=360 maxActiveRPC='..a.maxActiveCalls())
print('PASS an entered discovery phase completes its first ordinary cell after slow identity renewal without a larger work allowance')
