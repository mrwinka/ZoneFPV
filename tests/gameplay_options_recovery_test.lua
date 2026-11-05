local function module(name)
    local path=arg[1]and(arg[1]..'/'..name)or('mod/Scripts/'..name)
    local f=assert(io.open(path,'r'));local text=f:read('*a');f:close()
    return assert(load(text,'@mod/Scripts/'..name))()
end
local options=module('world_options.lua');local god=module('god_mode.lua')
local anchor=dofile('mod/Scripts/npc_anchor.lua')
local count=0
local function test(name,fn)if not arg[2]or arg[2]=='all'or arg[2]==name then fn();count=count+1;print('PASS '..name)end end
test('native god OFF after reload',function()
    local flags={player=true,faction=true};local pawn={bCanBeDamaged=true,hp=100};local calls=0
    local system={ExecuteConsoleCommand=function(_,_,command)
        calls=calls+1
        if command=='XSetGodMode false'then flags.player=false
        elseif command=='XSetFactionGodMode Player false'then flags.faction=false
        elseif command=='XSetGodMode true'then flags.player=true
        elseif command=='XSetFactionGodMode Player true'then flags.faction=true else error(command)end
    end}
    local function hit()if not flags.player and not flags.faction and pawn.bCanBeDamaged then pawn.hp=pawn.hp-10 end end
    local s={};god.update(s,pawn,false,{},system);hit()
    assert(pawn.hp==90,'OFF left persistent native invulnerability active after Lua reload')
    god.update(s,pawn,false,{},system);assert(calls==2,'steady OFF must not issue per-frame commands')
    god.update(s,pawn,true,{},system);hit();assert(pawn.hp==90)
    god.update(s,pawn,false,{},system);hit();assert(pawn.hp==80 and calls==6)
    pawn.bCanBeDamaged=false -- an owned proxy temporarily shields this same pawn
    assert(god.enforce_damage_flag(s,pawn,false)and pawn.bCanBeDamaged)
    local replacement={bCanBeDamaged=false};god.update(s,replacement,false,{},system)
    assert(calls==8 and not replacement.bCanBeDamaged,'do not erase a genuine new pawn damage baseline')
    assert(not god.enforce_damage_flag(s,pawn,true),'old pawn cannot inherit replacement authority')
end)
test('noclip and alternate independent NPC residency',function()
    local old=io.open;local files={}
    io.open=function(path,mode)
        if mode=='r'and files[path]==nil then return nil end
        return {read=function()return files[path]end,write=function(_,text)files[path]=text;return true end,close=function()return true end}
    end
    local okay,why=xpcall(function()
        for _,noclip in ipairs({false,true})do for _,alt in ipairs({false,true})do
            local cfg=options.load('pref/')
            assert(options.save('pref/',cfg,'noclip',noclip)and options.save('pref/',cfg,'alternate',alt))
            cfg=options.load('pref/')
            local pawn={position={X=0,Y=0,Z=0},bHidden=false,bCanBeDamaged=true,collision=true}
            function pawn:K2_GetActorLocation()return self.position end
            function pawn:GetActorEnableCollision()return self.collision end
            function pawn:SetActorEnableCollision(v)self.collision=v end
            function pawn:SetActorHiddenInGame(v)self.bHidden=v end
            function pawn:K2_SetActorLocation(v)self.position=v;return true end
            local s={pawn=pawn,origin={x=0,y=0,z=.8}}
            anchor.update(s,cfg.npcs,{X=100000,Y=200000,Z=1000})
            assert((s.npcAnchor~=nil)==not alt,'NPC residency incorrectly depends on wall noclip')
            if not alt then assert(pawn.position.X==100000 and pawn.position.Z==920,'native eye follows drone while noclip is enabled')
            else assert(pawn.position.X==0 and pawn.collision,'ALT mode must not acquire an ordinary streaming anchor')end
            anchor.restore(s);assert(pawn.position.X==0 and pawn.position.Z==0 and pawn.bCanBeDamaged and pawn.collision)
        end end
    end,debug.traceback)
    io.open=old;assert(okay,why)
end)
print('PASS '..count..' actual gameplay option/recovery groups')
