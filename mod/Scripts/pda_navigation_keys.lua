-- Keyboard navigation has its own exchange, independent of joystick state.
-- The duplicated sequence rejects partial writes; epoch time rejects old files
-- after startup, and the local lease rejects a writer that stops updating.
local M={}
local maxInteger=1000000000000000
local leaseSeconds=.25
local epochToleranceSeconds=2
local function finiteNumber(value)
    return type(value)=='number'and value==value and math.abs(value)<=maxInteger
end
local function packet(line)
    if type(line)~='string'then return nil end
    local values={}
    for token in line:gmatch('%S+')do
        if #values==13 or not token:match('^%d+$')then return nil end
        local value=tonumber(token)
        if not finiteNumber(value)or value%1~=0 then return nil end
        values[#values+1]=value
    end
    local version=values[1]
    if not(version==1 and #values==9 or version==2 and #values==11 or version==3 and #values==13)or values[2]<1 or values[2]~=values[#values]then return nil end
    if values[3]<0 or values[7]<0 or values[8]<0 then return nil end
    for i=4,6 do if values[i]~=0 and values[i]~=1 then return nil end end
    if version>=2 and(values[9]~=0 and values[9]~=1 or values[10]<0)then return nil end
    return values
end
function M.new(read,clock,epoch)
    assert(type(read)=='function','Navigation exchange requires a reader')
    clock=clock or os.clock
    epoch=epoch or os.time
    local sequence,advancedAt,pointerLease
    return function()
        local readOk,line=pcall(read)
        if not readOk or line==nil then
            -- This is diagnostic continuity for an already visible mouse
            -- draft, never a key sample. Do not renew its original lease.
            local ok,now=pcall(clock)
            if ok and finiteNumber(now)and pointerLease and now>=pointerLease.observed
                and now<=pointerLease.untilTime then
                return nil,{reason='read_unavailable',leaseUntil=pointerLease.untilTime,
                    remaining=pointerLease.untilTime-now,sourceSequence=pointerLease.sourceSequence,
                    mouseSeq=pointerLease.mouseSeq}
            end
            pointerLease=nil;return nil,{reason='read_unavailable'}
        end
        local values=packet(line)
        if not values then pointerLease=nil;return nil,{reason='invalid_sample'}end
        local clockOk,now=pcall(clock)
        local epochOk,epochNow=pcall(epoch)
        if not clockOk or not epochOk or not finiteNumber(now)or not finiteNumber(epochNow)then pointerLease=nil;return nil,{reason='invalid_clock'}end
        if math.abs(epochNow-values[3]/1000)>epochToleranceSeconds then pointerLease=nil;return nil,{reason='stale_epoch'}end
        -- A lower fresh sequence is a restarted writer. Repeated snapshots
        -- never extend the lease, even when their timestamp was altered.
        if sequence~=values[2]then sequence=values[2];advancedAt=now end
        if now<advancedAt or now-advancedAt>leaseSeconds then pointerLease=nil;return nil,{reason='stale_lease'}end
        if values[4]~=1 then pointerLease=nil;return nil,{reason='unfocused'}end
        local result={q=values[5]==1,e=values[6]==1,qSeq=values[7],eSeq=values[8]}
        if values[1]>=2 then
            if values[1]==3 then result.wheel=values[12]-values[11];result.writerSeq=values[2] end
            result.mouse=values[9]==1;result.mouseSeq=values[10]
            pointerLease={observed=now,untilTime=advancedAt+leaseSeconds,sourceSequence=values[2],mouseSeq=values[10]}
            return result,{reason='current',leaseUntil=pointerLease.untilTime,remaining=pointerLease.untilTime-now,
                sourceSequence=values[2],mouseSeq=values[10]}
        end
        pointerLease=nil;return result
    end
end
return M
