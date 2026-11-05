-- Real resource guard + Native packet framing; in-memory status only.
local source=arg[1]or'mod/Scripts/resource_guard.lua'
local mode=arg[2]or'all'
local function fixture()
 local file=assert(io.open(source,'rb'));local text=file:read('*a');file:close()
 local R=assert(load(text,'@mod/Scripts/resource_guard.lua'))()
 local h={R=R,seq=0,time=0,logs={},pollOK=true}
 h.guard=R.new('memory-recovery/',function(line)h.logs[#h.logs+1]=line end,function(_,symbol)
  if symbol=='zonefpv_resources_poll'then return function()assert(h.pollOK,'injected poll failure')end end
 end)
 function h.sample(time,commit,options)
  options=options or{};h.seq=options.seq or h.seq+1;h.time=time
  local packet=string.format('ZFPVR12 %d %d %d %d 650000 786432 250000 %d',
   h.seq,options.ram or 4096,commit,options.known==false and 0 or 1,options.known==false and 0 or 1)
  if options.known==false then packet=packet:gsub('250000 0$','0 0')end
  local original=io.open
  io.open=function(path,...)
   if path=='memory-recovery/native-resources-status.txt'then return{read=function()return packet end,close=function()end}end
   return original(path,...)
  end
  local ok,why=pcall(h.guard.update,h.guard,time,true);io.open=original;assert(ok,why)
  return h.guard.sample
 end
 function h.forecast(start)
  start=start or 0;h.sample(start,6000)
  for i=1,9 do h.sample(start+i*.5,6000-i*200)end
  assert(h.guard.sample.memoryFallback and h.guard.sample.commit>R.STREAMING_RESUME_MB)
  return h.guard.sample
 end
 return h
end
local count=0
local function test(name,fn)if mode=='all'or mode==name then fn();count=count+1;print('PASS '..name)end end

test('projected-reserve-cannot-clear-recovery-before-another-forecast',function()
 local h=fixture();h.sample(0,1400)
 for i=1,40 do h.sample(i*.5,1400)end
 h.sample(20.5,4000)
 -- Rising half-steps break the sustained-forecast clock; the ten-second
 -- history still predicts depletion. Actual commit stays above2304.
 for i=1,20 do h.sample(20.5+i*.5,4000-math.ceil(i/2)*250+math.floor(i/2)*150)end
 local s=h.guard.sample
 assert(s.commit>=2304 and s.projectedCommit<2304,'Control must match the actual-good/projected-weak live recovery boundary')
 assert(s.memoryFallback,
  'A low projected reserve must not clear the memory latch merely because actual commit exceeded2304 for10s')
 for i=1,19 do
  s=h.sample(30.5+i*.5,6000)
  assert(s.memoryFallback,'Fresh projected headroom must pay the full10s recovery dwell')
 end
 for i=20,22 do s=h.sample(30.5+i*.5,6000)end
 assert(not s.memoryFallback and s.projectedCommit>=2304,'A full healthy actual/projected interval must eventually recover')
end)

test('memory-severity-is-sticky-within-one-pressure-epoch',function()
 local h=fixture();local s=h.forecast()
 assert(s.memoryFallbackHard==false and s.memoryForecastConfirmed==true and s.memoryPressureEpoch==1,
  'A confirmed forecast above actual floors must publish explicit soft severity and an epoch')
 s=h.sample(5,1400)
 assert(s.memoryFallbackHard==true and s.memoryPressureEpoch==1,'An actual reserve breach escalates the same epoch')
 h.sample(5.5,6000)
 for i=1,9 do s=h.sample(5.5+i*.5,6000-i*200)end
 assert(s.memoryFallbackHard and s.memoryFallbackReason=='sustained projected commit reserve'
  and s.memoryPressureEpoch==1,'A later softer reason cannot erase an actual emergency')
 for i=1,45 do s=h.sample(10+i*.5,6000)end
 assert(not s.memoryFallback and s.memoryFallbackHard==false)
 s=h.forecast(33)
 assert(s.memoryFallback and s.memoryFallbackHard==false and s.memoryPressureEpoch==2,
  'A fully recovered future pressure epoch must not inherit old hard severity')
end)

test('memory-actual-floor-and-inherited-severity-remain-conservative',function()
 for _,case in ipairs({{1535,4096},{4000,0},{2303,255}})do
  local h=fixture();local s=h.sample(0,case[1],{ram=case[2]})
  assert(s.memoryFallback and s.memoryFallbackHard==true,'Existing actual commit/RAM predicate must remain immediate and hard')
 end
 for _,case in ipairs({{1536,4096},{2303,256},{2304,255}})do
  local h=fixture();local s=h.sample(0,case[1],{ram=case[2]})
  assert(not s.memoryFallback,'The new contract must not raise an existing actual floor')
 end
 local h=fixture();h.guard.memoryFallback=true;h.guard.memoryFallbackSince=0
 assert(h.sample(0,6000).memoryFallbackHard==true,'Inherited missing severity cannot certify an earlier forecast-only latch')
end)

test('memory-recovery-needs-a-fresh-unbroken-known-chain',function()
 for _,boundary in ipairs({'gap','seq-rewind','clock-rewind','poll-failure','unknown'})do
  local h=fixture();h.sample(0,1400)
  for i=1,16 do h.sample(i*.5,6000)end
  assert(h.guard.memoryRecoverySince and h.guard.memoryFallback)
  if boundary=='gap'then h.sample(9.5,6000)
  elseif boundary=='seq-rewind'then h.sample(8.5,6000,{seq=1})
  elseif boundary=='clock-rewind'then h.guard.next=0;h.sample(7.5,6000)
  elseif boundary=='unknown'then h.sample(8.5,6000,{known=false})
  else h.pollOK=false;h.sample(8.5,6000)end
  assert(h.guard.memoryFallback and not h.guard.memoryRecoverySince,boundary..' must reset memory recovery authority')
 end
end)

test('memory-diagnostics-are-bounded-and-explain-the-recovery-gate',function()
 local h=fixture();h.sample(0,1400)
 for i=1,120 do h.sample(i*.1,2000)end
 local n=0
 for _,line in ipairs(h.logs)do
  if line:find('Streaming memory recovery waiting:',1,true)then
   n=n+1
   assert(line:find('reason=',1,true)and line:find('epoch=',1,true)
    and line:find('projected commit=',1,true),'Waiting diagnostics must expose actual recovery authority')
  end
 end
 assert(n>=2 and n<=3,'A120-publication hold must emit at most one waiting diagnostic per5s')
 assert(h.R.STREAMING_RESERVE_MB==1536 and h.R.STREAMING_RESUME_MB==2304
  and h.R.STREAMING_RAM_RESERVE_MB==256 and h.R.STREAMING_RESUME_SECONDS==10
  and h.R.STREAMING_COOLDOWN_SECONDS==15,'All existing fixed floors and dwell/cooldown constants stay unchanged')
end)
assert(count>0,'Unknown memory recovery selector')
print('PASS '..count..' memory-recovery/severity groups; real module, no game/control/allocation/GPU claim')
