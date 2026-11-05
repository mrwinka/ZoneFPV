ZONEFPV_LIFECYCLE_FIXTURE_ONLY=true
local F=dofile('tests/lifecycle_test.lua')
ZONEFPV_LIFECYCLE_FIXTURE_ONLY=nil
local originalDofile,originalPrint,originalFind=dofile,print,FindAllOf
local active
local suffixes={'Terrain','Architecture','Props','TreesEnv','BakedFoliageGrid','HLOD_Terrain','HLOD_Architecture','HLOD_Architecture_HQ','HLOD_Props','HLOD_TreesEnv'}
local function instrument(path)
 local m=originalDofile(path)
 if path:match('[/\\]world_distance%.lua$')then
  active.module=m;m.clock=function()return 0 end
  local update=m.update
  m.update=function(s,system,...)
   if not active.system then
    active.system=system;local read,execute=system.GetConsoleVariableFloatValue,system.ExecuteConsoleCommand
    system.GetConsoleVariableFloatValue=function(self,name)
     if active.retiredCallback and not active.nested then active.oldCalls=active.oldCalls+1;error('old WP read after owner cancellation')end
     if name=='r.ViewDistanceScale'then return active.render end
     if active.values[name]~=nil then return active.values[name]end
     return read(self,name)
    end
    system.ExecuteConsoleCommand=function(self,pc,command,owner)
     assert(active.options.onGameThread and pc==F.state().pc and owner==pc)
     local name,raw=command:match('^(%S+) (%S+)$');local value=tonumber(raw)
     if name=='r.ViewDistanceScale'then active.render=value;return end
     if active.values[name]~=nil then
      if active.retiredCallback and not active.nested then active.oldCalls=active.oldCalls+1;error('old WP write after owner cancellation')end
      active.values[name]=value;active.writes=active.writes+1
      if active.cancel then
       active.cancel=false;local old=F.state().world;F.replaceWorld();old.invalid=true
       active.nested=true;F.tick();active.nested=false;active.retiredCallback=true
      end
      return
     end
     return execute(self,pc,command,owner)
    end
   end
   local old=FindAllOf
   FindAllOf=function(class)
    if class=='WorldPartitionRuntimeSpatialHash'then
     local rows={};for i,name in ipairs(suffixes)do rows[i]={GridName={ToString=function()return name end},LoadingRange=i*1000}end
     rows.GetArrayNum=function()return #rows end
     return{{IsValid=function()return true end,GetWorld=function()return F.state().world end,StreamingGrids=rows}}
    end
    return old(class)
   end
   local result=table.pack(pcall(update,s,system,...));FindAllOf=old
   assert(result[1],result[2]);return table.unpack(result,2,result.n)
  end
 end
 return m
end
F.cleanup();active={values={},render=1,writes=0,oldCalls=0,options={distance=6,resources={ram=1577,commit=5000,used=586944,maximum=720896}}}
for _,name in ipairs(suffixes)do active.values['wp.Runtime.LoadingRange'..name]=-1 end
dofile=instrument;print=function()end
local ok,why=pcall(F.reset,active.options);dofile=originalDofile;assert(ok,why)
local fixtureOpen=io.open
io.open=function(path,mode)
 if path:find('world-distance.txt',1,true)and mode=='w'then
  return{write=function(_,value)active.options.distance=tonumber(value);return true end,close=function()return true end}
 end
 return fixtureOpen(path,mode)
end
F.input('1 1 100000 1 1 32767 32767 0 32767 0 0 0 1');F.toggle();F.tick()
assert(active.writes==10,'Actual main must start all10 geometry grids on the first active update')
for i,name in ipairs(suffixes)do assert(active.values['wp.Runtime.LoadingRange'..name]==i*1250)end
originalPrint('PASS actual main: first active update starts coherent10-grid geometry at recovered81.4% high-water')
active.cancel=true;F.command('1 distance 0');active.retiredCallback=false
assert(active.oldCalls==0 and not active.module.hasRangeDebt(),'Synchronous WP setter cancellation must stop old batch and close scalar debt only through fresh context')
for _,name in ipairs(suffixes)do assert(active.values['wp.Runtime.LoadingRange'..name]==-1)end
assert(active.render==1)
originalPrint('PASS actual main: world replacement inside WP Execute callback causes zero old calls; fresh scalar range restoration ACK, no remaining geometry debt')
F.cleanup();dofile,print,FindAllOf=originalDofile,originalPrint,originalFind
