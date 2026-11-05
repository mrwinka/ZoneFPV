-- Execute the exact production writer block with bounded scalar/file fixtures.
-- This does not load main, run the game, or manufacture GPU/FPS measurements.
local path=arg[1]or'mod/Scripts/main.lua'
local file=assert(io.open(path,'rb'));local source=file:read('*a');file:close()
local begin=assert(source:find('        if clock()>=perfNext then',1,true))
begin=assert(source:find('            pcall(function()',begin,true))
local ending=assert(source:find('\n            perfTotal,perfMax,perfCount=0,0,0',begin,true))
local block=source:sub(begin,ending-1)
local function fixture(restore,fault)
 local state={content='previous complete report',opens=0,writes=0,closes=0,errors={}}
 local env=setmetatable({
  root='fixture/',session=nil,lastVisionRestore=restore,perfCount=2,perfTotal=12,perfMax=8,
  cameraTime=1,cameraUpdates=30,cameraGap=.05,
  schedulerGap={count=2,total=30,max=20},stageStats={input={count=2,total=3,max=2}},
  localController={discoveries=1,cacheHits=2,rebindings=0},inputFrameCounts={reads=2,parses=2},
  resourceGuard={sample={ram=800,commit=2600,observed=19}},clock=function()return 20 end,
  io={open=function(name,mode)
   assert(name=='fixture/performance.txt'and mode=='w');state.opens=state.opens+1;state.content=''
   return{write=function(_,text)
    state.writes=state.writes+1
    if fault=='write-throw'then error('injected write failure')end
    if fault=='write-nil'then return nil,'injected write failure'end
    state.content=state.content..text;return true
   end,close=function()
    state.closes=state.closes+1
    if fault=='close-throw'then error('injected close failure')end
    if fault=='close-nil'then return nil,'injected close failure'end
    return true
   end}
  end},
 },{__index=_G})
 env.pcall=function(fn,...)
  local result=table.pack(pcall(fn,...))
  if not result[1]then state.errors[#state.errors+1]=tostring(result[2])end
  return table.unpack(result,1,result.n)
 end
 if fault=='format'then env.localController.discoveries=nil end
 assert(load(block,'@actual-main-performance-writer','t',env))()
 return state
end
local debt=fixture({mode=3,ok=false,stats={nativeDebt={state='retained'},restored=false}})
assert(#debt.errors==0 and debt.opens==1 and debt.closes==1
 and debt.content:find('last_vision_restore_ms=unavailable',1,true)
 and debt.content:find('last_vision_update_max_ms=unavailable',1,true)
 and debt.content:find('last_vision_restore_ok=false',1,true),
 'Retained debt lacks measured durations; it must publish explicit unavailable fields and close the report')
assert(not debt.content:find('last_vision_restore_ms=0.000',1,true),'Unknown timing must never be reported as a measured zero')
print('PASS actual writer retained native debt: optional timings unavailable, status false, complete closed report')
local measured=fixture({mode=3,ms=12.25,updateMaxMs=4.5,ok=true,stats={restored=2}})
assert(#measured.errors==0 and measured.opens==1 and measured.closes==1
 and measured.content:find('last_vision_restore_ms=12.250',1,true)
 and measured.content:find('last_vision_update_max_ms=4.500',1,true)
 and measured.content:find('vision_cleanup_restored=2.000',1,true)
 and measured.content:find('callback_avg_ms=6.000',1,true))
print('PASS actual writer preserves successful measured duration, cleanup and callback metrics')
local noRestore=fixture(nil);assert(#noRestore.errors==0 and noRestore.closes==1 and not noRestore.content:find('last_vision_restore_',1,true))
local badMetric=fixture(nil,'format')
assert(badMetric.opens==0 and badMetric.content=='previous complete report'and #badMetric.errors>0,
 'All formatting must finish before opening/truncating the previous report')
print('PASS no-restore report and unrelated formatting failure preserve correct publication boundary')
for _,fault in ipairs({'write-throw','write-nil','close-throw','close-nil'})do
 local failed=fixture(nil,fault)
 assert(failed.opens==1 and failed.closes==1 and #failed.errors>0,'Writer must close exactly once after '..fault)
end
print('PASS write and close errors remain protected; every opened file closes exactly once')
