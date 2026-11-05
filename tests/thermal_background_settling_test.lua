-- Actual Backend/Port/Lease scheduling, with injected native endpoints.
local original=dofile
if ZONEFPV_TEST_BACKEND_BEFORE then
    dofile=function(path)
        if path:match('thermal_backend%.lua$')then
            local file=assert(io.open(ZONEFPV_TEST_BACKEND_BEFORE,'rb'))
            local source=file:read('a');file:close()
            return assert(load(source,'@mod/Scripts/thermal_backend.lua','t',_G))()
        end
        return original(path)
    end
end
ZONEFPV_THERMAL_BACKEND_FIXTURE_ONLY=true
local B=dofile('tools/thermal-material/prototype/thermal_backend_test.lua')
ZONEFPV_THERMAL_BACKEND_FIXTURE_ONLY=nil;dofile=original
local count=0
local function check(v,m)assert(v,m or'check failed')end
local function fixture(background,foreground)
    local f=B.fixture(true,true)
    f.ready.componentFieldsBatch=true;f.ready.componentRenderRefresh=true;f.active()
    for index=1,background do
        local row=f.record(1,'background-root');local record=f.discovery(row);record.nativeBackground=true
        check(f.backend:offerComponent(record,'clothing',15000^2))
    end
    for index=1,foreground do
        local row=f.record(1,'foreground-root')
        check(f.backend:offerComponent(f.discovery(row),'clothing',1))
    end
    return f
end
local function step(f,frame)
    local status=f.backend:status()
    check(f.backend:setAreaPreparing(status.foregroundPendingRecords>0 or status.foregroundSettling>0))
    f.step(frame/30)
    return f.backend:status()
end
for _,background in ipairs({0,1,64})do for foreground=1,3 do
    local f=fixture(background,foreground)
    local done=false
    for frame=1,900 do
        local status=step(f,frame)
        if status.assignedSlots==foreground+background and status.foregroundSettling==0
            and status.pendingRecords==0 and not status.logicalPhasePending then done=true;break end
    end
    local status=f.backend:status()
    check(done,'initial foreground settling cannot wait for blocked background admission: FG='..foreground..' BG='..background)
    check(status.captureCalls==foreground+background and status.componentCleanupDebt==0,'all existing captures close without recapture/debt')
    check(f.backend:stop('liveness case complete'))
    for frame=901,1800 do f.step(frame/30);if f.backend:status().cleanupAcknowledged then break end end
    status=f.backend:status();check(status.cleanupAcknowledged and not status.detachedAcknowledged and status.componentCleanupDebt==0)
    count=count+1;print('PASS initial settling FG='..foreground..' BG='..background..' drains and exact stop closes')
end end
-- Eligible foreground still earns the existing four-admission preference.
do
    local f=fixture(0,8);local firstRefreshAdmissions
    for frame=1,400 do
        local status=step(f,frame)
        if status.renderRefreshes>0 then firstRefreshAdmissions=status.captureCalls;break end
    end
    check(firstRefreshAdmissions and firstRefreshAdmissions>=4,'eligible fresh foreground keeps its four-admission share')
    count=count+1;print('PASS eligible foreground preserves four-admission refresh fairness')
end
-- An ordinary background lane is eligible once no foreground work is waiting.
do
    local f=fixture(8,0);local done=false
    for frame=1,400 do local status=step(f,frame);if status.assignedSlots==8 and not status.logicalPhasePending then done=true;break end end
    check(done,'ordinary background admission remains live');count=count+1
    print('PASS background-only admission remains live')
end
print('PASS all '..count..' settling/background liveness and cleanup contracts; injected native only')
