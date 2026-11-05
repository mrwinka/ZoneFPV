local source=arg[1]or'mod/Scripts/world_distance.lua'
local mode=arg[2]or'all'
ZONEFPV_TREE_AREA_FIXTURE_ONLY=true
local fixture=dofile('tests/world_distance_tree_area_test.lua')
ZONEFPV_TREE_AREA_FIXTURE_ONLY=nil
local near='fg.CullDistanceScale.Trees'
local function eq(a,b,message)assert(type(a)=='number'and math.abs(a-b)<.001,(message or'mismatch')..': '..tostring(a)..' / '..tostring(b))end
local function step(f,t,changes,selected)
 local c={objectBudgetKnown=true,objectSettled=true,objectFallback=false,objectIncreaseLimited=false}
 for k,v in pairs(changes or{})do c[k]=v end
 return f.update(t,c,selected)
end
local function untilTrue(f,predicate,start,finish)
 for i=math.floor((start or 0)*10),math.floor((finish or 40)*10)do step(f,i/10);if predicate()then return i/10 end end
 error('normal forest condition did not complete')
end
local count=0
local function test(name,fn)if mode=='all'or mode==name then fn();count=count+1;print('PASS '..name)end end
test('correct-cooked-grid-first-and-completion',function()
 local f=fixture();step(f,0)
 assert(#f.components==1,'real cooked NonDistant forest must be requested before a billboard-only lane can finish')
 assert(f.s.farDistanceRamp.selection==1 and f.s.distanceRamp.selection==0)
 for i=1,40 do step(f,i/10)end
 assert(f.component.enabled and f.component.registered)
 eq(f.component.Shapes[1].Radius,50000,'first source must be1.25x, never a deferred4km burst')
 assert(f.s.farDistanceInfo.total==4 and f.s.farDistanceInfo.verifiedCount==3 and f.s.farDistanceInfo.pending)
 assert(f.values['wp.Runtime.LoadingRangeTreesEnv']==5000,'real ActorPack trees belong to priority lane')
 eq(f.values[near],1);eq(f.values['fg.CullDistanceScale.DistantTrees'],1)
 f.complete=true
 untilTrue(f,function()local s=f.M.status(f.s);return s.requested==6 and not s.pending end,4.1,45)
 eq(f.component.Shapes[1].Radius,400000);eq(f.values[near],20/3)
 assert(f.s.farDistanceInfo.total==4 and f.s.farDistanceInfo.verifiedCount==4)
 local s=f.M.status(f.s);assert(s.total==13 and s.grids==13 and f.M.encodeFeedback(f.M.feedback(f.s,6),55))
 f.M.restore(f.s,function()end);eq(f.values[near],1);assert(f.component.dead)
end)
test('fade-union-runtime-factor-and-reduction-order',function()
 local f=fixture();f.complete=true
 local t=untilTrue(f,function()return f.component and f.component.Shapes[1]and f.component.Shapes[1].Radius==400000 and f.s.worldDistance.treeArea.complete end)
 step(f,t+.2)
 local distance=450000;local nearCombined=f.values[near]
 local ordinaryVisible=distance<=math.min(f.component.Shapes[1].Radius,60000*nearCombined)
 local distantVisible=distance>=60000*nearCombined and distance<math.min(500000,240000*f.values['fg.CullDistanceScale.DistantTrees'])
 assert(ordinaryVisible or distantVisible,'blind10x near handoff loses a previously visible tree between4km normal residency and6km distant fade-IN')
 eq(f.values[near],20/3)
 -- Cooked normal end600m and billboard fade570..600m share the near
 -- coefficient; completed normal coverage must contain its moved fade end.
 eq(60000*f.values[near],f.component.Shapes[1].Radius)
 f.values['fg.CullDistanceScale.Runtime']=2
 step(f,t+.4);assert(60000*2*f.values[near]<=f.component.Shapes[1].Radius+.01,'game-owned runtime factor must lower the owned handoff before cells')
 f.values['fg.CullDistanceScale.Runtime']=0
 step(f,t+.6);eq(f.values[near],1,'unknown/zero runtime must return the original scalar')
 f.values['fg.CullDistanceScale.Runtime']=1;step(f,t+.8)
 f.events={};step(f,t+1,nil,0)
 local nearAt,stopAt
 for i,event in ipairs(f.events)do
  if event=='cvar-write:'..near..'=1'then nearAt=i end
  if event=='call:component:DisableStreamingSource'then stopAt=i end
 end
 assert(nearAt and stopAt and nearAt<stopAt,'near fade must restore before the ordinary source unloads')
end)
test('global-pressure-stale-exit-and-recovery',function()
 local f=fixture();f.complete=true
 local t=untilTrue(f,function()return f.component and f.component.Shapes[1]and f.component.Shapes[1].Radius>=80000 end)
 local old=f.component
 step(f,t+.2,{objectFallback=true});assert(old.dead and f.s.farDistanceRamp.selection==0)
 assert(f.s.worldDistance.treeAreaRequired and f.s.worldDistance.treeAreaCounted,'pressure cannot forget the unsupported named normal grid')
 step(f,t+2,{observed=t});assert(#f.components==1,'stale sample cannot recreate loading')
 f.s.farDistanceRamp.objectCeiling=nil
 untilTrue(f,function()return #f.components==2 and f.component.enabled end,t+2.1,t+12)
 f.M.restore(f.s,function()end)
 f=fixture();step(f,0);f.s.exitRequestClock=.1
 for i=1,20 do step(f,i/10)end
 assert(#f.components==1 and not f.component.registered and not f.component.enabled,'exit must fence deferred registration and enable')
 f.M.restore(f.s,function()end)
end)
test('attempt-reservation-budget-and-ambiguous-calls',function()
 for _,event in ipairs({'call:camera:AddComponentByClass','call:camera:FinishAddComponent','call:component:EnableStreamingSource'})do
  local f=fixture();f.hook=function(label)if label==event then f.hook=nil;error('injected mutation then throw')end end
  for i=0,6 do step(f,i/10,{objectBudgetKnown=false})end
  assert(#f.components==1,'ambiguous native setup must not allocate a second provider')
  local r=f.s.farDistanceRamp
  assert(r.lastAttemptedLoadAt~=nil and r.lastWriteSeq~=nil,'allocation/registration attempt must reserve its actual Native publication before native call')
  f.M.restore(f.s,function()end)
 end
 local f=fixture();local clock=0;f.M.clock=function()return clock end
 f.hook=function(label)if label:match('^cvar%-write:wp%.Runtime%.LoadingRange')then clock=clock+.005 end end
 step(f,0)
 assert(#f.components==1 and not f.component.registered and #f.component.Shapes==0,
  'the first fair provider allocation may precede the CVar row; its exhausted slice cannot then configure/register another phase')
end)
test('cancelled-provider-pure-debt-and-custom-baseline',function()
 for _,event in ipairs({'call:camera:AddComponentByClass','call:camera:FinishAddComponent','call:component:EnableStreamingSource','set:shape:Radius'})do
  local f=fixture({near=2.8});f.complete=true;f.cancel=event
  local retired=false
  for i=0,200 do local _,why=step(f,i/10);if why=='owner_retired'then retired=true;break end end
  assert(retired and f.later==0,'callback cancellation must stop the departed binding immediately')
  if event=='call:camera:AddComponentByClass'and not f.M.hasRangeDebt()then
   assert(not f.component.registered,'cancelled deferred creation before any CVar write cannot stream; its private camera owns retirement')
  else assert(f.M.hasRangeDebt()and f.fresh()and not f.M.hasRangeDebt())end
  for _,c in ipairs(f.components)do if c.registered then assert(c.dead or not c.enabled)end end
 end
 local f=fixture({near=2.8});f.complete=true;f.dense();f.M.restore(f.s,function()end);eq(f.values[near],2.8)
end)
assert(count>0,'unknown normal forest group')
print('PASS '..count..' normal forest route groups; injected bindings, no real tree pixels or allocation cost assertion')
