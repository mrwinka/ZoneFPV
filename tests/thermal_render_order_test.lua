local name='r.CustomDepth.Order'
local ids=0
local function object()
    ids=ids+1
    return {id=ids,IsValid=function()return true end,GetAddress=function(self)return self.id end}
end
local function fixture(value)
    local guard=dofile('mod/Scripts/visual_guard.lua')
    local s={world=object(),pc=object()}
    local system=object();local calls={};local beforeRead,beforeWrite
    function system:GetConsoleVariableIntValue(key)
        assert(key==name)
        if beforeRead then beforeRead()end
        return value
    end
    function system:ExecuteConsoleCommand(pc,command,owner)
        assert(pc==s.pc and owner==s.pc)
        calls[#calls+1]=command
        if beforeWrite then beforeWrite(command)end
        value=tonumber(command:match(' (%d)$'))
    end
    return guard,s,system,calls,function(v)value=v end,function()return value end,
        function(fn)beforeRead=fn end,function(fn)beforeWrite=fn end
end
for _,initial in ipairs({0,1,2})do
    local g,s,sys,calls,_,value=fixture(initial)
    for cycle=1,8 do
        assert(g.updateThermalOrder(s,sys,true))
        assert(value()==1)
        local count=#calls
        assert(g.updateThermalOrder(s,sys,true)and #calls==count,'active entry must not resend console writes')
        assert(g.restoreThermalOrder(s)and value()==initial)
    end
    assert(#calls==(initial==1 and 0 or 16),'exact one apply/restore pair per changed entry')
end
print('PASS render order0/1/2 is captured, read back and restored across8entries without redundant active writes')
do
    local g,s,sys,calls,set,value=fixture(2)
    assert(g.updateThermalOrder(s,sys,true));set(0)
    assert(g.restoreThermalOrder(s)and value()==0 and #calls==1,'foreign write must supersede owned setting')
end
do
    local g,s,sys,calls=fixture(2)
    assert(g.updateThermalOrder(s,sys,false)and #calls==0,'ordinary FPV must not change rendering order')
    assert(g.updateThermalOrder(s,sys,true));local original=s.pc;s.pc=object()
    assert(not g.restoreThermalOrder(s)and #calls==1,'changed owner must not use saved controller')
    s.pc=original;assert(g.restoreThermalOrder(s)and #calls==2)
end
print('PASS normal FPV is unchanged; foreign settings and changed owners are not overwritten')
do
    local g,s,sys,calls,set,value,read,write=fixture(2)
    write(function()set(1);error('applied but delivery failed')end)
    assert(not g.updateThermalOrder(s,sys,true)and value()==1)
    assert(s.visualGuard.cvars[name]==2,'ambiguous setter must retain restoration journal')
    local count=#calls
    assert(not g.updateThermalOrder(s,sys,true)and #calls==count,'failed setter is not retried every tick')
    write(nil);assert(g.restoreThermalOrder(s)and value()==2)
end
do
    local g,s,sys,calls,set,value,read=fixture(2)
    read(function()s.world=object()end)
    assert(not g.updateThermalOrder(s,sys,true)and #calls==0,'scope loss during initial read must prevent mutation')
end
do
    local g,s,sys,calls,set,value,read,write=fixture(2)
    write(function()s.world=object()end)
    assert(not g.updateThermalOrder(s,sys,true)and value()==1)
    assert(s.visualGuard.cvars[name]==2,'post-setter scope loss must retain scalar debt')
    local count=#calls
    assert(not g.restoreThermalOrder(s)and #calls==count)
end
for _,invalid in ipairs({-1,3,1.5,math.huge,0/0,'2',false})do
    local g,s,sys,calls=fixture(invalid)
    assert(not g.updateThermalOrder(s,sys,true)and #calls==0,'invalid read must never become a restoration value')
end
print('PASS ambiguous delivery retains debt; invalid reads and scope loss fail without unsafe retry')
do
    local g,s,sys,calls,set,value=fixture(2)
    assert(g.updateThermalOrder(s,sys,true));g.restore(s)
    assert(value()==2 and #calls==2 and not s.visualGuard,'ordinary visual teardown restores once')
end
do
    local g,s,sys,calls,set,value=fixture(2)
    assert(g.updateThermalOrder(s,sys,true))
    local captured=s.visualGuard.cvars
    g.abandon(s)
    assert(#calls==1 and captured[name]==2 and not s.visualGuard,
        'epoch abandon performs no saved UObject calls and leaves scalar recovery for main')
end
print('PASS normal teardown restores once; epoch abandon leaves only captured scalar recovery')
do
    local g,s,sys,calls,set,value,read,write=fixture(2)
    assert(g.updateThermalOrder(s,sys,true))
    write(function()error('temporary restore unavailable')end)
    g.restore(s)
    assert(not s.visualGuard and value()==1)
    write(nil)
    StaticFindObject=function(path)
        assert(path=='/Script/Engine.Default__KismetSystemLibrary');return sys
    end
    g.updateRecovery(10,s.world,s.pc)
    assert(value()==2,'failed exit restoration must retry through fresh idle context')
    StaticFindObject=nil
end
do
    local g,s,sys,calls,set,value=fixture(0)
    assert(g.updateThermalOrder(s,sys,true));g.abandon(s)
    set(2)
    StaticFindObject=function()return sys end
    g.updateRecovery(10,s.world,s.pc)
    assert(value()==2 and #calls==1,'fresh recovery must preserve a later foreign value')
    StaticFindObject=nil
end
print('PASS failed exit/epoch restoration retains scalar-only debt and retries with fresh idle authority')
