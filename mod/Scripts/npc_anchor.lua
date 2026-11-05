-- Optional A-Life workaround: the real pawn is the simulation anchor.
-- It stays hidden/non-colliding during the flight and returns before input unlocks.
local M={}
-- The installed UE4SS retains reflected OutHit tables in its registry even
-- for non-swept moves. Reuse empty module-owned carriers across flights;
-- clearing them releases their nested payload, not the engine's registry refs.
local moveNoSweep=(function()
    local depth,outputs=0,{}
    local function clear(out)for key in next,out do rawset(out,key,nil)end end
    return function(actor,position)
        depth=depth+1
        local out=outputs[depth];if not out then out={};outputs[depth]=out end
        clear(out)
        local ok,moved=pcall(function()return actor:K2_SetActorLocation(position,false,out,true)end)
        clear(out);depth=depth-1
        if not ok then error(moved,0)end
        return moved
    end
end)()
local function copy(v) return {X=v.X,Y=v.Y,Z=v.Z} end
local function valid(o) return o and (not o.IsValid or o:IsValid()) end
local function invoke(o,name,...)
    local args={...}
    return pcall(function() return o[name](o,table.unpack(args)) end)
end
local function finite(v) return type(v)=='number' and v==v and math.abs(v)<math.huge end
local function point(v)
    if v and finite(v.X) and finite(v.Y) and finite(v.Z) then return copy(v) end
