local npcSource=assert(arg[1]);local particlesSource=assert(arg[2]);local mode=arg[3]or'all'
local function text(path)local f=assert(io.open(path,'rb'));local t=f:read('a');f:close();return t end
local fixturePath='tests/npc_anchor_diagnostic_test.lua'
local prefix=assert(text(fixturePath):match('^(.-)\ntest%('))
local npcFixture=assert(load(prefix..'\nreturn fixture','@'..fixturePath))()
local particlePath='tests/fpv_particles_test.lua'
local particlePrefix=assert(text(particlePath):match('^(.-)\nlocal s,source=setup%(%)'))
particlePrefix=particlePrefix:gsub("local M=dofile%('mod/Scripts/fpv_particles.lua'%)","local M=dofile(arg[2])",1)
local function particleFixture()
 return assert(load(particlePrefix..'\nreturn {M=M,setup=setup,library=library,clones=clones,log=log,rawOpen=rawOpen}','@'..particlePath))()
end
local function retained()
 local keeps,seen,distinct={}, {},0
 local function write(out,owner)
  assert(type(out)=='table'and next(out)==nil,'old OutHit payload leaked into another call')
  keeps[#keeps+1]=out
  if not seen[out]then seen[out]=true;distinct=distinct+1 end
  out.Actor=owner;out.Location={X=1,Y=2,Z=3};out.Collision={nested={owner=owner}}
 end
 return write,function(maximum)
  assert(distinct<=maximum,'fresh reflected OutHit table retained on every movement/flight: '..distinct)
  for _,out in ipairs(keeps)do assert(next(out)==nil,'registry retained a previous actor/nested hit payload')end
  return #keeps,distinct
 end
end
local count=0
local function test(name,fn)if mode=='all'or mode==name then fn();count=count+1;print('PASS '..name)end end
test('anchor-payload-bounded-across-fifty-flights',function()
 local f=npcFixture();local write,check=retained()
 function f.pawn:K2_SetActorLocation(p,sweep,out,teleport)
  assert(sweep==false and teleport==true);write(out,self);self.position=p;self.moves=self.moves+1;return true
 end
 for flight=1,50 do
  for i=1,40 do f.update(flight*3+i*.05,{X=flight*10000+i*25,Y=2,Z=3})end
  f.module.restore(f.s)
 end
 local calls,distinct=check(1);assert(calls>=2000 and f.s.npcAnchor==nil)
 print('MODEL anchor registry refs='..calls..'; distinct cleared tables='..distinct..'; refs themselves remain')
end)
test('anchor-throw-and-reentrant-native-callback-clear-carriers',function()
 local f=npcFixture();local write,check=retained();local nested=false;local fail=true
 function f.pawn:K2_SetActorLocation(p,sweep,out,teleport)
  assert(sweep==false and teleport==true);write(out,self)
  if fail then fail=false;error('after native payload marshaling')end
  if not nested then nested=true;f.module.update(f.s,true,{X=p.X+100,Y=p.Y,Z=p.Z});nested=false end
  self.position=p;return true
 end
 assert(not pcall(f.update,1,{X=1000,Y=2,Z=3}))
 assert(next(f.s.npcAnchor.lastPosition)~=nil,'previous success is preserved after failed movement')
 f.update(2,{X=2000,Y=2,Z=3});f.module.restore(f.s)
 local calls,distinct=check(2);assert(calls>=5 and distinct==2)
end)
test('particle-payload-bounded-across-fifty-flights-and-errors',function()
 local f=particleFixture();local write,check=retained();local spawn=f.library.SpawnSystemAttached
 local throwNext=false
 f.library.SpawnSystemAttached=function(...)
  local c=spawn(...)
  function c:K2_SetWorldRotation(v,sweep,out,teleport)assert(sweep==false and teleport==true);write(out,self)end
  function c:K2_SetWorldLocation(v,sweep,out,teleport)
   assert(sweep==false and teleport==true);write(out,self)
   if throwNext then throwNext=false;error('after native particle payload marshaling')end
   self.position=v;self.locations=self.locations+1
  end
  return c
 end
 for flight=1,50 do
  local s=f.setup();f.M.update(s,flight*10,'mock/',f.log)
  for i=1,40 do s.flight.p.x=100+i;f.M.update(s,flight*10+i*.11,'mock/',f.log)end
  f.M.restore(s);assert(not s.fpvParticles)
 end
 local s=f.setup();f.M.update(s,1000,'mock/',f.log);throwNext=true;s.flight.p.x=1000
 f.M.update(s,1000.2,'mock/',f.log);f.M.restore(s)
 local calls,distinct=check(1);assert(calls>=2000)
 for _,clone in ipairs(f.clones)do assert(clone.invalid,'all owned clones must retire normally after every flight/error')end
 io.open=f.rawOpen
 print('MODEL particles registry refs='..calls..'; distinct cleared tables='..distinct..'; refs themselves remain')
end)
assert(count>0)
print('PASS flight outparam payload retention '..count..' groups; modeled installed registry behavior, no live timing/GPU claim')
