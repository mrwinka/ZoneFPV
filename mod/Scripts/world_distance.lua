-- Game-specific geometry grid overrides, discovered in the installed executable.
local M={STREAMING_RESERVE_MB=1536,STREAMING_RAM_RESERVE_MB=256,
 STREAMING_ADMISSION_MB=2304,STREAMING_RAM_ADMISSION_MB=768,INCREASE_SECONDS=1,SETTLE_SECONDS=10,STREAMING_SLOT_RESERVE=65536,
 STAGE_SETTLE_SECONDS=1,FAST_STAGE_SETTLE_SECONDS=.25,OBJECT_STAGE_SETTLE_SECONDS=2,FAR_WARM_SLOT_RESERVE=131072,
 FOREST_DETAIL_SLOT_RESERVE=262144,SETTLED_DETAIL_SLOT_RESERVE=147456,BATCH_SECONDS=.004,clock=os.clock}
local scales={1,1.25,1.5,2,3,5,10}
-- Essential ground/foliage and optional detail use separate admitted stages.
local names={'Terrain','Architecture','Props','TreesEnv','BakedFoliageGrid','HLOD_Terrain','HLOD_Architecture','HLOD_Architecture_HQ','HLOD_Props','HLOD_TreesEnv'}
-- These registered overrides feed the same runtime range query as Terrain.
-- Admit the pair only with both current-world grids and supported readbacks.
local primaryGrids={'MainGrid','HLOD_MainGrid'}
-- Cooked Terrain owns Landscape components. Preserve the release-style
-- native normal-tree handoff and prioritize ground plus distant billboards.
local legacyCoverageGrids={'Terrain','HLOD_Terrain','TreesEnv','BakedFoliageGrid','HLOD_TreesEnv'}
local coverageGrids={'BakedFoliageGrid'}
local supportGrids={'Terrain','HLOD_Terrain','TreesEnv','HLOD_TreesEnv'}
local supportCaps={Terrain=5,HLOD_Terrain=4,TreesEnv=5,HLOD_TreesEnv=4}
local farGrids={BakedFoliageGrid=true}
local treeCVar='fg.CullDistanceScale.Trees'
local distantTreeCVar='fg.CullDistanceScale.DistantTrees'
local function gridCount(g)return(g and g.names and #g.names or #names)+(g and g.treeAreaCounted and 1 or 0)end
local function coverageComplete(g,stage)
 local a=g and g.treeArea
 return a and a.mode=='essential-coverage'and a.complete and a.stage==stage
  and a.generation==(g.coverageGeneration or 0)
end
local function rowStage(g,suffix,worldStage,farStage)
 if farGrids[suffix]then return farStage end
 if supportCaps[suffix]then
  local target=math.min(g.supportSelection or 0,supportCaps[suffix])
  if target==4 and g.supportTreeBridge and g.supportTreeBridge.rows[suffix]then return 5 end
  return target
 end
 return worldStage
end
local function sourcesComplete(g,farStage)
 if g.coverageProtocol==2 then return g.sourcesCoherent==true end
 local forest=farStage==0 and not g.treeArea and not g.treeAreaPending or coverageComplete(g,farStage)
 local support=g.support
 local ground=not support or(g.supportSelection or 0)==0 and not support.treeArea and not support.treeAreaPending
  or coverageComplete(support,g.supportSelection or 0)
 return forest and ground
end
function M.load(root)
 local f=io.open(root..'world-distance.txt','r');if not f then return 0 end
 local t=f:read(16);f:close();return tonumber((t or ''):match('^([0-6])%s*$')) or 0
end
function M.save(root,v)
 if not scales[v+1] then return false end
 local f=io.open(root..'world-distance.txt','w');if not f then return false end
 local ok=f:write(v..'\n');return f:close() and ok and true or false
end
local function set(system,pc,name,value)
 system:ExecuteConsoleCommand(pc,name..' '..string.format('%.9g',value),pc)
 local actual=system:GetConsoleVariableFloatValue(name)
 assert(type(actual)=='number' and math.abs(actual-value)<=math.max(.001,math.abs(value)*.0001),'readback mismatch: '..tostring(actual))
end
local function close(a,b)
 return type(a)=='number' and type(b)=='number' and a==a and b==b and math.abs(a-b)<=math.max(.001,math.abs(b)*.0001)
end
local function currentCall(current,object,key,...)
 assert(current(),'tree distance owner retired');local fn=object[key]
 assert(current(),'tree distance owner retired');local value=fn(object,...)
 assert(current(),'tree distance owner retired');return value
end
local function gridRanges(s,log,current,diagnostic,system)
 local ranges={}
 local function guard()assert(not current or current(),'world distance owner retired')end
 local function property(object,key)
  guard();local value=object[key];guard();return value
 end
 local function invoke(object,key,...)
  local fn=property(object,key);guard();local value=fn(object,...);guard();return value
 end
 local ok,err=pcall(function()
  guard();local hashes=FindAllOf('WorldPartitionRuntimeSpatialHash')or{};guard()
  for index,hash in ipairs(hashes)do
   if index>16 then break end
   if invoke(hash,'IsValid')then
    local world=invoke(hash,'GetWorld')
    if world and invoke(world,'IsValid')then
     local found=invoke(world,'GetAddress')
     local expected=invoke(s.world,'GetAddress')
     if found==expected then
      if diagnostic and not diagnostic.zLogged then
       local zok,z=pcall(property,hash,'bEnableZCulling')
       guard();local fok,force=pcall(invoke,system,'GetConsoleVariableFloatValue','wp.Runtime.ForceRuntimeSpatialHashZCulling');guard()
       local zText=zok and type(z)=='boolean'and tostring(z)or'unavailable'
       log('Essential WP Z-culling readbacks: force='..tostring(fok and force or 'unavailable')
        ..'; hash='..zText..'; diagnostic only; no override written')
       diagnostic.zLogged=true
      end
      local grids=property(hash,'StreamingGrids')
      local count=invoke(grids,'GetArrayNum')
      assert(type(count)=='number'and count%1==0 and count>=0 and count<=64,'invalid streaming-grid array')
      for i=1,count do
       local grid=property(grids,i)
       if type(grid)=='userdata'then
        local kind=invoke(grid,'type')
        if kind=='RemoteUnrealParam'or kind=='LocalUnrealParam'then grid=invoke(grid,'get')end
       end
       local gridName=property(grid,'GridName')
       local name=invoke(gridName,'ToString')
       local range=property(grid,'LoadingRange')
       if type(range)=='number'and range>0 then
        ranges[name:lower()]=range
        log('World grid baseline: '..name..'='..range)
       end
      end
     end
    end
   end
  end
 end)
 if not ok then log('World grid baselines unavailable: '..tostring(err))end
 return ranges
end
local function finite(v)return type(v)=='number'and v==v and v>-math.huge and v<math.huge end
local function exitRequested(s)return s.exitRequestClock~=nil end
local function qualifiedReusable(s)
 local n=s and s.reusable
 if s and s.known==true and s.reusableKnown==true and s.capacityState==1 and finite(s.used)
  and finite(n)and n>=0 and n%1==0 and n<=s.used then return n end
end
local function claimed(s)return s.used-(qualifiedReusable(s)or 0)end
-- This renderer coefficient also multiplies baked ISM minimum fade-IN in the
-- installed Shipping build. World coverage therefore preserves its captured
-- original; the standalone renderer API retains its independent legacy policy.
local renderName='r.ViewDistanceScale'
local renderDebt,rangeDebt
local treeAreaDebt={}
-- One current-world/user-plan record only: numeric/string identities and
-- failed optional stage indices. No UObject, provider or stale owner handles.
local planBackoff={}
local detachTreeArea,restoreTreeAreaDebt
local function renderClose(a,b)return finite(a)and finite(b)and math.abs(a-b)<=math.abs(b)*.00001 end
local function renderRead(system,current)
 local value
 if current then value=currentCall(current,system,'GetConsoleVariableFloatValue',renderName)
 else value=system:GetConsoleVariableFloatValue(renderName)end
 assert(finite(value),'render coefficient unavailable')
 return value
end
local function renderSet(system,pc,value,current)
 assert(finite(value)and value>0 and value<=10,'render coefficient outside supported range')
 assert(not current or current(),'render owner retired')
 if current then currentCall(current,system,'ExecuteConsoleCommand',pc,renderName..' '..string.format('%.9g',value),pc)
 else system:ExecuteConsoleCommand(pc,renderName..' '..string.format('%.9g',value),pc)end
 assert(not current or current(),'render owner retired')
 local actual=renderRead(system,current)
 assert(not current or current(),'render owner retired')
 assert(renderClose(actual,value),'render coefficient readback mismatch')
end
local function restoreRenderJournal(j,system,pc,log,currentOwner)
 if currentOwner and not currentOwner()then return false,'retired'end
 local ok,current=pcall(renderRead,system,currentOwner)
 if currentOwner and not currentOwner()then return false,'retired'end
 if not ok then return false end
 if renderClose(current,j.original)then return true,'original' end
 if not renderClose(current,j.last)and not renderClose(current,j.attempted)then
  log('Render distance ownership released: current coefficient changed externally');return true,'foreign'
 end
 j.attempted=j.original -- Keep the exact intent even if Execute throws after writing.
 local restored,err=pcall(renderSet,system,pc,j.original,currentOwner)
 if currentOwner and not currentOwner()then return false,'retired'end
 if not restored and j.error~=tostring(err)then j.error=tostring(err);log('Render distance restore pending: '..j.error)end
 return restored,restored and 'restored' or 'pending'
end
function M.hasRenderDebt()return renderDebt~=nil end
function M.restoreRenderFresh(system,pc,log,currentOwner)
 if not renderDebt then return true end
 local journal=renderDebt
 if not restoreRenderJournal(journal,system,pc,log,currentOwner)then return false end
 if renderDebt~=journal then return renderDebt==nil end
 renderDebt=nil;return true
end
local function detachRanges(s)
 local g=s.worldDistance
 if g and detachTreeArea then detachTreeArea(g)end
 if g and g.support and detachTreeArea then detachTreeArea(g.support)end
 if g and next(g.original)then
  assert(not rangeDebt or rangeDebt.original==g.original,'range debt must close before new geometry admission')
  rangeDebt={original=g.original,last=g.last or{},attempted=g.attempted or{}}
 end
end
local function restoreRangeJournal(j,system,pc,log,current)
 local started=M.clock()
 local function live()return not current or current()end
 -- Restore the ordinary/distant handoff before any source or grid can shrink.
 local ordered={};if j.original[treeCVar]~=nil then ordered[1]=treeCVar end
 for name in pairs(j.original)do if name~=treeCVar then ordered[#ordered+1]=name end end
 for _,name in ipairs(ordered)do
  local original=j.original[name]
  if M.clock()-started>=M.BATCH_SECONDS then return false end
  local ok,err=pcall(function()
   assert(not current or current(),'world distance owner retired')
   local actual=currentCall(live,system,'GetConsoleVariableFloatValue',name)
   assert(not current or current(),'world distance owner retired')
   assert(finite(actual),'range read unavailable')
   if close(actual,original)then j.original[name]=nil;return end
   if not close(actual,j.last[name])and not close(actual,j.attempted[name])then
    j.original[name]=nil;log('World geometry restore relinquished foreign value: '..name);return
   end
   j.attempted[name]=original
   assert(not current or current(),'world distance owner retired')
   currentCall(live,system,'ExecuteConsoleCommand',pc,name..' '..string.format('%.9g',original),pc)
   assert(not current or current(),'world distance owner retired')
   local actual=currentCall(live,system,'GetConsoleVariableFloatValue',name)
   assert(not current or current(),'world distance owner retired')
   assert(close(actual,original),'range restore readback mismatch')
   j.original[name]=nil;j.last[name]=nil;j.attempted[name]=nil
  end)
  if current and not current()then return false end
  if not ok then
   log('World geometry restore pending: '..tostring(err))
   if name==treeCVar then return false end
  end
 end
 return next(j.original)==nil
end
function M.hasRangeDebt()return rangeDebt~=nil or next(treeAreaDebt)~=nil end
function M.restoreRangesFresh(system,pc,log,current)
 local journal=rangeDebt
 if journal then
  if not restoreRangeJournal(journal,system,pc,log,current)then return false end
  if rangeDebt==journal then rangeDebt=nil end
 end
 if restoreTreeAreaDebt and not restoreTreeAreaDebt(log,current)then return false end
 return not M.hasRangeDebt()
end
function M.detachRender(s)
 s.renderDistanceRetired=true
 detachRanges(s)
 local g=s.renderDistance
 if g and g.original then
  -- No departed UObject/library is retained. One unresolved global-CVar
  -- journal fences new admission until a freshly proved controller closes it.
  assert(not renderDebt,'render debt must close before another coefficient is owned')
  renderDebt={original=g.original,last=g.last,attempted=g.attempted}
 end
 s.renderDistance=nil;s.renderDistanceStatus=nil;s.renderRestorePending=nil
end
local function renderReport(s,selected,state,known,multiplier,clamped)
 local value=s.renderDistanceStatus
 if not value then value={revision=0};s.renderDistanceStatus=value end
 multiplier=known and multiplier or 0
 if value.selected~=selected or value.state~=state or value.available~=known or value.multiplier~=multiplier or value.clamped~=clamped then value.revision=value.revision+1 end
 value.selected=selected;value.state=state;value.available=known;value.multiplier=multiplier;value.clamped=clamped
 value.pending=state==3;value.limited=state==2;value.foreign=state==4
 return value
end
local function renderAdmission(now,sample,critical)
 return critical~=true and finite(now)and type(sample)=='table'and sample.known==true
  and finite(sample.seq)and sample.seq>0 and finite(sample.observed)and sample.observed<=now and now-sample.observed<=1
  and finite(sample.ram)and sample.ram>0 and finite(sample.commit)and sample.commit>=1536
  and(sample.ram>=256 or sample.commit>=M.STREAMING_ADMISSION_MB)
  and finite(sample.used)and sample.used>=0 and finite(sample.maximum)and sample.maximum>=65536
  and claimed(sample)<sample.maximum*.97
end
function M.updateRender(s,system,selected,log,now,sample,critical,ownerCurrent,preserveOriginal)
 if not scales[selected+1]then return end
 local function live()return not s.renderDistanceRetired and(not ownerCurrent or ownerCurrent())end
 if not live()then return nil,'owner_retired'end
 if renderDebt then
  local restored=M.restoreRenderFresh(system,s.pc,log,live)
  if not live()then return nil,'owner_retired'end
  if not restored then return renderReport(s,selected,3,false,0,false)end
 end
 local g=s.renderDistance
 if not g then g={selection=-1,system=system};s.renderDistance=g end
 local function currentOwner()return live()and s.renderDistance==g end
 preserveOriginal=preserveOriginal==true
 local changed=g.selection~=selected or g.preserveOriginal~=preserveOriginal
 if changed then g.suspended=nil;g.nextCheck=nil end
 g.selection=selected;g.system=system;g.preserveOriginal=preserveOriginal
 local allowed=renderAdmission(now,sample,critical)
 if not changed and g.allowed==allowed and finite(now)and g.nextCheck and now<g.nextCheck then return s.renderDistanceStatus end
 g.allowed=allowed;g.nextCheck=finite(now)and now+.5 or nil
 if g.suspended then return renderReport(s,selected,4,false,0,false)end
 local read,current=pcall(renderRead,system,currentOwner)
 if not currentOwner()then return nil,'owner_retired'end
 if not read then return renderReport(s,selected,g.original and 3 or 0,false,0,false)end
 if g.original then
  local own=renderClose(current,g.last)
  if g.attempted then
   if renderClose(current,g.attempted)then g.last=g.attempted;own=true
   elseif not own and renderClose(current,g.original)and g.last==nil then own=true end
   if own then g.attempted=nil end
  end
  if not own then
   g.original=nil;g.last=nil;g.attempted=nil;g.suspended=true
   log('Render distance ownership released: current coefficient changed externally')
   return renderReport(s,selected,4,false,0,false)
  end
 end
 if not g.original and(current<=0 or current>10)then return renderReport(s,selected,0,false,0,false)end
 if preserveOriginal or not allowed or selected==0 then
  if g.original then
   local original=g.original
   local restored,reason=restoreRenderJournal(g,system,s.pc,log,currentOwner)
   if reason=='retired'then return nil,'owner_retired'end
   if not restored then return renderReport(s,selected,3,false,0,false)end
   -- The fresh read above already proved this journal; a foreign value is
   -- never replaced. Failed readback retains it for a later exact restoration.
   g.original=nil;g.last=nil;g.attempted=nil;g.baseline=original
   if reason=='foreign'then g.suspended=true;return renderReport(s,selected,4,false,0,false)end
  else g.baseline=current end
  return renderReport(s,selected,not preserveOriginal and not allowed and selected>0 and 2 or 1,true,1,false)
 end
 local baseline=g.original or current
 local wanted=math.min(10,baseline*scales[selected+1])
 local clamped=wanted<baseline*scales[selected+1]-.000001
 local exitLimited=exitRequested(s)and wanted>current
 if exitLimited then wanted=current end
 if not renderClose(current,wanted)then
  g.original=baseline;g.baseline=baseline;g.last=current;g.attempted=wanted
  local written,err=pcall(renderSet,system,s.pc,wanted,currentOwner)
  if not currentOwner()then return nil,'owner_retired'end
  if not written then
   if g.error~=tostring(err)then g.error=tostring(err);log('Render distance pending: '..g.error)end
   return renderReport(s,selected,3,false,0,clamped)
  end
  g.last=wanted;g.attempted=nil;g.error=nil
  log('Render distance: '..renderName..' '..baseline..' -> '..wanted..'; selected multiplier='..scales[selected+1]..'; confirmed multiplier='..wanted/baseline..'; clamped='..tostring(clamped))
 end
 g.baseline=baseline
 return renderReport(s,selected,exitLimited and 2 or 1,true,wanted/baseline,clamped)
end
local function capacity(v,now,sample,current,limited)
 if v==0 then return 0,false,'native selection'end
 -- Preserve the selected range. The native-unload floor and the admission
 -- reserve serve different purposes: queued allocations can keep consuming
 -- memory after a successful CVar readback, so an advisory or insufficient
 -- recovered headroom must stop further increases before native restoration.
 local native=type(sample)=='table'and(sample.known~=nil or sample.seq~=nil or sample.observed~=nil)
 if not native then
  if type(sample)~='table'or not finite(sample.commit)then return 0,false,'native resource sample unavailable'end
  local critical=sample.commit<256
  return critical and 0 or v,not critical,critical and 'critical native reserve'or 'selected range'
 end
 local valid=sample.known==true and finite(sample.seq)and sample.seq>0
  and sample.seq%1==0 and finite(sample.observed)and sample.observed<=now and now-sample.observed<=1
  and finite(sample.commit)and sample.commit>=0 and finite(sample.used)and sample.used>=0
  and finite(sample.maximum)and sample.maximum>=65536 and sample.used<=sample.maximum
 if not valid then return 0,false,'native resource sample unavailable or stale'end
 if sample.commit<256 or sample.used>=sample.maximum*.97 then
  return 0,false,'critical native reserve'
 end
 if sample.commit<M.STREAMING_RESERVE_MB
  or finite(sample.ram)and sample.ram<M.STREAMING_RAM_RESERVE_MB or sample.memoryFallback==true then
  return 0,false,'streaming memory reserve; selected distance retained'
 end
 if limited or sample.commit<M.STREAMING_ADMISSION_MB
  or finite(sample.ram)and sample.ram<M.STREAMING_RAM_ADMISSION_MB
  or finite(sample.projectedCommit)and sample.projectedCommit<M.STREAMING_ADMISSION_MB then
  return math.min(v,current),false,'streaming increase reserve gated; selected distance retained'
 end
 return v,true,'selected range'
end
local function staged(s,v,now,limited,sample,log)
 local ramp=s.distanceRamp
 if not ramp then ramp={selection=0,next=now+3};s.distanceRamp=ramp end
 local cap,canIncrease,reason=capacity(v,now,sample,ramp.selection,limited)
 local journal=s.worldDistance
 if cap>0 and journal and(journal.restoreFar or journal.restoreWorld)then
  cap,canIncrease,reason=0,false,'geometry native restoration pending; no renewed loading admission'
 end
 if exitRequested(s)and cap>0 then cap=math.min(cap,ramp.selection);canIncrease=false;reason='FPV exit requested; no loading increase'end
 local admission='streaming increase reserve gated; selected distance retained'
 if reason==admission then
  ramp.admissionGated=true;ramp.admissionRecoverySince=nil
 elseif canIncrease and ramp.admissionGated then
  -- Admission can pause a partially applied stage without rolling it back.
  -- Require ten continuous seconds of fresh recovered headroom before its
  -- next increasing write; a transient dip must not cause repeated bursts.
  local observed=sample.observed
  if not finite(observed) then
   ramp.admissionRecoverySince=nil
   cap=math.min(v,ramp.selection);canIncrease=false;reason=admission
  else
   if not ramp.admissionLastObserved or observed-ramp.admissionLastObserved>1 then ramp.admissionRecoverySince=nil end
   ramp.admissionRecoverySince=ramp.admissionRecoverySince or observed
   if observed-ramp.admissionRecoverySince<M.SETTLE_SECONDS then
    cap=math.min(v,ramp.selection);canIncrease=false;reason=admission
   else ramp.admissionGated=nil;ramp.admissionRecoverySince=nil end
  end
 elseif not canIncrease then ramp.admissionRecoverySince=nil end
 if sample and finite(sample.observed)then ramp.admissionLastObserved=sample.observed end
 local constrained=v>0 and(cap<v or not canIncrease)
 if reason~=ramp.reason or cap~=ramp.cap then
  if constrained then
   log('World distance protection: selected '..scales[v+1]..'x retained; requested stage='..scales[ramp.selection+1]..'x; cap='..scales[cap+1]..'x ('..reason..'; streaming advisory='..tostring(limited==true)..'; RAM='..tostring(sample and sample.ram or 'unknown')..' MB; commit='..tostring(sample and sample.commit or 'unknown')..' MB; projected commit='..tostring(sample and sample.projectedCommit or 'unknown')..' MB; increase admission='..M.STREAMING_ADMISSION_MB..' MB commit/'..M.STREAMING_RAM_ADMISSION_MB..' MB RAM; UObject high-water='..tostring(sample and sample.used or 'unknown')..')')
  elseif ramp.limited then log('World distance protection cleared; resuming gradual increase')end
 end
 ramp.reason=reason;ramp.cap=cap;ramp.canIncrease=canIncrease;ramp.limited=constrained
 if cap==0 then
  ramp.selection=0;ramp.next=reason==admission and now or now+3
  ramp.verifiedSelection=nil;return 0
 end
 if cap<ramp.selection then ramp.selection=cap;ramp.next=now+3;ramp.verifiedSelection=nil
 elseif cap>ramp.selection and canIncrease and now>=ramp.next then
  local g=s.worldDistance
  local settled=ramp.selection==0 or g and g.selection==ramp.selection and not g.pending and g.verifiedCount==gridCount(g)
  if settled then ramp.selection=ramp.selection+1;ramp.next=now+3;ramp.verifiedSelection=nil end
 end
 return ramp.selection
end
-- Native publications admit coherent geometry stages, rather than serializing
-- each CVar for one second. The old broad80/75 advisory uses an allocation
-- high-water mark and can never recover after ordinary object unloading.
local function farWarmReady(s,ramp,farRamp,target,sample,used,admitted)
 local info=s.farDistanceInfo
 local written,attempted=farRamp.lastWriteObserved,farRamp.lastAttemptedLoadAt
 if not finite(written)or not finite(attempted)or not info or info.selection~=target
  or info.confirmedSelection~=target or info.pending or farRamp.selection<target then
  ramp.farWarm=nil;return false
 end
 local owner=s.ownerContext and type(s.ownerContext.key)=='string'and s.ownerContext.key or false
 local warm=ramp.farWarm
 if not warm or warm.owner~=owner or warm.target~=target or warm.written~=written or warm.attempted~=attempted
  or warm.maximum~=sample.maximum then
  warm={owner=owner,target=target,written=written,attempted=attempted,maximum=sample.maximum};ramp.farWarm=warm
 end
 local seq,observed=sample.seq,sample.observed
 if warm.seq then
  if seq==warm.seq and observed==warm.observed then return warm.ready==true end
  if seq<=warm.seq or observed<=warm.observed or observed-warm.observed>1 then
   warm.ready=nil;warm.since=nil
  end
 end
 warm.seq=seq;warm.observed=observed
 if not admitted then warm.since=nil;return warm.ready==true end
 -- This discharges only the admission priority for this exact far attempt.
 -- It is not a cell/GPU completion signal. Ordinary game allocations or
 -- reclamation after qualification must not re-open the same warm-up tax.
 if warm.ready then return true end
 local post=observed-math.max(written,attempted)
 if sample.objectSettled==true and post>=M.OBJECT_STAGE_SETTLE_SECONDS then warm.ready=true;return true end
 local projected=sample.projectedObjects
 local safe=finite(projected)and projected>=used and sample.maximum-used>=M.FAR_WARM_SLOT_RESERVE
  and sample.maximum-projected>=M.FAR_WARM_SLOT_RESERVE and post>=0
 if not safe then warm.since=nil;return false end
 -- A fresh scalar admission observation may include useful reclamation.
 -- Start only after the coherent far target receipt and never borrow time
 -- from before the actual Execute attempt, including an ambiguous ACK.
 warm.since=warm.since or observed
 if observed-warm.since>=M.OBJECT_STAGE_SETTLE_SECONDS then warm.ready=true end
 return warm.ready==true
end
local function largeAttemptReady(s,ramp,sample,used,lastLoad)
 -- Quiet is sufficient, but healthy reclamation also pays for a later
 -- stage. This qualifies admission only; it does not certify an async
 -- allocation queue or replace the current provider/row completion proof.
 if sample.objectSettled==true and sample.observed-lastLoad>=M.OBJECT_STAGE_SETTLE_SECONDS then return true end
 local owner=s.ownerContext and type(s.ownerContext.key)=='string'and s.ownerContext.key or false
 local warm=ramp.largeWarm
 if not warm or warm.owner~=owner or warm.stage~=ramp.selection or warm.attempted~=lastLoad
  or warm.maximum~=sample.maximum or warm.qualification~=sample.reusableKnown or warm.capacityState~=sample.capacityState then
  warm={owner=owner,stage=ramp.selection,attempted=lastLoad,maximum=sample.maximum,
   qualification=sample.reusableKnown,capacityState=sample.capacityState};ramp.largeWarm=warm
 end
 local seq,observed=sample.seq,sample.observed
 if warm.seq then
  if seq==warm.seq and observed==warm.observed then return warm.ready==true end
  if seq<=warm.seq or observed<=warm.observed or observed-warm.observed>1 then warm.since=nil;warm.ready=nil end
 end
 warm.seq=seq;warm.observed=observed
 local projected=sample.projectedObjects
 local safe=finite(projected)and projected>=used and sample.maximum-used>=M.FAR_WARM_SLOT_RESERVE
  and sample.maximum-projected>=M.FAR_WARM_SLOT_RESERVE and observed>=lastLoad
 if not safe then warm.since=nil;warm.ready=nil;return false end
 warm.since=warm.since or observed
 warm.ready=observed-warm.since>=M.OBJECT_STAGE_SETTLE_SECONDS
  and observed-lastLoad>=M.OBJECT_STAGE_SETTLE_SECONDS
 return warm.ready==true
end
local function softSampleFresh(sample,now)
 return type(sample)=='table'and sample.known==true and sample.objectBudgetKnown==true
  and finite(sample.seq)and sample.seq>0 and sample.seq%1==0 and sample.seq<=2^53
  and finite(sample.observed)and sample.observed<=now and now-sample.observed<=1
  and finite(sample.maximum)and sample.maximum>=65536
  and finite(sample.ram)and sample.ram>0 and finite(sample.commit)and sample.commit>=M.STREAMING_ADMISSION_MB
end
local function resetSoftRecovery(ramp)
 ramp.softRecovery=nil;ramp.softRecoverySince=nil
end
local function recordPlanFailure(ramp,ceiling,forestSelection,family)
 local previous=ramp.planBackoffSelection==forestSelection and ramp.planBackoff or nil
 ramp.planBackoff=math.min(previous or ceiling,ceiling);ramp.planBackoffSelection=forestSelection
 if family and planBackoff.selection==forestSelection and planBackoff.worldID~=nil then
  planBackoff[family]=math.min(planBackoff[family]or ceiling,ceiling)
  if family=='support'and finite(ramp.softPressureAt)and finite(ramp.softPressureEpoch)
   and ramp.softPressureEpoch>0 and(ramp.softPressureKind=='object'or ramp.softPressureKind=='memory')then
   -- Scalars only: a later session must requalify its own current providers.
   planBackoff.supportRecovery={at=ramp.softPressureAt,epoch=ramp.softPressureEpoch,kind=ramp.softPressureKind}
  end
 end
end
local function recordSoftPressure(ramp,ceiling,sample,now,kind,forestSelection,family)
 kind=kind or 'object'
 local epoch=sample.objectPressureEpoch;if kind=='memory'then epoch=sample.memoryPressureEpoch end
 local soft=kind=='memory'and sample.memoryFallbackHard==false or kind=='object'and sample.objectFallbackHard==false
 if not soft or not finite(ceiling)or ceiling%1~=0
  or ceiling<0 or ceiling>=#scales or not finite(epoch)
  or epoch<=0 or epoch>2^53 or epoch%1~=0 then
  resetSoftRecovery(ramp);return
 end
 local old=ramp.softCeiling
 if not finite(old)then old=nil end
 local changed=not finite(old)or ceiling<old or ramp.softPressureEpoch~=epoch or ramp.softPressureKind~=kind
 if changed then
  ramp.softPressureAt=sample.observed or now
 end
 ramp.softCeiling=math.min(old or ceiling,ceiling)
 ramp.softPressureEpoch=epoch;ramp.softPressureKind=kind
 if forestSelection~=nil then recordPlanFailure(ramp,ceiling,forestSelection,family)end
 if changed then resetSoftRecovery(ramp)end
end
local function completedRetryPlan(s,ramp)
 local g=s.worldDistance;local info=s.farDistanceInfo;local a=g and g.treeArea
 local fr=s.farDistanceRamp
 local sg=g and g.support;local si=s.supportDistanceInfo;local sr=s.supportDistanceRamp
 local sa=sg and sg.treeArea
 if not g or not a or not fr or not info or info.available==false
  or g.restoreFar or g.restoreWorld or g.treeClassPending or g.treeAreaUnavailable
  or g.confirmedFarArea~=a or g.confirmedFarGeneration~=(g.coverageGeneration or 0)
  or g.confirmedFarStage~=fr.selection or info.selection~=fr.selection
  or info.confirmedSelection~=fr.selection or g.farSelection~=fr.selection
  or a.mode~='essential-coverage'or a.phase~='loading'
  or a.stage~=fr.selection or a.generation~=(g.coverageGeneration or 0)
  or not sg or not sr or not si or si.available~=true
  or sg.restoreFar or sg.restoreWorld or sg.treeClassPending or sg.treeAreaUnavailable then return end
 local function ownedRows(suffixes,stage)
  for _,suffix in ipairs(suffixes)do
   local name='wp.Runtime.LoadingRange'..suffix
   local target=supportCaps[suffix]and rowStage(g,suffix,g.selection,fr.selection)or stage
   if not g.original or g.original[name]==nil or not g.attempted or g.attempted[name]~=nil
    or not g.foreign or g.foreign[name]or not g.applied or g.applied[name]~=target
    or not g.baseline or not finite(g.baseline[name])or g.baseline[name]<=0
    or not g.last or not close(g.last[name],g.baseline[name]*scales[target+1])then return false end
  end
  return true
 end
 if not ownedRows(coverageGrids,fr.selection)then return end
 local coherent=info.pending==false and a.complete==true and si.pending==false
 if sr.selection==0 then
  -- Requested-forest priority intentionally holds support at native0 before
  -- forest10 is ready. Absence of a source alone is never native proof.
  if si.pending~=false or si.selection~=0 or si.confirmedSelection~=0 or sa or sg.treeAreaPending
   or sg.supportReady~=true or sg.supportWorld~=s.world or type(sg.original)~='table'
   or type(sg.attempted)~='table'or type(sg.foreign)~='table'then return end
  for _,suffix in ipairs({'Terrain','HLOD_Terrain','TreesEnv','HLOD_TreesEnv'})do
   local name='wp.Runtime.LoadingRange'..suffix
   if sg.original[name]~=nil or sg.attempted[name]~=nil or sg.foreign[name]then return end
  end
 else
  if not sa or sg.confirmedFarArea~=sa or sg.confirmedFarGeneration~=(sg.coverageGeneration or 0)
   or sg.confirmedFarStage~=sr.selection or si.selection~=sr.selection
   or si.confirmedSelection~=sr.selection or g.supportSelection~=sr.selection
   or sa.mode~='essential-coverage'or sa.phase~='loading'
   or sa.stage~=sr.selection or sa.generation~=(sg.coverageGeneration or 0)then return end
  if not ownedRows(supportGrids,sr.selection)then return end
  coherent=coherent and sa.complete==true
 end
 return {owner=g,area=a,generation=g.coverageGeneration or 0,stage=fr.selection,
  attempted=math.max(fr.lastAttemptedLoadAt or -math.huge,fr.lastWriteObserved or -math.huge,a.changedAt or -math.huge),
  support=sg,supportArea=sa or false,supportGeneration=sg.coverageGeneration or 0,supportStage=sr.selection,
  supportAttempted=math.max(sr.lastAttemptedLoadAt or -math.huge,sr.lastWriteObserved or -math.huge,sa and sa.changedAt or -math.huge),
  ownStage=ramp.selection,ownAttempted=math.max(ramp.lastAttemptedLoadAt or -math.huge,ramp.lastWriteObserved or -math.huge)},coherent
end
local function softRetryCap(s,ramp,v,now,sample,used,admitted,critical,supportRetry)
 local ceiling=ramp.softCeiling
 if not finite(ceiling)or ceiling%1~=0 or ceiling<0 or ceiling>=#scales then resetSoftRecovery(ramp);return end
 local target=math.min(v,ramp.objectCeiling or v)
 -- The forest target is the priority. Failed optional broad detail remains
 -- capped. Ground support alone may earn a single staged retry after fresh
 -- strong reserves and current owned completion; elapsed time is not enough.
 -- The real hard object ceiling is never cleared.
 if ramp.planBackoffSelection==s.forestBudgetSelection and finite(ramp.planBackoff)then
  -- Ground support may earn ONE next stage through the same strong financial
  -- window and current owned cohort below. Optional broad detail keeps its
  -- durable failed-plan cap; hard object ceilings remain authoritative.
  target=math.min(target,ramp.planBackoff+(supportRetry and 1 or 0))
 end
 local cap=math.min(ceiling,target)
 if target<=ceiling then resetSoftRecovery(ramp);return cap end
 local projection=sample and sample.projectedObjects
 local memoryPressure=ramp.softPressureKind=='memory'
 local pressureEpoch=sample.objectPressureEpoch;if memoryPressure then pressureEpoch=sample.memoryPressureEpoch end
 -- Financial observations do not authorize loading. Overlap this same10s
 -- window with one explicitly soft resource latch; spend it only after the
 -- guard clears, with the existing30s cooldown and current cell receipts.
 local softLatch=not critical and sample and(
  sample.objectFallback==true and sample.objectFallbackHard==false and sample.memoryFallback~=true and not memoryPressure
  or sample.memoryFallback==true and sample.memoryFallbackHard==false and sample.objectFallback~=true and memoryPressure)
 local healthy=(admitted==true or softLatch)and softSampleFresh(sample,now)and not exitRequested(s)
  and not critical and not s.renderRestorePending and not s.rangeRecoveryPending and not M.hasRangeDebt()
  and(sample.objectFallback~=true or softLatch)and sample.objectFallbackHard==false
  and(sample.memoryFallback~=true or softLatch)and(sample.objectIncreaseLimited~=true or softLatch)
  and sample.reusableKnown==true and sample.capacityState==1
  and finite(used)and used>=0 and used<=sample.maximum
  and finite(projection)and projection>=used
  and sample.maximum-used>=M.FOREST_DETAIL_SLOT_RESERVE
  and sample.maximum-projection>=M.FOREST_DETAIL_SLOT_RESERVE
  and(not softLatch or finite(sample.projectedCommit)and sample.projectedCommit>=M.STREAMING_ADMISSION_MB)
  and (not memoryPressure or sample.memoryFallbackHard==false
   and finite(sample.projectedCommit)and sample.projectedCommit>=M.STREAMING_ADMISSION_MB)
  and finite(ramp.softPressureAt)and finite(pressureEpoch)
  and pressureEpoch==ramp.softPressureEpoch
 if not healthy then resetSoftRecovery(ramp);return cap end
 local plan,coherent=completedRetryPlan(s,ramp)
 if not plan then resetSoftRecovery(ramp);return cap end
 plan.maximum=sample.maximum;plan.qualification=sample.reusableKnown;plan.capacityState=sample.capacityState
 plan.pressureEpoch=ramp.softPressureEpoch;plan.pressureKind=ramp.softPressureKind
 plan.pressureAt=ramp.softPressureAt;plan.target=target
 local warm=ramp.softRecovery;local changed=not warm
 if warm then for key,value in pairs(plan)do if warm[key]~=value then changed=true;break end end end
 if changed then warm=plan;warm.since=sample.observed;ramp.softRecovery=warm end
 if warm.seq then
  if sample.seq==warm.seq and sample.observed==warm.observed then return cap end
  if sample.seq<=warm.seq or sample.observed<=warm.observed or sample.observed-warm.observed>1 then warm.since=sample.observed end
 end
 warm.seq=sample.seq;warm.observed=sample.observed;ramp.softRecoverySince=warm.since
 -- Movement may make an unchanged previously proven provider pending again.
 -- Keep financial observations separate from current cell receipts: only a
 -- coherent current cohort may spend this window, never pending coverage.
 local spend=admitted==true and sample.objectFallback~=true and sample.memoryFallback~=true and sample.objectIncreaseLimited~=true
 if spend and coherent and sample.observed-ramp.softPressureAt>=30 and sample.observed-warm.since>=10 then
  -- The grant is reserved before any callback or ambiguous physical attempt.
  -- It is still only permission to pass through the unchanged global gates.
  ramp.softCeiling=math.min(target,ceiling+1)
  if supportRetry and ramp.planBackoffSelection==s.forestBudgetSelection and finite(ramp.planBackoff)then
   ramp.planBackoff=ramp.softCeiling
   if planBackoff.selection==s.forestBudgetSelection and planBackoff.worldID~=nil then
    planBackoff.support=ramp.softCeiling
   end
  end
  ramp.softRetryGrantedSeq=sample.seq;ramp.softRetryGrantedAt=sample.observed
  resetSoftRecovery(ramp);return ramp.softCeiling,true
 end
 return cap,false
end
local function forecastFundsBoth(sample,used,now)
 local growth,drain=sample.objectGrowthSlotsPerSecond,sample.commitDrainMBPerSecond
 local age=finite(now)and finite(sample.observed)and now-sample.observed or math.huge
 local horizon=2+age
 return sample.known==true and sample.objectBudgetKnown==true
  and sample.reusableKnown==true and sample.capacityState==1
  and finite(used)and finite(sample.maximum)and finite(growth)and growth>=0
  and finite(drain)and drain>=0 and finite(sample.commit)
  and finite(sample.projectedObjects)and sample.projectedObjects>=used
  and finite(sample.projectedCommit)and sample.projectedCommit>=0 and sample.projectedCommit<=sample.commit
  and age>=0 and age<=1
  and sample.maximum-used-growth*horizon>=M.STREAMING_SLOT_RESERVE
  and sample.commit-drain*horizon>=M.STREAMING_RESERVE_MB
end
local function forecastGrace(s,ramp,now,sample,used,work,kind)
 local g=s.worldDistance;local a=g and g.treeArea
 if not g or not a or g.restoreFar or exitRequested(s)or s.renderRestorePending
  or s.rangeRecoveryPending or M.hasRangeDebt()then return false end
 local hold=ramp.pressureGrace
 if not hold then
  local repeated=kind=='object'and ramp.otherPressureGraceEpoch==sample.objectPressureEpoch
   or kind=='memory'and ramp.memoryGraceEpoch==sample.memoryPressureEpoch
  hold={owner=g,area=a,maximum=sample.maximum,startedAt=now,seq=sample.seq,observed=sample.observed,
   closed=not work or repeated or not forecastFundsBoth(sample,used,now)}
  ramp.pressureGrace=hold
 end
 if kind=='object'then ramp.otherPressureGraceEpoch=sample.objectPressureEpoch
 elseif kind=='memory'then ramp.memoryGraceEpoch=sample.memoryPressureEpoch end
 if kind=='joint'then hold.closed=true end
 -- One wall-clock allowance for the whole uninterrupted pressure episode.
 -- Changing lanes, a smaller range or a joining pressure family cannot renew it.
 if hold.owner~=g or hold.area~=a or hold.maximum~=sample.maximum or now<hold.startedAt
  or now-hold.startedAt>=2 or not forecastFundsBoth(sample,used,now)
  or sample.seq<hold.seq or sample.observed<hold.observed or sample.observed-hold.observed>1
  or sample.seq==hold.seq and sample.observed~=hold.observed then hold.closed=true end
 hold.seq=sample.seq;hold.observed=sample.observed
 return not hold.closed
end
local function supportBridgeQualification(b,sample,now)
 if not finite(now)or not finite(sample.seq)or sample.seq<1 or sample.seq%1~=0
  or not finite(sample.observed)or sample.observed>now or now-sample.observed>1
  or b.lastCheckNow and now<b.lastCheckNow
  or b.lastSeq and(sample.seq<b.lastSeq or sample.observed<b.lastObserved
   or sample.seq==b.lastSeq and sample.observed~=b.lastObserved
   or sample.seq>b.lastSeq and sample.observed<=b.lastObserved)then return false end
 local fresh=sample.seq~=b.lastSeq
 local qualified=sample.reusableKnown==true and sample.capacityState==1
 if qualified then
  if fresh then
   b.qualified={seq=sample.seq,observed=sample.observed,used=sample.used,
    growth=sample.objectGrowthSlotsPerSecond,drain=sample.commitDrainMBPerSecond,
    projectedCommit=sample.projectedCommit}
  end
 else
  -- State4 is only a nonblocking busy allocator-list lock. Raw high-water
  -- remains validated, but NO reusable indices are credited. Preserve this
  -- already-owned bridge for at most1s from the last qualified publication;
  -- neither another busy publication nor a cached poll renews the deadline.
  local q=b.qualified
  if sample.capacityState~=4 or sample.reusableKnown~=false or not q
   or not finite(q.observed)or now-q.observed<0 or now-q.observed>=1
   or sample.observed<q.observed or not finite(sample.used)or sample.used<0 or sample.used%1~=0
   or sample.used>b.maximum or not finite(q.used)or sample.used<q.used
   or not finite(q.growth)or q.growth<0 or not finite(sample.objectGrowthSlotsPerSecond)
   or sample.objectGrowthSlotsPerSecond<0 or not finite(q.drain)or q.drain<0
   or not finite(sample.commitDrainMBPerSecond)or sample.commitDrainMBPerSecond<0
   or not finite(sample.commit)or not finite(sample.projectedCommit)
   or sample.projectedCommit<M.STREAMING_RESERVE_MB or sample.projectedCommit>sample.commit
   or not finite(q.projectedCommit)or q.projectedCommit<M.STREAMING_RESERVE_MB then return false end
  local elapsed=sample.observed-q.observed
  local rawGrowth=elapsed>0 and math.max(0,(sample.used-q.used)/elapsed)or 0
  local growth=math.max(q.growth,sample.objectGrowthSlotsPerSecond,rawGrowth)
  local horizon=2+(now-sample.observed)+(now-q.observed)
  local tail=b.maximum-sample.used
  if tail<M.FAR_WARM_SLOT_RESERVE or tail-growth*horizon<M.STREAMING_SLOT_RESERVE
   or sample.commit-math.max(q.drain,sample.commitDrainMBPerSecond)*horizon<M.STREAMING_RESERVE_MB then return false end
 end
 b.lastSeq=sample.seq;b.lastObserved=sample.observed;b.lastCheckNow=now
 return true
end
local function captureSupportTreeBridge(s,sample,now)
 local g=s.worldDistance;local support=g and g.support;local a=support and support.treeArea
 local fr,sr=s.farDistanceRamp,s.supportDistanceRamp;local fi,si=s.farDistanceInfo,s.supportDistanceInfo
 if not g or g.supportTreeBridge or not support or not a or not fr or fr.selection~=6
  or not sr or sr.selection~=5 or not fi or fi.confirmedSelection~=6
  or not si or si.available~=true or si.confirmedSelection~=5
  or support.confirmedFarArea~=a or support.confirmedFarStage~=5
  or support.confirmedFarGeneration~=(support.coverageGeneration or 0)
  or a.stage~=5 or a.generation~=(support.coverageGeneration or 0)
  or a.mode~='essential-coverage'or a.phase~='loading'
  or sample.objectFallback~=true or sample.objectFallbackHard~=false or sample.memoryFallback==true
  or sample.objectBudgetKnown~=true or sample.reusableKnown~=true or sample.capacityState~=1
  or M.hasRangeDebt()or s.rangeRecoveryPending or s.renderRestorePending or exitRequested(s)then return end
 for _,suffix in ipairs(supportGrids)do
  local name='wp.Runtime.LoadingRange'..suffix;local target=math.min(5,supportCaps[suffix])
  if g.original[name]==nil or g.foreign[name]or g.attempted[name]~=nil
   or g.applied[name]~=target or not g.baseline or not finite(g.baseline[name])
   or not close(g.last[name],g.baseline[name]*scales[target+1])then return end
 end
 -- Retain only the two already admitted surface/normal-tree footprints.
 -- Neither is a new request, an inherited cache, or a foreign CVar lease.
 local b={support=support,area=a,maximum=sample.maximum,rows={}}
 for suffix,value in pairs({Terrain=127000,TreesEnv=63500})do
  local name='wp.Runtime.LoadingRange'..suffix
  if not close(g.last[name],value)then return end
  b.rows[suffix]={original=g.original[name],baseline=g.baseline[name],value=g.last[name]}
 end
 if supportBridgeQualification(b,sample,now)then g.supportTreeBridge=b end
end
local function supportBackoffContext(s,g,intent,farStage,supportStage,sample,critical,now)
 return not critical and s.forestBudgetSelection==6 and farStage<6 and supportStage==4
  and sample and sample.known==true and sample.objectBudgetKnown==true
  and sample.capacityState==1 and sample.reusableKnown==true
  and sample.objectFallback==true and sample.objectFallbackHard==false and sample.objectForecastConfirmed==true
  and sample.memoryFallback~=true and finite(sample.objectPressureEpoch)and sample.objectPressureEpoch>0
  and sample.objectPressureEpoch%1==0 and sample.objectPressureEpoch<=2^53 and sample.objectPressureEpoch==intent.epoch
  and sample.maximum==intent.maximum and finite(sample.used)and sample.used>=0 and sample.used<=sample.maximum and sample.used%1==0
  and finite(sample.seq)and sample.seq>0 and sample.seq%1==0 and finite(sample.observed)
  and finite(now)and sample.observed<=now and now-sample.observed<=1
  and sample.maximum-(sample.used-(qualifiedReusable(sample)or 0))>=M.STREAMING_SLOT_RESERVE
  and finite(sample.commit)and finite(sample.ram)and sample.commit>=M.STREAMING_RESERVE_MB and sample.ram>0
  and not(sample.ram<M.STREAMING_RAM_RESERVE_MB and sample.commit<M.STREAMING_ADMISSION_MB)
  and g.support==intent.support and g.support.treeArea==intent.area and intent.area.phase=='loading'
  and not g.support.treeAreaUnavailable and not next(g.support.rowUnavailable)
  and not M.hasRangeDebt()and not s.rangeRecoveryPending and not s.renderRestorePending and not exitRequested(s)
end
local function keepSupportTreeBridge(s,g,farStage,supportStage,sample,critical,now)
 local b=g.supportTreeBridge;if not b then return end
 local support=g.support;local invalid=critical or not sample or sample.known~=true
  or sample.objectBudgetKnown~=true
  or sample.maximum~=b.maximum or sample.memoryFallback==true
  or sample.objectFallback==true and sample.objectFallbackHard~=false
  or M.hasRangeDebt()or s.rangeRecoveryPending or s.renderRestorePending or exitRequested(s)
  or support~=b.support or support.treeArea~=b.area or support.treeAreaUnavailable
  or next(support.rowUnavailable)or b.area.phase~='loading'
 for suffix,row in pairs(b.rows)do
  local name='wp.Runtime.LoadingRange'..suffix
  if g.original[name]~=row.original or g.baseline[name]~=row.baseline or g.foreign[name]
   or g.attempted[name]~=nil or not close(g.last[name],row.value)then invalid=true end
 end
 local qualified=not invalid and supportBridgeQualification(b,sample,now)
 local intent={support=support,area=b.area,maximum=b.maximum,epoch=sample and sample.objectPressureEpoch,rows=b.rows}
 if qualified and supportBackoffContext(s,g,intent,farStage,supportStage,sample,critical,now)then
  -- A pending budget annotation is not yet a failure. The existing guarded
  -- actual-row read must still prove ownership before a real contraction.
  g.supportBackoffIntent=intent
 end
 if farStage~=6 or supportStage~=4 or not qualified then
  g.supportTreeBridge=nil;g.nextCheck=0
  for suffix in pairs(b.rows)do local name='wp.Runtime.LoadingRange'..suffix;g.applied[name]=nil;g.rowReceipts[name]=nil end
 end
end
local function prioritizeActiveFamilies(s,ramp,v,now,sample)
 local g=s.worldDistance;local a=g and g.treeArea;local epoch=sample.objectPressureEpoch
 local old=ramp.activePriority
 if old and old.owner==g and old.area==a and old.epoch==epoch then return old.work end
 local other=s.distanceRamp;local support=s.supportDistanceRamp;local work=false
 -- This is a declared forest budget preference, not attribution to a recent
 -- range write. Moving providers can keep allocating at an unchanged radius.
 if other and other.selection>0 then
  recordSoftPressure(other,0,sample,now,nil,v,'optional');work=true
 end
 -- Logical support4 backs off future spending. If its prior Terrain/TreesEnv
 -- rows are retained, all four physical footprints are unchanged: do not
 -- describe that as released memory or credit it as other-family shedding.
 if v==6 and support and support.selection>4 then
  captureSupportTreeBridge(s,sample,now)
  if g.supportTreeBridge then
   -- All physical rows remain admitted. Keep only this session's transient
   -- cap; a fresh session must finance its own support5 normally, rather than
   -- inherit a durable failed-footprint limit for a contraction never made.
   recordSoftPressure(support,4,sample,now)
  else recordSoftPressure(support,4,sample,now,nil,v,'support');work=true end
 end
 ramp.activePriority={owner=g,area=a,epoch=epoch,work=work}
 return work
end

local function ownedForecastCohort(s,ramp)
 local g=s.worldDistance;local a=g and g.treeArea;local info=s.farDistanceInfo
 if not g or g.coverageProtocol~=2 or g.restoreFar or g.treeAreaUnavailable or g.treeClassPending
  or not info or info.available==false or not a or a.mode~='essential-coverage'
  or a.phase~='loading'or ramp.selection<=0 then return end
 local proven=g.confirmedFarStage
 if g.confirmedFarArea~=a or not finite(proven)or proven<=0 or proven>ramp.selection
  or g.farSelection~=ramp.selection then return end
 local currentPlan=g.confirmedFarGeneration==g.coverageGeneration and proven==ramp.selection
 local pendingHigher=proven<ramp.selection and(a.stage==proven or a.stage==ramp.selection)
  and(a.generation==g.confirmedFarGeneration or a.generation==g.coverageGeneration)
 if not currentPlan and not pendingHigher then return end
 for _,suffix in ipairs(coverageGrids)do
  local name='wp.Runtime.LoadingRange'..suffix
  if g.foreign[name]or g.original[name]==nil or g.attempted[name]~=nil
   or g.applied[name]~=ramp.selection or not g.baseline
   or not close(g.last[name],g.baseline[name]*scales[ramp.selection+1])then return end
 end
 return g,a,proven,currentPlan
end
local function holdFarDuringSampleGap(s,ramp,v,now,sample,valid,used,critical)
 local g,a,_,current=ownedForecastCohort(s,ramp)
 if not current or ramp.selection~=v or critical or exitRequested(s)or s.renderRestorePending
  or s.rangeRecoveryPending or M.hasRangeDebt()
  or sample and(sample.objectFallback==true or sample.memoryFallback==true)then
  ramp.lastFundedFar=nil
  return false
 end
 if valid then
  -- The ten-second forecast must fund the existing area before a gap can
  -- hold it for up to three seconds. A cached poll cannot extend the window.
  if sample.objectBudgetKnown==true and sample.objectIncreaseLimited~=true
   and finite(sample.projectedObjects)and sample.projectedObjects>=used
   and sample.maximum-sample.projectedObjects>=M.FAR_WARM_SLOT_RESERVE
   and finite(sample.projectedCommit)and sample.projectedCommit>=M.STREAMING_ADMISSION_MB
   and sample.commit>=M.STREAMING_ADMISSION_MB and sample.ram>=M.STREAMING_RAM_ADMISSION_MB then
   ramp.lastFundedFar={owner=g,area=a,generation=g.coverageGeneration,observed=sample.observed}
  else ramp.lastFundedFar=nil end
  return false
 end
 local funded=ramp.lastFundedFar
 return funded and funded.owner==g and funded.area==a and funded.generation==g.coverageGeneration
  and now>=funded.observed and now-funded.observed<3
end
local function retainAfterObservationGap(s,ramp,hold,v,now,sample,used,log)
 local g,a,proven,currentPlan=ownedForecastCohort(s,ramp)
 if not currentPlan or g~=hold.owner or a~=hold.area or sample.maximum~=hold.maximum
  or hold.selection~=ramp.selection or proven<hold.selection or hold.selection>v
  or s.rangeRecoveryPending or M.hasRangeDebt()or exitRequested(s)or s.renderRestorePending
  or sample.reusableKnown~=true or sample.capacityState~=1
  or not forecastFundsBoth(sample,used,now)
  or sample.maximum-used<M.FOREST_DETAIL_SLOT_RESERVE
  or sample.maximum-sample.projectedObjects<M.FOREST_DETAIL_SLOT_RESERVE
  or sample.commit<M.STREAMING_ADMISSION_MB
  or sample.projectedCommit<M.STREAMING_ADMISSION_MB then return false end
 -- This is preservation of an identical, previously confirmed owned plan,
 -- never renewed loading authority or evidence from the unobserved interval.
 if ramp.pressureGrace then ramp.pressureGrace.closed=true end
 hold.grace=false;hold.graceExpired=nil;hold.drainSince=nil;hold.after=nil;hold.changedAt=now
 log('Far foliage observation resumed: retained '..scales[hold.selection+1]..'x identical owned coverage; both reserves funded; no new loading')
 return true
end
local function jointForecastRetention(s,ramp,v,now,sample,used,log)
 local objectEpoch,memoryEpoch=sample.objectPressureEpoch,sample.memoryPressureEpoch
 local growth,drain=sample.objectGrowthSlotsPerSecond,sample.commitDrainMBPerSecond
 local safe=sample.objectFallbackHard==false and sample.memoryFallbackHard==false
  and sample.objectBudgetKnown==true and sample.reusableKnown==true and sample.capacityState==1
  and finite(objectEpoch)and objectEpoch>0 and objectEpoch%1==0 and objectEpoch<=2^53
  and finite(memoryEpoch)and memoryEpoch>0 and memoryEpoch%1==0 and memoryEpoch<=2^53
  and finite(growth)and growth>=0 and finite(drain)and drain>=0
  and finite(sample.projectedObjects)and sample.projectedObjects>=used
  and finite(sample.projectedCommit)and sample.projectedCommit>=0 and sample.projectedCommit<=sample.commit
  and sample.maximum-used-growth*2>=M.STREAMING_SLOT_RESERVE
  and sample.commit-drain*2>=M.STREAMING_RESERVE_MB
  and not exitRequested(s)and not s.renderRestorePending
  and not s.rangeRecoveryPending and not M.hasRangeDebt()
 if not safe then ramp.jointRetention=nil;return end
 local g=s.worldDistance;local a=g and g.treeArea;local info=s.farDistanceInfo
 local name='wp.Runtime.LoadingRangeBakedFoliageGrid'
 if not g or g.coverageProtocol~=2 or g.restoreFar or g.treeAreaUnavailable or g.treeClassPending
  or not info or info.available==false or not a or a.mode~='essential-coverage'or a.phase~='loading'
  or ramp.selection<=0 or not g.original or g.original[name]==nil
  or not g.foreign or g.foreign[name]or not g.attempted or g.attempted[name]~=nil then
  ramp.jointRetention=nil;return
 end
 local hold=ramp.jointRetention
 if hold and(hold.owner~=g or hold.area~=a or hold.maximum~=sample.maximum)then ramp.jointRetention=nil;return end
 if not hold or hold.objectEpoch~=objectEpoch or hold.memoryEpoch~=memoryEpoch then
  local owner,area,proven=ownedForecastCohort(s,ramp)
  if owner~=g or area~=a then return end
  forecastGrace(s,ramp,now,sample,used,false,'joint')
  -- Joint pressure has no grace: shed optional families and reduce one
  -- additional stage immediately, using the same proven owned provider.
  if s.distanceRamp and s.distanceRamp.selection>0 then recordSoftPressure(s.distanceRamp,0,sample,now,'memory')end
  if s.supportDistanceRamp and s.supportDistanceRamp.selection>0 then recordSoftPressure(s.supportDistanceRamp,0,sample,now,'memory')end
  hold={owner=g,area=a,maximum=sample.maximum,objectEpoch=objectEpoch,memoryEpoch=memoryEpoch,
   selection=math.max(1,math.min(proven,math.min(v,ramp.selection)-1)),changedAt=now,
   lastSeq=sample.seq,lastObserved=sample.observed,lastClaimed=used,lastCommit=sample.commit}
  ramp.jointRetention=hold
  ramp.softPressureAt=sample.observed -- A new pair cannot borrow an older pair's cooldown.
  log('Far foliage joint forecast reduction: retained '..scales[hold.selection+1]..'x owned coverage; both reserves fund2s; new loading held')
 else
  local after=math.max(hold.changedAt,g.coverageChangedAt or -math.huge)
  if hold.after~=after then hold.after=after;hold.drainSince=nil end
  if sample.seq~=hold.lastSeq then
   local observed=sample.observed
   if sample.seq<hold.lastSeq or observed<=hold.lastObserved then ramp.jointRetention=nil;return end
   if observed-hold.lastObserved>1 then
    if not retainAfterObservationGap(s,ramp,hold,v,now,sample,used,log)then ramp.jointRetention=nil;return end
    after=now
   end
   local objectDrain=sample.objectForecastConfirmed==true and sample.maximum-sample.projectedObjects<M.STREAMING_SLOT_RESERVE
    and used>hold.lastClaimed
   local memoryDrain=sample.memoryForecastConfirmed==true and sample.projectedCommit<M.STREAMING_RESERVE_MB
    and sample.commit<hold.lastCommit
   if (objectDrain or memoryDrain)and observed>=after then
    hold.drainSince=hold.drainSince or math.max(after,hold.lastObserved)
    if observed-hold.drainSince>=M.OBJECT_STAGE_SETTLE_SECONDS and hold.selection>1 then
     hold.selection=hold.selection-1;hold.changedAt=now;hold.after=nil;hold.drainSince=nil
     log('Far foliage joint forecast reduction: continuing demand; retained '..scales[hold.selection+1]..'x owned coverage')
    end
   else hold.drainSince=nil end
   hold.lastSeq=sample.seq;hold.lastObserved=observed;hold.lastClaimed=used;hold.lastCommit=sample.commit
  elseif sample.observed~=hold.lastObserved then ramp.jointRetention=nil;return end
 end
 hold.selection=math.min(hold.selection,v,ramp.selection,ramp.objectCeiling or v)
 if hold.selection<=0 then ramp.jointRetention=nil;return end
 recordSoftPressure(ramp,hold.selection,sample,now,'memory')
 return hold.selection
end
local function memoryForecastRetention(s,ramp,v,now,sample,used,log)
 local epoch=sample.memoryPressureEpoch
 local safe=sample.memoryFallbackHard==false and sample.objectFallback~=true
  and sample.objectBudgetKnown==true and finite(epoch)and epoch>0 and epoch%1==0 and epoch<=2^53
  and finite(sample.projectedCommit)and sample.projectedCommit>=0 and sample.projectedCommit<=sample.commit
  and finite(sample.commitDrainMBPerSecond)and sample.commitDrainMBPerSecond>=0
  and sample.commit>=M.STREAMING_RESERVE_MB and sample.ram>0
  and not(sample.ram<M.STREAMING_RAM_RESERVE_MB and sample.commit<M.STREAMING_ADMISSION_MB)
  and not exitRequested(s)and not s.renderRestorePending
 if not safe then ramp.memoryRetention=nil;return end
 local g=s.worldDistance;local a=g and g.treeArea;local info=s.farDistanceInfo
 if not g or g.coverageProtocol~=2 or g.restoreFar or g.treeAreaUnavailable or g.treeClassPending
  or not info or info.available==false or not a or a.mode~='essential-coverage'
  or a.phase~='loading'or ramp.selection<=0 then ramp.memoryRetention=nil;return end
 local hold=ramp.memoryRetention
 if hold and(hold.owner~=g or hold.area~=a or hold.maximum~=sample.maximum)then
  ramp.memoryRetention=nil;return
 end
 if not hold or hold.epoch~=epoch then
  local proven,currentPlan
  local owner,area,stage,coherent=ownedForecastCohort(s,ramp)
  if owner~=g or area~=a then return end
  proven,currentPlan=stage,coherent
  local other=s.distanceRamp;local support=s.supportDistanceRamp
  local shedding=other and other.selection>0 or support and support.selection>0
  -- Release optional detail/support first. The readback is not a memory-release
  -- receipt, so only an affordable, wall-clock bounded grace may retain10x.
  local forestAt=math.max(ramp.lastAttemptedLoadAt or -math.huge,ramp.lastWriteObserved or -math.huge)
  local optionalAt=math.max(other and other.lastAttemptedLoadAt or -math.huge,other and other.lastWriteObserved or -math.huge)
  local supportAt=math.max(support and support.lastAttemptedLoadAt or -math.huge,support and support.lastWriteObserved or -math.huge)
  local lane,attempted='optional',optionalAt
  if supportAt>attempted then lane,attempted='support',supportAt end
  local attributed=finite(attempted)and attempted>=forestAt and attempted<=now and now-attempted<=10
  if other and other.selection>0 then
   recordSoftPressure(other,0,sample,now,'memory')
   if attributed and lane=='optional'then recordPlanFailure(other,math.max(0,other.selection-1),v,'optional')end
  end
  if support and support.selection>0 then
   recordSoftPressure(support,0,sample,now,'memory')
   if attributed and lane=='support'then recordPlanFailure(support,math.max(0,support.selection-1),v,'support')end
  end
  local grace=forecastGrace(s,ramp,now,sample,used,shedding and currentPlan and ramp.selection==v,'memory')
  local retained=grace and ramp.selection or math.max(1,math.min(proven,math.min(v,ramp.selection)-1))
  hold={owner=g,area=a,maximum=sample.maximum,epoch=epoch,selection=retained,
   lastSeq=sample.seq,lastObserved=sample.observed,lastCommit=sample.commit,changedAt=now,grace=grace==true}
  ramp.memoryRetention=hold
  log('Far foliage commit forecast reduction: retained '..scales[retained+1]..'x owned coverage; new loading held; epoch='..epoch)
 else
  local after=math.max(hold.changedAt,g.coverageChangedAt or -math.huge)
  if hold.after~=after then hold.after=after;hold.drainSince=nil end
  -- Expire permission by wall time even if a caller presents a cached token.
  -- A further reduction still needs a new, fresh confirmed drain publication.
  if hold.grace and not forecastGrace(s,ramp,now,sample,used,true,'memory')then
   hold.grace=false;hold.graceExpired=true
  end
  if sample.seq~=hold.lastSeq then
   local observed=sample.observed
   if sample.seq<hold.lastSeq or observed<=hold.lastObserved then ramp.memoryRetention=nil;return end
   if observed-hold.lastObserved>1 then
    if not retainAfterObservationGap(s,ramp,hold,v,now,sample,used,log)then ramp.memoryRetention=nil;return end
    after=now
   end
   local draining=sample.memoryForecastConfirmed==true and sample.projectedCommit<M.STREAMING_RESERVE_MB
    and sample.commit<hold.lastCommit and observed>=after
   if hold.graceExpired and draining and hold.selection>1 then
    hold.selection=hold.selection-1;hold.changedAt=now;hold.after=nil;hold.drainSince=nil;hold.graceExpired=nil
    log('Far foliage commit forecast reduction: shedding did not settle; retained '..scales[hold.selection+1]..'x owned coverage; epoch='..epoch)
   elseif draining and not hold.grace then
    hold.drainSince=hold.drainSince or math.max(after,hold.lastObserved)
    if observed-hold.drainSince>=M.OBJECT_STAGE_SETTLE_SECONDS and hold.selection>1 then
     hold.selection=hold.selection-1;hold.changedAt=now;hold.after=nil;hold.drainSince=nil
     log('Far foliage commit forecast reduction: continuing drain; retained '..scales[hold.selection+1]..'x owned coverage; epoch='..epoch)
    end
   else hold.drainSince=nil end
   hold.lastSeq=sample.seq;hold.lastObserved=observed;hold.lastCommit=sample.commit
  end
 end
 hold.selection=math.min(hold.selection,v,ramp.selection,ramp.objectCeiling or v)
 if hold.selection<=0 then ramp.memoryRetention=nil;return end
 recordSoftPressure(ramp,hold.selection,sample,now,'memory')
 return hold.selection
end
local function forecastRetention(s,ramp,v,now,sample,used,log)
 local g=s.worldDistance;local a=g and g.treeArea;local info=s.farDistanceInfo
 local epoch=sample.objectPressureEpoch
 local safe=sample.objectFallbackHard==false and sample.objectBudgetKnown==true
  and finite(epoch)and epoch>0 and epoch%1==0 and epoch<=2^53
  and finite(sample.projectedObjects)and sample.projectedObjects>=used
  and sample.commit>=M.STREAMING_RESERVE_MB and sample.ram>0
  and not(sample.ram<M.STREAMING_RAM_RESERVE_MB and sample.commit<M.STREAMING_ADMISSION_MB)
  and sample.memoryFallback~=true and not exitRequested(s)and not s.renderRestorePending
  and g and g.coverageProtocol==2 and not g.restoreFar and not g.treeAreaUnavailable
  and not g.treeClassPending and info and info.available~=false
  and a and a.mode=='essential-coverage'and a.phase=='loading'and ramp.selection>0
 if not safe then ramp.forecastRetention=nil;return end
 local hold=ramp.forecastRetention
 if hold and(hold.owner~=g or hold.area~=a or hold.maximum~=sample.maximum)then
  ramp.forecastRetention=nil;return
 end
 if not hold or hold.epoch~=epoch then
  -- Movement can make IsStreamingCompleted false again. A previously admitted
  -- identical provider/grid generation remains coverage; unfinished setup does
  -- not. These are Lua journal identities, never unguarded UObject calls.
  local proven=g.confirmedFarStage
  if g.confirmedFarArea~=a or not finite(proven)or proven<=0 or proven>ramp.selection
   or g.farSelection~=ramp.selection then return end
  local currentPlan=g.confirmedFarGeneration==g.coverageGeneration and proven==ramp.selection
  local pendingHigher=proven<ramp.selection and(a.stage==proven or a.stage==ramp.selection)
   and(a.generation==g.confirmedFarGeneration or a.generation==g.coverageGeneration)
  if not currentPlan and not pendingHigher then return end
  for _,suffix in ipairs(coverageGrids)do
   local name='wp.Runtime.LoadingRange'..suffix
   if g.foreign[name]or g.original[name]==nil or g.attempted[name]~=nil
    or g.applied[name]~=ramp.selection or not g.baseline
    or not close(g.last[name],g.baseline[name]*scales[ramp.selection+1])then return end
  end
  local work=prioritizeActiveFamilies(s,ramp,v,now,sample)
  -- A confirmed selected10 plan may spend this same single2s allowance even
  -- when no optional footprint remains to shed. No loading is authorized,
  -- and another epoch/family/cached poll cannot restart the shared deadline.
  local grace=forecastGrace(s,ramp,now,sample,used,(work or v==6)and currentPlan and ramp.selection==v,'object')
  local retained=grace and ramp.selection or math.max(1,math.min(proven,math.min(v,ramp.selection)-1))
  hold={owner=g,area=a,maximum=sample.maximum,epoch=epoch,selection=retained,
   lastSeq=sample.seq,lastObserved=sample.observed,lastClaimed=used,changedAt=now,grace=grace==true}
  ramp.forecastRetention=hold
  log('Far foliage forecast reduction: retained '..scales[retained+1]..'x owned coverage; new loading held; epoch='..epoch)
 else
  -- One reduction per pressure event is followed by bounded further reductions
  -- only while NEW publications show continuing claimed demand and the same
  -- official severe projection. Do not spend cached/pre-reduction time.
  local after=math.max(hold.changedAt,g.coverageChangedAt or -math.huge)
  if hold.after~=after then hold.after=after;hold.drainSince=nil end
  if hold.grace and not forecastGrace(s,ramp,now,sample,used,true,'object')then
   hold.grace=false;hold.graceExpired=true
  end
  if sample.seq~=hold.lastSeq then
   local observed=sample.observed
   if sample.seq<hold.lastSeq or observed<=hold.lastObserved then
    ramp.forecastRetention=nil;return
   end
   if observed-hold.lastObserved>1 then
    if not retainAfterObservationGap(s,ramp,hold,v,now,sample,used,log)then ramp.forecastRetention=nil;return end
    after=now
   end
   local draining=sample.objectForecastConfirmed==true
    and sample.maximum-sample.projectedObjects<M.STREAMING_SLOT_RESERVE
    and used>hold.lastClaimed and observed>=after
   if hold.graceExpired and draining and hold.selection>1 then
    hold.selection=hold.selection-1;hold.changedAt=now;hold.after=nil;hold.drainSince=nil;hold.graceExpired=nil
    log('Far foliage forecast reduction: funded forecast window did not settle; retained '..scales[hold.selection+1]..'x owned coverage; epoch='..epoch)
   elseif draining and not hold.grace then
    hold.drainSince=hold.drainSince or math.max(after,hold.lastObserved)
    if observed-hold.drainSince>=M.OBJECT_STAGE_SETTLE_SECONDS and hold.selection>1 then
     hold.selection=hold.selection-1;hold.changedAt=now;hold.after=nil;hold.drainSince=nil
     log('Far foliage forecast reduction: continuing demand; retained '..scales[hold.selection+1]..'x owned coverage; epoch='..epoch)
    end
   else hold.drainSince=nil end
   hold.lastSeq=sample.seq;hold.lastObserved=observed;hold.lastClaimed=used
  end
 end
 hold.selection=math.min(hold.selection,v,ramp.selection,ramp.objectCeiling or v)
 if hold.selection<=0 then ramp.forecastRetention=nil;return end
 recordSoftPressure(ramp,hold.selection,sample,now)
 return hold.selection
end
local function nativeStage(s,v,now,sample,critical,log,far)
 local field=far and'farDistanceRamp'or'distanceRamp'
 local ramp=s[field]
 if not ramp then ramp={selection=0};s[field]=ramp end
 if not far and planBackoff.selection==s.forestBudgetSelection and finite(planBackoff.optional)then
  ramp.planBackoff=planBackoff.optional;ramp.planBackoffSelection=planBackoff.selection
  ramp.softCeiling=math.min(ramp.softCeiling or planBackoff.optional,planBackoff.optional)
 end
 local valid=type(sample)=='table'and sample.known==true and finite(sample.seq)and sample.seq>0
  and sample.seq%1==0 and finite(sample.observed)and sample.observed<=now and now-sample.observed<=1
  and finite(sample.commit)and sample.commit>=0 and finite(sample.ram)and sample.ram>=0 and finite(sample.used)and finite(sample.maximum)
  and sample.used>=0 and sample.maximum>=65536 and sample.used<=sample.maximum
 local reusable=valid and qualifiedReusable(sample)
 ramp.nativeValid=valid
 local used=valid and sample.used-(reusable or 0)or 0
 local heldFar=far and holdFarDuringSampleGap(s,ramp,v,now,sample,valid,used,critical)
 if far and valid and sample.objectFallback~=true and sample.memoryFallback~=true then
  ramp.pressureGrace=nil;ramp.activePriority=nil
 end
 local objectPressure=valid and (sample.objectFallback==true or sample.maximum-used<M.STREAMING_SLOT_RESERVE)
 local hardPressure=valid and(sample.maximum-used<M.STREAMING_SLOT_RESERVE
  or sample.objectFallback==true and sample.objectFallbackHard~=false)
 local learnedObjectCeiling
 if valid then
  local other=s[far and'distanceRamp'or'farDistanceRamp']
  local attempted=ramp.lastAttemptedLoadAt or ramp.lastWriteObserved
  local otherAttempted=other and(other.lastAttemptedLoadAt or other.lastWriteObserved)
  local support=s.supportDistanceRamp
  local supportAttempted=support and(support.lastAttemptedLoadAt or support.lastWriteObserved)
  if finite(supportAttempted)and(not finite(otherAttempted)or supportAttempted>otherAttempted)then otherAttempted=supportAttempted end
  local recent=finite(attempted)and now-attempted<=10
  local latest=recent and(not finite(otherAttempted)or attempted>=otherAttempted)
  if objectPressure and(not ramp.objectPressureActive or hardPressure and not ramp.hardPressureActive)
   and v>0 and ramp.selection>0 and not exitRequested(s)and recent and latest then
   -- A concrete allocation fallback learns the failed stage only once. A
   -- later recovery may refill a smaller radius, not retry the same burst.
   -- Missing/stale samples and ordinary exit never lower this ceiling.
   learnedObjectCeiling=math.min(ramp.objectCeiling or v,math.max(0,ramp.selection-1))
   if not far then
    if sample.objectFallback==true and sample.objectFallbackHard==false then recordSoftPressure(ramp,learnedObjectCeiling,sample,now,nil,v,'optional')
    else ramp.objectCeiling=learnedObjectCeiling end
   end
  end
  ramp.objectPressureActive=objectPressure
  ramp.hardPressureActive=hardPressure
 end
 local cap,allowed,reason=v,true,'selected geometry range'
 local retainedForecast=false
 if v==0 then cap=0
 elseif heldFar then cap,allowed,reason=ramp.selection,false,'brief resource sample gap; confirmed far foliage retained'
 elseif not valid then cap,allowed,reason=0,false,'native resource sample unavailable or stale'
 elseif far and s.farDistanceInfo and s.farDistanceInfo.available==false then
  cap,allowed,reason=0,false,'far foliage grid pair unavailable; native far ranges retained'
 elseif critical or sample.commit<256 or used>=sample.maximum*.97 then
  cap,allowed,reason=0,false,'critical native reserve'
 elseif sample.maximum-used<M.STREAMING_SLOT_RESERVE then
  cap,allowed,reason=0,false,'geometry object reserve; native ranges requested'
 elseif sample.commit<M.STREAMING_RESERVE_MB or sample.ram==0
  or sample.ram<M.STREAMING_RAM_RESERVE_MB and sample.commit<M.STREAMING_ADMISSION_MB
  or sample.memoryFallback==true and sample.memoryFallbackHard~=false then
  -- Actual memory severity dominates object forecast retention as well. A
  -- missing/inherited severity cannot certify a forecast-only memory epoch.
  cap,allowed,reason=0,false,'streaming memory reserve; selected distance retained'
 elseif sample.objectFallback==true and sample.memoryFallback==true then
  local retained=far and jointForecastRetention(s,ramp,v,now,sample,used,log)
  retainedForecast=retained~=nil and retained~=false
  cap,allowed,reason=retained or 0,false,retained and 'joint forecast recovery; reduced forest distance retained'
   or 'joint forecast reserve unavailable; native ranges requested'
 elseif sample.objectFallback==true then
  local retained=far and forecastRetention(s,ramp,v,now,sample,used,log)
  retainedForecast=retained~=nil and retained~=false
  cap,allowed,reason=retained or 0,false,retained and 'forecast object recovery; reduced forest distance retained'
   or 'geometry allocation forecast; waiting for settled object recovery'
 elseif sample.memoryFallback==true then
  local retained=far and memoryForecastRetention(s,ramp,v,now,sample,used,log)
  cap,allowed,reason=retained or 0,false,retained and 'forecast commit recovery; reduced forest distance retained'
   or 'streaming memory reserve; selected distance retained'
 elseif sample.commit<M.STREAMING_ADMISSION_MB
  or finite(sample.projectedCommit)and sample.projectedCommit<M.STREAMING_ADMISSION_MB then
  cap,allowed,reason=math.min(v,ramp.selection),false,'geometry increase reserve gated; selected distance retained'
 elseif sample.objectIncreaseLimited==true then
  cap,allowed,reason=math.min(v,ramp.selection),false,'geometry projected object admission; current distance retained'
 end
 if far and(reason~='forecast object recovery; reduced forest distance retained')then ramp.forecastRetention=nil end
 if far and(reason~='forecast commit recovery; reduced forest distance retained')then ramp.memoryRetention=nil end
 if far and(reason~='joint forecast recovery; reduced forest distance retained')then ramp.jointRetention=nil end
 -- An admitted1.25x soft-pressure cohort learns1.25x through retention,
 -- rather than the legacy native0 backoff. Hard/unqualified failures retain
 -- their old ceiling, and retention cannot raise an earlier stricter ceiling.
 if far and learnedObjectCeiling~=nil and not retainedForecast then
  if sample.objectFallback==true and sample.objectFallbackHard==false then recordSoftPressure(ramp,math.max(1,learnedObjectCeiling),sample,now)
  else ramp.objectCeiling=learnedObjectCeiling end
 end
 ramp.resourceAllowed=allowed and cap>0 and not exitRequested(s)and not s.renderRestorePending
 if allowed and ramp.objectCeiling and cap>ramp.objectCeiling then
  cap=ramp.objectCeiling;reason='geometry learned object ceiling; lower sustainable stage retained'
 end
 local journal=s.worldDistance
 if not far and cap>0 and journal and journal.treeAreaRequired
  and(journal.treeClassPending or journal.treeAreaUnavailable)then
  cap,allowed,reason=0,false,'essential ground/forest provider pending; optional geometry held at native range'
 end
 if cap>0 and journal and(journal.restoreFar or not far and journal.restoreWorld)then
  cap,allowed,reason=0,false,'geometry native restoration pending; no renewed loading admission'
 elseif cap>0 and far and journal and journal.restoreWorld then
  cap,allowed,reason=math.min(cap,ramp.selection),false,'detailed restoration pending; current forest distance retained'
 end
 if far and cap>0 and journal and journal.support and(journal.support.treeAreaUnavailable
  or journal.support.rowUnavailable and next(journal.support.rowUnavailable))then
  cap,allowed,reason=math.min(cap,ramp.selection),false,'ground source retirement pending; new forest loading held'
 end
 -- Pending renderer debt fences increases, never the pressure/exit path
 -- that returns an already-active WP cohort and provider to native coverage.
 if s.renderRestorePending and cap>0 then
  cap,allowed,reason=0,false,'renderer baseline restoration pending; native geometry requested'
 end
 if s.rangeRecoveryPending and cap>0 then
  cap,allowed,reason=math.min(cap,ramp.selection),false,'owned cleanup debt pending; active reductions only'
 end
 -- Far instance cells get the first optional allocation budget. Qualify
 -- each attempted target once; unrelated allocation/reclamation and later
 -- broad stages cannot continually reassert the same priority afterwards.
 local farRamp=s.farDistanceRamp
 if not far then
  if valid and sample.objectBudgetKnown==true and cap>0 and not exitRequested(s)
   and farRamp and(not s.farDistanceInfo or s.farDistanceInfo.available~=false)then
   local farTarget=v
   local ready=farTarget<=0 or farWarmReady(s,ramp,farRamp,farTarget,sample,used,allowed)
   if allowed and not ready then
    -- Forest priority gates NEW optional allocations. A moving, unchanged
    -- forest provider can briefly become pending after this ring was admitted;
    -- retiring that healthy ring here reloads the same cells on every handoff.
    -- Pressure, stale samples and unavailable providers above still reduce it.
    cap,allowed,reason=math.min(cap,ramp.selection),false,'requested far foliage has priority over optional detailed geometry'
   end
  else ramp.farWarm=nil end
  local ground=s.supportDistanceInfo
  if allowed and cap>0 and ground and(ground.pending or ground.available==false)then
   cap,allowed,reason=math.min(cap,ramp.selection),false,'bounded ground support has priority over optional detailed geometry'
  end
 end
 local softCap=softRetryCap(s,ramp,v,now,sample,used,allowed,critical)
 if softCap~=nil and cap>softCap then
  cap=softCap;reason=ramp.planBackoffSelection==s.forestBudgetSelection and finite(ramp.planBackoff)
   and 'optional allocation backoff retained for the selected forest plan'
   or 'temporary forecast ceiling; fresh recovery requalification pending'
 end
 -- The current coherent family was already admitted. A prospective large
 -- next jump must not make every remaining row of this family wait2s again.
 -- Global pressure, restoration, priority and exit still stop both kinds.
 local canApply=allowed and not exitRequested(s)
 if not allowed or exitRequested(s)then ramp.largeWarm=nil end
 -- Keep the larger margin while allocations are moving. Once the queue
 -- settles after the last write, admit one stage on confirmed spare indices.
 -- This also works when only the unused array tail is known.
 local forestInfo=s.farDistanceInfo
 local settledDetail=false
 if not far and allowed and cap>ramp.selection and farRamp and farRamp.selection>0
  and forestInfo and forestInfo.available~=false then
  local projected=sample.projectedObjects
  local supportRamp=s.supportDistanceRamp
  local lastLoad=math.max(ramp.lastWriteObserved or -math.huge,ramp.lastAttemptedLoadAt or -math.huge,
   farRamp.lastWriteObserved or -math.huge,farRamp.lastAttemptedLoadAt or -math.huge,
   supportRamp and supportRamp.lastWriteObserved or -math.huge,supportRamp and supportRamp.lastAttemptedLoadAt or -math.huge)
  local spare=sample.maximum-used
  local projectedSpare=finite(projected)and sample.maximum-projected or -math.huge
  settledDetail=math.min(spare,projectedSpare)<M.FOREST_DETAIL_SLOT_RESERVE
   and sample.objectSettled==true and sample.observed-lastLoad>=M.OBJECT_STAGE_SETTLE_SECONDS
  local reserve=settledDetail and M.SETTLED_DETAIL_SLOT_RESERVE or M.FOREST_DETAIL_SLOT_RESERVE
  if sample.objectBudgetKnown~=true or not finite(projected)or projected<used
   or spare<reserve or projectedSpare<reserve then
   cap,allowed,reason=ramp.selection,false,'detailed geometry increase held to preserve forest object reserve'
   ramp.largeWarm=nil
  end
 end
 local allocationSettledLarge=false
 if allowed and cap>ramp.selection and sample.objectBudgetKnown==true
  and scales[ramp.selection+2]/scales[ramp.selection+1]>1.5 then
  local area=far and s.worldDistance and s.worldDistance.treeArea
  local lastLoad=math.max(ramp.lastWriteObserved or now,ramp.lastAttemptedLoadAt or -math.huge,area and area.changedAt or -math.huge)
  -- Neither old quiet nor observations from before the latest real load
  -- attempt can authorize the next large radius. Healthy reclamation may
  -- qualify through a new continuous two-second current/projected reserve
  -- window; the global resource flags above remain authoritative.
  if not largeAttemptReady(s,ramp,sample,used,lastLoad)then
   cap,allowed,reason=ramp.selection,false,'geometry allocation queue settling before large radius increase'
  else allocationSettledLarge=true end
 end
 -- main.exit sets this scalar before beginning asynchronous thermal cleanup.
 -- Continue reductions/restoration, but never load another cell stage while
 -- that cleanup still owns the departing view.
 if exitRequested(s)and cap>0 then cap=math.min(cap,ramp.selection);allowed=false;reason='FPV exit requested; no loading increase'end
 if not allowed then ramp.stableSince=nil;ramp.lastObservation=nil end
 if cap<ramp.selection then ramp.selection=cap;ramp.completedAt=nil;ramp.stableSince=nil end
 if cap>ramp.selection and allowed then
  local g=far and s.farDistanceInfo or s.worldDistance
  local total=far and(g and g.total or 3)or g and(g.worldTotal or gridCount(g))or gridCount(g)
  local pending=far and g and g.pending or not far and g and g.worldPending
  local count=far and g and g.verifiedCount or not far and g and g.worldVerifiedCount
  local closed=ramp.selection==0 or g and g.selection==ramp.selection and not pending and count==total
  if closed then
   -- Successful ordinary-tree completion normally takes about100ms in the
   -- current user log. Do not add a full second after every small step, but
   -- retain that observation interval before the larger3->5 and5->10 jumps.
   -- A stale completion, unavailable provider, or missing fresh Native sample
   -- keeps the conservative interval and all existing admission guards.
   local settle=M.STAGE_SETTLE_SECONDS
   if allocationSettledLarge or settledDetail then settle=0 end
   local area=far and s.worldDistance and s.worldDistance.treeArea
   local ratio=scales[ramp.selection+2]/scales[ramp.selection+1]
   if far and ratio<=1.5 then settle=M.FAST_STAGE_SETTLE_SECONDS end
   if area and area.complete and area.stage==ramp.selection and finite(area.completionAt)
    and now>=area.completionAt and now-area.completionAt<=.2 and ratio<=1.5 then settle=M.FAST_STAGE_SETTLE_SECONDS end
   local first=not ramp.lastWriteSeq
   local post=first or sample.seq~=ramp.lastWriteSeq and sample.observed>(ramp.lastWriteObserved or -math.huge)
   if post then
    if not ramp.stableSince then
     ramp.stableSince=first and now-settle
      or ramp.completedAt and sample.observed-ramp.completedAt<=1 and ramp.completedAt or now
    end
    if ramp.lastObservation and sample.observed-ramp.lastObservation>1 then ramp.stableSince=now end
    ramp.lastObservation=sample.observed
    if now-ramp.stableSince>=settle then
     ramp.selection=ramp.selection+1;ramp.completedAt=nil;ramp.stableSince=nil
    end
   end
  else
   -- New/incomplete cells invalidate the prior dwell anchor. A later fresh
   -- completion must start its own observation interval before any increase.
   ramp.stableSince=nil;ramp.lastObservation=nil;ramp.completedAt=nil
  end
 end
 if ramp.reason~=reason or ramp.cap~=cap then
  if (not allowed or cap<v)and v>0 then log((far and'Far foliage protection: selected 'or'World geometry protection: selected ')..scales[v+1]..'x retained; '..reason
   ..'; free indices='..tostring(valid and sample.maximum-used or 'unknown')
   ..(valid and('; tail='..tostring(sample.maximum-sample.used)..'; qualified reusable='..tostring(reusable or 'unknown'))or''))
  elseif ramp.limited and allowed then log(far and'Far foliage protection cleared; fresh staged loading permitted'or'World geometry protection cleared; fresh staged loading permitted')end
 end
 ramp.reason=reason;ramp.cap=cap;ramp.canIncrease=allowed;ramp.canApply=canApply
 ramp.limited=v>0 and ramp.selection<v and(not allowed or cap<v)
 return ramp.selection
end
local function summarize(g,requested,farRequested)
 farRequested=farRequested or requested
 local count,effective=0,nil
 for _,suffix in ipairs(g.names or names)do
  local name='wp.Runtime.LoadingRange'..suffix
  local target=rowStage(g,suffix,requested,farRequested)
  if target==0 and g.original[name]==nil and not(g.foreign and g.foreign[name])or target>0 and g.applied[name]==target then
   count=count+1
   if not farGrids[suffix]and not supportCaps[suffix]then
    effective=effective and math.min(effective,target)or target
   end
  end
 end
 if g.treeAreaCounted then
  local area=g.treeArea
  if sourcesComplete(g,farRequested)then
   count=count+1
  end
 end
 g.verifiedCount=count;g.effective=effective or 0
end
local limitKinds={
 ['geometry object reserve; native ranges requested']=1,
 ['geometry allocation forecast; waiting for settled object recovery']=1,
 ['forecast object recovery; reduced forest distance retained']=1,
 ['geometry projected object admission; current distance retained']=1,
 ['geometry learned object ceiling; lower sustainable stage retained']=1,
 ['detailed geometry increase held to preserve forest object reserve']=1,
 ['streaming memory reserve; selected distance retained']=2,
 ['forecast commit recovery; reduced forest distance retained']=2,
 ['geometry increase reserve gated; selected distance retained']=2,
 ['requested far foliage has priority over optional detailed geometry']=3,
 ['bounded ground support has priority over optional detailed geometry']=3,
 ['geometry allocation queue settling before large radius increase']=3
}
local function status(s,selected,requested,limited,g)
 -- Reuse one status object. Verified-grid aggregation belongs to the bounded
 -- application pass, not every high-frequency flight callback.
 local value=s.worldDistanceStatus
 if not value then value={total=gridCount(g),revision=0};s.worldDistanceStatus=value end
 local effective=g and g.effective or 0
 local count=g and g.verifiedCount or 0
 local ramp=s.distanceRamp
 local admitted=math.min(selected,ramp and ramp.cap or selected)
 local farRamp=s.farDistanceRamp
 local farAdmitted=math.min(selected,farRamp and farRamp.cap or admitted)
 local pending=s.renderRestorePending==true or(g and g.pending==true)or(admitted>0 and(not g or requested<admitted))
  or(farAdmitted>0 and(not g or(g.farSelection or requested)<farAdmitted))
 local restoring=s.renderRestorePending==true or(requested==0 and(not g or(g.farSelection or 0)==0)and g~=nil and g.pending==true)
 local cap=scales[(ramp and ramp.cap or selected)+1]
 limited=selected>0 and(limited==true or farRamp and farRamp.limited==true)or false
 local limitKind=limited and (ramp and ramp.limited and limitKinds[ramp.reason]
  or farRamp and farRamp.limited and limitKinds[farRamp.reason]or 0)or 0
 if value.selected~=selected or value.requested~=requested or value.effective~=effective
  or value.grids~=count or value.limited~=limited or value.pending~=pending or value.restoring~=restoring or value.limitKind~=limitKind
  or value.total~=gridCount(g)or value.treeRevision~=(g and g.trees and g.trees.revision or 0)or value.treeGridState~=(g and g.treeGridState or 0)
  or value.farRevision~=(g and g.distantTrees and g.distantTrees.revision or 0)
  or value.cap~=cap or value.renderRevision~=(s.renderDistanceStatus and s.renderDistanceStatus.revision or 0)then
  value.revision=value.revision+1
 end
 value.selected=selected;value.requested=requested;value.effective=effective
 value.multiplier=scales[effective+1];value.grids=count;value.limited=limited;value.pending=pending;value.restoring=restoring;value.limitKind=limitKind
 value.cap=cap;value.total=gridCount(g);value.trees=g and g.trees;value.treeRevision=g and g.trees and g.trees.revision or 0;value.treeGridState=g and g.treeGridState or 0
 value.distantTrees=g and g.distantTrees;value.farRevision=g and g.distantTrees and g.distantTrees.revision or 0
 value.render=s.renderDistanceStatus;value.renderRevision=s.renderDistanceStatus and s.renderDistanceStatus.revision or 0
 return value
end
function M.status(s)return s and s.worldDistanceStatus end
-- Display telemetry only. Neither this packet nor its reader grants CVar,
-- resource, UObject or input authority. The selected preference stays separate
-- from a partially verified set of grids.
local publisher={sequence=0}
function M.feedback(s,selected)
 if not finite(selected)or selected%1~=0 or not scales[selected+1]then return nil end
 local value=M.status(s)
 local active=s~=nil
 if not active then return {active=false,selected=selected,requested=0,effective=0,grids=0,total=#names,limited=false,pending=false,restoring=false,cap=selected,
  renderKnown=false,renderMilli=0,renderState=0,renderClamped=false,treeKnown=false,treeMilli=0,treeState=0,treeClamped=false,treeGridState=0,
  farKnown=false,farMilli=0,farState=0,farClamped=false}end
 local function index(v)return finite(v)and v%1==0 and scales[v+1]and v or 0 end
 local total=value and value.total
 if total~=10 and total~=11 and total~=12 and total~=13 then total=10 end
 local count=value and value.grids
 count=finite(count)and count%1==0 and count>=0 and count<=total and count or 0
 local cap=selected
 for i,scale in ipairs(scales)do if value and value.cap==scale then cap=i-1;break end end
 local render=value and value.render
 local trees=value and value.trees
 local far=value and value.distantTrees
 local farKnown=far and far.available==true and finite(far.multiplier)and far.multiplier>0 and far.multiplier<=10
 local treeKnown=trees and trees.available==true and finite(trees.multiplier)and trees.multiplier>0 and trees.multiplier<=10
 local known=render and render.available==true and finite(render.multiplier)and render.multiplier>0 and render.multiplier<=10
 return {active=true,selected=selected,requested=index(value and value.requested),effective=index(value and value.effective),
  grids=count,total=total,limited=value and value.limited==true or false,limitKind=value and value.limitKind or 0,pending=not value or value.pending==true,
  restoring=value and value.restoring==true or false,cap=cap,renderKnown=known==true,
  renderMilli=known and math.max(1,math.floor(render.multiplier*1000+.5))or 0,
  renderState=render and render.state or 0,renderClamped=render and render.clamped==true or false,
  treeKnown=treeKnown==true,treeMilli=treeKnown and math.max(1,math.floor(trees.multiplier*1000+.5))or 0,
  treeState=trees and trees.state or 0,treeClamped=treeKnown and trees.clamped==true or false,treeGridState=value and value.treeGridState or 0,
  farKnown=farKnown==true,farMilli=farKnown and math.max(1,math.floor(far.multiplier*1000+.5))or 0,
  farState=far and far.state or 0,farClamped=farKnown and far.clamped==true or false}
end
function M.encodeFeedback(value,sequence)
 if type(value)~='table'or not finite(sequence)or sequence%1~=0 or sequence<1 or sequence>9007199254740991 then return nil end
 for _,key in ipairs({'selected','requested','effective','cap'})do
  local v=value[key];if not finite(v)or v%1~=0 or not scales[v+1]then return nil end
 end
 if(value.total~=10 and value.total~=11 and value.total~=12 and value.total~=13)or not finite(value.grids)or value.grids%1~=0 or value.grids<0 or value.grids>value.total then return nil end
 for _,key in ipairs({'active','limited','pending','restoring','renderKnown','renderClamped','treeKnown','treeClamped','farKnown','farClamped'})do if type(value[key])~='boolean'then return nil end end
 if not finite(value.renderMilli)or value.renderMilli%1~=0 or value.renderMilli<0 or value.renderMilli>10000
  or not finite(value.renderState)or value.renderState%1~=0 or value.renderState<0 or value.renderState>4 then return nil end
 if value.renderKnown~=(value.renderMilli>0)then return nil end
 if value.renderKnown~=(value.renderState==1 or value.renderState==2)then return nil end
 if not finite(value.treeMilli)or value.treeMilli%1~=0 or value.treeMilli<0 or value.treeMilli>10000
  or not finite(value.treeState)or value.treeState%1~=0 or value.treeState<0 or value.treeState>4
  or not finite(value.treeGridState)or value.treeGridState%1~=0 or value.treeGridState<0 or value.treeGridState>2 then return nil end
 if value.treeKnown~=(value.treeMilli>0)or value.treeKnown~=(value.treeState==1 or value.treeState==2)
  or value.treeClamped and not value.treeKnown or(value.treeGridState==1)~=(value.total==11 or value.total==13)then return nil end
 if not finite(value.farMilli)or value.farMilli%1~=0 or value.farMilli<0 or value.farMilli>10000
  or not finite(value.farState)or value.farState%1~=0 or value.farState<0 or value.farState>4
  or value.farKnown~=(value.farMilli>0)or value.farKnown~=(value.farState==1 or value.farState==2)
  or value.farClamped and not value.farKnown then return nil end
 local kind=value.limitKind or 0
 if not finite(kind)or kind%1~=0 or kind<0 or kind>3 or kind>0 and(not value.active or not value.limited)then return nil end
 local fields=string.format('%.0f %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d',sequence,value.active and 1 or 0,
  value.selected,value.requested,value.effective,value.grids,value.total,value.limited and 1 or 0,value.pending and 1 or 0,
  value.restoring and 1 or 0,value.cap,value.renderKnown and 1 or 0,value.renderMilli,value.renderState,value.renderClamped and 1 or 0,
  value.treeKnown and 1 or 0,value.treeMilli,value.treeState,value.treeClamped and 1 or 0,value.treeGridState,
  value.farKnown and 1 or 0,value.farMilli,value.farState,value.farClamped and 1 or 0)
 if kind>0 then return string.format('ZFPVWD5 %s %d %.0f\n',fields,kind,sequence)end
 return string.format('ZFPVWD4 %s %.0f\n',fields,sequence)
end
function M.publishFeedback(root,s,selected,now)
 if type(root)~='string'or not finite(now)then return false end
 if publisher.root~=root then publisher={root=root,sequence=0}end
 if publisher.nextAt and now>=publisher.lastAt and now<publisher.nextAt then return false end
 publisher.lastAt=now;publisher.nextAt=now+.5
 local value=M.feedback(s,selected);local sequence=publisher.sequence+1
 local packet=value and M.encodeFeedback(value,sequence);if not packet then return false end
 publisher.sequence=sequence
 local opened,file=pcall(io.open,root..'world-distance-status.txt','w');if not opened or not file then return false end
 local ok,written=pcall(file.write,file,packet);local closed,result=pcall(file.close,file)
 return ok and written~=nil and closed and result==true
end
-- Tree instance distance is independent of cell admission and r.ViewDistanceScale.
-- Trees also scales the fade-IN distances of distant tree impostors. Moving
-- that handoff out can hide impostors before the ordinary-tree cells load.
-- Keep that original handoff throughout essential coverage loading.
-- Runtime factors stay owned by streaming volumes. These
-- scalar receipts do not prove cells are resident or any tree was rendered.
-- Both journals share the existing pure range-debt fence.
local function treeReport(g,field,known,multiplier,state,clamped)
 local t=g[field]or{revision=0};g[field]=t
 if t.available~=known or t.multiplier~=multiplier or t.state~=state or t.clamped~=clamped then t.revision=t.revision+1 end
 t.available=known;t.multiplier=multiplier;t.state=state;t.clamped=clamped
 t.limited=state==2;t.pending=state==3;t.foreign=state==4
 return t
end
local function updateTrees(g,s,system,stage,allowIncrease,current,log,treeCVar,field,requestedStage,factorOverride,reserveIncrease)
 local function report(known,multiplier,state,clamped)return treeReport(g,field,known,multiplier,state,clamped)end
 if g.foreign[treeCVar]then return report(false,0,4,false)end
 local ok,actual=pcall(currentCall,current,system,'GetConsoleVariableFloatValue',treeCVar)
 if not current()then return end
 if not ok or not finite(actual)or actual<=0 then return report(false,0,g.original[treeCVar]and 3 or 0,false)end
 local original=g.original[treeCVar]
 if original then
  if close(actual,g.attempted[treeCVar])then g.last[treeCVar]=actual;g.attempted[treeCVar]=nil end
  if not close(actual,g.last[treeCVar])then
   g.original[treeCVar]=nil;g.last[treeCVar]=nil;g.attempted[treeCVar]=nil;g.foreign[treeCVar]=true
   log('Tree distance ownership released: '..treeCVar..' changed externally')
   return report(false,0,4,false)
  end
 end
 local baseline=original or actual
 if field=='trees'and not g.treeNearBaseline then g.treeNearBaseline=baseline end
 -- The current engine clamps the combined type/foliage factor at100. The old
 -- quality-preset ceiling2 was unrelated to this consumer's supported range.
 local factor=factorOverride or scales[stage+1];local target=baseline>100 and baseline or math.min(100,baseline*factor)
 local clamped=(requestedStage or stage)>stage or factor<scales[stage+1]-.000001 or factor>1 and target<baseline*factor-.000001
 -- A custom original above the engine bound is observed but never reduced
 -- or enlarged by an increasing world slider.
 if baseline>100 then return report(true,1,1,clamped)end
 if target>actual and not allowIncrease then return report(true,math.min(10,actual/baseline),2,clamped)end
 if not close(actual,target)then
  if target>actual and reserveIncrease and not reserveIncrease()then return report(true,math.min(10,actual/baseline),2,clamped)end
  g.original[treeCVar]=baseline;g.last[treeCVar]=actual;g.attempted[treeCVar]=target
  local written,why=pcall(function()
   currentCall(current,system,'ExecuteConsoleCommand',s.pc,treeCVar..' '..string.format('%.9g',target),s.pc)
   local value=currentCall(current,system,'GetConsoleVariableFloatValue',treeCVar);assert(close(value,target),'tree readback mismatch')
  end)
  if not current()then return end
  if not written then log('Tree distance pending: '..treeCVar..' / '..tostring(why));return report(false,0,3,clamped)end
  g.last[treeCVar]=target;g.attempted[treeCVar]=nil
  log('Tree distance: '..treeCVar..' '..baseline..' -> '..target..'; confirmed cell stage='..factor..'x; clamped='..tostring(clamped))
 end
 if stage==0 then g.original[treeCVar]=nil;g.last[treeCVar]=nil;g.attempted[treeCVar]=nil end
 return report(true,math.min(10,target/baseline),1,clamped)
end
-- Preserve the original Trees handoff: WP cell completion does not prove
-- that a large generated full-tree forest is ready. The release-style
-- route extends ground/billboards and retains native normal-tree coverage.
local areaClassPath='/Script/Engine.WorldPartitionStreamingSourceComponent'
local areaClassName='WorldPartitionStreamingSourceComponent'
local areaTransform={Translation={X=0,Y=0,Z=0},Rotation={X=0,Y=0,Z=0,W=1},Scale3D={X=1,Y=1,Z=1}}
local function areaRead(current,object,key)
 assert(current(),'tree area owner retired');local value=object[key]
 assert(current(),'tree area owner retired');return value
end
local function areaWrite(current,object,key,value)
 assert(current(),'tree area owner retired');object[key]=value
 assert(current(),'tree area owner retired')
end
local function areaElement(current,array,index)
 local value=areaRead(current,array,index)
 if type(value)=='userdata'then
  local kind=currentCall(current,value,'type')
  if kind=='RemoteUnrealParam'or kind=='LocalUnrealParam'then value=currentCall(current,value,'get')end
 end
 return value
end
local function areaAddress(current,object)
 assert(object and currentCall(current,object,'IsValid')==true,'tree area object unavailable')
 assert(currentCall(current,object,'HasAnyFlags',0x18030)==false,'tree area object is retiring')
 local address=currentCall(current,object,'GetAddress')
 assert(finite(address)and address>0,'tree area identity unavailable');return address
end
local function nativeClass(current,object,package,name)
 if not object or currentCall(current,object,'IsValid')~=true
  or currentCall(current,object,'HasAnyFlags',0x18030)~=false
  or currentCall(current,object,'IsAnyClass')~=true then return false end
 local full=currentCall(current,object,'GetFullName')
 local path=type(full)=='string'and(full:match('^%S+%s+(/Script/.*)$')or full)
 return path=='/Script/'..package..'.'..name or path=='/Script/'..package..':'..name
end
local function areaClass(s,current)
 local function attempt(fn)
  if not current()then return end
  local ok,value=pcall(fn)
  if current()and ok then return value end
 end
 for _,path in ipairs({areaClassPath,'/Script/Engine:'..areaClassName})do
  local class=attempt(function()
   assert(current(),'essential class lookup retired');local c=StaticFindObject(path)
   assert(current(),'essential class lookup retired')
   if nativeClass(current,c,'Engine',areaClassName)then return c end
  end)
  if class then return class,'exact global class'end
 end
 local class=attempt(function()
  assert(current(),'essential class discovery retired');local list=FindAllOf(areaClassName)
  assert(current(),'essential class discovery retired')
  if type(list)~='table'or #list>64 then return end
  local worldID=areaAddress(current,s.world)
  for _,component in ipairs(list)do
   if component and currentCall(current,component,'IsValid')==true
    and currentCall(current,component,'HasAnyFlags',0x18030)==false
    and areaAddress(current,currentCall(current,component,'GetWorld'))==worldID then
    local c=currentCall(current,component,'GetClass')
    if nativeClass(current,c,'Engine',areaClassName)then return c end
   end
  end
 end)
 if class then return class,'current-world component GetClass'end
 -- The installed loader can miss resident Engine UClasses by global path.
 -- Qualify the exact scoped overload from the camera's native Actor ancestor,
 -- Engine package and CoreUObject metaclass, as for the player double.
 class=attempt(function()
  local anchor=currentCall(current,s.camera,'GetClass');local seen={}
  for _=1,16 do
   if not anchor then return end
   local id=areaAddress(current,anchor);if seen[id]then return end;seen[id]=true
   if nativeClass(current,anchor,'Engine','Actor')then break end
   anchor=currentCall(current,anchor,'GetSuperStruct')
  end
  if not nativeClass(current,anchor,'Engine','Actor')then return end
  local package=currentCall(current,anchor,'GetOuter');local meta=currentCall(current,anchor,'GetClass')
  local packageClass=currentCall(current,package,'GetClass')
  local anchorID,packageID,metaID=areaAddress(current,anchor),areaAddress(current,package),areaAddress(current,meta)
  local function fresh()
   local full=currentCall(current,package,'GetFullName')
   local path=type(full)=='string'and(full:match('^%S+%s+(/Script/.*)$')or full)
   return areaAddress(current,anchor)==anchorID and nativeClass(current,anchor,'Engine','Actor')
    and areaAddress(current,package)==packageID and path=='/Script/Engine'
    and areaAddress(current,meta)==metaID and nativeClass(current,meta,'CoreUObject','Class')
    and nativeClass(current,packageClass,'CoreUObject','Package')
    and areaAddress(current,currentCall(current,anchor,'GetOuter'))==packageID
    and areaAddress(current,currentCall(current,anchor,'GetClass'))==metaID
    and areaAddress(current,currentCall(current,package,'GetClass'))==areaAddress(current,packageClass)
    and areaAddress(current,currentCall(current,packageClass,'GetClass'))==metaID
    and areaAddress(current,currentCall(current,meta,'GetClass'))==metaID
   end
  if not fresh()then return end
  assert(current(),'essential scoped class lookup retired');local c=StaticFindObject(meta,package,areaClassName,true)
  assert(current(),'essential scoped class lookup retired')
  if fresh()and nativeClass(current,c,'Engine',areaClassName)
   and areaAddress(current,currentCall(current,c,'GetOuter'))==packageID
   and areaAddress(current,currentCall(current,c,'GetClass'))==metaID then return c end
 end)
 if class then return class,'exact scoped Engine class'end
end
local function areaOwner(s,g,current)
 local a=assert(g.treeArea,'tree area lease missing')
 assert(s.camera and areaAddress(current,s.camera)==a.ownerID,'tree area camera changed')
 assert(areaAddress(current,s.world)==a.worldID,'tree area world changed')
 assert(areaAddress(current,currentCall(current,s.camera,'GetWorld'))==a.worldID,'tree area camera world changed')
 assert(areaAddress(current,a.object)==a.componentID,'tree area component changed')
 assert(currentCall(current,a.object,'GetFullName')==a.fullName,'tree area component identity changed')
 assert(areaAddress(current,currentCall(current,a.object,'GetOwner'))==a.ownerID,'tree area owner changed')
 return a
end
local function areaShape(current,component)
 local shapes=areaRead(current,component,'Shapes')
 assert(currentCall(current,shapes,'GetArrayNum')==1,'tree area shape count changed')
 return areaElement(current,shapes,1)
end
local function areaVerify(s,g,current)
 local a=areaOwner(s,g,current);local c=a.object
 assert(a.mode=='essential-coverage','legacy normal provider is not an essential coverage receipt')
 assert(areaRead(current,c,'TargetBehavior')==0 and areaRead(current,c,'TargetState')==1,'essential source target policy changed')
 local grids=areaRead(current,c,'TargetGrids')
 local expected=g.areaGrids or legacyCoverageGrids
 assert(currentCall(current,grids,'GetArrayNum')==#expected,'essential source target count changed')
 for i,name in ipairs(expected)do
  assert(currentCall(current,areaElement(current,grids,i),'ToString')==name,'essential source target grid changed')
 end
 local shape=areaShape(current,c)
 assert(areaRead(current,shape,'bUseGridLoadingRange')==true and areaRead(current,shape,'bIsSector')==false,'essential source must remain grid-scaled')
 assert(close(areaRead(current,shape,'Radius'),0)and close(areaRead(current,shape,'LoadingRangeScale'),1),'essential source shape changed')
 for _,key in ipairs({'Location','Rotation'})do
  local v=areaRead(current,shape,key)
  for _,axis in ipairs(key=='Location'and{'X','Y','Z'}or{'Pitch','Yaw','Roll'})do assert(close(areaRead(current,v,axis),0),'essential source offset changed')end
 end
 return a
end
local function queueArea(a)
 if not a or not a.componentID or not a.fullName then return end
 for _,old in ipairs(treeAreaDebt)do if old.componentID==a.componentID and old.fullName==a.fullName then return end end
 -- Pure identities only: no departed world, camera, component or binding.
 treeAreaDebt[#treeAreaDebt+1]={componentID=a.componentID,ownerID=a.ownerID,worldID=a.worldID,fullName=a.fullName}
end
detachTreeArea=function(g)
 queueArea(g.treeArea);g.treeArea=nil;g.treeAreaCounted=g.treeAreaRequired or nil
 g.treeGridState=g.treeAreaRequired and 1 or g.treeAreaPriorGridState or g.treeGridState
end
local function stopArea(s,g,current)
 local a=g.treeArea;if not a then return true end
 local ok=pcall(function()
  areaOwner(s,g,current)
  currentCall(current,a.object,'DisableStreamingSource')
  assert(currentCall(current,a.object,'IsStreamingSourceEnabled')==false,'tree area disable was not confirmed')
  currentCall(current,a.object,'K2_DestroyComponent',s.camera)
 end)
 if not current()then return false end
 if not ok then queueArea(a)end
 g.treeArea=nil;g.treeAreaCounted=g.treeAreaRequired or nil
 g.treeGridState=g.treeAreaRequired and 1 or g.treeAreaPriorGridState or g.treeGridState
 return ok
end
restoreTreeAreaDebt=function(log,current)
 local function live()return not current or current()end
 if not next(treeAreaDebt)then return true end
 local started=M.clock()
 local ok=pcall(function()
  assert(live(),'tree area recovery retired');local list=FindAllOf(areaClassName)or{}
  assert(live(),'tree area recovery retired');assert(#list<=64,'too many tree area components for bounded recovery')
  for index=#treeAreaDebt,1,-1 do
   if M.clock()-started>=M.BATCH_SECONDS then return end
   local debt=treeAreaDebt[index];local found=false
   for _,component in ipairs(list)do
    if currentCall(live,component,'IsValid')==true and currentCall(live,component,'HasAnyFlags',0x18030)==false and currentCall(live,component,'GetAddress')==debt.componentID then
     found=true
     -- Reused addresses or a different owner release this pure lease; they
     -- never authorize modifying the new component.
     if currentCall(live,component,'GetFullName')==debt.fullName then
      local owner=currentCall(live,component,'GetOwner')
      if areaAddress(live,owner)==debt.ownerID and areaAddress(live,currentCall(live,owner,'GetWorld'))==debt.worldID then
       currentCall(live,component,'DisableStreamingSource')
       assert(currentCall(live,component,'IsStreamingSourceEnabled')==false,'fresh tree area disable pending')
       currentCall(live,component,'K2_DestroyComponent',owner)
      end
     end
     break
    end
   end
   assert(live(),'tree area recovery retired')
   table.remove(treeAreaDebt,index)
   if log then log(found and'Tree area source recovered through fresh owner bindings'or'Tree area source already retired with its camera')end
  end
 end)
 return ok and not next(treeAreaDebt)
end
local function completionDiagnostic(g,a,complete,now,log)
 if not finite(now)then return end
 local d=a.completionDiagnostic
 if not d or d.stage~=a.stage or d.generation~=a.generation then
  a.completionDiagnostic={stage=a.stage,generation=a.generation,complete=complete,
   losses=0,regains=0,emittedLosses=0,emittedRegains=0,nextAt=now,lastAt=now,maxPending=0}
  return
 end
 if now<d.lastAt then return end
 d.lastAt=now
 if d.complete and not complete then d.losses=d.losses+1;d.pendingSince=now
 elseif not d.complete and complete then
  d.regains=d.regains+1;d.lastPending=d.pendingSince and now-d.pendingSince or 0
  d.maxPending=math.max(d.maxPending,d.lastPending);d.pendingSince=nil
 end
 d.complete=complete
 local pending=d.pendingSince and now-d.pendingSince or 0
 d.maxPending=math.max(d.maxPending,pending)
 if now>=d.nextAt and(d.losses>d.emittedLosses or d.regains>d.emittedRegains or d.pendingSince)then
  d.nextAt=now+5;d.emittedLosses=d.losses;d.emittedRegains=d.regains
  log(string.format('Essential WP completion observations: %s; stage=%gx; generation=%s; complete=%s; losses=%d; regains=%d; pending_s=%.3f; last_pending_s=%.3f; max_pending_s=%.3f; render readiness unverified',
   tostring(g.areaLabel or'legacy ground/foliage'),scales[a.stage+1],tostring(a.generation),tostring(complete),
   d.losses,d.regains,pending,d.lastPending or 0,d.maxPending))
 end
end
local function updateArea(s,g,stage,allowIncrease,current,log,now,sample,reserveIncrease)
 if stage==0 then return 0,not stopArea(s,g,current)end
 if not g.treeAreaRequired then return 0,false end
 if not g.treeArea then
  if g.treeAreaUnavailable or not allowIncrease then return 0,false end
  local lookupNow=finite(now)and now or M.clock()
  if g.treeClassRetryAt and lookupNow<g.treeClassRetryAt then return 0,true end
  if not s.camera or type(StaticFindObject)~='function'or FName==nil then
   g.treeAreaUnavailable=true;log('Essential WP provider unavailable: owned camera or public binding unavailable');return 0,false
  end
  local class,route=areaClass(s,current)
  if not current()then return 0,true end
  if not class then
   g.treeClassPending=true;g.treeClassRetryAt=lookupNow+1
   if not g.treeClassWarned then g.treeClassWarned=true;log('Essential WP class pending: no qualified native class; bounded lookup retry; optional geometry held')end
   return 0,true
  end
  g.treeClassPending=nil;g.treeClassRetryAt=nil
  if g.treeClassRoute~=route then g.treeClassRoute=route;log('Essential WP class resolved: '..route)end
  local ok,err=pcall(function()
   local worldID=areaAddress(current,s.world);local ownerID=areaAddress(current,s.camera)
   assert(areaAddress(current,currentCall(current,s.camera,'GetWorld'))==worldID,'essential source camera belongs to another world')
   assert(nativeClass(current,class,'Engine',areaClassName),'essential source component class unavailable')
   if exitRequested(s)or reserveIncrease and not reserveIncrease()then return end
   local component=currentCall(current,s.camera,'AddComponentByClass',class,false,areaTransform,true)
   g.treeArea={object=component,ownerID=ownerID,worldID=worldID,phase='configure',stage=stage,mode='essential-coverage',radius=0}
   local a=g.treeArea;a.componentID=areaAddress(current,component);a.fullName=currentCall(current,component,'GetFullName')
   assert(type(a.fullName)=='string'and #a.fullName>0 and #a.fullName<=1024,'essential source name unavailable')
   currentCall(current,component,'DisableStreamingSource')
  end)
  if not current()then return 0,true end
  if not ok then g.treeAreaUnavailable=true;log('Essential WP provider unavailable: '..tostring(err));stopArea(s,g,current);return 0,false end
  return 0,true
 end
 local a=g.treeArea
 local ok,err=pcall(function()
  areaOwner(s,g,current)
  if a.phase=='configure'then
   if not allowIncrease then return end
   local c=a.object;areaWrite(current,c,'TargetBehavior',0)
   local targets={}
   for i,name in ipairs(g.areaGrids or legacyCoverageGrids)do
    assert(current(),'essential source owner retired');targets[i]=FName(name);assert(current(),'essential source owner retired')
   end
   areaWrite(current,c,'TargetGrids',targets);areaWrite(current,c,'TargetState',1)
   areaWrite(current,c,'Shapes',{{bUseGridLoadingRange=true,LoadingRangeScale=1,Radius=0,bIsSector=false,SectorAngle=360,
    Location={X=0,Y=0,Z=0},Rotation={Pitch=0,Yaw=0,Roll=0}}})
   areaVerify(s,g,current);a.stage=stage;a.phase='register';return
  end
  if a.phase=='register'then
   if not allowIncrease then return end
   areaVerify(s,g,current)
   if exitRequested(s)or reserveIncrease and not reserveIncrease()then return end
   currentCall(current,s.camera,'FinishAddComponent',a.object,false,areaTransform);a.phase='enable'
  end
  if a.phase=='enable'then
   if not allowIncrease or exitRequested(s)or reserveIncrease and not reserveIncrease()then return end
   currentCall(current,a.object,'EnableStreamingSource')
   assert(currentCall(current,a.object,'IsStreamingSourceEnabled')==true,'essential source enable not confirmed')
   a.phase='loading';a.changedAt=now;a.changedSeq=sample and sample.seq;a.complete=false
   log('Essential WP source enabled: '..tostring(g.areaLabel or'legacy ground/foliage')..'; grid scale=1; waiting for scoped WP completion')
  end
  areaVerify(s,g,current)
  local attempt=g.coverageChangedAt or now or 0
  local sequence=g.coverageChangedSeq
  local generation=g.coverageGeneration or 0
  -- Named overrides drive this grid-scaled source. Every actual far load
  -- attempt invalidates its previous completion, including an ambiguous ACK.
  if a.stage~=stage or a.generation~=generation then
   a.stage=stage;a.complete=false;a.changedAt=attempt;a.changedSeq=sequence
   a.loadAttempt=attempt;a.loadSeq=sequence;a.generation=generation
   log('Essential WP source generation changed: '..tostring(g.areaLabel or'legacy ground/foliage')..'; stage='..scales[stage+1]..'x; per-grid CVar radii; completion pending')
   return
  end
  if finite(now)and finite(a.changedAt)and now>a.changedAt and sample and sample.known==true
   and finite(sample.observed)and sample.observed>a.changedAt
   and(not a.changedSeq or finite(sample.seq)and sample.seq~=a.changedSeq)then
   assert(currentCall(current,a.object,'IsStreamingSourceEnabled')==true,'essential source disabled externally')
   local complete=currentCall(current,a.object,'IsStreamingCompleted')
   assert(type(complete)=='boolean','essential source completion unavailable')
   if complete and not a.complete then log('Essential WP cells completed: '..tostring(g.areaLabel or'legacy ground/foliage')..'; stage='..scales[stage+1]..'x; Landscape/material/instance/GPU readiness unverified')end
   completionDiagnostic(g,a,complete,now,log)
   a.complete=complete;a.completionAt=now
  end
 end)
 if not current()then return 0,true end
 if not ok then
  log('Essential WP provider unavailable: '..tostring(err));a.complete=false
  -- Never rewrite a populated target/shape array after an ambiguous setup.
  updateTrees(g,s,g.system,0,false,current,log,treeCVar,'trees',0)
  if not current()then return 0,true end
  if g.original[treeCVar]~=nil then return 0,true end
  stopArea(s,g,current);g.treeAreaUnavailable=true;return 0,false
 end
 return a.complete and a.stage or 0,not a.complete
end
-- A completed optional ring remains spending even when its last range
-- command is older than the short allocation-attribution window. After a
-- fresh confirmed memory fallback, prefer a smaller optional plan on recovery.
-- This is a conservative budget policy, not proof of the pressure's origin.
-- It records only scalar ceilings; every actual reduction/loading gate below
-- keeps its existing current owner, source, object and memory authority.
local function learnOptionalMemoryBackoff(s,v,now,sample,log)
 local ramp,g=s.distanceRamp,s.worldDistance
 if not ramp or not g or g.coverageProtocol~=2 or exitRequested(s)
  or s.renderRestorePending or g.restoreFar or g.restoreWorld
  or planBackoff.worldID==nil or planBackoff.selection~=v
  or not finite(ramp.selection)or ramp.selection%1~=0 or ramp.selection<=0 or ramp.selection>v
  or g.selection~=ramp.selection or g.worldPending~=false
  or not finite(g.worldTotal)or g.worldTotal<1 or g.worldVerifiedCount~=g.worldTotal then return end
 if not finite(now)or type(sample)~='table'or sample.known~=true or sample.objectBudgetKnown~=true
  or sample.reusableKnown~=true or sample.capacityState~=1
  or not finite(sample.commit)or sample.commit<0 or not finite(sample.ram)or sample.ram<0
  or not finite(sample.used)or sample.used<0 or not finite(sample.maximum)or sample.maximum<65536 or sample.used>sample.maximum
  or sample.memoryFallback~=true
  or not(sample.memoryFallbackHard==true or sample.memoryFallbackHard==false and sample.memoryForecastConfirmed==true)
  or not finite(sample.seq)or sample.seq<1 or sample.seq%1~=0 or sample.seq>2^53
  or not finite(sample.observed)or sample.observed>now or now-sample.observed>1
  or not finite(sample.memoryPressureEpoch)or sample.memoryPressureEpoch<1
  or sample.memoryPressureEpoch%1~=0 or sample.memoryPressureEpoch>2^53
  or ramp.optionalMemoryFailureEpoch==sample.memoryPressureEpoch
  or not finite(ramp.lastWriteObserved)or sample.observed<=ramp.lastWriteObserved
  or not finite(ramp.lastWriteSeq)or sample.seq<=ramp.lastWriteSeq then return end
 local count=0
 for _,suffix in ipairs(g.names or names)do
  if not supportCaps[suffix]and not farGrids[suffix]then
   local key='wp.Runtime.LoadingRange'..suffix
   if not g.original or g.original[key]==nil or not g.attempted or g.attempted[key]~=nil
    or not g.foreign or g.foreign[key]or not g.applied or g.applied[key]~=ramp.selection
    or not g.baseline or not finite(g.baseline[key])or g.baseline[key]<=0
    or not g.last or not close(g.last[key],g.baseline[key]*scales[ramp.selection+1])then return end
   count=count+1
  end
 end
 if count~=g.worldTotal then return end
 local ceiling=math.max(0,ramp.selection-1)
 recordPlanFailure(ramp,ceiling,v,'optional')
 ramp.optionalMemoryFailureEpoch=sample.memoryPressureEpoch
 log('Optional geometry memory backoff: completed stage='..scales[ramp.selection+1]
  ..'x; recovery ceiling='..scales[ramp.planBackoff+1]..'x; memory epoch='..sample.memoryPressureEpoch
  ..'; reduction-only policy, pressure origin unproven')
end
function M.update(s,system,v,log,now,limited,sample,critical,ownerCurrent)
 if not scales[v+1] then return end
 local updateStarted=M.clock()
 local function ownerLive()return not s.renderDistanceRetired and(not ownerCurrent or ownerCurrent())end
 if not ownerLive()then return nil,'owner_retired'end
 local worldID=s.ownerContext and s.ownerContext.worldID or s.forestBudgetWorldID
 if not(finite(worldID)and worldID>0 or type(worldID)=='string'and #worldID>0 and #worldID<=512)then worldID=nil end
 if worldID==nil then
  local ok,value=pcall(currentCall,ownerLive,s.world,'GetAddress')
  if not ownerLive()then return nil,'owner_retired'end
  if ok and(finite(value)and value>0 or type(value)=='string'and #value>0 and #value<=512)then
   worldID=value;s.forestBudgetWorldID=value
  end
 end
 local changed=planBackoff.selection~=v or planBackoff.worldID~=worldID
 if changed or s.forestBudgetSelection~=v then
  if s.forestBudgetSelection~=nil or changed then
   for _,field in ipairs({'distanceRamp','supportDistanceRamp'})do
    local other=s[field]
    if other and other.planBackoff~=nil then
     other.planBackoff=nil;other.planBackoffSelection=nil;other.softCeiling=nil
     other.softPressureEpoch=nil;other.softPressureKind=nil;other.softPressureAt=nil
     resetSoftRecovery(other)
    end
   end
  end
  s.forestBudgetSelection=v
 end
 if changed then planBackoff={worldID=worldID,selection=v}end
 s.rangeRecoveryPending=nil
 if M.hasRangeDebt()and not M.restoreRangesFresh(system,s.pc,log,ownerLive)then
  if not ownerLive()then return nil,'owner_retired'end
  local known=type(sample)=='table'and sample.known==true and finite(sample.observed)
   and finite(now)and sample.observed<=now and now-sample.observed<=1
   and finite(sample.used)and sample.used>=0 and finite(sample.maximum)and sample.maximum>=65536 and sample.used<=sample.maximum
   and finite(sample.commit)and sample.commit>=0 and finite(sample.ram)and sample.ram>=0
  local retirement=critical or exitRequested(s)or not known or sample.objectFallbackHard==true
   or sample.memoryFallback==true and sample.memoryFallbackHard~=false or sample.commit<M.STREAMING_RESERVE_MB
   or sample.ram==0 or sample.maximum-claimed(sample)<M.STREAMING_SLOT_RESERVE
   or claimed(sample)>=sample.maximum*.97
  if retirement and s.worldDistance then
   M.restore(s,log,ownerLive)
   if not ownerLive()then return nil,'owner_retired'end
  end
  if not s.worldDistance then return status(s,v,0,true)end
  -- A departed/ambiguous peer fences ALL admission, not the currently known
  -- owner's forecast reductions, hard retirement or read-only validation.
  s.rangeRecoveryPending=true
 end
 -- A prior normal-forest lease must retire through its old typed journal.
 -- Restore the exact near scalar before stopping that provider or any grids.
 if s.worldDistance and s.worldDistance.coverageProtocol~=2 then
  M.restore(s,log,ownerLive)
  if not ownerLive()then return nil,'owner_retired'end
  if s.worldDistance or M.hasRangeDebt()then return status(s,v,0,true,s.worldDistance)end
 end
 local render,renderReason=M.updateRender(s,system,v,log,now,sample,critical,ownerLive,true)
 if renderReason=='owner_retired'or not ownerLive()then return nil,'owner_retired'end
 -- A legacy selected-times-renderer lease (including ambiguous setter debt)
 -- must close before another essential stage or coherent completion can run.
 -- Restoration is a reduction: stale/critical resource samples cannot block it.
 s.renderRestorePending=render and render.pending==true or false
 if s.renderRestorePending and not s.worldDistance then
  if s.farDistanceInfo then s.farDistanceInfo.pending=true end
  local admitted=s.distanceRamp and s.distanceRamp.selection or 0
  return status(s,v,admitted,false,s.worldDistance)
 end
 local selected=v
 local sequenced=type(now)=='number'and type(sample)=='table'and finite(sample.seq)
 local farV=v
 if sequenced then
  learnOptionalMemoryBackoff(s,selected,now,sample,log)
  farV=nativeStage(s,selected,now,sample,critical,log,true)
  v=nativeStage(s,selected,now,sample,critical,log);limited=s.distanceRamp.limited
 elseif type(now)=='number'then v=staged(s,v,now,limited,sample,log);limited=s.distanceRamp.limited end
 if not sequenced then farV=v end
 if s.renderRestorePending and not sequenced then v=0;farV=0 end
 local ramp=s.distanceRamp
 local farRamp=s.farDistanceRamp
 local function canApply(r)return r and(r.canApply==nil and r.canIncrease or r.canApply)==true end
 if not s.worldDistance then
  if v==0 and farV==0 then return status(s,selected,v,limited)end
  s.worldDistance={original={},last={},attempted={},foreign={},applied={},errors={},selection=-1,system=system,ranges={},discoveries=0,coverageProtocol=2,
   areaGrids=coverageGrids,areaLabel='BakedFoliageGrid-only forest'}
 end
 local g=s.worldDistance
 local function current()return ownerLive()and s.worldDistance==g end
 local function guard()assert(current(),'world distance owner retired')end
 g.last=g.last or{};g.attempted=g.attempted or{};g.foreign=g.foreign or{};g.farUnavailable=g.farUnavailable or{};g.rowReceipts=g.rowReceipts or{}
 if not g.support then g.support={original={},last={},attempted={},foreign={},rowUnavailable={},areaGrids=supportGrids,
  areaLabel='bounded ground/authored support',system=system}end
 local support=g.support
 local supportRamp=s.supportDistanceRamp or{selection=0};s.supportDistanceRamp=supportRamp
 if planBackoff.selection==selected and finite(planBackoff.support)then
  supportRamp.planBackoff=planBackoff.support;supportRamp.planBackoffSelection=selected
  supportRamp.softCeiling=math.min(supportRamp.softCeiling or planBackoff.support,planBackoff.support)
  local recovery=planBackoff.supportRecovery
  if not supportRamp.softPressureAt and recovery then
   supportRamp.softPressureAt=recovery.at;supportRamp.softPressureEpoch=recovery.epoch;supportRamp.softPressureKind=recovery.kind
  end
 end
 local supportHard=sequenced and farRamp.nativeValid and(sample.maximum-claimed(sample)<M.STREAMING_SLOT_RESERVE
  or sample.objectFallback==true and sample.objectFallbackHard~=false)
 if supportHard and not supportRamp.hardPressureActive and supportRamp.selection>0 then
  local attempted=supportRamp.lastAttemptedLoadAt or supportRamp.lastWriteObserved
  local other=math.max(farRamp.lastAttemptedLoadAt or -math.huge,ramp.lastAttemptedLoadAt or -math.huge)
  if finite(attempted)and attempted>=other and now>=attempted and now-attempted<=10 then
   supportRamp.objectCeiling=math.min(supportRamp.objectCeiling or 5,math.max(0,supportRamp.selection-1))
  end
 end
 supportRamp.hardPressureActive=supportHard==true
 local desiredSupport=math.min(farV,5,supportRamp.objectCeiling or 5)
 local supportAllowed=not sequenced or farRamp.resourceAllowed==true
 local supportBudgetAllowed=supportAllowed
 local farInfo=s.farDistanceInfo
 local forestTargetReady=farV==selected and farInfo and farInfo.confirmedSelection==selected and not farInfo.pending
  and g.distantTrees and g.distantTrees.available and close(g.distantTrees.multiplier,scales[selected+1])
 supportAllowed=supportAllowed and forestTargetReady
 supportAllowed=supportAllowed and not M.hasRangeDebt()and not g.restoreFar and not g.restoreWorld
  and not support.treeAreaUnavailable and not next(support.rowUnavailable)and not exitRequested(s)
 if sequenced then
  -- A later forecast episode can arrive while the already reduced support
  -- has nothing left to shed. Refresh its scalar cooldown/epoch; retaining
  -- the first episode forever would make recovery impossible after it ends.
  if supportRamp.planBackoffSelection==selected and finite(supportRamp.planBackoff)
   and softSampleFresh(sample,now)and sample.reusableKnown==true and sample.capacityState==1 then
   local kind,epoch
   if sample.objectFallback==true and sample.objectFallbackHard==false and sample.memoryFallback~=true then
    kind,epoch='object',sample.objectPressureEpoch
   elseif sample.memoryFallback==true and sample.memoryFallbackHard==false and sample.objectFallback~=true then
    kind,epoch='memory',sample.memoryPressureEpoch
   end
   if kind and finite(epoch)and(epoch>(supportRamp.softPressureEpoch or 0)or kind~=supportRamp.softPressureKind)then
    recordSoftPressure(supportRamp,math.min(supportRamp.softCeiling or supportRamp.planBackoff,supportRamp.planBackoff),sample,now,kind,selected,'support')
   end
  end
  -- Movement can briefly make a proved unchanged cohort pending. Accumulate
  -- only financial observations across that interval; completedRetryPlan
  -- still requires both current providers to be coherent before any grant.
  local retryBudget=supportBudgetAllowed and farV==selected and farInfo and farInfo.confirmedSelection==selected
  local softCap=softRetryCap(s,supportRamp,5,now,sample,claimed(sample),retryBudget==true,critical,true)
  if softCap~=nil then desiredSupport=math.min(desiredSupport,softCap)end
 end
 if desiredSupport<supportRamp.selection then supportRamp.selection=desiredSupport
 elseif desiredSupport>supportRamp.selection and supportAllowed then
  local info=s.supportDistanceInfo
  local closed=supportRamp.selection==0 or info and info.selection==supportRamp.selection and not info.pending
  local attempt=math.max(supportRamp.lastAttemptedLoadAt or -math.huge,supportRamp.lastWriteObserved or -math.huge)
  local fresh=not sequenced or not supportRamp.lastWriteSeq or sample.seq~=supportRamp.lastWriteSeq
   and sample.observed>=attempt+.25 and now-sample.observed<=1
  local nextStage=supportRamp.selection+1
  local large=scales[nextStage+1]/scales[supportRamp.selection+1]>1.5
  if closed and fresh and(not large or largeAttemptReady(s,supportRamp,sample,claimed(sample),attempt))then
   supportRamp.selection=nextStage;supportRamp.completedAt=nil
  end
 end
 supportRamp.canApply=supportAllowed;supportRamp.canIncrease=supportAllowed
 local supportV=supportRamp.selection
 keepSupportTreeBridge(s,g,farV,supportV,sample,critical,now)
 if g.supportBackoffIntent and not supportBackoffContext(s,g,g.supportBackoffIntent,farV,supportV,sample,critical,now)then
  g.supportBackoffIntent=nil
 end
 if g.selection==v and g.farSelection==farV and g.supportSelection==supportV
  and(type(now)~='number'or now<(g.nextCheck or 0))then return status(s,selected,v,limited,g)end
 local selectionChanged=g.selection~=v
 local farReduced=farV<(g.farSelection or 0)
 if v==0 and(g.selection or 0)>0 then g.restoreWorld=true end
 if farV==0 and(g.farSelection or 0)>0 then g.restoreFar=true end
 if selectionChanged then
  for _,suffix in ipairs(g.names or names)do if not farGrids[suffix]and not supportCaps[suffix]then
   local name='wp.Runtime.LoadingRange'..suffix;g.applied[name]=nil;g.rowReceipts[name]=nil
  end end
 end
 if g.supportSelection~=supportV then
  support.supportReady=nil;support.supportWorld=nil
  for _,suffix in ipairs(supportGrids)do local name='wp.Runtime.LoadingRange'..suffix;g.applied[name]=nil;g.rowReceipts[name]=nil end
  g.rowCursor=1
 end
 if g.farSelection~=farV then
  for suffix in pairs(farGrids)do local name='wp.Runtime.LoadingRange'..suffix;g.applied[name]=nil;g.rowReceipts[name]=nil end
  g.rowCursor=1
 end
 if g.userSelection~=selected then g.userSelection=selected;if g.needDiscovery then g.discoveries=0 end end
 g.selection=v;g.farSelection=farV;g.supportSelection=supportV;g.nextCheck=type(now)=='number'and now+(sequenced and .1 or 2)or 0
 if (v>0 or farV>0)and g.discoveries<4 and(g.discoveries==0 or g.needDiscovery)then
  local ranges=gridRanges(s,log,current,g,system)
  if not current()then return nil,'owner_retired'end
  for name,value in pairs(ranges)do if not g.ranges[name]then g.ranges[name]=value end end
  g.discoveries=g.discoveries+1
 end
 if not g.primaryGridChecked and g.ranges[primaryGrids[1]:lower()]and g.ranges[primaryGrids[2]:lower()]then
  local supported=true
  for _,name in ipairs(primaryGrids)do
   local baseline=g.ranges[name:lower()]
   local ok,value=false,nil
   if finite(baseline)and baseline>0 and baseline<10000000 then ok,value=pcall(currentCall,current,system,'GetConsoleVariableFloatValue','wp.Runtime.LoadingRange'..name)end
   if not current()then return nil,'owner_retired'end
   if not ok or not finite(value)or not(value==-1 or value>0 and value<10000000)then supported=false;break end
  end
  g.primaryGridChecked=true
  if supported then
   if not g.names then g.names={};for _,name in ipairs(names)do g.names[#g.names+1]=name end end
   for _,name in ipairs(primaryGrids)do g.names[#g.names+1]=name end
   log('World primary geometry grids supported: MainGrid and HLOD_MainGrid')
  else log('World primary geometry pair unavailable; keeping the existing geometry grids')end
 end
 -- New sessions never expand the full normal-tree grid. A Baked-only forest
 -- source and an independently capped four-grid support source own separate
 -- completions. Neither source rewrites its populated target/shape arrays.
 local coverageReady=true
 for _,name in ipairs(coverageGrids)do
  local baseline=g.ranges[name:lower()]
  if not finite(baseline)or baseline<=0 or baseline>=10000000 then coverageReady=false end
 end
 g.treeAreaRequired=coverageReady;g.treeAreaCounted=coverageReady or g.treeArea~=nil
 g.treeGridState=coverageReady and 1 or 0
 local supportReady=true
 for _,name in ipairs(supportGrids)do
  local baseline=g.ranges[name:lower()]
  if not finite(baseline)or baseline<=0 or baseline>=10000000 then supportReady=false end
 end
 support.treeAreaRequired=supportReady;support.treeAreaCounted=supportReady or support.treeArea~=nil
 g.treeAreaCounted=g.treeAreaCounted or support.treeAreaCounted
 g.treeGridState=g.treeAreaCounted and 1 or 0
 if g.original[treeCVar]~=nil then
  updateTrees(g,s,system,0,false,current,log,treeCVar,'trees',0)
  if not current()then return nil,'owner_retired'end
  if g.original[treeCVar]~=nil then g.pending=true;return status(s,selected,v,limited,g)end
 end
 if farReduced then
  updateTrees(g,s,system,farV,false,current,log,distantTreeCVar,'distantTrees',selected)
  if not current()then return nil,'owner_retired'end
  g.distantWorkStage=farV
 end
 local changed,calls,started=0,0,updateStarted
 g.pending=false;g.needDiscovery=false
 -- Mandatory owner/render/grid validation precedes the fair work cursor.
 -- Its cost must not consume the entire optional work slice before any phase
 -- can run. Keep started unchanged: mutation freshness includes that cost.
 local sliceStarted=M.clock()
 local function budget()return M.clock()-sliceStarted<M.BATCH_SECONDS end
 local phaseAdmitted=false
 local function reserveIncrease(writerRamp,lane)
  guard()
  -- A phase is one bounded transaction: its required getter/validation can
  -- exceed the soft slice. Recheck authority at mutation without starving
  -- that same transaction forever after every slow validation read.
  if not phaseAdmitted or exitRequested(s)or M.hasRangeDebt()or not support.treeAreaRequired
   or support.treeAreaUnavailable or next(support.rowUnavailable)then return false end
  local attemptNow=finite(now)and now+math.max(0,M.clock()-started)or now
  if sequenced and(not canApply(writerRamp)or g.restoreFar or g.restoreWorld
   or sample.known~=true or not finite(sample.observed)or attemptNow-sample.observed>1
   or sample.objectFallback==true or sample.memoryFallback==true or sample.objectIncreaseLimited==true
   or g.increaseSeq==sample.seq and g.increaseLane~=lane)then return false end
  if sequenced then
   writerRamp.lastWriteSeq=sample.seq;writerRamp.lastWriteObserved=sample.observed;writerRamp.lastAttemptedLoadAt=attemptNow
   g.increaseSeq=sample.seq;g.increaseLane=lane
  end
  return true
 end
 local function markFarMutation()
  g.coverageGeneration=(g.coverageGeneration or 0)+1
  g.coverageChangedAt=finite(now)and now+math.max(0,M.clock()-started)or 0
  g.coverageChangedSeq=sample and sample.seq
 end
 local function reserveFarIncrease()
  if not reserveIncrease(farRamp,'far')then return false end
  markFarMutation();return true
 end
 local function markSupportMutation()
  support.coverageGeneration=(support.coverageGeneration or 0)+1
  support.coverageChangedAt=finite(now)and now+math.max(0,M.clock()-started)or 0
  support.coverageChangedSeq=sample and sample.seq
 end
 local function reserveSupportIncrease()
  if not reserveIncrease(supportRamp,'ground')then return false end
  markSupportMutation();return true
 end
 local function workArea()
  if not(g.treeAreaRequired or g.treeArea)then return end
  local allow=(not sequenced or canApply(farRamp))and phaseAdmitted and not M.hasRangeDebt()
   and not support.treeAreaUnavailable and not next(support.rowUnavailable)
  local _,pending=updateArea(s,g,farV,allow,current,log,now,sample,reserveFarIncrease)
  if current()then g.treeAreaPending=pending end
 end
 local function workSupport()
  if not(support.treeAreaRequired or support.treeArea)then return end
  local allow=(not sequenced or canApply(supportRamp))and phaseAdmitted and not M.hasRangeDebt()
  local _,pending=updateArea(s,support,supportV,allow,current,log,now,sample,reserveSupportIncrease)
  if current()then support.treeAreaPending=pending end
 end
 -- Handoff reduction above is indivisible safety work. Never put a provider
 -- shrink/stop behind a cursor or optional allocation work.
 local reducingArea=g.treeArea and farV==0
 if reducingArea then workArea();if not current()then return nil,'owner_retired'end end
 local reducingSupport=support.treeArea and supportV==0
 if reducingSupport then workSupport();if not current()then return nil,'owner_retired'end end
 local ordered={}
 for _,suffix in ipairs(g.names or names)do if farGrids[suffix]then ordered[#ordered+1]=suffix end end
 for _,suffix in ipairs(g.names or names)do if not farGrids[suffix]then ordered[#ordered+1]=suffix end end
 local function workRows()
  -- Every entered getter transaction advances the cursor, including an
  -- unchanged read. A slow unchanged sweep cannot starve another phase.
  for _=1,#ordered do
   if not budget()then break end
   local index=g.rowCursor or 1;if index>#ordered then index=1 end
   local suffix=ordered[index];g.rowCursor=index%#ordered+1
   if not current()then return end
  local name='wp.Runtime.LoadingRange'..suffix
  local isFar=farGrids[suffix]==true
  local isSupport=supportCaps[suffix]~=nil
  local target=rowStage(g,suffix,v,farV)
  local writerRamp=isFar and farRamp or isSupport and supportRamp or ramp
  local lane=isFar and'far'or isSupport and'ground'or'world'
  local ok,err=pcall(function()
   g.rowReceipts[name]=nil
   if g.foreign[name]then
    if g.supportBackoffIntent and g.supportBackoffIntent.rows[suffix]then g.supportBackoffIntent=nil end
    if isFar then g.farUnavailable[suffix]=true end
    if target>0 then g.pending=true end;return
   end
   if target==0 and g.original[name]==nil and not isSupport then g.applied[name]=nil;return end
   guard();local actual=system:GetConsoleVariableFloatValue(name);calls=calls+1;guard()
   assert(finite(actual),'invalid baseline')
   local original=g.original[name]
   if original~=nil and not close(actual,g.last[name])and not close(actual,g.attempted[name])then
    if g.supportBackoffIntent and g.supportBackoffIntent.rows[suffix]then g.supportBackoffIntent=nil end
    if close(actual,original)then g.original[name]=nil;g.last[name]=nil;g.attempted[name]=nil;g.foreign[name]=true;g.applied[name]=nil;if isFar then g.farUnavailable[suffix]=true end
     if target>0 then g.pending=true end;log('World geometry ownership released: '..name..' reset to original externally');return
    else g.original[name]=nil;g.last[name]=nil;g.attempted[name]=nil;g.foreign[name]=true;g.applied[name]=nil;if isFar then g.farUnavailable[suffix]=true end
     g.pending=target>0;log('World geometry ownership released: '..name..' changed externally');return end
   end
   original=g.original[name]
   if(isFar or isSupport)and not(actual==-1 or actual>0)then
    if isFar then g.farUnavailable[suffix]=true else support.rowUnavailable[suffix]=true end
    g.pending=target>0;g.applied[name]=nil;return
   end
   if isFar then g.farUnavailable[suffix]=nil end
   if isSupport then support.rowUnavailable[suffix]=nil end
   if original==nil then
    if target==0 then
     support.nativeValues=support.nativeValues or{}
     local old=support.nativeValues[suffix]
     if old~=nil and not close(old,actual)then
      support.coverageGeneration=(support.coverageGeneration or 0)+1
      support.supportReady=nil;support.supportWorld=nil
      for _,other in ipairs(supportGrids)do g.rowReceipts['wp.Runtime.LoadingRange'..other]=nil end
     end
     support.nativeValues[suffix]=actual
     g.rowReceipts[name]={stage=0,value=actual,seq=sample and sample.seq,observed=sample and sample.observed}
     return
    end
    local baseline=actual>0 and actual or g.ranges[suffix:lower()]
    if not finite(baseline)or baseline<=0 or baseline>=10000000 then
     g.needDiscovery=true;if isFar then g.farUnavailable[suffix]=true elseif isSupport then support.rowUnavailable[suffix]=true end
    end
    assert(finite(baseline)and baseline>0 and baseline<10000000,'grid baseline unavailable for '..suffix)
    g.original[name]=actual;g.baseline=g.baseline or{};g.baseline[name]=baseline;g.last[name]=actual;original=actual
   end
   local wanted=target==0 and original or g.baseline[name]*scales[target+1]
   if not close(actual,wanted)then
    local increasing=target>0 and(actual<=0 or wanted>actual)
    if increasing and writerRamp and not canApply(writerRamp)then g.pending=true;g.applied[name]=nil;return end
    -- One publication cannot finance two independently increasing families.
    -- Each coherent family may finish its own bounded writes on that sample.
    if increasing and sequenced and g.increaseSeq==sample.seq and g.increaseLane~=lane then
     g.pending=true;g.applied[name]=nil;return
    end
    if increasing and not reserveIncrease(writerRamp,lane)then g.pending=true;g.applied[name]=nil;return end
    g.attempted[name]=wanted -- Persist before any callback or ambiguous readback.
    if isFar then markFarMutation()elseif isSupport then markSupportMutation()end
    guard()
    local intent=g.supportBackoffIntent;local held=intent and intent.rows[suffix]
    if held and target==4 and wanted<actual and close(actual,held.value)
     and original==held.original and g.baseline[name]==held.baseline and not g.foreign[name]
     and supportBackoffContext(s,g,intent,farV,supportV,sample,critical,now)then
     -- Only the actual owned row contraction, immediately before its guarded
     -- mutation, learns a durable budget step. Ambiguous mutation stays conservative.
     recordPlanFailure(supportRamp,4,6,'support');g.supportBackoffIntent=nil
    end
    system:ExecuteConsoleCommand(s.pc,name..' '..string.format('%.9g',wanted),s.pc);calls=calls+1;guard()
    local readback=system:GetConsoleVariableFloatValue(name);calls=calls+1;guard()
    assert(close(readback,wanted),'readback mismatch: '..tostring(readback))
    g.last[name]=wanted;g.attempted[name]=nil;changed=changed+1
   end
   g.applied[name]=target;g.errors[name]=nil
   g.rowReceipts[name]={stage=target,value=wanted,seq=sample and sample.seq,observed=sample and sample.observed}
   if target==0 then g.original[name]=nil;g.last[name]=nil;g.attempted[name]=nil;g.applied[name]=nil end
  end)
  if not current()then return nil,'owner_retired'end
  if not ok then
   g.pending=true;g.applied[name]=nil;local message=tostring(err)
   if isSupport then support.rowUnavailable[suffix]=true end
   if isSupport then support.supportReady=nil;support.supportWorld=nil end
   if g.errors[name]~=message then log('World distance pending: '..name..' / '..message);g.errors[name]=message end
  end
  end
 end
 local farConfirmed,farStage
 local function refreshReceipts()
  local worldCount,worldTotal,farCount,farTotal,groundCount,groundTotal=0,0,0,0,0,0
  local postFar,postGround=true,true
  local lastFar=sequenced and math.max(farRamp.lastWriteObserved or now,farRamp.lastAttemptedLoadAt or now)or 0
  local lastGround=sequenced and math.max(supportRamp.lastWriteObserved or now,supportRamp.lastAttemptedLoadAt or now)or 0
  local groundUnavailable=not support.treeAreaRequired or support.treeAreaUnavailable==true
  for _,suffix in ipairs(g.names or names)do
   local name='wp.Runtime.LoadingRange'..suffix;local target=rowStage(g,suffix,v,farV)
   local acknowledged=target>0 and g.applied[name]==target or target==0 and g.original[name]==nil and not g.foreign[name]
   local isFar=farGrids[suffix];local isSupport=supportCaps[suffix]~=nil
   local receipt=g.rowReceipts[name]
   if isSupport and target==0 then
    acknowledged=acknowledged and receipt and receipt.stage==0 and finite(receipt.observed)
     and finite(now)and receipt.observed<=now and now-receipt.observed<=1
   end
   if isFar or isSupport then
    if isFar then farTotal=farTotal+1;if acknowledged then farCount=farCount+1 end
    else groundTotal=groundTotal+1;if acknowledged then groundCount=groundCount+1 end end
    local writer=isFar and farRamp or supportRamp
    local last=isFar and lastFar or lastGround
    local post=target==0 or not sequenced or receipt and receipt.stage==target and finite(receipt.seq)
     and receipt.seq~=writer.lastWriteSeq and finite(receipt.observed)and receipt.observed-last>=.2
     and g.baseline and close(receipt.value,g.baseline[name]*scales[target+1])
    if isFar then postFar=postFar and post else postGround=postGround and post end
    if isSupport and(g.foreign[name]or support.rowUnavailable and support.rowUnavailable[suffix])then groundUnavailable=true end
   else worldTotal=worldTotal+1;if acknowledged then worldCount=worldCount+1 end end
  end
  g.worldVerifiedCount=worldCount;g.worldTotal=worldTotal;g.worldPending=worldCount~=worldTotal
  local a=g.treeArea;local areaPending=g.treeAreaPending==true
  local forestCounted=g.treeAreaRequired or a~=nil
  if forestCounted then
   farTotal=farTotal+1
   if farV==0 and not a and not areaPending or coverageComplete(g,farV)then farCount=farCount+1 end
  end
  local info=s.farDistanceInfo or{};s.farDistanceInfo=info
  info.selection=farV;info.verifiedCount=farCount;info.total=farTotal
  info.available=not next(g.farUnavailable)and g.treeAreaRequired and not g.treeAreaUnavailable
  farConfirmed=farCount==farTotal and postFar
  info.pending=farV>0 and info.available and not farConfirmed
  if farConfirmed then
   g.lastFarSelection=farV;info.confirmedSelection=farV
   g.confirmedFarArea=a;g.confirmedFarGeneration=g.coverageGeneration;g.confirmedFarStage=farV
  end
  farStage=math.min(farV,g.lastFarSelection or 0)
  if g.distantTrees and(g.distantTrees.pending or g.distantTrees.limited)or g.trees and(g.trees.pending or g.trees.limited)then info.pending=true end
  if farV>0 and info.available and(g.nearWorkStage~=farV or g.distantWorkStage~=farV
   or g.nearWorkRadius~=(a and a.radius or 0)or g.nearWorkComplete~=(a and a.complete==true or false))then info.pending=true end
  local groundArea=support.treeArea;local groundPending=support.treeAreaPending==true
  if support.treeAreaCounted then
   groundTotal=groundTotal+1
   if supportV==0 and not groundArea and not groundPending or coverageComplete(support,supportV)then groundCount=groundCount+1 end
  end
  local groundInfo=s.supportDistanceInfo or{};s.supportDistanceInfo=groundInfo
  groundInfo.selection=supportV;groundInfo.verifiedCount=groundCount;groundInfo.total=groundTotal
  groundInfo.available=not groundUnavailable
  groundInfo.pending=not groundInfo.available or groundCount~=groundTotal or not postGround
  if not groundInfo.pending then
   groundInfo.confirmedSelection=supportV
   support.confirmedFarArea=groundArea;support.confirmedFarGeneration=support.coverageGeneration;support.confirmedFarStage=supportV
  end
  support.supportReady=supportV==0 and not groundInfo.pending and not groundArea and not groundPending
  support.supportWorld=support.supportReady and s.world or nil
  g.sourcesCoherent=(farV==0 and not a and not areaPending or farConfirmed)
   and(supportV==0 and not groundArea and not groundPending or not groundInfo.pending)
  local farOwed=a~=nil or areaPending or g.original[treeCVar]~=nil or g.original[distantTreeCVar]~=nil
  local worldOwed=false
  for _,suffix in ipairs(g.names or names)do
   if g.original['wp.Runtime.LoadingRange'..suffix]~=nil then
    if farGrids[suffix]then farOwed=true elseif not supportCaps[suffix]then worldOwed=true end
   end
  end
  if not farOwed then g.restoreFar=nil end;if not worldOwed then g.restoreWorld=nil end
  g.pending=g.worldPending or info.pending or groundInfo.pending or areaPending or groundPending
   or g.restoreFar==true or g.restoreWorld==true
  summarize(g,v,farV)
 end
 local function workNear()
  local a=g.treeArea
  updateTrees(g,s,system,0,false,current,log,treeCVar,'trees',0,1)
  if current()then g.nearWorkStage=farV;g.nearWorkRadius=0;g.nearWorkComplete=a and a.complete==true or false end
 end
 local function workDistant()
  updateTrees(g,s,system,farStage,canApply(farRamp)or not sequenced,current,log,distantTreeCVar,'distantTrees',selected,nil,reserveFarIncrease)
  if current()then g.distantWorkStage=farStage end
 end
 local factorNames={'fg.CullDistanceScale','fg.CullDistanceScale.Runtime','fg.CullDistanceScale.Trees',
  'fg.CullDistanceScale.DistantTrees','fg.CullDistanceScale.DistantTrees.Runtime','fg.CullDistanceScale.DistantFoliage',
  'fg.CullDistanceScale.DistantFoliage.Runtime','fg.DensityScale.DistantTrees'}
 local function workDiagnostic()
  if not farConfirmed or farV<=0 or not finite(now)or g.factorObservedAt and now<g.factorObservedAt then return end
  local stageChanged=g.factorStage~=farV
  if stageChanged and g.nextFactorChangeAt and now<g.nextFactorChangeAt
   or not stageChanged and g.nextFactorAt and now<g.nextFactorAt then return end
  local d=g.factorDiagnostic
  if not d or d.stage~=farV then d={stage=farV,index=1,readings={}};g.factorDiagnostic=d end
  -- Diagnostic reads are incremental and grant no admission authority.
  while d.index<=#factorNames and budget()do
   local name=factorNames[d.index]
   local ok,value=pcall(currentCall,current,system,'GetConsoleVariableFloatValue',name)
   if not current()then return end
   d.readings[#d.readings+1]=name..'='..(ok and finite(value)and tostring(value)or'unavailable');d.index=d.index+1
  end
  if d.index>#factorNames then
   g.factorStage=farV;g.factorObservedAt=now;g.nextFactorChangeAt=now+1;g.nextFactorAt=now+10;g.factorDiagnostic=nil
   local a=g.treeArea
   log('Essential ground/foliage readbacks (incremental, not render completion): source stage='..tostring(a and scales[a.stage+1]or 1)
    ..'; scoped WP complete='..tostring(a and a.complete==true or false)
    ..'; ground stage='..tostring(scales[supportV+1])..'x; ground scoped WP complete='..tostring(support.treeArea and support.treeArea.complete==true or false)
    ..'; full Terrain request_m='..tostring(finite(g.last['wp.Runtime.LoadingRangeTerrain'])and g.last['wp.Runtime.LoadingRangeTerrain']/100 or'native')
    ..'; HLOD Terrain request_m='..tostring(finite(g.last['wp.Runtime.LoadingRangeHLOD_Terrain'])and g.last['wp.Runtime.LoadingRangeHLOD_Terrain']/100 or'native')
    ..'; Terrain radius CVar ACK='..tostring(g.last['wp.Runtime.LoadingRangeTerrain']or'native')
    ..'; HLOD_Terrain radius CVar ACK='..tostring(g.last['wp.Runtime.LoadingRangeHLOD_Terrain']or'native')
    ..'; TreesEnv radius CVar ACK='..tostring(g.last['wp.Runtime.LoadingRangeTreesEnv']or'native')..'; '..table.concat(d.readings,'; '))
  end
 end
 refreshReceipts()
 local work={workArea,workRows,workSupport,workNear,workDistant,workDiagnostic}
 for _=1,#work do
  if not budget()then break end
  local index=g.workCursor or 1;g.workCursor=index%#work+1
  -- The next phase owns the first available slice after an overrun. A
  -- single reflected transaction may exceed4ms; it cannot monopolize it.
  phaseAdmitted=true
  if not(reducingArea and index==1 or reducingSupport and index==3)then work[index]()end
  phaseAdmitted=false
  if not current()then return nil,'owner_retired'end
  refreshReceipts()
 end
 local farInfo=s.farDistanceInfo
 if not g.pending and g.verifiedCount==gridCount(g)then g.lastConfirmedSelection=v end
 if farRamp and farV>0 and not farInfo.pending and farRamp.completedAt==nil then farRamp.completedAt=now end
 if ramp and v>0 and not g.worldPending and ramp.completedAt==nil then ramp.completedAt=now end
 if selectionChanged or changed>0 then
  log(string.format('World geometry batch: selected=%gx stage=%gx far=%gx confirmed=%d/%d writes=%d direct_calls=%d elapsed_ms=%.3f pending=%s',
   scales[selected+1],scales[v+1],scales[farV+1],g.verifiedCount,gridCount(g),changed,calls,(M.clock()-started)*1000,tostring(g.pending)))
 end
 return status(s,selected,v,limited,g)
end
function M.restore(s,log,ownerCurrent)
 local function live()return not s.renderDistanceRetired and(not ownerCurrent or ownerCurrent())end
 if not live()then return end
 local g=s.worldDistance
 if g and(g.treeArea or g.support and g.support.treeArea)and not s.renderDistanceRetired then
  local function current()return live()and s.worldDistance==g end
  updateTrees(g,s,g.system,0,false,current,log,treeCVar,'trees',0)
  if not current()then return end
  if g.original[treeCVar]~=nil then detachRanges(s);return end
  stopArea(s,g,current)
  if not current()then return end
  if g.support then stopArea(s,g.support,current);if not current()then return end end
 end
 local render=s.renderDistance
 if render and render.original then
  local restored,reason=restoreRenderJournal(render,render.system,s.pc,log,function()return live()and s.renderDistance==render end)
  if reason=='retired'then return end
  if not restored then M.detachRender(s)end
 end
 s.renderDistance=nil;s.renderDistanceStatus=nil;s.renderRestorePending=nil
 s.distanceRamp=nil;s.farDistanceRamp=nil;s.farDistanceInfo=nil;s.supportDistanceRamp=nil;s.supportDistanceInfo=nil
 if not g then s.worldDistanceStatus=nil;return end
 if g.last then
  if not restoreRangeJournal(g,g.system,s.pc,log,function()return live()and s.worldDistance==g end)then
   if not live()then return end
   detachRanges(s)
  end
 else
  -- Legacy scalar leases predating the per-grid journal retain their existing
  -- restoration path; current admission always captures last/attempted maps.
  for name,value in pairs(g.original)do
   local ok,err=pcall(function()
    currentCall(live,g.system,'ExecuteConsoleCommand',s.pc,name..' '..string.format('%.9g',value),s.pc)
    local actual=currentCall(live,g.system,'GetConsoleVariableFloatValue',name)
    assert(close(actual,value),'legacy range restore readback mismatch')
   end)
   if not live()then return end
   if ok then g.original[name]=nil else log('World distance restore failed: '..name..' / '..tostring(err))end
  end
 end
 if next(g.original)==nil then s.worldDistance=nil;s.worldDistanceStatus=nil
 else g.pending=true;summarize(g,0);status(s,0,0,false,g)end
end
return M
