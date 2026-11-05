ZONEFPV_LIFECYCLE_FIXTURE_ONLY=true
local f=dofile('tests/lifecycle_test.lua')
ZONEFPV_LIFECYCLE_FIXTURE_ONLY=nil
local originalDofile,originalPrint=dofile,print
local active
local function instrument(path)
 local m=originalDofile(path)
 if path:match('[/\\]world_distance%.lua$')then
  active.module=m
  local update=m.update
  m.update=function(s,system,...)
   if not active.system then
    active.system=system;local getter,execute=system.GetConsoleVariableFloatValue,system.ExecuteConsoleCommand
    system.GetConsoleVariableFloatValue=function(self,name)
     if active.retiredCallback and not active.nested then active.oldContinuation=(active.oldContinuation or 0)+1;error('old EngineTick continued after render callback world retirement')end
     if name=='r.ViewDistanceScale'then assert(active.options.onGameThread);return active.value end
     return getter(self,name)
    end
    system.ExecuteConsoleCommand=function(self,pc,cmd,owner)
     local name,raw=cmd:match('^(%S+) (%S+)$')
     if name=='r.ViewDistanceScale'then
      assert(active.options.onGameThread and pc==f.state().pc and owner==pc,'Only freshly current EngineTick controller may change the global coefficient')
      active.writes[#active.writes+1]={value=tonumber(raw),world=f.state().world};active.value=tonumber(raw)
      if active.cancelOnRender then
       active.cancelOnRender=false;local old=f.state().world;f.replaceWorld();old.invalid=true
       active.nested=true;f.tick();active.nested=false;active.retiredCallback=true
      end
      if active.failRestore and active.value==1 then error('restore callback threw afterwrite')end
      return
     end
     return execute(self,pc,cmd,owner)
    end
   end
   return update(s,system,...)
  end
  local detach=m.detachRender
  m.detachRender=function(s)
   local count=#active.writes;local value=detach(s);assert(#active.writes==count,'Retired owner detachment must be pure data')
   active.detaches=active.detaches+1;return value
  end
  local fresh=m.restoreRenderFresh
  m.restoreRenderFresh=function(system,pc,...)
   assert(active.options.onGameThread and pc==f.state().pc)
   active.freshRestores=active.freshRestores+1;return fresh(system,pc,...)
  end
  local restore=m.restore
  m.restore=function(s,...)
   local value=restore(s,...);if active.failRestore then active.debtSeen=m.hasRenderDebt()end;return value
  end
 end
 return m
end
local function start()
 f.cleanup();active={value=1,writes={},detaches=0,freshRestores=0,options={distance=6,resources={ram=512,commit=4096}}}
 dofile=instrument;print=function()end
 local ok,why=pcall(f.reset,active.options);dofile=originalDofile;assert(ok,why)
 local fixtureOpen=io.open
 io.open=function(path,mode)
  if path:find('world-distance.txt',1,true)and mode=='w'then
   return{write=function(_,value)active.options.distance=tonumber(value);return true end,close=function()return true end}
  end
  return fixtureOpen(path,mode)
 end
 f.input('1 1 100000 1 1 32767 32767 0 32767 0 0 0 1');f.toggle();f.tick()
 assert(active.value==5 and #active.writes==1,'Actual main must apply5x directly on first active update despite WP fallback latch')
 assert(f.state().pc.view==f.state().camera)
end
start();f.command('1 distance 0');assert(active.value==1 and #active.writes==2)
f.command('2 distance 6');assert(active.value==5 and #active.writes==3)
local oldWorld=f.state().world;f.replaceWorld();oldWorld.invalid=true;f.tick()
assert(active.value==1 and active.detaches==1 and active.freshRestores>=1 and not active.module.hasRenderDebt())
assert(active.writes[#active.writes].world==f.state().world and f.state().world~=oldWorld)
originalPrint('PASS actualmain: first active update direct5x at512RAM; immediate commands1/5; worldcancel pure detach and freshcurrentworld/controller restoration')
start();f.input('1 2 100000 1 1 32767 32767 0 32767 0 0 0 2');f.advance(.7)
f.input('1 3 100000 1 1 32767 32767 0 32767 0 0 0 3');active.failRestore=true;f.toggle()
assert(active.debtSeen and active.value==1,'Normal exit must retain callback-uncertain restoration journal until the next fresh context ACK: '..tostring(active.debtSeen)..'/'..active.value..'/'..#active.writes..'/'..tostring(f.state().pc.view==f.state().camera))
local count=#active.writes;active.failRestore=false;f.tick()
assert(not active.module.hasRenderDebt()and active.value==1 and #active.writes==count and active.freshRestores>=1)
originalPrint('PASS actualmain: ordinary exit afterphysicalrestore callbackfailure retains puredebt; nextfreshcharacter context ACK clears without duplicatewrite')
start();active.cancelOnRender=true;f.command('3 distance 3');active.retiredCallback=false
assert(active.value==1 and active.detaches==1 and not active.module.hasRenderDebt()and not active.oldContinuation,
 'Synchronous setter callback worldcancel must stop old main/WP continuation and preserve/close exact detached intent')
originalPrint('PASS actualmain: world replacement DURING Execute callback reentersfreshEngineTick; old main/WP stops, detached intent restores using fresh context, zero oldnative reads')
f.cleanup();dofile,print=originalDofile,originalPrint
