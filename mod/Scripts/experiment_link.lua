-- Opt-in independent simulated control/video channels. Pure Lua state only;
-- a recovered channel never authorizes any engine access on another epoch.
local M={lossConfirm=.05,recoverRSSI=8}
local function finite(v)return type(v)=='number'and v==v and math.abs(v)<math.huge end
local function bounded(v,a,b,d)return finite(v)and math.max(a,math.min(b,v))or d end
local function token(v)return type(v)=='table'or type(v)=='string'and #v>0 and #v<=64 or finite(v)end
function M.defaults()
    return {enabled=false,controlRangeScale=1.25,videoRangeScale=1,controlDropEvery=0,controlDropFor=.12,
        videoDropEvery=0,videoDropFor=.3,recoverSeconds=.25}
end
function M.normalize(settings)
    local s=type(settings)=='table'and settings or {}
    local function period(v)local p=bounded(v,0,120,0);return p>0 and math.max(2,p)or 0 end
    return {enabled=s.enabled==true,controlRangeScale=bounded(s.controlRangeScale,.5,3,1.25),
        videoRangeScale=bounded(s.videoRangeScale,.25,3,1),controlDropEvery=period(s.controlDropEvery),
        videoDropEvery=period(s.videoDropEvery),controlDropFor=bounded(s.controlDropFor,.02,2,.12),
        videoDropFor=bounded(s.videoDropFor,.02,3,.3),recoverSeconds=bounded(s.recoverSeconds,.05,3,.25)}
end
function M.new(settings,session,epoch)
    local cfg=M.normalize(settings)
    assert(type(session)=='table'and token(epoch),'Experimental link requires a session and explicit epoch token')
    local self={enabled=cfg.enabled,settings=cfg,elapsed=0,owner=session,epoch=epoch,closed=false,
        control={rssi=100,lost=false,badSeconds=0,goodSeconds=0,losses=0,recoveries=0},
        video={rssi=100,lost=false,badSeconds=0,goodSeconds=0,losses=0,recoveries=0}}
    function self:current(owner,currentEpoch)return not self.closed and owner==self.owner and currentEpoch==self.epoch end
    function self:configure(settings,owner,currentEpoch)
        if not self:current(owner,currentEpoch)then return false,'stale epoch'end
        cfg=M.normalize(settings);self.settings=cfg;self.enabled=cfg.enabled;return true
    end
    function self:update(dt,readings,owner,currentEpoch)
        if not self:current(owner,currentEpoch)then return nil,'stale epoch'end
        dt=bounded(dt,0,1,0);self.elapsed=self.elapsed+dt
        readings=type(readings)=='table'and readings or {}
        for _,name in ipairs({'control','video'})do
            local channel=self[name]
            local period=cfg[name..'DropEvery'];local duration=cfg[name..'DropFor']
            -- Explicit test impairments start only after the first full period.
            -- Duration is bounded below the period to permit real recovery.
            local burst=self.enabled and period>0 and self.elapsed>=period
                and self.elapsed%period<math.min(duration,period*.45)
            local quality=self.enabled and bounded(readings[name..'RSSI'],0,100,100)or 100
            if burst or self.enabled and readings[name..'Blocked']==true then quality=0 end
            channel.rssi=quality
            if not self.enabled then
                channel.lost=false;channel.badSeconds=0;channel.goodSeconds=0
            elseif channel.lost then
                channel.badSeconds=0
                channel.goodSeconds=quality>=M.recoverRSSI and channel.goodSeconds+dt or 0
                if channel.goodSeconds+1e-12>=cfg.recoverSeconds then
                    channel.lost=false;channel.goodSeconds=0;channel.recoveries=channel.recoveries+1
                end
            else
                channel.goodSeconds=0
                channel.badSeconds=quality<=0 and channel.badSeconds+dt or 0
                if channel.badSeconds+1e-12>=M.lossConfirm then
                    channel.lost=true;channel.badSeconds=0;channel.losses=channel.losses+1
                end
            end
        end
        return {enabled=self.enabled,controlRSSI=self.control.rssi,videoRSSI=self.video.rssi,
            controlLost=self.control.lost,videoLost=self.video.lost,
            controlAvailable=not self.control.lost,videoAvailable=not self.video.lost,
            elapsed=self.elapsed,controlLosses=self.control.losses,videoLosses=self.video.losses,
            controlRecoveries=self.control.recoveries,videoRecoveries=self.video.recoveries}
    end
    function self:close(owner,currentEpoch)
        if not self:current(owner,currentEpoch)then return false,'stale epoch'end
        self.closed=true;return true
    end
    return self
end
return M
