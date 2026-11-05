-- Actual resource module, formatted Native packets and in-memory status I/O.
-- Recovery admission only; no game process, target writes or cell/GPU claim.
local source=arg[1]or'mod/Scripts/resource_guard.lua'
local mode=arg[2]or'all'
local function fixture()
 local file=assert(io.open(source,'rb'));local text=file:read('*a');file:close()
 local R=assert(load(text,'@mod/Scripts/resource_guard.lua'))()
 local h={R=R,seq=0,time=0,packet='',pollOK=true,logs={}}
 h.guard=R.new('reclaim/',function(line)h.logs[#h.logs+1]=line end,function(_,symbol)
  if symbol=='zonefpv_resources_poll'then return function()assert(h.pollOK,'injected poll failure')end end
 end)
 function h.sample(time,claimed,options)
  options=options or{};h.time=time;h.seq=options.seq or h.seq+1
  local maximum=options.maximum or 786432;local high=options.high or 650000
  local known=options.known==false and 0 or 1;local capacity=options.capacity or 1
  if options.tail then
   h.packet=string.format('ZFPVR11 %d 4096 12000 %d %d %d',h.seq,known,claimed,maximum)
  else
   local reusable=capacity==1 and high-claimed or 0
   h.packet=string.format('ZFPVR12 %d 4096 12000 %d %d %d %d %d',h.seq,known,high,maximum,reusable,capacity)
  end
  local original=io.open
  io.open=function(path,...)
   if path=='reclaim/native-resources-status.txt'then return{read=function()return h.packet end,close=function()end}end
   return original(path,...)
  end
  local ok,why=pcall(h.guard.update,h.guard,time,true);io.open=original;assert(ok,why)
  return h.guard.sample
 end
 function h.trigger()
  for i=0,6 do h.sample(i*.5,500000+20000*i)end
  local s=h.guard.sample
  assert(s.objectFallback and s.objectForecastConfirmed and h.R.claimed(s)>500000)
  assert(s.maximum-h.R.claimed(s)>h.R.STREAMING_OBJECT_RESERVE,'Control is forecast pressure, not the actual fixed reserve')
  h.fallbackAt=assert(h.guard.objectFallbackSince);return s
 end
 function h.oscillate(first,last)
  for i=first,last do h.sample(3+i*.5,400000+(i%2)*250)end
 end
 function h.primeRecovery()
  h.trigger();h.oscillate(1,16)
  assert(h.guard.sample.objectFallback and h.guard.objectRecoverySince,'Healthy qualified recovery window must be in progress before the hard-boundary control')
 end
 return h
end
local count=0
local function test(name,fn)if mode=='all'or mode==name then fn();count=count+1;print('PASS '..name)end end

test('qualified-reclamation-keeps-bounded-recovery-continuity',function()
 local h=fixture();h.trigger()
 h.oscillate(1,28)
 assert(h.guard.sample.objectFallback,'Fresh healthy observations cannot bypass the existing15s pressure cooldown')
 assert(17-h.fallbackAt<h.R.STREAMING_COOLDOWN_SECONDS)
 h.oscillate(29,29)
 local s=h.guard.sample
 assert(not s.objectFallback,'Constant high-water/capacity with qualified250-slot reclaim oscillation must recover; it cannot reset the quiet/recovery clocks forever')
 assert(s.objectSettled and s.maximum-h.R.claimed(s)>=h.R.STREAMING_OBJECT_ADMISSION)
 assert(s.maximum-s.projectedObjects>=h.R.STREAMING_OBJECT_ADMISSION)
 assert(h.time-h.fallbackAt>=h.R.STREAMING_COOLDOWN_SECONDS)
 assert(h.time-3.5>=h.R.STREAMING_RESUME_SECONDS,'Qualified recovery still requires its full fresh observation interval')
 assert(s.objectPressureEpoch==1,'Reclamation must not manufacture another pressure event')
end)

test('late-reclamation-does-not-skip-ten-second-recovery',function()
 local h=fixture();h.trigger()
 -- Keep pressure genuinely active until the15s cooldown has already elapsed.
 for i=1,36 do h.sample(3+i*.5,720897,{high=750000})end
 local started=h.time
 for i=1,19 do
  h.sample(started+i*.5,400000+(i%2)*250,{high=750000})
  assert(h.guard.sample.objectFallback,'An old cooldown does not pay for new healthy recovery observations')
 end
 for i=20,26 do h.sample(started+i*.5,400000+(i%2)*250,{high=750000})end
 assert(not h.guard.sample.objectFallback,'A full later healthy reclamation interval eventually recovers')
end)

test('qualified-net-reclamation-with-growing-high-water-can-recover',function()
 local h=fixture();h.trigger()
 for i=1,28 do
  local s=h.sample(3+i*.5,400000-i*100,{high=650000+i})
  assert(s.objectFallback,'Net reclamation cannot skip the existing15s pressure cooldown')
  assert(s.maximum-h.R.claimed(s)>=h.R.STREAMING_OBJECT_ADMISSION
   and s.maximum-s.projectedObjects>=h.R.STREAMING_OBJECT_ADMISSION)
 end
 local s=h.sample(17.5,397100,{high=650029})
 assert(not s.objectFallback,
  'Fresh qualified net reclamation must finish recovery despite a growing allocation high-water; do not reset healthy clocks for every extra raw slot')
 assert(s.objectSettled and s.objectPressureEpoch==1
  and h.time-h.fallbackAt>=h.R.STREAMING_COOLDOWN_SECONDS)
 local diagnostics=0
 for _,line in ipairs(h.logs)do if line:find('Streaming object recovery waiting:',1,true)then
  diagnostics=diagnostics+1
  assert(line:find('reason=',1,true)and line:find('high_water=',1,true)and line:find('recovery_s=',1,true))
 end end
 assert(diagnostics>=2 and diagnostics<=3,'Object recovery diagnostics must be useful without per-publication logging')
end)

test('soft-forecast-can-recover-with-strong-reserve-during-qualified-jitter',function()
 local h=fixture();h.trigger()
 assert(h.guard.sample.objectFallbackHard==false)
 for i=1,115 do
  local s=h.sample(3+i*.125,350000+(i%8)*1500)
  assert(s.objectFallback,'Strong soft recovery cannot skip the existing15s pressure cooldown')
  assert(s.maximum-h.R.claimed(s)>=262144 and s.maximum-s.projectedObjects>=262144,
   'Control needs continuously strong actual and official projected spare')
 end
 local s=h.sample(17.5,356000)
 assert(not s.objectSettled,'The alternative must not fabricate the old quiet-rate receipt')
 assert(not s.objectFallback,
  'An explicit soft latch must recover after fresh strong-reserve dwell despite harmless qualified allocation jitter above1024slots/s')
 assert(s.objectPressureEpoch==1 and h.time-h.fallbackAt>=15)
 local late=fixture();late.trigger()
 for i=1,159 do late.sample(3+i*.125,440000+(i%8)*1500)end
 assert(late.guard.sample.objectFallback and late.time-late.fallbackAt>15 and not late.guard.objectSoftRecoverySince)
 local started=late.time
 for i=1,80 do
  late.sample(started+i*.125,350000+(i%8)*1500)
  assert(late.guard.sample.objectFallback,'An elapsed cooldown cannot pay for a fresh strong-budget10s dwell')
 end
 s=late.sample(started+81*.125,351500)
 assert(not s.objectFallback and not s.objectSettled,'Exactly a full later financial dwell may finish without fabricating quiet')
end)

test('strong-soft-recovery-never-clears-hard-or-weak-projection-pressure',function()
 for _,kind in ipairs({'hard','missing-severity','weak-projection'})do
  local h=fixture()
  if kind=='hard'then h.sample(0,721000,{high=750000})
  else h.trigger();if kind=='missing-severity'then h.guard.objectFallbackHard=nil end end
  for i=1,320 do
   local base=kind=='weak-projection'and 440000 or 350000
   h.sample(3+i*.125,base+(i%8)*1500,{high=kind=='hard'and 750000 or 650000})
  end
  assert(h.guard.sample.objectFallback,kind..' must retain its original recovery authority')
  if kind~='weak-projection'then assert(h.guard.sample.objectFallbackHard)end
 end
end)

test('strong-soft-recovery-clock-resets-on-real-observation-boundaries',function()
 for _,boundary in ipairs({'gap','qualification','capacity','high-water-drop','poll-failure','actual-hard'})do
  local h=fixture();h.trigger()
  for i=1,56 do h.sample(3+i*.125,350000+(i%8)*1500)end
  assert(h.guard.objectSoftRecoverySince,'Strong qualified financial observations must start their own bounded dwell')
  local t=h.time+.125
  if boundary=='gap'then h.sample(t+1,350000)
  elseif boundary=='qualification'then h.sample(t,650000,{capacity=4})
  elseif boundary=='capacity'then h.sample(t,350000,{maximum=800000})
  elseif boundary=='high-water-drop'then h.sample(t,350000,{high=649999})
  elseif boundary=='actual-hard'then h.sample(t,721000,{high=750000})
  else h.pollOK=false;h.sample(t,350000)end
  assert(h.guard.sample.objectFallback and not h.guard.objectSoftRecoverySince,
   boundary..' cannot carry strong financial time through a real boundary')
 end
end)

test('hard-observation-boundaries-still-reset-recovery',function()
 for _,boundary in ipairs({'capacity','qualification','unknown','high-water-drop','gap','seq-rewind','clock-rewind','poll-failure'})do
  local h=fixture();h.primeRecovery();local t=h.time+.5
  if boundary=='capacity'then h.sample(t,400000,{maximum=800000})
  elseif boundary=='qualification'then h.sample(t,650000,{capacity=4})
  elseif boundary=='unknown'then h.sample(t,650000,{capacity=0,known=false})
  elseif boundary=='high-water-drop'then h.sample(t,400000,{high=649000})
  elseif boundary=='gap'then h.sample(t+1,400000)
  elseif boundary=='seq-rewind'then h.sample(t,400000,{seq=1})
  elseif boundary=='clock-rewind'then h.guard.next=0;h.sample(h.time-.5,400000)
  else h.pollOK=false;h.sample(t,400000)end
  assert(h.guard.objectFallback and not h.guard.objectRecoverySince and not h.guard.objectQuietSince,
   boundary..' must break recovery authority even with ample physical/commit memory')
 end
end)

test('tail-only-counter-decrease-is-not-qualified-reclamation',function()
 local h=fixture();h.trigger()
 for i=1,16 do h.sample(3+i*.5,400250,{tail=true})end
 assert(h.guard.sample.objectFallback and h.guard.objectRecoverySince)
 h.sample(h.time+.5,400000,{tail=true})
 assert(h.guard.objectFallback and not h.guard.objectRecoverySince and not h.guard.objectQuietSince,
  'A tail-only allocation-counter decrease cannot inherit the qualified free-list continuity exception')
end)

test('real-growth-and-projected-admission-remain-authoritative',function()
 local h=fixture();h.primeRecovery()
 for i=1,8 do h.sample(11+i*.5,400000+i*20000)end
 local s=h.guard.sample
 assert(s.objectFallback and not h.guard.objectRecoverySince and not h.guard.objectQuietSince)
 assert(s.maximum-h.R.claimed(s)>h.R.STREAMING_OBJECT_ADMISSION and s.maximum-s.projectedObjects<h.R.STREAMING_OBJECT_ADMISSION)
 assert(s.objectIncreaseLimited,'Healthy actual spare cannot override a continuing depletion forecast')
 -- A stable actual reserve one slot below admission also cannot recover.
 local low=fixture();low.trigger()
 for i=1,60 do low.sample(3+i*.5,655361,{high=700000})end
 assert(low.guard.sample.objectFallback and not low.guard.objectRecoverySince)
 assert(low.guard.sample.maximum-low.R.claimed(low.guard.sample)==131071)
end)

test('fixed-reserve-and-hard97-percent-barrier-unchanged',function()
 local h=fixture();local s=h.sample(0,720897,{high=750000})
 assert(s.objectFallback and s.maximum-h.R.claimed(s)==65535,'Actual65536 reserve remains immediate with qualified reuse')
 local critical=fixture();s=critical.sample(0,762840,{high=780000})
 assert(critical.guard.level==2 and s.objectFallback,'Qualified reuse cannot bypass97percent hard pressure')
 assert(critical.R.STREAMING_OBJECT_RESERVE==65536 and critical.R.STREAMING_OBJECT_ADMISSION==131072
  and critical.R.STREAMING_OBJECT_FORECAST_CONFIRM_SECONDS==2 and critical.R.STREAMING_OBJECT_FORECAST_ROLLBACK_SPARE==262144
  and critical.R.STREAMING_RESUME_SECONDS==10 and critical.R.STREAMING_COOLDOWN_SECONDS==15)
end)
assert(count>0,'Unknown recovery test selector')
print('PASS '..count..' qualified-reclamation/resource recovery groups; actual Native packet framing, offline only')
