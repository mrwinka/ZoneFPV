local source=arg[1]or'mod/Scripts/world_distance.lua'
local mode=arg[2]or'all'
ZONEFPV_TREE_AREA_FIXTURE_ONLY=true
local factory=dofile('tests/world_distance_tree_area_test.lua')
ZONEFPV_TREE_AREA_FIXTURE_ONLY=nil
local function fixture()
 local f=factory();f.complete=true;f.s.ownerContext={key='forest-stage-one'}
 function f.tick(t,changes)
  local sample={used=406432,maximum=786432,objectBudgetKnown=true,objectSettled=false,
   projectedObjects=406432,objectIncreaseLimited=false,objectFallback=false}
  for k,v in pairs(changes or{})do sample[k]=v end
  return f.update(t,sample)
 end
 function f.atThree()
  for i=0,120 do
   local t=i/10;f.tick(t)
   if f.s.farDistanceRamp.selection==4 and not f.s.farDistanceInfo.pending then return t end
  end
  error('initial coherent3x forest not reached')
 end
 function f.close()f.M.restore(f.s,function()end)end
 return f
end
local n=0
local function test(name,fn)if mode=='all'or mode==name then fn();n=n+1;print('PASS '..name)end end
test('healthy-reclamation-admits-large-forest',function()
 local R=dofile('mod/Scripts/resource_guard.lua');local f=fixture();local rawOpen=io.open
 local guard=R.new('reclamation-resource/',function()end,function(_,symbol)if symbol=='zonefpv_resources_poll'then return function()end end end)
 local completion,three,seq,settled=0,0,0,0
 for i=0,200 do
  local t=i/10;seq=seq+1
  -- Every new official sample reclaims a few slots, so the global strict
  -- quiet flag remains false despite at least380k actual/projected spare.
  local packet=string.format('ZFPVR12 %d 4096 12000 1 %d 786432 0 1',seq,406432-i*20)
  io.open=function(path,...)
   if path=='reclamation-resource/native-resources-status.txt'then return{read=function()return packet end,close=function()end}end
   return rawOpen(path,...)
  end
  local ok,_,sample=pcall(guard.update,guard,t,true);io.open=rawOpen;assert(ok)
  assert(not sample.objectFallback and not sample.objectIncreaseLimited)
  if sample.objectSettled then settled=settled+1 end
  f.update(t,sample)
  if f.s.farDistanceRamp.selection==4 then three=three+1 end
  if f.s.farDistanceRamp.selection==6 and not f.s.farDistanceInfo.pending then completion=t;break end
 end
 guard:close();assert(settled==0 and three>0)
 assert(completion>0 and completion<=20,'healthy official reclamation must not hold3-to5 indefinitely')
 assert(f.component.Shapes[1].Radius==400000 and f.component.enabled)
 f.close();print(string.format('MODEL continuous official reclamation: coherent10x forest %.1fs; no strict objectSettled sample',completion))
end)
test('unsafe-unknown-and-global-gate-restart-window',function()
 for _,change in ipairs({{projectedObjects=false},{projectedObjects=700000},{objectIncreaseLimited=true}})do
  local f=fixture();local t=f.atThree();f.tick(t+.5);f.tick(t+.8,change)
  assert(f.s.farDistanceRamp.selection==4)
  for i=9,27 do f.tick(t+i/10);assert(f.s.farDistanceRamp.selection==4,'interrupted authority cannot borrow the old safe interval')end
  for i=28,36 do f.tick(t+i/10)end
  assert(f.s.farDistanceRamp.selection>=5,'a new complete healthy window permits progress')
  f.close()
 end
end)
test('owner-capacity-and-observation-gap-restart-window',function()
 for _,kind in ipairs({'owner','capacity','gap'})do
  local f=fixture();local t=f.atThree();f.tick(t+.5)
  local offset=.8
  if kind=='owner'then f.s.ownerContext.key='forest-stage-two'
  elseif kind=='gap'then offset=1.7 end
  local changes=kind=='capacity'and{maximum=786433}or nil
  f.tick(t+offset,changes)
  -- Keep the changed capacity identity stable during its new observation.
  for i=1,19 do f.tick(t+offset+i/10,changes);assert(f.s.farDistanceRamp.selection==4)end
  for i=20,27 do f.tick(t+offset+i/10,changes)end
  assert(f.s.farDistanceRamp.selection>=5);f.close()
 end
end)
test('new-actual-handoff-attempt-restarts-window',function()
 local f=fixture();local t=f.atThree();f.tick(t+.5)
 local prior=f.s.farDistanceRamp.lastAttemptedLoadAt
 f.values['fg.CullDistanceScale.Runtime']=.5;f.tick(t+.8)
 local latest=f.s.farDistanceRamp.lastAttemptedLoadAt
 assert(latest>prior,'changing the game factor must cause a genuine newly admitted near write')
 for i=9,27 do f.tick(t+i/10);assert(f.s.farDistanceRamp.selection==4,'later handoff mutation must earn its own post-attempt2s window')end
 for i=28,37 do f.tick(t+i/10)end
 assert(f.s.farDistanceRamp.selection>=5);f.close()
end)
test('incomplete-provider-and-fallback-remain-authoritative',function()
 local f=fixture();local t=f.atThree();f.complete=false
 for i=1,35 do f.tick(t+i/10);assert(f.s.farDistanceRamp.selection==4,'healthy allocator observations cannot replace actual provider completion')end
 f.tick(t+3.6,{objectFallback=true})
 assert(f.s.farDistanceRamp.selection==0 and f.component.dead and f.values['fg.CullDistanceScale.Trees']==1)
 f.close()
end)
test('official-broad-forecast-preserves-completed-forest',function()
 local R=dofile('mod/Scripts/resource_guard.lua');local f=fixture();local rawOpen=io.open;local seq=0
 local guard=R.new('forest-detail-resource/',function()end,function(_,symbol)if symbol=='zonefpv_resources_poll'then return function()end end end)
 local function tick(t,used)
  seq=seq+1;local packet=string.format('ZFPVR12 %d 4096 12000 1 %d 786432 0 1',seq,used)
  io.open=function(path,...)
   if path=='forest-detail-resource/native-resources-status.txt'then return{read=function()return packet end,close=function()end}end
   return rawOpen(path,...)
  end
  local ok,_,sample=pcall(guard.update,guard,t,true);io.open=rawOpen;assert(ok)
  f.update(t,sample);return sample
 end
 local base=786432-296000;local first
 for i=0,240 do local t=i/10;tick(t,base)
  if f.s.distanceRamp.selection>0 then first=t;break end
 end
 assert(first and f.s.farDistanceRamp.selection==6 and not f.s.farDistanceInfo.pending)
 local admitted=f.s.distanceRamp.selection;local sample
 -- A small queued actor ring uses10k slots over2s. The unmodified R module
 -- still admits at its131k reserve; detail must preserve the larger margin.
 for i=1,20 do sample=tick(first+i/10,base+i*500)end
 assert(sample.maximum-R.claimed(sample)==286000 and sample.maximum-sample.projectedObjects<262144)
 assert(not sample.objectFallback and not sample.objectIncreaseLimited)
 assert(f.s.distanceRamp.selection==admitted,'optional broad growth must not spend the completed forest projected reserve')
 assert(f.s.farDistanceRamp.selection==6 and not f.s.farDistanceInfo.pending and f.component.enabled and f.component.Shapes[1].Radius==400000)
 local feedback=f.M.feedback(f.s,6)
 assert(feedback.selected==6 and feedback.farKnown and feedback.farMilli==10000 and feedback.cap==admitted
  and feedback.requested==admitted and feedback.effective==admitted and feedback.limited and not feedback.restoring
  and f.M.encodeFeedback(feedback,99),'public feedback must preserve selected10x while reporting actual held detail and actual10x far ranges')
 for i=21,200 do sample=tick(first+i/10,base+10000)end
 assert(f.s.distanceRamp.selection>admitted,'fresh official stable actual/projected reserve resumes details without a hard stage cap')
 -- A genuine global fallback remains a full restoration authority.
 local fallback
 for i=201,260 do sample=tick(first+i/10,base+10000+(i-200)*6000);if sample.objectFallback then fallback=true;break end end
 assert(fallback and f.s.farDistanceRamp.selection==0 and f.component.dead)
 guard:close();f.close()
end)
test('prospective-detail-floor-finishes-admitted-partial-rows',function()
 local f=fixture();local rawGet=f.sys.GetConsoleVariableFloatValue;local elapsed=0
 f.M.clock=function()return elapsed end
 f.sys.GetConsoleVariableFloatValue=function(self,name)elapsed=elapsed+.003;return rawGet(self,name)end
 local first
 for i=0,350 do local t=i/10;f.tick(t)
  if f.s.distanceRamp.selection>0 and f.s.worldDistance.worldPending then first=t;break end
 end
 assert(first and f.s.worldDistance.worldVerifiedCount<f.s.worldDistance.worldTotal)
 local admitted=f.s.distanceRamp.selection
 for i=1,80 do
  local projection=550000;if i<=20 then projection=false end
  f.tick(first+i/10,{projectedObjects=projection})
  assert(f.s.distanceRamp.selection==admitted,'unknown or insufficient official projection cannot finance the next detail stage')
 end
 assert(f.s.distanceRamp.selection==admitted,'prospective detail floor must hold only the next stage')
 assert(f.s.worldDistance.worldVerifiedCount==f.s.worldDistance.worldTotal and not f.s.worldDistance.worldPending,
  'an admitted partial row family must finish under the unchanged global authority')
 assert(f.s.farDistanceRamp.selection==6 and f.component.enabled)
 f.close()
end)
test('tail-only settled reserve recovers detail to selected 10x',function()
 local f=fixture()
 local used=622613 -- Match the 163819 unused indices in the flight log.
 local sample={used=used,projectedObjects=used,objectSettled=false,reusableKnown=false,capacityState=2}
 for i=0,180 do f.tick(i/10,sample)end
 assert(f.s.farDistanceRamp.selection==6 and f.s.distanceRamp.selection==0)
 local held=f.M.feedback(f.s,6)
 assert(held.limitKind==1 and f.M.encodeFeedback(held,99):match('^ZFPVWD5'))
 sample.objectSettled=true
 for i=181,450 do f.tick(i/10,sample)end
 local applied=f.M.feedback(f.s,6)
 assert(applied.selected==6 and applied.effective==6 and applied.farMilli==10000 and not applied.limited)
 sample.used=718000;sample.projectedObjects=718000
 for i=451,470 do f.tick(i/10,sample)end
 assert(f.s.distanceRamp.selection==6,'reaching the lower admission margin must not undo existing coverage')
 sample.used=722000;sample.projectedObjects=722000
 f.tick(47.1,sample)
 assert(f.s.distanceRamp.selection==0 and f.s.farDistanceRamp.selection==0,'hard reserve must still restore native ranges')
 f.close()
end)
print('PASS '..n..' large-stage admission groups; official resource observations plus injected world bindings; no async allocation/GPU completion claim')
