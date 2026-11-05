-- Actual finite Wire; only captured local string replies are injected.
local h=assert(io.open('tools/thermal-material/prototype/thermal_wire_test.lua','rb'));local source=h:read('*a');h:close()
local fixture=assert(load(assert(source:match('^(.-)local count=0'))..'return fixture','@tools/thermal-material/prototype/thermal_wire_test.lua'))()
local passed=0
local function check(v,m)assert(v,m or'check failed')end
local function test(name,fn)fn();passed=passed+1;print('PASS '..name)end
test('settlement marshals one exact old cHandle under current generation and selected scope',function()
 local f=fixture();f.hello();f.begin();f.result='{"settled":false,"owned":7,"retired":false,"reason":"old slot allocated"}'
 local before=#f.calls;local result=f.send('componentSettleExtinct','thermal-1','c0000000000000008')
 check(type(result)=='table'and result.settled==false and result.owned==7 and #f.calls==before+1)
 check(f.tail()=='c0000000000000008')
end)
test('wrong generation foreign handle namespaces and trailing arguments never enter native',function()
 local f=fixture();f.hello();f.begin();local before=#f.calls
 for _,token in ipairs({'o0000000000000008','r0000000000000008','@system','c8','c000000000000000g'})do
  check(not f.send('componentSettleExtinct','thermal-1',token))
 end
 check(not f.send('componentSettleExtinct','wrong','c0000000000000008'))
 check(not f.send('componentSettleExtinct','thermal-1','c0000000000000008',true))
 check(#f.calls==before)
end)
test('missing current selected scope rejects settlement before a native request',function()
 local f=fixture();f.hello();f.begin();local before=#f.calls;f.inside=false
 check(not f.send('componentSettleExtinct','thermal-1','c0000000000000008'));check(#f.calls==before)
end)
test('bad reply correlation cannot be reused to prove settlement',function()
 local f=fixture();f.hello();f.begin();f.raw='{"nonce":"'..string.rep('b',32)..'","seq":2,"result":[{"settled":true,"retired":true,"owned":0,"reason":"forged"}]}'
 check(not f.send('componentSettleExtinct','thermal-1','c0000000000000008'))
 local before=#f.calls;check(not f.send('componentSettleExtinct','thermal-1','c0000000000000008'));check(#f.calls==before)
end)
test('settlement failure never mints the release Deadline retry hint',function()
 local f=fixture();f.hello();f.begin();f.result='false,"host:status=12"'
 local _,_,hint=f.send('componentSettleExtinct','thermal-1','c0000000000000008')
 check(hint==nil,'this read-only operation cannot become a generic field release retry authority')
end)
print('PASS all '..passed..' exact extinction wire contracts')
