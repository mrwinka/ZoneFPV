-- Opt-in bounded flight telemetry. No engine calls or arbitrary table dumps.
-- update samples at a limited cadence and writes one bounded batch only when
-- the flush timer expires. finish has a separate four-batch shutdown budget.
local M={batchBytes=8192,finishBatches=4,summaryReserve=1024}
local cursors={}
local fields={'x','y','z','speed','thrust','rollRate','pitchRate','yawRate','batteryV','batteryA',
    'batteryPercent','controlRSSI','videoRSSI','controlLost','videoLost','windSpeed','motorLoad',
    'headroom','correctionPowerW','damage'}
local reasons={completed=true,cancelled=true,reset=true,lost=true,destroyed=true,epoch=true,
    disabled=true,error=true,abandoned=true,segment=true}
local function finite(v)return type(v)=='number'and v==v and math.abs(v)<math.huge end
local function bounded(v,a,b,d)return finite(v)and math.max(a,math.min(b,v))or d end
local function integer(v,a,b,d)return math.floor(bounded(v,a,b,d))end
local function token(v)return type(v)=='table'or type(v)=='string'and #v>0 and #v<=64 or finite(v)end
function M.defaults()
    return {enabled=false,sampleHz=2,flushSeconds=5,maxSamples=512,maxBytes=262144,maxFiles=3}
end
function M.normalize(settings)
    local s=type(settings)=='table'and settings or {}
    return {enabled=s.enabled==true,sampleHz=bounded(s.sampleHz,.5,5,2),flushSeconds=bounded(s.flushSeconds,2,30,5),
        maxSamples=integer(s.maxSamples,32,2048,512),maxBytes=integer(s.maxBytes,16384,1048576,262144),
        maxFiles=integer(s.maxFiles,1,5,3)}
end
local function numeric(data,key)
    local v=type(data)=='table'and rawget(data,key)
    if type(v)=='boolean'then return v and 1 or 0 end
    return bounded(v,-1e9,1e9,0)
