local source=arg[1]or'mod/Scripts/world_distance.lua'
local mode=arg[2]or'all'
local R=dofile('mod/Scripts/resource_guard.lua')
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=true
local factory=dofile('tests/essential_ground_route_test.lua')
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=nil
local function fixture()
 local f=factory();f.complete=true;local seq,packet=0,nil;local rawOpen=io.open
 f.guard=R.new('essential-resource/',function()end,function(_,symbol)if symbol=='zonefpv_resources_poll'then return function()end end end)
 function f.poll(t,used,fresh)
  if fresh~=false then seq=seq+1;packet=string.format('ZFPVR12 %d 4096 12000 1 %d 786432 0 1',seq,used or 550000)end
  io.open=function(name,...)
   if name=='essential-resource/native-resources-status.txt'then return{read=function()return packet end,close=function()end}end
   return rawOpen(name,...)
  end
  local ok,_,sample=pcall(f.guard.update,f.guard,t,true);io.open=rawOpen;assert(ok)
  return sample
 end
 function f.step(t,used,fresh)local sample=f.poll(t,used,fresh);return f.tick(t,sample),sample end
 function f.closeAll()f.close();f.guard:close()end
 return f
end
local n=0
local function test(name,fn)if mode=='all'or mode==name then fn();n=n+1;print('PASS '..name)end end
test('actual-resource-held-details-complete-essential-ground',function()
 local f=fixture();local finished
 for i=0,230 do
  local t=i/10;local _,sample=f.step(t,550000-i*10)
  assert(not sample.objectFallback and not sample.objectIncreaseLimited)
  if f.s.farDistanceRamp.selection==6 and not f.s.farDistanceInfo.pending then finished=t;break end
 end
 assert(finished and finished<23 and f.s.distanceRamp.selection==0)
 assert(f.values['wp.Runtime.LoadingRangeTerrain']==254000 and f.values['wp.Runtime.LoadingRangeHLOD_Terrain']==2235200
  and f.values['fg.CullDistanceScale.Trees']==1 and f.values['fg.CullDistanceScale.DistantTrees']==10,
  'while optional detail is held, actual10x Terrain/HLOD/billboards must progress with native near, rather than a4km full-normal request')
 assert(#f.components==1 and #f.component.TargetGrids==5 and f.component.Shapes[1].bUseGridLoadingRange)
 print(string.format('MODEL actualR continuous reclamation,detailheld: five-grid essential cohort %.1fs; WP completion only',finished))
 f.closeAll()
end)
test('ample-official-budget-resumes-detail-and-preserves-foreign-main',function()
 local f=fixture()
 for i=0,300 do f.step(i/10,400000)end
 assert(f.s.farDistanceRamp.selection==6 and f.s.distanceRamp.selection==6 and not f.M.status(f.s).pending)
 assert(f.values['wp.Runtime.LoadingRangeMainGrid']==63000 and f.values['wp.Runtime.LoadingRangeHLOD_MainGrid']==215900)
 assert(f.values['wp.Runtime.LoadingRangeTerrain']==254000 and f.values['fg.CullDistanceScale.Trees']==1)
 f.values['wp.Runtime.LoadingRangeMainGrid']=7777
 for i=301,330 do f.step(i/10,400000)end
 f.closeAll();assert(f.values['wp.Runtime.LoadingRangeMainGrid']==7777 and f.values['wp.Runtime.LoadingRangeHLOD_MainGrid']==-1)
end)
test('actual-forecast-gates-deferred-config-register-and-enable',function()
 for _,phase in ipairs({'configure','register','enable'})do
  local f=fixture();local t=0
  if phase=='enable'then
   f.hook=function(label)if label=='call:camera:FinishAddComponent'then f.hook=nil;f.s.exitRequestClock=f.now end end
  end
  for i=0,40 do t=i/10;f.step(t,400000)
   if f.s.worldDistance and f.s.worldDistance.treeArea and f.s.worldDistance.treeArea.phase==phase then break end
  end
  local a=f.s.worldDistance.treeArea;assert(a.phase==phase)
  f.s.exitRequestClock=nil
  local sample
  -- Poll the unmodified resource module while this deferred phase is idle.
  for i=1,8 do sample=f.poll(t+i/10,400000+i*6000)end
  assert(sample.objectIncreaseLimited and not sample.objectFallback)
  f.tick(t+.8,sample)
  if phase=='configure'then assert(not f.component.registered and #f.component.TargetGrids==0)
  elseif phase=='register'then assert(not f.component.registered)
  else assert(f.component.registered and not f.component.enabled)end
  f.closeAll()
 end
end)
test('actual-stale-and-genuine-fallback-remain-authoritative',function()
 local f=fixture();local t
 for i=0,220 do t=i/10;f.step(t,400000);if f.s.farDistanceRamp.selection==6 and not f.s.farDistanceInfo.pending then break end end
 assert(f.s.farDistanceRamp.selection==6)
 f.step(t+2,400000,false)
 assert(f.s.farDistanceRamp.selection==0 and f.component.dead,'stale official observation cannot retain new essential loading')
 f.closeAll()
 f=fixture()
 for i=0,160 do t=i/10;f.step(t,400000);if f.s.farDistanceRamp.selection==6 and not f.s.farDistanceInfo.pending then break end end
 local fallback
 for i=1,100 do local _,sample=f.step(t+i/10,400000+i*6000);if sample.objectFallback then fallback=sample;t=t+i/10;break end end
 assert(fallback and fallback.maximum-R.claimed(fallback)>65536)
 assert(f.s.farDistanceRamp.selection==0 and f.component.dead and f.values['fg.CullDistanceScale.Trees']==1)
 local count=#f.components;f.close()
 for i=1,40 do local _,sample=f.step(t+i/10,400000);assert(sample.objectFallback and #f.components==count,'exit/reentry cannot discard the official recovery latch')end
 f.closeAll()
end)
assert(n>0,'unknown essential resource group')
print('PASS '..n..' actual resource/essential source groups; synthetic Native packets and world bindings, no runtime object-cost or GPU claim')
