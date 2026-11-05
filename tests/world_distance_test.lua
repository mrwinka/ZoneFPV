FindAllOf=function()return {}end
local m=dofile('mod/Scripts/world_distance.lua')
m.clock=function()return 0 end -- Value/restoration fixture; clocked budgets have their own injected-cost tests.
local values={};local writes=0
local sys={GetConsoleVariableFloatValue=function(_,n)return values[n] or -1 end,ExecuteConsoleCommand=function(_,_,cmd)local n,v=cmd:match('^(%S+) (%S+)$');values[n]=tonumber(v);writes=writes+1 end}
values['wp.Runtime.LoadingRangeTerrain']=10000
values['wp.Runtime.LoadingRangeArchitecture']=20000
local s={pc={}};local function log()end
m.update(s,sys,0,log);assert(writes==0)
m.update(s,sys,1,log);assert(values['wp.Runtime.LoadingRangeTerrain']==12500 and writes==2)
m.update(s,sys,3,log);assert(values['wp.Runtime.LoadingRangeTerrain']==20000,'must not compound')
local n=writes;m.update(s,sys,3,log);assert(writes==n)
m.restore(s,log);assert(values['wp.Runtime.LoadingRangeTerrain']==10000 and values['wp.Runtime.LoadingRangeArchitecture']==20000)
assert(values['wp.Runtime.LoadingRangeMainGrid']==nil,'do not modify main gameplay grid')
print('PASS grid multiplier, unsupported baselines, cached writes and restoration')

values['wp.Runtime.LoadingRangeTerrain']=-1
local grid={GridName={ToString=function()return 'Terrain'end},LoadingRange=30000}
local function array(items)
 items.GetArrayNum=function(self)return #self end
 items.ForEach=function()error('live array ForEach callback must not run')end
 return items
end
local world={IsValid=function()return true end,GetAddress=function()return 42 end}
FindAllOf=function()return {{IsValid=function()return true end,GetWorld=function()return world end,StreamingGrids=array({grid})}}end
local session={pc={},world=world}
m.update(session,sys,3,log);assert(values['wp.Runtime.LoadingRangeTerrain']==60000)
m.restore(session,log);assert(values['wp.Runtime.LoadingRangeTerrain']==-1,'restore sentinel exactly')

m.update(session,sys,6,log);assert(values['wp.Runtime.LoadingRangeTerrain']==300000,'10x configured grid')
m.restore(session,log);assert(values['wp.Runtime.LoadingRangeTerrain']==-1)
assert(not m.save('',7))

-- Use the exact baselines reported by the failed preview 1 session.
local baseline={Terrain=25400,Architecture=6300,Props=6300,TreesEnv=12700,
 BakedFoliageGrid=50000,HLOD_Terrain=223520,HLOD_Architecture=100000,
 HLOD_Architecture_HQ=12600,HLOD_Props=25000,HLOD_TreesEnv=76000}
