local vision=dofile('mod/Scripts/vision.lua')
local reads=0
local backend={status=function()reads=reads+1;return {state='abandoned',reason='old generation'}end}
local g={native=true,nativeStage='unavailable',reason='busy/unsupported/native unavailable',backend=backend,assetIndex=4}
local s={vision=g}
local status=vision.nativeStatus(s)
assert(status.state=='unavailable'and status.reason==g.reason and reads==0,
 'A rejected new generation must report its own unavailable stage, not the reused backend abandoned state or wait30seconds')
assert(status.assetsReady==3 and status.stage=='unavailable')
g.nativeWaitKind='resources';g.nativeWaitReason='previous resource wait'
assert(vision.nativeStatus(s).state=='unavailable','A terminal startup failure takes precedence over stale waiting metadata')
g.nativeWaitKind=nil;g.backendStarted=true
g.nativeStage='pump';backend.status=function()reads=reads+1;return {state='active',active=true}end
status=vision.nativeStatus(s);assert(status.state=='active'and status.active and reads==1,'An accepted generation still uses fresh backend status')
g.nativeDebt=true;g.reason='retained exact native debt'
status=vision.nativeStatus(s);assert(status.state=='debt'and status.reason==g.reason,'Retained debt is never hidden by startup status correction')
assert(vision.nativeStatus({})==nil and vision.nativeStatus({vision={native=false}})==nil)
print('PASS current rejected-start status, zero stale backend reads, terminal precedence, active status and retained-debt reporting')
