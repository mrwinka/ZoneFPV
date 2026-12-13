local ui=dofile('mod/Scripts/player_ui.lua')
local wideScans,nameCalls,subtitleScans,hudScans=0,0,0,0
local function forbiddenName()
    nameCalls=nameCalls+1;error('live UObject name conversion forbidden')
end
local world={IsValid=function()return true end,GetAddress=function()return 9 end}
local widget={opacity=.6,visibility=0}
function widget:GetVisibility()return self.visibility end
function widget:SetVisibility(v)self.visibility=v end
function widget:IsValid()return not self.invalid end
function widget:GetWorld()return self.world or world end
function widget:GetAddress()return 10 end
function widget:GetRenderOpacity()return self.opacity end
function widget:SetRenderOpacity(v)self.opacity=v end
widget.GetFullName=forbiddenName
local function makeHud(id,opacity,visibility,ownerWorld)
    local hud={opacity=opacity,visibility=visibility,world=ownerWorld or world,sets=0,
        children={compass={visibility=2,opacity=.3},crosshair={visibility=0,opacity=.8}}}
    function hud:GetVisibility()return self.visibility end
    function hud:SetVisibility(v)self.sets=self.sets+1;self.visibility=v end
    function hud:IsValid()return not self.invalid end
    function hud:GetWorld()return self.world end
    function hud:GetAddress()return id end
    function hud:GetRenderOpacity()return self.opacity end
    function hud:SetRenderOpacity(v)self.sets=self.sets+1;self.opacity=v end
    hud.GetFullName=forbiddenName
    return hud
end
local hud=makeHud(20,.45,4)
local hudRoots={hud}
FindAllOf=function(name)
    if name=='SubtitleView' then subtitleScans=subtitleScans+1;return {widget} end
    if name=='PlayerGameHUDView' then hudScans=hudScans+1;return hudRoots end
    wideScans=wideScans+1;error('broad UI lookup forbidden: '..name)
end
local game={subtitles=true}
function game:AreSubtitlesEnabled()return self.subtitles end
function game:SetSubtitlesEnabled(v)self.subtitles=v end
local s={pc={bShowMouseCursor=true},world=world}
ui.update(s,0,game,false)
assert(s.pc.bShowMouseCursor and not game.subtitles and widget.opacity==0,
    'HUD suppression must leave the native cursor/input mode untouched')
assert(hud.opacity==0 and hud.visibility==1,'native gameplay HUD root must be suppressed during FPV')
s.pc.bShowMouseCursor=true;ui.update(s,.1,game,true)
assert(s.pc.bShowMouseCursor,'native menu must not have its cursor suppressed')
ui.update(s,.2,game,false);assert(s.pc.bShowMouseCursor)
ui.restore(s,game)
assert(s.pc.bShowMouseCursor and game.subtitles and widget.opacity==.6 and widget.visibility==0)
assert(hud.opacity==.45 and hud.visibility==4,'native HUD must restore its original opacity and nondefault visibility')
assert(hud.children.compass.visibility==2 and hud.children.compass.opacity==.3
    and hud.children.crosshair.visibility==0 and hud.children.crosshair.opacity==.8,
    'HUD suppression and restoration must preserve individual child preferences')
