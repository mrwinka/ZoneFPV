local M=dofile('mod/Scripts/resource_guard.lua')
do
    local s={known=true,used=608547,maximum=720896,commit=4349,ram=1488}
    assert(M.thermalCapacity(s,false)and M.thermalCapacity(s,true),
        'actual failed reentry has112349 slots remaining; fixed thermal must not inherit80percent streaming gate')
    assert(M.streamingLimited(s),'world streaming remains gated at the same actual sample')
    s.used=s.maximum-M.THERMAL_ALLOCATION_SLOT_RESERVE
    assert(M.thermalCapacity(s,true),'exact32768 fixed allocation reserve passes')
    s.used=s.used+1;local ok,why=M.thermalCapacity(s,true)
    assert(not ok and why=='uobject_fixed_reserve'and M.thermalCapacity(s,false))
    s.used=math.ceil(s.maximum*.97);local hard,reason=M.thermalCapacity(s,false)
    assert(not hard and reason=='uobject_high_water'and M.level(s)==2,'unchanged97percent hard stop wins')
    for _,bad in ipairs({{known=false,used=1,maximum=720896},{known=true,used=-1,maximum=720896},
        {known=true,used=0/0,maximum=720896},{known=true,used=1,maximum=0/0},
        {known=true,used=4,maximum=3},{known=true,used=1.5,maximum=720896}})do
        assert(not M.thermalCapacity(bad,true),'malformed capacity cannot grant admission')
    end
    print('PASS fixed thermal capacity: actual84percent reentry accepted;32768 allocation slots;97percent hard stop and world80percent streaming gate unchanged')
