-- Current split provider contract. Reuse the native-shaped component mocks
-- without inheriting the older single-provider scheduling assumptions.
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=true
local fixture=dofile('tests/essential_ground_route_test.lua')
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=nil
local function run(selection,blocked)
 local f=fixture({completeByComponent=function(o,state)
  return #o.TargetGrids~=blocked or state.complete
 end})
 local before={}
 for k,v in pairs(f.values)do if k:match('^wp%.Runtime%.LoadingRange')then before[k]=v end end
 local final
 for i=0,600 do
  f.complete=i>150
  final=f.tick(i/10,nil,selection)
  if i==150 then
   assert(final.total==13 and final.pending and final.grids<final.total,'stalled source reported ready')
  end
 end
 assert(final.grids==13 and final.total==13 and not final.pending and final.effective==selection)
 local expected={Terrain=true,HLOD_Terrain=true,TreesEnv=true,HLOD_TreesEnv=true,BakedFoliageGrid=true}
 assert(#f.components==2)
 for _,c in ipairs(f.components)do
  assert(c.registered and c.enabled)
  for _,target in ipairs(c.TargetGrids)do
   assert(expected[target.name] and ((target.name=='BakedFoliageGrid')==(#c.TargetGrids==1)))
   expected[target.name]=nil
  end
 end
 assert(not next(expected))
 local scale=({1.25,1.5,2,3,5,10})[selection]
 local function checkRange(name,want)
  assert(f.values['wp.Runtime.LoadingRange'..name]==want,name)
 end
 checkRange('Terrain',25400*math.min(scale,5))
 checkRange('HLOD_Terrain',223520*math.min(scale,3))
 checkRange('TreesEnv',12700*math.min(scale,5))
 checkRange('HLOD_TreesEnv',76000*math.min(scale,3))
 checkRange('BakedFoliageGrid',50000*scale)
 checkRange('MainGrid',6300*scale)
 f.close()
 for _,c in ipairs(f.components)do assert(c.dead and not c.registered and not c.enabled)end
 for k,v in pairs(before)do assert(f.values[k]==v,'range not restored: '..k)end
end
for selection=1,6 do
 for _,blocked in ipairs({1,4})do run(selection,blocked)end
end
print('PASS split coverage: six selections, each source delayed independently, full restoration')
