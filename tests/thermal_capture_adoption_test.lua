-- Actual Backend/Port/Lease with the existing native boundary fixture.
-- A captured prefix is bookkeeping, never permission to skip native ARM proof.
ZONEFPV_THERMAL_EVENT_FIXTURE_ONLY=true
local E=dofile('tests/thermal_event_repair_test.lua');ZONEFPV_THERMAL_EVENT_FIXTURE_ONLY=nil
local function check(v,m)assert(v,m or'check failed')end
local function generation(backend)
 for i=1,40 do local key,value=debug.getupvalue(backend.status,i);if key=='g'then return value end end
 error('missing fixture generation')
end
local a,n=E.fixture(0,0,4)
local backendPath=os.getenv('ZONEFPV_CAPTURE_ADOPTION_BACKEND')
if backendPath then
 local f=assert(io.open(backendPath,'rb'));local source=f:read('*a');f:close()
 a.options.backend=function(dispatch)
  n.backend=assert(load(source,'@mod/Scripts/thermal_backend.lua'))().new(dispatch,{cooperative=true,fieldOnly=true,nativeCandidateQueue=true,eventDrivenFields=true,clock=function()return n.clock end})
  return n.backend
 end
end
for _=1,100 do a.tick();local s=n.backend and n.backend:status();if s and s.active and not s.logicalPhasePending then break end end
local rows={}
for i=1,4 do rows[i]=n.record(1,'captured-outfit');check(n.backend:offerComponent(n.discovery(rows[i]),'clothing',100))end
local captured,armed,queuedAtCaptureEnd=false,false,nil
n.finalCaptureResult=function(result)
 if result and result.consumed==4 then captured=true end
 return result
end
local hook=n.hook
n.hook=function(op,...)
 if op=='componentFieldsBatch'and captured and not armed then
  armed=true
 end
 if hook then return hook(op,...)end
end
for _=1,80 do
 a.tick()
 if captured and not queuedAtCaptureEnd then
  queuedAtCaptureEnd=0
  for _,entry in ipairs(generation(n.backend).records)do
   if entry.captured and entry.lease and entry.lease.pendingFields then queuedAtCaptureEnd=queuedAtCaptureEnd+1 end
  end
 end
 if n.backend:status().assignedSlots==4 then break end
end
check(captured and armed and n.backend:status().assignedSlots==4,'the full captured outfit must finish')
check(queuedAtCaptureEnd>=3,'the first native ARM cohort must be queued within the capture update existing pure-phase allowance; observed '..tostring(queuedAtCaptureEnd))
check(a.maxActiveCalls()<=1,'native9ms still permits only one active RPC per update')
print('PASS full three-item ARM cohort queues after four-item capture without a new native call allowance')
