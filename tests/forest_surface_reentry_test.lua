local source=arg[1]or'mod/Scripts/world_distance.lua'
local mode=arg[2]or'all'
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=true
local factory=dofile('tests/essential_ground_route_test.lua')
ZONEFPV_ESSENTIAL_FIXTURE_ONLY=nil
local terrain='wp.Runtime.LoadingRangeTerrain';local trees='wp.Runtime.LoadingRangeTreesEnv'
local function healthy(extra)
 local q={used=400000,projectedObjects=400000,objectBudgetKnown=true,objectSettled=true,
  objectFallback=false,objectFallbackHard=false,objectPressureEpoch=1,objectIncreaseLimited=false,
  objectForecastConfirmed=false,objectGrowthSlotsPerSecond=0,commitDrainMBPerSecond=0,
  memoryFallback=false,memoryFallbackHard=false,memoryPressureEpoch=1,memoryForecastConfirmed=false}
 for k,v in pairs(extra or{})do q[k]=v end;return q
end
local function pressure()
 return healthy({used=526020,projectedObjects=900000,objectFallback=true,objectIncreaseLimited=true,
  objectForecastConfirmed=true,objectGrowthSlotsPerSecond=37431.5,objectSettled=false})
end
local function ready()
 local f=factory();f.complete=true;local t
 for i=0,1600 do t=i/10;f.tick(t,healthy())
  if f.s.distanceRamp.selection==6 and not f.s.worldDistance.pending then return f,t end
 end
 error('control did not finish the first whole plan')
end
local function reenterSameModule(f)
 local before=f.s;local module=f.M;local oldCount=#f.components
 local world=before.world;local worldID=world:GetAddress()
 local cameraID=before.camera:GetAddress()
 f.close();for i=1,oldCount do assert(f.components[i].dead,'old source was not retired')end
 -- Make a new wrapper AND native identity in this same fixture. Its native
 -- GetOwner/GetWorld methods keep the same world and the new camera address.
 f.cameraRecord.id=cameraID+1000
 f.cameraRecord.fullName=f.cameraRecord.fullName..'_reentered'
 local camera=setmetatable({__raw=f.cameraRecord},getmetatable(before.camera))
 f.s={world=world,camera=camera,pc={}}
 assert(f.M==module and f.s~=before and camera~=before.camera)
 assert(camera:GetAddress()~=cameraID and world:GetAddress()==worldID)
 assert(not f.s.worldDistance and f.values[terrain]==-1 and f.values[trees]==-1)
 return oldCount
end
local n=0
local function test(name,fn)if mode=='all'or mode==name then fn();n=n+1;print('PASS '..name)end end

