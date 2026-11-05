-- Bounded production exact-claim bridge; the native port verifies retention.
-- release NEVER accepts a material/key; a consumed claim is never retried.
-- Only abandon is callable after epoch loss; pool.abandon is PURE LUA and
-- queues cleanup using the pool's fresh owned-holder proof, not old objects.
local M={MAX_TICKETS=2048,MAX_RELEASE_ATTEMPTS=2}
function M.new(pool,label)
    assert(type(pool)=='table','explicit pool required')
    for _,name in ipairs({'newOwner','retain','release','verify','status','abandon'})do
        assert(type(pool[name])=='function','missing pool '..name)
    end
    local owner,ownerWhy=pool:newOwner(label)
    local entries,byClaim={},{}
    local count,unknown,handedOff,releaseCalls=0,0,0,0
    local busy,abandoned,poisoned=false,false,false
    local self={trusted=true,available=owner~=nil}
    local function issue(claim,held,null)
        local ticket={};entries[ticket]={claim=claim,held=held,null=null,attempts=0}
        if claim then byClaim[claim]=ticket end
        count=count+1;return ticket
    end
    local function uncertain(why)
        unknown=unknown+1;poisoned=true;return nil,false,why,true
    end
    function self:owns(ticket)return not abandoned and entries[ticket]~=nil end
    function self:acquire(material)
        if not self.available or abandoned or poisoned or busy then return nil,false,ownerWhy or 'inactive/reentry'end
        if count>=M.MAX_TICKETS then return nil,false,'ticket cap'end
        if type(material)~='table'then return nil,false,'material token'end
        if material.null then return issue(nil,true,true),true end
        if material.object==nil then return nil,false,'material object'end
        busy=true
        local ok,claim,held,why=pcall(pool.retain,pool,owner,material.object,'original')
        busy=false
        -- An acquire can reentrantly abandon this generation. Its pool owner
        -- already owns/queues any returned or unreturned claim; do not adopt it.
        if abandoned then return nil,false,'owner abandoned; pool owns cleanup',true end
        if not ok then return uncertain('provider acquisition threw; owner cleanup required')end
        if claim==nil then
            -- Conservatively unknown after entering an external provider, even
            -- if its no-ticket rejection is normally preallocation-only.
            return uncertain(why or 'provider returned no acquisition claim')
        end
        if type(held)~='boolean'or byClaim[claim]then return uncertain('ambiguous/duplicate acquisition claim')end
        local statusOK,status=pcall(pool.status,pool,claim)
        if not statusOK or type(status)~='table'or status.role~='original'
            or status.state~='held'and status.state~='failed'then return uncertain('claim status unavailable')end
        if held and(status.state~='held'or status.ready~=true)then held=false;why='hold readiness not proven'end
        return issue(claim,held,false),held,why
    end
    function self:verify(ticket)
        local entry=entries[ticket]
        -- Unknown acquisitions stop new holds, but must not prevent a fresh
        -- proof of an earlier exact claim needed to restore an owned slot.
        if abandoned or busy or not entry or not entry.held then return false,'inactive claim'end
        if entry.null then return true end
        busy=true;local ok,held,why=pcall(pool.verify,pool,entry.claim);busy=false
        if abandoned then return false,'owner abandoned'end
        if not ok or held~=true then entry.held=false;return false,why or 'hold no longer verified'end
        return true
    end
    function self:binding(ticket)
        local entry=entries[ticket]
        if abandoned or busy or not entry or not entry.held then return nil end
        if entry.null then return {null=true}end
        if type(pool.binding)~='function'then return nil end
        return pool:binding(entry.claim) -- pure Lua metadata; native must reprove
    end
    function self:release(ticket)
        local entry=entries[ticket]
        if abandoned or busy or not entry then return {consumed=false,clean=false,reason='unknown/abandoned/reentry ticket'}end
        if entry.null then entries[ticket]=nil;count=count-1;return {consumed=true,clean=true}end
        if entry.attempts>=M.MAX_RELEASE_ATTEMPTS then return {consumed=false,clean=false,reason='release attempts exhausted'}end
        entry.attempts=entry.attempts+1;releaseCalls=releaseCalls+1
        busy=true;local ok,clean,why=pcall(pool.release,pool,entry.claim);busy=false
        if abandoned then return {consumed=false,clean=false,reason='owner abandoned; pool owns cleanup'}end
        local statusOK,status=pcall(pool.status,pool,entry.claim)
        if statusOK and status==nil then
            byClaim[entry.claim]=nil;entries[ticket]=nil;count=count-1
            if not ok or clean~=true then handedOff=handedOff+1 end
            -- False may mean the last claim was consumed but its cell clear is
            -- uncertain. Pool step owns that debt; never release this again.
            return {consumed=true,clean=ok and clean==true,reason=why or(not ok and 'release threw after consumption'or nil)}
        end
        return {consumed=false,clean=false,reason=why or 'claim consumption uncertain'}
    end
    function self:abandon()
        if abandoned then return true end
        abandoned=true;self.available=false
        handedOff=handedOff+count;entries={};byClaim={};count=0
        -- The exact frozen Pool API guarantees no snapshot/capture/transact.
        local ok,value=pcall(pool.abandon,pool,owner)
        if not ok or value~=true then unknown=unknown+1;return false end
        return true
    end
    function self:stats()
        return {tickets=count,unknownAttempts=unknown,handedOff=handedOff,releaseCalls=releaseCalls,
            abandoned=abandoned,poisoned=poisoned,available=self.available}
    end
    return self
end
return M
