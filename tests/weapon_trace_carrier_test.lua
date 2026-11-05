-- Reuse the existing physical-carrier/native-Explosion fixture without copying
-- its production logic. Only retain each real SphereTrace output argument.
local source=arg[1]or'mod/Scripts/drone_weapons.lua'
local selector=arg[2]or'all'
local function read(path)local f=assert(io.open(path,'rb'));local b=f:read('*a');f:close();return b end
local prefix=assert(read('tests/drone_weapons_test.lua'):match('^(.-)local s=session%(%)'))
local function fixture()
    local env=setmetatable({},{__index=_G})
    env.os=setmetatable({getenv=function(name)
        if name=='ZFPV_WEAPONS_ADAPTER'then return source end
        return os.getenv(name)
    end},{__index=os})
    env.dofile=function(path)
        -- Baseline alias changes bytes only; retain the production source path
        -- so its unchanged relative imports exercise the same real modules.
        local chunk=path==source and'mod/Scripts/drone_weapons.lua'or path
        return assert(load(read(path),'@'..chunk,'t',env))()
    end
    local f=assert(load(prefix..[[
return {M=M,session=session,gameplay=gameplay,library=library,actors=actors,
    exploded=exploded,object=object,setTerrain=function(value)terrain=value end}
]],'@tests/drone_weapons_test.lua:fixture','t',env))()
    f.registry={};f.unique={};f.ignoreHistory={}
    local native=f.library.SphereTraceSingle
    function f.library:SphereTraceSingle(...)
        local context,a,b,radius,channel,complex,ignore,draw,out=...
        f.registry[#f.registry+1]=out;f.unique[out]=true
        local copy={};for i,v in ipairs(ignore)do copy[i]=v end
        f.ignoreHistory[#f.ignoreHistory+1]={context=context,ignore=copy}
        return native(self,...)
    end
    f.world=f.object{time=0};f.s=f.session(f.world)
    f.setTerrain{{axis='Z',value=0}}
    function f:start(charges)
        local state=self.M.start(self.s,{mode=2,grenade=1,charges=charges or 1},self.gameplay)
        assert(not state.failure and #state.ready>0)
        self.record=state.ready[#state.ready];return state
    end
    function f:step(i)
        self.record.body:advancePhysics(.05);self.world.time=i*.05
        self.M.update(0,self.gameplay,nil,self.world)
    end
    return f
end
local function count(t)local n=0;for _ in pairs(t)do n=n+1 end;return n end
local total=0
local function test(name,fn)
    if selector=='all'or selector==name then fn();total=total+1;print('PASS '..name)end
end

test('one-real-projectile-fuse-retains-four-out-carriers-not-one-set-per-guard',function()
    local f=fixture();f:start()
    assert(f.M.drop(f.s,f.gameplay))
    local actor=f.record.actor;local body=f.record.body
    assert(not actor.hidden and actor.collision and body.physics and body.asset.path:find('SM_gre_f1_no_tear',1,true),
        'release still uses the actual prepared visible physical StaticMeshActor, not just an ExplosionComponent')
    for i=1,60 do f:step(i)end
    assert(#f.registry>100 and #f.registry%4==0,'the real movement/fuse path must keep its full simple/complex/profile queries')
    assert(count(f.unique)==4,
        'A grenade movement guard must reuse its owned trace carrier throughout the fuse instead of leaking a fresh four-holder payload each update')
    assert(#f.exploded==1 and f.exploded[1].sid=='ExplosionF1','fuse must still invoke the native explosion once at the physical body')
    f.M.clear(f.s);f.world.time=5.1;f.M.update(0,f.gameplay,nil,f.world)
    assert(actor.dead and f.record.actor==nil and f.record.traceContext==nil,'destroy retires the plain trace carrier with its owned projectile')
    collectgarbage('collect')
    assert(count(f.unique)==4,'modeled registry retains only the four carrier payloads')
    print('MEASURED retained-OutHit model: native trace calls='..#f.registry..' unique holder payloads='..count(f.unique)..'; no FPS claim')
end)

test('current-valid-ignore-inputs-and-world-cleanup-do-not-adopt-old-context',function()
    local f=fixture();f:start();assert(f.M.drop(f.s,f.gameplay))
    local actor=f.record.actor;local pawn=f.s.pawn
    assert(f.ignoreHistory[1].ignore[1]==pawn and f.ignoreHistory[1].ignore[2]==actor)
    pawn.dead=true
    f:step(1)
    for i=#f.ignoreHistory-3,#f.ignoreHistory do
        local row=f.ignoreHistory[i]
        assert(row.context==actor and #row.ignore==1 and row.ignore[1]==actor,
            'cached plain carrier must refresh validity and omit a retired instigator on every real query')
    end
    assert(count(f.unique)==4)
    local calls=#f.registry
    f.M.update(0,f.gameplay,nil,f.object{time=1})
    assert(#f.registry==calls and actor.dead and f.record.traceContext==nil,
        'world change destroys the old projectile without issuing another old-context query')
end)

test('recycled-physical-body-starts-a-new-projectile-carrier-and-exit-keeps-released-fuse',function()
    local f=fixture();local state=f:start(3);assert(f.M.drop(f.s,f.gameplay))
    local previous=f.record.traceContext
    for i=1,60 do f:step(i)end
    f.world.time=5.1;f.M.update(0,f.gameplay,nil,f.world)
    assert(f.record.traceContext==nil and #state.recycled==1,'spent fuse releases its carrier before the Chaos body can be reused')
    for _=1,4 do f.M.prepare(f.s,f.gameplay,nil,true)end
    local second=state.ready[#state.ready]
    assert(second==f.record,'the owned recycled physical body must be the next prepared charge')
    assert(f.M.drop(f.s,f.gameplay))
    assert(second.traceContext~=nil and second.traceContext~=previous)
    f.M.clear(f.s)
    second.body:advancePhysics(.05);f.world.time=5.2;f.M.update(0,f.gameplay,nil,f.world)
    assert(not second.actor.dead,'ordinary FPV exit keeps an already released projectile independent')
    f.world.time=8.2;f.M.update(0,f.gameplay,nil,f.world)
    assert(#f.exploded==2,'post-exit fuse still fires exactly once')
    f.world.time=10.3;f.M.update(0,f.gameplay,nil,f.world)
    assert(second.actor==nil and second.traceContext==nil)
    assert(count(f.unique)<=8,'each of the two actual projectile lifetimes owns at most four holders')
end)

test('repeated-busy-drop-at-four-hz-cannot-starve-background-preparation',function()
    local f=fixture();f:start(0)
    assert(f.M.drop(f.s,f.gameplay));f.M.prepare(f.s,f.gameplay,nil,true)
    f.world.time=.25;assert(f.M.drop(f.s,f.gameplay));f.M.prepare(f.s,f.gameplay,nil,true)
    local accepted=2
    for i=1,40 do
        f.world.time=.25+i*.25
        f.M.update(0,f.gameplay,nil,f.world)
        local yes,why=f.M.drop(f.s,f.gameplay)
        if yes then accepted=accepted+1 else assert(why=='grenades_busy','only a genuinely empty prepared pool may defer this burst')end
        f.M.prepare(f.s,f.gameplay,nil,true)
    end
    assert(accepted>2,
        'Repeated grenades_busy requests must not mark a real release frame and starve every bounded preparation phase at four callbacks per second')
    f.M.clear(f.s);f.world.time=20;f.M.update(0,f.gameplay,nil,f.world)
end)

assert(total>0,'unknown weapon carrier test selector')
print('PASS '..total..' actual weapons trace-carrier groups; modeled bindings, not rendered Shipping proof')