test('logical-only-support-step-does-not-poison-a-fresh-funded-entry',function()
 local f,t=ready();f.tick(t+.1,pressure());t=t+.1
 assert(f.s.worldDistance.supportTreeBridge and f.values[terrain]==127000 and f.values[trees]==63500)
 assert(f.s.supportDistanceRamp.selection==4 and f.s.supportDistanceRamp.softCeiling==4)
 local oldCount=reenterSameModule(f);local at=t+1
 -- Fresh admission is still resource-gated. No owned bridge or source may be
 -- inherited just because the previous session had1270m/635m ready.
 for i=0,40 do f.tick(at+i/10,healthy({commit=2290,projectedCommit=2290}))end
 assert(#f.components==oldCount and f.s.farDistanceRamp.selection==0)
 assert(not f.s.worldDistance or not f.s.worldDistance.supportTreeBridge)
 local first=#f.events;local sawOrdinaryLower=false
 for i=41,1500 do
  f.tick(at+i/10,healthy())
  if f.s.supportDistanceRamp.selection>0 and f.s.supportDistanceRamp.selection<5 then sawOrdinaryLower=true end
  if f.s.supportDistanceRamp.selection==5 and not f.s.supportDistanceInfo.pending then break end
 end
 assert(f.s.supportDistanceRamp.selection==5,
  'A logical-only held-footprint step must not install a durable4 cap that prevents fresh ordinary support5 after reentry')
 assert(sawOrdinaryLower and not f.s.worldDistance.supportTreeBridge,'reentry must finance normal stages, not inherit an exception')
 assert(f.values[terrain]==127000 and f.values[trees]==63500 and #f.components==oldCount+2)
 assert(f.s.supportDistanceRamp.planBackoff==nil)
 local writes={}
 for i=first+1,#f.events do
  local name,value=f.events[i]:match('^cvar%-write:([^=]+)=(.+)$')
  if name==terrain or name==trees then writes[#writes+1]={name=name,value=tonumber(value)}end
 end
 local finalTerrain,finalTrees=false,false
 for _,write in ipairs(writes)do
  if write.name==terrain and write.value==127000 then finalTerrain=true end
  if write.name==trees and write.value==63500 then finalTrees=true end
 end
 assert(finalTerrain and finalTrees,'fresh entry must issue its own admitted actual range writes')
 f.close()
end)

test('actual-physical-shedding-requalifies-funded-ground-after-cooldown',function()
 local f,t=ready();local support=f.s.worldDistance.support
 -- This support plan has no exact prior-confirmed generation to borrow.
 -- Its real5-to4 contraction starts a learned failure. Ground alone may
 -- later earn a staged retry; optional broad geometry keeps its own cap.
 support.confirmedFarGeneration=-1
 for i=1,15 do f.tick(t+i/10,pressure())end;t=t+1.5
 assert(not f.s.worldDistance.supportTreeBridge and f.values[terrain]==76200 and f.values[trees]==38100)
 assert(f.s.supportDistanceRamp.planBackoff==4)
 local oldCount=reenterSameModule(f)
 for i=1,1400 do f.tick(t+i/10+1,healthy())end
 assert(#f.components==oldCount+2 and f.s.farDistanceRamp.selection==6)
 assert(f.s.supportDistanceRamp.selection==5 and f.s.supportDistanceRamp.planBackoff==5)
 assert(f.s.supportDistanceRamp.softRetryGrantedSeq and f.s.distanceRamp.selection==0)
 assert(f.values[terrain]==127000 and f.values[trees]==63500 and not f.s.worldDistance.supportTreeBridge)
 f.close()
end)

test('newly-foreign-held-row-cannot-be-learned-from-a-cached-owned-journal',function()
 local f,t=ready();f.tick(t+.1,pressure());assert(f.s.worldDistance.supportTreeBridge)
 local get=f.sys.GetConsoleVariableFloatValue;local changed
 f.sys.GetConsoleVariableFloatValue=function(self,name)
  local g=f.s.worldDistance
  -- The exact current row changes AFTER the bridge's scalar ownership check,
  -- BEFORE the existing actual-value getter. No extra native call is added.
  if not changed and g and not g.supportTreeBridge and f.s.farDistanceRamp.selection<6
   and(name==terrain or name==trees)then changed=name;f.values[name]=12345 end
  return get(self,name)
 end
 for i=2,35 do
  f.tick(t+i/10,healthy({used=526020+i*500,projectedObjects=900000,objectFallback=true,objectIncreaseLimited=true,
   objectForecastConfirmed=true,objectGrowthSlotsPerSecond=37431.5,objectSettled=false}))
 end
 assert(changed and f.values[changed]==12345 and f.s.worldDistance.foreign[changed],
  'control must observe and preserve the newly foreign actual range')
 assert(f.s.supportDistanceRamp.planBackoff==nil,
  'A cached bridge receipt must not learn durable4 before the existing actual-row read rejects its newly foreign value')
 assert(not f.s.worldDistance.supportBackoffIntent)
 f.close();assert(f.values[changed]==12345)
end)
assert(n>0,'Unknown held-surface reentry selector')
print('PASS '..n..' same-module/world fresh-camera reentry groups; no inherited coverage or guard waiver')