end
for _,text in ipairs{'','ZFPVR11 1 9000 9000 1 9 8','ZFPVR11 1 9000 9000 1 0 5','ZFPVR11 0 1 1 0 0 0','ZFPVR11 1 1 1 2 0 0',string.rep('1',161)}do assert(M.parse(text)==nil,text)end
local normal=assert(M.parse('ZFPVR11 1 9000 10000 1 300000 720896\n'))
assert(M.level(normal)==0)
normal.used=700000;assert(M.level(normal)==2,'near-capacity UObject pool must stop flight before another allocation batch')
normal.used=650000;assert(M.level(normal)==1,'noncritical high-water must leave ordinary FPV available')
normal.ram=953;normal.used=364035;normal.commit=7853
assert(M.level(normal)==0,'v12 game log: low physical RAM with ample commit must allow F8 and selected draw distance')
normal.ram=631;normal.used=632730;normal.commit=734;assert(M.level(normal)==1,'v14 log: thermal selection was blocked by memory, not a sensor error')
normal.commit=128;assert(M.level(normal)==2)
normal.commit=1800;assert(M.level(normal)==1)
normal.used=530197;normal.commit=10527;normal.ram=4068
assert(M.level(normal)==0,'reported 4GB free RAM must not disable user distance selection')
local rawOpen=io.open
local text,loads,polls='ZFPVR11 1 9000 10000 1 300000 720896',0,0
io.open=function()return {read=function()return text end,close=function()end}end
local guard=M.new('test/',function()end,function(path,symbol)
    assert(path=='test/ZoneFPVNative.dll' and symbol=='zonefpv_resources_poll');loads=loads+1
    return function()polls=polls+1 end
end)
assert(guard:update(0)==0);assert(guard.sample.observed==0)
assert(guard:update(.1)==0 and polls==1 and guard.sample.observed==0,'skipped poll must not renew native sample age')
text='ZFPVR11 2 500 128 1 300000 720896';assert(guard:update(.6)==2 and guard.sample.observed==.6)
text='ZFPVR11 1 9000 9000 1 300000 720896';assert(guard:update(1.2)==2,'stale samples cannot clear pressure')
assert(guard.sample.observed==.6,'cached native sequence cannot acquire a new observation timestamp')
text='ZFPVR11 3 631 734 1 632730 720896';assert(guard:update(1.8)==1 and loads==1,'entry must recover without waiting for 3 GB or five seconds')
text='ZFPVR11 4 900 9000 1 300000 720896';assert(guard:update(2.4)==1)
text='ZFPVR11 5 900 9000 1 300000 720896';assert(guard:update(7.5)==0,'stable advisory recovery remains separate from entry recovery')
text='ZFPVR11 6 2000 1900 1 300000 720896';assert(guard:update(8.1)==0)
text='ZFPVR11 7 2100 9000 1 300000 720896';assert(guard:update(8.7)==0,'brief pressure does not unload the world')
text='ZFPVR11 8 2000 2000 1 300000 720896';assert(guard:update(9.3)==0)
text='ZFPVR11 9 1900 1900 1 300000 720896';assert(guard:update(11.4)==1,'sustained commit pressure raises an advisory')
text='ZFPVR11 10 2800 2800 1 300000 720896';assert(guard:update(12)==1,'separate recovery threshold prevents oscillation')
assert(guard.streamingLimited,'boosted loading must not oscillate around the 2 GB threshold')
text='ZFPVR11 11 900 3200 1 300000 720896';assert(guard:update(12.6)==1)
text='ZFPVR11 12 900 3000 1 300000 720896';assert(guard:update(15.6)==1)
text='ZFPVR11 13 900 3200 1 300000 720896';assert(guard:update(18.6)==1)
text='ZFPVR11 14 900 4000 1 300000 720896';assert(guard:update(23.7)==0)
assert(not guard.streamingLimited,'sufficient recovery releases the temporary loading limit')
io.open=rawOpen
assert(M.streamingLimited({known=true,commit=1698,used=582915,maximum=720896}),'v15 crash: boosted streaming must stop before exhaustion')
assert(M.streamingLimited({known=true,commit=9000,used=666168,maximum=720896}),'v15 final native sample: restore native ranges even with sufficient commit')
assert(not M.streamingLimited({known=true,commit=9000,used=300000,maximum=720896}),'ample room permits the requested distance')
assert(M.streamingLimited(nil),'unknown capacity cannot justify boosted loading')
print('PASS resources: corrupt/stale input, recovery, limited polling and high-water vs actual memory pressure')

-- Model the Windows publication distinction, not just read-call counts: a
-- retained handle follows its original inode, while a new open sees a rename.
local function row(seq,commit)return string.format('ZFPVR11 %d 9000 %d 1 300000 720896\n',seq,commit or 9000)end
local state={inode={text=row(0)},sequence=0,opens=0,closes=0,live=0,peak=0,reads=0,seeks=0,polls=0}
local function fixtureLoader(path,symbol)
    assert(path=='resource-fixture/ZoneFPVNative.dll')
    if symbol=='zonefpv_resources_persistent_io'then
        return function()error('The capability marker must only be resolved, never executed')end
    end
    assert(symbol=='zonefpv_resources_poll')
    return function()
        state.polls=state.polls+1
        if state.pollError then error('native publication failed')end
        if state.replaced then state.inode={text=state.inode.text};state.replaced=false end
        if not state.stale then state.sequence=state.sequence+1 end
        state.inode.text=state.corrupt and 'partial write' or row(state.sequence,state.commit)
    end
end
io.open=function(path,mode)
    assert(path=='resource-fixture/native-resources-status.txt'and mode=='rb')
    state.opens=state.opens+1;state.live=state.live+1;state.peak=math.max(state.peak,state.live)
    local inode=state.inode
    local file={unbuffered=false,closed=false}
    function file:setvbuf(mode)
        assert(mode=='no');if state.bufferError then return nil,'buffer mode unavailable'end
        self.unbuffered=true;return true
    end
    function file:seek(mode,offset)
        assert(not self.closed and mode=='set'and offset==0)
        state.seeks=state.seeks+1
        if state.seekError then state.seekError=false;return nil,'seek failed'end
        return 0
    end
    function file:read(count)
        assert(not self.closed and self.unbuffered and count==161,'CRT read-ahead must be disabled before native updates')
        state.reads=state.reads+1
        if state.readError then state.readError=false;error('read failed')end
        return inode.text
    end
    function file:close()
        assert(not self.closed,'exactly one close per descriptor')
        self.closed=true;state.live=state.live-1;state.closes=state.closes+1;return true
    end
    return file
