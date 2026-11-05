-- Actual embedded client with the existing consumer transport fixture.
-- Native graph validation remains the independent actual-C++ test's task.
local realOpen,realLoadlib,realClock,realRemove,realPrint=io.open,package.loadlib,os.clock,os.remove,print
local path='tests/sensory_consumer_test.lua'
local input=assert(realOpen(path,'rb'));local text=input:read('a');input:close()
local prefix=assert(text:match('^(.-)\ntest%('),'consumer fixture prefix absent')
local needle="n.calls[key]=(n.calls[key]or 0)+1;exports[key]()"
local at,last=prefix:find(needle,1,true);assert(at and not prefix:find(needle,last+1,true),'unique export hook required')
prefix=prefix:sub(1,at-1)..needle..";if n.afterExport then n.afterExport(key)end"..prefix:sub(last+1)
local factory=assert(load(prefix..'\nreturn fixture','@'..path))()
local total=0
local function restoreGlobals()
 io.open,package.loadlib,os.clock,os.remove,print=realOpen,realLoadlib,realClock,realRemove,realPrint
end
local function test(name,fn)
 local ok,why=pcall(fn);restoreGlobals();assert(ok,why)
 total=total+1;realPrint('PASS '..name)
end
local function capture(f)
 f.messages={};print=function(...)
  local pieces={};for _,v in ipairs({...})do pieces[#pieces+1]=tostring(v)end
  f.messages[#f.messages+1]=table.concat(pieces,' ')
 end
end
local function logs(f)return table.concat(f.messages or {},'\n')end
local function rejectArm(f,code)
 f.native.afterExport=function(key)
  if key=='arm'then
   f.native.active=false;f.native.token=0;f.native.count=0;f.native.targets={};f.native.code=code or 4
  end
 end
end

test('fresh samePID token0 capture rejection reports native4 before cleanup and never acknowledges rendering',function()
 local f=factory();capture(f);rejectArm(f,4);f.update(0)
 assert(logs(f):match('code[^%d]*4'),'native capture code4 must survive token0 scope rejection/cleanup')
 assert(not f.native.active and not f.s.sensoryGuard.binding and f.native.suppressed==0)
 assert(not logs(f):find('render consumer skips verified',1,true),'no false rendered-skip ACK')
 assert(f.native.consume(f.cnppMID,.9)==.9 and #f.writes==0)
end)

test('retryable initial capture failure recovers within sameflight after1s without healthy global rediscovery',function()
 local f=factory();capture(f);rejectArm(f,4);f.update(0)
 local session=f.s.sensoryGuard;local arm=f.native.calls.arm
 for _,now in ipairs({.1,.5,.99})do f.update(now)end
 assert(f.native.calls.arm==arm,'failed capture retry must be bounded to1Hz')
 f.native.afterExport=nil;f.update(1.01)
 assert(f.native.active and f.s.sensoryGuard==session and session.binding,'same flight must retry native capture')
 assert(f.native.calls.arm==arm+1 and f.calls['find:CameraManager']==1 and f.calls['find:WeatherController']==1)
 assert(f.native.consume(f.cnppMID,.9)==0 and #f.writes==0)
end)

test('repeated rejection remains bounded and abandon cancels retry without old UObject access',function()
 local f=factory();capture(f);rejectArm(f,4);f.update(0)
 for i=1,30 do f.update(i*.1)end
 assert(f.native.calls.arm>=2 and f.native.calls.arm<=4,'only bounded attempts within3s')
 assert(not f.native.active and not logs(f):find('render consumer skips verified',1,true))
 local before=#f.trace;f.poison=true;f.module.abandon(f.s)
 assert(#f.trace==before and f.s.sensoryGuard==nil and not f.native.active)
end)

test('previousprocess stale ready status and postarm foreignPID are rejected as scope errors',function()
 local first=factory();capture(first)
 first.native.statusExists=true;first.native.statusOverride='ZFPVS1 1 1 13579 88 10 10 0 0 0 0 2 3 1 1\n'
 first.native.initPublicationFails=true;first.update(0)
 assert(not first.native.active and(first.native.calls.arm or 0)==0)
 restoreGlobals()
 local f=factory();capture(f)
 f.native.afterExport=function(key)if key=='arm'then f.native.reportPID=f.native.pid+1;f.native.active=false;f.native.token=0;f.native.code=4 end end
 f.update(0)
 assert(not f.native.active and not f.s.sensoryGuard.binding and f.native.suppressed==0)
 assert(not logs(f):find('render consumer skips verified',1,true)and #f.writes==0)
end)

test('profile and export initialization failures remain permanent for that session',function()
 for _,mode in ipairs({'export','profile'})do
  local f=factory();capture(f)
  if mode=='export'then package.loadlib=function()return nil,'missing reviewed export'end
  else f.native.ready=false;f.native.code=2 end
  f.update(0);local init=f.native.calls.init or 0
  for _,now in ipairs({.5,1.1,2.2})do f.update(now)end
  assert((f.native.calls.init or 0)==init and(f.native.calls.arm or 0)==0)
  assert(not f.native.active and not f.s.sensoryGuard.binding and #f.writes==0)
  restoreGlobals()
 end
end)
realPrint('PASS sensory binding groups='..total)
