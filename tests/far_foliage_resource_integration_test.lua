local resourcePath=arg[2]or'mod/Scripts/resource_guard.lua'
local R=dofile(resourcePath)
ZONEFPV_FAR_FIXTURE_ONLY=true
local factory=dofile('tests/far_foliage_route_test.lua')
ZONEFPV_FAR_FIXTURE_ONLY=nil
local function fixture()
 local f=factory();local rawTick=f.tick;local rawOpen=io.open;local seq=0;local packet
 f.guard=R.new('far-resource/',function(line)f.logs[#f.logs+1]=line end,function(_,symbol)
  if symbol=='zonefpv_resources_poll'then return function()end end
 end)
 function f.tick(t,used,reusable,state)
  seq=seq+1
  packet=string.format('ZFPVR12 %d 4096 12000 1 %d 786432 %d %d',seq,used or 400000,reusable or 0,state or 1)
  io.open=function(name,...)
   if name=='far-resource/native-resources-status.txt'then return{read=function()return packet end,close=function()return true end}end
   return rawOpen(name,...)
  end
  local ok,level,sample=pcall(f.guard.update,f.guard,t,true)
  io.open=rawOpen;assert(ok,level)
  local status=rawTick(t,sample)
  return status,sample,level
 end
 function f.reenter()
  local world=f.s.world;f.M.restore(f.s,function()end);f.s={pc={},world=world,camera={}}
 end
 return f
end
do
 local f=fixture()
 for i=0,220 do f.tick(i*.11)end
 local s=f.M.status(f.s)
 assert(s.requested==6 and not s.pending and s.distantTrees.multiplier==10 and s.trees.multiplier==1)
 assert(f.allocations==0 and f.count('BakedFoliageGridNonDistantTrees')==0)
 f.close();f.guard:close()
 print('PASS actual resource module publishes allocator quiet and permits complete far-first10x plus later broad10x without extra ordinary-tree sources')
end
do
 local f=fixture()
 for i=0,50 do f.tick(i*.11)end
 local start=5.7
 for i=0,10 do
  local _,s=f.tick(start+i*.11,400000+math.floor(i*4500))
  assert(not s.objectFallback and s.maximum-R.claimed(s)>262144,'ample actual spare must not destructively unload the forest for a short building/reuse burst')
 end
 for i=1,220 do f.tick(6.8+i*.11,445000)end
 assert(f.M.status(f.s).distantTrees.multiplier==10 and f.M.status(f.s).requested==6)
 f.close();f.guard:close()
 print('PASS transient construction burst gates optional increases but retains current far cells, then progresses after real quiet')
end
do
 local f=fixture();local at,sample
 for i=0,200 do
  local t=i*.11;local _,s=f.tick(t,400000+math.floor(t*18000))
  if s.objectFallback then at,sample=t,s;break end
 end
 assert(at and sample.maximum-R.claimed(sample)>65536,'sustained queued demand must request native ranges before the unchanged allocation floor')
 assert(f.s.distanceRamp.selection==0 and f.s.farDistanceRamp.selection==0)
 f.reenter()
 local _,s=f.tick(at+.11,700000,150000,1)
 assert(s.objectFallback and f.s.farDistanceRamp.selection==0 and f.s.distanceRamp.selection==0,'reclaimed-count/reentry cannot immediately finance another family burst')
 f.close();f.guard:close()
 print('PASS real sustained demand globally rolls back both families early and the actual guard latch survives full flight reentry')
end
print('PASS3 coupled far-forest/resource groups; actual Lua modules with injected Native counters only, no game/pixel or allocation-cost assertion')
