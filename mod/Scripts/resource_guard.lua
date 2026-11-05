local M={STREAMING_RESERVE_MB=1536,STREAMING_RESUME_MB=2304,STREAMING_RESUME_SECONDS=10,
    STREAMING_RAM_RESERVE_MB=256,STREAMING_RAM_RESUME_MB=768,STREAMING_COOLDOWN_SECONDS=15,
    STREAMING_TREND_SECONDS=10,STREAMING_TREND_MIN_SECONDS=2,
    STREAMING_FORECAST_CONFIRM_SECONDS=2,
    STREAMING_OBJECT_RESERVE=65536,STREAMING_OBJECT_ADMISSION=131072,
    STREAMING_OBJECT_SETTLE_SECONDS=2,STREAMING_OBJECT_QUIET_RATE=1024,
    STREAMING_OBJECT_FORECAST_CONFIRM_SECONDS=2,
    STREAMING_OBJECT_FORECAST_ROLLBACK_SPARE=262144,
    THERMAL_ALLOCATION_SLOT_RESERVE=32768}
function M.parse(text)
    if type(text)~='string' or #text>160 then return end
    local seq,ram,commit,known,used,max,reusable,state=text:match('^ZFPVR12 (%d+) (%d+) (%d+) ([01]) (%d+) (%d+) (%d+) (%d+)%s*$')
    local current=seq~=nil
    if not current then seq,ram,commit,known,used,max=text:match('^ZFPVR11 (%d+) (%d+) (%d+) ([01]) (%d+) (%d+)%s*$')end
    seq,ram,commit,used,max=tonumber(seq),tonumber(ram),tonumber(commit),tonumber(used),tonumber(max)
    if not seq or seq<1 or seq>2^53 or ram>2^40 or commit>2^40 or not max or used>max or max>32000000 then return end
    if known=='1' and max<65536 then return end
    local sample={seq=seq,ram=ram,commit=commit,known=known=='1',used=used,maximum=max}
    if current then
        reusable,state=tonumber(reusable),tonumber(state)
        if not reusable or reusable>used or not state or state>6 or state~=1 and reusable~=0 or known~='1'and state==1 then return end
        sample.reusable=reusable;sample.capacityState=state;sample.reusableKnown=state==1
    end
    return sample
end
function M.claimed(s)
    if not s then return 0 end
    local n=s.reusable
    if s.known==true and s.reusableKnown==true and s.capacityState==1 and type(n)=='number'and n==n
        and n>=0 and n%1==0 and type(s.used)=='number'and n<=s.used then return s.used-n end
    return s.used
end
function M.level(s)
    if not s then return 0 end
    -- Windows can reclaim cached/paged physical memory while commit still has
    -- ample headroom. Low available RAM alone must not block F8; optional
    -- range increases have their own physical and commit admission reserve.
    -- NumElements is an allocation high-water mark, not a live-object count.
    -- Near capacity even a single streaming batch can exhaust new indices.
    if s.commit<256 then return 2 end
    local used=M.claimed(s)
    if s.known and used>=s.maximum*.97 then return 2 end
    if s.commit<2048 or s.known and used>=s.maximum*.90 then return 1 end
    return 0
end
function M.thermalCapacity(s,allocation)
    if not s or s.known~=true or type(s.used)~='number'or type(s.maximum)~='number'
        or s.used<0 or s.used%1~=0 or s.maximum<65536 or s.maximum>32000000
        or s.maximum%1~=0 or s.used>s.maximum then return false,'resource_sample_unknown'end
    -- NumElements includes slots belonging to unloaded objects. The broad
    -- streaming80% policy must not strand a fixed, already loaded sensor at
    --84% with over112000 indices still available. Keep the unchanged97% hard
    -- barrier, and require a conservative absolute reserve before each of
    -- the three fixed asset loads or the compositor constructor. This is a
    -- capacity reserve, not a claim about an asset's dependency count.
    local used=M.claimed(s)
    if used>=s.maximum*.97 then return false,'uobject_high_water'end
    if allocation and s.maximum-used<M.THERMAL_ALLOCATION_SLOT_RESERVE then
        return false,'uobject_fixed_reserve'
    end
    return true
