local M=dofile(arg[1]or'mod/Scripts/world_distance.lua')
assert(type(M.updateRender)=='function'and type(M.detachRender)=='function'and type(M.restoreRenderFresh)=='function',
 'Selected render distance must apply independently of the WP loading ramp')
FindAllOf=function()return{}end
local function sample(now,changes)
 local value={known=true,seq=1,observed=now,ram=512,commit=10283,used=416004,maximum=720896,
  memoryFallback=true,projectedCommit=10000}
 for k,v in pairs(changes or{})do value[k]=v end
 return value
end
local function fixture(baseline)
 local values={['r.ViewDistanceScale']=baseline or .8};local calls={};local sys={};local logs={}
 function sys:GetConsoleVariableFloatValue(name)
  if self.readError and name=='r.ViewDistanceScale'then error('getter failed')end
  if self.beforeRead then self.beforeRead(name,values)end
  return values[name]or -1
 end
 function sys:ExecuteConsoleCommand(pc,cmd,owner)
  assert(pc==owner);local name,raw=cmd:match('^(%S+) (%S+)$')
  calls[#calls+1]={pc=pc,name=name,value=tonumber(raw)}
  if not self.deny then values[name]=tonumber(raw)end
  if self.failReadAfterWrite then self.readError=true end
  if self.throwAfter then error('setter threw after write')end
 end
 local s={pc={}};local function log(v)logs[#logs+1]=v end
 return s,sys,values,calls,log,logs
end
local s,sys,v,calls,log=fixture()
M.update(s,sys,6,log,10,true,sample(10))
assert(v['r.ViewDistanceScale']==.8 and #calls==0)
assert(M.status(s).requested==0 and M.status(s).render.multiplier==1 and M.status(s).render.available and not M.status(s).render.limited,
 'World coverage preserves native renderer fade-IN independently of its WP-admission/fallback latch')
M.updateRender(s,sys,6,log,10.1,sample(10.1));assert(#calls==1)
M.updateRender(s,sys,0,log,10.2,sample(10.2));assert(v['r.ViewDistanceScale']==.8 and #calls==2)
M.restore(s,log);assert(not M.hasRenderDebt())
print('PASS world update preserves exact renderer baseline; standalone renderer API still applies/readbacks selected10 and exact1x reversal')
for _,change in ipairs({{known=false},{ram=0},{ram=255,commit=2200},{commit=1535},{observed=8},{observed=11},{maximum=720896,used=699270},{ram=false},{seq=0}})do
 s,sys,v,calls,log=fixture();M.updateRender(s,sys,6,log,10,sample(10));assert(#calls==1)
 M.updateRender(s,sys,6,log,10.1,sample(10.1,change));assert(v['r.ViewDistanceScale']==.8 and s.renderDistanceStatus.limited)
 M.restore(s,log)
end
s,sys,v,calls,log=fixture();M.updateRender(s,sys,6,log,10,sample(10));M.updateRender(s,sys,6,log,10.05,sample(10.05),true)
assert(v['r.ViewDistanceScale']==.8 and s.renderDistanceStatus.limited);M.restore(s,log)
print('PASS stale/future/unknown/missingRAM/zeroRAM/lowRAM+weakcommit/1535commit/97percent-pool/seq0 and currentglobalcritical restore immediately; no WP-latch coupling')
s,sys,v,calls,log=fixture(4);M.updateRender(s,sys,6,log,10,sample(10))
assert(v['r.ViewDistanceScale']==10 and s.renderDistanceStatus.multiplier==2.5 and s.renderDistanceStatus.clamped)
M.restore(s,log);assert(v['r.ViewDistanceScale']==4)
s,sys,v,calls,log=fixture(10);M.updateRender(s,sys,6,log,10,sample(10));assert(#calls==0 and s.renderDistanceStatus.clamped and s.renderDistanceStatus.multiplier==1)
M.restore(s,log)
print('PASS absolute cinematic10 cap, effective2.5x from baseline4; already10 never becomes100 or claims10x')
for _,external in ipairs({0,2.1,20})do
 s,sys,v,calls,log=fixture();M.updateRender(s,sys,6,log,10,sample(10));v['r.ViewDistanceScale']=external
 M.updateRender(s,sys,6,log,11,sample(11));assert(s.renderDistanceStatus.foreign and #calls==1)
 M.restore(s,log);assert(v['r.ViewDistanceScale']==external and #calls==1)
end
print('PASS external zero/positive/above-cap ownership loss; no overwrite/rearm/old-baseline restore')
s,sys,v,calls,log=fixture();sys.throwAfter=true;M.updateRender(s,sys,6,log,10,sample(10))
assert(v['r.ViewDistanceScale']==8 and s.renderDistanceStatus.pending and not s.renderDistanceStatus.available)
sys.throwAfter=false;M.restore(s,log);assert(v['r.ViewDistanceScale']==.8 and not M.hasRenderDebt())
s,sys,v,calls,log=fixture();sys.deny=true;M.updateRender(s,sys,6,log,10,sample(10))
assert(v['r.ViewDistanceScale']==.8 and s.renderDistanceStatus.pending);M.restore(s,log);assert(not M.hasRenderDebt())
print('PASS throw-after-write intent restored exactly; denied command never confirmed; no false selection ACK')
s,sys,v,calls,log=fixture();M.updateRender(s,sys,6,log,10,sample(10));sys.throwAfter=true;M.restore(s,log)
assert(M.hasRenderDebt()and v['r.ViewDistanceScale']==.8);sys.throwAfter=false
assert(M.restoreRenderFresh(sys,{},log)and not M.hasRenderDebt()and #calls==2)
print('PASS failed restore afterphysicalwrite keeps scalar debt until fresh read acknowledges original; no duplicate setter')
s,sys,v,calls,log=fixture();M.updateRender(s,sys,6,log,10,sample(10));local oldpc=s.pc
local count=#calls;M.detachRender(s);assert(M.hasRenderDebt()and #calls==count and not s.renderDistance)
local freshpc={};sys.readError=true
local nextSession={pc=freshpc};M.updateRender(nextSession,sys,6,log,11,sample(11))
assert(nextSession.renderDistanceStatus.pending and #calls==count,'Unresolved old intent fences new baseline adoption')
sys.readError=false;assert(M.restoreRenderFresh(sys,freshpc,log));assert(v['r.ViewDistanceScale']==.8 and calls[#calls].pc==freshpc and calls[#calls].pc~=oldpc)
M.updateRender(nextSession,sys,6,log,12,sample(12));assert(v['r.ViewDistanceScale']==8);M.restore(nextSession,log)
print('PASS worldcancel detaches without native call; fresh controller closes exact scalar debt; old handle never invoked and baseline never compounds')
s,sys,v,calls,log=fixture(0);M.updateRender(s,sys,6,log,10,sample(10));assert(#calls==0 and not s.renderDistanceStatus.available)
v['r.ViewDistanceScale']=1;M.updateRender(s,sys,6,log,11,sample(11));assert(v['r.ViewDistanceScale']==10);M.restore(s,log)
s,sys,v,calls,log=fixture(1e-9);M.updateRender(s,sys,6,log,10,sample(10));assert(#calls==1 and s.renderDistanceStatus.multiplier==10);M.restore(s,log)
print('PASS unavailable CVar fails closed and boundedretry recovers; tiny validbaseline uses relative readback rather thanfalse no-op confirmation')
s,sys,v,calls,log=fixture();M.updateRender(s,sys,6,log,10,sample(10));local reads=0
sys.beforeRead=function(name,values)if name=='r.ViewDistanceScale'then reads=reads+1;if reads==2 then values[name]=2.2 end end end
M.updateRender(s,sys,0,log,11,sample(11));assert(v['r.ViewDistanceScale']==2.2 and #calls==1 and s.renderDistanceStatus.foreign)
M.restore(s,log);assert(v['r.ViewDistanceScale']==2.2)
print('PASS external drift at the closing restore read never gets overwritten or reported as confirmed native1x')
s,sys,v,calls,log=fixture();sys.failReadAfterWrite=true;M.updateRender(s,sys,6,log,10,sample(10))
assert(v['r.ViewDistanceScale']==8 and s.renderDistanceStatus.pending);M.restore(s,log);assert(M.hasRenderDebt())
sys.failReadAfterWrite=false;sys.readError=false;assert(M.restoreRenderFresh(sys,{},log)and not M.hasRenderDebt()and v['r.ViewDistanceScale']==.8)
print('PASS postsetter getter failure retains exact attempted value; failed exit read fences new adoption until fresh bounded restoration')
