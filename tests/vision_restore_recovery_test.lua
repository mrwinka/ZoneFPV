-- Actual vision module, actual main camera-effects closure, typed-property faults.
-- A temporary cleanup rejection must not permanently veto every later sensor.
local function read(path)local f=assert(io.open(path,'rb'));local s=f:read('*a');f:close();return s end
ZONEFPV_VISION_FIXTURE_ONLY=true
local f=dofile('tests/vision_test.lua')
ZONEFPV_VISION_FIXTURE_ONLY=nil
local vision=f.vision
local source=assert(read('mod/Scripts/main.lua'):match('(local function applyCameraEffects%(s%).-)%s*local function protectEntry'))
local cfg={analog_enabled=false,analog_style=0};local analogCalls=0;local now=0
local function effects(v)
 return assert(load(source..'\nreturn applyCameraEffects','@actual-main-recovery','t',{
  vision=v,cfg=cfg,activeVisionMode=function(s)return s.requestedMode end,
  updateThermalRenderOrder=function()end,analog={apply=function()analogCalls=analogCalls+1 end},
  log=function()end,pcall=pcall,tostring=tostring}))()
end
local apply=effects(vision)
local function select(s,mode)s.requestedMode=mode;apply(s)end
local function tick(s,t)now=t;vision.update(s,t);apply(s)end
local function night()
 now=0;cfg.analog_enabled=false;cfg.analog_style=0;vision.clock=function()return now end
 local s,pp,original,component=f.session();s.analogApplied=false;s.analogStyleApplied=0
 select(s,1);for i=1,5 do tick(s,i/35)end
 assert(vision.applied(s,1),'night must first render')
 return s,pp,original,component
end
local function typedPP(pp,failures)
 local data={};for k,v in pairs(pp)do data[k]=v;pp[k]=nil end
 local state={fails=failures,writes=0,rejected=0}
 setmetatable(pp,{__index=data,__newindex=function(_,k,v)
  state.writes=state.writes+1
  if k=='ColorGradingLUT'and v==nil and state.fails>0 then
   state.fails=state.fails-1;state.rejected=state.rejected+1;error('temporary typed UObject setter failure')
  end
  data[k]=v
 end})
 return state
end
local function offBurst(s)
 select(s,0);for _=1,15 do tick(s,now)end
 assert(s.vision and s.vision.restoreAttempts==8,'only eight immediate owned attempts')
end
local passed=0;local focus=os.getenv('ZONEFPV_VISION_RETRY_FOCUS')
local function test(name,fn)if focus and not name:find(focus,1,true)then return end;fn();passed=passed+1;print('PASS '..name)end
test('legacy temporary rejection after eight attempts recovers all sensors and analog without restart',function()
 local s,pp,_,component=night();local state=typedPP(pp,10);offBurst(s)
 -- Change both controls while cleanup still owns the prior camera. The actual
 -- main closure must preserve the request until it can compose safely.
 s.requestedMode=1;cfg.analog_style=1;apply(s)
 local writes=state.writes;for _=1,100 do tick(s,now)end
 assert(state.writes==writes,'no retry burst while wall clock has not advanced')
 for i=1,7 do tick(s,i+1)end
 assert(vision.applied(s,1)and s.analogStyleApplied==1,'legacy temporary failure must recover after bounded backoff')
 assert(state.rejected==10 and component.PostProcessBlendWeight==1)
 select(s,0);assert(vision.applied(s,0));cfg.analog_style=0
end)
test('persistent legacy failure remains rate bounded and retired host is released even before next retry',function()
 local s,pp=night();local state=typedPP(pp,1000);offBurst(s)
 local rejected=state.rejected
 for i=1,1000 do tick(s,.2+i*.0001)end
 assert(state.rejected==rejected,'persistent failure cannot retry at frame frequency')
 for i=1,5 do tick(s,i+1);for _=1,50 do tick(s,i+1)end end
 assert(state.rejected<=8+5,'at most one slow attempt per elapsed second')
 local retiredWrites=state.writes
 local foreign=f.object({CameraComponent=f.object({PostProcessSettings={},PostProcessBlendWeight=.75})})
 s.camera=foreign;vision.restore(s)
 assert(s.vision==nil and state.writes==retiredWrites,'exhausted cleanup must still recognize owner revocation')
 assert(foreign.CameraComponent.PostProcessBlendWeight==.75)
end)

