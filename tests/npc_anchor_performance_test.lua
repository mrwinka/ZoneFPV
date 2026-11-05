-- Reuse the protected-callable fixture; no game/native timing assertion.
local fixturePath='tests/npc_anchor_diagnostic_test.lua'
local file=assert(io.open(fixturePath,'rb'));local text=file:read('a');file:close()
local prefix=assert(text:match('^(.-)\ntest%('),'diagnostic fixture prefix unavailable')
local fixture=assert(load(prefix..'\nreturn fixture','@'..fixturePath))()
local count=0
local function test(name,fn)fn();count=count+1;print('PASS '..name)end
local gameplayPath='/Script/Engine.Default__GameplayStatics'

test('unsupported clock lane incurs one lookup while anchor movement and origin diagnostics continue',function()
    local f=fixture();f.global=nil
    local lookup=StaticFindObject;local cost=0
    StaticFindObject=function(path)
        if path==gameplayPath then cost=cost+60 end -- deterministic modeled milliseconds
        return lookup(path)
    end
    f.update(0)
    for index=1,1200 do f.update(index*.05,{X=1+index*250,Y=2,Z=3})end
    assert(f.count('lookup:'..gameplayPath)==1,
        'known unsupported optional clock lane repeats global lookup across the same flight')
    assert(cost==60,'failed diagnostic must not accumulate periodic modeled60ms lookup stalls')
    assert(f.match('NPC simulation clocks diagnostic unavailable')==1)
    assert(f.pawn.moves==1202 and f.pawn.position.X==300001,
        'existing20Hz anchor updates must continue with the view origin correction')
    assert(#f.far>2,'failure of clock diagnostics must not disable independent native-origin samples')
    assert(f.writes==0 and not f.pawn.collision and f.pawn.bHidden and not f.pawn.bCanBeDamaged)
    f.module.restore(f.s)
    assert(f.pawn.position.X==1 and f.pawn.position.Z==3 and f.pawn.collision and not f.pawn.bHidden)
end)

test('supported clocks still resolve fresh managers and preserve five-second sampling',function()
    local f=fixture();f.update(0)
    for index=1,490 do f.update(index/100)end
    assert(f.count('lookup:'..gameplayPath)==1)
    f.managers={f.foreign,f.manager('replacement',201)};f.game=100.0005;f.native=200.0005
    f.update(5);f.game=100.001;f.native=200.001;f.update(10)
    assert(f.count('lookup:'..gameplayPath)==3 and f.count('find:TimeManager')==3)
    assert(f.count('read:replacement.GameTimeSeconds')==2 and f.count('read:foreignManager.GameTimeSeconds')==0)
    assert(f.match('wall_delta_s=5.000000 world_delta_s=0.000500 native_delta_s=0.000500')==1)
end)

test('diagnostic failure is discarded on ordinary exit and new flight',function()
    local f=fixture();f.global=nil;f.update(0);f.update(5)
    assert(f.count('lookup:'..gameplayPath)==1)
    f.module.restore(f.s);assert(f.s.npcAnchor==nil)
    f.global=.0001;f.update(6)
    assert(f.count('lookup:'..gameplayPath)==2 and f.match('NPC simulation clocks:')==1,
        'a new flight must retry its own optional diagnostics without retaining failed owner state')
    assert(f.s.npcAnchor.diagnostic.simulationClockFailed~=true)
end)

test('owner cancellation cannot convert an interrupted probe into a permanent failure',function()
    local f=fixture();f.cancelAt='lookup:'..gameplayPath;f.update(0)
    assert(not f.active and f.postCancel==0 and f.writes==0)
    assert(f.s.npcAnchor.diagnostic.simulationClockFailed~=true)
    f.active=true;f.update(5)
    assert(f.match('NPC simulation clocks:')==1 and f.postCancel==0,
        'current authority must be rechecked before any later diagnostic binding')
end)
print('PASS '..count..' NPC anchor diagnostic cost and safety groups; modeled cost only')