end
-- Optional diagnostics retain scalars only. The caller supplies current-session
-- authority; check it after EVERY protected binding or logger callback.
local function diagnostics(s,a,position,log,ownerCurrent)
    if type(log)~='function' or type(ownerCurrent)~='function' then return end
    local function current()
        if s.npcAnchor~=a then return false end
        local ok,value=pcall(ownerCurrent)
        return ok and value==true and s.npcAnchor==a
    end
    local function checked(fn,...)
        if not current() then error('diagnostic canceled',0) end
        local ok,value=pcall(fn,...)
        if not current() then error('diagnostic canceled',0) end
        if not ok then error('public getter unavailable',0) end
        return value
    end
    local function read(o,key) return o[key] end
    local function method(o,key,...)
        local fn=checked(read,o,key)
        return checked(function(...) return fn(o,...) end,...)
    end
    local function live(o)
        return o and method(o,'IsValid')==true and method(o,'HasAnyFlags',0x18030)~=true
    end
    local function snapshotPoint(v)
        local x,y,z=checked(read,v,'X'),checked(read,v,'Y'),checked(read,v,'Z')
        if finite(x) and finite(y) and finite(z) then return {X=x,Y=y,Z=z} end
    end
    local function emit(line)
        if current() then pcall(log,line) end
        return current()
    end
    local d=a.diagnostic or {};a.diagnostic=d
    local function warning(lane)
        if not current() or d[lane..'Warned'] then return end
        d[lane..'Warned']=true
        emit('NPC '..lane..' diagnostic unavailable: public read failed; anchor behavior retained')
    end
    local function nativeClock()
        -- Find fresh instances for this sample. Never save a TimeManager/world
        -- wrapper or read a manager belonging to another world.
        local worldAddress=method(s.world,'GetAddress')
        assert(finite(worldAddress) and worldAddress>0)
        local list=checked(FindAllOf,'TimeManager')
        assert(type(list)=='table' and #list<=8)
        local selected,selectedAddress
        for i=1,#list do
            local manager=list[i]
            if live(manager) then
                local world=method(manager,'GetWorld')
                if live(world) and method(world,'GetAddress')==worldAddress then
                    local address=method(manager,'GetAddress')
                    assert(finite(address) and address>0)
                    assert(not selected or address==selectedAddress,'ambiguous TimeManager')
                    selected,selectedAddress=manager,address
                end
            end
        end
        assert(selected,'current-world TimeManager unavailable')
        local value=checked(read,selected,'GameTimeSeconds')
        assert(finite(value))
        return value,tostring(worldAddress)..':'..tostring(selectedAddress)
    end
    local ok,now=pcall(M.clock or os.clock)
    if not ok or not finite(now) or not current() then return end
    if d.lastWall and now<d.lastWall then return end
    if not d.simulationClockFailed and(not d.nextClock or now>=d.nextClock)then
        d.nextClock=now+5
        local sampled,why=pcall(function()
            local gameplay=checked(StaticFindObject,'/Script/Engine.Default__GameplayStatics')
            assert(live(gameplay))
            local dilation=method(gameplay,'GetGlobalTimeDilation',s.world)
            local game=method(gameplay,'GetTimeSeconds',s.world)
            assert(finite(dilation) and dilation>0 and finite(game))
            local native,identity
            if not d.nativeClockFailed then
                local got,value,key=pcall(nativeClock)
                if not current() then return end
                if got then native,identity=value,key
                else d.nativeClockFailed=true;warning('native clock') end
            end
            if not current() then return end
            local wallDelta=d.lastWall and now-d.lastWall
            local gameDelta=d.lastGame and game>=d.lastGame and game-d.lastGame
            local nativeDelta=native and d.lastNative and identity==d.nativeIdentity
                and native>=d.lastNative and native-d.lastNative
            local function value(v) return finite(v) and string.format('%.6f',v) or 'unavailable' end
            d.lastWall,d.lastGame,d.lastNative,d.nativeIdentity=now,game,native,identity
            emit('NPC simulation clocks: freeze_owned='..tostring(s.freezeOwned==true)..
                ' global_dilation='..value(dilation)..' world_game_s='..value(game)..
                ' native_game_s='..value(native)..' wall_delta_s='..value(wallDelta)..
                ' world_delta_s='..value(gameDelta)..' native_delta_s='..value(nativeDelta)..
                ' native_state='..(native and 'ready' or 'unavailable'))
        end)
        if not sampled and current() then
            -- An unavailable optional clock getter must not repeat a global
            -- lookup every five seconds for the rest of this flight. Keep
            -- actual anchor movement and the independent origin diagnostic.
            d.simulationClockFailed=true;warning('simulation clocks')
        end
    end
    if not current() or d.farFailed or not point(position) then return end
    if (position.X-a.position.X)^2+(position.Y-a.position.Y)^2<=10000^2 then return end
    if d.nextFar and now<d.nextFar then return end
    d.nextFar=now+5
    local sampled=pcall(function()
        local camera=snapshotPoint(method(s.camera,'K2_GetActorLocation'))
        assert(camera)
        local distance2=(camera.X-a.position.X)^2+(camera.Y-a.position.Y)^2
        if distance2<=10000^2 then return end
        local mediator=checked(StaticFindObject,'/Script/Stalker2.Default__CppMediator')
        assert(live(mediator))
        -- The actual public helper consumes native player-core XY, with its
        -- own 50 m threshold. It is not an NPC activation-radius measurement.
        local farCamera=method(mediator,'IsFarAwayFromPlayer',camera)
        assert(type(farCamera)=='boolean')
        local farEntry=method(mediator,'IsFarAwayFromPlayer',copy(a.position))
        assert(type(farEntry)=='boolean')
        emit(string.format('NPC native origin: entry_xy_m=%.2f threshold_m=50 far_camera=%s far_entry=%s residency=unmeasured',
            math.sqrt(distance2)/100,tostring(farCamera),tostring(farEntry)))
    end)
    if not sampled and current() then d.farFailed=true;warning('native origin') end
end
function M.update(s,enabled,position,log,ownerCurrent)
    if not enabled then return M.restore(s) end
    local pawn=s.pawn
    assert(point(position),'NPC anchor view position unavailable')
    if not s.npcAnchor then
        local entry=point(pawn:K2_GetActorLocation())
        local origin=s.origin
        assert(entry and origin and finite(origin.x) and finite(origin.y) and finite(origin.z),
            'NPC anchor entry camera/root position unavailable')
        local view=point({X=origin.x*100,Y=origin.y*100,Z=origin.z*100})
        assert(view,'NPC anchor entry camera position outside finite range')
        local offset=point({X=view.X-entry.X,Y=view.Y-entry.Y,Z=view.Z-entry.Z})
        assert(offset,'NPC anchor eye offset outside finite range')
        local a={position=entry,viewOffset=offset,
            hidden=pawn.bHidden,collision=pawn:GetActorEnableCollision(),damage=pawn.bCanBeDamaged}
        s.npcAnchor=a
        if type(StaticFindObject)=='function' then
            local ok,class=pcall(StaticFindObject,'/Script/AIModule.AIPerceptionStimuliSourceComponent')
            if ok and valid(class) then
                local got,component=pcall(pawn.GetComponentByClass,pawn,class)
                if got and valid(component) then
                    a.perception=component
                    a.perceptionUnregistered=invoke(component,'UnregisterFromPerceptionSystem')
                end
            end
        end
        pawn:SetActorHiddenInGame(true)
        pawn:SetActorEnableCollision(false)
    end
    -- Reassert these because game scripts can restore character presentation/state.
    if pawn.bCanBeDamaged then pawn.bCanBeDamaged=false end
    if not pawn.bHidden then pawn:SetActorHiddenInGame(true) end
    if pawn:GetActorEnableCollision() then pawn:SetActorEnableCollision(false) end
    -- Native spatial effects still sample the real player while FPV renders
    -- a separate CameraActor. Keep that player's entry eye-to-root offset at
    -- the drone view: burying its body selects underground/interior effects.
    -- The presentation, collision, damage and perception guards above remain
    -- responsible for keeping this simulation anchor invisible/noninteractive.
    local offset=s.npcAnchor.viewOffset
    local anchorPosition=point({X=position.X-offset.X,Y=position.Y-offset.Y,Z=position.Z-offset.Z})
    assert(anchorPosition,'NPC anchor destination outside finite range')
    local previous=s.npcAnchor.lastPosition
    -- Avoid repeated scene/streaming updates while hovering or using the menu.
    if not previous or (anchorPosition.X-previous.X)^2+(anchorPosition.Y-previous.Y)^2
        +(anchorPosition.Z-previous.Z)^2>=5^2 then
        local moved=moveNoSweep(pawn,anchorPosition)
        -- An explicit engine refusal must retry this same destination on the
        -- next allowed update, including while hovering. Older wrappers that
        -- omit the return value retain their existing caching behavior.
        if moved~=false then s.npcAnchor.lastPosition=anchorPosition end
    end
    -- Debug delivery only: this does not advance clocks, update core poses,
    -- change movement modes, unhide NPCs or assert successful population.
    pcall(diagnostics,s,s.npcAnchor,position,log,ownerCurrent)
end
function M.restore(s)
    local a=s.npcAnchor
    if not a then return end
    local pawn=s.pawn
    local errors={}
    local function restore(fn)
        local ok,err=pcall(fn);if not ok then errors[#errors+1]=tostring(err) end
    end
    restore(function() moveNoSweep(pawn,a.position) end)
    restore(function() pawn.bCanBeDamaged=a.damage end)
    if a.perception then restore(function()
        local ok,err=invoke(a.perception,'RegisterWithPerceptionSystem')
        assert(ok,err)
    end) end
    restore(function() pawn:SetActorHiddenInGame(a.hidden) end)
    restore(function() pawn:SetActorEnableCollision(a.collision) end)
    s.npcAnchor=nil
    assert(#errors==0,table.concat(errors,'; '))
end
return M
