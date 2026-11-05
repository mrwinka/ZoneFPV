-- Actual resource module + formatted native packets, with in-memory I/O only.
-- No game attachment, threshold changes, or synthesized resource authority.
local source=arg[1]or'mod/Scripts/resource_guard.lua'
local mode=arg[2]or'all'
local function fixture()
 local file=assert(io.open(source,'rb'));local text=file:read('*a');file:close()
 local R=assert(load(text,'@mod/Scripts/resource_guard.lua'))()
 local h={R=R,seq=0,time=0,pollOK=true,logs={}}
 h.guard=R.new('severity/',function(line)h.logs[#h.logs+1]=line end,function(_,symbol)
  if symbol=='zonefpv_resources_poll'then return function()assert(h.pollOK,'injected poll failure')end end
 end)
 function h.sample(time,claimed,options)
  options=options or{};h.time=time;h.seq=options.seq or h.seq+1
  local high=options.high or 750000;local maximum=options.maximum or 786432
  local known=options.known==false and 0 or 1;local capacity=options.capacity or 1
  local reusable=capacity==1 and high-claimed or 0
  local packet=string.format('ZFPVR12 %d 4096 12000 %d %d %d %d %d',h.seq,known,high,maximum,reusable,capacity)
  local original=io.open
  io.open=function(path,...)
   if path=='severity/native-resources-status.txt'then return{read=function()return packet end,close=function()end}end
   return original(path,...)
  end
  local ok,why=pcall(h.guard.update,h.guard,time,true);io.open=original;assert(ok,why)
  return h.guard.sample
 end
 function h.forecast(first)
  first=first or 0
  for i=0,6 do h.sample(first+i*.5,500000+20000*i)end
  local s=h.guard.sample
  assert(s.objectFallback and s.objectForecastConfirmed,'Control must enter the real confirmed-forecast latch')
  assert(s.maximum-h.R.claimed(s)>h.R.STREAMING_OBJECT_RESERVE,'Control must remain above the actual fixed reserve')
  return s
 end
 function h.hard()
  h.sample(0,721000)
  local s=h.guard.sample
  assert(s.objectFallback and s.maximum-h.R.claimed(s)<h.R.STREAMING_OBJECT_RESERVE)
  return s
 end
 return h
end
local count=0
local function test(name,fn)if mode=='all'or mode==name then fn();count=count+1;print('PASS '..name)end end

test('new-forecast-epoch-explicitly-soft',function()
 local h=fixture();local s=h.forecast()
 assert(s.objectFallbackHard==false,'Confirmed forecast above the fixed reserve must explicitly publish soft severity')
 assert(s.objectPressureEpoch==1 and s.objectIncreaseLimited,'Soft severity must retain the existing epoch and increase gate')
 assert(h.R.STREAMING_OBJECT_RESERVE==65536 and h.R.STREAMING_OBJECT_ADMISSION==131072)
 assert(h.R.STREAMING_RESUME_SECONDS==10 and h.R.STREAMING_COOLDOWN_SECONDS==15)
end)

test('actual-reserve-escalates-same-epoch-and-cannot-downgrade',function()
 local h=fixture();h.forecast();local epoch=h.guard.sample.objectPressureEpoch
 local s=h.sample(3.5,721000)
 assert(s.objectFallbackHard==true,'Any actual reserve breach must escalate the existing epoch')
 assert(s.objectPressureEpoch==epoch and s.objectFallbackReason=='actual object reserve')
 h.sample(4,580000)
 for i=1,6 do s=h.sample(4+i*.5,580000+i*10000)end
 assert(s.objectFallback and s.objectForecastConfirmed and s.objectFallbackReason=='sustained projected object reserve')
 assert(s.objectFallbackHard==true,'A later soft forecast reason must not downgrade a formerly actual emergency')
 assert(s.objectPressureEpoch==epoch and s.objectIncreaseLimited)
end)

test('normal-recovery-alone-clears-severity-before-next-epoch',function()
 local h=fixture();local s=h.hard();assert(s.objectFallbackHard==true)
 local epoch=s.objectPressureEpoch
 for i=1,29 do
  s=h.sample(i*.5,400000+(i%2)*250)
  assert(s.objectFallback and s.objectFallbackHard==true,'Severity must survive the existing15s cooldown')
 end
 for i=30,36 do s=h.sample(i*.5,400000+(i%2)*250)end
 assert(not s.objectFallback and s.objectFallbackHard==false,'Normal completed recovery must clear public severity')
 assert(s.objectPressureEpoch==epoch and not s.objectIncreaseLimited)
 s=h.forecast(18.5)
 assert(s.objectPressureEpoch==epoch+1 and s.objectFallbackHard==false,'A later independent forecast starts a new soft epoch')
end)

test('gaps-unknown-qualification-and-poll-failure-retain-hard-epoch',function()
 for _,boundary in ipairs({'gap','unknown','qualification','poll','seq-rewind','clock-rewind','high-water-drop'})do
  local h=fixture();h.hard();h.sample(.5,400000)
  local s
  if boundary=='gap'then s=h.sample(2,400000)
  elseif boundary=='unknown'then s=h.sample(1,750000,{known=false,capacity=0})
  elseif boundary=='qualification'then s=h.sample(1,750000,{capacity=4})
  elseif boundary=='poll'then h.pollOK=false;s=h.sample(1,400000)
  elseif boundary=='seq-rewind'then s=h.sample(1,400000,{seq=1})
  elseif boundary=='clock-rewind'then h.guard.next=0;s=h.sample(.25,400000)
  else s=h.sample(1,400000,{high=749999})end
  assert(s.objectFallback and s.objectFallbackHard==true,boundary..' cannot erase or downgrade hard severity')
  assert(h.guard.objectFallbackHard==true and h.guard.objectRecoverySince==nil)
 end
end)

test('soft-epoch-stays-soft-through-nonemergency-observation-boundary',function()
 local h=fixture();h.forecast();local epoch=h.guard.sample.objectPressureEpoch
 local s=h.sample(5,650000,{high=650000,capacity=4})
 assert(s.objectFallback and s.objectFallbackHard==false and s.objectPressureEpoch==epoch)
 assert(not s.objectSettled and s.objectIncreaseLimited,'A soft classification must not bypass stale/boundary recovery gates')
end)

test('inherited-active-latch-without-severity-is-conservative',function()
 local h=fixture();h.sample(0,400000)
 h.guard.objectFallback=true;h.guard.objectFallbackSince=0;h.guard.objectPressureEpoch=7
 h.guard.objectFallbackHard=nil
 local s=h.sample(.5,400000)
 assert(s.objectFallbackHard==true and s.objectPressureEpoch==7,'Missing historical severity cannot certify a soft epoch')
end)
assert(count>0,'No test selected')
print('resource fallback severity tests: '..count..' groups passed')
