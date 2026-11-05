local M=dofile(arg[1]or'mod/Scripts/world_distance.lua')
assert(type(M.updateRender)=='function','Direct renderer lane required')
local s={pc={},distanceRamp={selection=1,next=100}}
local value,writes,staleReads,discoveries=10,0,0,0
local retired=false
local sys={}
function sys:GetConsoleVariableFloatValue(name)
 if retired then staleReads=staleReads+1;error('old native library continued after callback owner cancellation')end
 return name=='r.ViewDistanceScale'and value or -1
end
function sys:ExecuteConsoleCommand(_,command)
 local name,raw=command:match('^(%S+) (%S+)$');assert(name=='r.ViewDistanceScale');value=tonumber(raw);writes=writes+1
 M.detachRender(s);retired=true
end
FindAllOf=function()discoveries=discoveries+1;error('old WP discovery continued after render callback retirement')end
local sample={known=true,seq=1,observed=10,ram=2048,commit=4096,used=300000,maximum=720896}
s.renderDistance={original=1,last=10,selection=6,system=sys}
local _,reason=M.update(s,sys,6,function()end,10,false,sample)
assert(reason=='owner_retired'and staleReads==0 and discoveries==0 and writes==1 and value==1 and M.hasRenderDebt(),
 'Callback cancellation during legacy renderer restore must stop old native/WP continuation and retain attempted original journal: '..tostring(reason)..'/'..staleReads..'/'..discoveries)
local fresh={}
function fresh:GetConsoleVariableFloatValue()return value end
function fresh:ExecuteConsoleCommand(_,command)local _,raw=command:match('^(%S+) (%S+)$');value=tonumber(raw);writes=writes+1 end
assert(M.restoreRenderFresh(fresh,{},function()end)and value==1 and not M.hasRenderDebt()and writes==1)
local _,again=M.update(s,sys,6,function()end,11,false,sample)
assert(again=='owner_retired'and staleReads==0 and discoveries==0 and writes==1)
print('PASS legacyrenderer restore callback cancellation: zero postcallback old library/WP calls, detached attempted original survives, fresh read ACK withoutduplicatewrite, retiredsession cannot restart lane')
