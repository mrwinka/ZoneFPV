-- Suppress player camera feedback during FPV. Keep world weather/materials,
-- particles under their original game ownership. Character recovery removes
-- only verified concussion/explosion feedback through normal effect callbacks.
local M={}
local recovery
local recoverySeconds=5
local here=debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])')
-- BEGIN FPV SENSORY GUARD
local sensoryGuard=(function()
-- Rendering is excluded at the exact native blendable consumer, after the
-- game's camera processors. Never race native code by rewriting WB weights.
local M={}
local here=debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])')
local context=dofile(here..'owner_context.lua')
local root=here..'../'
local tokenCounter=0
local targets={
 {label='CNPP memory',path='/Game/_Stalker_2/Materials/PostProcess/Archanomaly/MI_Archianomaly_Proto_Inst.MI_Archianomaly_Proto_Inst'},
 {label='Faraday interference',path='/Game/_Stalker_2/Materials/PostProcess/Faraday/PPI_Faraday.PPI_Faraday'},
}
for _,suffix in ipairs({'','_HDR'})do
 local leaf='MI_PPM_PostProcess_Radiation_Inst'..suffix
 targets[#targets+1]={label='Radiation',path='/Game/_Stalker_2/Materials/PostProcess/Radiation/'..leaf..'.'..leaf}
end
for _,target in ipairs(targets)do target.leaf=target.path:match('([^.]+)$')end
local eventPath='/Game/_STALKER2/Audio/WwiseAudio/Events/DLC-1/AudioScatterer/AS_IronForest/SFX_AS_IronForest_FaradayDetails_2D.SFX_AS_IronForest_FaradayDetails_2D'
local audioObserverAttempted,audioObserverReady,liveSensory=false,false,nil
local function call(o,k,...)
 local ok,v=pcall(function(...)return o[k](o,...)end,...);if ok then return v end
end
local function field(o,k)local ok,v=pcall(function()return o[k]end);if ok then return v end end
local function valid(o)return call(o,'IsValid')==true and call(o,'HasAnyFlags',0x18030)~=true end
local function finite(v)return type(v)=='number'and v==v and math.abs(v)<math.huge end
local function uint(v,max)return finite(v)and v%1==0 and v>=0 and v<=(max or 0x1fffffffffffff)end
local function stamp(o)
 if not valid(o)then return end
 local c=call(o,'GetClass');local a,n=call(o,'GetAddress'),call(o,'GetFName')
 if not uint(a)or a==0 or not n or not valid(c)then return end
 return {address=a,name=n,class=call(c,'GetAddress')}
end
local function matches(id,o)
 if not id or not valid(o)or call(o,'GetAddress')~=id.address then return false end
 local c=call(o,'GetClass')
 return valid(c)and call(c,'GetAddress')==id.class and call(o,'GetFName')==id.name
end
-- Fixed resident assets/default libraries are process-wide; a flight is not
-- a reason to repeat the same global registry walk. Never cache world actors,
-- local MIDs or any write authority. Revalidate identity AND the full package
-- path: address/class/leaf-name reuse alone cannot retain path authority. On
-- reuse, keep identity-qualified fixed assets without a timed registry walk;
-- every hit still validates identity and full display path. Retry absent
-- assets after half a second so late loading cannot become permanent negative.
local residentAssets,residentCount={},0
function M.resident(path,now,allowed,newParent)
 local function current()return not allowed or allowed()end
 if type(path)~='string'or type(StaticFindObject)~='function'or not current()then return end
 if not finite(now)then now=os.clock()end
 local entry=residentAssets[path]
 if entry and finite(now)and now>=entry.at then
  if entry.object and matches(entry.id,entry.object)
   and call(entry.object,'GetFullName')==entry.full
   and(not newParent or matches(entry.id,newParent))then
   if current()then return entry.object end;return
  elseif not entry.object and now<entry.at+.5 and not newParent then return end
 end
 if not current()then return end
 local ok,object=pcall(StaticFindObject,path)
 if not current()then return end
 if not ok then return end -- API errors are not evidence of asset absence.
 local id=stamp(object)
 if id and(not uint(id.class)or id.class==0)then id=nil end
 local full=id and call(object,'GetFullName')
 -- StaticFindObject performed the exact path lookup. GetFullName is an opaque
 -- identity display: retail UE4SS may use "Object /Package:Leaf" instead of
 -- "Class /Package.Leaf". Retain and compare it on reuse, never parse it as
 -- the lookup path or reject a valid result before publishing its cache.
 if type(full)~='string'then id=nil end
 if not current()then return end
 if (id or not valid(object))and finite(now)and(entry or residentCount<64)then
  if not entry then residentCount=residentCount+1 end
  residentAssets[path]={at=now,object=id and object or nil,id=id,full=full}
 end
 -- Older wrappers without a complete identity retain the uncached path.
 if current()then return object end
end
local function address(o)return valid(o)and call(o,'GetAddress')or nil end
local function same(a,b)return a and b and address(a)==address(b)end
local function current(g,s)
 if not g or not g.active or not s or s.sensoryGuard~=g then return false end
 local ok,v=pcall(context.matchesCurrent,g.context,s.pc)
 return ok and v and matches(g.pcmID,field(s.pc,'PlayerCameraManager'))
  and g.active and s.sensoryGuard==g
end
local function live(g)return g and g.active and g.session and g.session.sensoryGuard==g end
local function audioCurrent(g)
 return matches(g.audioID,g.audioEvent)and matches(g.audioOuterID,g.audioOuter)
  and same(call(g.audioEvent,'GetOuter'),g.audioOuter)
end
local function exactAudioDisplay(g,o,full,kind,path,classPath)
 if not live(g)then return false end
 if full==kind..' '..path then return true end
 if full~='Object '..path:gsub('%.',':')then return false end
 -- Retail's generic Object prefix carries no class name. Retain the exact
 -- native asset/package class restriction separately for notification input.
 local c=call(o,'GetClass');if not live(g)then return false end
 if not valid(c)or not live(g)then return false end
 local name=call(c,'GetFullName')
 return live(g)and(name=='Class '..classPath or name=='Object '..classPath:gsub('%.',':'))
end
local function captureAudio(g,a)
 if not live(g)or not valid(a)then return false end
 local full=call(a,'GetFullName')
 if not live(g)then return false end
 if full==nil or full==''then return nil end
 if not exactAudioDisplay(g,a,full,'AkAudioEvent',eventPath,'/Script/AkAudio.AkAudioEvent')or not live(g)then return false end
 local outer=call(a,'GetOuter')
 if not live(g)or not valid(outer)then return nil end
 local outerName=call(outer,'GetFullName')
 if outerName==nil or outerName==''then return nil end
 if not exactAudioDisplay(g,outer,outerName,'Package',eventPath:match('^(.-)%.'),'/Script/CoreUObject.Package')or not live(g)then return false end
 if not live(g)then return false end
 local id,outerID=stamp(a),stamp(outer)
 if not live(g)or not id or not outerID then return nil end
 g.audioEvent=a;g.audioID=id;g.audioOuter=outer;g.audioOuterID=outerID
 g.audioQueue={};g.audioOverflow=nil
 return true
end
local function prepareAudioObserver()
 if audioObserverAttempted then return end
 audioObserverAttempted=true
 if type(NotifyOnNewObject)~='function'then return end
 audioObserverReady=pcall(NotifyOnNewObject,'/Script/AkAudio.AkAudioEvent',function(a)
  -- Construction can be on a loading thread. Queue only; no UObject reads,
  -- clock queries or bindings here. Classification belongs to EngineTick.
  local g=liveSensory
  if live(g)then
   if #g.audioQueue<16 then g.audioQueue[#g.audioQueue+1]={object=a,tries=0,at=g.now}
   else g.audioOverflow=true end
  end
 end)
end
local function discoverAudio(g,now)
 if now<(g.nextAudioDiscovery or 0)and #g.audioQueue==0 then return end
 g.nextAudioDiscovery=now+.5
 if audioCurrent(g)then return end
 g.audioEvent=nil;g.audioID=nil;g.audioOuter=nil;g.audioOuterID=nil
 -- Consume at most two short-lived notification wrappers per existing tick.
 local queued=math.min(2,#g.audioQueue)
 for _=1,queued do
  local item=table.remove(g.audioQueue,1);if not item then break end
  if finite(item.at)and now>=item.at and now-item.at<=1 then
   local accepted=captureAudio(g,item.object)
   if not live(g)then return end
   if accepted then return end
   item.tries=item.tries+1
   if accepted==nil then
    if item.tries<3 then g.audioQueue[#g.audioQueue+1]=item else g.audioOverflow=true end
   end
  else g.audioOverflow=true end
 end
 -- One registry lookup covers assets loaded before this flight. A successful
 -- class notification replaces recurring negative global searches thereafter.
 if g.audioLookupDone and audioObserverReady and not g.audioOverflow then return end
 if now<(g.nextAudioLookup or 0)or type(StaticFindObject)~='function'then return end
 g.audioLookupDone=true
 local ok,a=pcall(M.resident,eventPath,now,function()return live(g)end)
 if not live(g)then return end
 if ok and captureAudio(g,a)then return end
 -- Unsupported notifications retain bounded recovery, without a permanent
 -- half-second negative lookup on an optional audio asset.
 g.audioLookupDelay=math.min(10,(g.audioLookupDelay or .5)*2)
 g.nextAudioLookup=now+g.audioLookupDelay
end
local function readStatus()
 local f=io.open(root..'sensory-status.txt','rb');if not f then return nil,'native status absent'end
 local text=f:read(512);local extra=f:read(1);f:close()
 if extra then return nil,'native status over limit'end
 local t={};for part in (text or ''):gmatch('%S+')do t[#t+1]=part end
 if #t~=15 or t[1]~='ZFPVS1'then return nil,'native status format'end
 for i=2,15 do t[i]=tonumber(t[i]);if not finite(t[i])then return nil,'native status number'end end
 for i=2,13 do if not uint(t[i])then return nil,'native status integer'end end
 if t[2]>1 or t[3]>1 or t[4]==0 or t[11]>255 or t[12]>4 or t[13]>15 or t[7]>t[6]then return nil,'native status range'end
 return {ready=t[2]==1,active=t[3]==1,pid=t[4],token=t[5],matched=t[6],suppressed=t[7],
  invalid=t[8],expired=t[9],threadRejected=t[10],code=t[11],count=t[12],mask=t[13]}
end
local function writeControl(text)
 local f,why=io.open(root..'sensory-control.txt','wb');if not f then return nil,why end
 local ok=f:write(text);local closed=f:close()
 if not ok or not closed then return nil,'native control write'end
 return true
end
local function nativeClient()
 local client={functions={}}
 function client:open()
  if self.pid then return true end
  if type(package.loadlib)~='function'then return nil,'package.loadlib unavailable'end
  for _,name in ipairs({'init','arm','tick','poll','disarm'})do
   local fn,why=package.loadlib(root..'ZoneFPVSensory.dll','zonefpv_sensory_'..name)
   if type(fn)~='function'then return nil,why or 'native export unavailable'end
   self.functions[name]=fn
  end
  os.remove(root..'sensory-status.txt') -- never accept a previous process report
  local ok,why=pcall(self.functions.init);if not ok then return nil,why end
  local r,err=readStatus();if not r or not r.ready then return nil,err or ('native profile code '..r.code)end
  self.pid=r.pid;return true
 end
 function client:command(name)
  if not self.token then return end
  local ok,why=writeControl(string.format('ZFPVS1 %d %d\n',self.token,self.pid));if not ok then return nil,why end
  ok,why=pcall(self.functions[name]);if not ok then return nil,why end
  return true
 end
 function client:poll()
  local ok,why=pcall(self.functions.poll);if not ok then return nil,why end
  local r,err=readStatus()
  if not r or r.pid~=self.pid or r.token~=self.token then return nil,err or 'native scope changed'end
  return r
 end
 function client:disarm()
  if not self.token then return end
  self:command('disarm');self.token=nil
 end
 function client:arm(g,p,entries)
  local ok,why=self:open();if not ok then return nil,why end
  self:disarm()
  tokenCounter=math.max(tokenCounter+1,math.floor(os.clock()*1000000),1);self.token=tokenCounter
  local pieces={string.format('ZFPVS1 %d %d %x %x %x %x %d',self.token,self.pid,
   g.context.world:GetAddress(),p.actorID.address,p.componentID.address,g.managerID.address,#entries)}
  for _,e in ipairs(entries)do pieces[#pieces+1]=string.format('%x %x',e.id.address,e.parentID.address)end
  ok,why=writeControl(table.concat(pieces,' ')..'\n');if not ok then self.token=nil;return nil,why end
  if not g.active or not g.session or g.session.sensoryGuard~=g then self:disarm();return nil,'sensory scope retired'end
  ok,why=pcall(self.functions.arm);if not ok then self:disarm();return nil,why end
  if not g.active or not g.session or g.session.sensoryGuard~=g then self:disarm();return nil,'sensory scope retired'end
  -- A fresh inactive rejection can legitimately have no accepted token.
  -- Keep its same-process reason before cleanup; it never authorizes a lease.
  local polled,pollError=pcall(self.functions.poll)
  local r,err=readStatus()
  if not polled then err=tostring(pollError);r=nil end
  if not r or r.pid~=self.pid or r.token~=self.token or not r.ready or not r.active or r.code~=0 then
   local reason
   if r and r.pid==self.pid then
    reason='native arm rejected: code='..r.code..' active='..tostring(r.active)..' acceptedToken='..r.token
   else reason=err or 'native arm status belongs to another process'end
   self:disarm()
   return nil,reason,true
  end
  return true
 end
 return client
end
local function providerCurrent(g,p)
 return p and matches(p.actorID,p.actor)and same(call(p.actor,'GetWorld'),g.context.world)
  and matches(p.componentID,p.component)and same(field(p.actor,'PostProcess'),p.component)
  and same(call(p.component,'GetOwner'),p.actor)
end
local function managerCurrent(g)
 return matches(g.managerID,g.manager)and matches(g.pcmID,field(g.manager,'PlayerCameraManager'))
end
local function unwrap(v)
 local kind=call(v,'type');if kind=='RemoteUnrealParam'or kind=='LocalUnrealParam'then return call(v,'get')end
 return v
end
local function array(p)
 local list=field(field(field(p.component,'Settings'),'WeightedBlendables'),'Array')
 local count=call(list,'GetArrayNum')
 if not uint(count,128)then return end
 return list,count,call(list,'GetArrayDataAddress')
end
local function discover(g,now)
 if now<(g.nextLookup or 0)then return end
 g.nextLookup=now+.5
 if not managerCurrent(g)then
  if g.binding then g.native:disarm()end
  g.manager=nil;g.managerID=nil;g.binding=nil
  if type(FindAllOf)=='function'then
   local ok,list=pcall(FindAllOf,'CameraManager')
   if ok and type(list)=='table'and #list<=8 then
    for _,m in ipairs(list)do if valid(m)and matches(g.pcmID,field(m,'PlayerCameraManager'))then g.manager=m;g.managerID=stamp(m);break end end
   end
  end
 end
 if not providerCurrent(g,g.provider)then
  if g.binding then g.native:disarm()end
  g.provider=nil;g.binding=nil
  if type(FindAllOf)=='function'then
   local ok,list=pcall(FindAllOf,'WeatherController')
   if ok and type(list)=='table'and #list<=16 then
    for _,a in ipairs(list)do
     if valid(a)and same(call(a,'GetWorld'),g.context.world)then
      local c=field(a,'PostProcess')
      if valid(c)and same(call(c,'GetOwner'),a)then
       local p={actor=a,actorID=stamp(a),component=c,componentID=stamp(c)}
       if p.actorID and p.componentID then g.provider=p;break end
      end
     end
    end
   end
  end
 end
 if not managerCurrent(g)or not providerCurrent(g,g.provider)then return end
 local p=g.provider;local list,count,data=array(p);if not list then return end
 -- Inspect only the bounded local stack. Missing SDR/HDR siblings must
 -- never schedule global registry searches. Recheck even unchanged slots
 -- because the engine can swap a MID parent without reallocating the array.
 local limit=g.session.experimentOptions and g.session.experimentOptions.radiationEffects and 2 or #targets
 local found,checked={},{}
 for i=1,count do
  local o=unwrap(field(unwrap(list[i]),'Object'))
  if valid(o)and same(call(o,'GetOuter'),g.manager)then
   local parent=field(o,'Parent')
   local full=call(parent,'GetFullName')
   local leaf=type(full)=='string'and full:match('([^.:/ ]+)$')
   for index=1,limit do
    local t=targets[index]
    if not found[index] and (same(g.assets[index],parent) or leaf==t.leaf or not leaf)then
     if not checked[index] and not matches(g.assetIDs[index],g.assets[index])then
      checked[index]=true
      local ok,a=pcall(M.resident,t.path,now,function()return live(g)end)
      if not live(g)then return end
      if ok then g.assets[index]=a;g.assetIDs[index]=stamp(a)end
     end
     if matches(g.assetIDs[index],parent)and same(g.assets[index],parent)then
      local id=stamp(o);if id then found[index]={object=o,id=id,parentID=g.assetIDs[index],slot=i,index=index}end
     end
    end
   end
  end
 end
 local entries={};for i=1,limit do if found[i]then entries[#entries+1]=found[i]end end
 g.entries=entries;g.arrayData=data;g.arrayCount=count
 local parts={g.managerID.address,p.componentID.address,tostring(data or 'unavailable'),count}
 for _,e in ipairs(g.entries or {})do parts[#parts+1]=e.id.address;parts[#parts+1]=e.parentID.address;parts[#parts+1]=e.slot end
 local binding=table.concat(parts,':')
 if #g.entries>0 and binding~=g.binding and not g.nativeFailed then
  if not current(g,g.session)then return end
  local ok,why,retryable=g.native:arm(g,p,g.entries)
  if ok then
   g.binding=binding;g.nextTick=now;g.nextPoll=now;g.reported=false
   print('[ZoneFPV] FPV sensory consumer armed: '..#g.entries..' exact local materials; render skips pending\n')
  else
   g.nativeFailed=not retryable;g.nextLookup=now+1
   if now>=(g.nextNativeErrorLog or 0)then
    g.nextNativeErrorLog=now+5
    print('[ZoneFPV] FPV sensory consumer unavailable: '..tostring(why)..'; retry='..tostring(retryable==true)..'; render exclusion not acknowledged\n')
   end
  end
 elseif g.binding and (#g.entries==0 or binding~=g.binding)then
  g.native:disarm();g.binding=nil
 end
end
function M.manager(s)
 local g=s and s.sensoryGuard
 if current(g,s)and managerCurrent(g)and live(g)then return g.manager end
end
function M.abandon(s)
 local g=s and s.sensoryGuard;if not g then return end
 g.active=false
 if liveSensory==g then liveSensory=nil end
 -- Disarm uses a token/file/atomic channel only, never old UObject wrappers.
 if g.native then pcall(g.native.disarm,g.native)end
 g.session=nil;g.context=nil;g.pcmID=nil;g.manager=nil;g.managerID=nil;g.provider=nil;g.entries=nil;g.assets={};g.assetIDs={};g.audioEvent=nil;g.audioOuter=nil;g.audioQueue={}
 s.sensoryGuard=nil
end
function M.update(s,now)
 if not s then return end
 local sampled=finite(now)and now>=((s.sensoryGuard and s.sensoryGuard.nextCostSample)or 0)
 local costs=sampled and{}or nil;local began=sampled and os.clock()or 0;local checkpoint=began
 local function mark(label)
  if not costs then return end
  local t=os.clock();costs[#costs+1]=label..'='..string.format('%.3f',(t-checkpoint)*1000);checkpoint=t
 end
 local g=s.sensoryGuard
 if g and not current(g,s)then M.abandon(s);g=nil end
 mark('current')
 if not g then
  local reference=context.capture(s.pc);local pcm=field(s.pc,'PlayerCameraManager');local pcmID=stamp(pcm)
  if not reference or not pcmID or not same(reference.pawn,s.pawn)or not same(reference.world,s.world)then return end
  g={active=true,context=reference,pcmID=pcmID,assets={},assetIDs={},session=s,native=nativeClient(),audioQueue={}};s.sensoryGuard=g
 end
 g.now=now;liveSensory=g
 if sampled then g.nextCostSample=now+5 end
 prepareAudioObserver()
 discoverAudio(g,now)
 if not live(g)then return end
 discover(g,now)
 mark('lookup')
 if not g.active or s.sensoryGuard~=g then return end
 if g.binding and now>=(g.nextTick or 0)then
  g.nextTick=now+.2
  local ok,why=g.native:command('tick')
  if not ok then g.native:disarm();g.binding=nil;g.nextLookup=now+1;print('[ZoneFPV] FPV sensory lease refresh failed: '..tostring(why)..'; retry pending\n')end
 end
 mark('tick')
 if g.binding and now>=(g.nextPoll or 0)then
  g.nextPoll=now+.5
  local report,why=g.native:poll()
  if not report or not report.active or report.code~=0 then
   g.native:disarm();g.binding=nil
   if not g.failureReported then g.failureReported=true;print('[ZoneFPV] FPV sensory consumer lease lost: '..tostring(why or report.code)..'; requalification pending\n')end
  elseif report.suppressed>0 and not g.reported then
   g.reported=true
   print('[ZoneFPV] FPV sensory render consumer skips verified: '..report.suppressed..'; no WB/material/MPC writes\n')
  end
 end
 mark('poll')
 if now>=(g.nextAudio or 0)and live(g)and audioCurrent(g)and current(g,s)then
  g.nextAudio=now+.05
  pcall(function()g.audioEvent:ExecuteAction(0,nil,0,0,4)end)
 end
 mark('audio')
 if costs and(os.clock()-began)*1000>=20 then print('[ZoneFPV] Sensory sampled cost_ms: '..table.concat(costs,', ')..'\n')end
end
function M.restore(s)M.abandon(s)end
return M

end)()
-- END FPV SENSORY GUARD
M.nativeBridge=here and dofile(here..'native_bridge.lua')
local materialObserverRegistered=false
local liveMaterials
-- This UE4SS build defers native UnregisterHook disposal until the hooked
-- function runs again. Rare feedback events otherwise retain callback pairs
-- per flight. Register once; callbacks retain no session and route only to
-- the currently armed guard. Epoch/ordinary teardown disarms that pointer.
local observerHooks,observerAttempts,liveVisualGuard={},{},nil
local materialLimit=32 -- same bounded scalar-entry limit as the native bridge
local function materialKey(id,index)return tostring(id)..':'..tostring(index)end
local function valid(o)
    local ok,value=pcall(function()return o and o:IsValid()end)
    return ok and value
end
local function field(o,key)
    local ok,value=pcall(function()return o[key]end)
    if ok then return value end
end
local function same(a,b)
    if a==b then return true end
    local ok,value=pcall(function()return a and b and a:GetAddress()==b:GetAddress()end)
    return ok and value
end
local function attempt(g,key,fn)
    if g.unsupported[key] then return end
    local ok,err=pcall(fn)
    if not ok then
        g.unsupported[key]=true
        print('[ZoneFPV] Visual guard unavailable: '..key..' / '..tostring(err)..'\n')
    end
    return ok
end
local function cvar(g,s,system,name,wanted)
    attempt(g,name,function()
        local original=g.cvars[name]
        if wanted==nil then
            if original~=nil then
                system:ExecuteConsoleCommand(s.pc,name..' '..tostring(original),s.pc)
                g.cvars[name]=nil
            end
            return
        end
        local current=system:GetConsoleVariableIntValue(name)
        assert(type(current)=='number' and current==current and math.abs(current)<math.huge,
            'console variable restoration value unavailable')
        if original==nil then g.cvars[name]=current end
        if current~=wanted then system:ExecuteConsoleCommand(s.pc,name..' '..wanted,s.pc) end
    end)
end
local function finite(v)return type(v)=='number' and v==v and math.abs(v)<math.huge end
local function residentAsset(g,path,now,newParent)
 return sensoryGuard.resident(path,now or os.clock(),function()return g.active~=false end,newParent)
end
-- Groom interpolation runs in the base pass. Its custom-depth pass must run
-- afterwards or a moving beard/fur mask can describe the previous frame.
-- This is a temporary, read-back-verified setting, not a persistent config edit.
local thermalOrderName='r.CustomDepth.Order'
local pendingThermalOrder -- scalar only; no departed world/controller reference
local function newGuard(s)
    return {effects=s.experimentOptions and s.experimentOptions.radiationEffects==true or false,world=s.world,pc=s.pc,modifiers={},materials={},materialCount=0,
        cvars={},unsupported={},nextVariables=0}
end
local function thermalOrderContext(s,g,system)
    return s and g and valid(s.world) and valid(s.pc) and valid(system)
        and same(g.world,s.world) and same(g.pc,s.pc)
end
function M.restoreThermalOrder(s)
    local g=s and s.visualGuard
    if not g then return true end
    if not g.cvars or g.cvars[thermalOrderName]==nil then
        g.thermalOrderReady=nil
        if g.unsupported then g.unsupported[thermalOrderName]=nil end
        return true
    end
    local system=g.system
    if not thermalOrderContext(s,g,system)then return nil,'thermal render-order context unavailable'end
    local ok,why=pcall(function()
        local current=system:GetConsoleVariableIntValue(thermalOrderName)
        assert(thermalOrderContext(s,g,system),'thermal render-order context changed')
        assert(current==0 or current==1 or current==2,'thermal render-order read unavailable')
        -- A later user/mod write supersedes our lease. Never overwrite it.
        if current==1 then
            system:ExecuteConsoleCommand(s.pc,thermalOrderName..' '..g.cvars[thermalOrderName],s.pc)
            assert(thermalOrderContext(s,g,system),'thermal render-order context changed')
            local restored=system:GetConsoleVariableIntValue(thermalOrderName)
            assert(thermalOrderContext(s,g,system),'thermal render-order context changed')
            assert(restored==g.cvars[thermalOrderName],
                'thermal render-order restoration not acknowledged')
        end
        g.cvars[thermalOrderName]=nil;g.thermalOrderReady=nil;g.unsupported[thermalOrderName]=nil
    end)
    if not ok then return nil,tostring(why)end
    return true
end
local function recoverThermalOrder(s,system)
    if pendingThermalOrder==nil then return true end
    local fresh={world=s and s.world,pc=s and s.pc}
    fresh.visualGuard=newGuard(fresh)
    fresh.visualGuard.system=system;fresh.visualGuard.cvars[thermalOrderName]=pendingThermalOrder
    local ok,why=M.restoreThermalOrder(fresh)
    if ok then pendingThermalOrder=nil end
    return ok,why
end
function M.updateThermalOrder(s,system,enabled)
    local recovered,why=recoverThermalOrder(s,system)
    if not recovered then return nil,why end
    if not enabled then return M.restoreThermalOrder(s)end
    if not s or not valid(s.world) or not valid(s.pc) or not valid(system)then
        return nil,'thermal render-order context unavailable'
    end
    local g=s.visualGuard
    if g and(not same(g.world,s.world)or not same(g.pc,s.pc))then
        return nil,'thermal render-order owner changed'
    end
    if not g then g=newGuard(s);s.visualGuard=g end
    g.system=system
    if g.thermalOrderReady then return true,g.thermalOrderDetail end
    if g.unsupported[thermalOrderName]then return nil,g.unsupported[thermalOrderName]end
    local ok,why=pcall(function()
        local current=system:GetConsoleVariableIntValue(thermalOrderName)
        assert(thermalOrderContext(s,g,system),'thermal render-order context changed')
        assert(current==0 or current==1 or current==2,'thermal render-order read unavailable')
        if current~=1 then
            -- Journal before the command: it may take effect and then throw.
            if g.cvars[thermalOrderName]==nil then g.cvars[thermalOrderName]=current end
            system:ExecuteConsoleCommand(s.pc,thermalOrderName..' 1',s.pc)
            assert(thermalOrderContext(s,g,system),'thermal render-order context changed')
            local actual=system:GetConsoleVariableIntValue(thermalOrderName)
            assert(thermalOrderContext(s,g,system),'thermal render-order context changed')
            assert(actual==1,
                'thermal render-order change not acknowledged')
        end
        g.thermalOrderReady=true;g.thermalOrderDetail='original='..tostring(g.cvars[thermalOrderName]or current)..' applied=1'
    end)
    if not ok then g.unsupported[thermalOrderName]=tostring(why);return nil,tostring(why)end
    return true,g.thermalOrderDetail
end
-- The cooked Radiation and Concussion masters import MPC_PostProcess. In
-- particular ConcussionIntensity is driven by ConcussionBlurEffectProcessor
-- and SuppressionWeakBlurEffectProcessor; it is not an MI_PP_Concussion scalar.
-- Holding only a same-named MID override cannot suppress that rendered blur.
local feedbackCollectionPath='/Game/_Stalker_2/Materials/MPC/MPC_PostProcess.MPC_PostProcess'
local collectionKeys={'RadiationNoiseIntensity','RadiationSepiaIntensity','RadiationRandom',
    'RadiationRandomPulsation','VignetteIntensity','ConcussionIntensity','SuppressionIntensity'}
local concussionCollectionKeys={'ConcussionIntensity','SuppressionIntensity'}
-- Proven scalar entries in the installed MPC_PostProcess asset, also named by
-- the five Explosion* PostProcessParam/Processor prototypes. The blast masters
-- import this collection. They are independent from concussion/suppression and
-- do not have to appear in CameraComponent.WeightedBlendables at all.
local blastCollectionKeys={'ExplosionWaterIntensity','ExplosionDirtIntensity','ExplosionRockIntensity',
    'ExplosionWoodIntensity','ExplosionSandIntensity'}
local function stopNativeConcussion(g)
    if g.nativeConcussion then pcall(g.nativeConcussion.concussionDisarm,g.nativeConcussion)end
    g.nativeConcussion=nil;g.nativeConcussionLease=nil;g.nativeConcussionNow=nil;g.nativeConcussionBlast=nil
end
local function holdNativeConcussion(g,lease,now)
    if not M.nativeBridge or g.nativeConcussionFailed then return end
    if g.nativeConcussionLease and g.nativeConcussionLease~=lease then stopNativeConcussion(g)end
    if not g.nativeConcussion then g.nativeConcussion=M.nativeBridge.new(here..'../')end
    local ok,result,err
    local wantBlast=lease.blastCaptured and not lease.blastUnavailable
    if not g.nativeConcussionLease or (wantBlast and not g.nativeConcussionBlast and not g.nativeBlastUnavailable)then
        ok,result,err=pcall(function()
            local name,secondary;local blasts={}
            for _,entry in ipairs(lease.entries)do
                if entry.label=='ConcussionIntensity'then name=entry.name end
                if entry.label=='SuppressionIntensity'then secondary=entry.name end
                if entry.blast then blasts[#blasts+1]=entry.name:GetComparisonIndex()end
            end
            assert(name and secondary,'concussion/suppression collection names unavailable')
            -- This literal has no numbered suffix. No unverified FName Lua
            -- accessor is required to pass its number=0 native representation.
            local useBlast=wantBlast and #blasts==5 and not g.nativeBlastUnavailable
            local armed,why=g.nativeConcussion:concussionArm(lease.context,lease.asset,name:GetComparisonIndex(),0,
                secondary:GetComparisonIndex(),0,useBlast and blasts or nil)
            if not armed and why=='native blast scope unsupported'then
                g.nativeBlastUnavailable=true
                print('[ZoneFPV] Native blast scope unavailable in this DLL; dual gate and five exact Lua MPC corrections retained\n')
                armed,why=g.nativeConcussion:concussionArm(lease.context,lease.asset,name:GetComparisonIndex(),0,secondary:GetComparisonIndex(),0)
                useBlast=false
            end
            if armed then g.nativeConcussionBlast=useBlast end
            return armed,why
        end)
        if ok and result then
            g.nativeConcussionLease=lease
            print('[ZoneFPV] Native concussion collection gate armed for FPV world; explosionScope='..tostring(g.nativeConcussionBlast==true)..'\n')
        end
    else
        ok,result,err=pcall(g.nativeConcussion.concussionTick,g.nativeConcussion,math.max(0,now-(g.nativeConcussionNow or now)))
        if ok and type(result)=='number'then
            g.nativeConcussionIntercepted=(g.nativeConcussionIntercepted or 0)+result
            if result>0 and not g.nativeConcussionReported then
                g.nativeConcussionReported=true
                print('[ZoneFPV] Native concussion late writes intercepted: '..result..'\n')
            end
        end
    end
    g.nativeConcussionNow=now
    -- arm returns true,status and a polled tick returns delta,status.
    -- That status table is successful data, not an error. Between polls tick
    -- returns nil,nil; only a nil result with an error indicates failure.
    if not ok or result==false or (result==nil and err~=nil) then
        g.nativeConcussionFailed=true;stopNativeConcussion(g)
        print('[ZoneFPV] Native concussion gate unavailable: '..tostring(ok and err or result)..'; Lua correction retained\n')
    end
end
local function holdCollection(g,s,now,concussionOnly)
    if FName==nil or type(StaticFindObject)~='function' then return end
    attempt(g,'player feedback collection',function()
        local lease=g.feedbackCollection
        if lease and (not valid(lease.asset) or not valid(lease.library))then
            stopNativeConcussion(g)
            g.feedbackCollection=nil;lease=nil
        end
        if not lease then
            if now<(g.nextCollectionLookup or 0)then return end
            g.nextCollectionLookup=now+1
            local asset=residentAsset(g,feedbackCollectionPath,now)
            if not valid(asset)then return end
            local library=residentAsset(g,'/Script/Engine.Default__KismetMaterialLibrary',now)
            if not valid(library)then return end
            -- The UWorld is the context, so restoration cannot accidentally
            -- target a new world through a controller reused during loading.
            assert(valid(s.world),'feedback collection world unavailable')
            lease={asset=asset,library=library,context=s.world,entries={}}
            g.feedbackCollection=lease
            -- Snapshot all values before writing any, so a failed getter never
            -- leaves a partially captured collection lease.
            for _,key in ipairs((concussionOnly or g.effects) and concussionCollectionKeys or collectionKeys)do
                local name=FName(key)
                local value=library:GetScalarParameterValue(lease.context,asset,name)
                assert(finite(value),'collection restoration value unavailable: '..key)
                lease.entries[#lease.entries+1]={name=name,label=key,value=value}
            end
            local values={}
            for _,entry in ipairs(lease.entries)do values[#values+1]=entry.label..'='..entry.value end
            print('[ZoneFPV] Player collection snapshot: '..table.concat(values,', ')..'\n')
        end
        if not lease.blastCaptured then
            -- Upgrade a transferred flight lease without restoring or replaying
            -- its old concussion amplitudes. Snapshot all five before appending;
            -- failure must leave the existing two-key recovery available.
            local additions={}
            local captured,why=pcall(function()
                for _,key in ipairs(blastCollectionKeys)do
                    local name=FName(key)
                    local value=lease.library:GetScalarParameterValue(lease.context,lease.asset,name)
                    assert(finite(value),'blast collection unavailable: '..key)
                    additions[#additions+1]={name=name,label=key,value=value,blast=true}
                end
            end)
            lease.blastCaptured=true
            if captured then
                for _,entry in ipairs(additions)do lease.entries[#lease.entries+1]=entry end
                print('[ZoneFPV] Visual feedback: five verified explosion MPC inputs acquired\n')
            else
                lease.blastUnavailable=true
                print('[ZoneFPV] Recovery explosion collection unavailable: '..tostring(why)..'; concussion recovery retained\n')
            end
        end
        holdNativeConcussion(g,lease,now)
        for _,entry in ipairs(lease.entries)do
            local value=lease.library:GetScalarParameterValue(lease.context,lease.asset,entry.name)
            assert(finite(value),'collection read unavailable: '..entry.label)
            if value~=0 then
                lease.library:SetScalarParameterValue(lease.context,lease.asset,entry.name,0)
                assert(lease.library:GetScalarParameterValue(lease.context,lease.asset,entry.name)==0,
                    'collection zero readback failed: '..entry.label)
                if entry.label=='ConcussionIntensity'then
                    g.concussionCorrections=(g.concussionCorrections or 0)+1
                elseif entry.label=='SuppressionIntensity'then
                    g.suppressionCorrections=(g.suppressionCorrections or 0)+1
                elseif entry.blast then
                    g.blastCorrections=(g.blastCorrections or 0)+1
                end
                if not entry.reported then
                    entry.reported=true
                    print('[ZoneFPV] Player collection verified zero: '..entry.label..'; baseline='..entry.value..'\n')
                end
            end
        end
    end)
end
local function restoreCollection(g)
    local lease=g.feedbackCollection;g.feedbackCollection=nil
    if not lease or not valid(lease.context) or not valid(lease.asset) or not valid(lease.library)then return end
    for _,entry in ipairs(lease.entries)do pcall(function()
        lease.library:SetScalarParameterValue(lease.context,lease.asset,entry.name,entry.value)
    end)end
end
local function holdLens(g,s)
    local camera=field(s.camera,'CameraComponent')
    if not valid(camera)then return end
    attempt(g,'FPV vignette',function()
        local settings=camera.PostProcessSettings
        local value,override,weight=settings.VignetteIntensity,settings.bOverride_VignetteIntensity,camera.PostProcessBlendWeight
        if not finite(value)or type(override)~='boolean'or not finite(weight)then return end
        if not g.fpLens then g.fpLens={camera=camera,value=value,override=override,weight=weight}end
        settings.VignetteIntensity=0;settings.bOverride_VignetteIntensity=true
        -- The analog module disables its entire stack by setting weight to 0.
        -- Forcing it back to 1 resurrects the previous grain/fringe overrides
        -- even when the user selected Analog off. Override only the lens value.
        assert(settings.VignetteIntensity==0 and settings.bOverride_VignetteIntensity==true,'FPV vignette readback mismatch')
    end)
end
local function restoreLens(g)
    local lens=g.fpLens;if not lens or not valid(lens.camera)then return end
    pcall(function()
        local settings=lens.camera.PostProcessSettings
        settings.VignetteIntensity=lens.value;settings.bOverride_VignetteIntensity=lens.override
        lens.camera.PostProcessBlendWeight=lens.weight
    end)
    g.fpLens=nil
end
local function materialTarget(g,mid,index)
    local target=g.materialTargets and g.materialTargets[index]
    if not target or not valid(mid) then return end
    -- The only inspected field is the documented reflected Parent TObjectPtr.
    -- Resolve fixed assets from the decoded game configs, compare addresses;
    -- never stringify a native object or walk material/post-process arrays.
    local parent=field(mid,'Parent')
    if not valid(parent) then return end
    if target.assets then
        local available=false
        for _,asset in ipairs(target.assets)do if valid(asset)then available=true;break end end
        if not available then target.assets=nil;target.retryAt=0 end
    end
    if not target.assets then
        local now=os.clock()
        target.checkedParents=target.checkedParents or {}
        local parentID=parent:GetAddress()
        local fresh=not target.checkedParents[parentID]
        target.checkedParents[parentID]=true
        -- Unrelated, newly constructed MIDs must not trigger a global asset
        -- lookup. Match the fixed parent's FName first, without ToString.
        local getName=field(parent,'GetFName')
        if getName and target.parentNames then
            local ok,name=pcall(function()return parent:GetFName():GetComparisonIndex()end)
            if not ok or not target.parentNames[name] then return end
        end
        -- A newly loaded parent can be the effect that was absent at entry;
        -- retry immediately instead of dropping its only creation notification.
        if not fresh and target.retryAt and now<target.retryAt then return end
        target.retryAt=now+0.5
        local assets={}
        for _,path in ipairs(target.paths)do
            -- A newly observed matching parent is positive construction
            -- evidence. It can bypass an old miss immediately; a stable
            -- already-known parent still benefits from the process cache.
            local asset=residentAsset(g,path,now,fresh and parent or nil)
            if valid(asset) then assets[#assets+1]=asset end
        end
        if #assets>0 then target.assets=assets end
    end
    for _,asset in ipairs(target.assets or {})do
        if valid(asset) and same(parent,asset) then return target end
    end
end
local function unwrap(value)
    local kind=field(value,'type')
    if kind then
        local ok,label=pcall(function()return value:type()end)
        if ok and (label=='RemoteUnrealParam' or label=='LocalUnrealParam')then return value:get()end
    end
    return value
end
local function blendableArray(owner)
    local settings=field(owner,'PostProcessSettings')
    local blendables=field(settings,'WeightedBlendables')
    local list=field(blendables,'Array')
    if not list then return end
    local count=list:GetArrayNum()
    if not finite(count)or count<0 or count%1~=0 or count>2112 then return end
    -- Vision may append up to 2048 weight-zero retention slots; these never
    -- render and are not part of the original camera postprocess stack.
    return list,math.min(count,64)
end
local function feedbackMaterial(g,object,index)
    local target=index and g.materialTargets and g.materialTargets[index]
    if not target then return false end
    g.feedbackAssetsChecked=g.feedbackAssetsChecked or {}
    if not target.assets and not g.feedbackAssetsChecked[index] then
        g.feedbackAssetsChecked[index]=true
        target.assets={}
        for _,path in ipairs(target.paths)do
            local asset=residentAsset(g,path)
            if valid(asset)then target.assets[#target.assets+1]=asset end
        end
    end
    for _=1,4 do
        if not valid(object)then return false end
        if materialTarget(g,object,index)then return true end
        for _,asset in ipairs(target.assets or {})do if same(object,asset)then return true end end
        object=field(object,'Parent')
    end
    return false
end
local function feedbackLabel(g,object)
    if feedbackMaterial(g,object,g.concussionIndex)then return 'Concussion',g.concussionIndex end
    if feedbackMaterial(g,object,g.suppressionIndex)then return 'Suppression',g.suppressionIndex end
    if feedbackMaterial(g,object,g.radiationIndex)then return 'Radiation',g.radiationIndex end
    for index,label in pairs(g.blastIndices or {})do
        if feedbackMaterial(g,object,index)then return label,index end
    end
end
local function captureOwnedMaterial(g,object,index)
    local target=index and materialTarget(g,object,index)
    if not target or target.feedbackOnly or g.collectionOnlyMaterials or not field(object,'K2_GetScalarParameterValue')then return end
    local id=object:GetAddress();local key=materialKey(id,index)
    if g.materials[key] or g.materialCount>=materialLimit then return end
    attempt(g,'owned material discovery '..key,function()
        local value=object:K2_GetScalarParameterValue(target.name)
        assert(finite(value),'owned material scalar unavailable')
        g.materials[key]={object=object,id=id,name=target.name,index=index,value=value,label=target.label}
        g.materialCount=g.materialCount+1;g.materialDiscoveries=(g.materialDiscoveries or 0)+1
    end)
end
local function nativePlayerCamera(g,s)
    -- UCameraManager (Stalker2/CameraManager.h) owns the game's actual camera
    -- component. It is not required to be exposed on the player Pawn; native
    -- player feedback can be attached to this stack instead of the FPV actor.
    -- Resolve once per flight, then revalidate its local-player link every use.
    if not g.playerCameraManagerLookup and valid(s.pawn) and type(FindAllOf)=='function' then
        g.playerCameraManagerLookup=true
        attempt(g,'native player camera discovery',function()
            -- The sensory pass already proved this session's local manager;
            -- sharing that fresh result avoids a second same-frame inventory.
            local shared=sensoryGuard.manager(s)
            if shared and not valid(field(shared,'CameraComponent'))then shared=nil end
            local list=shared and{shared}or FindAllOf('CameraManager')
            if type(list)~='table'then return end
            for i=1,math.min(#list,8)do
                local manager=list[i]
                if valid(manager) and same(field(manager,'PlayerCameraManager'),g.camera) then
                    local component=field(manager,'CameraComponent')
                    if valid(component)then
                        g.playerCameraManager=manager
                        print('[ZoneFPV] Player feedback: native CameraManager component matched local camera owner\n')
                        break
                    end
                end
            end
        end)
    end
    local manager=g.playerCameraManager
    if valid(manager) and same(field(manager,'PlayerCameraManager'),g.camera)then
        local component=field(manager,'CameraComponent')
        if valid(component)then return component end
    end
end
local function holdRadiationBlendables(g,s)
    if not g.radiationIndex and not g.concussionIndex and not g.suppressionIndex and not next(g.blastIndices or {})then return end
    g.radiationBlendables=g.radiationBlendables or {}
    -- Only owned camera components, never world volume scans or
    -- clearing a whole blendable array (which would remove anomaly/weather FX).
    local components={fpv=field(s.camera,'CameraComponent'),player=field(s.pawn,'CameraComponent'),
        native=nativePlayerCamera(g,s)}
    local ownedMaterials={}
    for _,owner in pairs(components)do
        if valid(owner)then attempt(g,'player feedback blendables '..tostring(owner:GetAddress()),function()
            local list,count=blendableArray(owner)
            if not list then return end
            -- An empty FPV camera stack says nothing about the game's own
            -- character feedback sources. Replace legacy discovery only when
            -- the actual player/native manager exposes its authoritative list.
            if same(owner,components.player)or same(owner,components.native)then g.ownedFeedbackStack=true end
            local leases=g.radiationBlendables[owner:GetAddress()]
            if not leases then leases={owner=owner,entries={}};g.radiationBlendables[owner:GetAddress()]=leases end
            for i=1,count do
                local row=unwrap(list[i]);local object=unwrap(field(row,'Object'));local weight=field(row,'Weight')
                if valid(object)then
                    ownedMaterials[object:GetAddress()]=object
                    -- Include the exact blink/vignette scalar variants already
                    -- supported by FPV, but only in this current local stack.
                    -- No FindAllOf(MaterialInstanceDynamic) is needed when the
                    -- native CameraManager exposes the actual owned passes.
                    for index in pairs(g.materialTargets or {})do captureOwnedMaterial(g,object,index)end
                end
                local label,index
                if finite(weight)then label,index=feedbackLabel(g,object)end
                -- Identify owned passes even when already weight-zero. Actual
                -- concussion/suppression/blast amplitudes use the MPC, not unused
                -- same-named MID overrides. Never scan global MIDs in recovery.
                if label then
                    captureOwnedMaterial(g,object,index)
                end
                if label and weight~=0 then
                    local entry=leases.entries[i]
                    if not entry or not same(entry.object,object)then
                        leases.entries[i]={object=object,weight=weight,blast=g.blastIndices and g.blastIndices[index]~=nil}
                        if g.blastIndices and g.blastIndices[index]then g.blastPasses=(g.blastPasses or 0)+1 end
                        print('[ZoneFPV] '..label..' camera blendable bypass: slot='..i..'; weight='..weight..'\n')
                    end
                    row.Weight=0
                    assert(row.Weight==0,'player feedback blendable zero readback failed')
                end
            end
        end)end
    end
    if g.ownedFeedbackStack then g.ownedMaterialIDs=ownedMaterials end
end
local function restoreRadiationBlendables(g,retireOldBlast)
    for _,leases in pairs(g.radiationBlendables or {})do pcall(function()
        if not valid(leases.owner)then return end
        local list,count=blendableArray(leases.owner);if not list then return end
        for i,entry in pairs(leases.entries)do
            if i<=count then
                local row=unwrap(list[i])
                -- Never restore into a replacement/foreign row. If a camera
                -- rebuilds its stack, the rebuilt stack remains its own state.
                if same(unwrap(field(row,'Object')),entry.object)and row.Weight==0 then
                    -- The old explosion pass can retain its ordinary lerp-out
                    -- after source removal. At the fixed recovery deadline do
                    -- not replay its captured positive event weight. Release
                    -- ownership immediately so a genuine later game write or
                    -- newly added pass can render normally.
                    if not(retireOldBlast and entry.blast)then row.Weight=entry.weight end
                end
            end
        end
    end)end
    g.radiationBlendables=nil
end
local function observeMaterial(g,context,parameter,value)
    if g.internalMaterialWrite then return end
    local name=parameter:get()
    local index=name:GetComparisonIndex() -- numeric comparison, no ToString
    if not (g.materialTargets and g.materialTargets[index]) then return end
    local mid=context:get()
    if not valid(mid)then return end
    if g.ownedFeedbackStack and not same(g.ownedMaterialIDs and g.ownedMaterialIDs[mid:GetAddress()],mid)then return end
    local target=materialTarget(g,mid,index)
    if not target or target.feedbackOnly then return end
    local id=mid:GetAddress()
    local key=materialKey(id,index)
    local entry=g.materials[key]
    if not entry then
        if g.materialCount>=materialLimit then return end
        local original=mid:K2_GetScalarParameterValue(target.name)
        assert(finite(original),'player material scalar restoration value unavailable')
        entry={object=mid,id=id,name=target.name,index=index,value=original}
        g.materials[key]=entry;g.materialCount=g.materialCount+1
        print('[ZoneFPV] Visual guard: observed '..target.label..'; scalar held at zero; entries='..tostring(g.materialCount)..'\n')
    end
    value:set(0)
    g.materialEvents=(g.materialEvents or 0)+1
end
local function discoverMaterials(g)
    liveMaterials=g
    if not g.materialTargets then return end
    if g.ownedFeedbackStack then
        -- In the common native path the current camera stacks are authoritative.
        -- A full GUObject scan on every FPV entry produces a streaming hitch;
        -- notifications from unrelated MIDs cannot add authority to this stack.
        g.materialQueue=nil
        return
    end
    if not materialObserverRegistered and type(NotifyOnNewObject)=='function' then
        materialObserverRegistered=pcall(NotifyOnNewObject,'/Script/Engine.MaterialInstanceDynamic',function(mid)
            local live=liveMaterials
            if live and live.active and live.materialQueue and #live.materialQueue<8192 then
                -- Construction can precede initialized properties. Defer all
                -- engine reads to the existing game-thread update.
                live.materialQueue[#live.materialQueue+1]={object=mid,tries=0}
            end
        end)
    end
    if not g.materialQueue then
        g.materialQueue={}
        if type(FindAllOf)=='function' then
            local ok,list=pcall(FindAllOf,'MaterialInstanceDynamic')
            if ok and type(list)=='table' then
                for i=1,math.min(#list,8192)do g.materialQueue[#g.materialQueue+1]={object=list[i],tries=0}end
            end
        end
    end
    local deferred={}
    for _=1,16 do
        local queued=table.remove(g.materialQueue)
        if not queued then break end
        local mid=queued.object
        if valid(mid) and g.materialCount<materialLimit then
            if not valid(field(mid,'Parent')) then
                -- A construction notification can precede Parent initialization
                -- by more than one update. Retry at most eight frames; never
                -- examine the same queued object twice in a single update.
                queued.tries=queued.tries+1
                if queued.tries<8 then deferred[#deferred+1]=queued end
            else for index in pairs(g.materialTargets)do
                local target=materialTarget(g,mid,index)
                local key=materialKey(mid:GetAddress(),index)
                if target and not target.feedbackOnly and not g.materials[key] and g.materialCount<materialLimit then
                    attempt(g,'material discovery '..tostring(mid:GetAddress()),function()
                        local value=mid:K2_GetScalarParameterValue(target.name)
                        assert(finite(value),'material snapshot unavailable')
                        local id=mid:GetAddress()
                        g.materials[key]={object=mid,id=id,name=target.name,index=index,value=value,label=target.label}
                        g.materialCount=g.materialCount+1
                        g.materialDiscoveries=(g.materialDiscoveries or 0)+1
                    end)
                end
            end end
        end
    end
    for _,queued in ipairs(deferred)do g.materialQueue[#g.materialQueue+1]=queued end
end
local function updateMaterials(g)
    for id,entry in pairs(g.materials)do
        if not valid(entry.object) or not materialTarget(g,entry.object,entry.index) or
            (g.ownedFeedbackStack and not same(g.ownedMaterialIDs and g.ownedMaterialIDs[entry.id],entry.object))then
            g.materials[id]=nil;g.materialCount=g.materialCount-1
        else
            attempt(g,'player material '..tostring(id),function()
                local value=entry.object:K2_GetScalarParameterValue(entry.name)
                assert(finite(value),'player material scalar unavailable')
                if value~=0 then
                    g.internalMaterialWrite=true
                    local ok,err=pcall(function()entry.object:SetScalarParameterValue(entry.name,0)end)
                    g.internalMaterialWrite=false
                    assert(ok,err)
                    assert(entry.object:K2_GetScalarParameterValue(entry.name)==0,'player material zero readback failed')
                    entry.corrections=(entry.corrections or 0)+1
                    if not entry.zeroReported then
                        entry.zeroReported=true
                        print('[ZoneFPV] Player material verified zero: '..tostring(entry.label or entry.index)..'; baseline='..tostring(entry.value)..'\n')
                    end
                end
            end)
        end
    end
end
local function restoreMaterials(g)
    for id,entry in pairs(g.materials)do
        pcall(function()
            if valid(entry.object) and materialTarget(g,entry.object,entry.index) then
                entry.object:SetScalarParameterValue(entry.name,entry.value)
            end
        end)
        g.materials[id]=nil
    end
    g.materialCount=0
end
local function restoreModifier(g,entry)
    g.restoring=true
    pcall(function()
        if valid(entry.object) and entry.object:GetAddress()==entry.id then
            if entry.disabled then entry.object:DisableModifier(true)
            else entry.object:EnableModifier() end
            if entry.alpha~=nil then entry.object.Alpha=entry.alpha end
        end
    end)
    g.restoring=false
end
local function restoreCamera(g)
    -- Clear dispatch identity before enabling the old manager's modifiers.
    local camera=g.camera;g.cameraAddress=nil
    for id,entry in pairs(g.modifiers)do restoreModifier(g,entry);g.modifiers[id]=nil end
    pcall(function()
        if valid(camera) and g.colorEnabled~=nil then camera.bEnableColorScaling=g.colorEnabled end
    end)
    g.colorEnabled=nil;g.camera=nil
end
local function remember(g,modifier)
    if not valid(modifier) then return end
    local id=modifier:GetAddress()
    local entry=g.modifiers[id]
    if not entry or not same(entry.object,modifier) then
        local disabled=modifier:IsDisabled()
        assert(type(disabled)=='boolean','camera modifier state unavailable')
        local alpha=field(modifier,'Alpha')
        if type(alpha)~='number' or alpha~=alpha or math.abs(alpha)==math.huge then alpha=nil end
        entry={object=modifier,id=id,disabled=disabled,alpha=alpha};g.modifiers[id]=entry
    end
    return entry
end
local function ownedCamera(g,context)
    if not g.active or g.restoring or not g.cameraAddress then return false end
    local owner=context:get()
    return valid(owner) and owner:GetAddress()==g.cameraAddress
end
local function ownedModifier(g,context)
    if not g.active or g.restoring or not g.cameraAddress then return end
    local modifier=context:get()
    if not valid(modifier) then return end
    local camera=field(modifier,'CameraOwner') -- reflected TObjectPtr in UE 5.5
    if valid(camera) and camera:GetAddress()==g.cameraAddress then return modifier end
end
local observerSpecs={
    {key='fade hook',path='/Script/Engine.PlayerCameraManager:StartCameraFade',pre=function(g,context,from,to,duration,color,audio,hold)
        if not ownedCamera(g,context)then return end
        from:set(0);to:set(0);duration:set(0);audio:set(false);hold:set(false)
        g.fadeEvents=(g.fadeEvents or 0)+1
    end},
    {key='manual fade hook',path='/Script/Engine.PlayerCameraManager:SetManualCameraFade',pre=function(g,context,amount,color,audio)
        if not ownedCamera(g,context)then return end
        amount:set(0);audio:set(false);g.fadeEvents=(g.fadeEvents or 0)+1
    end},
    {key='shake hook',path='/Script/Engine.PlayerCameraManager:StartCameraShake',pre=function(g,context,shakeClass,scale,playSpace,rotation)
        if not ownedCamera(g,context)then return end
        scale:set(0);g.shakeEvents=(g.shakeEvents or 0)+1
    end},
    {key='modifier enable hook',path='/Script/Engine.CameraModifier:EnableModifier',pre=function(g,context)
        local modifier=ownedModifier(g,context)
        if modifier then remember(g,modifier)end
    end,post=function(g,context)
        local modifier=ownedModifier(g,context)
        if modifier then remember(g,modifier);modifier:DisableModifier(true)end
    end},
    {key='player material hook',path='/Script/Engine.MaterialInstanceDynamic:SetScalarParameterValue',material=true,
        pre=function(g,...)observeMaterial(g,...)end},
}
local function registerObserver(spec)
    local shared=observerHooks[spec.key]
    if shared then return shared end
    observerAttempts[spec.key]=true
    -- Check absent reflected functions only once during idle preparation, or
    -- once on a later explicit entry. A ready observer never repeats this
    -- global lookup or native registration on the flight path.
    if type(StaticFindObject)=='function' then
        local ok,fn=pcall(StaticFindObject,spec.path)
        if ok and not valid(fn)then return end
    end
    local function dispatch(fn)
        return function(...)
            local current=liveVisualGuard
            if not current or not current.active or current.restoring then return end
            local args={...}
            attempt(current,spec.key..' callback',function()fn(current,table.unpack(args))end)
        end
    end
    local ok,a,b=pcall(RegisterHook,spec.path,dispatch(spec.pre),spec.post and dispatch(spec.post))
    if not ok or type(a)~='number'or type(b)~='number'then
        print('[ZoneFPV] Visual observer unavailable: '..spec.key..' / '..tostring(ok and 'camera hook IDs unavailable'or a)..'\n')
        return
    end
    shared={path=spec.path,pre=a,post=b};observerHooks[spec.key]=shared
    return shared
end
function M.prepareHooks()
    if liveVisualGuard and liveVisualGuard.active then return false end
    if type(RegisterHook)~='function'or type(UnregisterHook)~='function'then return false end
    -- One inert observer per existing character tick. No pawn, camera,
    -- world, material or native thermal authority is captured or inspected.
    for _,spec in ipairs(observerSpecs)do
        if not observerAttempts[spec.key]and(not spec.material or FName~=nil)then
            registerObserver(spec);return true
        end
    end
    return false
end
local function attachObserver(g,spec)
    local shared=registerObserver(spec)
    if not shared then g.pendingHooks[spec.key]={path=spec.path};return false end
    g.hooks[#g.hooks+1]=shared
    return true
end
local function setupHooks(g)
    g.hooks={};g.pendingHooks={};g.active=true
    if type(RegisterHook)~='function' or type(UnregisterHook)~='function' then return end
    liveVisualGuard=g
    -- Fixed native engine signatures from the UE 5.5 API. Reflected pre-hooks
    -- suppress new requests before they can produce a rendered blink/shake.
    for _,spec in ipairs(observerSpecs)do if not spec.material then attachObserver(g,spec)end end
    -- UE4SS exposes constructors as callable tables on some releases.
    if FName~=nil and type(StaticFindObject)=='function' then
        attempt(g,'player material keys',function()
            g.materialTargets={}
            -- PostProcessParamPrototypes + PostProcessMaterialPrototypes confirm
            -- these exact scalar names and parents; no inferred shader keys.
            for _,spec in ipairs({
                {name='ConcussionIntensity',parents={'MI_PP_Concussion'},paths={'/Game/_Stalker_2/Materials/PostProcess/Concussion/MI_PP_Concussion.MI_PP_Concussion'}},
                -- Config identifies this pass; its cooked master imports the
                -- MPC, so use this spec only to identify an owned blendable.
                -- Do not create an unused same-named MID scalar override.
                {name='SuppressionIntensity',feedbackOnly=true,parents={'PPI_Suppression','PPI_Suppression_HDR'},paths={
                    '/Game/_Stalker_2/Materials/PostProcess/Suppression/PPI_Suppression.PPI_Suppression',
                    '/Game/_Stalker_2/Materials/PostProcess/Suppression/PPI_Suppression_HDR.PPI_Suppression_HDR'}},
                {name='BlinkAlpha',parents={'MI_PP_Blinking','MI_PP_Blinking_HDR'},paths={'/Game/_Stalker_2/Materials/PostProcess/PoppyField/MI_PP_Blinking.MI_PP_Blinking',
                    '/Game/_Stalker_2/Materials/PostProcess/PoppyField/MI_PP_Blinking_HDR.MI_PP_Blinking_HDR'}},
                {name='VignetteIntensity',parents={'MI_PP_VignetteBlur_01'},paths={
                    '/Game/_Stalker_2/Materials/PostProcess/VignetteBlur/MI_PP_VignetteBlur_01.MI_PP_VignetteBlur_01'}},
                -- Actual scalar overrides in the cooked Radiation master/HDR
                -- instance. The MPC values alone can be rewritten after our
                -- frame tick; hold the noise-producing shader inputs as well.
                -- These names are NOT the unused Radiation* MID overrides.
                {name='Noise intensity',parents={'MI_PPM_PostProcess_Radiation_Inst','MI_PPM_PostProcess_Radiation_Inst_HDR'},paths={
                    '/Game/_Stalker_2/Materials/PostProcess/Radiation/MI_PPM_PostProcess_Radiation_Inst.MI_PPM_PostProcess_Radiation_Inst',
                    '/Game/_Stalker_2/Materials/PostProcess/Radiation/MI_PPM_PostProcess_Radiation_Inst_HDR.MI_PPM_PostProcess_Radiation_Inst_HDR'}},
                {name='grain power',parents={'MI_PPM_PostProcess_Radiation_Inst','MI_PPM_PostProcess_Radiation_Inst_HDR'},paths={
                    '/Game/_Stalker_2/Materials/PostProcess/Radiation/MI_PPM_PostProcess_Radiation_Inst.MI_PPM_PostProcess_Radiation_Inst',
                    '/Game/_Stalker_2/Materials/PostProcess/Radiation/MI_PPM_PostProcess_Radiation_Inst_HDR.MI_PPM_PostProcess_Radiation_Inst_HDR'}},
                {name='Noise edges power',parents={'MI_PPM_PostProcess_Radiation_Inst','MI_PPM_PostProcess_Radiation_Inst_HDR'},paths={
                    '/Game/_Stalker_2/Materials/PostProcess/Radiation/MI_PPM_PostProcess_Radiation_Inst.MI_PPM_PostProcess_Radiation_Inst',
                    '/Game/_Stalker_2/Materials/PostProcess/Radiation/MI_PPM_PostProcess_Radiation_Inst_HDR.MI_PPM_PostProcess_Radiation_Inst_HDR'}},
            })do
                if g.effects and spec.paths and spec.paths[1]:find("/Radiation/",1,true)then goto skipRadiation end
                local name=FName(spec.name)
                local parentNames={}
                for _,parent in ipairs(spec.parents)do
                    local ok,value=pcall(function()return FName(parent):GetComparisonIndex()end)
                    if ok then parentNames[value]=true end
                end
                g.materialTargets[name:GetComparisonIndex()]={name=name,label=spec.name,paths=spec.paths,
                    parentNames=next(parentNames) and parentNames or nil,feedbackOnly=spec.feedbackOnly}
                if spec.name=='Noise intensity'then g.radiationIndex=name:GetComparisonIndex()end
                if spec.name=='ConcussionIntensity'then g.concussionIndex=name:GetComparisonIndex()end
                if spec.name=='SuppressionIntensity'then g.suppressionIndex=name:GetComparisonIndex()end
                ::skipRadiation::
            end
        end)
        if g.materialTargets then
            g.materialFeedbackReady=attachObserver(g,observerSpecs[5])
        end
    end
end
local function updateNativeVisual(g,now)
    if not M.nativeBridge or g.nativeVisualFailed then return end
    local targets,keys={},{}
    for id,entry in pairs(g.materials)do
        if valid(entry.object)and (not g.ownedFeedbackStack or same(g.ownedMaterialIDs and g.ownedMaterialIDs[entry.id],entry.object))then
            targets[#targets+1]={mid=entry.object,index=entry.index,number=0}
            keys[#keys+1]=tostring(id)..':'..tostring(entry.index)
        end
    end
    table.sort(keys)
    local signature=table.concat(keys,'|')
    if #targets==0 then
        if g.nativeVisual and g.nativeVisualSignature then pcall(g.nativeVisual.visualDisarm,g.nativeVisual)end
        g.nativeVisualSignature=nil;g.nativeVisualNow=now
        return -- Empty initial discovery is not an unsupported native bridge.
    end
    if not g.nativeVisual then g.nativeVisual=M.nativeBridge.new(here..'../') end
    local ok,result,err
    if signature~=g.nativeVisualSignature then
        ok,result,err=pcall(g.nativeVisual.visualArm,g.nativeVisual,targets)
        if ok and result then g.nativeVisualSignature=signature end
    else
        ok,result,err=pcall(g.nativeVisual.visualTick,g.nativeVisual,math.max(0,now-(g.nativeVisualNow or now)))
        if ok and type(result)=='number' then g.nativeVisualIntercepted=(g.nativeVisualIntercepted or 0)+result end
    end
    g.nativeVisualNow=now
    if not ok or result==false or result==nil and type(err)=='string' then
        g.nativeVisualFailed=true
        pcall(g.nativeVisual.visualDisarm,g.nativeVisual)
        print('[ZoneFPV] Native visual guard unavailable: '..tostring(ok and err or result)..'\n')
    end
end
local function scanModifiers(g,cm)
    local seen={}
    local scanned=attempt(g,'modifiers',function()
        -- Fresh bounded one-based access; no ForEach callback (UE4SS source has
        -- a Lua GC/stack crash warning), no live array/struct wrapper is retained.
        local list=cm.ModifierList
        local n=list:GetArrayNum()
        assert(type(n)=='number' and n>=0 and n%1==0 and n<=64,'camera modifier count outside 0..64')
        for i=1,n do
            local modifier=list[i]
            if modifier and type(modifier)=='userdata' then
                local kind=modifier:type()
                if kind=='RemoteUnrealParam' or kind=='LocalUnrealParam' then modifier=modifier:get() end
            end
            local entry=remember(g,modifier)
            if entry then
                seen[entry.id]=true
                if not modifier:IsDisabled() then modifier:DisableModifier(true) end
            end
        end
    end)
    if scanned then
        for id,entry in pairs(g.modifiers)do
            if not seen[id] then restoreModifier(g,entry);g.modifiers[id]=nil end
        end
    end
end
function M.update(s,now,system,_playerMode,clearWeather)
    -- Sample existing stages only: no extra UObject lookups or worker work.
    -- This distinguishes sensory cost from the legacy camera-effect pipeline.
    local sample=now>=((s.visualGuard and s.visualGuard.nextCostSample)or 0)
    local costs=sample and {} or nil
    local began=sample and os.clock()or 0;local checkpoint=began
    local function mark(label)
        if not costs then return end
        local t=os.clock();costs[#costs+1]=label..'='..string.format('%.3f',(t-checkpoint)*1000);checkpoint=t
    end
    if s.visualGuard and s.visualGuard.effects~=(s.experimentOptions and s.experimentOptions.radiationEffects==true or false)then M.restore(s)end
    if sensoryGuard then sensoryGuard.update(s,now)end
    mark('sensory')
    -- A new flight owns its own collection lease; the expired character handoff
    -- must not later disarm or restore over this replacement scope.
    M.endRecovery()
    local g=s.visualGuard
    if g and (not same(g.world,s.world) or not same(g.pc,s.pc)) then M.restore(s);g=nil end
    if not g then
        g=newGuard(s);s.visualGuard=g
    end
    if sample then g.nextCostSample=now+5 end
    mark('scope')
    holdLens(g,s);mark('lens')
    holdCollection(g,s,now);mark('collection')
    if system and (now>=g.nextVariables or g.clearWeather~=clearWeather) then
        g.nextVariables=now+0.25;g.system=system;g.clearWeather=clearWeather
        -- Keep the existing user-selected Clear feature separate from player
        -- effect suppression. Normal weather never opts into these variables.
        cvar(g,s,system,'r.Fog',clearWeather and 0 or nil)
        cvar(g,s,system,'r.VolumetricFog',clearWeather and 0 or nil)
        cvar(g,s,system,'r.LocalFogVolume',clearWeather and 0 or nil)
    end
    local cm=field(s.pc,'PlayerCameraManager')
    if not valid(cm) then return end
    if not same(g.camera,cm) then
        restoreCamera(g);g.camera=cm;g.cameraAddress=cm:GetAddress()
        for _,key in ipairs({'modifiers','camera shakes','camera fade','color scale'})do g.unsupported[key]=nil end
        -- This C++ field is not reflected on all builds. Read/write it only if
        -- UE4SS actually exposes a boolean and preserve its original value.
        local color=field(cm,'bEnableColorScaling')
        if type(color)=='boolean' then g.colorEnabled=color end
    end
    if not g.hooks then setupHooks(g) end
    mark('camera')
    scanModifiers(g,cm);mark('modifiers')
    holdRadiationBlendables(g,s);mark('blendables')
    discoverMaterials(g);mark('discovery')
    updateNativeVisual(g,now);mark('native')
    updateMaterials(g);mark('materials')
    -- Direct native game calls can bypass the reflected function thunk. Keep
    -- the fallback on every existing game-frame update, without 0.1/0.5 s gaps.
    attempt(g,'camera shakes',function()cm:StopAllCameraShakes(true)end)
    attempt(g,'camera fade',function()cm:StopCameraFade()end)
    if g.colorEnabled~=nil then
        attempt(g,'color scale',function()if cm.bEnableColorScaling then cm.bEnableColorScaling=false end end)
    end
    mark('shake_fade')
    if costs and (os.clock()-began)*1000>=20 then
        print('[ZoneFPV] Visual guard sampled cost_ms: '..table.concat(costs,', ')..'\n')
    end
end
function M.restore(s)
    if sensoryGuard then sensoryGuard.restore(s)end
    local g=s.visualGuard;if not g then return end
    local orderRestored=M.restoreThermalOrder(s)
    if not orderRestored and pendingThermalOrder==nil then pendingThermalOrder=g.cvars and g.cvars[thermalOrderName]end
    if g.hooks and #g.hooks>0 then
        print('[ZoneFPV] Visual feedback summary: hooks='..tostring(#g.hooks)..
            ' materialRegistered='..tostring(g.materialFeedbackReady==true)..
            ' materialEvents='..tostring(g.materialEvents or 0)..
            ' materialDiscoveries='..tostring(g.materialDiscoveries or 0)..
            ' nativeMaterialEvents='..tostring(g.nativeVisualIntercepted or 0)..
            ' concussionCorrections='..tostring(g.concussionCorrections or 0)..
            ' suppressionCorrections='..tostring(g.suppressionCorrections or 0)..
            ' nativeConcussionEvents='..tostring(g.nativeConcussionIntercepted or 0)..
            ' fadeEvents='..tostring(g.fadeEvents or 0)..' shakeEvents='..tostring(g.shakeEvents or 0)..'\n')
    end
    -- Stale native callbacks stay inert even if unregistration fails at teardown.
    g.active=false
    if liveVisualGuard==g then liveVisualGuard=nil end
    -- Release the native value gate before restoring the captured preflight
    -- value, or restoration would itself be intercepted and replaced with 0.
    stopNativeConcussion(g)
    if g.nativeVisual then pcall(g.nativeVisual.visualDisarm,g.nativeVisual);g.nativeVisual=nil end
    if liveMaterials==g then liveMaterials=nil end
    -- Process observers remain installed but inert. Deferred native disposal
    -- must not retain an exited guard or add another pair on the next flight.
    g.hooks={}
    g.pendingHooks={};g.materialQueue=nil
    restoreMaterials(g)
    restoreRadiationBlendables(g)
    restoreCollection(g)
    restoreLens(g)
    g.materialTargets=nil
    for name,value in pairs(g.cvars)do
        if name~=thermalOrderName then
            pcall(function()g.system:ExecuteConsoleCommand(g.pc,name..' '..tostring(value),g.pc)end)
        end
    end
    restoreCamera(g)
    s.visualGuard=nil
end
local function setupRecoveryMaterials(r,g)
    if FName==nil or type(StaticFindObject)~='function' then return end
    attempt(r,'recovery material keys',function()
        r.materialTargets={};r.blastIndices={}
        for _,spec in ipairs({
            {name='ConcussionIntensity',parents={'MI_PP_Concussion'},paths={
                '/Game/_Stalker_2/Materials/PostProcess/Concussion/MI_PP_Concussion.MI_PP_Concussion'}},
            {name='SuppressionIntensity',parents={'PPI_Suppression','PPI_Suppression_HDR'},paths={
                '/Game/_Stalker_2/Materials/PostProcess/Suppression/PPI_Suppression.PPI_Suppression',
                '/Game/_Stalker_2/Materials/PostProcess/Suppression/PPI_Suppression_HDR.PPI_Suppression_HDR'}},
        })do
            local name=FName(spec.name);local index=name:GetComparisonIndex();local names={}
            for _,parent in ipairs(spec.parents)do
                local ok,value=pcall(function()return FName(parent):GetComparisonIndex()end)
                if ok then names[value]=true end
            end
            r.materialTargets[index]=g and g.materialTargets and g.materialTargets[index]or
                {name=name,label=spec.name,paths=spec.paths,parentNames=next(names)and names or nil}
            if spec.name=='ConcussionIntensity'then r.concussionIndex=index else r.suppressionIndex=index end
        end
        -- These exact installed Explosion.Empty postFX use independent cooked
        -- blast masters. Suppress only their passes in the local owned camera
        -- stack while normal source removal executes its ordinary stop policy.
        -- No new collection/scalar key is written or added to the native gate.
        for _,surface in ipairs({'Water','Dirt','Rock','Wood','Sand'})do
            local parents,paths={},{}
            local leaf=surface=='Water'and 'MI_PP_WaterExplosive'or 'PPI_'..surface..'Explosive'
            parents[1]=leaf;paths[1]='/Game/_Stalker_2/Materials/PostProcess/Explosive/'..leaf..'.'..leaf
            if surface~='Water'then
                parents[2]=leaf..'_HDR';paths[2]='/Game/_Stalker_2/Materials/PostProcess/Explosive/'..leaf..'_HDR.'..leaf..'_HDR'
            end
            local name=FName('Explosion'..surface..'Intensity');local index=name:GetComparisonIndex();local parentNames={}
            for _,parent in ipairs(parents)do parentNames[FName(parent):GetComparisonIndex()]=true end
            r.materialTargets[index]={name=name,label='Explosion'..surface,paths=paths,parentNames=parentNames,feedbackOnly=true}
            r.blastIndices[index]='Explosion'..surface
        end
        -- Some native camera MIDs unwrap the configured PPI/HDR instance and
        -- have the cooked blast master as their immediate parent instead.
        -- Identify only these two proven masters in the owned camera stack;
        -- their FNames are classifier keys, never scalar/MPC parameters.
        for _,master in ipairs({'PPM_Explosive','M_PP_ExplosiveWater'})do
            local name=FName(master);local index=name:GetComparisonIndex()
            r.materialTargets[index]={name=name,label=master,feedbackOnly=true,
                parentNames={[index]=true},paths={
                    '/Game/_Stalker_2/Materials/PostProcess/Explosive/'..master..'.'..master}}
            r.blastIndices[index]=master
        end
    end)
end
local concussionShakePaths={
    '/Game/GameLite/Resources/CameraShake/CamShakeConcussion.CamShakeConcussion_C',
    '/Game/GameLite/Resources/CameraShake/CamShakeConcussion_2.CamShakeConcussion_2_C',
}
local concussionAudioPath='/Game/_STALKER2/Audio/WwiseAudio/Events/Effects/Concussion/SFX_Concussion_Start.SFX_Concussion_Start'
-- These package assets outlive a pawn/world. Construction callbacks enqueue
-- only; existing game-thread recovery ticks perform all validation/bindings.
local recoveryAssets={}
for _,path in ipairs(concussionShakePaths)do recoveryAssets[#recoveryAssets+1]={path=path,kind='BlueprintGeneratedClass'}end
recoveryAssets[3]={path=concussionAudioPath,kind='AkAudioEvent'}
local recoveryAssetQueue,recoveryAssetOverflow={},false
local recoveryAssetObservers={}
local recoveryAssetDirty,lastRecoveryAssetTime=false,nil
for _,class in ipairs({'/Script/Engine.BlueprintGeneratedClass','/Script/AkAudio.AkAudioEvent'})do
    if type(NotifyOnNewObject)=='function'then
        recoveryAssetObservers[class]=pcall(NotifyOnNewObject,class,function(asset)
            local r=recovery
            if r and r.active then
                if #recoveryAssetQueue<16 then recoveryAssetQueue[#recoveryAssetQueue+1]={object=asset,tries=0,token=r.token,at=r.assetNow}
                else recoveryAssetOverflow=true end
            else recoveryAssetDirty=true end
        end)
    end
end
local function recoveryCurrent(r)return recovery==r and r.active end
local function recoveryAssetCurrent(slot,r)
    if not recoveryCurrent(r)then return false end
    local a=slot.object
    if not valid(a)or not recoveryCurrent(r)then return false end
    local ok,matching=pcall(function()
        local outer=a:GetOuter();if not recoveryCurrent(r)then return false end
        local address=a:GetAddress();if not recoveryCurrent(r)or address~=slot.address then return false end
        local name=a:GetFName():GetComparisonIndex();if not recoveryCurrent(r)or name~=slot.name then return false end
        if not valid(outer)or not recoveryCurrent(r)then return false end
        local outerAddress=outer:GetAddress();if not recoveryCurrent(r)or outerAddress~=slot.outerAddress then return false end
        local outerName=outer:GetFName():GetComparisonIndex()
        return recoveryCurrent(r)and outerName==slot.outerName
    end)
    return ok and matching and recoveryCurrent(r)
end
local function captureRecoveryAsset(asset,r)
    local function current()return not r or (recovery==r and r.active)end
    if not current()then return false end
    if not valid(asset)then return nil end
    if not current()then return false end
    local ok,full=pcall(function()return asset:GetFullName()end)
    if not current()then return false end
    if not ok or not full or full==''then return nil end
    for _,slot in ipairs(recoveryAssets)do
        if full==slot.kind..' '..slot.path then
            local captured,id=pcall(function()
                local outer=asset:GetOuter();if not current()or not valid(outer)or not current()then return end
                local fullOuter=outer:GetFullName();if not current()or fullOuter~='Package '..slot.path:match('^(.-)%.')then return end
                local address=asset:GetAddress();if not current()then return end
                local name=asset:GetFName():GetComparisonIndex();if not current()then return end
                local outerAddress=outer:GetAddress();if not current()then return end
                local outerName=outer:GetFName():GetComparisonIndex();if not current()then return end
                return {object=asset,address=address,name=name,outerAddress=outerAddress,outerName=outerName}
            end)
            if not captured or not id then return nil end
            for key,value in pairs(id)do slot[key]=value end
            slot.delay=nil;slot.nextLookup=nil
            return true
        end
    end
    return false
end
local function discoverRecoveryAssets(r,now)
    if recoveryAssetDirty or (lastRecoveryAssetTime and now<lastRecoveryAssetTime)then
        for _,slot in ipairs(recoveryAssets)do slot.lookedUp=false;slot.nextLookup=nil;slot.delay=nil end
        recoveryAssetDirty=false
    end
    lastRecoveryAssetTime=now;r.assetNow=now
    -- At most two queued construction wrappers and ONE registry probe per tick.
    -- Never keep a wrapper queued across recovery teardown/world replacement.
    local pending=math.min(2,#recoveryAssetQueue)
    for _=1,pending do
        local item=table.remove(recoveryAssetQueue,1)
        local accepted=false
        if item.token==r.token and finite(item.at)and now>=item.at and now-item.at<=1 then accepted=captureRecoveryAsset(item.object,r)
        else recoveryAssetOverflow=true end
        if recovery~=r or not r.active then return end
        if accepted==nil then
            item.tries=item.tries+1
            if item.tries<3 then recoveryAssetQueue[#recoveryAssetQueue+1]=item else recoveryAssetOverflow=true end
        end
    end
    if now<(r.nextRecoveryAssetProbe or 0)or type(StaticFindObject)~='function'then return end
    for _,slot in ipairs(recoveryAssets)do
        local present=recoveryAssetCurrent(slot,r)
        if not recoveryCurrent(r)then return end
        if not present then
            local observer=recoveryAssetObservers['/Script/'..(slot.kind=='AkAudioEvent'and'AkAudio.AkAudioEvent'or'Engine.BlueprintGeneratedClass')]
            if (not slot.lookedUp or not observer or recoveryAssetOverflow)and now>=(slot.nextLookup or 0)then
                slot.lookedUp=true;r.nextRecoveryAssetProbe=now+.1
                local ok,asset=pcall(StaticFindObject,slot.path)
                if recovery~=r or not r.active then return end
                if not ok or not captureRecoveryAsset(asset,r)then
                    slot.delay=math.min(10,(slot.delay or .5)*2);slot.nextLookup=now+slot.delay
                end
                return
            end
        end
    end
end
local function ownedRecoveryPawn(r,currentController)
    local pc=valid(currentController)and currentController or r.pc
    local possessed=valid(pc)and field(pc,'Pawn')
    if not valid(pc)or not valid(r.pawn)or not valid(possessed)or not same(possessed,r.pawn)then return false end
    -- Both wrappers must still belong to the captured world. A global effect
    -- removal console command cannot provide this receiver ownership contract.
    local owned,matching=pcall(function()
        local pawnWorld=r.pawn:GetWorld();local controllerWorld=pc:GetWorld()
        return valid(pawnWorld)and valid(controllerWorld)and same(pawnWorld,r.world)and same(controllerWorld,r.world)
    end)
    return owned and matching
end
local function stopRecoverySource(r)
    if r.nativeConcussionSource then
        pcall(r.nativeConcussionSource.concussionSourceDisarm,r.nativeConcussionSource)
    end
    r.nativeConcussionSource=nil;r.nativeConcussionSourceNow=nil
end
local function holdRecoverySource(r,now,currentController)
    if not ownedRecoveryPawn(r,currentController)then
        if r.nativeConcussionSource then r.nativeConcussionSourceFailed=true;stopRecoverySource(r)end
        return
    end
    if not M.nativeBridge or r.nativeConcussionSourceFailed then return end
    if not r.nativeConcussionSource then
        if now<(r.nextSourceArm or 0)or (r.sourceArmAttempts or 0)>=3 then return end
        r.sourceArmAttempts=(r.sourceArmAttempts or 0)+1;r.nextSourceArm=now+1
        local ok,client=pcall(M.nativeBridge.new,here..'../')
        local armed,ready,why
        if ok and client then
            armed,ready,why=pcall(client.concussionSourceArm,client,r.pawn,r.world)
        else why=client end
        if not armed or not ready then
            if ok and client then pcall(function()client:concussionSourceDisarm()end)end
            if not r.nativeConcussionSourceReported then
                r.nativeConcussionSourceReported=true
                print('[ZoneFPV] Owned concussion source cleanup unavailable: '..tostring(armed and why or ready or why)..'; exact MPC/camera recovery retained\n')
            end
            return
        end
        r.nativeConcussionSource=client;r.nativeConcussionSourceNow=now;r.nativeConcussionSourceReady=true
        -- Arming already invokes the normal source cleanup, so its confirmed
        -- removals belong to this recovery even before the first tick delta.
        if type(why)=='table'then
            r.nativeSourceMatched=(r.nativeSourceMatched or 0)+(why.matched or 0)
            r.nativeSourceRemoved=(r.nativeSourceRemoved or 0)+(why.removed or 0)
        end
        print('[ZoneFPV] Owned concussion source cleanup armed for fixed five-second recovery\n')
    end
    local dt=math.max(0,now-(r.nativeConcussionSourceNow or now));r.nativeConcussionSourceNow=now
    local ok,delta,why=pcall(r.nativeConcussionSource.concussionSourceTick,r.nativeConcussionSource,dt,now>=r.expires)
    if not ok or (delta==nil and why~=nil)then
        r.nativeConcussionSourceFailed=true
        stopRecoverySource(r)
        print('[ZoneFPV] Owned concussion source cleanup stopped: '..tostring(ok and why or delta)..'; exact MPC/camera recovery retained\n')
        return
    end
    if delta then
        r.nativeSourceMatched=(r.nativeSourceMatched or 0)+delta.matched
        r.nativeSourceRemoved=(r.nativeSourceRemoved or 0)+delta.removed
    end
end
local function holdRecoverySuppression(r,currentController)
    if not ownedRecoveryPawn(r,currentController)then return end
    if not r.suppressionSourceChecked then
        r.suppressionSourceChecked=true
        -- Current PE registration confirms both methods on AObj, with a float
        -- getter and the normal clamped setter. An SDK name alone is insufficient;
        -- require these callable reflected members on this actual owned pawn.
        r.suppressionSourceReady=field(r.pawn,'GetCurrentSuppressionPoints')~=nil and
            field(r.pawn,'SetCurrentSuppressionPoints')~=nil
        if not r.suppressionSourceReady then
            print('[ZoneFPV] Owned suppression source API unavailable; exact MPC/camera recovery retained\n')
        end
    end
    if not r.suppressionSourceReady then return end
    attempt(r,'owned suppression source',function()
        local value=r.pawn:GetCurrentSuppressionPoints()
        assert(finite(value),'owned suppression source getter unavailable')
        if value>0 then
            -- GrenadeConcussion adds accumulated points; hiding a shader for five
            -- seconds leaves those points driving the mechanic afterward. Clear
            -- only this proven vital source, never HP or other vitals.
            r.pawn:SetCurrentSuppressionPoints(0)
            assert(r.pawn:GetCurrentSuppressionPoints()==0,'owned suppression source zero readback failed')
            r.suppressionSourceCorrections=(r.suppressionSourceCorrections or 0)+1
        end
    end)
end
local function holdRecoveryCamera(r,now,currentController)
    if not recoveryCurrent(r)then return end
    local pc=valid(currentController)and currentController or r.pc
    if not valid(pc)then return end
    local cm=field(pc,'PlayerCameraManager')
    if not valid(cm)then return end
    if not same(r.camera,cm)then
        restoreRadiationBlendables(r)
        r.camera=cm;r.playerCameraManager=nil;r.playerCameraManagerLookup=nil
    end
    holdRadiationBlendables(r,{pc=pc,pawn=r.pawn})
    -- Config GroupSID=Concussion names these two exact classes. Normal walking,
    -- recoil, hit feedback and other modifiers remain under game ownership.
    discoverRecoveryAssets(r,now)
    if recovery~=r or not r.active or not ownedRecoveryPawn(r,pc)then return end
    r.shakeClasses=r.shakeClasses or {}
    for i,slot in ipairs(recoveryAssets)do
        local asset=recoveryAssetCurrent(slot,r)and slot.object or nil
        if not recoveryCurrent(r)then return end
        if i<=2 then
            if asset and r.shakeClasses[i]~=asset then r.classLookups=(r.classLookups or 0)+1 end
            r.shakeClasses[i]=asset
        else
            if asset and r.concussionAudio~=asset then r.audioLookups=(r.audioLookups or 0)+1 end
            r.concussionAudio=asset
        end
    end
    for _,class in pairs(r.shakeClasses or {})do
        if not recoveryCurrent(r)then return end
        if valid(class)and recoveryCurrent(r)then
            local address=class:GetAddress();if not recoveryCurrent(r)then return end
            attempt(r,'concussion shake '..tostring(address),function()
            if not recoveryCurrent(r)then return end
            cm:StopAllInstancesOfCameraShake(class,true)
            r.shakeStops=(r.shakeStops or 0)+1
        end)end
    end
    if not recoveryCurrent(r)then return end
    if valid(r.pawn)and recoveryCurrent(r)and valid(r.concussionAudio)and recoveryCurrent(r)and now>=(r.nextRecoveryAudio or 0)then
        r.nextRecoveryAudio=now+.1
        attempt(r,'owned concussion audio',function()
            if not recoveryCurrent(r)then return end
            -- Reflected Wwise API: Stop=0, PlayingID=0 selects only this
            -- event's instances on the original local pawn, Linear curve=4.
            local result=r.concussionAudio:ExecuteAction(0,r.pawn,0,0,4)
            if result==1 then r.audioStops=(r.audioStops or 0)+1 end
        end)
    end
end
function M.endRecovery(reason)
    local previous=recovery;recovery=nil
    if not previous then return end
    previous.active=false
    if #recoveryAssetQueue>0 or recoveryAssetOverflow then recoveryAssetDirty=true end
    recoveryAssetQueue={};recoveryAssetOverflow=false
    stopRecoverySource(previous)
    stopNativeConcussion(previous)
    -- An interrupted recovery (immediate re-entry) must not restore the saved
    -- positive event weight either. This retires only already captured blast
    -- rows, never a replacement row or a future positive game write.
    restoreRadiationBlendables(previous,true)
    previous.feedbackCollection=nil
    -- Keep the final zero scalar values; restoring a preflight/blast amplitude
    -- would revive the old stun. Restore blendable weights so genuine new
    -- processor writes render normally once the collection gate is released.
    -- Old explosion event passes stay zero at deadline; their positive saved
    -- event weights would otherwise replay lingering dirt. No lease survives.
    print('[ZoneFPV] Concussion recovery finished: reason='..tostring(reason or 'cancel')..
        ' nativeCollectionEvents='..tostring(previous.nativeConcussionIntercepted or 0)..
        ' concussionCorrections='..tostring(previous.concussionCorrections or 0)..
        ' suppressionCorrections='..tostring(previous.suppressionCorrections or 0)..
        ' blastCollectionCorrections='..tostring(previous.blastCorrections or 0)..
        ' suppressionSourceReady='..tostring(previous.suppressionSourceReady==true)..
        ' suppressionSourceCorrections='..tostring(previous.suppressionSourceCorrections or 0)..
        ' nativeSourceReady='..tostring(previous.nativeConcussionSourceReady==true)..
        ' nativeSourceFailed='..tostring(previous.nativeConcussionSourceFailed==true)..
        ' nativeSourceMatched='..tostring(previous.nativeSourceMatched or 0)..
        ' nativeSourceRemoved='..tostring(previous.nativeSourceRemoved or 0)..
        ' ownedBlastPasses='..tostring(previous.blastPasses or 0)..
        ' exactShakeClasses='..tostring(previous.classLookups or 0)..' exactShakeLoads='..tostring(previous.classLoads or 0)..
        ' exactAudioEvents='..tostring(previous.audioLookups or 0)..' exactAudioLoads='..tostring(previous.audioLoads or 0)..
        ' concussionShakeStops='..tostring(previous.shakeStops or 0)..' ownedAudioStops='..tostring(previous.audioStops or 0)..'\n')
end
function M.recoveryActive()return recovery~=nil end
function M.abandon(s)
    if sensoryGuard then sensoryGuard.abandon(s)end
    -- World/possession epoch disposal cannot restore through saved camera,
    -- material, MPC or hook-context wrappers. Pending callbacks become inert
    -- before references are dropped; ordinary same-owner exit uses restore.
    local g=s and s.visualGuard
    if g and pendingThermalOrder==nil then pendingThermalOrder=g.cvars and g.cvars[thermalOrderName]end
    liveVisualGuard=nil
    local stopped={}
    local function stop(client,method)
        -- These Lua client methods invoke zero-argument DLL exports which only
        -- clear gate IDs/atomics and write scalar reports. They do not inspect
        -- saved UObject addresses. Never probe a native/opaque wrapper here.
        local fn=type(client)=='table'and rawget(client,method)
        if type(fn)~='function'then return end
        stopped[client]=stopped[client]or{}
        if stopped[client][method]then return end
        stopped[client][method]=true;pcall(fn,client)
    end
    for _,state in ipairs({g or false,recovery or false,liveMaterials or false})do
        if state then
            state.active=false
            stop(state.nativeVisual,'visualDisarm')
            stop(state.nativeConcussion,'concussionDisarm')
            stop(state.nativeConcussionSource,'concussionSourceDisarm')
            state.materialQueue=nil;state.pendingHooks={}
            state.materials={};state.materialTargets=nil;state.radiationBlendables={}
            state.feedbackCollection=nil;state.nativeVisual=nil;state.nativeConcussion=nil
            state.nativeConcussionSource=nil;state.camera=nil;state.pc=nil;state.world=nil
            state.playerCameraManager=nil;state.playerCameraManagerLookup=nil;state.system=nil
        end
    end
    recovery=nil;liveMaterials=nil
    if #recoveryAssetQueue>0 or recoveryAssetOverflow then recoveryAssetDirty=true end
    recoveryAssetQueue={};recoveryAssetOverflow=false
    if s then s.visualGuard=nil;s.visualRecoveryToken=nil end
end
function M.updateRecovery(now,currentWorld,currentController)
    if pendingThermalOrder~=nil and valid(currentWorld) and valid(currentController)
        and type(StaticFindObject)=='function'then
        local ok,system=pcall(StaticFindObject,'/Script/Engine.Default__KismetSystemLibrary')
        if ok and valid(system)then recoverThermalOrder({world=currentWorld,pc=currentController},system)end
    end
    local r=recovery;if not r then return false end
    if not finite(now) or not valid(r.world) or not valid(currentWorld) or not same(r.world,currentWorld)then
        M.endRecovery('world unavailable');return false
    end
    if valid(currentController)and r.pc~=nil and (not valid(r.pc)or not same(currentController,r.pc))then
        M.endRecovery('local controller changed');return false
    end
    local pc=valid(currentController)and currentController or r.pc
    local possessed=valid(pc)and field(pc,'Pawn')
    if r.pawn~=nil and valid(possessed)and (not valid(r.pawn)or not same(r.pawn,possessed))then
        M.endRecovery('local pawn changed');return false
    end
    -- Clear only verified concussion/explosion feedback effects, suppression
    -- source points, two MPC values and owned
    -- feedback passes. HP, other vitals, input and normal camera state remain
    -- restored. Finish the same-owner deadline with one final correction so a
    -- source written between the last protected update and expiry cannot replay.
    holdRecoverySource(r,now,currentController)
    holdRecoverySuppression(r,currentController)
    holdCollection(r,{world=r.world},now,true)
    holdRecoveryCamera(r,now,currentController)
    if recovery~=r or not r.active then return false end
    if now>=r.expires then M.endRecovery('deadline');return false end
    return true
end
function M.beginRecovery(s,now)
    if not s then return false end
    if s.visualRecoveryToken then
        M.restore(s)
        return recovery~=nil and recovery.token==s.visualRecoveryToken
    end
    M.endRecovery()
    local token={};s.visualRecoveryToken=token
    if not finite(now) or not valid(s.world)then M.restore(s);return false end
    local r={world=s.world,pc=s.pc,pawn=s.pawn,token=token,expires=now+recoverySeconds,unsupported={},
        materials={},materialCount=0,collectionOnlyMaterials=true,active=true}
    local g=s.visualGuard
    setupRecoveryMaterials(r,g)
    if g then
        r.camera=g.camera;r.playerCameraManager=g.playerCameraManager;r.playerCameraManagerLookup=g.playerCameraManagerLookup
        r.radiationBlendables={}
        for id,leases in pairs(g.radiationBlendables or {})do
            local retained={owner=leases.owner,entries={}}
            for index,entry in pairs(leases.entries)do
                local label=feedbackLabel(r,entry.object)
                if label then
                    retained.entries[index]=entry;leases.entries[index]=nil
                end
            end
            if next(retained.entries)then r.radiationBlendables[id]=retained end
        end
    end
    local lease=g and g.feedbackCollection
    if lease and valid(lease.context) and same(lease.context,s.world) and valid(lease.asset) and valid(lease.library)then
        local keep,others={},{}
        for _,entry in ipairs(lease.entries)do
            if entry.label=='ConcussionIntensity'or entry.label=='SuppressionIntensity'or entry.blast then keep[#keep+1]=entry else others[#others+1]=entry end
        end
        if #keep==#concussionCollectionKeys or #keep==#concussionCollectionKeys+#blastCollectionKeys then
            r.feedbackCollection={asset=lease.asset,library=lease.library,context=lease.context,entries=keep,
                blastCaptured=lease.blastCaptured,blastUnavailable=lease.blastUnavailable}
            lease.entries=others
            -- Transfer the existing gate without a disarm/re-arm gap. The
            -- native scope uses the world/asset/name, not the destroyed camera.
            r.nativeConcussion=g.nativeConcussion
            r.nativeConcussionLease=g.nativeConcussionLease and r.feedbackCollection or nil
            r.nativeConcussionNow=g.nativeConcussionNow
            r.nativeConcussionBlast=g.nativeConcussionBlast
            g.nativeConcussion=nil;g.nativeConcussionLease=nil;g.nativeConcussionNow=nil
        end
    end
    recovery=r
    M.restore(s)
    -- Early exits can precede the first FPV update or a successful asset/native
    -- lookup. Acquire only these two scalars now. Optional asset discovery stays
    -- bounded and never extends the original, fixed five-second deadline.
    return M.updateRecovery(now,s.world,s.pc)
end
return M
