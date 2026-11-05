local source=arg[1]or'mod/Scripts/player_visibility.lua'
local fixturePath='tests/player_visibility_test.lua'
local f=assert(io.open(fixturePath,'rb'));local text=f:read('a');f:close()
local prefix=assert(text:match('^(.-)\ntest%('))
prefix=prefix:gsub("local guard=dofile%('mod/Scripts/player_visibility.lua'%)",
    'local guard=dofile('..string.format('%q',source)..')',1)
local factory=assert(load(prefix..'\nreturn {fixture=fixture,object=object,component=component,actor=actor,guard=guard,clearWrites=clearWrites}', '@'..fixturePath))()
local n=0
local function test(name,fn)fn();n=n+1;print('PASS '..name)end
local function fixture()
    local s,pawn,mesh,shadow,weapon=factory.fixture()
    local g=factory.guard
    local out={s=s,pawn=pawn,mesh=mesh,shadow=shadow,weapon=weapon,guard=g,clock=0,calls=0,objects={}}
    function out.track(o)
        out.objects[#out.objects+1]=o
        for _,name in ipairs({'IsValid','GetAddress','GetFName','GetWorld','HasAnyFlags','IsActorBeingDestroyed','GetOwner','IsA','GetAttachParentActor','SetVisibility','SetCastShadow','SetActorHiddenInGame','K2_GetComponentsByClass','GetAttachedActors'})do
            local old=o[name]
            if type(old)=='function'then o[name]=function(...)
                out.calls=out.calls+1;out.clock=out.clock+.00002 -- modeled binding cost
                if out.hook then out.hook(o,name)end
                return old(...)
            end end
        end
        return o
    end
    out.track(s.world);out.track(pawn);out.track(mesh);out.track(shadow);out.track(weapon);out.track(s.camera)
    pawn.components={mesh,shadow,weapon}
    for index=4,48 do pawn.components[index]=out.track(factory.component(index,pawn,true,true))end
    out.baselines={}
    for _,c in ipairs(pawn.components)do out.baselines[c]={c.bVisible,c.CastShadow}end
    g.clock=function()return out.clock end
    g.update(s,0) -- initial presentation is intentionally atomic
    out.calls=0;out.clock=0;s.playerVisibility.nextScan=1000
    function out.pump(now,budget)
        local before=out.clock;g.update(s,now,budget or 4)
        return(out.clock-before)*1000
    end
    function out.finish(now)
        for index=1,500 do out.pump(now or .1);if not g.pending(s)then return index end end
        error('bounded presentation work failed to complete')
    end
    return out
end

test('steady hidden graph is serviced in bounded transactions rather than one modeled stall',function()
    local f=fixture();local worst=0
    for index=1,500 do
        worst=math.max(worst,f.pump(.1))
        assert(worst<=8,'one equipment refresh consumed monolithic modeled binding cost: '..worst..'ms')
        if not f.guard.pending(f.s)then break end
        assert(index<500,'bounded graph did not complete')
    end
    assert(f.calls>1000,'exercise the actual48-component ownership graph')
    for _,c in ipairs(f.pawn.components)do assert(not c.bVisible and not c.CastShadow)end
    f.guard.restore(f.s)
    for _,c in ipairs(f.pawn.components)do local b=f.baselines[c];assert(c.bVisible==b[1]and c.CastShadow==b[2])end
    assert(not f.guard.pending(f.s))
end)

test('changed direct equipment is suppressed immediately while background graph is pending',function()
    local f=fixture();f.pump(.1);assert(f.guard.pending(f.s))
    local replacement=f.track(factory.component(80,f.pawn,true,true))
    f.pawn.ItemAppearanceComponent.WeaponMeshInHands=replacement
    f.pump(.11)
    assert(not replacement.bVisible and not replacement.CastShadow,'direct slot must not wait for background cursor')
    local item=f.track(factory.actor(102,f.s.world,f.pawn))
    local attached=f.track(factory.component(81,item,true,true));item.components={attached}
    f.pawn.ItemAppearanceComponent.SecondaryItemInHands=attached
    f.pump(.12);assert(item.bHidden and not attached.bVisible)
    item.bHidden=false;f.pump(.13)
    assert(item.bHidden,'a direct equipment actor must be hidden immediately even if its known mesh stays hidden')
    f.guard.restore(f.s)
    assert(replacement.bVisible and replacement.CastShadow and attached.bVisible and not item.bHidden and not f.guard.pending(f.s))
end)

test('transfer and identity reuse during a pending pass cannot receive old writes or restoration',function()
    local f=fixture();f.pump(.1);assert(f.guard.pending(f.s))
    local npc=factory.actor(200,f.s.world,nil,true)
    f.mesh.owner=npc;f.mesh.bVisible=true;f.mesh.CastShadow=true;factory.clearWrites(f.mesh)
    f.finish(.2);f.guard.restore(f.s)
    assert(f.mesh.writes==0 and f.mesh.bVisible and f.mesh.CastShadow)
    f=fixture();f.pump(.1)
    f.mesh.name='Replacement_1';f.mesh.bVisible=true;f.mesh.CastShadow=false;f.mesh.bCastHiddenShadow=false
    f.pump(.11);assert(not f.mesh.bVisible)
    f.guard.restore(f.s)
    assert(f.mesh.bVisible and not f.mesh.CastShadow and not f.mesh.bCastHiddenShadow)
end)

test('world retirement discards the pending pass and exit always restores immediately',function()
    local f=fixture();f.pump(.1)
    f.pawn.world=factory.object(600,'OtherWorld');f.mesh.world=f.pawn.world
    f.pawn.bHidden=false;f.mesh.bVisible=true;factory.clearWrites(f.pawn,f.mesh)
    f.pump(.2)
    assert(f.s.playerVisibility.retired and not f.guard.pending(f.s))
    f.guard.restore(f.s);assert(f.pawn.writes==0 and f.mesh.writes==0)
    f=fixture();f.s.playerVisibility.nextScan=0;f.pump(3)
    assert(f.guard.pending(f.s));f.guard.restore(f.s)
    assert(not f.s.playerVisibility and not f.pawn.bHidden)
    for _,c in ipairs(f.pawn.components)do local b=f.baselines[c];assert(c.bVisible==b[1]and c.CastShadow==b[2])end
end)

test('resumable discovery admits fresh attached equipment and rejects a transferred pending candidate',function()
    local f=fixture();local item=f.track(factory.actor(102,f.s.world,f.pawn))
    local mesh=f.track(factory.component(80,item,true,true));item.components={mesh};f.pawn.attached={item}
    f.s.playerVisibility.nextScan=0
    f.finish(3)
    assert(item.bHidden and not mesh.bVisible and f.s.playerVisibility.components[80],
        'discovery continuation must follow all candidate capture transactions')
    f.guard.restore(f.s);assert(not item.bHidden and mesh.bVisible)
    f=fixture();item=f.track(factory.actor(102,f.s.world,f.pawn))
    mesh=f.track(factory.component(80,item,true,true));item.components={mesh};f.pawn.attached={item}
    f.s.playerVisibility.nextScan=0
    for _=1,500 do
        f.pump(3)
        if f.s.playerVisibility.actors[102]then break end
    end
    item.parent=factory.actor(200,f.s.world,nil,true)
    item.bHidden=false;mesh.bVisible=true;factory.clearWrites(item,mesh)
    f.finish(3);f.guard.restore(f.s)
    assert(item.writes==0 and mesh.writes==0 and not item.bHidden and mesh.bVisible,
        'a queued discovery reference cannot retain authority after native transfer')
end)

test('exit or guard replacement during a queued getter revokes all remaining old writes',function()
    for _,replace in ipairs({false,true})do
        local f=fixture();f.pump(.1);local old=f.s.playerVisibility
        local target=f.pawn.components[24];local canceled=false;local replacement={retired=true}
        f.hook=function(o,name)
            if o==target and name=='GetFName'then
                f.hook=nil
                if replace then f.s.playerVisibility=replacement else f.guard.restore(f.s)end
                canceled=true
                for _,object in ipairs(f.objects)do object.writes=0 end
            end
        end
        for _=1,500 do f.pump(.2);if canceled then break end end
        assert(canceled,'queued identity getter was not exercised')
        assert(f.s.playerVisibility==(replace and replacement or nil),
            'old work must not reacquire or erase the current replacement after cancellation')
        assert(old.work==nil,'retired queue must release its remaining candidates')
        for _,object in ipairs(f.objects)do assert(object.writes==0,'old presentation write after getter cancellation')end
    end
end)
print('PASS '..n..' bounded presentation cost and ownership groups; modeled native costs only')
