local R=dofile(arg[2]or'mod/Scripts/resource_guard.lua')
ZONEFPV_TREE_AREA_FIXTURE_ONLY=true
local factory=dofile('tests/world_distance_tree_area_test.lua')
ZONEFPV_TREE_AREA_FIXTURE_ONLY=nil
local function fixture()
 local f=factory();f.complete=true
 local rawUpdate=f.update;local rawOpen=io.open;local seq=0
 f.guard=R.new('normal-resource/',function()end,function(_,symbol)if symbol=='zonefpv_resources_poll'then return function()end end end)
 function f.tick(t,used,reusable)
  seq=seq+1;local packet=string.format('ZFPVR12 %d 4096 12000 1 %d 786432 %d 1',seq,used or 400000,reusable or 0)
  io.open=function(name,...)
   if name=='normal-resource/native-resources-status.txt'then return{read=function()return packet end,close=function()return true end}end
   return rawOpen(name,...)
  end
  local ok,level,sample=pcall(f.guard.update,f.guard,t,true);io.open=rawOpen;assert(ok,level)
  return rawUpdate(t,sample),sample
 end
 function f.close()f.M.restore(f.s,function()end);f.guard:close()end
 return f
end
do
 local f=fixture()
 for i=0,350 do f.tick(i*.11)end
 local s=f.M.status(f.s)
 assert(s.requested==6 and not s.pending and s.total==13 and s.grids==13,'actual Native allocator quiet must permit the correct normal-forest lane')
 assert(#f.components==1 and f.component.Shapes[1].Radius==400000 and f.component.enabled)
 assert(math.abs(f.values['fg.CullDistanceScale.Trees']-20/3)<.0001)
 f.close();assert(f.component.dead)
 print('PASS actual resource module admits one staged normal provider and later broad10x with bounded completed handoff')
end
do
 local f=fixture()
 for i=0,80 do f.tick(i*.11)end
 local stopped
 for i=1,200 do
  local status,sample=f.tick(8.8+i*.11,400000+math.floor(i*.11*18000))
  if sample.objectFallback then stopped=sample;break end
 end
 assert(stopped and stopped.maximum-R.claimed(stopped)>65536,'forecast must retire normal loading before unchanged hard slot reserve')
 assert(f.s.farDistanceRamp.selection==0 and f.component.dead and f.values['fg.CullDistanceScale.Trees']==1)
 f.close()
 print('PASS sustained real resource demand lowers handoff and destroys the ordinary source before hard exhaustion')
end
print('PASS2 actual resource/normal-forest module groups; synthetic Native counters, no live pixels or cost proof')