s.pc.bShowMouseCursor=false;game.subtitles=false
ui.update(s,1,game,false);ui.restore(s,game)
assert(not s.pc.bShowMouseCursor and not game.subtitles)
local foreign={IsValid=function()return true end,GetAddress=function()return 99 end}
widget.world=nil;widget.opacity=.8;widget.visibility=0
ui.update(s,2,game,false);assert(widget.opacity==0)
widget.world=foreign;ui.update(s,2.5,game,false)
assert(widget.opacity==.8 and widget.visibility==0 and not s.playerUI.widgets[10],'valid widgets moved to another world must restore')
ui.restore(s,game)
widget.world=nil;ui.update(s,3,game,false)
s.world=foreign;ui.update(s,3.1,game,false)
assert(widget.opacity==.8 and not s.playerUI.widgets[10],'world changes must release old UI before capturing the new world')
ui.restore(s,game)
print('PASS UI restoration preserves both enabled and disabled preferences')
-- Independent visibility restoration must survive an optional opacity failure.
s.world=world;widget.world=nil;widget.opacity=.7;widget.visibility=0
s.pc.bShowMouseCursor=true;game.subtitles=true
ui.update(s,4,game,false);assert(widget.opacity==0 and widget.visibility==1)
local opacitySetter=widget.SetRenderOpacity
widget.SetRenderOpacity=function()error('injected opacity restore failure')end
ui.restore(s,game)
assert(widget.visibility==0 and s.pc.bShowMouseCursor and game.subtitles and not s.playerUI)
assert(hud.opacity==.45 and hud.visibility==4,'a subtitle restore error must not prevent native HUD restoration')
widget.SetRenderOpacity=opacitySetter
print('PASS widget visibility and subtitles restore independently of opacity failure; native cursor remains untouched')

-- Root suppression must never turn an initially hidden HUD on after flight.
local hiddenHud=makeHud(21,0,2)
hudRoots={hiddenHud}
ui.update(s,5,game,false)
assert(hiddenHud.opacity==0 and hiddenHud.visibility==1)
ui.update(s,5.1,game,false)
ui.restore(s,game)
assert(hiddenHud.opacity==0 and hiddenHud.visibility==2,'an initially hidden native HUD must stay hidden')
print('PASS an initially hidden gameplay HUD keeps its original state')

-- A recreated HUD during FPV gets its own snapshot; valid former roots restore too.
local oldHud=makeHud(22,.55,0)
local replacementHud=makeHud(23,.75,3)
local foreignHud=makeHud(24,.9,0,foreign)
hudRoots={oldHud,foreignHud}
ui.update(s,6,game,false)
assert(oldHud.opacity==0 and oldHud.visibility==1)
assert(foreignHud.opacity==.9 and foreignHud.visibility==0 and foreignHud.sets==0,
    'foreign-world native HUD roots must remain untouched')
hudRoots={replacementHud,foreignHud}
ui.update(s,6.5,game,false)
assert(replacementHud.opacity==0 and replacementHud.visibility==1,'replacement native HUD must be suppressed')
ui.restore(s,game)
assert(oldHud.opacity==.55 and oldHud.visibility==0
    and replacementHud.opacity==.75 and replacementHud.visibility==3,
    'each native HUD root must restore its own original state')
assert(foreignHud.sets==0,'native HUD restoration must not alter foreign-world roots')
print('PASS replacement gameplay HUD roots restore independently and foreign worlds are ignored')

-- An optional native HUD failure must not strand subtitles or another HUD root.
local failingHud=makeHud(25,.65,4)
local healthyHud=makeHud(26,.85,0)
hudRoots={failingHud,healthyHud}
widget.opacity=.6;widget.visibility=0;s.pc.bShowMouseCursor=true;game.subtitles=true
ui.update(s,7,game,false)
local failingOpacitySetter=failingHud.SetRenderOpacity
failingHud.SetRenderOpacity=function()error('injected HUD opacity restore failure')end
ui.restore(s,game)
assert(failingHud.visibility==4,'native HUD visibility restore must survive opacity restore failure')
assert(healthyHud.opacity==.85 and healthyHud.visibility==0,'another native HUD root must restore after a peer failure')
assert(widget.opacity==.6 and widget.visibility==0 and s.pc.bShowMouseCursor and game.subtitles and not s.playerUI,
    'native HUD restoration errors must not strand subtitles, cursor or preferences')
failingHud.SetRenderOpacity=failingOpacitySetter

