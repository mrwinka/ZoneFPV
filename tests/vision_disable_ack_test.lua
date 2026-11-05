-- Actual vision/native cleanup state machine and actual main camera-effects closure.
-- Typed direct-property setter semantics accept nil; explicit fault modes model
-- rejected/silent native writes without claiming the unlogged live cause.
local function read(p)local h=assert(io.open(p,'rb'));local s=h:read('*a');h:close();return s end
ZONEFPV_VISION_FIXTURE_ONLY=true;local f=dofile('tests/vision_test.lua');ZONEFPV_VISION_FIXTURE_ONLY=nil
local vision=f.vision
local source=assert(read('mod/Scripts/main.lua'):match('(local function applyCameraEffects%(s%).-)%s*local function protectEntry'))
local analogCalls=0
local cfg={analog_enabled=false,analog_style=0}
local apply=assert(load(source..'\nreturn applyCameraEffects','@actual-main-vision-off','t',{
 vision=vision,cfg=cfg,activeVisionMode=function(s)return s.requestedMode end,
 updateThermalRenderOrder=function()end,analog={apply=function()analogCalls=analogCalls+1 end},log=function()end,pcall=pcall,tostring=tostring}))()
local function selected(s,mode)s.requestedMode=mode;apply(s)end
local function tick(s,t)vision.update(s,t);apply(s)end
local function readyNight()
 local s,pp,original,component=f.session();s.analogApplied=false;s.analogStyleApplied=0
 selected(s,1);for i=1,5 do tick(s,i/35)end
 assert(s.vision and s.vision.activeMode==1 and pp.bOverride_ColorGradingLUT==true,'night fixture must first render committed palette')
 return s,pp,original,component
end
local function typedPost(pp,failures,silent)
 local store={};for k,v in pairs(pp)do store[k]=v;pp[k]=nil end
 local state={failures=failures or 0,writes=0}
 setmetatable(pp,{__index=store,__newindex=function(_,k,v)
  state.writes=state.writes+1
  if k=='ColorGradingLUT'and v==nil and state.failures>0 then
   state.failures=state.failures-1
   if silent then return else error('typed UObject null setter rejected')end
  end
  store[k]=v
 end})
 return state,store
