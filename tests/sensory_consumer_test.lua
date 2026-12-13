-- Actual embedded Lua; protected UE4SS fixture + independent file/native model.
-- The native C++ suite proves the real detour. This suite proves Lua transport,
-- late consumer ordering and lifecycle; it does not claim actual engine pixels.
local realOpen,realLoadlib,realClock,realRemove=io.open,package.loadlib,os.clock,os.remove
local factoryPath='tests/sensory_guard_test.lua'
local input=assert(realOpen(factoryPath,'rb'));local original=input:read('a');input:close()
local prefix=assert(original:match('^(.-)\ntest%('))
local function replace(a,b)
 local first,last=prefix:find(a,1,true);assert(first,'fixture insertion absent: '..a)
 assert(not prefix:find(a,last+1,true),'fixture insertion ambiguous')
 prefix=prefix:sub(1,first-1)..b..prefix:sub(last+1)
end
replace('local methods={',"local methods={type=callable(name..'.type',function()return 'UObject'end),")
replace("local address=callable(name..'.GetAddress',function()return state.id end)",
 "local address=callable(name..'.GetAddress',function()return state.id end)\n        local scriptType=callable(name..'.type',function()return 'UScriptStruct'end)")
replace("if key=='Object'then return state.object", "if key=='type'then return scriptType elseif key=='Object'then return state.object")
replace('local o={};state.object=o','local o={};state.object=o;f.states=f.states or {};f.states[o]=state')
replace("GetArrayDataAddress=callable('array.GetArrayDataAddress',function()return 0x4000 end)",
 "GetArrayDataAddress=callable('array.GetArrayDataAddress',function()return f.arrayData or 0x4000 end)")
replace('    f.module=loadGuard()', '    assert(SENSORY_TEST_ATTACH)(f)\n    f.module=loadGuard()')
replace("if path==CNPP then","if path==f.radPath then return f.rad end;if path==CNPP then")
local rawFactory=assert(load(prefix..'\nreturn fixture','@'..factoryPath))()
local total=0
local function test(name,fn)
 local ok,why=pcall(fn)
 io.open,package.loadlib,os.clock,os.remove=realOpen,realLoadlib,realClock,realRemove
 assert(ok,why);total=total+1;print('PASS '..name)
