-- Actual production Vision/Backend/Port/Lease, injected native9ms and30Hz.
-- This tests compatible ARM scheduling, not GPU completion or live game FPS.
ZONEFPV_THERMAL_EVENT_FIXTURE_ONLY=true
local E=dofile('tests/thermal_event_repair_test.lua')
ZONEFPV_THERMAL_EVENT_FIXTURE_ONLY=nil
local passed,failed=0,0
local focus=os.getenv('ZONEFPV_ARM_COHORT_FOCUS')
local function check(v,m)assert(v,m or'check failed')end
local function module()
 local path=os.getenv('ZONEFPV_ARM_COHORT_BACKEND')
 if not path then return dofile('mod/Scripts/thermal_backend.lua')end
 local h=assert(io.open(path,'rb'));local s=h:read('*a');h:close()
 return assert(load(s,'@mod/Scripts/thermal_backend.lua'))()
end
local function test(name,fn)
 if focus and not name:find(focus,1,true)then return end
 local ok,why=pcall(fn)
 if ok then passed=passed+1;print('PASS '..name)else failed=failed+1;print('FAIL '..name..': '..tostring(why))end
end
local function production(a,n)
 a.options.backend=function(dispatch)
  n.backend=module().new(dispatch,{cooperative=true,fieldOnly=true,nativeCandidateQueue=true,eventDrivenFields=true,clock=function()return n.clock end})
  return n.backend
 end