local unsupportedHud=makeHud(27,.35,0)
unsupportedHud.GetRenderOpacity=function()error('injected unsupported HUD getter')end
local supportedAfterError=makeHud(28,.5,3)
hudRoots={unsupportedHud,supportedAfterError}
ui.update(s,8,game,false)
assert(widget.opacity==0 and widget.visibility==1 and not game.subtitles,
    'an unsupported native HUD API must not prevent subtitle suppression')
assert(supportedAfterError.opacity==0 and supportedAfterError.visibility==1,
    'an unsupported native HUD snapshot must not prevent capture of a later supported root')
local laterHud=makeHud(29,.4,0)
hudRoots={unsupportedHud,supportedAfterError,laterHud}
ui.update(s,8.5,game,false)
assert(laterHud.opacity==0 and laterHud.visibility==1,
    'an unsupported native HUD snapshot must not disable future scans')
ui.restore(s,game)
assert(unsupportedHud.sets==0 and widget.opacity==.6 and widget.visibility==0 and game.subtitles,
    'unsupported native HUD roots must remain untouched while supported UI restores')
assert(supportedAfterError.opacity==.5 and supportedAfterError.visibility==3
    and laterHud.opacity==.4 and laterHud.visibility==0,'supported roots captured around API failures must restore')
print('PASS native HUD API and restoration errors remain isolated from supported UI')

-- Repeated scans across the former two-second fallback interval must rely on
-- native classes and subtitle preferences, never an arbitrary widget's name.
hud=makeHud(30,.42,4);hudRoots={hud}
widget.opacity=.6;widget.visibility=0;s.pc.bShowMouseCursor=true;game.subtitles=true
for _,now in ipairs({10,12,14})do
    ui.update(s,now,game,false)
    assert(widget.opacity==0 and widget.visibility==1 and not game.subtitles)
    assert(hud.opacity==0 and hud.visibility==1)
    assert(wideScans==0 and nameCalls==0,'known native UI must hide without UserWidget lookup or object names')