end
local fixtureOK,fixtureError=xpcall(function()
    local live=M.new('resource-fixture/',function()end,fixtureLoader)
    for tick=0,99 do
        local level,sample=live:update(tick*.101,true)
        assert(level==0 and sample.seq==tick+1 and sample.observed==tick*.101,'every native publication must be observed through the same live descriptor with its actual poll timestamp')
    end
    assert(live.persistentIO and state.opens==1 and state.live==1 and state.reads==100 and state.peak==1)
    local priorPolls=state.polls;live:update(99*.101+.01,true)
    assert(state.polls==priorPolls,'persistent IO does not bypass guard cadence')
    local now=10.2
    state.commit=128;assert(live:update(now,true)==2)
    local pressure=live.sample
    state.stale=true;state.commit=9000
    local before=state.opens
    assert(live:update(now+.11,true)==2 and live.sample==pressure and state.opens==before+1 and state.live==0,
        'same sequence with healthy values must never lift pressure; stale handles close after one reopen retry')
    assert(pressure.observed==now,'stale sequence must not refresh observation time')
    state.stale=false;state.commit=128;state.replaced=true
    assert(live:update(now+.22,true)==2 and state.live==1)
    pressure=live.sample
    state.replaced=true;state.commit=9000;before=state.opens
    local level,sample=live:update(now+.33,true)
    assert(level==1 and sample.seq>pressure.seq and state.opens==before+1 and state.live==1,
        'inode replacement must reopen in the same bounded attempt and recover the newest committed sample')
    state.commit=128;state.seekError=true;before=state.opens
    assert(live:update(now+.44,true)==2 and state.opens==before+1 and state.live==1,'failed seek closes and reopens exactly once')
    state.readError=true;before=state.opens
    assert(live:update(now+.55,true)==2 and state.opens==before+1 and state.live==1,'failed read closes and reopens exactly once')
    pressure=live.sample;state.corrupt=true;before=state.opens
    assert(live:update(now+.66,true)==2 and live.sample==pressure and state.opens==before+1 and state.live==0,
        'two malformed reads leave no descriptor and cannot replace the last pressure sample')
    state.corrupt=false;assert(live:update(now+.77,true)==2 and state.live==1)
    pressure=live.sample;state.pollError=true
    assert(live:update(now+.88,true)==2 and live.sample==pressure and state.live==0,'failed publication releases its persistent reader')
    assert(pressure.observed==now+.77,'failed native publication must not renew the last sample timestamp')
    state.pollError=false;assert(live:update(now+.99,true)==2 and state.live==1)
    live:close();pressure=live.sample;state.bufferError=true;before=state.opens
    assert(live:update(now+1.10,true)==2 and live.sample==pressure and state.opens==before+2 and state.live==0,
        'unavailable unbuffered IO must fail closed after two bounded attempts, rather than reuse read-ahead')
    state.bufferError=false;assert(live:update(now+1.21,true)==2 and state.live==1)
    live:close();live:close()
    assert(state.live==0 and state.peak==1 and state.opens==state.closes,'all failure paths retain at most one handle and explicit close is idempotent')
end,debug.traceback)
io.open=rawOpen;assert(fixtureOK,fixtureError)
print('PASS persistent resources: live inode reuse, unbuffered reads, replacements, stale pressure, bounded retries, publication/seek/read/parse failures and handle ownership')

