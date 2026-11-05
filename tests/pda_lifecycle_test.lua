local M=dofile('mod/Scripts/pda_lifecycle.lua')
local calls,callback,fail=0,nil,true
local observer=M.new{registerHook=function(path,fn)
    assert(path=='/Script/Engine.PlayerController:ClientRestart')
    calls=calls+1
    if fail then error('Function not constructed yet')end
    callback=fn;return 4,5
end}
assert(observer:update(0)==nil and calls==1)
for i=1,19 do assert(observer:update(i*.1)==nil)end
assert(calls==1,'construction retry must remain bounded')
fail=false;assert(observer:update(2)==nil and calls==2 and observer.ready)
for i=1,100 do assert(observer:update(2+i*.05)==nil)end
assert(calls==2,'one successful registration per observer')
local poison=setmetatable({},{__index=function()error('native hook parameters must not be inspected')end})
callback(poison,poison);callback(poison,poison)
assert(observer.epoch==2 and observer.consumed==0,'callbacks only mark an epoch; disposal is deferred')
assert(observer:update(8)=='ClientRestart'and observer.consumed==2)
assert(observer:update(8.1)==nil,'multiple callbacks coalesce into one cache disposal')
callback();assert(observer:update(8.2)=='ClientRestart','a second restart triggers another disposal')
local invalid=M.new{registerHook=function()return nil,nil end}
assert(invalid:update(0)==nil and not invalid.ready,'missing hook IDs do not falsely authorize observer state')
local synchronous=M.new{registerHook=function(_,fn)fn(poison);return 8,9 end}
assert(synchronous:update(0)=='ClientRestart','an event during registration is not lost')
print('PASS ClientRestart epoch-only callback, delayed/coalesced disposal, registration lifecycle and bounded retries')