end
ui.restore(s,game)
assert(widget.opacity==.6 and widget.visibility==0 and hud.opacity==.42 and hud.visibility==4)
assert(game.subtitles and s.pc.bShowMouseCursor and not s.playerUI)
assert(subtitleScans>3 and hudScans==subtitleScans and wideScans==0 and nameCalls==0)
print('PASS known subtitles and HUD hide/restore across repeated scans without broad lookup or native name conversion')
local notifications={}
NotifyOnNewObject=function(path,callback)assert(not notifications[path]);notifications[path]=callback end
hudRoots={hud};widget.invalid=false;widget.world=nil
ui.update(s,100,game,false)
local scanCount=subtitleScans+hudScans
for i=1,100 do ui.update(s,100+i*.1,game,false)end
assert(subtitleScans+hudScans==scanCount,'construction support removes periodic global UI searches')
local fresh=makeHud(300,.55,0)
notifications['/Script/Stalker2.PlayerGameHUDView'](fresh)
assert(fresh.opacity==.55,'construction callback never reads or modifies a widget')
ui.update(s,111,game,false)
assert(fresh.opacity==0 and fresh.visibility==1)
ui.restore(s,game)
assert(fresh.opacity==.55 and fresh.visibility==0)
notifications['/Script/Stalker2.PlayerGameHUDView']({IsValid=function()error('expired notification must stay inert')end})
ui.update(s,112,game,false);ui.restore(s,game)
ui.update(s,113,game,false)
local initializing=makeHud(301,.65,4)
local ready=false
function initializing:GetWorld()return ready and world or nil end
notifications['/Script/Stalker2.PlayerGameHUDView'](initializing)
local retryScans=subtitleScans+hudScans
ui.update(s,113.01,game,false)
assert(initializing.opacity==.65 and initializing.visibility==4,'initializing HUD must stay untouched until its world exists')
ready=true;ui.update(s,113.05,game,false)
assert(initializing.opacity==.65,'initialization retries must wait instead of reading native state every frame')
ui.update(s,113.12,game,false)
assert(initializing.opacity==0 and initializing.visibility==1,'streamed HUD must be captured once construction publishes its world')
local expired=makeHud(303,.5,0)
notifications['/Script/Stalker2.PlayerGameHUDView'](expired)
ui.update(s,113.13,game,false)
expired.IsValid=function()error('expired native wrapper')end
assert(pcall(ui.update,s,113.14,game,false),'expired native validity errors must not escape the UI update')
local unfinished=makeHud(302,.7,0)
local worldReads=0
function unfinished:GetWorld()worldReads=worldReads+1;return nil end
notifications['/Script/Stalker2.PlayerGameHUDView'](unfinished)
for n=1,100 do ui.update(s,113.2+n*.2,game,false)end
assert(worldReads<=11 and #s.playerUI.pending==0,'unfinished construction retries must expire within a bounded budget')
assert(subtitleScans+hudScans==retryScans,'construction retries must not restart global UI searches')
ui.restore(s,game)
assert(initializing.opacity==.65 and initializing.visibility==4,'delayed construction must preserve the original HUD snapshot')
NotifyOnNewObject=nil
print('PASS streamed HUD notifications, exact restoration and one initial lookup per supported flight')

-- Cursor visibility is not relative mouse capture. Native PDA/focus transitions
-- can change both while the HUD is hidden. Replaying the flight-entry cursor
-- value at exit strands the mouse at a screen edge even with no camera clamp.
local function captureController(initial)
    local cursor,reads,writes=initial,0,0
    local pc={relative=not initial,yaw=0,mouseX=0,
        PlayerCameraManager={ViewYawMin=17,ViewYawMax=311,ViewPitchMin=-73,ViewPitchMax=82}}
    setmetatable(pc,{
        __index=function(_,key)
            if key=='bShowMouseCursor'then reads=reads+1;return cursor end
        end,
        __newindex=function(self,key,value)
            if key=='bShowMouseCursor'then
                writes=writes+1;cursor=value
                if value then self.relative=false end
            else rawset(self,key,value)end
        end,
    })
    function pc:nativeUI(open)
        cursor=open;self.relative=not open;self.mouseX=0
    end
    function pc:mouse(delta)
        if self.relative then self.yaw=self.yaw+delta
        else
            local x=math.max(-100,math.min(100,self.mouseX+delta))
            self.yaw=self.yaw+x-self.mouseX;self.mouseX=x
        end
    end
    function pc:counts()return reads,writes end
    return pc
end
local native=captureController(true)
local flight={world=world,pc=native}
ui.update(flight,200,game,false)
native:nativeUI(false) -- native closes its UI after FPV entry; capture is back
ui.update(flight,200.1,game,false)
ui.restore(flight,game)
for _=1,12 do native:mouse(100)end
assert(native.yaw==1200 and native.relative,
    'a stale true cursor snapshot must not release native relative capture on FPV exit')
local reads,writes=native:counts()
assert(reads==0 and writes==0,'FPV HUD code must not snapshot, suppress or restore the native cursor')
local limits=native.PlayerCameraManager
assert(limits.ViewYawMin==17 and limits.ViewYawMax==311 and limits.ViewPitchMin==-73 and limits.ViewPitchMax==82,
    'native camera/aiming constraints are unrelated to viewport capture and must remain unchanged')

native=captureController(false);flight={world=world,pc=native}
ui.update(flight,201,game,false)
native:nativeUI(true) -- PDA opens while FPV is held
ui.update(flight,201.1,game,true)
ui.update(flight,201.2,game,false) -- one bridge callback may lag the native PDA
assert(native.bShowMouseCursor and not native.relative,'a delayed menu sample must not hide the native PDA cursor')
ui.restore(flight,game)
assert(native.bShowMouseCursor,'FPV exit must not replay false over an open native menu')
native:nativeUI(false)
for _=1,12 do native:mouse(100)end
assert(native.yaw==1200 and native.relative,'PDA close after FPV exit must retain unbounded relative mouse input')
reads,writes=native:counts();assert(writes==0)

native=captureController(false);flight={world=world,pc=native}
ui.update(flight,202,game,false)
native:nativeUI(true) -- focus loss may temporarily expose an OS/native cursor
ui.update(flight,202.1,game,false)
native:nativeUI(false) -- native focus return reacquires viewport capture
ui.update(flight,202.2,game,false)
ui.restore(flight,game)
for _=1,12 do native:mouse(100)end
reads,writes=native:counts()
assert(native.yaw==1200 and reads==0 and writes==0,
    'AltTab capture recovery must remain owned by the native viewport across flight restoration')
print('PASS FPV/PDA/focus cursor ownership: no stale snapshot writes, delayed menu state safe, relative look turns 1200 degrees and native aiming limits preserved')

;(function()
    local identity=dofile('mod/Scripts/owner_context.lua').identity
    local classes={}
    for name,id in pairs({World=700,PC=701,HUD=702,Subtitle=703,Other=704})do
        classes[name]={IsValid=function()return true end,GetAddress=function()return id end}
    end
    local function object(id,name,kind)
        local value={id=id,name=name,class=classes[kind]}
        function value:IsValid()return not self.invalid end
        function value:GetAddress()return self.id end
        function value:GetFName()return self.name end
        function value:GetClass()return self.class end
        return value
    end
    local function controller(id,name,ownerWorld)
        local value=object(id,name,'PC');value.world=ownerWorld
        function value:GetWorld()return self.world end
        return value
    end
    local function view(id,name,kind,ownerWorld,owner,opacity,visibility)
        local value=object(id,name,kind)
        value.world,value.owner,value.opacity,value.visibility=ownerWorld,owner,opacity,visibility
        value.sets=0
        function value:GetWorld()return self.world end
        function value:GetOwningPlayer()return self.owner end
        function value:GetRenderOpacity()return self.opacity end
        function value:GetVisibility()return self.visibility end
        function value:SetRenderOpacity(v)self.sets=self.sets+1;self.opacity=v end
        function value:SetVisibility(v)self.sets=self.sets+1;self.visibility=v end
        return value
    end
    local function gameplay(initial)
        local value={subtitles=initial,sets=0}
        function value:AreSubtitlesEnabled()return self.subtitles end
        function value:SetSubtitlesEnabled(v)self.sets=self.sets+1;self.subtitles=v end
        return value
    end
    local function context(pc,ownerWorld)
        return {pc=pc,world=ownerWorld,pcID=identity(pc),worldID=identity(ownerWorld)}
    end
    local function scalarsOnly(value)
        if type(value)=='table'then
            for key,item in pairs(value)do assert(type(key)=='string'or type(key)=='number');scalarsOnly(item)end
        else assert(type(value)=='string'or type(value)=='number'or type(value)=='boolean','retired lease retained a native/function reference')end
    end
    local function copy(value)
        if type(value)~='table'then return value end
        local result={};for key,item in pairs(value)do result[key]=copy(item)end;return result
    end
    local oldWorld=object(800,'World_A','World');local oldPC=controller(801,'Player_A',oldWorld)
    local oldHUD=view(802,'HUD_A','HUD',oldWorld,oldPC,.42,4)
    local oldSubtitle=view(803,'Subtitles_A','Subtitle',oldWorld,nil,.73,0)
    local foreignPC=controller(804,'OtherPlayer',oldWorld)
    local foreignHUD=view(805,'HUD_Foreign','HUD',oldWorld,foreignPC,.92,3)
    FindAllOf=function(name)
        assert(name=='SubtitleView'or name=='PlayerGameHUDView')
        return name=='SubtitleView'and {oldSubtitle}or {oldHUD,foreignHUD}
    end
    local oldGame=gameplay(true);local oldContext=context(oldPC,oldWorld)
    local state={pc=oldPC,world=oldWorld,ownerContext=oldContext}
    ui.update(state,300,oldGame,false)
    assert(oldHUD.opacity==0 and oldSubtitle.opacity==0 and not oldGame.subtitles)
    assert(foreignHUD.sets==0,'normal suppression must leave a different controller native HUD untouched')
    local retired=state.playerUI;local trapped=0
    local function poison(value)
        for key,item in pairs(value)do if type(item)=='function'then value[key]=function()trapped=trapped+1;error('cached retired wrapper accessed: '..key)end end end
    end
    poison(oldHUD);poison(oldSubtitle);poison(oldWorld);poison(oldPC);poison(oldGame)
    local lease=ui.abandon(state)
    assert(lease and not state.playerUI and not retired.active and next(retired.widgets)==nil and #retired.pending==0 and trapped==0)
    assert(#lease.widgets==2);scalarsOnly(lease)
    local opaqueNotification=setmetatable({}, {__index=function()trapped=trapped+1;error('retired observer queried a new widget')end})
    notifications['/Script/Stalker2.PlayerGameHUDView'](opaqueNotification)
    assert(#retired.pending==0 and trapped==0,'retired construction observer must stay inert')
    local freshWorld=object(800,'World_A','World');local freshPC=controller(801,'Player_A',freshWorld)
    local freshHUD=view(802,'HUD_A','HUD',freshWorld,freshPC,0,1)
    local freshSubtitle=view(803,'Subtitles_A','Subtitle',freshWorld,freshPC,0,1)
    local freshContext=context(freshPC,freshWorld);local freshGame=gameplay(false)
    local scans=0
    FindAllOf=function(name)
        scans=scans+1;assert(name=='SubtitleView'or name=='PlayerGameHUDView')
        return name=='SubtitleView'and {freshSubtitle}or {freshHUD}
    end
    local originalLease=copy(lease)
    assert(ui.restoreFresh(lease,freshContext,freshGame))
    assert(freshHUD.opacity==.42 and freshHUD.visibility==4 and freshSubtitle.opacity==.73 and freshSubtitle.visibility==0)
    assert(freshGame.subtitles and scans==2 and trapped==0,'fresh recovery must restore without touching any cached native wrapper')
    assert(not ui.restoreFresh(lease,freshContext,freshGame)and scans==2,'a recovered lease must be consumed exactly once')
    print('PASS scalar-only UI retirement deactivates observers; exact fresh same-PC/world wrappers restore HUD/subtitles without cached native calls')

    for _,changed in ipairs({'pc','world'})do
        local candidate=copy(originalLease);local other=copy(freshContext)
        other[changed..'ID']='different '..changed
        other.pc=opaqueNotification;other.world=opaqueNotification
        FindAllOf=function()error('foreign epoch must not enumerate native objects')end
        assert(not ui.restoreFresh(candidate,other,opaqueNotification)and candidate.consumed and trapped==0)
    end
    local reused=view(802,'HUD_Recycled','HUD',freshWorld,freshPC,0,1)
    local wrongClass=view(802,'HUD_A','Other',freshWorld,freshPC,0,1)
    local wrongWorld=view(802,'HUD_A','HUD',object(850,'OtherWorld','World'),freshPC,0,1)
    local wrongOwner=view(802,'HUD_A','HUD',freshWorld,foreignPC,0,1)
    for _,candidate in ipairs({reused,wrongClass,wrongWorld,wrongOwner})do
        FindAllOf=function(name)return name=='PlayerGameHUDView'and {candidate}or {}end
        assert(ui.restoreFresh(copy(originalLease),freshContext,gameplay(false)))
        assert(candidate.sets==0,'reused/foreign widget must not receive a restoration setter')
    end
    FindAllOf=function()return {}end
    assert(ui.restoreFresh(copy(originalLease),freshContext,gameplay(false)))
    -- Later game writes supersede only their own held fields.
    freshHUD.opacity=.91;freshHUD.visibility=1;freshHUD.sets=0
    FindAllOf=function(name)return name=='PlayerGameHUDView'and {freshHUD}or {}end
    assert(ui.restoreFresh(copy(originalLease),freshContext,gameplay(false)))
    assert(freshHUD.opacity==.91 and freshHUD.visibility==4 and freshHUD.sets==1)
    print('PASS foreign PC/world recovery is Lua-only discard; reused names/classes, foreign owners/worlds and missing widgets remain untouched; later game fields preserved')

    local inspected=0;local many={}
    for index=1,ui.MAX_FRESH_WIDGETS+1 do
        many[index]=view(900+index,'Unrelated_'..index,'HUD',freshWorld,freshPC,0,1)
        many[index].IsValid=function()inspected=inspected+1;return true end
    end
    freshHUD.opacity=0;freshHUD.visibility=1;freshHUD.sets=0
    many[ui.MAX_FRESH_WIDGETS+1]=freshHUD
    scans=0;FindAllOf=function(name)scans=scans+1;assert(name=='SubtitleView'or name=='PlayerGameHUDView');return many end
    assert(ui.restoreFresh(copy(originalLease),freshContext,gameplay(false)))
    assert(scans==2 and inspected==ui.MAX_FRESH_WIDGETS*2 and freshHUD.sets==0,
        'fresh recovery must inspect at most 128 entries per known native class')
    assert(trapped==0)
    print('PASS fresh UI recovery performs exactly two narrow class lookups and caps actual widget identity checks at 256')

    local hooks={}
    RegisterHook=function(path,pre,post)
        hooks[path]={pre=pre,post=post};return 20,21
    end
    local subtitleClass=object(1300,'SubtitleView','Class')
    StaticFindObject=function(path)
        assert(path=='/Script/Stalker2.SubtitleView')
        return subtitleClass
    end
    local subtitle=view(1301,'Subtitles_FirstLine','Subtitle',freshWorld,freshPC,1,0)
    local text=view(1302,'SubtitleTextWidget','Text',freshWorld,freshPC,.9,0)
    subtitle.SubtitleTextWidget=text
    function subtitle:IsA(class)return class==subtitleClass end
    local flight={pc=freshPC,world=freshWorld,ownerContext=freshContext}
    local setting=gameplay(true)
    FindAllOf=function()return {}end
    ui.update(flight,400,setting,false)
    local function argument(value)
        return {value=value,set=function(self,new)self.value=new end}
    end
    local function callback(target)return {get=function()return target end}end
    hooks['/Script/UMG.UserWidget:AddToViewport'].post(callback(subtitle))
    assert(subtitle.opacity==0 and subtitle.visibility==1 and text.opacity==0 and text.visibility==1,
        'a new viewport subtitle and its text must be hidden in the same show call')
    local visibility,opacity,foreign=argument(0),argument(1),argument(1)
    hooks['/Script/UMG.Widget:SetVisibility'].pre(callback(subtitle),visibility)
    hooks['/Script/UMG.Widget:SetRenderOpacity'].pre(callback(text),opacity)
    hooks['/Script/UMG.Widget:SetRenderOpacity'].pre(callback(freshHUD),foreign)
    assert(visibility.value==1 and opacity.value==0 and foreign.value==1)
    ui.restore(flight,setting)
    assert(setting.subtitles and subtitle.opacity==1 and subtitle.visibility==0 and text.opacity==.9 and text.visibility==0)
    opacity.value=1;hooks['/Script/UMG.Widget:SetRenderOpacity'].pre(callback(text),opacity)
    assert(opacity.value==1,'subtitles resume normally after FPV')
    RegisterHook,StaticFindObject=nil,nil
    print('PASS real subtitle-view lifecycle hooks hold both root and text invisibility from mount through re-show and release on return')
end)()
