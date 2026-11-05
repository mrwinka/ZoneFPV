-- Execute the actual main pre-lease entry prefix and periodic God block with
-- the real God/anchor modules. Native command and controller bindings are mocks.
local path=arg[1]or'mod/Scripts/main.lua'
local f=assert(io.open(path,'rb'));local source=f:read('*a');f:close()
local first=assert(source:find('local function enter(p)',1,true))
local last=assert(source:find("    if not waiting then log('FPV transition phase=entry_requested",first,true))
local entry=source:sub(first,last-1)..'\nend\nreturn enter'
first=assert(source:find('    if not nextGodUpdate or tickNow>=nextGodUpdate then',1,true))
last=assert(source:find("    markStage('input and actions')",first,true))
local periodic=source:sub(first,last-1)
local god=dofile('mod/Scripts/god_mode.lua');local anchor=dofile('mod/Scripts/npc_anchor.lua')
local function pawn(flag)
    local p={bCanBeDamaged=flag,bHidden=false,position={X=0,Y=0,Z=0},collision=true}
    function p:K2_GetActorLocation()return self.position end
    function p:GetActorEnableCollision()return self.collision end
    function p:SetActorEnableCollision(v)self.collision=v end
    function p:SetActorHiddenInGame(v)self.bHidden=v end
    function p:K2_SetActorLocation(v)self.position=v;return true end
    return p
end
for _,baseline in ipairs({true,false})do
    local p=pawn(baseline);local controller={Pawn=p,IsMoveInputIgnored=function()return false end,IsLookInputIgnored=function()return false end}
    local commands,calls={},0
    local system={ExecuteConsoleCommand=function(_,_,command)commands[#commands+1]=command end}
    local realUpdate=god.update
    local env=setmetatable({clock=function()return 10 end,lastToggle=0,resourceGuard={level=0},
        localController={get=function()return controller end},pdaController=controller,
        StaticFindObject=function()return{IsGamePaused=function()return false end}end,
        helpers={GetKismetSystemLibrary=function()return system end},valid=function(v)return v~=nil end,
        input={controls=function()return{throttle=0}end},cfg={flight_mode='acro'},
        options={god=false},godState={},godMode={update=function(...)calls=calls+1;return realUpdate(...)end},
        log=function()end,tickNow=11}, {__index=_G})
    assert(load(entry,'@actual-main-prelease-god','t',env))()({})
    assert(env.godState.pawn==p and env.godState.damage==baseline,
        'main entry did not capture the ordinary damage baseline before flight shield acquisition')
    assert(#commands==2 and commands[1]=='XSetGodMode false')
    local s={pawn=p,pc=controller,origin={x=0,y=0,z=.8}}
    anchor.update(s,true,{X=1000,Y=1000,Z=2000});assert(not p.bCanBeDamaged)
    env.session=s;local count=calls
    assert(load(periodic,'@actual-main-god-poll','t',env))()
    assert(calls==count,'periodic God poll must not capture an owned anchor shield')
    anchor.restore(s);god.enforce_damage_flag(env.godState,p,false)
    assert(p.bCanBeDamaged==baseline,'teardown must restore ordinary vulnerability or a genuine protected baseline')
    -- Partial receiving-proxy setup is also a shield lease even before ready.
    p.bCanBeDamaged=false;s.combat={proxy={}};env.nextGodUpdate=nil;env.tickNow=12
    assert(load(periodic,'@actual-main-partial-proxy-god','t',env))()
    assert(calls==count,'a partial proxy must defer God polling before reactionReady')
    s.combat=nil;p.bCanBeDamaged=baseline;env.nextGodUpdate=nil;env.tickNow=13;env.options.god=true
    assert(load(periodic,'@actual-main-unowned-god','t',env))()
    assert(calls==count+1 and not p.bCanBeDamaged,'unshielded alternate-mode session still accepts a deliberate God change')
    realUpdate(env.godState,p,false,controller,system);assert(p.bCanBeDamaged==baseline)
end
print('PASS actual main pre-lease God capture, anchor/partial-proxy polling exclusion, ordinary OFF and genuine foreign protected baseline')
