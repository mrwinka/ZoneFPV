-- Real Lua modules, injected native proof/fields. No game or GPU claim.
-- Optional exact-before replay keeps the original module source path for imports.
if os.getenv('ZONEFPV_DISCOVERY_RECOVERY_BEFORE')=='1'then
 local original=dofile
 dofile=function(path)
  local normalized=path:gsub('\\','/')
  local snapshot=normalized:match('mod/Scripts/vision.lua$')and'build/rc3-thermal-followup/coverage-scheduling-v2-base/mod/Scripts/vision.lua'
   or normalized:match('mod/Scripts/thermal_backend.lua$')and'build/rc3-thermal-followup/coverage-before/mod/Scripts/thermal_backend.lua'
  if not snapshot then return original(path)end
  local f=assert(io.open(snapshot,'rb'));local bytes=f:read('*a');f:close()
  return assert(load(bytes,'@'..path))()
 end
end
ZONEFPV_THERMAL_AREA_FIXTURE_ONLY=true
local A=dofile('tests/thermal_area_preparation_test.lua')
ZONEFPV_THERMAL_AREA_FIXTURE_ONLY=nil
local function check(v,m)assert(v,m or'check failed')end
local passed=0;local focus=os.getenv('ZONEFPV_DISCOVERY_RECOVERY_FOCUS')
local function test(name,fn)if focus and not name:find(focus,1,true)then return end;fn();passed=passed+1;print('PASS '..name)end
local function fixture(parts)
 local a,n=A.areaFixture(0,0);local root=a.addNPC(1,parts or 1);local row=root.rows[#root.rows]
 local denied=true;local dispatch=n.dispatch
 n.dispatch=function(op,scope,...)
  local generation,candidate=...
  if op=='componentCapture'and candidate.component==row.mesh and denied then return nil end
  return dispatch(op,scope,...)
 end
 a.begin()
 for _=1,240 do a.tick();if n.backend and n.backend:status().exhaustedCaptures>=1 then break end end
 check(n.backend:status().exhaustedCaptures==1,'fixture must exhaust the unchanged ordinary3capture attempts')
 return a,n,root,row,function(value)denied=value end
end
local function run(a,count)for _=1,count do a.tick()end end
local function armed(row)return row.mesh.bRenderCustomDepth==true end

test('a new positive full hierarchy pass can recover one clean exhausted capture without changing mode',function()
 local a,n,root,row,deny=fixture();local before=n.backend:status().captureCalls;check(before==3 and not armed(row))
 deny(false);local recovered
 for frame=1,330 do a.tick();if armed(row)then recovered=frame;break end end
 print('MODEL exhaustedClean3 thenStable freshPass recoveryFrame='..tostring(recovered)..' captures='..n.backend:status().captureCalls)
 check(recovered,'a fully positive new discovery pass must offer bounded clean recovery instead of permanent skipped black state')
 check(n.backend:status().captureCalls==4,'only one fresh-event recovery capture is added, never another3attempt loop')
 check(n.backend:status().componentCleanupDebt==0 and n.backend:status().rootCleanupDebt==0)
end)

test('endless capture failure remains bounded after the single qualified discovery recovery',function()
 local a,n,root,row=fixture();run(a,900)
 check(not armed(row)and n.backend:status().captureCalls==4,'ordinary3 plus one event-qualified attempt bounds this exact discovery record in this generation')
 check(n.backend:status().exhaustedCaptures==1)
end)

test('hierarchy completion alone cannot recover a leaf omitted by the new scan',function()
 local a,n,root,row,deny=fixture(2);deny(false)
 root.components[2]=nil;run(a,600)
 check(not armed(row),'the positive primary body cannot stand in for an omitted exhausted child')
 check(n.backend:status().discoveryRecoveryAdmissions==0)
end)

test('changed leaf identity and wrong current owner cannot mint recovery observations',function()
 for _,kind in ipairs({'identity','owner'})do
  local a,n,root,row,deny=fixture(2);deny(false)
  -- Isolate the recovery path from the ordinary foreign-owner retirement/new-record lane.
  a.session.vision.meshes[row.mesh:GetAddress()].nextAudit=math.huge
  if kind=='identity'then local old=row.mesh.GetFName;row.mesh.GetFName=function(self)return tostring(old(self))..'-new-incarnation'end
  else local foreign=A.V.f.object();row.mesh.GetOwner=function()return foreign end end
  run(a,330)
  check(n.backend:status().discoveryRecoveryAdmissions==0,kind..' change cannot reuse an exhausted discovery record')
 end
end)


local function upvalue(fn,want)
 for index=1,80 do local name,value=debug.getupvalue(fn,index);if not name then break end;if name==want then return value end end
 error('missing private fixture upvalue '..want)
end
local function backendOnlyReady()
 local a,n,root,row,deny=fixture();local b=n.backend
 local record=a.session.vision.meshes[row.mesh:GetAddress()]
 local now=a.frames/30
 local function step(count)
  for _=1,count or 1 do now=now+1/30;check(b:step(n.scope,now))end
 end
 -- Existing native phases still finish normally; no scan event runs here.
 step(170);check(b:wantsDiscoveryRecovery(record),'cooled clean exhausted fixture')
 return a,n,root,row,record,step,upvalue(b.status,'g'),deny
end
local function fresh(record)
 local p=record.ownership;local function id(v)local o={};for k,x in pairs(v)do o[k]=x end;return o end
 return {root=p.root,identity=id(p.identity),owner=id(p.owner),path={}}
end

test('subsecond cooldown rejects point24 allows point25 but still requires a positive new event',function()
 local a,n,root,row=fixture();local b=n.backend;local record=a.session.vision.meshes[row.mesh:GetAddress()]
 local g=upvalue(b.status,'g');local entry=g.byAddress[record.ownership.identity.address][0]
 local failedAt=entry.captureFailedAt
 check(b:step(n.scope,failedAt+.24));check(not b:wantsDiscoveryRecovery(record),'point24 after last actual failed capture is too early')
 local event=b:beginDiscoveryRecovery(record.ownership.root);check(event)
 check(not b:observeDiscoveryRecovery(event,record,fresh(record)))
 check(b:completeDiscoveryRecovery(event,record.ownership.root))
 for _=1,10 do b:auditComponent(record,'clothing',1)end
 check(b:status().captureCalls==3 and b:status().discoveryRecoveryAdmissions==0)
 check(b:step(n.scope,failedAt+.25));check(b:wantsDiscoveryRecovery(record),'point25 is sufficient to observe a later full pass')
 check(b:status().captureCalls==3 and b:status().discoveryRecoveryAdmissions==0,'elapsed cooldown alone must not capture/reoffer')
end)

test('event completion without an exact observed exhausted leaf cannot offer recovery',function()
 local a,n,root,row,record,step=backendOnlyReady();local b=n.backend;local before=b:status().captureCalls
 check(not b:observeDiscoveryRecovery({},record,fresh(record)),'unregistered events cannot observe')
 check(not b:completeDiscoveryRecovery({},record.ownership.root),'unregistered events cannot complete')
 local event=b:beginDiscoveryRecovery(record.ownership.root);check(event)
 check(b:completeDiscoveryRecovery(event,record.ownership.root));step(30)
 check(b:status().captureCalls==before and b:status().discoveryRecoveryAdmissions==0)
 check(not b:completeDiscoveryRecovery(event,record.ownership.root),'event completion is single use')
end)

test('fresh identity owner root and mesh observations must match the saved discovery exactly',function()
 for _,kind in ipairs({'identity','owner','root','mesh'})do
  local a,n,root,row,record,step=backendOnlyReady();local b=n.backend;local event=b:beginDiscoveryRecovery(record.ownership.root);check(event)
  local p=fresh(record);local candidate=record
  if kind=='identity'then p.identity.name=p.identity.name..'-reused'
  elseif kind=='owner'then p.owner.name=p.owner.name..'-foreign'
  elseif kind=='root'then p.root={}
  else candidate={mesh={},ownership=record.ownership}end
  check(not b:observeDiscoveryRecovery(event,candidate,p),kind..' must not qualify')
  check(b:completeDiscoveryRecovery(event,record.ownership.root));step(15)
  check(b:status().captureCalls==3 and b:status().discoveryRecoveryAdmissions==0)
 end
end)

test('captured grouped leased owned retiring queued and changed entries cannot qualify',function()
 local cases={captured=true,group={},lease={},nativeState={},retiring=true,closed=true,
  auditQueued=true,captureRetryQueued=true,batchAssign={},renderRefreshQueued=true,discoveryRecoveryQueued=true}
 for key,value in pairs(cases)do
  local a,n,root,row,record,step,g=backendOnlyReady();local b=n.backend;local entry=g.byAddress[record.ownership.identity.address][0]
  entry[key]=value;check(not b:wantsDiscoveryRecovery(record),key..' must block clean recovery')
  local event=b:beginDiscoveryRecovery(record.ownership.root);check(event)
  check(not b:observeDiscoveryRecovery(event,record,fresh(record)),key..' must block observation')
  check(b:completeDiscoveryRecovery(event,record.ownership.root));check(b:status().discoveryRecoveryAdmissions==0)
  entry[key]=nil -- fixture owns only this inert local mutation; no native call/step while malformed
 end
 local a,n,root,row,record,step,g=backendOnlyReady();local b=n.backend;local entry=g.byAddress[record.ownership.identity.address][0]
 local old=record.ownership.identity.name;record.ownership.identity.name=old..'-changed'
 check(not b:wantsDiscoveryRecovery(record),'changed discovery cannot reuse saved cell');record.ownership.identity.name=old
 local state=entry.sourceState;state.retired=true;check(not b:wantsDiscoveryRecovery(record),'retired source root cannot qualify');state.retired=nil
end)

test('wrong root changed control stop and epoch loss consume no recovery authority',function()
 for _,kind in ipairs({'root','control','stop','epoch'})do
  local a,n,root,row,record,step,g=backendOnlyReady();local b=n.backend;local event=b:beginDiscoveryRecovery(record.ownership.root)
  check(b:observeDiscoveryRecovery(event,record,fresh(record)))
  local completionRoot=record.ownership.root
  if kind=='root'then completionRoot={}
  elseif kind=='control'then g.control=g.control+1
  elseif kind=='stop'then b:stop('fixture cancellation')
  else b:step({epoch='replacement',targetProfile=n.scope.targetProfile},a.frames/30+6)end
  check(not b:completeDiscoveryRecovery(event,completionRoot),kind..' must revoke event')
  check(not b:completeDiscoveryRecovery(event,record.ownership.root),'a rejected completed event cannot replay')
  check(b:status().discoveryRecoveryAdmissions==0)
 end
end)

test('late lease or cleanup debt cannot be erased after a positive observation',function()
 for _,kind in ipairs({'lease','pool debt','group cleanup','component cleanup','root retired'})do
  local a,n,root,row,record,step,g,deny=backendOnlyReady();local b=n.backend
  local entry=g.byAddress[record.ownership.identity.address][0];local event=b:beginDiscoveryRecovery(record.ownership.root)
  check(b:observeDiscoveryRecovery(event,record,fresh(record)));check(b:completeDiscoveryRecovery(event,record.ownership.root))
  local pool=upvalue(b.status,'pool');local stats=pool.stats
  if kind=='lease'then entry.lease={compoundIntent=true};entry.captured=true
  elseif kind=='pool debt'then pool.stats=function(self)local s=stats(self);s.debt=1;return s end
  elseif kind=='group cleanup'then g.groups[#g.groups+1]={cleanup=true,state='debt',records={},leases={}}
  elseif kind=='component cleanup'then g.componentCleanup[g.componentCleanupHead]={entry=entry,fixture=true}
  else entry.sourceState.retired=true end
  -- Exercise the actual private recovery preamble alone. Ordinary cleanup
  -- is not pumped against these intentionally malformed fixture-only guards.
  local resume=upvalue(b.step,'recoverDiscovery');resume()
  check(b:status().discoveryRecoveryAdmissions==0,kind..' cannot be replaced')
  check(g.byAddress[record.ownership.identity.address][0]==entry,'the exact old journal remains')
  if kind=='lease'then check(entry.lease.compoundIntent and entry.captured)end
  pool.stats=stats
 end
end)

test('event slots and completion queue are bounded and the admitted recovery cannot replay',function()
 local a,n,root,row,record,step,g,deny=backendOnlyReady();local b=n.backend;local events={}
 for index=1,16 do events[index]=b:beginDiscoveryRecovery(record.ownership.root);check(events[index])end
 check(not b:beginDiscoveryRecovery(record.ownership.root),'existing16 work-step bound also bounds outstanding events')
 for _,event in ipairs(events)do b:cancelDiscoveryRecovery(event)end
 check(g.discoveryEventCount==0)
 local event=b:beginDiscoveryRecovery(record.ownership.root);check(b:observeDiscoveryRecovery(event,record,fresh(record)))
 check(not b:observeDiscoveryRecovery(event,record,fresh(record)),'one leaf per scan event')
 check(b:completeDiscoveryRecovery(event,record.ownership.root));check(g.discoveryRecoveryCount==1)
 deny(false);step(60)
 check(b:status().captureCalls==4 and b:status().discoveryRecoveryAdmissions==1)
 check(not b:wantsDiscoveryRecovery(record),'recovered record cannot consume another event')
 check(not b:completeDiscoveryRecovery(event,record.ownership.root),'old event cannot add capture work')
 check(g.discoveryRecoveryCount==0)
end)


test('a missing physical renderer cannot qualify an existing exhausted component',function()
 local a,n,root,row,deny=fixture(2);deny(false)
 local record=a.session.vision.meshes[row.mesh:GetAddress()];record.nextAudit=math.huge
 row.mesh.GetSkinnedAsset=function()return nil end
 run(a,360)
 check(not armed(row)and n.backend:status().discoveryRecoveryAdmissions==0)
end)

test('a root or world changed after positive leaf observation cancels full-pass recovery',function()
 for _,kind in ipairs({'root','world'})do
  local a,n,root,row,deny=fixture(2);deny(false);local b=n.backend;local observed=false
  local observe=b.observeDiscoveryRecovery
  b.observeDiscoveryRecovery=function(self,...)
   local accepted=observe(self,...)
   if accepted then
    observed=true
    if kind=='root'then root.body.entry.actor.RootComponent=A.V.f.object()
    else local foreign=A.V.f.object();root.body.entry.actor.GetWorld=function()return foreign end end
   end
   return accepted
  end
  run(a,360)
  check(observed,'fixture must change '..kind..' only after exact positive leaf inspection')
  check(b:status().discoveryRecoveryAdmissions==0,kind..' loss cannot complete the hierarchy event')
  check(not armed(row))
 end
end)

print('PASS all '..passed..' fresh-discovery clean-capture recovery contracts; injected native only')
