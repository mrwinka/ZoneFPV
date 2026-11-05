-- Optional public reads only; no real UE/game bindings or population assertion.
local source=arg[1] or 'mod/Scripts/npc_anchor.lua'
local n=0
local function test(name,fn) fn();n=n+1;print('PASS '..name) end
local function fixture()
    local f={now=0,active=true,calls={},logs={},far={},postCancel=0,writes=0,
        global=.0001,game=100,native=200,nativeOrigin={X=1,Y=2},camera={X=20001,Y=2,Z=9000}}
    local function hit(label)
        f.calls[label]=(f.calls[label] or 0)+1
        if not f.active then f.postCancel=f.postCancel+1 end
        if f.cancelAt==label then f.active=false;f.cancelAt=nil end
    end
    local function callable(label,fn)
        return setmetatable({}, {__metatable='protected native callable',__call=function(_,...)
            hit('call:'..label);return fn(...)
        end})
    end
    local function object(name,fields)
        fields.IsValid=callable(name..'.IsValid',function()return true end)
        fields.HasAnyFlags=callable(name..'.HasAnyFlags',function(_,mask)
            assert(mask==0x18030);return f.retiring==name
        end)
        return setmetatable({}, {__metatable='protected object',__index=function(_,key)
            hit('read:'..name..'.'..key)
            local v=fields[key];if type(v)=='function' then return v() end;return v
        end,__newindex=function()f.writes=f.writes+1;error('unexpected public object write')end})
    end
    f.world=object('world',{GetAddress=callable('world.GetAddress',function()return 100 end)})
    f.foreignWorld=object('foreignWorld',{GetAddress=callable('foreignWorld.GetAddress',function()return 999 end)})
    f.foreign=object('foreignManager',{GetWorld=callable('foreignManager.GetWorld',function()return f.foreignWorld end),
        GameTimeSeconds=function()error('foreign clock must never be read')end})
    function f.manager(name,address)
        return object(name,{GetWorld=callable(name..'.GetWorld',function()return f.world end),
            GetAddress=callable(name..'.GetAddress',function()return address end),GameTimeSeconds=function()
                if f.nativeError then error('injected native clock failure')end;return f.native
            end})
    end
    f.managers={f.foreign,f.manager('manager',200)}
    f.gameplay=object('gameplay',{
        GetGlobalTimeDilation=callable('gameplay.GetGlobalTimeDilation',function(_,world)
            assert(world==f.world,'getters must use the current world');return f.global
        end),GetTimeSeconds=callable('gameplay.GetTimeSeconds',function(_,world)
            assert(world==f.world);return f.game
        end)})
    f.mediator=object('mediator',{IsFarAwayFromPlayer=callable('mediator.IsFarAwayFromPlayer',function(_,p)
        assert(type(p)=='table' and type(p.X)=='number' and type(p.Y)=='number' and type(p.Z)=='number')
        f.far[#f.far+1]={X=p.X,Y=p.Y,Z=p.Z}
        if f.farError then error('injected public proximity failure')end
        if f.farMalformed then return 1 end
        return (p.X-f.nativeOrigin.X)^2+(p.Y-f.nativeOrigin.Y)^2>5000^2
    end)})
    f.cameraObject=object('camera',{K2_GetActorLocation=callable('camera.K2_GetActorLocation',function()
        return setmetatable({}, {__index=function(_,key)hit('read:cameraVector.'..key);return f.camera[key]end})
    end)})
    StaticFindObject=function(path)
        hit('lookup:'..path)
        if path=='/Script/Engine.Default__GameplayStatics' then return f.gameplay end
        if path=='/Script/Stalker2.Default__CppMediator' then return f.mediator end
    end
    FindAllOf=function(name)hit('find:'..name);assert(name=='TimeManager');return f.managers end
    f.pawn={position={X=1,Y=2,Z=3},bHidden=false,bCanBeDamaged=true,collision=true,moves=0}
    function f.pawn:K2_GetActorLocation()return self.position end
    function f.pawn:GetActorEnableCollision()return self.collision end
    function f.pawn:SetActorHiddenInGame(v)self.bHidden=v end
    function f.pawn:SetActorEnableCollision(v)self.collision=v end
    function f.pawn:K2_SetActorLocation(p)self.moves=self.moves+1;self.position=p;return true end
    f.s={pawn=f.pawn,world=f.world,pc={},camera=f.cameraObject,freezeOwned=true,origin={x=.01,y=.02,z=.03}}
    f.module=dofile(source);f.module.clock=function()return f.now end
    f.module.update(f.s,true,{X=1,Y=2,Z=3}) -- Legacy entry has no optional reads.
    f.calls={}
    function f.update(now,p)
        f.now=now
        f.module.update(f.s,true,p or {X=f.camera.X,Y=f.camera.Y,Z=f.camera.Z},function(line)
            hit('log');f.logs[#f.logs+1]=line
        end,function()return f.active end)
    end
    function f.count(label)return f.calls[label] or 0 end
    function f.match(text)local count=0;for _,line in ipairs(f.logs)do if line:find(text,1,true)then count=count+1 end end;return count end
    return f
end

test('protected callable proximity reads are two per five seconds beyond100m XY',function()
    local f=fixture()
    f.update(0,{X=1,Y=2,Z=50000});assert(#f.far==0,'vertical flight cannot distinguish a2D origin')
    f.update(.1,{X=10001,Y=2,Z=9000});assert(#f.far==0,'exact100m is excluded')
    f.update(.2);assert(#f.far==2,'the public native helper must run after travelling beyond100m')
    assert(f.far[1].X==f.camera.X and f.far[1].Z==f.camera.Z and f.far[2].X==1 and f.far[2].Z==3)
    assert(f.match('far_camera=true far_entry=false')==1)
    for i=1,490 do f.update(.2+i/100)end
    assert(#f.far==2,'high-frequency anchor updates must not repeat the native reads')
    f.nativeOrigin={X=f.camera.X,Y=f.camera.Y};f.update(5.2)
    assert(#f.far==4 and f.match('far_camera=false far_entry=true')==1)
    assert(f.writes==0 and f.pawn.position.Z==f.camera.Z and f.pawn.bHidden and not f.pawn.collision and not f.pawn.bCanBeDamaged)
    f.module.restore(f.s);assert(f.pawn.position.X==1 and f.pawn.position.Z==3 and not f.pawn.bHidden and f.pawn.collision and f.pawn.bCanBeDamaged)
end)

test('clock samples resolve fresh current-world managers and show independent deltas',function()
    local f=fixture();f.update(0)
    assert(f.match('native_game_s=200.000000')==1 and f.match('global_dilation=0.000100')==1)
    assert(f.count('read:foreignManager.GameTimeSeconds')==0)
    local oldReads=f.count('read:manager.GameTimeSeconds')
    f.managers={f.foreign,f.manager('replacement',201)};f.game=100.0005;f.native=200.0005
    f.update(5)
    assert(f.count('read:manager.GameTimeSeconds')==oldReads,'no cached manager binding may survive a sample')
    assert(f.count('read:replacement.GameTimeSeconds')==1 and f.match('native_delta_s=unavailable')==2)
    f.game=100.001;f.native=200.001;f.update(10)
    assert(f.match('wall_delta_s=5.000000 world_delta_s=0.000500 native_delta_s=0.000500')==1)
    assert(f.count('find:TimeManager')==3 and f.writes==0)
end)

test('optional missing or malformed getters warn once without changing flight or restoration',function()
    local f=fixture();f.farError=true;f.nativeError=true
    assert(pcall(f.update,0));f.update(5);f.update(10)
    assert(#f.far==1 and f.match('NPC native origin diagnostic unavailable')==1)
    assert(f.match('NPC native clock diagnostic unavailable')==1 and f.count('find:TimeManager')==1)
    assert(f.match('native_state=unavailable')==3 and f.pawn.position.X==f.camera.X and f.writes==0)
    f.module.restore(f.s);assert(f.pawn.position.X==1 and f.pawn.collision)
    f=fixture();f.farMalformed=true;f.update(0);f.update(5)
    assert(#f.far==1 and f.match('NPC native origin diagnostic unavailable')==1)
    f=fixture();f.managers={f.manager('manager',200),f.manager('duplicate',201)};f.update(0)
    assert(f.match('native_state=unavailable')==1 and f.count('read:manager.GameTimeSeconds')==0)
    f=fixture();local list={};for i=1,9 do list[i]=f.foreign end;f.managers=list;f.update(0)
    assert(f.match('native_state=unavailable')==1 and f.count('call:foreignManager.GetWorld')==0,'candidate census has a fixed cap')
    f=fixture();f.retiring='foreignManager';f.update(0)
    assert(f.count('call:foreignManager.GetWorld')==0 and f.match('native_state=ready')==1,
        'retiring wrappers receive no world or clock getter')
end)

test('every new binding and logger cancellation stops all later diagnostic bindings',function()
    local baseline=fixture();baseline.update(0);local targets={}
    for key in pairs(baseline.calls)do targets[#targets+1]=key end
    table.sort(targets)
    assert(#targets>20,'exercise actual diagnostic boundaries')
    for _,target in ipairs(targets)do
        local f=fixture();f.cancelAt=target;f.update(0)
        assert(not f.active,'cancellation target was not reached: '..target)
        assert(f.postCancel==0,'post-cancel binding after '..target..': '..f.postCancel)
        assert(f.writes==0)
    end
    local f=fixture();f.active=false;f.update(0)
    assert(#f.logs==0 and #f.far==0 and next(f.calls)==nil,'lost authority permits no diagnostic access')
end)
print('PASS '..n..' NPC passive diagnostic groups; no native residency claim')