-- The shipping-oriented integration fixture uses actual vision/nativePump;
-- only the transport/backend bookkeeping model is injected, not desired ACKs.
local prefix=assert(read('tests/thermal_vision_integration_test.lua'):match('^(.-)local function fieldComponent'))
local make,nativeVision=assert(load(prefix..'\nreturn fixture,vision','@native-recovery-fixture','t',_ENV))()
local nativeApply=effects(nativeVision)
local function native(failures)
 now=0;cfg.analog_enabled=false;cfg.analog_style=0;nativeVision.clock=function()return now end
 local a=make();local component=a.component
 local initial=string.unpack('f',string.pack('f',component.PostProcessBlendWeight));local weight=initial
 rawset(component,'PostProcessBlendWeight',nil)
 local state={fails=failures,restores=0,initial=initial}
 setmetatable(component,{__index=function(_,key)if key=='PostProcessBlendWeight'then return weight end end,
  __newindex=function(t,key,value)
   if key~='PostProcessBlendWeight'then rawset(t,key,value);return end
   if value==initial then state.restores=state.restores+1;if state.fails>0 then state.fails=state.fails-1;error('temporary typed float setter failure')end end
   weight=string.unpack('f',string.pack('f',value))
  end})
 a.start(3);local s=a.session;s.requestedMode=3;s.visionApplied=3;s.analogApplied=false;s.analogStyleApplied=0
 local function run(t,n)now=t;for _=1,n or 1 do a.run(1);nativeApply(s)end end
 return a,state,run
end
test('native temporary scalar rejection after eight attempts recovers latest palette then night and OFF',function()
 local a,state,run=native(10);local s=a.session;s.requestedMode=0;nativeApply(s);run(0,25)
 assert(state.restores==8 and s.vision and not nativeVision.applied(s,0))
 s.requestedMode=7;nativeApply(s)
 for i=1,5 do run(i+1,12)end
 assert(nativeVision.applied(s,7),'native temporary failure must recover after bounded backoff')
 assert(state.restores==11 and a.starts==2 and a.stops==1,'cleanup retry cannot restart stop or replace an owned generation')
 s.requestedMode=1;nativeApply(s);run(8,15)
 assert(nativeVision.applied(s,1),'native cleanup must permit ordinary night after palette switching')
 s.requestedMode=0;nativeApply(s);assert(nativeVision.applied(s,0))
end)
test('persistent native scalar fault is rate bounded and true backend debt is never erased',function()
 local a,state,run=native(1000);local s=a.session;s.requestedMode=0;nativeApply(s);run(0,25)
 assert(state.restores==8 and nativeVision.nativeStatus(s).state=='debt')
 for i=1,200 do run(i*.0001)end;assert(state.restores==8)
 for i=1,4 do run(i+1,50)end;assert(state.restores<=12 and a.stops==1)
 a.view=false;run(8);assert(s.vision==nil,'retired native host cannot retain a global sensor veto')
 local b,_,step=native(0);b.session.requestedMode=0;nativeApply(b.session)
 function b.model:step()self.state='debt';self.reason='exact native field ownership unresolved' end
 step(0,30)
 assert(b.session.vision and nativeVision.nativeStatus(b.session).state=='debt')
 b.session.requestedMode=1;nativeApply(b.session);step(20,20)
 assert(b.session.vision.native and not nativeVision.applied(b.session,1),'provider debt must never be relabeled clean or transfer to legacy')
 nativeVision.abandon(b.session)
end)
test('repeated native palettes and night OFF retain clean lifetime ordering without analog toggles',function()
 local a,_,run=native(0);local s=a.session
 for _,mode in ipairs({4,0,1,3,7,0,1,14,13,5,0,3,6,11,0,1,3,4,0})do
  s.requestedMode=mode;nativeApply(s);run(now+.1,20)
  assert(nativeVision.applied(s,mode),'actual mode ACK after repeated transition '..mode)
 end
 assert(a.stops==a.starts and s.vision==nil,'all accepted native generations closed once')
end)
assert(passed>0);print('PASS vision cleanup recovery groups '..passed)