end
local function split(text)local t={};for part in(text or ''):gmatch('%S+')do t[#t+1]=part end;return t end
local function methods(f)
 local n=0;for label,count in pairs(f.calls)do if label:match('^[^.]+%.[A-Z]')or label:match('%.type$')then n=n+count end end
 return n
end
local function indices(f)local n=0;for label,count in pairs(f.calls)do if label:match('^array.index:')then n=n+count end end;return n end
function SENSORY_TEST_ATTACH(f)
 f.now=0
 local n={pid=24680,token=0,ready=true,active=false,code=0,matched=0,suppressed=0,invalid=0,expired=0,
          threadRejected=0,count=0,mask=0,last={0,0},calls={},controls={},targets={},lastTick=0}
 f.native=n
 local function id(o)return f.states[o].id end
 local function fresh()return n.active and f.now>=n.lastTick and f.now-n.lastTick<=1.1 end
 local function report()
  if n.statusOverride then return n.statusOverride end
  return string.format('ZFPVS1 %d %d %d %d %d %d %d %d %d %d %d %d %.9g %.9g\n',
   n.ready and 1 or 0,fresh()and 1 or 0,n.reportPID or n.pid,n.reportToken or n.token,n.matched,n.suppressed,
   n.invalid,n.expired,n.threadRejected,n.code,n.count,n.mask,n.last[1],n.last[2])
 end
 local function command(full)
  local t=split(n.control);n.control=nil
  if t[1]~='ZFPVS1'or tonumber(t[2])==nil or tonumber(t[2])<=0 or tonumber(t[3])~=n.pid then return end
  if not full then if #t~=3 then return end;return{token=tonumber(t[2])}end
  local count=tonumber(t[8]);if(count<1 or count>4)or #t~=8+2*count then return end
  if tonumber(t[4],16)~=id(f.world)or tonumber(t[5],16)~=id(f.weather)or tonumber(t[6],16)~=id(f.component)or tonumber(t[7],16)~=id(f.manager)then return end
  local targets={}
  for i=1,count do
   local mid,parent=tonumber(t[7+2*i],16),tonumber(t[8+2*i],16)
   local accepted=mid==id(f.cnppMID)and parent==id(f.cnpp)or mid==id(f.faradayMID)and parent==id(f.faraday)or f.rad and mid==id(f.radMID)and parent==id(f.rad)
   if not accepted then return end;targets[mid]=i
  end
  return{token=tonumber(t[2]),targets=targets,count=count}
 end
 local exports={
  init=function()end,
  arm=function()
   n.active=false;n.targets={};local c=command(true)
   if not c then n.code=4;return end
   n.token=c.token;n.targets=c.targets;n.count=c.count;n.active=true;n.lastTick=f.now;n.code=0
  end,
  tick=function()
   local c=command(false)
   if not c or c.token~=n.token then n.code=7;return end
   if not fresh()then n.active=false;n.code=5;n.expired=n.expired+1;return end
   n.lastTick=f.now;n.code=0
  end,
  poll=function()end,
  disarm=function()
   local c=command(false)
   if not c or c.token~=n.token then n.code=7;return end
   n.active=false;n.targets={};n.count=0;n.code=0
  end,
 }
 package.loadlib=function(path,name)
  assert(path:match('ZoneFPVSensory%.dll$'),'existing Native/Input must not be loaded')
  local key=name:match('^zonefpv_sensory_(%a+)$');assert(exports[key],'unexpected native export')
  return function(...)
   assert(select('#',...)==0,'Native transport receives no Lua ABI arguments')
   n.calls[key]=(n.calls[key]or 0)+1;exports[key]()
   if not(key=='init'and n.initPublicationFails)then n.statusExists=true end
  end
 end
 io.open=function(path,mode)
  if path:match('sensory%-status%.txt$')then
   assert(mode=='rb');if not n.statusExists then return nil,'status absent'end
   local value=report();local offset=1
   return{read=function(_,size)local out=value:sub(offset,offset+size-1);offset=offset+#out;return #out>0 and out or nil end,close=function()return true end}
  elseif path:match('sensory%-control%.txt$')then
   assert(mode=='wb');local pieces={}
   return{write=function(self,text)pieces[#pieces+1]=text;return self end,
          close=function()n.control=table.concat(pieces);n.controls[#n.controls+1]=n.control;return true end}
  end
  return realOpen(path,mode)
 end
 os.clock=function()return f.now end
 os.remove=function(path)
  assert(path:match('sensory%-status%.txt$'),'only stale native status cleanup allowed')
  n.statusRemovals=(n.statusRemovals or 0)+1;n.statusExists=false;return true
 end
 RegisterHook=function()error('No reflected AddOrUpdate hook exists or is needed')end
 function n.consume(o,weight)
  if not fresh()then return weight end
  local index=n.targets[id(o)];if not index then return weight end
  n.matched=n.matched+1;n.last[index]=weight;n.mask=n.mask|(1<<(index-1))
  if weight<=0 then return weight end
  n.suppressed=n.suppressed+1;return 0
 end
end
local function fixture()
 local f=rawFactory();function f.update(now)f.now=now or 0;f.module.update(f.s,f.now)end
 return f
end

test('actual embedded client arms exact pair and later native consumer suppresses without any WB writes',function()
 local f=fixture();f.update(0)
 -- A native phase begins AFTER the Lua callback, so old row-zero fallback is inadequate.
 f.cnppState.weight=.91;f.faradayState.weight=.63
 assert(f.native.consume(f.cnppMID,.91)==0 and f.native.consume(f.faradayMID,.63)==0,
  'Late positive native render contributions must be excluded after the Lua callback')
 assert(f.native.active and f.native.count==2,'Lua must explicitly arm the exact native consumer transport')
 assert(f.native.consume(f.weatherMaterial,.23)==.23 and f.native.consume(f.thermalMaterial,.61)==.61)
 assert(f.native.consume(f.foreignMID,.8)==.8 and f.native.consume(f.decoyMID,.9)==.9)
 assert(f.cnppState.weight==.91 and f.faradayState.weight==.63 and #f.writes==0)
 assert(f.native.suppressed==2 and f.hookRegistrations==0)
end)

test('steady frames are bounded cached bindings with no global discovery arrays or repeated exceptions',function()
 local f=fixture();f.update(0);local scans=indices(f);local count=methods(f);local before=count
 for i=1,9 do
  f.update(i*.05);local nextCount=methods(f);assert(nextCount-count<150,'cached frame must stay below150 protected UE methods');count=nextCount
 end
 assert(indices(f)==scans and f.calls['find:CameraManager']==1 and f.calls['find:WeatherController']==1)
 assert(#f.writes==0 and f.hookRegistrations==0)
 print('METRIC cached_frames=9 native_methods='..(methods(f)-before)..' array_indices=0 WB_writes=0')
end)

test('radiation overlay follows flight option independently of the CNPP and Faraday guards',function()
 local f=fixture()
 local leaf='MI_PPM_PostProcess_Radiation_Inst'
 f.radPath='/Game/_Stalker_2/Materials/PostProcess/Radiation/'..leaf..'.'..leaf
 f.rad=f.object('radAsset',{path=f.radPath},'MaterialInstanceConstant')
 f.radMID=f.mid('radMID',f.rad)
 f.rows[#f.rows+1]=f.row('radRow',f.radMID,.8)
 f.s.experimentOptions={radiationEffects=false}
 f.update(0)
 assert(f.native.count==3 and f.native.consume(f.radMID,.8)==0)
 local find=StaticFindObject
 local calls=0
 StaticFindObject=function(path)calls=calls+1;return find(path)end
 for i=1,3600 do f.update(i/60)end
 assert(calls==0,'absent HDR variant must not trigger periodic registry scans')
 assert(f.native.active and f.native.count==3 and f.native.consume(f.radMID,.8)==0)
 local hdr=leaf..'_HDR'
 f.radPath='/Game/_Stalker_2/Materials/PostProcess/Radiation/'..hdr..'.'..hdr
 f.rad=f.object('hdrAsset',{path=f.radPath},'MaterialInstanceConstant')
 f.states[f.radMID].fields.Parent=f.rad
 f.update(60.5)
 assert(calls==1 and f.native.count==3 and f.native.consume(f.radMID,.8)==0)
 StaticFindObject=find
 f.s.experimentOptions.radiationEffects=true
 f.module.restore(f.s)
 f.update(61)
 assert(f.native.count==2 and f.native.consume(f.radMID,.8)==.8 and f.native.consume(f.cnppMID,.8)==0)
 f.restore()
end)

test('slot reorder data reallocation and replacement materials rearm within one discovery',function()
 local f=fixture();f.update(0);local first=f.native.token
 f.rows={f.faradayRow,f.weatherRow,f.cnppRow,f.decoyRow};f.update(.5)
 assert(f.native.active and f.native.token~=first and #f.writes==0,'slot change must arm before poll failure')
 local reordered=f.native.token;f.arrayData=0x5000;f.update(1.0)
 assert(f.native.active and f.native.token~=reordered,'data reallocation must rearm within one discovery')
 local reallocated=f.native.token
 local old=f.cnppMID;f.cnppMID=f.mid('newCNPP',f.cnpp);f.cnppState.object=f.cnppMID
 f.update(1.5);assert(f.native.active and f.native.token~=reallocated)
 assert(f.native.consume(old,.7)==.7 and f.native.consume(f.cnppMID,.7)==0)
end)

test('restore and abandon revoke tokens without touching departed UObject wrappers',function()
 local f=fixture();f.update(0);local before=#f.trace;f.poison=true
 f.module.abandon(f.s)
 assert(#f.trace==before and not f.native.active and f.s.sensoryGuard==nil and #f.writes==0)
 f.module.restore(f.s);assert(#f.trace==before)
end)

test('current context loss disarms and never adopts foreign pawn or foreign manager',function()
 local f=fixture();f.update(0);local old=f.s.sensoryGuard
 f.pcState.fields.Pawn=f.object('newPawn',{world=f.foreignWorld},'Pawn')
 f.update(.05);assert(not old.active and not f.native.active and f.s.sensoryGuard==nil)
 assert(#f.writes==0 and f.native.consume(f.cnppMID,.8)==.8)
end)

test('expired native lease fails closed then requalifies with a new token on later discovery',function()
 local f=fixture();f.update(0);local first=f.native.token
 f.now=1.2;assert(f.native.consume(f.cnppMID,.8)==.8,'expired consumer must pass ordinary render')
 f.update(1.2);assert(not f.native.active and f.s.sensoryGuard.binding==nil)
 f.update(1.7);assert(f.native.active and f.native.token~=first and f.native.consume(f.cnppMID,.8)==0)
end)

test('malformed wrong-PID and wrong-token status never acknowledge suppression',function()
 for _,mode in ipairs({'malformed','pid','token'})do
  local f=fixture()
  if mode=='malformed'then f.native.statusOverride='ZFPVS1 not-a-status'
  elseif mode=='pid'then f.native.reportPID=f.native.pid+1 end
  f.update(0)
  if mode=='token'then f.native.reportToken=f.native.token+1;f.update(.5)end
  assert(not f.native.active and(not f.s.sensoryGuard or not f.s.sensoryGuard.binding))
  assert(#f.writes==0)
 end
end)

test('failed init publication cannot adopt a previous ready status or PID',function()
 local f=fixture()
 f.native.statusExists=true;f.native.statusOverride='ZFPVS1 1 1 24680 73 6 6 0 0 0 0 2 3 1 1\n'
 f.native.initPublicationFails=true
 f.update(0)
 assert(f.native.statusRemovals==1 and not f.native.statusExists,'previous status must be removed before init')
 assert(not f.native.active and not f.s.sensoryGuard.binding and(f.native.calls.arm or 0)==0)
 assert(#f.writes==0)
end)

test('only the exact Faraday event receives reflected Stop arguments at bounded20Hz',function()
 local f=fixture();f.update(0)
 for i=1,100 do f.update(i*.01)end
 assert(#f.audioStops>=14 and #f.audioStops<=21,'bounded20Hz exact event stop')
 for _,row in ipairs(f.audioStops)do assert(row.action==0 and row.actor==nil and row.playingID==0 and row.transition==0 and row.curve==4)end
 f.restore();local before=#f.audioStops;f.now=2;assert(#f.audioStops==before)
 assert(#f.writes==0 and f.hookRegistrations==0)
end)
print('PASS sensory consumer transport groups='..total)