end
function M.new(root,settings,session,epoch,options)
    local cfg=M.normalize(settings)
    assert(type(root)=='string'and #root>0 and #root<=2048 and not root:find('\0',1,true),'Invalid journal directory')
    assert(type(session)=='table'and token(epoch),'Flight journal requires a session and explicit epoch token')
    options=options or {}
    local self={enabled=cfg.enabled,settings=cfg,owner=session,epoch=epoch,closed=false,elapsed=0,
        nextSample=0,nextFlush=cfg.flushSeconds,totalSamples=0,ring={},ringHead=1,ringSize=0,
        pending={},pendingHead=1,pendingSize=0,pendingDropped=0,filesOpened=0,writeCalls=0,bytesWritten=0,
        controlLosses=0,videoLosses=0,controlLostSeconds=0,videoLostSeconds=0,maxSpeed=0,maxWind=0,
        maxDamage=0,minBattery=100,failed=false,io=options.io or io,fileBytes=0}
    local separator=root:match('[/\\]$')and ''or '/'
    local header='# ZoneFPV flight journal v1; SI units; bounded sampled telemetry\nkind,t,'..table.concat(fields,',')..'\n'
    local function dropPending()
        self.pending[self.pendingHead]=nil;self.pendingHead=self.pendingHead%cfg.maxSamples+1
        self.pendingSize=self.pendingSize-1
    end
    local function fail()
        self.failed=true
        if self.handle then pcall(self.handle.close,self.handle);self.handle=nil end
        return false
    end
    local function openFile()
        if self.failed then return false end
        if self.handle then return true end
        cursors[cfg.maxFiles]=(cursors[cfg.maxFiles]or 0)%cfg.maxFiles+1
        local path=root..separator..string.format('flight-journal-%02d.csv',cursors[cfg.maxFiles])
        local ok,handle=pcall(self.io.open,path,'wb')
        if not ok or not handle then return fail()end
        self.handle=handle;self.fileBytes=0;self.headerPending=header;self.filesOpened=self.filesOpened+1
        return true
    end
    local function writeData(text)
        if self.failed or not self.handle then return false end
        local blob=(self.headerPending or '')..text
        if self.fileBytes+#blob>cfg.maxBytes then return fail()end
        self.writeCalls=self.writeCalls+1
        local ok,wrote=pcall(self.handle.write,self.handle,blob)
        if not ok or not wrote then return fail()end
        if self.handle.flush then
            local flushed,result=pcall(self.handle.flush,self.handle)
            if not flushed or not result then return fail()end
        end
        self.headerPending=nil;self.fileBytes=self.fileBytes+#blob;self.bytesWritten=self.bytesWritten+#blob
        return true
    end
    local function summary(reason)
        reason=reasons[reason]and reason or 'other'
        return string.format('# summary reason=%s seconds=%.3f samples=%d retained=%d dropped=%d control_losses=%d video_losses=%d control_lost_s=%.3f video_lost_s=%.3f max_speed=%.4g max_wind=%.4g min_battery=%.4g max_damage=%.4g\n',
            reason,self.elapsed,self.totalSamples,self.ringSize,self.pendingDropped,self.controlLosses,self.videoLosses,
            self.controlLostSeconds,self.videoLostSeconds,self.maxSpeed,self.maxWind,self.minBattery,self.maxDamage)
    end
    local function endFile(reason)
        if not self.handle then return not self.failed end
        local text=summary(reason)
        assert(#text<=M.summaryReserve,'Journal summary exceeded its reserved budget')
        if not writeData(text)then return false end
        local handle=self.handle;self.handle=nil
        local ok,closed=pcall(handle.close,handle)
        if not ok or not closed then self.failed=true;return false end
        return true
    end
    local function flush()
        if self.pendingSize==0 or self.failed then return false end
        if not openFile()then return false end
        local available=cfg.maxBytes-M.summaryReserve-self.fileBytes-#(self.headerPending or '')
        local first=self.pending[self.pendingHead]
        if #first>available then
            if not endFile('segment')or not openFile()then return false end
            available=cfg.maxBytes-M.summaryReserve-#header
        end
        local chunks,count,bytes={},0,0
        for offset=0,self.pendingSize-1 do
            local text=self.pending[(self.pendingHead+offset-1)%cfg.maxSamples+1]
            if bytes+#text>math.min(M.batchBytes,available)then break end
            count=count+1;chunks[count]=text;bytes=bytes+#text
        end
        if count==0 then return false end
        if not writeData(table.concat(chunks))then return false end
        for _=1,count do dropPending()end
        return true
    end
    function self:current(owner,currentEpoch)return not self.closed and owner==self.owner and currentEpoch==self.epoch end
    function self:update(dt,data,owner,currentEpoch)
        if not self:current(owner,currentEpoch)then return false,'stale epoch'end
        if not self.enabled then return false,'disabled'end
        dt=bounded(dt,0,1,0);self.elapsed=self.elapsed+dt
        local control=numeric(data,'controlLost')~=0;local video=numeric(data,'videoLost')~=0
        if control and not self.previousControlLost then self.controlLosses=self.controlLosses+1 end
        if video and not self.previousVideoLost then self.videoLosses=self.videoLosses+1 end
        self.previousControlLost=control;self.previousVideoLost=video
        self.controlLostSeconds=self.controlLostSeconds+(control and dt or 0)
        self.videoLostSeconds=self.videoLostSeconds+(video and dt or 0)
        self.maxSpeed=math.max(self.maxSpeed,numeric(data,'speed'));self.maxWind=math.max(self.maxWind,numeric(data,'windSpeed'))
        self.maxDamage=math.max(self.maxDamage,numeric(data,'damage'))
        local percent=type(data)=='table'and rawget(data,'batteryPercent')
        if finite(percent)then self.minBattery=math.min(self.minBattery,math.max(0,math.min(100,percent)))end
        local sampled=false
        if self.elapsed+1e-12>=self.nextSample then
            self.nextSample=self.elapsed+1/cfg.sampleHz
            local row={t=self.elapsed};local values={'sample',string.format('%.3f',self.elapsed)}
            for _,key in ipairs(fields)do local value=numeric(data,key);row[key]=value;values[#values+1]=string.format('%.5g',value)end
            local index=(self.ringHead+self.ringSize-1)%cfg.maxSamples+1
            if self.ringSize==cfg.maxSamples then self.ringHead=self.ringHead%cfg.maxSamples+1 else self.ringSize=self.ringSize+1 end
            self.ring[index]=row;self.totalSamples=self.totalSamples+1;sampled=true
            if self.pendingSize==cfg.maxSamples then dropPending();self.pendingDropped=self.pendingDropped+1 end
            self.pending[(self.pendingHead+self.pendingSize-1)%cfg.maxSamples+1]=table.concat(values,',')..'\n'
            self.pendingSize=self.pendingSize+1
        end
        if self.elapsed+1e-12>=self.nextFlush then
            self.nextFlush=self.elapsed+cfg.flushSeconds
            flush()
        end
        return sampled,self.failed and 'write_failed'or 'ready'
    end
    function self:snapshot()
        local rows={}
        for offset=0,self.ringSize-1 do
            local source=self.ring[(self.ringHead+offset-1)%cfg.maxSamples+1];local copy={}
            for key,value in pairs(source)do copy[key]=value end
            rows[#rows+1]=copy
        end
        return {samples=rows,totalSamples=self.totalSamples,pending=self.pendingSize,dropped=self.pendingDropped,
            elapsed=self.elapsed,controlLosses=self.controlLosses,videoLosses=self.videoLosses,
            writeCalls=self.writeCalls,bytesWritten=self.bytesWritten,filesOpened=self.filesOpened,failed=self.failed,closed=self.closed}
    end
    function self:finish(reason,owner,currentEpoch)
        if not self:current(owner,currentEpoch)then return false,'stale epoch'end
        if self.enabled and not self.failed then
            for _=1,M.finishBatches do if self.pendingSize==0 or not flush()then break end end
            self.pendingDropped=self.pendingDropped+self.pendingSize
            self.pending={};self.pendingSize=0
            if openFile()then endFile(reason)end
        end
        self.closed=true;self.pending={};self.pendingSize=0
        return not self.failed,self.failed and 'write_failed'or 'closed'
    end
    function self:cancel()
        -- Context abandonment needs no engine access and never flushes pending
        -- samples. Close only our own file handle; do not query old owners.
        if self.handle then pcall(self.handle.close,self.handle);self.handle=nil end
        self.closed=true;self.pending={};self.pendingSize=0
    end
    return self
end
return M
