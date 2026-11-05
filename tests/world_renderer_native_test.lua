local source=arg[1]or'mod/Scripts/world_distance.lua'
local mode=arg[2]or'all'
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=true
local factory=dofile('tests/essential_ground_route_test.lua')
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=nil
local render='r.ViewDistanceScale'
local function sample(t)
 return{known=true,seq=math.floor(t*10000)+1,observed=t,ram=4096,commit=12000,projectedCommit=12000,
  used=400000,maximum=786432,reusable=0,reusableKnown=true,capacityState=1,projectedObjects=400000,
  objectBudgetKnown=true,objectSettled=true,objectFallback=false,objectIncreaseLimited=false}
end
local function fixture(original)
 local f=factory();f.complete=true;f.values[render]=original or 1
 function f.legacy(t)
  f.M.updateRender(f.s,f.sys,6,function()end,t or 0,sample(t or 0))
  assert(f.s.renderDistance.original==original or f.s.renderDistance.original==1)
  assert(f.values[render]==math.min(10,(original or 1)*10))
  f.events={}
 end
 return f
end
local function noGeometry(f)
 assert(#f.components==0 and not f.s.farDistanceRamp,'renderer restoration must close before any essential stage/provider')
 for _,event in ipairs(f.events)do assert(not event:find('cvar-write:wp.',1,true))end
end
local n=0
local function test(name,fn)if mode=='all'or mode==name then fn();n=n+1;print('PASS '..name)end end
test('shader-fade-gap-regression-and-exact-baseline',function()
 for _,original in ipairs({1,.8,2.8})do
  local f=fixture(original);f.tick(0)
  assert(f.values[render]==original,'world range must not multiply the renderer: it also multiplies billboard minimum fade-IN')
  local t=f.untilTrue(function()return f.s.farDistanceRamp.selection==6 and not f.s.farDistanceInfo.pending end,.1,35)
  assert(f.values[render]==original and f.values['fg.CullDistanceScale.Trees']==1 and f.values['fg.CullDistanceScale.DistantTrees']==10)
  assert(f.values['wp.Runtime.LoadingRangeBakedFoliageGrid']==500000 and #f.s.worldDistance.treeArea.object.__raw.TargetGrids==1
   and f.s.worldDistance.treeArea.object.__raw.TargetGrids[1].name=='BakedFoliageGrid')
  local feedback=f.M.feedback(f.s,6)
  assert(feedback.selected==6 and feedback.renderKnown and feedback.renderMilli==1000 and feedback.renderState==1
   and not feedback.renderClamped and feedback.farMilli==10000 and not feedback.restoring)
  for _,event in ipairs(f.events)do assert(not event:find('cvar-write:'..render..'=',1,true),'native renderer policy must not acquire a selected-times-scale lease')end
  if original==1 then
   local treeDistance=450000;local oldShaderFadeEnd=60000*10
   assert(treeDistance<oldShaderFadeEnd and treeDistance<500000,'counterexample must be inside requested WP coverage yet hidden by old shader fade-IN')
   assert(treeDistance>=60000*f.values[render],'preserving native renderer removes the added fade-IN gap')
  end
  print(string.format('MODEL originalrenderer%.2f, essentialcohort%.1fs, no shader-scaled inner gap introduced; no GPU claim',original,t))
  f.close();assert(f.values[render]==original)
 end
end)
test('legacy-owned-renderer-restores-before-essential-admission',function()
 for _,changes in ipairs({{}, {known=false},{commit=100,projectedCommit=100,memoryFallback=true,objectFallback=true}})do
  local f=fixture(.8);f.legacy(0)
  f.tick(.1,changes)
  assert(f.values[render]==.8 and not f.s.renderRestorePending)
  local restoreAt,loadAt
  for i,event in ipairs(f.events)do
   if event=='cvar-write:'..render..'=.8'or event=='cvar-write:'..render..'=0.8'then restoreAt=i end
   if event=='call:camera:AddComponentByClass'or event:find('cvar-write:wp.',1,true)then loadAt=loadAt or i end
  end
  assert(restoreAt and(not loadAt or restoreAt<loadAt),'exact original restore must precede any loading mutation')
  assert(f.s.renderDistanceStatus.available and f.s.renderDistanceStatus.multiplier==1 and not f.s.renderDistanceStatus.limited,
   'native renderer policy must not display an invented memory clamp')
  if changes.known==false or changes.objectFallback then assert(#f.components==0)end
  f.close()
 end
end)
test('denied-and-ambiguous-restoration-fence-stage-confirmation',function()
 for _,failure in ipairs({'deny','throw-after','readback'})do
  local f=fixture();f.legacy(0);local execute=f.sys.ExecuteConsoleCommand;local get=f.sys.GetConsoleVariableFloatValue
  local fail=true;local afterWrite=false
  f.sys.ExecuteConsoleCommand=function(self,pc,cmd,owner)
   if cmd:match('^r%.ViewDistanceScale 1$')and fail then
    if failure=='deny'then return end
    execute(self,pc,cmd,owner);afterWrite=true
    if failure=='throw-after'then error('ambiguous renderer restore')end
    return
   end
   return execute(self,pc,cmd,owner)
  end
  f.sys.GetConsoleVariableFloatValue=function(self,name)
   if name==render and fail and afterWrite and failure=='readback'then error('restore readback unavailable')end
   return get(self,name)
  end
  f.tick(.1);noGeometry(f)
  local status=f.M.status(f.s);assert(status.pending and status.restoring and status.render.pending and not status.render.available)
  assert(f.s.renderDistance.original==1,'failed restoration must retain captured original and attempted intent')
  fail=false;f.tick(.7)
  assert(f.values[render]==1 and not f.s.renderRestorePending and #f.components==1)
  f.close()
 end
end)
test('fresh-detached-debt-before-new-baseline-or-provider',function()
 local f=fixture(.8);f.legacy(0);local old=f.s;f.M.detachRender(old)
 assert(f.M.hasRenderDebt()and not old.renderDistance)
 f.s={pc={},world=old.world,camera=old.camera};local get=f.sys.GetConsoleVariableFloatValue;local failed=true
 f.sys.GetConsoleVariableFloatValue=function(self,name)if name==render and failed then error('fresh getter unavailable')end;return get(self,name)end
 f.tick(.1);noGeometry(f);assert(f.M.hasRenderDebt()and f.M.status(f.s).pending)
 failed=false;f.tick(.7)
 assert(not f.M.hasRenderDebt()and f.values[render]==.8 and #f.components==1)
 f.close()
end)
test('foreign-renderer-is-released-never-forced-to-one',function()
 for _,external in ipairs({0,2.1,20})do
  local f=fixture(.8);f.legacy(0);f.values[render]=external;f.events={};f.tick(.1)
  assert(f.values[render]==external and f.s.renderDistanceStatus.foreign and not f.s.renderDistance.original)
  for _,event in ipairs(f.events)do assert(not event:find('cvar-write:'..render..'=',1,true))end
  f.close();assert(f.values[render]==external)
 end
end)
test('failed-renderer-restore-cannot-block-active-safety-reductions',function()
 for _,changes in ipairs({{objectFallback=true},{commit=100,projectedCommit=100,memoryFallback=true},{known=false},{exit=true}})do
  local f=fixture();local t=f.untilTrue(function()return f.s.farDistanceRamp.selection==6 and not f.s.farDistanceInfo.pending end,0,35)
  f.legacy(t+.1);local execute=f.sys.ExecuteConsoleCommand
  f.sys.ExecuteConsoleCommand=function(self,pc,cmd,owner)
   if cmd:match('^r%.ViewDistanceScale 1$')then return end
   return execute(self,pc,cmd,owner)
  end
  if changes.exit then f.s.exitRequestClock=t+.2 end
  local old=f.component
  for i=1,25 do f.tick(t+.2+i/10,changes)end
  assert(old.dead and f.s.farDistanceRamp.selection==0 and f.values['fg.CullDistanceScale.DistantTrees']==1,
   'failed renderer restoration may fence loading but cannot keep an existing source enabled under pressure or exit')
  for _,suffix in ipairs({'Terrain','HLOD_Terrain','TreesEnv','BakedFoliageGrid','HLOD_TreesEnv'})do
   assert(f.values['wp.Runtime.LoadingRange'..suffix]==-1,'safety reduction must restore essential ranges even while renderer restoration remains denied')
  end
  assert(f.s.renderRestorePending and f.M.status(f.s).pending and not f.M.status(f.s).render.available)
  f.sys.ExecuteConsoleCommand=execute;f.close();assert(f.values[render]==1)
 end
end)
test('retirement-on-renderer-read-or-write-stops-old-binding',function()
 for _,boundary in ipairs({'read','write'})do
  local f=fixture();f.legacy(0);local live=true;local retired=false;local later=0
  local get,execute=f.sys.GetConsoleVariableFloatValue,f.sys.ExecuteConsoleCommand
  f.sys.GetConsoleVariableFloatValue=function(self,name)
   if retired then later=later+1 end
   local value=get(self,name)
   if name==render and boundary=='read'and live then live=false;retired=true end
   return value
  end
  f.sys.ExecuteConsoleCommand=function(self,...)
   if retired then later=later+1 end
   local result=execute(self,...)
   if boundary=='write'and live then live=false;retired=true end
   return result
  end
  local _,why=f.M.update(f.s,f.sys,6,function()end,.1,false,sample(.1),false,function()return live end)
  assert(why=='owner_retired'and later==0 and #f.components==0,'retirement boundary must prevent old renderer readback or geometry activity')
  f.M.detachRender(f.s);retired=false;live=true
  assert(f.M.restoreRenderFresh(f.sys,{},function()end)and f.values[render]==1)
 end
end)
assert(n>0,'unknown mode');print('ALL '..n..' world renderer native-policy groups passed')
