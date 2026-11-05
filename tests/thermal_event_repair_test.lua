-- Production Vision/Backend/Port/Lease with injected loaded objects/native9ms,30Hz.
-- Properties are scheduling observations; native still owns capture/setter proofs.
ZONEFPV_THERMAL_AREA_FIXTURE_ONLY=true
local A=dofile('tests/thermal_area_preparation_test.lua')
ZONEFPV_THERMAL_AREA_FIXTURE_ONLY=nil
local function check(v,m)assert(v,m or'check failed')end
local passed=0;local focus=os.getenv('ZONEFPV_EVENT_REPAIR_FOCUS')
local function test(name,fn)if focus and not name:find(focus,1,true)then return end;fn();passed=passed+1;print('PASS '..name)end
local function fixture(roots,parts,captureMax)
 local a,n,rs,rows=A.areaFixture(roots,parts)
 if captureMax~=nil then n.ready.componentCaptureBatchMax=captureMax end
 local originalDispatch=n.dispatch
 n.dispatch=function(op,scope,...)
  local result=table.pack(originalDispatch(op,scope,...))
  if op=='componentCaptureBatch'and n.ready.componentCaptureBatchMax==4 then
   local generation,candidates=...;local value=result[1]
   if value and value.consumed==2 then
    local limit=math.min(n.captureConsumedMax or 4,#candidates)
    for index=3,limit do n.inBatch=true;local record=n.dispatch('componentCapture',scope,generation,candidates[index]);n.inBatch=nil
     value.items[index]={index=index,ok=record~=nil,providerStatus=record and 2 or 9,fallback=false,record=record};value.consumed=index
    end
    value.deferred=value.consumed<#candidates
   end
   if n.finalCaptureResult then result[1]=n.finalCaptureResult(result[1],candidates)end
  end
  return table.unpack(result,1,result.n)
 end
 a.options.backend=function(dispatch)
  n.backend=dofile('mod/Scripts/thermal_backend.lua').new(dispatch,{cooperative=true,fieldOnly=true,nativeCandidateQueue=true,eventDrivenFields=true,clock=function()return n.clock end})
  return n.backend
 end
 a.begin();return a,n,rs,rows
end
local function advance(a,count)for _=1,count do a.tick()end end
local function ready(a,n)
 for frame=1,1400 do a.tick();local s=n.backend and n.backend:status()
  if a.allArmed()and s.pendingSettlingRefreshes==0 and not s.logicalPhasePending then return frame end
 end
 error('fixture did not finish arming')
end
local function actions(n,first)
 local c={arm=0,refresh=0,release=0,capture=0,camera=0,total=0}
 for i=first or 1,#n.events do local e=n.events[i];c.total=c.total+1
  if e.op=='componentFieldsBatch'then c[e.args[2]]=c[e.args[2]]+1
  elseif e.op=='componentFields'then c[e.args[3]]=c[e.args[3]]+1
  elseif e.op=='componentCapture'or e.op=='componentCaptureBatch'then c.capture=c.capture+1
  elseif e.op=='camera'then c.camera=c.camera+1 end
 end
 return c
end

local function partialArmFixture(failRelease,cap)
 local a,n,rs,rows=fixture(1,1,cap);local dispatch=n.dispatch;local interrupted=false;local captureSerial=0
 n.fieldAfter=function(_,name,_,restoring)
  if not restoring and not interrupted and name=='CustomDepthStencilValue'then interrupted=true;n.current=false end
 end
 n.dispatch=function(op,scope,...)
  local generation,token,action=...
  if op=='componentCapture'then
   local candidate=token
   for _,p in pairs(n.proofs)do if p.identity.object==candidate.component and n.nativeRetired[p.nativeToken]then
    captureSerial=captureSerial+1;local fresh={};for k,v in pairs(p)do fresh[k]=v end
    fresh.nativeToken=p.nativeToken..'-fresh-'..captureSerial;n.proofs[fresh.nativeToken]=fresh
    return {mesh=p.identity.object,ownership=fresh}
   end end
  end
  if failRelease and op=='componentFields'and action=='release'then
   return {ok=false,reason='fixture exact restoration still unavailable',owned=6}
  end
  local result=table.pack(dispatch(op,scope,...));n.current=true
  return table.unpack(result,1,result.n)
 end
 return a,n,rows, function()return interrupted end
end

if rawget(_G,'ZONEFPV_THERMAL_EVENT_FIXTURE_ONLY')then return {fixture=fixture,ready=ready,actions=actions,advance=advance,A=A,partialArmFixture=partialArmFixture}end

test('stable48parts stop repainting and healthy checks issue no field RPCs',function()
 local a,n=fixture(4,12);local completed=ready(a,n);advance(a,45);local first=#n.events+1
 advance(a,300);local c=actions(n,first)
 print('MODEL event48 completeFrame='..completed..' stable10sRPC='..c.total..' arm='..c.arm..' refresh='..c.refresh..' camera='..c.camera)
 check(c.capture==0 and c.arm<=2 and c.refresh==0,'healthy CPU tuples must not consume native repaint traffic every audit')
 check(a.allArmed());check(n.backend:status().rootCleanupDebt==0 and n.backend:status().componentCleanupDebt==0)
end)

test('cold200parts avoid mandatory second pulses and finish under220updates in this bounded model',function()
 local a,n=fixture(5,40);local completed=ready(a,n);local c=actions(n)
 print('MODEL event200 completeFrame='..completed..' capture='..c.capture..' arm='..c.arm..' refresh='..c.refresh..' camera='..c.camera..' totalRPC='..c.total)
 check(completed<=220,'avoid the old312update capture+arm+mandatorysettle train')
 check(c.refresh==0,'initial proven typed arm setter already marks render state dirty')
end)


local function waitFor(a,predicate,limit)
 for frame=1,limit or 90 do a.tick();if predicate()then return frame end end
end
local function changedAsset(row)
 local asset=A.V.f.object();asset.GetFullName=function()return'/Game/SK_ful_replacement.SK_ful_replacement'end
 row.mesh.GetSkinnedAsset=function()return asset end;return asset
end

test('observed depth stencil and mask drift are repaired by native arm without any refresh pulse',function()
 for _,field in ipairs({'bRenderCustomDepth','CustomDepthStencilValue','CustomDepthStencilWriteMask'})do
  local a,n,rs,rows=fixture(1,4);ready(a,n);advance(a,45)
  local row=rows[3];local wanted=row.mesh[field];local first=#n.events+1
  if field=='bRenderCustomDepth'then row.mesh[field]=false else row.mesh[field]=0 end
  local frame=waitFor(a,function()return row.mesh[field]==wanted end,45)
  check(frame,field..' must repair under the existing bounded scheduler')
  local c=actions(n,first);check(c.arm>=1 and c.refresh==0,'mismatch requires full native arm; no off/on operation')
  check(a.allArmed());A.V.untouched(row)
  print('MODEL tupleRepair '..field..' frame='..frame..' arm='..c.arm)
 end
end)

test('a changed renderer requests one capability gated dirty operation then returns to local healthy checks',function()
 local a,n,rs,rows=fixture(1,4);n.ready.componentRenderRefreshNoToggle=true;ready(a,n);advance(a,45)
 local first=#n.events+1;changedAsset(rows[2]);advance(a,150)
 local c=actions(n,first);check(c.refresh==1,'one fresh renderer transition, not perpetual pulses')
 check(a.allArmed());check(a.session.vision.nativeRendererChanges>=1)
 first=#n.events+1;advance(a,180);c=actions(n,first);check(c.refresh==0 and c.arm==0)
end)

test('renderer transition survives local queue rejection without sending old DLL off on refresh',function()
 for _,capability in ipairs({false,true})do
  local a,n,rs,rows=fixture(1,2);n.ready.componentRenderRefreshNoToggle=capability;ready(a,n);advance(a,45)
  local audit=n.backend.auditComponent;local rejected=0
  n.backend.auditComponent=function(self,record,tier,distance,renderChanged)
   if renderChanged and rejected<3 then rejected=rejected+1;return false,'phase pending'end
   return audit(self,record,tier,distance,renderChanged)
  end
  local first=#n.events+1;changedAsset(rows[2]);advance(a,180);local c=actions(n,first)
  check(rejected==3,'fixture must exercise actual deferred positive renderer observation')
  check(c.refresh==(capability and 1 or 0),'only explicit non-destructive Ready capability can authorize event refresh')
  if not capability then check(c.arm>=1,'old native keeps the ordinary guarded arm path')end
 end
end)

test('unsupported reflected tuple remains a bounded guarded native fallback',function()
 local a,n,rs,rows=fixture(1,1);ready(a,n);advance(a,45)
 local mesh=rows[1].mesh;local hiddenTag=mesh.CustomDepthStencilValue;mesh.CustomDepthStencilValue=nil
 local nativeDepth=0;setmetatable(mesh,{__index=function(_,key)if key=='CustomDepthStencilValue'then return nativeDepth>0 and hiddenTag or nil end end})
 local dispatch=n.dispatch
 n.dispatch=function(...)
  nativeDepth=nativeDepth+1;local r=table.pack(pcall(dispatch,...));nativeDepth=nativeDepth-1
  if not r[1]then error(r[2])end;return table.unpack(r,2,r.n)
 end
 local first=#n.events+1;advance(a,300);local c=actions(n,first)
 check(c.arm>=1 and c.arm<=11,'unknown reflection cannot be declared healthy or polled every200ms')
 check(c.refresh==0 and a.session.vision.nativeTupleUnknown>0)
end)

test('owner change during observed scalar reads never queues an ordinary repair',function()
 local a,n,rs,rows=fixture(1,2);ready(a,n);advance(a,45)
 local mesh=rows[2].mesh;local original=mesh.CustomDepthStencilValue;mesh.CustomDepthStencilValue=nil
 local foreign=A.V.f.object();local tripped=false
 setmetatable(mesh,{__index=function(_,key)
  if key=='CustomDepthStencilValue'then tripped=true;mesh.owner=foreign;return 0 end
 end})
 local first=#n.events+1;advance(a,20);local c=actions(n,first)
 check(tripped and c.arm==0 and c.refresh==0,'a scalar scheduling observation must close with exact current owner')
end)

test('half second camera heartbeat preserves initial stage activate and bounded drift detection',function()
 local a,n=fixture(1,1);ready(a,n);advance(a,45);local first=#n.events+1;advance(a,300)
 local c=actions(n,first);check(c.camera>=19 and c.camera<=21,'PP row heartbeat is explicit0.5s; no blind per100ms RPC')
 local staged,activated=false,false
 for _,event in ipairs(n.events)do if event.op=='camera'and event.args[2]=='stage'then staged=true end
  if event.op=='camera'and event.args[2]=='activate'then check(staged);activated=true end end
 check(staged and activated)
 n.cameraDrift=true
 local stopped=waitFor(a,function()return not n.backend:status().active end,17)
 check(stopped,'foreign PP row drift must still stop within heartbeat plus one scheduler update')
 print('MODEL cameraDrift stoppedUpdates='..stopped)
end)


test('verified capture4 capability reduces the positive sibling model without another native call per update',function()
 local a,n=fixture(5,40,4);local completed=ready(a,n);local c=actions(n)
 print('MODEL event200positiveSibling4 completeFrame='..completed..' capture='..c.capture..' arm='..c.arm..' camera='..c.camera..' totalRPC='..c.total)
 check(c.capture==50 and completed<=150,'only existing Ready max4 enables a four-offer capture lane')
 for _,event in ipairs(n.events)do if event.op=='componentCaptureBatch'then check(#event.args[2]<=4)end end
 check(c.refresh==0 and n.backend:status().componentCleanupDebt==0)
end)

test('capture max absent malformed or excessive keeps the previous two candidate bound',function()
 for _,value in ipairs({0,1,5,8,4.5,'4',false,{}})do
  local a,n=fixture(1,8,value);ready(a,n)
  for _,event in ipairs(n.events)do if event.op=='componentCaptureBatch'then check(#event.args[2]<=2,'invalid max cannot enlarge offered ownership scope')end end
 end
end)

test('four offer partial zero and malformed prefixes preserve unconsumed siblings without field adoption',function()
 for _,kind in ipairs({'partial2','deferred0','wrongFourth'})do
  local a,n=fixture(1,8,4)
  if kind=='partial2'then n.captureConsumedMax=2
  elseif kind=='deferred0'then n.captureBatchDeferred=true
  else n.finalCaptureResult=function(result,candidates)
   if result.consumed>0 then result.items[result.consumed].index=0 end;return result
  end end
  advance(a,90)
  if kind=='partial2'then check(a.allArmed()and n.backend:status().captureCalls==8)
  else
   check(actions(n).arm==0 and actions(n).refresh==0,'no prefix member may arm after a malformed/zero captured envelope')
   for _,root in ipairs(a.session.worldExperiments.entries)do check(root.actor~=nil)end
   if kind=='deferred0'then n.captureBatchDeferred=nil;check(waitFor(a,a.allArmed,120))end
  end
 end
end)

test('eight cached loaded NPCs prepare before approach while one compositor and foreground reserves remain',function()
 local a,n,rs=fixture(0,0,4)
 for i=1,8 do local root=a.addNPC(i,12);root.body.entry.position.X=22000+i*10;rs[#rs+1]=root end
 a.session.cameraForward={X=-1,Y=0,Z=0};local complete
 for frame=1,179 do a.session.flight.p.x=frame*(20/30);a.tick();if a.allArmed()and not complete then complete=frame end end
 local s=n.backend:status();local created=0
 for _,event in ipairs(n.events)do if event.op=='materialCreateAndHold'then created=created+1 end end
 check(complete and s.backgroundRoots==8 and s.backgroundRecords==96)
 check(created==1 and s.claims==1 and s.liveRecords<384 and s.liveRoots<80)
 print('MODEL beforeApproach8NPC96parts armedFrame='..complete..' foregroundArrival=180 backgroundRoots='..s.backgroundRoots..' backgroundParts='..s.backgroundRecords..' compositorCreates='..created)
end)

test('background384 shared part admission remains charged until promotion without recapturing the prepared prefix',function()
 local a,n=fixture(0,0,4);local rs={}
 for i=1,8 do rs[i]=a.addNPC(i,50);rs[i].body.entry.position.X=22000+i*10 end
 advance(a,900);local s=n.backend:status();check(s.backgroundRecords==384 and s.captureCalls==384)
 check(s.backgroundRoots<=80 and s.liveRecords==384)
 a.session.flight.p.x=121
 check(waitFor(a,a.allArmed,450),'promotion must discover the remaining16parts')
 s=n.backend:status();check(s.captureCalls==400 and s.backgroundRecords==0,'the exact384prepared native leases are promoted, not recaptured')
 check(s.componentCleanupDebt==0 and s.rootCleanupDebt==0)
end)

test('foreground uses reserved headroom and only real total pressure retires exact background journals',function()
 local a,n,roots=fixture(0,0,4)
 for i=1,8 do local root=a.addNPC(i,12);root.body.entry.position.X=22000+i*10 end
 advance(a,240);check(n.backend:status().backgroundRecords==96)
 for i=9,12 do a.addNPC(i,80)end
 local fgReady
 for frame=1,1200 do
  a.tick();local status=n.backend:status();check(status.liveRecords<=512 and status.liveRoots<=96)
  local ready=true;for i=9,12 do for _,row in ipairs(roots[i].rows)do if not row.mesh.bRenderCustomDepth then ready=false end end end
  if ready then fgReady=frame;break end
 end
 check(fgReady and n.backend:status().backgroundRecords==96,'existing healthy background fields stay owned when total416 still fits512')
 local captured=n.backend:status().captureCalls
 local newcomer=a.addNPC(13,12);newcomer.body.entry.position.X=24000
 advance(a,120);check(n.backend:status().captureCalls==captured,'NEW background admission still stops above shared384 threshold')
 for _,row in ipairs(newcomer.rows)do check(not row.mesh.bRenderCustomDepth)end
 -- Two more foreground bodies genuinely exceed512 without exact BG release.
 for i=14,15 do a.addNPC(i,80)end
 local allFG
 for frame=1,1800 do
  a.tick();local status=n.backend:status();check(status.liveRecords<=512 and status.liveRoots<=96)
  local ready=true
  for _,index in ipairs({9,10,11,12,14,15})do for _,row in ipairs(roots[index].rows)do if not row.mesh.bRenderCustomDepth then ready=false end end end
  if ready then allFG=frame;break end
 end
 check(allFG and n.backend:status().backgroundRecords<=32,'actual total pressure must make room for480foreground fields')
 check(n.backend:status().componentCleanupDebt==0)
 check(actions(n).release>0,'exact old field journals require native release ACK, not counter erasure')
 print('MODEL ownedReserve total416BG96 retained; newBGblocked; FG480ready='..allFG..' remainingBG='..n.backend:status().backgroundRecords)
end)


test('partial ARM followed by exact successful cleanup can recapture the same leaf without mode cycle',function()
 local a,n,rows,interrupted=partialArmFixture(false);local generation
 local repaired=waitFor(a,function()
  local s=n.backend and n.backend:status();if s and not generation then generation=s.generation end
  return interrupted()and rows[1].mesh.bRenderCustomDepth and s.captureCalls==2
 end,180)
 check(repaired,'mask/stencil-only failed ARM must not become permanently fenced after its exact lease closed')
 local s=n.backend:status();check(s.generation==generation and s.componentCleanupDebt==0 and s.rootCleanupDebt==0)
 check(actions(n).release>=1 and actions(n).refresh==0)
 print('MODEL partialARM exactCleanup recaptureSameGenerationFrame='..repaired..' captures='..s.captureCalls)
end)

test('unclosed partial ARM debt cannot be reset or captured as a new ordinary leaf',function()
 local a,n,rows,interrupted=partialArmFixture(true);advance(a,330)
 local s=n.backend:status();check(interrupted()and not rows[1].mesh.bRenderCustomDepth)
 check(s.captureCalls==1 and s.componentCleanupDebt>0,'unknown owned originals must remain charged until exact closure')
end)


test('clean failed capture still reaches ordinary retry and bounded discovery recovery under event policy',function()
 for _,budget in ipairs({2,3,100})do
  local a,n,rs,rows=fixture(1,1,4);local dispatch=n.dispatch;local failed=0
  n.dispatch=function(op,scope,...)
   if op=='componentCapture'and failed<budget then failed=failed+1;return nil end
   return dispatch(op,scope,...)
  end
  local armedFrame
  for frame=1,420 do a.tick();if a.allArmed()and not armedFrame then armedFrame=frame end end
  local st=n.backend:status()
  if budget==100 then check(not armedFrame and st.captureCalls==4,'ordinary3 plus ONE fresh-pass recovery remains the hard per-record bound')
  else check(armedFrame and st.captureCalls==budget+1,'event observation cannot hide skipped clean capture from its normal fresh retry lane')end
  print('MODEL eventCaptureFailure budget='..budget..' armedFrame='..tostring(armedFrame)..' captures='..st.captureCalls..' recovery='..st.discoveryRecoveryAdmissions)
 end
end)

print('PASS all '..passed..' event-driven field repair contracts; injected only')