end
local function unchanged(s,original,pp,component)
 assert(s.vision==nil and vision.applied(s,0),'OFF must be acknowledged after teardown')
 assert(pp.bOverride_ColorGradingLUT==false and component.PostProcessBlendWeight==.37)
 for _,key in ipairs({'AutoExposureBias','ColorGradingIntensity','BloomIntensity'})do
  assert(pp[key]==original[key]and pp['bOverride_'..key]==original['bOverride_'..key],key..' restore')
 end
 assert(#pp.WeightedBlendables.Array==1,'palette pins must release after acknowledged restore')
end
local s,pp,original,component=readyNight();selected(s,0);unchanged(s,original,pp,component)
assert(analogCalls==0,'normal night OFF cannot require analog recomposition')
print('PASS actual main normal night OFF restores all owned fields with constant analog settings')
for _,silent in ipairs({false,true})do
 s,pp,original,component=readyNight();local state=typedPost(pp,1,silent)
 selected(s,0)
 assert(s.vision and s.vision.legacyStopping and not vision.applied(s,0),'rejected field restore must retain ownership/ACK debt')
 assert(pp.bOverride_ColorGradingLUT==false,'value setter failure must not skip disabling our override')
 assert(s.visionApplied~=0,'main must not cache desired OFF before actual restoration')
 tick(s,1);unchanged(s,original,pp,component);assert(s.visionApplied==0 and state.failures==0)
end
print('PASS typed throwing/silent null restoration retains owned debt and retries to actual OFF without analog toggle')
s,pp,original,component=readyNight();local state=typedPost(pp,100)
selected(s,0);for i=1,20 do tick(s,i)end
assert(s.vision and s.vision.restoreAttempts==8 and not vision.applied(s,0),'persistent failure is bounded and never acknowledged as OFF')
local writes=state.writes;for i=21,40 do tick(s,i)end;assert(state.writes==writes,'exhausted debt cannot write forever')
vision.abandon(s)
print('PASS persistent camera setter failure stops after eight owned attempts with explicit pending debt')

s,pp,original,component=readyNight();local ppState=typedPost(pp,0)
local foreignPP={marker='foreign'};local foreign=f.object({PostProcessSettings=foreignPP,PostProcessBlendWeight=.72})
s.camera=f.object({CameraComponent=foreign})
local report=vision.restore(s)
assert(report.cameraRevoked and ppState.writes==0 and foreignPP.marker=='foreign'and foreign.PostProcessBlendWeight==.72,'camera replacement must not inherit restoration setters/pin cleanup')
print('PASS replaced camera rejects all captured postprocess/pin setters and preserves foreign host')

for _,kind in ipairs({'actor-getter','host-getter','value-setter','pin-count'})do
 local ns,np,_,nc=readyNight();local retired,stale=false,0;local oldActor=ns.camera
 local foreign=f.object({CameraComponent=f.object({PostProcessSettings={},PostProcessBlendWeight=.72})})
 local function retire()retired=true;ns.camera=foreign end
 local values={};for k,x in pairs(np)do values[k]=x;np[k]=nil end
 setmetatable(np,{__index=values,__newindex=function(_,k,x)
  if retired then stale=stale+1 end
  values[k]=x
  if kind=='value-setter'and k=='ColorGradingLUT'and x==nil then retire()end
 end})
 if kind=='actor-getter'then function oldActor:GetFName()if not retired then retire()end;return self.fname end
 elseif kind=='host-getter'then
  rawset(nc,'PostProcessSettings',nil);setmetatable(nc,{__index=function(_,k)if k=='PostProcessSettings'then retire();return np end end})
 elseif kind=='pin-count'then
  local arr=values.WeightedBlendables.Array
  values.WeightedBlendables.Array=setmetatable({}, {__index=function(_,k)
   if k=='GetArrayNum'then return function()local n=arr:GetArrayNum();retire();return n end end
   if k=='Empty'then return function()if retired then stale=stale+1 end;arr:Empty()end end
   return arr[k]
  end,__newindex=function(_,k,x)if retired then stale=stale+1 end;arr[k]=x end})
 end
 vision.restore(ns)
 assert(retired and stale==0,'retirement inside '..kind..' must fence later PP/pin mutations')
 assert(foreign.CameraComponent.PostProcessBlendWeight==.72)
end
print('PASS retirement inside final identity/host/value/pin getters fences subsequent captured-host mutations')

-- Reuse the shipping-oriented backend fixture rather than mirroring native
-- pending/restore/idle logic in a desired-mode stub.
local nativePrefix=assert(read('tests/thermal_vision_integration_test.lua'):match('^(.-)local function fieldComponent'))
local make,nativeVision=assert(load(nativePrefix..'\nreturn fixture,vision','@actual-native-vision-fixture','t',_ENV))()
local nativeApply=assert(load(source..'\nreturn applyCameraEffects','@actual-main-native-off','t',{
 vision=nativeVision,cfg=cfg,activeVisionMode=function(s)return s.requestedMode end,
 updateThermalRenderOrder=function()end,analog={apply=function()analogCalls=analogCalls+1 end},log=function()end,pcall=pcall,tostring=tostring}))()
local function prepareNative(failures)
 local a=make();local component=a.component
 local initial=string.unpack('f',string.pack('f',component.PostProcessBlendWeight));local weight=initial
 rawset(component,'PostProcessBlendWeight',nil)
 local state={fails=failures,restores=0,initial=initial}
 setmetatable(component,{__index=function(_,k)if k=='PostProcessBlendWeight'then return weight end end,
  __newindex=function(t,k,v)
   if k~='PostProcessBlendWeight'then rawset(t,k,v);return end
   assert(type(v)=='number','typed FloatProperty requires a number')
   if v==initial then state.restores=state.restores+1;if state.fails>0 then state.fails=state.fails-1;error('typed float setter rejected')end end
   weight=string.unpack('f',string.pack('f',v))
  end})
 a.start(3);local s=a.session;s.analogApplied=false;s.analogStyleApplied=0;s.visionApplied=3;s.requestedMode=3
 return a,state
end

for _,failures in ipairs({0,1})do
 local a,w=prepareNative(failures);local s=a.session;s.requestedMode=0;nativeApply(s)
 assert(s.vision and not nativeVision.applied(s,0)and s.visionApplied~=0,'pending native OFF is not applied OFF')
 for i=1,12 do a.run(1);nativeApply(s);if nativeVision.applied(s,0)then break end end
 assert(nativeVision.applied(s,0)and s.visionApplied==0 and a.model.state=='idle')
 assert(a.stops==1,'pending OFF retries must not restart native cleanup')
 assert(w.restores==failures+1 and a.component.PostProcessBlendWeight==w.initial,'native camera scalar restoration retries/readback')
end
assert(analogCalls==0)
print('PASS actual main/native thermal OFF completes once, including one failed camera weight restoration, without analog change')
local a,w=prepareNative(100);a.session.requestedMode=0;nativeApply(a.session)
for i=1,20 do a.run(1);nativeApply(a.session)end
assert(w.restores==8 and a.stops==1 and not nativeVision.applied(a.session,0))
assert(nativeVision.nativeStatus(a.session).state=='debt','persistent native weight failure must remain explicit debt')
local attempts=w.restores;for i=1,10 do a.run(1);nativeApply(a.session)end;assert(w.restores==attempts)
nativeVision.abandon(a.session)
print('PASS persistent native weight failure is bounded without restarting stop or advertising OFF')

local b=prepareNative(0);b.session.requestedMode=0;nativeApply(b.session);b.run(1)
b.session.requestedMode=3;nativeApply(b.session)
for _=1,24 do b.run(1);nativeApply(b.session);if nativeVision.applied(b.session,3)then break end end
assert(nativeVision.applied(b.session,3)and b.session.visionApplied==3 and b.starts==2 and b.stops==1,'returning to last ACK mode during OFF must queue latest request without restarting cleanup')
assert(analogCalls==0)
print('PASS native3 to pending OFF to3 honors latest request even when desired equals the previous ACK')

-- The user switched the menu to Off. Consume that exact environment protocol,
-- real settings save, actual executeCommand vision branch, activeVisionMode,
-- and camera-effects closure; the only file is an in-memory fixture handle.
local mainText=read('mod/Scripts/main.lua')
local hold=assert(mainText:match('(local function holdMode%(name,index%).-)%s*local function activeVisionMode'))
local active=assert(mainText:match('(local function activeVisionMode%(s%).-)%s*local observationOptions'))
local branch=assert(mainText:match("(    local sensor=command:match%('%^FPVVision.-)    local anomaly=command:match"))
local environment=dofile('mod/Scripts/environment.lua');local settings=dofile('mod/Scripts/vision_settings.lua')
local function menu(s,v,initial)
 local stored;local fakeRoot='C:/fixture-owned-vision/'
 local env={session=s,vision=v,cfg=cfg,root=fakeRoot,visionSettings=settings,
  actionModes={vision=1},pilot={keys={[8]=86}},experiments={},pairs=pairs,
  updateThermalRenderOrder=function()end,analog={apply=function()analogCalls=analogCalls+1 end},log=function()end,pcall=pcall,tostring=tostring}
 local script='local visionMode='..initial..'\n'..hold..'\n'..active..'\n'..[[
local function refreshObservationOptions()end
local function execute(command)
]]..branch..'\n'..[[
end
]]..'\n'..source..'\nreturn execute,applyCameraEffects,activeVisionMode'
 local execute,effects,selectedMode=assert(load(script,'@actual-menu-vision-command','t',env))()
 local function off()
  local id,command=environment.parse('17 vision 0');assert(id=='17'and command=='FPVVision 0')
  local open=io.open
  io.open=function(path,mode)
   if path~=fakeRoot..'vision-settings.txt'then return open(path,mode)end
   assert(mode=='w');return{write=function(_,text)stored=text;return true end,close=function()return true end}
  end
  local ok,result=pcall(execute,command);io.open=open;assert(ok and result and stored=='0\n')
  assert(selectedMode(s)==0,'menu Off must produce actual active mode0 even in saved hold mode')
  effects(s)
 end
 return off,effects
end
for _,failure in ipairs({0,1})do
 local ns,np,no,nc=readyNight();typedPost(np,failure)
 local off,effects=menu(ns,vision,1);off()
 for i=1,10 do vision.update(ns,i/35);effects(ns);if vision.applied(ns,0)then break end end
 unchanged(ns,no,np,nc);assert(ns.visionApplied==0)
 local t=prepareNative(failure);local offThermal,effectsThermal=menu(t.session,nativeVision,3);offThermal()
 for i=1,12 do t.run(1);effectsThermal(t.session);if nativeVision.applied(t.session,0)then break end end
 assert(nativeVision.applied(t.session,0)and t.session.visionApplied==0 and t.stops==1)
end
assert(analogCalls==0)
print('PASS real menu vision0 protocol/settings/executeCommand/activeVisionMode switches Night and thermal OFF, including rejected writes, at unchanged analog')