-- Exercise actual Lua FILE* semantics as well as the replacement fixture.
-- In-place native publication changes both length and content under one rb
-- reader. A CRT buffer or missing rewind repeats old bytes and fails this.
local status=os.tmpname()
local actualOpens,actualCloses=0,0
local published=0
io.open=function(path,mode)
    if path=='resource-real/native-resources-status.txt'then
        assert(mode=='rb');actualOpens=actualOpens+1
        local file=assert(rawOpen(status,'rb'))
        return {setvbuf=function(_,...)return file:setvbuf(...)end,seek=function(_,...)return file:seek(...)end,
            read=function(_,...)return file:read(...)end,close=function()actualCloses=actualCloses+1;return file:close()end}
    end
    return rawOpen(path,mode)
end
local actualOK,actualError=xpcall(function()
    local actual=M.new('resource-real/',function()end,function(_,symbol)
        if symbol=='zonefpv_resources_persistent_io'then return function()end end
        assert(symbol=='zonefpv_resources_poll')
        return function()
            published=published+1
            local file=assert(rawOpen(status,'wb'))
            file:write(row(published,published%2==0 and 128 or 9000));file:close()
        end
    end)
    for tick=0,1099 do
        local _,sample=actual:update(tick*.101,true)
        assert(sample and sample.seq==tick+1 and sample.commit==((tick+1)%2==0 and 128 or 9000),
            'real native-style rewrite must be visible immediately, including shrinking fields and sequence digit changes')
    end
    assert(actualOpens==1 and actual.resourceFile,'one actual Lua descriptor survives all synchronous publications')
    actual:close();assert(actualCloses==1)
end,debug.traceback)
io.open=rawOpen;os.remove(status);assert(actualOK,actualError)
print('PASS real FILE* resource stream: 1100 changing in-place publications through one unbuffered reader')

