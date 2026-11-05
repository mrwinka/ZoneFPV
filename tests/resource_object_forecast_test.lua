local R=dofile(arg[1]or'mod/Scripts/resource_guard.lua')
local function fixture()
 local f={seq=0,maximum=786432,known=1,state=1,used=362298,reusable=0,logs={}}
 local rawOpen=io.open
 local packet
 f.guard=R.new('resource-object-forecast/',function(line)f.logs[#f.logs+1]=line end,function(_,name)
  if name=='zonefpv_resources_poll'then return function()if f.failPoll then error('unavailable')end end end
 end)
 function f.sample(t,used,reusable,state)
  f.used=used or f.used;f.reusable=reusable or 0;f.state=state or 1;f.seq=f.seq+1
  packet=string.format('ZFPVR12 %d 4096 12000 %d %d %d %d %d',f.seq,f.known,f.used,f.maximum,f.reusable,f.state)
  io.open=function(name,...)
   if name=='resource-object-forecast/native-resources-status.txt'then
    return {read=function()return packet end,close=function()end}
   end
   return rawOpen(name,...)
  end
  local ok,level,sample=pcall(f.guard.update,f.guard,t,true)
  io.open=rawOpen;assert(ok,level);return sample,level
 end
 function f.close()f.guard:close()end
 return f
end

do
 local f=fixture();local gated=false
 for i=0,25 do f.sample(i*.11,362298,0)end
 -- Match the scale of the observed first cell burst:94k newly allocated
 -- indices, ending at455k with331k real spare, followed by a plateau.
 for i=1,20 do
  local sample=f.sample(2.75+i*.11,362298+math.floor((455326-362298)*i/20),0)
  gated=gated or sample.objectIncreaseLimited==true
  assert(not sample.objectFallback,'a finite first-cell burst with over331k real spare must hold increases without unloading all trees')
 end
 for i=1,110 do
  local sample=f.sample(4.95+i*.11,455326,0)
  assert(not sample.objectFallback,'a settled first-cell plateau cannot create a destructive forecast fallback')
 end
 assert(gated,'the first low projection must still stop further range increases immediately')
 f.close();print('PASS finite94k cell-construction burst gates increases without dropping a healthy current stage')
end

do
 local f=fixture();local gated=false
 for i=0,25 do f.sample(i*.11,456624,108224)end
 -- This fixed high-water/reusable pair reproduces the later user log:
 -- claimed348400->423003 while unused tail remains329808 throughout.
 for i=1,10 do
  local claimed=348400+math.floor((423003-348400)*i/10)
  local sample=f.sample(2.75+i*.11,456624,456624-claimed)
  gated=gated or sample.objectIncreaseLimited==true
  assert(not sample.objectFallback,'a reusable-slot burst with over363k actual spare must not unload trees or create a learned ceiling')
 end
 for i=1,30 do
  local sample=f.sample(3.85+i*.11,456624,108224)
  assert(not sample.objectFallback,'reclaimed burst capacity must not inherit a false15s allocation latch')
 end
 assert(gated and f.guard.sample.objectSettled)
 f.close();print('PASS constant high-water reusable-slot burst remains non-destructive while admission is gated')
end

do
 local f=fixture();local forecastAt,fallbackAt,fallbackSpare
 for i=0,25 do f.sample(i*.11,500000,0)end
 for i=1,60 do
  local t=2.75+i*.11
  local sample,level=f.sample(t,500000+i*3300,0)
  local projectedSpare=sample.maximum-sample.projectedObjects
  if projectedSpare<65536 and sample.objectGrowthSlotsPerSecond>0 then forecastAt=forecastAt or t end
  if sample.objectFallback and not fallbackAt then
   fallbackAt=t;fallbackSpare=sample.maximum-R.claimed(sample)
   assert(t-forecastAt>=2,'a forecast-only rollback must first observe two continuous seconds of demand')
   assert(fallbackSpare<262144 and fallbackSpare>65536,'sustained forecast rolls back near the reserve, before the absolute floor')
   assert(level<2,'the optional loading latch acts before the unchanged97percent hard exit')
  elseif not fallbackAt and forecastAt and t-forecastAt<2 then
   assert(not sample.objectFallback,'a new forecast cannot destructively roll back before its confirmation interval')
  end
 end
 assert(fallbackAt and fallbackSpare)
 -- A broad reuse publication does not immediately clear a genuine latch;
 -- the same guard represents character callbacks and a later FPV reentry.
 local recoveredAt=2.75+60*.11
 for i=1,22 do
  local sample=f.sample(recoveredAt+i*.11,698000,160000)
  assert(sample.objectFallback,'a genuine near-reserve forecast remains latched across a short recovered-count window')
 end
 for i=23,190 do f.sample(recoveredAt+i*.11,698000,160000)end
 assert(not f.guard.sample.objectFallback and f.guard.sample.objectSettled,'stable ample recovery eventually restores admission')
 f.close();print('PASS continuing demand confirms before near-reserve rollback; genuine latch survives reentry and later recovers')
end

do
 local f=fixture()
 for i=0,25 do f.sample(i*.11,500000,0)end
 -- Build a forecast for less than its full confirmation interval, then
 -- interrupt it without freeing the actual array tail.
 for i=1,12 do f.sample(2.75+i*.11,500000+i*3300,0)end
 local endAt=2.75+12*.11
 local used=500000+12*3300
 for i=1,12 do
  local sample=f.sample(endAt+i*.11,used,0)
  assert(not sample.objectFallback,'plateauing demand resets forecast confirmation even while an old peak is still in history')
 end
 for i=1,12 do
  local sample=f.sample(endAt+1.32+i*.11,used+i*3300,0)
  assert(not sample.objectFallback,'growth after a plateau cannot borrow the earlier unconfirmed interval')
 end
 f.close();print('PASS finite demand and a plateau cannot accumulate disconnected forecast confirmation')
end

do
 local f=fixture();local sample,level=f.sample(0,722432,0,4)
 assert(sample.objectFallback and sample.maximum-R.claimed(sample)==64000,'actual65536-slot floor still restores native ranges immediately')
 assert(level<2)
 assert(R.level({known=true,used=math.ceil(786432*.97),maximum=786432,commit=12000})==2,'global97percent hard barrier is unchanged')
 f.close();print('PASS actual floor remains immediate and hard97percent remains unchanged')
end
print('PASS5 resource-object-forecast groups; injected counters only, no live tree or crash-free assertion')
