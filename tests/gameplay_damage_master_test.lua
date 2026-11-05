local f=assert(io.open('tests/drone_combat_test.lua','rb'));local text=f:read('*a');f:close()
local finish=assert(text:find("\ntest('all experiments disabled",1,true))
local prefix=text:sub(1,finish-1)
prefix=prefix:gsub("local combat=dofile%('mod/Scripts/drone_combat.lua'%)",[=[local combat
if arg[1]then local f=assert(io.open(arg[1],'rb'));local t=f:read('*a');f:close();combat=assert(load(t,'@mod/Scripts/drone_combat.lua'))()
else combat=dofile('mod/Scripts/drone_combat.lua')end]=],1)
prefix=prefix:gsub('local function test%(name,fn%) fn%(%)%;count=count%+1%;print%(\'PASS \'%.%.name%) end',
    "local function test(name,fn)if not arg[2]or arg[2]==name then fn();count=count+1;print('PASS '..name)end end",1)
local cases=[=[
local function native(deltas)
    combat.nativeBridge={new=function()return{arm=function()return true end,
        update=function()return table.remove(deltas,1)or{incoming=0,hits=0,amount=0,source=0,buttstockHits=0}end,
        disarm=function()return true end}end}
    combat.aggression={start=function()return{activate=function()end,update=function()end,restore=function()return true end}end}
    combat.buttstockGuard={new=function()return{hit=function()end,update=function()end,restore=function()end}end}
end
test('master',function()
    for _,reaction in ipairs({false,true})do for _,anomaly in ipairs({false,true})do
        native({});local s=fixture();local opts={droneHP=false,reaction=reaction,anomalyDamage=anomaly}
        local g=combat.start(s,opts)
        assert(not g.enabled and combat.damage(s,90,'incoming native attack')==0 and combat.damage(s,90,'anomaly')==0
            and combat.impact(s,40,0,5)==0 and g.health==100,'Durability OFF must be the master even with reaction/anomaly ON')
        combat.update(s,opts,.1,1);assert(not g.enabled and g.health==100);combat.restore(s)
    end end
end)
test('native-pending',function()
    local deltas={};native(deltas);local s,p=fixture();local opts={droneHP=true,reaction=true,anomalyDamage=true}
    local g=combat.start(s,opts)
    deltas[1]={incoming=1,hits=1,amount=25,source=48,buttstockHits=0};combat.update(s,opts,.1,1)
    assert(g.health==75 and g.hits==1)
    opts.droneHP=false;combat.configure(s,opts)
    deltas[1]={incoming=3,hits=3,amount=75,source=2,buttstockHits=0};combat.update(s,opts,.1,2)
    assert(g.health==75 and g.hits==1 and not p.bCanBeDamaged,'OFF still shields the owned body but consumes attack counters without damage')
    -- A pending producer receipt from time spent OFF is not an ON hit.
    opts.droneHP=true;combat.configure(s,opts)
    deltas[1]={incoming=2,hits=2,amount=50,source=5,buttstockHits=0};combat.update(s,opts,.1,3)
    assert(g.health==75 and g.hits==1,'Re-enabling must not replay a cumulative OFF receipt')
    deltas[1]={incoming=1,hits=1,amount=25,source=5,buttstockHits=0};combat.update(s,opts,.1,4)
    assert(g.health==50 and g.hits==2);combat.restore(s);assert(p.bCanBeDamaged)
end)
test('queued-callbacks',function()
    native({});combat.nativeBridge=nil;local handlers={};local oldReg,oldUnreg=RegisterHook,UnregisterHook
    RegisterHook=function(path,callback)handlers[path]=callback;return 1,2 end
    UnregisterHook=function(path)handlers[path]=nil end
    local okay,why=xpcall(function()
        local s,p=fixture();local opts={droneHP=true,reaction=true};local g=combat.start(s,opts)
        local function param(value)return{value=value,get=function(t)return t.value end,set=function(t,v)t.value=v end}end
        local function hit(amount)
            local damage,armor,bleeding,chance=param(amount),param(5),param(3),param(1)
            handlers['/Script/Stalker2.Obj:ReceiveDamage']({get=function()return p end},damage,{},armor,{},bleeding,chance,{})
            assert(damage.value==0 and armor.value==0 and bleeding.value==0 and chance.value==0,'OFF must not release native body protection')
        end
        hit(25);assert(#g.pendingHits==1)
        opts.droneHP=false;combat.configure(s,opts);hit(50)
        assert(#g.pendingHits==0 and combat.damage(s,50,'anomaly')==0)
        combat.update(s,opts,.1,1);assert(g.health==100 and g.hits==0)
        opts.droneHP=true;combat.configure(s,opts);combat.update(s,opts,.1,2);assert(g.health==100)
        hit(25);combat.update(s,opts,.1,3);assert(g.health==75 and g.hits==1)
        combat.restore(s);assert(not next(handlers)and p.bCanBeDamaged)
    end,debug.traceback)
    RegisterHook,UnregisterHook=oldReg,oldUnreg;assert(okay,why)
end)
test('carrier',function()
    for _,noclip in ipairs({false,true})do
        native({});local s,p,c,w=fixture();local opts={droneHP=true,reaction=true,carrier=false,noclip=noclip}
        local g=combat.start(s,opts);s.flight.p={x=1000,y=2000,z=3000};combat.update(s,opts,.1,1)
        assert(not g.proxy and not g.reactionReady and not next(w)and p.p.X==10,'ALT carrier OFF must not move a body proxy or create a drone-position simulation anchor')
        combat.restore(s)
        native({});s,p,c,w=fixture();opts={droneHP=false,reaction=true,carrier=true,noclip=noclip}
        g=combat.start(s,opts);assert(g.proxy and g.reactionReady and p.p.X==100)
        s.flight.p.x=1000;combat.update(s,opts,.1,2);assert(p.p.X==100000 and g.health==100)
        opts.carrier=false;combat.update(s,opts,.1,3)
        assert(not g.proxy and not g.reactionReady and p.p.X==10 and p.bCanBeDamaged and c.mode==3)
        local writes=w.position;s.flight.p.x=3000;combat.update(s,opts,.1,4);assert(w.position==writes)
        combat.restore(s)
    end
end)
print('PASS '..count..' master durability, pending producer and ALT carrier groups')
]=]
assert(load(prefix..'\n'..cases,'@tests/gameplay_damage_master_test.lua'))()