-- The loading reserve is distinct from both the old advisory and hard exit.
local packet,sequence='',0
local reserveOffset=0
io.open=function()return {read=function()return packet end,close=function()end}end
local reserveLogs={}
local reserve=M.new('reserve/',function(text)reserveLogs[#reserveLogs+1]=text end,function(_,symbol)
 if symbol=='zonefpv_resources_poll'then return function()end end
end)
local function reserveSample(now,commit,active,stale,ram)
 now=now+reserveOffset
 if not stale then sequence=sequence+1 end
 packet=string.format('ZFPVR11 %d %d %d 1 300000 720896',sequence,ram or 9000,commit)
 return reserve:update(now,active)
end
-- Replay the actual entry/3x loading collapse: 1301 -> 761 -> 359 MiB.
-- The new reserve starts before the old 768 MiB threshold, and leaving or
-- re-entering FPV cannot reset the pending native-unload cooldown.
reserveSample(0,1301,true,false,1940)
assert(reserve.sample.memoryFallback and reserve.level<2 and reserve.memoryFallbackSince==0)
reserveSample(.2,761,true);reserveSample(.4,359,true)
reserveSample(1,2400,false);assert(reserve.sample.memoryFallback,'ending FPV does not reset the loading reserve')
reserveSample(1.5,9000,false,false,0)
assert(reserve.sample.memoryFallback and M.level(reserve.sample)==0,
 'zero available physical RAM limits optional streaming but does not independently block FPV')
assert(reserve.sample.memoryFallbackReason=='physical RAM reserve')
for now=2,14.5,.5 do reserveSample(now,2400,now%1==0)end
assert(reserve.sample.memoryFallback,'ten seconds recovery cannot bypass the fifteen-second cross-flight cooldown')
reserveSample(15,2400,true);assert(reserve.sample.memoryFallback,
 'The earlier9000-to2400 drain must age out before projected2304 pays a fresh10s recovery dwell')
for now=15.5,25.5,.5 do reserveSample(now,2400,true)end
assert(not reserve.sample.memoryFallback and reserve.sample.projectedCommit>=2304)
reserveOffset=11 -- Keep the remaining independent boundary cases monotonic.
assert(reserveLogs[1]:find('RAM=1940',1,true)and reserveLogs[1]:find('commit=1301',1,true)
 and reserveLogs[1]:find('reason=commit reserve',1,true),'reserve transition records real physical and commit headroom')
-- Low positive physical balance is not an independent commit ceiling.
reserveSample(15.2,9000,true,false,255)
assert(not reserve.sample.memoryFallback and reserve.level<2)
-- Truly zero measured physical headroom still triggers optional restoration.
reserveSample(15.4,9000,true,false,0);assert(reserve.sample.memoryFallback)
for now=15.9,29.9,.5 do reserveSample(now,9000,false,false,243)end
assert(reserve.memoryRecoverySince~=nil and reserve.sample.memoryFallback,'real fallback keeps the fifteen-second cooldown')
reserveSample(30.5,9000,true,false,243);assert(not reserve.sample.memoryFallback,'strong commit and positive physical headroom recover without another768MiB gate')
-- Stale/failed publications and either intermediate watermark break recovery.
reserveSample(40.4,1535,true)
reserveSample(40.6,2400,true);assert(reserve.memoryRecoverySince==40.6+reserveOffset)
reserveSample(41.2,2400,true,true);assert(reserve.memoryRecoverySince==nil,'stale sequences break continuous recovery')
reserveSample(41.4,2400,true);assert(reserve.memoryRecoverySince==41.4+reserveOffset)
reserveSample(41.6,2303,true);assert(reserve.memoryRecoverySince==nil)
reserveSample(41.8,2400,true,false,767);assert(reserve.memoryRecoverySince==41.8+reserveOffset)
for now=42,55.5,.5 do reserveSample(now,2400,true,false,768)end
assert(not reserve.sample.memoryFallback,'stable known memory permits the original selected range again')
-- Boundary1536 is usable on an initially healthy reporter; it is not a
-- constant range cap and never changes the user's saved maximum5x.
local initiallyHealthy=M.new('reserve/',function()end,function(_,symbol)
 if symbol=='zonefpv_resources_poll'then return function()end end
end)
sequence=sequence+1;packet=string.format('ZFPVR11 %d 768 1536 1 300000 720896',sequence)
initiallyHealthy:update(0,true);assert(not initiallyHealthy.sample.memoryFallback)
io.open=rawOpen
print('PASS streaming reserve:1536MiB commit/zeroRAM or combinedphysical+weakcommit entry,2304MiB+positiveRAM fresh10s recovery and cross-flight15s cooldown; real1301/761/359 history, stale/intermediate resets, FPV rules unchanged')

-- CVar readback can finish while native streaming continues to consume
-- commit. Stable UObject high-water does not invalidate that Windows trend.
local trendPacket,trendSequence='',0
io.open=function()return {read=function()return trendPacket end,close=function()end}end
local trend=M.new('trend/',function()end,function(_,symbol)
 if symbol=='zonefpv_resources_poll'then return function()end end
end)
local function trendSample(now,commit,ram,stale)
 if not stale then trendSequence=trendSequence+1 end
 trendPacket=string.format('ZFPVR11 %d %d %d 1 524188 720896',trendSequence,ram or 4096,commit)
 trend:update(now,true);return trend.sample
end
for i=0,14 do trendSample(i*.5,4000-i*50)end
assert(trend.sample.commit==3300 and math.abs(trend.sample.commitDrainMBPerSecond-100)<.001
 and math.abs(trend.sample.projectedCommit-2300)<.001,'100MiB/s native commit drain must reserve the ten-second outstanding-load horizon')
assert(trend.level==0 and not trend.sample.memoryFallback,'projection is optional increase admission, not a new global hard stop or native-unload floor')
assert(#trend.commitHistory<=21)
for i=15,80 do trendSample(i*.5,3300)end
assert(trend.sample.projectedCommit==3300 and trend.sample.commitDrainMBPerSecond==0
 and #trend.commitHistory<=21,'stable recovered commit clears the forecast without unbounded history')
local observed=trend.sample.observed
trendSample(40.5,1000,4096,true)
assert(trend.sample.observed==observed,'stale native publications cannot advance a projected reserve')
trendSample(42,3000)
assert(trend.sample.projectedCommit==3000 and #trend.commitHistory==1,'a broken fresh-sample chain discards old allocation slopes')
for i=1,8 do trendSample(42+i*.5,3000,i%2==0 and 800 or 4096)end
assert(trend.sample.projectedCommit==3000 and trend.sample.commitDrainMBPerSecond==0,'physical cache fluctuations never fabricate commit demand')
io.open=rawOpen
print('PASS bounded native commit forecast:100MiB/s at stable UObject high-water, ten-second admission horizon, healthy plateau, stale/gapped reset and no physical-RAM extrapolation')

-- The installed 1913MiB advisory left an async-loading debt until the old
-- 1515MiB native fallback fourteen seconds later. A measured falling trend
-- below the existing 2304MiB recovery reserve must request unloading early.
local forecastPacket,forecastSequence='',0
io.open=function()return {read=function()return forecastPacket end,close=function()end}end
local function forecastGuard(log)
 return M.new('forecast/',log or function()end,function(_,symbol)
  if symbol=='zonefpv_resources_poll'then return function()end end
 end)
end
local function publishForecast(guard,now,commit,stale,ram)
 if not stale then forecastSequence=forecastSequence+1 end
 forecastPacket=string.format('ZFPVR11 %d %d %d 1 524188 720896',forecastSequence,ram or 9000,commit)
 guard:update(now,true);return guard.sample
end
local earlyLogs={}
local early=forecastGuard(function(text)earlyLogs[#earlyLogs+1]=text end)
for i=0,4 do publishForecast(early,i*.5,2313-i*100,false,482)end
assert(early.sample.commit==1913 and early.sample.memoryFallback
 and early.sample.memoryFallbackReason=='projected commit reserve'and early.memoryFallbackSince==2,
 'fresh200MiB/s drain at actual1913MiB must request native ranges before1536MiB')
assert(early.level<2 and early.sample.used==524188,'anticipatory optional rollback never changes the hard FPV guard or depends on UObject growth')
assert(earlyLogs[1]:find('commit=1913',1,true)and earlyLogs[1]:find('reason=projected commit reserve',1,true)
 and earlyLogs[1]:find('commit drain=200.0 MB/s',1,true),'early rollback records actual reserve and the quantified native trend')
-- Only the two native log endpoints are available, so interpolate them
-- explicitly rather than claiming an unrecorded half-second history:
-- 1913MiB at01:09:06.0486679 ->1515MiB at01:09:20.2759996.
local measuredFall=forecastGuard()
local earlyAt,earlyCommit
for i=0,28 do
 local now=i*.5
 local sample=publishForecast(measuredFall,now,math.floor(1913-398*now/14.2273317),false,482)
 if sample.memoryFallback then earlyAt=now;earlyCommit=sample.commit;break end
end
assert(earlyAt and earlyAt>=2 and earlyAt<5 and earlyCommit>M.STREAMING_RESERVE_MB
 and measuredFall.sample.memoryFallbackReason=='projected commit reserve',
 'interpolated measured1913-to1515MiB decline must request unloading roughly ten seconds before the old actual floor')
for now=2.5,16.5,.5 do publishForecast(early,now,2400)end
assert(early.sample.memoryFallback,'forecast rollback retains the same fifteen-second unload cooldown')
publishForecast(early,17,2400)
assert(not early.sample.memoryFallback,'existing fresh ten-second recovery and fifteen-second cooldown release forecast rollback')

local healthyForecast=forecastGuard()
for i=0,4 do publishForecast(healthyForecast,i*.5,5000-i*250)end
assert(healthyForecast.sample.commit==4000 and healthyForecast.sample.projectedCommit==0
 and not healthyForecast.sample.memoryFallback,'a bad transient projection with actual commit above2304MiB may only gate increases')

local brokenForecast=forecastGuard()
for i=0,3 do publishForecast(brokenForecast,i*.5,4000-i*500)end
publishForecast(brokenForecast,2,1000,true)
assert(brokenForecast.sample.commit==2500 and not brokenForecast.sample.memoryFallback,'stale pressure cannot create an early unload forecast')
publishForecast(brokenForecast,3,1913,false,482)
assert(brokenForecast.sample.projectedCommit==1913 and brokenForecast.sample.commitDrainMBPerSecond==0
 and not brokenForecast.sample.memoryFallback,'a broken fresh-publication history cannot trigger projected native fallback')
io.open=rawOpen
print('PASS anticipatory optional native rollback: actual1913MiB plus fresh200MiB/s drain, unchanged hard stop, quantified log, exact recovery/cooldown; healthy actual commit and stale/gapped trends cannot trigger it')

-- The d1887 run exhausted commit237MiB despite restoring native ranges only
-- after actual reserve2284MiB. These are deterministic forward-drain cases,
-- not an invented half-second history for that game run. A higher actual
-- reserve must not hide a sustained measured depletion forecast forever.
io.open=function()return {read=function()return forecastPacket end,close=function()end}end
local sustainedLogs={}
local sustained=forecastGuard(function(text)sustainedLogs[#sustainedLogs+1]=text end)
for i=0,7 do publishForecast(sustained,i*.5,5000-i*250)end
assert(sustained.sample.commit==3250 and sustained.sample.projectedCommit==0
 and not sustained.sample.memoryFallback,'a high-reserve forecast requires two fresh seconds of confirmation')
publishForecast(sustained,4,3000)
assert(sustained.sample.memoryFallback and sustained.sample.commit>M.STREAMING_RESUME_MB
 and sustained.sample.memoryFallbackReason=='sustained projected commit reserve',
 'sustained measured depletion must request native ranges while actual reserve still exceeds2304MiB')
assert(sustained.level<2 and M.level({commit=3000,known=true,used=524188,maximum=720896})==0,
 'forecast may reduce optional streaming, never exit FPV at healthy actual commit')
assert(sustainedLogs[1]:find('reason=sustained projected commit reserve',1,true))
local transient=forecastGuard()
for i=0,4 do publishForecast(transient,i*.5,5000-i*250)end
for i=5,14 do publishForecast(transient,i*.5,4000)end
assert(not transient.sample.memoryFallback,'a brief drop followed by a healthy plateau must not roll back native ranges')
local interrupted=forecastGuard()
for i=0,6 do publishForecast(interrupted,i*.5,5000-i*250)end
publishForecast(interrupted,3.5,3000,true)
assert(not interrupted.sample.memoryFallback and interrupted.streamingProjectedSince==nil,
 'stale publication breaks consecutive forecast confirmation')
publishForecast(interrupted,5,3000)
assert(not interrupted.sample.memoryFallback and interrupted.sample.commitDrainMBPerSecond==0,
 'gapped publication must build a fresh trend, never inherit the previous confirmation')
for now=4.5,18.5,.5 do publishForecast(sustained,now,4000)end
assert(sustained.sample.memoryFallback,'earlier forecast rollback retains the existing15second cooldown')
publishForecast(sustained,19,4000)
assert(not sustained.sample.memoryFallback,'fresh stable recovery and unchanged cooldown release earlier rollback')
io.open=rawOpen
print('PASS sustained high-reserve depletion restores native streaming early; transient/stale/gapped forecasts cannot confirm; global FPV thresholds and recovery unchanged')