end
local function recovered(s)
    return s.commit>=3072 and (not s.known or M.claimed(s)<s.maximum*.85)
end
function M.streamingLimited(s)
    -- Leave the saved selection intact; restore native loading ranges until
    -- there is room for an increased streaming batch. Physical pressure can
    -- defer optional loading without becoming an FPV entry/exit condition.
    return not s or not s.known or s.commit<2048 or M.claimed(s)>=s.maximum*.80
        or type(s.ram)=='number'and s.ram<M.STREAMING_RAM_RESERVE_MB
end
local function reason(s)
    if s.commit<256 then return 'available system commit below 256 MB' end
    return 'UObject allocation high-water at 97% of capacity'
end
local function commitProjection(self,sample,now)
    -- A CVar readback does not show queued streaming allocations. Estimate
    -- their continuing commit demand over the existing ten-second settle
    -- interval, using at most 21 half-second observations. Physical available
    -- RAM is deliberately not extrapolated: Windows cache reclamation makes
    -- that short-term slope too noisy. A broken publication chain resets it.
    local previous=self.sample
    if not previous or now<=previous.observed or now-previous.observed>1 then
        self.commitHistory={};self.nextCommitHistory=nil
    end
    local history=self.commitHistory
    local drain=0
    local recentDrain,recentObserved
    for _,point in ipairs(history)do
        local elapsed=now-point.observed
        if elapsed>=M.STREAMING_TREND_MIN_SECONDS and elapsed<=M.STREAMING_TREND_SECONDS then
            drain=math.max(drain,(point.commit-sample.commit)/elapsed)
        end
        -- The ten-second peak still gates new loading. Destructive rollback
        -- above actual reserve additionally needs CURRENT demand: a finished
        -- burst followed by a tiny positive tail must not recycle its old peak.
        -- Use the youngest stored half-second observation, up to one second
        -- old, from the same bounded/fresh chain; no additional history.
        if elapsed>=.5 and elapsed<=1 and(not recentObserved or point.observed>recentObserved)then
            recentDrain=math.max(0,(point.commit-sample.commit)/elapsed)
            recentObserved=point.observed
        end
    end
    sample.recentCommitDrainKnown=recentDrain~=nil
    sample.recentCommitDrainMBPerSecond=recentDrain or 0
    sample.recentProjectedCommit=math.max(0,sample.commit-(recentDrain or 0)*M.STREAMING_TREND_SECONDS)
    sample.commitDrainMBPerSecond=drain
    sample.projectedCommit=math.max(0,sample.commit-drain*M.STREAMING_TREND_SECONDS)
    if not self.nextCommitHistory or now>=self.nextCommitHistory then
        if #history>=21 then table.remove(history,1)end
        history[#history+1]={observed=now,commit=sample.commit}
        self.nextCommitHistory=now+.5
    end
end
local function breakObjectObservation(self)
    self.objectHistory={};self.nextObjectHistory=nil;self.objectQuietSince=nil
    self.objectRecoverySince=nil;self.objectSoftRecoverySince=nil
    self.objectProjectedSince=nil;self.objectObservationBroken=true
end
local function objectProjection(self,sample,now)
    -- A completed WP provider is not a completed UObject allocation queue.
    -- Bound the history independently from commit: streaming may exhaust the
    -- fixed object array while system commit still has ten gigabytes free.
    local before=self.objectFallback==true
    -- Missing severity on an inherited active latch cannot certify that its
    -- earlier pressure was forecast-only. Keep that epoch conservative.
    if before and self.objectFallbackHard==nil then self.objectFallbackHard=true end
    local previous=self.sample
    local used=M.claimed(sample)
    local known=sample.known==true
    local qualification=sample.reusableKnown==true and 'qualified' or 'tail'
    local interrupted=self.objectObservationBroken or not previous or not known or previous.known~=true
        or now<=previous.observed or now-previous.observed>1
        or sample.maximum~=previous.maximum or qualification~=self.objectQualification
        or sample.used<previous.used
    local decreased=previous and used<M.claimed(previous)
    local reclaimed=not interrupted and decreased
        and sample.reusableKnown==true and sample.capacityState==1
        and previous.reusableKnown==true and previous.capacityState==1
    local broken=interrupted or decreased and not reclaimed
    if broken then breakObjectObservation(self)
    elseif reclaimed then
        -- A qualified net free-list gain is useful reclamation even when
        -- new raw slots were also allocated. The same capacity/qualification
        -- and nondecreasing high-water still bound this observation. Retire the old positive
        -- growth forecast without restarting a healthy quiet/recovery window.
        -- Recovery still needs its full dwell/cooldown and current/projected
        -- reserves; new growth or a real observation boundary resets it below.
        self.objectHistory={};self.nextObjectHistory=nil;self.objectProjectedSince=nil
    end
    self.objectObservationBroken=nil;self.objectQualification=qualification
    local history=self.objectHistory or {};self.objectHistory=history
    local growth=0
    if known then
        for _,point in ipairs(history)do
            local elapsed=now-point.observed
            if elapsed>=.5 and elapsed<=M.STREAMING_TREND_SECONDS then
                growth=math.max(growth,(used-point.used)/elapsed)
            end
        end
    end
    sample.objectBudgetKnown=known
    sample.objectGrowthSlotsPerSecond=growth
    sample.projectedObjects=used+growth*M.STREAMING_TREND_SECONDS
    local stepGrowth=not broken and previous and math.max(0,(used-M.claimed(previous))/(now-previous.observed)) or nil
    if known and stepGrowth and stepGrowth<=M.STREAMING_OBJECT_QUIET_RATE then
        self.objectQuietSince=self.objectQuietSince or previous.observed
    else self.objectQuietSince=nil end
    sample.objectSettled=known and self.objectQuietSince~=nil
        and now-self.objectQuietSince>=M.STREAMING_OBJECT_SETTLE_SECONDS
    self.objectRecoveryBlockReason=broken and 'observation boundary'
        or stepGrowth and stepGrowth>M.STREAMING_OBJECT_QUIET_RATE and 'claimed growth exceeds quiet rate'
        or not sample.objectSettled and 'quiet observation dwell' or 'healthy recovery dwell/cooldown'
    local spare=sample.maximum-used
    local projectedSpare=sample.maximum-sample.projectedObjects
    -- A short cell-construction burst can use reusable indices without
    -- approaching the fixed array's limit. Its peak half-second rate still
    -- stops NEW increases, but cannot by itself unload the current trees and
    -- teach a permanent smaller session ceiling with hundreds of thousands
    -- of slots actually available. Require continuing demand and a nearer
    -- actual reserve before acting on the ten-second extrapolation.
    local projectedLow=known and projectedSpare<M.STREAMING_OBJECT_RESERVE
    -- Keep an older peak for increase admission, but quiet current growth
    -- cannot confirm destructive rollback after a finite burst has ended.
    local growingNow=not broken and stepGrowth and stepGrowth>M.STREAMING_OBJECT_QUIET_RATE
    if projectedLow and growingNow then
        self.objectProjectedSince=self.objectProjectedSince or now
    else self.objectProjectedSince=nil end
    local confirmedForecast=projectedLow and self.objectProjectedSince~=nil
        and now-self.objectProjectedSince>=M.STREAMING_OBJECT_FORECAST_CONFIRM_SECONDS
    sample.objectForecastConfirmed=confirmedForecast==true
    local actualLow=known and spare<M.STREAMING_OBJECT_RESERVE
    local forecastLow=confirmedForecast and spare<M.STREAMING_OBJECT_FORECAST_ROLLBACK_SPARE
    if actualLow or forecastLow then
        self.objectRecoveryBlockReason=actualLow and 'actual object reserve' or 'sustained projected object reserve'
        if not before then
            self.objectFallbackSince=now
            self.objectPressureEpoch=(self.objectPressureEpoch or 0)+1
            self.objectFallbackHard=actualLow==true
        end
        -- A later forecast or observation gap must not downgrade an actual
        -- fixed-reserve emergency within the same recovery epoch.
        if actualLow then self.objectFallbackHard=true end
        self.objectFallbackReason=actualLow and 'actual object reserve' or 'sustained projected object reserve'
        self.objectFallback=true;self.objectRecoverySince=nil;self.objectSoftRecoverySince=nil
    elseif before then
        -- The same guard survives exit/reentry. Reclaimed indices, a GC
        -- counter drop, a missing sample or changed qualification cannot
        -- immediately fund another radius burst before unloading settles.
        local strongSoft=self.objectFallbackHard==false and known and not broken
            and sample.reusableKnown==true and sample.capacityState==1
            and spare>=M.STREAMING_OBJECT_FORECAST_ROLLBACK_SPARE
            and projectedSpare>=M.STREAMING_OBJECT_FORECAST_ROLLBACK_SPARE
        -- An explicit forecast-only epoch may finish a separate financial
        -- dwell while moving allocations exceed the strict quiet rate. It
        -- needs the stronger existing rollback margin throughout; no quiet
        -- receipt is fabricated and hard/unknown epochs keep the old path.
        if strongSoft then self.objectSoftRecoverySince=self.objectSoftRecoverySince or now
        else self.objectSoftRecoverySince=nil end
        if projectedSpare<M.STREAMING_OBJECT_ADMISSION then self.objectRecoveryBlockReason='projected object admission reserve'
        elseif strongSoft and not sample.objectSettled then self.objectRecoveryBlockReason='strong soft-budget recovery dwell/cooldown'end
        if known and not broken and sample.objectSettled and projectedSpare>=M.STREAMING_OBJECT_ADMISSION then
            self.objectRecoverySince=self.objectRecoverySince or now
        else self.objectRecoverySince=nil end
        local quietReady=self.objectRecoverySince and now-self.objectRecoverySince>=M.STREAMING_RESUME_SECONDS
        local budgetReady=self.objectSoftRecoverySince and now-self.objectSoftRecoverySince>=M.STREAMING_RESUME_SECONDS
        if (quietReady or budgetReady)and now-(self.objectFallbackSince or now)>=M.STREAMING_COOLDOWN_SECONDS then
            self.objectFallback=false;self.objectRecoverySince=nil;self.objectSoftRecoverySince=nil
            self.objectFallbackReason=nil;self.objectFallbackHard=nil
        end
    end
    sample.objectFallback=self.objectFallback==true
    sample.objectFallbackHard=sample.objectFallback and self.objectFallbackHard==true or false
    sample.objectFallbackReason=self.objectFallbackReason
    sample.objectPressureEpoch=self.objectPressureEpoch or 0
    sample.objectIncreaseLimited=known and (sample.objectFallback or projectedSpare<M.STREAMING_OBJECT_ADMISSION)
    if not self.nextObjectHistory or now>=self.nextObjectHistory then
        if #history>=21 then table.remove(history,1)end
        history[#history+1]={observed=now,used=used};self.nextObjectHistory=now+.5
    end
    return before~=sample.objectFallback
end
function M.new(root,log,loader)
    loader=loader or (package and package.loadlib)
    local g={next=0,lastSeq=0,level=0}
    local statusPath=root..'native-resources-status.txt'
    function g:close()
        local file=self.resourceFile;self.resourceFile=nil
        if file then pcall(function()file:close()end)end
    end
    local function readStatus(self)
        -- Old DLLs replace the status path atomically. Their readers must
        -- reopen every sample; a retained handle would follow the old inode.
        if not self.persistentIO then
            local ok,file=pcall(io.open,statusPath,'r')
            if not ok or not file then return end
            local readOK,text=pcall(function()return file:read(161)end)
            pcall(function()file:close()end)
            local sample=readOK and M.parse(text)
            if sample and sample.seq>self.lastSeq then return sample end
            return
        end
        -- The capability export proves the DLL writes synchronously through
        -- one stable file. No CRT read-ahead may outlive a native publication.
        -- A failed/stale read drops that handle and gets one bounded retry,
        -- recovering replacements without ever renewing an old sample.
        for _=1,2 do
            local file=self.resourceFile
            if not file then
                local ok,value=pcall(io.open,statusPath,'rb')
                if ok then file=value end
                if file then
                    self.resourceFile=file
                    local buffered,accepted=pcall(function()return file:setvbuf('no')end)
                    if not buffered or not accepted then self:close();file=nil end
                end
            end
            if file then
                local sought,offset=pcall(function()return file:seek('set',0)end)
                if sought and offset==0 then
                    local readOK,text=pcall(function()return file:read(161)end)
                    local sample=readOK and M.parse(text)
                    if sample and sample.seq>self.lastSeq then return sample end
                end
                self:close()
            end
        end
    end
    function g:update(now,active)
        if now<self.next then return self.level,self.sample end
        self.next=now+(active and .1 or .5)
        if not self.openAttempted then
            self.openAttempted=true
            if type(loader)=='function' then
                local ok,poll=pcall(loader,root..'ZoneFPVNative.dll','zonefpv_resources_poll')
                if ok then self.poll=poll end
                if type(self.poll)=='function'then
                    local available,capability=pcall(loader,root..'ZoneFPVNative.dll','zonefpv_resources_persistent_io')
                    self.persistentIO=available and type(capability)=='function'or false
                end
            end
            if type(self.poll)~='function' then self.poll=nil end
        end
        if not self.poll or not pcall(self.poll) then self.memoryRecoverySince=nil;self.streamingProjectedSince=nil;breakObjectObservation(self);self:close();return self.level,self.sample end
        local sample=readStatus(self)
        if not sample then self.memoryRecoverySince=nil;self.streamingProjectedSince=nil;breakObjectObservation(self);return self.level,self.sample end
        -- Distance budgeting must age the last successful native publication,
        -- rather than treating a cached sample as fresh on each flight tick.
        sample.observed=now
        commitProjection(self,sample,now)
        local objectChanged=objectProjection(self,sample,now)
        if objectChanged then
            log(string.format('%s claimed=%d; usable spare=%d; projected spare=%.1f; growth=%.1f slots/s; forecast horizon=%d s',
                sample.objectFallback and 'Streaming object reserve: native ranges requested; allocation recovery latched;'
                    or 'Streaming object reserve recovered: fresh settled loading permitted;',
                M.claimed(sample),sample.maximum-M.claimed(sample),sample.maximum-sample.projectedObjects,
                sample.objectGrowthSlotsPerSecond,M.STREAMING_TREND_SECONDS))
        end
        -- Radius readback does not prove asynchronously unloaded cells have
        -- released their allocations. Keep the optional-loading latch across
        -- flights, with both physical/commit recovery and a cooldown before
        -- another range burst. This never changes the user's saved slider or
        -- makes RAM alone an FPV entry/exit condition.
        local before=self.memoryFallback==true
        if before and self.memoryFallbackHard==nil then self.memoryFallbackHard=true end
        local previous=self.sample
        local memoryChain=sample.known==true and previous and previous.known==true
            and now>previous.observed and now-previous.observed<=1
        -- Available physical pages are not the process commit ceiling. A small
        -- positive physical balance can page/reclaim while commit has room;
        -- do not strand optional loading behind a second independent budget.
        -- Zero measured pages remains an emergency, and low physical+weak
        -- actual commit still requests native ranges before the commit floor.
        local lowRAM=type(sample.ram)=='number'and(sample.ram==0
            or sample.ram<M.STREAMING_RAM_RESERVE_MB and sample.commit<M.STREAMING_RESUME_MB)
        local lowCommit=sample.commit<M.STREAMING_RESERVE_MB
        -- Below the existing recovery reserve, queued allocations can cross
        -- the unload floor before a range reduction releases any memory.
        -- A fresh, positive measured trend may therefore request native
        -- ranges early. With healthy actual commit it only gates increases.
        local depletionForecast=sample.commitDrainMBPerSecond>0 and sample.projectedCommit<M.STREAMING_RESERVE_MB
        if self.sample and now-self.sample.observed>1 then self.streamingProjectedSince=nil end
        local fallingNow=self.sample and sample.commit<self.sample.commit
        local currentDepletion=sample.recentCommitDrainKnown==true
            and sample.recentCommitDrainMBPerSecond>0 and sample.recentProjectedCommit<M.STREAMING_RESERVE_MB
        if depletionForecast and currentDepletion and fallingNow then self.streamingProjectedSince=self.streamingProjectedSince or now
        else self.streamingProjectedSince=nil end
        -- Existing forecasts below2304MiB still restore native ranges at
        -- once. A continuing drain can also exhaust a higher actual reserve
        -- before asynchronous unloading takes effect. Require two seconds of
        -- uninterrupted fresh low forecasts before that earlier rollback;
        -- one transient prediction only gates increases. This is optional
        -- streaming policy, never a new global FPV entry/exit threshold.
        local confirmedForecast=depletionForecast and self.streamingProjectedSince
            and now-self.streamingProjectedSince>=M.STREAMING_FORECAST_CONFIRM_SECONDS
        sample.memoryForecastConfirmed=confirmedForecast==true
        local projectedLow=depletionForecast and (sample.commit<M.STREAMING_RESUME_MB or confirmedForecast)
        if lowCommit or lowRAM or projectedLow then
            if not before then
                self.memoryFallbackSince=now
                self.memoryPressureEpoch=(self.memoryPressureEpoch or 0)+1
                self.memoryFallbackHard=(lowCommit or lowRAM)==true
            end
            if lowCommit or lowRAM then self.memoryFallbackHard=true end
            self.memoryFallbackReason=lowCommit and 'commit reserve'or lowRAM and 'physical RAM reserve'
                or sample.commit>=M.STREAMING_RESUME_MB and 'sustained projected commit reserve'or 'projected commit reserve'
            self.memoryRecoveryBlockReason=self.memoryFallbackReason
            self.memoryFallback=true;self.memoryRecoverySince=nil
        elseif self.memoryFallback then
            local ramReady=type(sample.ram)~='number'or sample.ram>0
            self.memoryRecoveryBlockReason=not memoryChain and 'fresh known observation boundary'
                or not ramReady and 'zero physical RAM'
                or sample.commit<M.STREAMING_RESUME_MB and 'actual commit recovery reserve'
                or sample.projectedCommit<M.STREAMING_RESUME_MB and 'projected commit recovery reserve'
                or 'healthy recovery dwell/cooldown'
            if memoryChain and sample.commit>=M.STREAMING_RESUME_MB and ramReady
                and sample.projectedCommit>=M.STREAMING_RESUME_MB then
                self.memoryRecoverySince=self.memoryRecoverySince or now
                if now-self.memoryRecoverySince>=M.STREAMING_RESUME_SECONDS
                    and now-(self.memoryFallbackSince or now)>=M.STREAMING_COOLDOWN_SECONDS then
                    self.memoryFallback=false;self.memoryRecoverySince=nil;self.memoryFallbackReason=nil;self.memoryFallbackHard=nil
                end
            else self.memoryRecoverySince=nil end
        end
        sample.memoryFallback=self.memoryFallback==true
        sample.memoryFallbackHard=sample.memoryFallback and self.memoryFallbackHard==true or false
        sample.memoryPressureEpoch=self.memoryPressureEpoch or 0
        sample.memoryFallbackReason=self.memoryFallbackReason
        if before~=sample.memoryFallback then
            log(string.format('%s RAM=%d MB; commit=%d MB%s; projected commit=%.1f MB; commit drain=%.1f MB/s; forecast horizon=%d s',
                sample.memoryFallback and 'Streaming reserve: native ranges requested; selected distance retained;'
                    or 'Streaming reserve recovered: gradual selected range permitted;',
                sample.ram,sample.commit,sample.memoryFallback and '; reason='..self.memoryFallbackReason or '',
                sample.projectedCommit,sample.commitDrainMBPerSecond,M.STREAMING_TREND_SECONDS))
        end
        -- At most one waiting line per five seconds per active latch. These
        -- are scalar recovery gates, never cell/GPU completion diagnostics.
        if sample.objectFallback then
            if not self.nextObjectRecoveryLog then self.nextObjectRecoveryLog=now+5 end
            if now>=self.nextObjectRecoveryLog then
                self.nextObjectRecoveryLog=now+5
                log(string.format('Streaming object recovery waiting: epoch=%d; hard=%s; reason=%s; high_water=%d; reusable=%d; claimed=%d; usable spare=%d; projected spare=%.1f; growth=%.1f slots/s; quiet_s=%.1f; recovery_s=%.1f; budget_recovery_s=%.1f',
                    sample.objectPressureEpoch,tostring(sample.objectFallbackHard),self.objectRecoveryBlockReason or 'observation unavailable',
                    sample.used,sample.reusable or 0,M.claimed(sample),sample.maximum-M.claimed(sample),sample.maximum-sample.projectedObjects,
                    sample.objectGrowthSlotsPerSecond,self.objectQuietSince and now-self.objectQuietSince or 0,self.objectRecoverySince and now-self.objectRecoverySince or 0,
                    self.objectSoftRecoverySince and now-self.objectSoftRecoverySince or 0))
            end
        else self.nextObjectRecoveryLog=nil end
        if sample.memoryFallback then
            if not self.nextMemoryRecoveryLog then self.nextMemoryRecoveryLog=now+5 end
            if now>=self.nextMemoryRecoveryLog then
                self.nextMemoryRecoveryLog=now+5
                log(string.format('Streaming memory recovery waiting: epoch=%d; hard=%s; reason=%s; RAM=%d MB; commit=%d MB; projected commit=%.1f MB; drain=%.1f MB/s; recovery_s=%.1f',
                    sample.memoryPressureEpoch,tostring(sample.memoryFallbackHard),self.memoryRecoveryBlockReason or 'observation unavailable',
                    sample.ram,sample.commit,sample.projectedCommit,sample.commitDrainMBPerSecond,self.memoryRecoverySince and now-self.memoryRecoverySince or 0))
            end
        else self.nextMemoryRecoveryLog=nil end
        self.lastSeq=sample.seq;self.sample=sample
        if M.streamingLimited(sample) then self.streamingLimited=true
        elseif self.streamingLimited~=true or sample.commit>=3072 and M.claimed(sample)<sample.maximum*.75 then
            self.streamingLimited=false
        end
        if sample.capacityState and self.capacityState~=sample.capacityState then
            self.capacityState=sample.capacityState
            log(string.format('Object capacity: qualified=%s state=%d high_water=%d reusable=%d claimed=%d usable_spare=%d',
                tostring(sample.reusableKnown==true),sample.capacityState,sample.used,sample.reusable or 0,M.claimed(sample),sample.maximum-M.claimed(sample)))
        end
        local wanted=M.level(sample)
        local level=self.level
        if wanted==2 then
            level=2;self.reason=reason(sample);self.pressureSince=nil;self.recoverySince=nil
        elseif self.level==2 then
            -- The entry block needs its own small recovery band. Keeping it
            -- until 3 GB recovered stranded F8 at 734 MB despite tiny sensors.
            if sample.commit>=512 then level=1;self.reason=nil;self.recoverySince=nil end
        elseif self.level>0 then
            self.pressureSince=nil
            if recovered(sample) then
                self.recoverySince=self.recoverySince or now
                if now-self.recoverySince>=5 then level=0;self.recoverySince=nil end
            else self.recoverySince=nil end
        elseif wanted==1 then
            self.pressureSince=self.pressureSince or now
            if now-self.pressureSince>=2 then level=1;self.pressureSince=nil end
        else self.pressureSince=nil;self.recoverySince=nil end
        if level~=self.level then
            log(string.format('Resource guard: level=%d RAM free=%d MB commit free=%d MB object high-water=%d/%d',level,sample.ram,sample.commit,sample.used,sample.maximum))
        end
        self.level=level;return level,sample
    end
    return g
end
return M