for suffix in pairs(baseline) do values['wp.Runtime.LoadingRange'..suffix]=-1 end
FindAllOf=function()
 local items={}
  for suffix,range in pairs(baseline) do
   local name=suffix
   items[#items+1]={GridName={ToString=function()return name end},LoadingRange=range}
  end
 return {{IsValid=function()return true end,GetWorld=function()return world end,StreamingGrids=array(items)}}
end
local uniform={pc={},world=world}
m.update(uniform,sys,6,log)
assert(values['wp.Runtime.LoadingRangeTerrain']==254000)
assert(values['wp.Runtime.LoadingRangeArchitecture']==63000)
assert(values['wp.Runtime.LoadingRangeProps']==63000)
for suffix,range in pairs(baseline) do
 assert(values['wp.Runtime.LoadingRange'..suffix]==range*10,'uniform 10x: '..suffix)
end
local before=writes;m.update(uniform,sys,6,log);assert(writes==before,'no repeated streaming changes')
m.update(uniform,sys,1,log)
assert(values['wp.Runtime.LoadingRangeTreesEnv']==15875,'lower selections remain meaningful')
m.update(uniform,sys,6,log);assert(values['wp.Runtime.LoadingRangeTreesEnv']==127000,'do not compound')
m.update(uniform,sys,0,log)
for suffix in pairs(baseline) do assert(values['wp.Runtime.LoadingRange'..suffix]==-1,'restore sentinel: '..suffix)end
m.restore(uniform,log);assert(uniform.worldDistance==nil)
print('PASS uniform 10x on all ten original geometry grids, cached writes, exact sentinel restoration')

-- A 10x request must not dispatch one enormous loading batch at FPV entry.
local protected={pc={},world=world};local notices={}
local function notice(t)notices[#notices+1]=t end
local sample={commit=9000,used=300000}
local n=writes;m.update(protected,sys,6,notice,0,false,sample)
assert(writes==n,'wait for pressure samples before increasing the loading range')
m.update(protected,sys,6,notice,3,false,sample)
assert(values['wp.Runtime.LoadingRangeTerrain']==31750,'first batch is 1.25x, not the final 10x')
m.update(protected,sys,6,notice,100,false,sample)
assert(values['wp.Runtime.LoadingRangeTerrain']==38100,'long frame must not catch up multiple loading batches')
sample={commit=128,used=582915}
m.update(protected,sys,6,notice,100.1,true,sample)
for suffix in pairs(baseline) do assert(values['wp.Runtime.LoadingRange'..suffix]==-1,'pressure restores exact native sentinel')end
local n=writes;m.update(protected,sys,6,notice,101,true,sample)
assert(writes==n,'pressure does not repeatedly issue console commands')
sample={commit=9000,used=300000}
m.update(protected,sys,6,notice,102,false,sample)
assert(values['wp.Runtime.LoadingRangeTerrain']==-1,'recovery waits before another batch')
for t=104,174,10 do m.update(protected,sys,6,notice,t,false,sample)end
assert(values['wp.Runtime.LoadingRangeTerrain']==254000,'safe stable recovery reaches saved 10x selection')
m.restore(protected,notice)
assert(protected.distanceRamp==nil and protected.worldDistance==nil)
assert(#notices>0)
print('PASS staged 10x, no long-frame burst, game-log pressure fallback, bounded writes and recovery')

-- Runtime hashes need not be ready at the first flight callback. A failed
-- baseline discovery must not permanently cache the requested selection.
local discovered,searches=false,0
FindAllOf=function()
 searches=searches+1
 if not discovered then return {}end
 local items={}
 for suffix,range in pairs(baseline)do
  local name=suffix
  items[#items+1]={GridName={ToString=function()return name end},LoadingRange=range}
 end
 return {{IsValid=function()return true end,GetWorld=function()return world end,StreamingGrids=array(items)}}
end
local delayed={pc={},world=world}
m.update(delayed,sys,1,notice,0,false,sample)
assert(m.status(delayed).selected==1 and m.status(delayed).effective==0 and m.status(delayed).pending)
m.update(delayed,sys,1,notice,3,false,sample)
assert(searches==1 and m.status(delayed).grids==0,'missing hashes reported, not called applied')
discovered=true
local before=writes
for t=3.1,4.9,.1 do m.update(delayed,sys,1,notice,t,false,sample)end
assert(searches==1 and writes==before,'failed discovery is not retried at flight-frame frequency')
m.update(delayed,sys,1,notice,5,false,sample)
assert(searches==2 and m.status(delayed).grids==10 and not m.status(delayed).pending)
assert(m.status(delayed).effective==1 and m.status(delayed).multiplier==1.25)
assert(values['wp.Runtime.LoadingRangeTerrain']==31750,'late grid discovery retries unchanged selection')
local cachedStatus=m.status(delayed)
local revision=cachedStatus.revision
local originalPairs=pairs
pairs=function()error('cached flight callback must not re-aggregate grid state')end
local updated=m.update(delayed,sys,1,notice,5.1,false,sample)
pairs=originalPairs
assert(updated==cachedStatus and updated.revision==revision,'reuse unchanged status object and revision')
local before=writes
m.update(delayed,sys,1,notice,7,false,sample)
assert(searches==2 and writes==before,'verified steady state avoids hash searches and repeated writes')
values['wp.Runtime.LoadingRangeTerrain']=-1
m.update(delayed,sys,1,notice,9,false,sample)
assert(writes==before and values['wp.Runtime.LoadingRangeTerrain']==-1,'an external reset relinquishes the prior range lease rather than being overwritten')
m.restore(delayed,notice)
assert(m.status(delayed)==nil,'clear status on successful restoration')
for suffix in pairs(baseline)do assert(values['wp.Runtime.LoadingRange'..suffix]==-1)end
print('PASS late world-grid discovery, bounded retries, truthful status and override readback recovery')

-- Command dispatch can succeed while the engine rejects the new CVar value.
-- Retry readback mismatches, preserve the original sentinel even after a
-- failed first write, and avoid reporting the failed grid as applied.
local refused=true
local originalExecute=sys.ExecuteConsoleCommand
sys.ExecuteConsoleCommand=function(self,pc,cmd,...)
 if refused and cmd:match('^wp%.Runtime%.LoadingRangeTerrain ')then return end
 return originalExecute(self,pc,cmd,...)
end
local rejected={pc={},world=world}
m.update(rejected,sys,1,notice,0,false,sample)
m.update(rejected,sys,1,notice,3,false,sample)
assert(m.status(rejected).grids==9 and m.status(rejected).pending)
assert(values['wp.Runtime.LoadingRangeTerrain']==-1)
refused=false
m.update(rejected,sys,1,notice,5,false,sample)
assert(m.status(rejected).grids==10 and not m.status(rejected).pending)
assert(values['wp.Runtime.LoadingRangeTerrain']==31750)
m.restore(rejected,notice)
assert(values['wp.Runtime.LoadingRangeTerrain']==-1 and rejected.worldDistance==nil)
sys.ExecuteConsoleCommand=originalExecute
local gated={pc={},world=world}
m.update(gated,sys,6,notice,0,true,{commit=128,used=350260})
assert(m.status(gated).limited and m.status(gated).selected==6 and m.status(gated).multiplier==1)
m.restore(gated,notice)
assert(m.status(gated)==nil,'pressure-only sessions also clear status')
print('PASS rejected console command retry, exact sentinel restoration and pressure status')

local unavailable,discoveryWarnings={pc={},world=world},0
searches=0
FindAllOf=function()searches=searches+1;return {}end
local function unavailableLog(t)if t:find('World distance pending:',1,true)then discoveryWarnings=discoveryWarnings+1 end end
for t=0,60,.1 do m.update(unavailable,sys,1,unavailableLog,t,false,sample)end
assert(searches==4,'unsupported runtime does not trigger endless global hash scans')
assert(discoveryWarnings==10,'one diagnostic per unchanged unsupported grid, not every poll')
assert(m.status(unavailable).grids==0 and m.status(unavailable).pending)
m.restore(unavailable,unavailableLog)
print('PASS bounded unsupported-grid discovery and deduplicated diagnostics')

-- Selecting native 1x must retain a pending restore if one command is refused.
-- Clearing that warning is only valid after readback confirms every restore.
FindAllOf=function()
 local items={}
 for suffix,range in pairs(baseline)do
  local name=suffix
  items[#items+1]={GridName={ToString=function()return name end},LoadingRange=range}
 end
 return {{IsValid=function()return true end,GetWorld=function()return world end,StreamingGrids=array(items)}}
end
local restoring={pc={},world=world}
m.update(restoring,sys,1,notice,0,false,sample)
m.update(restoring,sys,1,notice,3,false,sample)
sys.ExecuteConsoleCommand=function(self,pc,cmd,...)
 if cmd=='wp.Runtime.LoadingRangeTerrain -1'then return end
 return originalExecute(self,pc,cmd,...)
end
m.update(restoring,sys,0,notice,4,false,sample)
local restoreStatus=m.status(restoring)
assert(restoreStatus.selected==0 and restoreStatus.pending and restoreStatus.grids==9,'native selection must expose failed restoration')
assert(values['wp.Runtime.LoadingRangeTerrain']==31750 and restoring.worldDistance.original['wp.Runtime.LoadingRangeTerrain']==-1)
local revision=restoreStatus.revision
assert(m.update(restoring,sys,0,notice,4.1,false,sample)==restoreStatus and restoreStatus.revision==revision)
sys.ExecuteConsoleCommand=originalExecute
m.update(restoring,sys,0,notice,6,false,sample)
assert(not restoreStatus.pending and restoreStatus.grids==10 and restoreStatus.multiplier==1)
assert(values['wp.Runtime.LoadingRangeTerrain']==-1)
m.restore(restoring,notice)
assert(m.status(restoring)==nil)
print('PASS failed native-range restore stays pending, cached status, retry and verified completion')

-- Pressure fallback also restores native ranges, while the saved slider stays
-- at 10x. Distinguish its failed restoration from a flight that starts protected
-- and has never changed a single grid (both can have zero verified grids).
for _,refuseAll in ipairs({false,true})do
 local pressureRestore={pc={},world=world}
 m.update(pressureRestore,sys,6,notice,0,false,sample)
 m.update(pressureRestore,sys,6,notice,3,false,sample)
 sys.ExecuteConsoleCommand=function(self,pc,cmd,...)
  if cmd:match(' %-1$')and (refuseAll or cmd=='wp.Runtime.LoadingRangeTerrain -1')then return end
  return originalExecute(self,pc,cmd,...)
 end
 m.update(pressureRestore,sys,6,notice,4,true,{commit=128,used=350260})
 local pressureStatus=m.status(pressureRestore)
 assert(pressureStatus.selected==6 and pressureStatus.requested==0 and pressureStatus.limited)
 assert(pressureStatus.pending and pressureStatus.restoring and pressureStatus.grids==(refuseAll and 0 or 9),'failed pressure fallback must expose restoration state')
 local revision=pressureStatus.revision
 m.update(pressureRestore,sys,6,notice,4.1,true,{commit=128,used=350260})
 assert(m.status(pressureRestore)==pressureStatus and pressureStatus.revision==revision)
 sys.ExecuteConsoleCommand=originalExecute
 m.update(pressureRestore,sys,6,notice,6,true,{commit=128,used=350260})
 assert(not pressureStatus.restoring and pressureStatus.grids==10 and pressureStatus.limited,'verified native restoration clears only the restore flag; saved increase remains protected')
 for suffix in pairs(baseline)do assert(values['wp.Runtime.LoadingRange'..suffix]==-1)end
 m.restore(pressureRestore,notice)
end
local initiallyProtected={pc={},world=world}
m.update(initiallyProtected,sys,6,notice,0,true,{commit=128,used=350260})
assert(not m.status(initiallyProtected).restoring and m.status(initiallyProtected).grids==0)
m.restore(initiallyProtected,notice)
print('PASS partial/all-grid pressure restore failures, bounded retry and protected-start distinction')

local nativeSeq=0
local function fresh(now,commit,used,known)
 nativeSeq=nativeSeq+1
 return {seq=nativeSeq,observed=now,known=known~=false,ram=4096,commit=commit or 4096,used=used or 356427,maximum=720896}
end
-- Native production publication scheduling is covered by the replacement
-- geometry model: immediate coherent stages, fresh post-sample observation,
-- actual81.4% recovery, bounded direct-call duration and guarded restoration.
-- The superseded100-135s per-grid serialization assertions are preserved in
-- build/rc3-area-complete/distance-history/current-before-world_distance_test.lua.
dofile('tests/world_distance_geometry_test.lua')
