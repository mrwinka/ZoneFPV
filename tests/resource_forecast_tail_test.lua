local source=arg[1]or'mod/Scripts/resource_guard.lua'
local mode=arg[2]or'all'
local file=assert(io.open(source,'rb'));local text=file:read('*a');file:close()
local R=assert(load(text,'@mod/Scripts/resource_guard.lua'))()
local function fixture()
 local f={seq=0,logs={}}
 local packet;local original=io.open
 f.guard=R.new('forecast-tail/',function(line)f.logs[#f.logs+1]=line end,function(_,name)
  if name=='zonefpv_resources_poll'then return function()end end
 end)
 function f.sample(t,claimed,high)
  f.seq=f.seq+1;high=high or claimed
  packet=string.format('ZFPVR12 %d 4096 12000 1 %d 786432 %d 1',f.seq,high,high-claimed)
  io.open=function(path,...)
   if path=='forecast-tail/native-resources-status.txt'then return{read=function()return packet end,close=function()end}end
   return original(path,...)
  end
  local ok,level,sample=pcall(f.guard.update,f.guard,t,true);io.open=original;assert(ok,level)
  return sample,level
 end
 return f
end
local n=0
local function test(name,fn)if mode=='all'or mode==name then fn();n=n+1;print('PASS '..name)end end

test('ended-burst-and-quiet-positive-tail-do-not-confirm-destructive-forecast',function()
 for _,step in ipairs({1,128})do --8slots/s and the exactexisting1024quiet boundary.
  local f=fixture();local gated=false
  for i=0,5 do f.sample(i*.125,400000)end
  for i=1,4 do local s=f.sample(.625+i*.125,400000+i*50000);gated=gated or s.objectIncreaseLimited end
  for i=1,100 do
   local s=f.sample(1.125+i*.125,600000+i*step)
   gated=gated or s.objectIncreaseLimited
   assert(not s.objectFallback,
    'An ended finite burst followed only by quiet positive growth must not confirm destructive rollback from the older peak')
   assert(s.maximum-R.claimed(s)>65536)
  end
  assert(gated,'The older peak must still gate NEW loading while its projected reserve is weak')
 end
end)

test('sustained-above-quiet-current-demand-still-confirms-near-reserve-forecast',function()
 local f=fixture();local at,sample
 f.sample(0,500000,750000)
 for i=1,150 do
  sample=f.sample(i*.125,500000+i*1375,750000) --11,000slots/s, matching measured live magnitude.
  if sample.objectFallback then at=i*.125;break end
 end
 assert(at and sample.objectForecastConfirmed and sample.objectFallbackHard==false)
 assert(sample.maximum-R.claimed(sample)>65536 and sample.maximum-R.claimed(sample)<262144,
  'Continuing real near-reserve demand must roll back before the actual fixed floor')
 assert(sample.objectGrowthSlotsPerSecond>=11000)
end)

test('actual-fixed-reserve-and-97percent-remain-immediate',function()
 local f=fixture();local s=f.sample(0,720897,750000)
 assert(s.objectFallback and s.objectFallbackHard and s.maximum-R.claimed(s)==65535)
 local h=fixture();local hard,level=h.sample(0,762840,780000)
 assert(hard.objectFallbackHard and level==2,'Actual97percent must remain independent of forecast confirmation')
 assert(R.STREAMING_OBJECT_QUIET_RATE==1024 and R.STREAMING_OBJECT_RESERVE==65536
  and R.STREAMING_OBJECT_ADMISSION==131072 and R.STREAMING_OBJECT_FORECAST_ROLLBACK_SPARE==262144
  and R.STREAMING_OBJECT_FORECAST_CONFIRM_SECONDS==2,'No existing threshold or confirmationtime may change')
end)
assert(n>0,'Unknown forecast-tail selector')
print('PASS '..n..' forecast-tail groups; real resource module and Native framing, no live-cause/GPU/residency assertion')
