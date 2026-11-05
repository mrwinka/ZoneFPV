local W=dofile(arg[1]or'mod/Scripts/world_distance.lua')
local R=dofile(arg[2]or'mod/Scripts/resource_guard.lua')
W.clock=function()return 0 end
local function fixture()
 local f={now=0,seq=0,logs={},writes={},values={},maximum=786432,used=400000,reusable=0,state=1,known=1}
 local names={'Terrain','Architecture','Props','TreesEnv','BakedFoliageGrid','HLOD_Terrain','HLOD_Architecture','HLOD_Architecture_HQ','HLOD_Props','HLOD_TreesEnv'}
 local world={IsValid=function()return true end,GetAddress=function()return 19 end}
 local rows={};rows.GetArrayNum=function()return #rows end
 for i,name in ipairs(names)do
  local n=name;rows[i]={GridName={ToString=function()return n end},LoadingRange=i*1000}
  f.values['wp.Runtime.LoadingRange'..name]=-1
 end
 FindAllOf=function()return{{IsValid=function()return true end,GetWorld=function()return world end,StreamingGrids=rows}}end
 local sys={GetConsoleVariableFloatValue=function(_,name)return f.values[name]or 0 end,
  ExecuteConsoleCommand=function(_,_,command)
   local name,value=command:match('^(%S+) (%S+)$');f.values[name]=assert(tonumber(value))
   f.writes[#f.writes+1]={now=f.now,name=name,value=tonumber(value)}
  end}
 f.s={pc={},world=world}
 local rawOpen=io.open
 local packet
 f.guard=R.new('object-pressure/',function(line)f.logs[#f.logs+1]=line end,function(_,symbol)
  if symbol=='zonefpv_resources_poll'then return function()if f.failPoll then error('publication failed')end end end
 end)
 function f.sample(t,used,reusable,state,active,stale)
  f.now=t;f.used=used or f.used;f.reusable=reusable or 0;f.state=state or 1
  if not stale then f.seq=f.seq+1 end
  packet=string.format('ZFPVR12 %d 4096 12000 %d %d %d %d %d',f.seq,f.known,math.floor(f.used),f.maximum,f.reusable,f.state)
  io.open=function(name,...)
   if name=='object-pressure/native-resources-status.txt'then return{read=function()return packet end,close=function()end}end
   return rawOpen(name,...)
  end
  local ok,level,sample=pcall(f.guard.update,f.guard,t,active~=false)
  io.open=rawOpen;assert(ok,level);return level,sample
 end
 function f.tick(t,used,reusable,state,active,stale)
  local level,sample=f.sample(t,used,reusable,state,active,stale)
  W.update(f.s,sys,6,function(line)f.logs[#f.logs+1]=line end,t,R.streamingLimited(sample),sample,level>=2)
  return W.status(f.s),sample
 end
 function f.close()W.restore(f.s,function()end);f.guard:close()end
 return f
end

-- This first case also runs against the installed pair as the meaningful red:
-- a brief recovered free-list count immediately rearmed its whole10x ramp.
do
 local f=fixture()
 for i=0,100 do f.tick(i*.11,400000,0,1)end
 assert(W.status(f.s).requested==6,'healthy budget fixture reaches10x before pressure')
 local value=f.tick(11.2,722432,0,4)
 assert(value.requested==0,'actual64000 spare restores native ranges before97percent hard exit')
 value=f.tick(11.4,722432,140000,1)
 assert(value.requested==0,'one reclaimed-count publication must not immediately restart the loading burst')
 for i=1,20 do
  value=f.tick(11.4+i*.11,722432,140000,1)
  assert(value.requested==0,'a two-second reclaimed-count window must not restart the queued loading burst')
 end
 assert(f.guard.sample.objectFallback==true and f.guard.objectRecoverySince~=nil,
  'recovery may start only after allocator quiet; the allocation latch remains')
 assert(f.s.distanceRamp.objectCeiling==5,'the same fallback episode must not nibble the learned ceiling down every tick')
 W.restore(f.s,function()end);f.s={pc={},world=f.s.world}
 value=f.tick(14,722432,140000,1,false)
 assert(value.requested==0 and f.guard.sample.objectFallback,'FPV exit/reentry does not clear the guard allocation latch')
 f.close()
 print('PASS actual floor plus one qualified reclaim cannot restart the burst; cross-flight latch and one-time learned ceiling')
end

do
 local f=fixture();local maximum=0
 for i=0,19 do
  local value,sample=f.tick(i*.11,400000,0,1)
  maximum=math.max(maximum,value.requested)
  if i<18 then assert(value.requested<=4,'completed/read-back grids cannot bypass two seconds of allocator quiet before3to5x')end
 end
 assert(f.guard.sample.objectSettled and #f.guard.objectHistory<=21)
 for i=20,75 do f.tick(i*.11,400000,0,1)end
 assert(W.status(f.s).requested==6 and not W.status(f.s).pending,'large settled capacity can still reach full10x')
 assert(f.guard.level==0 and f.guard.sample.projectedObjects==400000)
 f.close()
 print('PASS large increases require real fresh allocator quiet; stable high capacity still reaches10x')
end

do
 local f=fixture()
 -- Build allocator quiet before any grid request. That old quiet cannot be
 -- borrowed by the next stage while its allocation queue is still delayed.
 for i=0,100 do f.sample(i*.11,500000,0,1)end
 assert(f.guard.sample.objectSettled)
 local atThree,atFive
 for i=1,110 do
  local t=11+i*.11
  local value=f.tick(t,500000,0,1)
  if value.requested==4 then atThree=atThree or t end
  if value.requested==5 then
   atFive=atFive or t
   assert(atThree and t-atThree>=2,'historic allocator quiet must not bypass two POST-write seconds before3to5x')
  end
  if value.requested==6 then assert(atFive and t-atFive>=2,'every later large write earns its own post-write observation')end
 end
 assert(atThree and atFive and W.status(f.s).requested==6)
 f.close()
 local f=fixture();for i=0,100 do f.sample(i*.11,500000,0,1)end
 local atThree,forecast=false,false
 for i=1,100 do
  local t=11+i*.11
  local used=500000+(atThree and math.max(0,t-atThree-1.1)*30000 or 0)
  local value,sample=f.tick(t,used,0,1)
  if value.requested==4 then atThree=atThree or t end
  if sample.objectFallback then forecast=true end
  if atThree then assert(value.requested<=4,'allocations appearing after early completion must gate the first large post-quiet burst')end
 end
 assert(atThree and forecast)
 f.close()
 print('PASS preexisting quiet is invalid for a new radius; delayed post-write growth prevents first large burst')
end

do
 local f=fixture();local gated=false;local largest=0
 for i=0,36 do
  local t=i*.11;local used=500000+math.max(0,t-1)*18000
  local value,sample=f.tick(t,used,0,1);largest=math.max(largest,value.requested)
  if sample.objectIncreaseLimited and not sample.objectFallback then
   gated=true
   assert(value.requested>0 and value.requested<=4 and value.limited,
    'projected admission gate holds the already loaded smaller stage instead of dropping all trees')
  end
  assert(f.guard.level<2 and sample.maximum-R.claimed(sample)>200000,
   'forecast acts while actual fixed-array capacity still has substantial reserve')
 end
 assert(gated and largest<=4,'delayed allocations after early cell/readback completion must stop first large burst')
 f.close()
 print('PASS deferred UObject growth gates the first large burst while preserving a smaller current tree stage')
end

do
 local f=fixture();local fallbackAt,ceiling
 for i=0,38 do
  local t=i*.11;local used=500000+math.max(0,t-1)*30000
  local value,sample=f.tick(t,used,0,1)
  if sample.objectFallback then
   if not fallbackAt then
    local spare=sample.maximum-R.claimed(sample)
    assert(spare>200000 and spare<262144,
     'confirmed allocation debt acts near its actual reserve with over200k slots remaining')
   end
   fallbackAt=fallbackAt or t;ceiling=ceiling or f.s.distanceRamp.objectCeiling
   assert(value.requested==0 and sample.maximum-R.claimed(sample)>65536,
    'ten-second allocation debt forecast restores native before the actual65536 floor is reached')
  end
 end
 assert(fallbackAt and ceiling and ceiling>0 and ceiling<6)
 local seq=f.guard.lastSeq;local observed=f.guard.sample.observed
 f.tick(4.4,566000,0,1,true,true)
 assert(f.guard.lastSeq==seq and f.guard.sample.observed==observed and f.guard.objectRecoverySince==nil,
  'same sequence cannot renew the budget or recovery')
 -- Stable current counters need an entire quiet/recovery/cooldown period.
 -- A downward GC/reuse discontinuity starts a new observation chain.
 f.tick(4.6,520000,0,1)
 assert(not f.guard.sample.objectSettled and f.guard.sample.objectGrowthSlotsPerSecond==0)
 for i=1,95 do
  local t=4.6+i*.11;local value=f.tick(t,520000,0,1)
  assert(value.requested==0,'early fresh recovery cannot bypass the cross-flight cooldown')
 end
 for i=96,220 do f.tick(4.6+i*.11,520000,0,1)end
 local value=W.status(f.s)
 assert(not f.guard.sample.objectFallback and value.requested==ceiling and value.limited and not value.pending,
  'settled recovery refills the learned smaller radius and reports its effective limit without endless pending')
 assert(f.s.distanceRamp.objectCeiling==ceiling)
 f.close()
 print('PASS forecast fallback precedes actual slot depletion; stale/GC resets, cooldown and truthful sustainable-stage recovery')
end

do
 local f=fixture()
 for i=0,30 do f.sample(i*.11,400000,0,1)end
 assert(f.guard.sample.objectSettled)
 f.sample(3.5,400000,0,4)
 assert(not f.guard.sample.objectSettled and f.guard.objectRecoverySince==nil,'lost qualification resets quiet history')
 f.sample(3.7,399999,0,4)
 assert(not f.guard.sample.objectSettled and #f.guard.objectHistory==1,'GC counter drop starts a fresh bounded chain')
 f.maximum=900000;f.sample(3.9,399999,0,4)
 assert(not f.guard.sample.objectSettled and #f.guard.objectHistory==1,'capacity change cannot inherit an old settled proof')
 for i=1,150 do f.sample(3.9+i*.11,399999,0,4)end
 assert(#f.guard.objectHistory<=21 and f.guard.sample.objectSettled)
 f.sample(25,399999,0,4)
 assert(not f.guard.sample.objectSettled and #f.guard.objectHistory==1,'publication gap invalidates allocator quiet')
 f.known=0;f.sample(25.2,399999,0,4)
 assert(not f.guard.sample.objectBudgetKnown and f.guard.objectQuietSince==nil,'unknown native counts cannot preserve allocator quiet')
 f.known=1;f.sample(25.4,399999,0,4)
 assert(not f.guard.sample.objectSettled and #f.guard.objectHistory==1,'first newly known count starts a fresh chain')
 f.failPoll=true;local observed=f.guard.sample.observed;f.sample(25.6,399999,0,4)
 assert(f.guard.sample.observed==observed and f.guard.objectQuietSince==nil,'failed native publication neither renews sample nor recovery')
 f.failPoll=false;f.sample(25.8,399999,0,4)
 assert(not f.guard.sample.objectSettled and #f.guard.objectHistory==1,'fresh publication after failure cannot inherit old allocator quiet')
 assert(R.level({known=true,used=math.ceil(786432*.97),maximum=786432,commit=12000})==2,
  'the exact global97percent hard stop remains active')
 f.close()
 print('PASS qualification, GC counter, capacity and publication discontinuities invalidate optimism; bounded history and hard97percent unchanged')
end
print('PASS6 streaming-object-pressure groups; injected allocation counters and bindings only, no live residency or crash-free claim')
