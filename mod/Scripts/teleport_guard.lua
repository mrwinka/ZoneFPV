-- Disable only the player's primitive overlap notifications while piloting.
-- Blocking/query collision remains available to the combat receiving capsule.
local M={}
local function invoke(o,k,...)
    return o[k](o,...)
end
local function call(o,k,...)
    local ok,v=pcall(invoke,o,k,...)
    if ok then return v end
end
local function valid(o)return call(o,'IsValid')==true end
local function field(o,k)local ok,v=pcall(function()return o[k]end);if ok then return v end end
local function point(v)
    if not v then return end
    local x,y,z=field(v,'X'),field(v,'Y'),field(v,'Z')
    if type(x)=='number' and type(y)=='number' and type(z)=='number' and x==x and y==y and z==z and math.abs(x)+math.abs(y)+math.abs(z)<1e12 then return {X=x,Y=y,Z=z} end
end
local function own(g,c)
    if not valid(c) then return end
    local id=call(c,'GetAddress');if not id or g.components[id] then return end
    local value=call(c,'GetGenerateOverlapEvents')
    if type(value)~='boolean' then return end
    local owner=call(c,'GetOwner')
    if owner and call(owner,'GetAddress')~=call(g.pawn,'GetAddress') then return end
    g.components[id]={object=c,enabled=value}
    if value then call(c,'SetGenerateOverlapEvents',false) end
end
-- Keep only coordinates and owner IDs across engine ticks. Never retain a pawn.
local watch
local function near(a,b,r)
    return a and b and (a.X-b.X)^2+(a.Y-b.Y)^2+(a.Z-b.Z)^2<=r*r
end
function M.prepareReturn(s)
    watch=nil
    local g=s.teleportGuard
    local body=s.combat and s.combat.proxy or s.npcAnchor
    if not g or g.handoff or not g.origin then return end
    -- A stationary pilot can also lose the streamed floor. Never move a
    -- stationary pilot back if the game actually moved them during flight.
    if body then
        if not near(body.position,g.origin,8) then return end
    elseif not near(point(call(s.pawn,'K2_GetActorLocation')),g.origin,3) then return end
    if s.previousMovementMode~=1 and s.previousMovementMode~=2 then return end
    s.returnCheck={home=g.origin,anchor=body and point(body.lastPosition)}
end
function M.checkReturn(s,current,now,move,log)
    local r=s.returnCheck
    if not r or not current or not valid(s.pawn) then return end
    local at=point(call(s.pawn,'K2_GetActorLocation'))
    if not near(at,r.home,3) then
        if not near(at,r.anchor,120) and not near(at,r.home,120) then return end
        move(s.pawn,r.home)
        at=point(call(s.pawn,'K2_GetActorLocation'))
        if not near(at,r.home,3) then log('FPV return: position retry failed');return end
        log('FPV return: corrected position before restoring movement')
    end
    r.pcID,r.pawnID,r.worldID=current.pcID,current.pawnID,current.worldID
    r.untilTime=now+5
    watch=r
end
function M.watching()return watch~=nil end
function M.recover(current,now,move,log)
    local r=watch
    if not r then return end
    if not current or now>=r.untilTime or r.pawnID~=current.pawnID or r.worldID~=current.worldID
        or r.pcID~=current.pcID then watch=nil;return end
    local pawn=current.pawn
    local movement=field(pawn,'CharacterMovement')
    local at=point(call(pawn,'K2_GetActorLocation'))
    local h=r.home
    -- Stop on walking away, jumping, an external teleport or a change of movement type.
    local mode=field(movement,'MovementMode')
    if not at or (at.X-h.X)^2+(at.Y-h.Y)^2>35^2 or at.Z>h.Z+15 or at.Z<h.Z-350
        or (mode~=1 and mode~=2 and mode~=3) then watch=nil;return end
    if mode~=3 then
        r.stable=r.stable or now
        if now-r.stable>=1.5 then watch=nil end
        return
    end
    r.stable=nil
    if at.Z<h.Z-12 then
        call(movement,'StopMovementImmediately')
        local ok,moved=pcall(move,pawn,h)
        if not ok or moved==false then
            if not r.failed then log('FPV return: floor correction refused');r.failed=true end
            return
        end
        if not r.warned then log('FPV return: caught fall at launch while floor loads');r.warned=true end
    end
end
function M.start(s)
    watch=nil
    if s.teleportGuard then return end
    local g={pawn=s.pawn,components={},origin=point(call(s.pawn,'K2_GetActorLocation'))};s.teleportGuard=g
    own(g,field(s.pawn,'CapsuleComponent'))
    local ok,klass=pcall(function()return StaticFindObject('/Script/Engine.PrimitiveComponent')end)
    if ok and valid(klass) then
        local list=call(s.pawn,'K2_GetComponentsByClass',klass)
        local count=call(list,'GetArrayNum') or (type(list)=='table' and #list)
        if type(count)=='number' and count>=0 and count<=128 then
            for i=1,count do
                local c=field(list,i)
                if type(c)=='userdata' then local k=call(c,'type');if k=='RemoteUnrealParam' or k=='LocalUnrealParam' then c=call(c,'get') end end
                own(g,c)
            end
        end
    end
end
function M.update(s)
    local g=s.teleportGuard;if not g then return end
    for _,e in pairs(g.components)do
        if valid(e.object) and call(e.object,'GetGenerateOverlapEvents')==true then call(e.object,'SetGenerateOverlapEvents',false) end
    end
    local expected=s.combat and s.combat.proxy and s.combat.proxy.lastPosition or s.npcAnchor and s.npcAnchor.lastPosition or g.origin
    local actual=point(call(g.pawn,'K2_GetActorLocation'))
    -- A story teleport that bypasses overlap triggers must get full ownership
    -- back before the streaming anchor/combat proxy overwrites its destination.
    if actual and expected and (actual.X-expected.X)^2+(actual.Y-expected.Y)^2+(actual.Z-expected.Z)^2>500^2 then return actual end
end
function M.handoff(s,destination)
    if s.teleportGuard then s.teleportGuard.handoff=true end
    if s.npcAnchor then s.npcAnchor.position=destination end
    if s.combat and s.combat.proxy then s.combat.proxy.position=destination end
end
function M.restore(s)
    local g=s.teleportGuard;if not g then return end
    for _,e in pairs(g.components)do
        if valid(e.object) and call(e.object,'GetGenerateOverlapEvents')~=e.enabled then call(e.object,'SetGenerateOverlapEvents',e.enabled) end
    end
    s.teleportGuard=nil
end
return M
