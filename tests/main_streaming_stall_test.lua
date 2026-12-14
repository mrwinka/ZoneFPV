-- Actual main.lua through the existing lifecycle adapter; no game claim.
local mainPath=arg[1]or'mod/Scripts/main.lua'
local rawOpen,rawDofile,rawPrint=io.open,dofile,print
local sourceFile=assert(rawOpen(mainPath,'rb'))
local mainSource=assert(sourceFile:read('*a'));sourceFile:close()
local logs={}
print=function(...)
 local words={};for i=1,select('#',...)do words[i]=tostring(select(i,...))end
 logs[#logs+1]=table.concat(words,'\t')
end
-- Keep any fixture fall-through writes in memory, including diagnostics.
-- Module reads still use their actual workspace source files.
local written={}
io.open=function(path,mode)
 if mode and mode:find('[wa+]')then
  written[path]=''
  return {write=function(_,text)written[path]=written[path]..text;return true end,
   flush=function()return true end,close=function()return true end}
 end
 return rawOpen(path,mode)
end
ZONEFPV_LIFECYCLE_FIXTURE_ONLY=true
local F=rawDofile('tests/lifecycle_test.lua')
ZONEFPV_LIFECYCLE_FIXTURE_ONLY=nil
local mainLoads=0
local distanceProbe
mainSource=mainSource:gsub("local environment=dofile", "worldDistance.testCommand=executeCommand;local environment=dofile",1)

dofile=function(path)
 if path=='mod/Scripts/main.lua'then
  mainLoads=mainLoads+1
  -- Preserve main's source-relative imports for the installed snapshot too.
  return assert(load(mainSource,'@mod/Scripts/main.lua','t',_G))()
 end
 local module=rawDofile(path)
 if path:match('/world_distance%.lua$') then distanceProbe=module end
 return module
end
local function packet(sequence,connected,active)
 local roll,pitch,throttle,yaw=32767,32767,0,32767
 if active then roll,pitch,throttle,yaw=60000,50000,56000,61000 end
 return string.format('1 %d 100000 %d 1 %d %d %d %d 0 0 0 %d',
  sequence,connected==false and 0 or 1,roll,pitch,throttle,yaw,sequence)
end
local function copy(value)
 if type(value)~='table'then return value end
 local out={};for key,item in pairs(value)do out[key]=copy(item)end;return out
end
local function same(a,b,label)
 if type(a)~='table'then assert(a==b,label..' changed across discarded time');return end
 assert(type(b)=='table',label..' disappeared')
 for key,value in pairs(a)do same(value,b[key],label..'.'..tostring(key))end
 for key in pairs(b)do assert(a[key]~=nil,label..' gained '..tostring(key))end
end
local function motion(s)
 local f=s.flight
 return copy({p=f.p,v=f.v,q=f.q,omega=f.omega,accumulator=f.accumulator,
  flightSeconds=s.flightSeconds or 0,batteryUsed=s.battery and s.battery.usedMah,
  batteryEmpty=s.battery and s.battery.emptySeconds})
end
local function start(options)
 options=options or{};local epoch={};options.epochFixture=epoch
 F.reset(options);F.toggle()
 local state=F.state()
 assert(epoch.session and state.pc.view==state.camera and state.destroyed==0,'actual main must enter FPV')
 return epoch.session
end
local function close()
 F.toggle();F.restored()
 assert(F.state().destroyed==1,'normal exit must destroy exactly the owned camera')
end
local groups=0
local function hitches(freeze)
 local s=start({freeze=freeze});local sequence=1;local firstLog=#logs+1
 for hitch=1,3 do
  local before=motion(s);local state=F.state();local position=copy(state.camera.position);local rotation=copy(state.camera.rotation)
  local traces=state.traces
  sequence=sequence+1;F.input(packet(sequence,true,true));F.advance(2.5)
  state=F.state()
  assert(state.destroyed==0 and state.pc.view==state.camera and state.pawn.disabled,
   'fresh-controller 2.5s streaming hitch must retain the FPV session')
  same(before,motion(s),'flight motion and battery')
  same(position,state.camera.position,'camera position');same(rotation,state.camera.rotation,'camera rotation')
  assert(state.traces==traces,'discarded hitch must not run catch-up collision traces')
  sequence=sequence+1;F.input(packet(sequence,true,true));F.advance(.02)
  state=F.state()
  assert(state.destroyed==0 and state.pc.view==state.camera,'following normal tick must remain in FPV')
  assert(s.flightSeconds>before.flightSeconds and s.flightSeconds-before.flightSeconds<.03,
   'following normal tick must account only its own interval')
  local moved=false;for _,axis in ipairs({'x','y','z'})do moved=moved or s.flight.p[axis]~=before.p[axis]end
  assert(moved and state.traces>traces,'following normal tick must resume actual flight and collision work')
 end
 local resumed=0;for i=firstLog,#logs do if logs[i]:find('Flight resumed after 2.500s frame stall; elapsed movement discarded',1,true)then resumed=resumed+1 end end
 assert(resumed==3,'actual main must report discarding each fresh-controller hitch')
 close();groups=groups+1
 rawPrint('PASS '..(freeze and'frozen-world real-clock'or'normal-world')..' repeated2.5s fresh-input hitches retain FPV, discard motion/battery/collision catch-up and resume next tick')
end
local ok,why=xpcall(function()
 local flight=start()
 local original=distanceProbe.update
 local saved=distanceProbe.save
 distanceProbe.save=function()return true end
 local seen={}
 distanceProbe.update=function(s,system,v,...)seen[#seen+1]=v;return original(s,system,v,...)end
 local function selectDistance(index,sequence,delay)
  assert(distanceProbe.testCommand('FPVDistance '..index))
  F.input(packet(sequence,true,true));F.advance(delay)
 end
 selectDistance(0,2,.02);selectDistance(3,3,.04);selectDistance(6,4,.03)
 assert(seen[1]==0 and seen[2]==0 and seen[3]==0)
 F.input(packet(5,true,true));F.advance(.4);assert(seen[4]==6)
 selectDistance(1,6,.02);assert(seen[5]==1)
 distanceProbe.save=saved
 rawPrint('PASS rapid upward changes merged, reduction immediate')
 distanceProbe.update=function()error('transient streaming fault')end
 F.input(packet(7,true,true));F.advance(.02)
 assert(F.state().destroyed==0 and flight.distanceFailures==1)
 distanceProbe.update=original
 F.input(packet(8,true,true));F.advance(.02)
 assert(F.state().destroyed==0 and not flight.distanceFailures)
 close()
 groups=groups+1;rawPrint('PASS transient distance failure retains camera and retries successfully')
 hitches(false);hitches(true)
 start();F.advance(2.5);F.restored()
 assert(F.state().destroyed==1,'unchanged sequence must still expire during a long hitch')
 groups=groups+1;rawPrint('PASS stale sequence during2.5s hitch still restores character')
 start();F.input(packet(2,false,true));F.advance(2.5);F.restored()
 assert(F.state().destroyed==1,'fresh disconnected packet must still return to character')
 groups=groups+1;rawPrint('PASS disconnected controller during2.5s hitch still restores character')
 start();F.replaceWorld();F.input(packet(2,true,true));F.advance(2.5)
 local state=F.state()
 assert(state.destroyed==0 and not state.camera.invalid,'owner turnover must not destroy through retired camera bindings')
 groups=groups+1;rawPrint('PASS owner turnover still abandons old camera without native teardown through retired handles')
 assert(mainLoads==6,'every case must load the selected actual main source')
end,debug.traceback)
F.cleanup();io.open=rawOpen;dofile=rawDofile;print=rawPrint
if not ok then error(why,0)end
rawPrint('PASS '..groups..' actual-main streaming-stall groups; injected lifecycle bindings, no game/process/target writes')
