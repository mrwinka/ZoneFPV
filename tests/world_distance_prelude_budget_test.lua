local source=assert(arg[1]);local mode=arg[2]or'all'
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=true
local factory=dofile('tests/essential_ground_route_test.lua');ZONEFPV_ESSENTIAL_FIXTURE_ONLY=nil
local function healthy(extra)
 local q={used=400000,projectedObjects=400000,objectBudgetKnown=true,objectSettled=true,
  objectFallback=false,objectFallbackHard=false,objectPressureEpoch=1,objectIncreaseLimited=false,objectGrowthSlotsPerSecond=0,
  memoryFallback=false,memoryFallbackHard=false,memoryPressureEpoch=1,memoryForecastConfirmed=false}
 for k,v in pairs(extra or{})do q[k]=v end;return q
end
local function untilReady(f)
 for i=0,500 do
  local t=i*.6;f.tick(t,healthy())
  local g=f.s.worldDistance
  if g and f.s.farDistanceRamp.selection==6 and f.s.distanceRamp.selection==6 and not g.pending then return t end
 end
 local g=f.s.worldDistance
 print('MODEL stalled: components='..#f.components..'; far='..tostring(f.s.farDistanceRamp.selection)..'; world='..tostring(f.s.distanceRamp.selection)..'; pending='..tostring(g and g.pending)..'; verified='..tostring(g and g.verifiedCount)..'; cursor='..tostring(g and g.workCursor))
 for i=math.max(1,#f.logs-12),#f.logs do print(f.logs[i])end
 error('mandatory renderer validation spent the entire phase budget; no admitted work can finish')
end
local n=0
local function test(name,fn)if mode=='all'or mode==name then fn();n=n+1;print('PASS '..name)end end
test('slow-real-render-read-does-not-starve-the-phase-cursor',function()
 -- The mandatory owner/renderer validation can exceed the4ms work slice.
 -- Model6ms elapsed on that real validation route, while every official
 -- sample remains fresh. Actual M.update/provider/CVar bindings still run.
 local f=factory();f.complete=true
 local updateRender=f.M.updateRender
 f.M.updateRender=function(...)local a,b=updateRender(...);f.clock=f.clock+.006;return a,b end
 local finished=untilReady(f)
 assert(#f.components==2 and f.s.farDistanceInfo.confirmedSelection==6)
 assert(f.values['wp.Runtime.LoadingRangeBakedFoliageGrid']==500000)
 assert(f.values['wp.Runtime.LoadingRangeTerrain']==127000 and f.values['fg.CullDistanceScale.DistantTrees']==10)
 assert(f.M.feedback(f.s,6).grids==13,'all current split-cohort acknowledgements must close')
 local maximum=0;for _,frame in ipairs(f.frames)do maximum=math.max(maximum,frame.elapsed)end
 assert(maximum<.05,'a slow indivisible transaction cannot become an unlimited phase sweep')
 print(string.format('MODEL6ms mandatory validation at600ms cadence:13/13 in%.1fs; maxcallback%.1fms; synthetic, no render timing claim',finished,maximum*1000))
 f.close()
end)
test('a-refreshed-phase-budget-does-not-renew-a-stale-native-sample',function()
 local f=factory();f.complete=true
 -- Simulate a long mandatory validation before the phase is entered. The
 -- original update-start clock must still age the sample at every mutation.
 local updateRender=f.M.updateRender
 f.M.updateRender=function(...)local a,b=updateRender(...);f.clock=f.clock+1.01;return a,b end
 for i=0,25 do f.tick(i*.6,healthy())end
 for _,event in ipairs(f.events)do
  assert(not event:find('cvar-write:',1,true),'an expired budget observation cannot finance a range setter')
  assert(event~='call:camera:AddComponentByClass','an expired budget observation cannot create a source')
  assert(event~='call:component:EnableStreamingSource','an expired budget observation cannot enable a source')
 end
 f.close()
end)
test('hard-pressure-exit-and-retired-owner-still-deny-increases',function()
 for _,kind in ipairs({'memory','objects','exit','unknown'})do
  local f=factory({getCost=.006});f.complete=true;local q=healthy()
  if kind=='memory'then q.commit=1000;q.projectedCommit=1000;q.memoryFallback=true;q.memoryFallbackHard=true
  elseif kind=='objects'then q.used=730000;q.projectedObjects=730000
  elseif kind=='unknown'then q.known=false
  else f.s.exitRequestClock=0 end
  for i=0,20 do f.tick(i*.6,q)end
  assert(#f.components==0,kind..' must not admit a provider')
  for _,event in ipairs(f.events)do assert(not event:find('cvar-write:',1,true),kind..' must not increase a grid')end
  f.close()
 end
 local f=factory({getCost=.006});f.s.renderDistanceRetired=true;f.tick(0,healthy())
 assert(#f.events==0 and #f.components==0,'retired owner must not enter reflected work')
 f.close()
end)
assert(n>0)
print('PASS world prelude phase budget '..n..' groups')
