-- Actual module, injected public actor bindings only. No game/native process.
local source=arg[1] or 'mod/Scripts/npc_anchor.lua'
local total=0
local function test(name,fn)fn();total=total+1;print('PASS '..name)end
local function copy(v)return {X=v.X,Y=v.Y,Z=v.Z}end
local function near(a,b)return math.abs(a-b)<1e-7 end
local function equal(actual,wanted,why)
    assert(near(actual.X,wanted.X)and near(actual.Y,wanted.Y)and near(actual.Z,wanted.Z),
        (why or 'position mismatch')..string.format(': actual %.3f,%.3f,%.3f wanted %.3f,%.3f,%.3f',
            actual.X,actual.Y,actual.Z,wanted.X,wanted.Y,wanted.Z))
end
local function fixture(options)
    options=options or {}
    local f={moves={},calls={},unregistered=0,registered=0,refusals=0}
    local start=options.root or {X=1000,Y=-2000,Z=3000}
    local pawn={position=copy(start),bHidden=options.hidden==true,collision=options.collision~=false,
        bCanBeDamaged=options.damage~=false}
    local function hit(name)f.calls[#f.calls+1]=name end
    local function callable(name,fn)
        return setmetatable({}, {__metatable='protected public callable',__call=function(_,...)hit(name);return fn(...)end})
    end
    f.component={IsValid=callable('perception.IsValid',function()return true end),
        UnregisterFromPerceptionSystem=callable('perception.Unregister',function()f.unregistered=f.unregistered+1 end),
        RegisterWithPerceptionSystem=callable('perception.Register',function()f.registered=f.registered+1 end)}
    f.class={IsValid=callable('class.IsValid',function()return true end)}
    StaticFindObject=function(path)
        hit('lookup:'..path)
        assert(path=='/Script/AIModule.AIPerceptionStimuliSourceComponent','unexpected diagnostic/engine lookup')
        if not options.noPerception then return f.class end
    end
    pawn.K2_GetActorLocation=callable('pawn.GetLocation',function()return copy(pawn.position)end)
    pawn.GetActorEnableCollision=callable('pawn.GetCollision',function()return pawn.collision end)
    pawn.GetComponentByClass=callable('pawn.GetPerception',function(_,class)assert(class==f.class);return f.component end)
    pawn.SetActorHiddenInGame=callable('pawn.SetHidden',function(_,value)pawn.bHidden=value end)
    pawn.SetActorEnableCollision=callable('pawn.SetCollision',function(_,value)pawn.collision=value end)
    pawn.K2_SetActorLocation=callable('pawn.SetLocation',function(_,point,sweep,hitResult,teleport)
        assert(sweep==false and teleport==true and type(hitResult)=='table','retain non-swept teleport contract')
        assert(type(point.X)=='number'and point.X==point.X and math.abs(point.X)<math.huge
            and type(point.Y)=='number'and point.Y==point.Y and math.abs(point.Y)<math.huge
            and type(point.Z)=='number'and point.Z==point.Z and math.abs(point.Z)<math.huge,'nonfinite relocation')
        f.moves[#f.moves+1]=copy(point)
        if f.refusals>0 then f.refusals=f.refusals-1;return false end
        pawn.position=copy(point);return true
    end)
    f.origin=options.origin or {x=10.12,y=-20.07,z=30.83} -- Native view in metres, using the actual main.lua vector API.
    f.s={pawn=pawn,pc={},world={},origin={x=f.origin.x,y=f.origin.y,z=f.origin.z}}
    f.pawn=pawn;f.module=dofile(source)
    function f.update(destination)return f.module.update(f.s,true,destination)end
    function f.restore()return f.module.restore(f.s)end
    return f
end

test('captured entry camera offset follows drone in XYZ instead of parking pawn below entry',function()
    local f=fixture();local eye={X=1012,Y=-2007,Z=3083}
    f.update(eye)
    equal(f.pawn.position,{X=1000,Y=-2000,Z=3000},'entry eye must preserve original pawn root')
    local a=assert(f.s.npcAnchor)
    equal(assert(a.viewOffset),{X=12,Y=-7,Z=83},'capture entry eye-to-root in centimetres')
    f.s.origin={x=1000,y=2000,z=-3000} -- A later mutable camera origin cannot replace the entry offset.
    f.update({X=5012,Y=7993,Z=18083})
    equal(f.pawn.position,{X=5000,Y=8000,Z=18000},'real pawn eye must stay at the actual drone eye')
    equal(a.position,{X=1000,Y=-2000,Z=3000},'entry restore position is immutable')
    equal(a.viewOffset,{X=12,Y=-7,Z=83},'view offset is one entry capture')
end)

test('vertical and diagonal travel use 3D movement threshold and refused destinations retry',function()
    local f=fixture();f.update({X=1012,Y=-2007,Z=3083});local first=#f.moves
    f.update({X=1012,Y=-2007,Z=3087.9});assert(#f.moves==first,'sub5cm drift must not cause repeated scene moves')
    f.update({X=1012,Y=-2007,Z=3088});assert(#f.moves==first+1,'exact5cm vertical-only travel must move anchor')
    equal(f.pawn.position,{X=1000,Y=-2000,Z=3005})
    f.update({X=1015,Y=-2004,Z=3091});assert(#f.moves==first+2,'combined3D displacement must not ignore Z')
    f.refusals=1
    local target={X=1512,Y=-1607,Z=4083};local before=copy(f.pawn.position)
    f.update(target);equal(f.pawn.position,before,'engine refusal does not claim the destination')
    local attempts=#f.moves;f.update(target)
    assert(#f.moves==attempts+1,'same hovering destination must retry an explicit refusal')
    equal(f.pawn.position,{X=1500,Y=-1600,Z=4000})
    f.update(target);assert(#f.moves==attempts+1,'successful unchanged destination remains cheap')
end)

test('missing and nonfinite entry context never creates a subterranean fallback or partial lease',function()
    local nan=0/0
    local origins={false,{x=nan,y=0,z=0},{x=0,y=math.huge,z=0},{x=0,y=0,z='83'}}
    for _,origin in ipairs(origins)do
        local f=fixture();f.s.origin=origin or nil
        pcall(f.update,{X=1012,Y=-2007,Z=3083})
        assert(f.s.npcAnchor==nil and #f.moves==0,'invalid entry origin must not acquire an unsafe anchor')
        assert(not f.pawn.bHidden and f.pawn.collision and f.pawn.bCanBeDamaged
            and f.unregistered==0,'invalid capture must not partially hide or unregister pawn')
    end
    local f=fixture();f.pawn.position.Z=nan
    pcall(f.update,{X=1012,Y=-2007,Z=3083})
    assert(f.s.npcAnchor==nil and #f.moves==0 and f.unregistered==0,'nonfinite entry root cannot be captured')
    f=fixture();pcall(f.update,{X=1012,Y=-2007,Z=math.huge})
    assert(f.s.npcAnchor==nil and #f.moves==0 and f.unregistered==0,'invalid first destination cannot acquire a partial lease')
    f=fixture();f.update({X=1012,Y=-2007,Z=3083});local a=f.s.npcAnchor;local moves=#f.moves
    pcall(f.update,{X=1012,Y=-2007,Z=nan})
    assert(f.s.npcAnchor==a and #f.moves==moves,'invalid later destination cannot move an already owned anchor')
end)

test('hidden collision damage and perception guards stay active and restore exact entry state',function()
    local f=fixture();f.update({X=1012,Y=-2007,Z=3083})
    assert(f.pawn.bHidden and not f.pawn.collision and not f.pawn.bCanBeDamaged)
    assert(f.unregistered==1 and f.registered==0)
    f.pawn.bHidden=false;f.pawn.collision=true;f.pawn.bCanBeDamaged=true
    f.update({X=2012,Y=-1007,Z=4083})
    assert(f.pawn.bHidden and not f.pawn.collision and not f.pawn.bCanBeDamaged
        and f.unregistered==1,'presentation safety remains independent of follow height')
    f.restore();assert(f.s.npcAnchor==nil)
    equal(f.pawn.position,{X=1000,Y=-2000,Z=3000},'exact restore before presentation unlock')
    assert(not f.pawn.bHidden and f.pawn.collision and f.pawn.bCanBeDamaged and f.registered==1)
    local moves=#f.moves;f.restore();assert(#f.moves==moves and f.registered==1,'restore is idempotent')
    f=fixture({hidden=true,collision=false,damage=false});f.update({X=1012,Y=-2007,Z=3083});f.restore()
    assert(f.pawn.bHidden and not f.pawn.collision and not f.pawn.bCanBeDamaged,'custom prior flags are preserved exactly')
end)

test('missing optional perception component does not change the aligned pose or restoration',function()
    local f=fixture({noPerception=true});f.update({X=9012,Y=1993,Z=10083})
    equal(f.pawn.position,{X=9000,Y=2000,Z=10000})
    assert(f.unregistered==0 and f.registered==0 and f.pawn.bHidden and not f.pawn.collision)
    f.restore();equal(f.pawn.position,{X=1000,Y=-2000,Z=3000})
    assert(f.registered==0 and not f.pawn.bHidden and f.pawn.collision)
end)

test('same module new flight captures a fresh native eye offset without retaining the old lease',function()
    local f=fixture();f.update({X=9012,Y=1993,Z=10083});local old=f.s.npcAnchor
    f.restore();f.pawn.position={X=-4000,Y=5000,Z=6000};f.s.origin={x=-40.05,y=50.20,z=61.60}
    f.update({X=-4005,Y=5020,Z=6160})
    assert(f.s.npcAnchor~=old,'new flight has a new anchor identity')
    equal(f.s.npcAnchor.viewOffset,{X=-5,Y=20,Z=160},'new entry captures current view and root')
    f.update({X=995,Y=2020,Z=11160});equal(f.pawn.position,{X=1000,Y=2000,Z=11000})
    f.module.update(f.s,false,{X=995,Y=2020,Z=11160})
    equal(f.pawn.position,{X=-4000,Y=5000,Z=6000},'disable restores this flight rather than previous flight')
    assert(f.s.npcAnchor==nil and f.registered==2 and f.unregistered==2)
end)
print('PASS '..total..' NPC anchor view-origin groups; injected public bindings only')
