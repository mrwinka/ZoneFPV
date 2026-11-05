local journal=dofile('mod/Scripts/flight_journal.lua')
local function filesystem()
    local fs={files={},opens=0,writes=0,flushes=0,closes=0,events={}}
    fs.open=function(path,mode)
        fs.opens=fs.opens+1;assert(mode=='wb')
        if fs.failOpen then return nil,'unavailable'end
        fs.files[path]=''
        local handle={path=path,closed=false}
        function handle:write(text)
            assert(not self.closed);fs.writes=fs.writes+1
            fs.events[#fs.events+1]={time=fs.time or 0,bytes=#text}
            if fs.failWrite then return nil,'disk full'end
            fs.files[self.path]=fs.files[self.path]..text;return self
        end
        function handle:flush()
            assert(not self.closed);fs.flushes=fs.flushes+1
            return not fs.failFlush
        end
        function handle:close()assert(not self.closed);self.closed=true;fs.closes=fs.closes+1;return not fs.failClose end
        return handle
    end
    return fs
end
local owner,epoch={},{}
local fs=filesystem();local off=journal.new('mock/',nil,owner,epoch,{io=fs})
for _=1,1000 do off:update(.1,{speed=4},owner,epoch)end
assert(off:finish('completed',owner,epoch)and fs.opens==0 and fs.writes==0 and off.totalSamples==0)

fs=filesystem()
local j=journal.new('mock/',{enabled=true,sampleHz=2,flushSeconds=5},owner,epoch,{io=fs})
local prefs='PRIVATE_PASSWORD_OR_PREFERENCES'
for frame=1,1200 do
    fs.time=frame/120
    j:update(1/120,{x=1,y=2,z=3,speed=10,batteryPercent=90,controlLost=frame>=120 and frame<180,
        videoLost=frame>=100 and frame<200,windSpeed=3,preferences=prefs,privateToken=prefs},owner,epoch)
    if frame<600 then assert(fs.opens==0 and fs.writes==0,'no per-frame or premature disk I/O')end
end
assert(j.totalSamples==20 and fs.writes==2 and fs.opens==1 and fs.flushes==2)
assert(j.controlLosses==1 and j.videoLosses==1)
local snapshot=j:snapshot();assert(#snapshot.samples==20 and snapshot.samples[1].x==1)
snapshot.samples[1].x=999;assert(j:snapshot().samples[1].x==1,'ring snapshots may not mutate retained telemetry')
local elapsed,writes,samples=j.elapsed,fs.writes,j.totalSamples
assert(not j:update(1,{speed=1000},{},epoch));assert(not j:update(1,{},owner,{}))
assert(not j:finish('epoch',owner,{}))
assert(j.elapsed==elapsed and j.totalSamples==samples and fs.writes==writes,'stale epoch may neither advance nor write')
assert(j:finish(prefs,owner,epoch));assert(fs.writes==3 and fs.closes==1 and fs.flushes==3)
assert(not j:finish('completed',owner,epoch)and fs.writes==3,'finishing twice cannot repeat disk writes')
for _,text in pairs(fs.files)do
    assert(not text:find(prefs,1,true)and not text:find('preferences',1,true))
    assert(text:find('# summary reason=other',1,true)and text:find('control_losses=1',1,true))
end
assert(fs.events[1].time>=5 and fs.events[2].time>=10)

fs=filesystem()
j=journal.new('mock/',{enabled=true,sampleHz=5,flushSeconds=30,maxSamples=32,maxBytes=16384,maxFiles=2},owner,epoch,{io=fs})
for frame=1,5000 do
    fs.time=frame*.2
    j:update(.2,{x=frame,y=frame,z=frame,speed=frame,batteryV=25,batteryA=50,batteryPercent=80,
        rollRate=2,pitchRate=3,yawRate=4,controlRSSI=70,videoRSSI=60,motorLoad=.8,headroom=.2,
        correctionPowerW=100,damage=.2},owner,epoch)
    assert(j.ringSize<=32 and j.pendingSize<=32)
end
assert(j.totalSamples==5000 and j.pendingDropped>0 and fs.opens>2)
local tail=j:snapshot().samples
assert(#tail==32 and tail[1].x==4969 and tail[32].x==5000,'ring must retain the latest ordered samples')
local beforeFinish=fs.writes
assert(j:finish('completed',owner,epoch))
assert(fs.writes-beforeFinish<=journal.finishBatches*2+1,'finish I/O has a separate hard bounded budget')
local files=0
for path,text in pairs(fs.files)do
    files=files+1;assert(path:match('^mock/flight%-journal%-0[12]%.csv$'))
    assert(#text<=16384 and text:find('# summary',1,true),'every rotated file stays capped and has totals')
end
assert(files==2 and fs.closes==fs.opens,'fixed rotation names and all private handles must close')

-- Extreme/invalid values cannot cause a catch-up loop or leak arbitrary text.
fs=filesystem();j=journal.new('mock/',{enabled=true,sampleHz=100,flushSeconds=0,maxSamples=0,maxBytes=1,maxFiles=99},owner,epoch,{io=fs})
assert(j.settings.sampleHz==5 and j.settings.flushSeconds==2 and j.settings.maxSamples==32
    and j.settings.maxBytes==16384 and j.settings.maxFiles==5)
j:update(1e9,{speed=math.huge,x=0/0,private=prefs},owner,epoch)
assert(j.elapsed==1 and j.totalSamples==1 and fs.writes==0)
j:update(-100,{},owner,epoch);assert(j.elapsed==1 and j.totalSamples==1)
j:cancel();assert(j.closed and fs.writes==0)

for _,failure in ipairs({'failOpen','failWrite','failFlush','failClose'})do
    fs=filesystem();fs[failure]=true
    j=journal.new('mock/',{enabled=true,flushSeconds=2},owner,epoch,{io=fs})
    for _=1,40 do j:update(.1,{speed=1},owner,epoch)end
    if failure=='failClose'then assert(not j:finish('completed',owner,epoch))else
        assert(j.failed);local attempts=fs.opens+fs.writes+fs.flushes+fs.closes
        for _=1,1000 do j:update(.1,{speed=1},owner,epoch)end
        assert(fs.opens+fs.writes+fs.flushes+fs.closes==attempts,'persistent I/O failures must not retry every frame')
        assert(not j:finish('completed',owner,epoch))
    end
    assert(j.closed and j.ringSize<=j.settings.maxSamples)
end
print('PASS opt-in flight journal: sample/flush cadence, same-epoch authority, ordered bounded ring, fixed capped rotation, totals/privacy allowlist, finite shutdown budget and latched I/O failures')