end
local function scenario(npc,parts,cap,mixed)
 local a,n,roots,rows=E.fixture(npc,parts,cap);production(a,n)
 for _,root in ipairs(roots)do for index,row in ipairs(root.rows)do
  local name=mixed and(index==2 or index==3 or index==4)and'/Game/SK_fac_30_07.SK_fac_30_07'or'/Game/SK_ful_war_01.SK_ful_war_01'
  local asset=row.mesh:GetSkinnedAsset();asset.GetFullName=function()return name end
 end end
 local firstAt,armedAt={},{};local done
 for frame=1,1800 do
  a.tick()
  for index,root in ipairs(roots)do
   local all,any=true,false
   for _,row in ipairs(root.rows)do local hot=row.mesh.bRenderCustomDepth;all=all and hot;any=any or hot end
   if any and not firstAt[index]then firstAt[index]=frame end
   if all and not armedAt[index]then armedAt[index]=frame end
  end
  if a.allArmed()then done=frame;break end
 end
 check(done,'all mixed parts must become hot')
 local c=E.actions(n);local hist={};local current,items,arm=0,0,0
 for _,e in ipairs(n.events)do
  if e.op=='componentFieldsBatch'and e.args[2]=='arm'then
   local size=math.min(3,#e.args[4]);hist[size]=(hist[size]or 0)+1;items=items+size;arm=arm+1
  elseif e.op=='componentCurrent'then current=current+1 end
 end
 local sum=0;for _,value in ipairs(armedAt)do sum=sum+value end
 local s=n.backend:status();check(s.componentCleanupDebt==0 and s.rootCleanupDebt==0,'clean scene must not create debt')
 for _,row in ipairs(rows)do E.A.V.untouched(row)end
 local result={all=done,firstActor=armedAt[1],firstHot=firstAt[1],meanActor=sum/npc,captureRPC=c.capture,currentRPC=current,armRPC=arm,armItems=items,
  one=hist[1]or 0,two=hist[2]or 0,three=hist[3]or 0,camera=c.camera,totalRPC=c.total,maxActiveRPC=a.maxActiveCalls(),actorFrames=armedAt}
 print('MODEL '..(mixed and'mixed'or'clothing')..' npc='..npc..' parts='..parts..' cap='..cap..' all='..done..' firstActor='..armedAt[1]..' firstHot='..firstAt[1]..' meanActor='..string.format('%.3f',sum/npc)..' captureRPC='..c.capture..' currentRPC='..current..' armRPC='..arm..' armItems='..items..' one='..result.one..' two='..result.two..' three='..result.three..' camera='..c.camera..' totalRPC='..c.total..' maxActiveRPC='..a.maxActiveCalls())
 print('ACTORS cap='..cap..' mixed='..tostring(mixed)..' frames='..table.concat(armedAt,','))
 return result
end
local function raw()
 local f=E.A.B.fixture(true,true);f.ready.componentFieldsBatch=true;f.ready.componentRenderRefresh=true;f.ready.componentRenderRefreshNoToggle=true
 f.backend=module().new(f.dispatch,{cooperative=true,fieldOnly=true,eventDrivenFields=true,clock=function()return f.clock end})
 f.hook=function()f.clock=f.clock+.009 end
 f.active();return f
end
local function step(f,count)
 for _=1,count or 1 do
  f.frame=(f.frame or 0)+1;local before=#f.events;local active=f.backend:status().active;f.step(f.frame/30)
  check(#f.events-before<=(active and 1 or 2),'9ms active native call must stop before a second RPC; restoring retains its existing two call cap')
 end
end
local function assigned(f,count,limit)
 for _=1,limit or 500 do if f.backend:status().assignedSlots==count and not f.backend:status().logicalPhasePending then return end;step(f)end
 error('assignment did not complete')
end
local function generation(f)
 for index=1,30 do local key,value=debug.getupvalue(f.backend.status,index);if key=='g'then return value end end
 error('missing fixture generation')
end
local function offer(f,tiers)
 local rows={}
 for index,tier in ipairs(tiers)do local row=f.record(1,'mixed-root');rows[index]=row;check(f.backend:offerComponent(f.discovery(row),tier,index))end
 return rows
end
if rawget(_G,'ZONEFPV_ARM_COHORT_FIXTURE_ONLY')then return {scenario=scenario,raw=raw,step=step,assigned=assigned,offer=offer}end

test('mixed35cap2 reduces actual field calls without delaying the first complete NPC',function()
 local r=scenario(35,8,2,true)
 check(r.armRPC<=104,'old mixed tier train used120 field RPCs')
 check(r.all<=275 and r.firstActor<=21 and r.firstHot<=14,'whole-actor and earliest visibility must improve together')
 check(r.armItems==280 and r.captureRPC==140 and r.currentRPC==0)
end)
test('mixed35cap4 uses compatible captured cohorts and retains its first actor bound',function()
 local r=scenario(35,8,4,true)
 check(r.armRPC<=102 and r.all<=212,'old cap4 mixed train used120 field RPCs/222updates')
 check(r.firstActor<=19 and r.firstHot<=13 and r.armItems==280 and r.captureRPC==70)
end)
test('homogeneous production scene keeps its94RPC and264update bounds',function()
 local r=scenario(35,8,2,false);check(r.armRPC==94 and r.all<=264 and r.firstActor<=19 and r.firstHot<=14)
end)
test('oldest sparse outfit deadline is not extended by full compatible clothing cohorts',function()
 local f=raw();check(f.backend:setAreaPreparing(true));local tiers={'gear'};for _=1,48 do tiers[#tiers+1]='clothing'end
 local rows=offer(f,tiers);local queued,hot
 for frame=1,300 do
  step(f)
  for _,entry in ipairs(generation(f).records)do if entry.discovery.mesh==rows[1].mesh and entry.batchAssign and not queued then queued=f.frame end end
  if rows[1].mesh.bRenderCustomDepth and not hot then hot=f.frame end
  if f.backend:status().assignedSlots==#rows then break end
 end
 check(queued and hot and hot-queued<=6,'150ms sparse deadline plus one occupied pump is bounded')
 check(f.backend:status().assignedSlots==#rows,'full peers must also progress')
 print('MODEL sparse queued='..queued..' hot='..hot..' waitUpdates='..(hot-queued))
end)
test('zero prefix and one item prefix retain every mixed lease until a real result',function()
 local f=raw();local rows=offer(f,{'skin','clothing','skin','clothing','skin','clothing'})
 f.batchDeferred=true;step(f,30);check(f.backend:status().assignedSlots==0)
 for _,entry in ipairs(generation(f).records)do if entry.lease then check(not entry.lease.compoundOwned,'zero prefix cannot mint ownership')end end
 f.batchDeferred=false;f.batchPrefix=1;assigned(f,#rows)
 for index,row in ipairs(rows)do check(row.mesh.CustomDepthStencilValue==(index%2==1 and 241 or 242))end
 check(f.backend:stop('mixed prefix done'));for _=1,150 do if f.backend:status().state=='idle'then break end;step(f)end
 check(f.backend:status().cleanupAcknowledged)
 for _,row in ipairs(rows)do check(not row.mesh.bRenderCustomDepth and row.mesh.CustomDepthStencilValue==18)end
end)
test('deep path fallback stays on its exact guarded single lane beside compatible peers',function()
 local f=raw();local rows=offer(f,{'skin','clothing','skin','clothing','skin','clothing'})
 f.batchFallback={[rows[1].ownership.nativeToken]=true};assigned(f,#rows)
 check(f.count('componentFields')==1,'one fallback remains one ordinary exact setter transaction')
 check(rows[1].mesh.CustomDepthStencilValue==241 and f.backend:status().componentCleanupDebt==0)
end)
test('queued event refreshes never share an ARM cohort even with the same manager and tier',function()
 local f=raw();local rows=offer(f,{'clothing','clothing','clothing','clothing','clothing','clothing'});assigned(f,#rows)
 local first=#f.events+1;local refreshHandles,armHandles={},{}
 for index,row in ipairs(rows)do
  local refresh=index%2==0
  if refresh then refreshHandles[row.ownership.nativeToken]=true else row.mesh.bRenderCustomDepth=false;armHandles[row.ownership.nativeToken]=true end
  check(f.backend:auditComponent(f.discovery(row),'clothing',index,refresh))
 end
 assigned(f,#rows);local refreshed,rearmed=0,0
 for index=first,#f.events do local e=f.events[index]
  if e.op=='componentFieldsBatch'then
   local action=e.args[2];check(action=='arm'or action=='refresh')
   for _,handle in ipairs(e.args[4])do
    check((action=='refresh'and refreshHandles[handle])or(action=='arm'and armHandles[handle]),'same tier cannot mix different pending actions')
   end
   if action=='refresh'then refreshed=refreshed+1 else rearmed=rearmed+1 end
  end
 end
 check(refreshed>0 and rearmed>0)
 for _,row in ipairs(rows)do check(row.mesh.bRenderCustomDepth and row.mesh.CustomDepthStencilValue==242)end
end)
test('cancellation inside a compatible batch retains cleanup of the entered exact leases',function()
 local f=raw();local rows=offer(f,{'skin','clothing','skin','clothing','skin','clothing'})
 local stopped=false
 f.fieldAfter=function(_,_,_,restoring)if not restoring and not stopped then stopped=true;check(f.backend:stop('cancel mixed writer'))end end
 for _=1,90 do step(f);if stopped then break end end;check(stopped)
 f.fieldAfter=nil
 for _=1,150 do if f.backend:status().state=='idle'then break end;step(f)end
 check(f.backend:status().cleanupAcknowledged)
 for _,row in ipairs(rows)do check(not row.mesh.bRenderCustomDepth and row.mesh.CustomDepthStencilValue==18)end
end)
print('THERMAL ARM COHORT TESTS '..passed..' PASS '..failed..' FAIL')
assert(failed==0,'compatible cohort regression')
