-- Adapter contract, not proof of layout or game compatibility.
local M=dofile(arg[1] or 'mod/Scripts/pda_menu.lua')
local serial,created,callback=0,0
local world,pc,view,manager,hint,subsystem
local objects,classes,logs,commands,injections={}, {}, {}, {}, {}
local failFont=false
local ownershipReads,globalSearches=0,0
local nativeSeed,blueprintSeed=true,false
local missingEnhanced=false
local enumPDA,enumUpgrade,enumAvailable,enumColonOnly,enumReads=11,16,true,false,0
local missingUMG,existingWidgets={},{}
local snapshot
local pointer={X=0,Y=0}
local methods={}
function methods:IsValid()return not self.dead end
function methods:GetAddress()return self.id end
function methods:IsAnyClass()return self.className~=nil end
function methods:GetFullName()return self.fullNameOverride or (self.className and 'Class '..self.className or self.kind)end
function methods:GetClass()return self.class or classes.GenericUObject end
function methods:GetSuperStruct()return self.super end
function methods:GetWorld()return self.world or world end
function methods:GetOwningPlayer()ownershipReads=ownershipReads+1;if not self.ownerPending then return pc end end
function methods:GetOwningLocalPlayer()return nil end
function methods:GetVisibility()return self.visibility or 0 end
function methods:SetVisibility(v)self.visibility=v end
function methods:GetRenderOpacity()return self.opacity or 1 end
function methods:SetRenderOpacity(value)self.opacity=value end
function methods:GetParent()return self.parent end
function methods:GetOuter()return self.outer end
function methods:IsInViewport()return self.viewport or false end
function methods:RemoveFromParent()
    if self.parent and self.parent.children then
        for i,v in ipairs(self.parent.children)do if v==self then table.remove(self.parent.children,i);break end end
    end
    self.parent=nil;self.removed=true
end
function methods:SetText(v)self.text=v;self.textWrites=(self.textWrites or 0)+1 end
function methods:GetText()return self.text or ""end
function methods:SetHintText(v)self.hint=v end
function methods:HasKeyboardFocus()return self.keyboardFocus or false end
function methods:GetIsEnabled()return self.enabled~=false end
function methods:SetAutoWrapText(v)self.wrap=v end
function methods:SetFont(v)assert(not failFont,'Injected unsupported font');self.Font=v end
function methods:ForceLayoutPrepass()self.prepasses=(self.prepasses or 0)+1 end
function methods:GetDesiredSize()
    self.desiredReads=(self.desiredReads or 0)+1
    if self.desiredUnavailable then return {X=0,Y=0}end
    if self.desiredSize then return self.desiredSize end
    local size=self.Font.Size
    local maximum,lines=0,0
    for line in ((self.text or '')..'\n'):gmatch('(.-)\n')do
        local width=0
        for _,cp in utf8.codes(line)do width=width+size*(cp==0x57 and 1.15 or cp==0x69 and .35 or .82)end
        maximum=math.max(maximum,width);lines=lines+1
    end
    return {X=maximum,Y=math.max(1,lines)*size*1.6}
end
function methods:SetClipping(value)self.clipping=value end
function methods:SetColorAndOpacity(v)self.color=v;self.ColorAndOpacity=v end
function methods:SetBackgroundColor(v)self.color=v;self.backgroundColor=v end
function methods:SetForegroundColor(v)self.foregroundColor=v end
function methods:SetBrushColor(v)self.color=v end
function methods:SetPadding(v)self.padding=v end
function methods:SetHorizontalAlignment(v)self.halign=v end
function methods:SetVerticalAlignment(v)self.valign=v end
function methods:SetAnchors(v)self.anchors=v end
function methods:SetOffsets(v)self.offsets=v;self.offsetWrites=(self.offsetWrites or 0)+1 end
function methods:SetZOrder(v)self.z=v end
function methods:IsPressed()return self.pressed or false end
function methods:IsHovered()return self.hovered or false end
function methods:HasMouseCapture()return self.captured or false end
function methods:GetCachedGeometry()return {}end -- installed loader loses opaque native members
function methods:GetLocalSize()error('Opaque FGeometry must not cross Lua')end
function methods:AbsoluteToLocal()error('Opaque FGeometry must not cross Lua')end
function methods:GetMousePositionOnPlatform()error('Native query supplies a coherent pointer/geometry snapshot')end
function methods:SetRenderTransformPivot(v)self.pivot=v end
function methods:SetRenderTransformAngle(v)self.angle=v end
function methods:SetHeightOverride(v)self.heightOverride=v end
function methods:SetOrientation(v)self.orientation=v end
function methods:SetConsumeMouseWheel(v)self.consumeWheel=v end
function methods:GetScrollOffset()return self.scrollOffset or 0 end
function methods:SetScrollOffset(v)self.scrollOffset=v;self.scrollResets=(self.scrollResets or 0)+1 end
function methods:ScrollWidgetIntoView(widget,animate,destination,padding)
 assert(widget.parent==self.children[1]and not animate and destination==0 and padding==0,'Only owned list descendants enter view')
 self.scrolledWidget=widget;self.intoViewCalls=(self.intoViewCalls or 0)+1
end
function methods:SetMinValue(v)self.minValue=v end
function methods:SetMaxValue(v)self.maxValue=v end
function methods:SetStepSize(v)self.stepSize=v end
function methods:SetValue(v)self.value=v;self.valueWrites=(self.valueWrites or 0)+1 end
function methods:GetValue()return self.value or 0 end
function methods:SetSliderBarColor(v)self.barColor=v end
function methods:SetSliderHandleColor(v)self.handleColor=v end
function methods:GetActiveWidgetIndex()return self.index or 0 end
function methods:GetActiveWidget()return self.children and self.children[(self.index or 0)+1]end
function methods:GetChildrenCount()return #(self.children or {})end
function methods:GetChildAt(index)return self.children and self.children[index+1]end
function methods:SetActiveWidgetIndex(index)
    assert(self.children[index+1],'Selected page must exist')
    self.index=index;self.transitions=self.transitions or {};self.transitions[#self.transitions+1]=index
end
function methods:SetIsEnabled(value)self.enabled=value end
function methods:GetAllChildren()return self.children or {}end
function methods:GetColorAndOpacity()error('Shipping CommonTextObj does not expose this getter')end
function methods:GetFName()return {ToString=function()return self.kind:match('([^.:]+)$')or self.kind end}end
function methods:WasInputKeyJustPressed(k)
    if self.unavailablePress then error('JustPressed unavailable in UI focus')end
    local result=self.keys and self.keys[k.KeyName];if self.keys then self.keys[k.KeyName]=nil end;return result or false
end
function methods:IsInputKeyDown(k)
    if self.down~=nil then return self.down[k.KeyName]==true end
end
local function obj(kind)
    serial=serial+1;local o=setmetatable({id=serial,kind=kind,Font={Size=12}}, {__index=methods});objects[#objects+1]=o;return o
end
classes.GenericUObject=obj('GenericUObjectClass');classes.GenericUObject.className='/Script/Test.GenericUObject'
function methods:AddChild(child)
    child.parent=self;child.Slot=obj(self.kind=='Tabs'and 'HorizontalBoxSlot'or 'Slot')
    self.children=self.children or {};self.children[#self.children+1]=child;return child.Slot
end
methods.AddChildToOverlay=methods.AddChild
local function nativeTabFixture()
    local tab=obj('NativeTab');tab.class=obj('PDAButtonClass');tab.class.className='/Game/UI/W_TopBookButton.W_TopBookButton_C'
    tab.Button=obj('NativeButton');tab.ButtonText=obj('TextWidget');tab.ButtonText.CommonTextObj=obj('CommonTextBlock')
    tab.ButtonText.CommonTextObj.ColorAndOpacity={SpecifiedColor={R=.6,G=.6,B=.6,A=1},ColorUseRule=0}
    tab.SelectLine=obj('Image');tab.SelectLine.visibility=1;tab.Notify=obj('Image');tab.ButtonId='Map'
    tab.Slot=obj('HorizontalBoxSlot');tab.Slot.Padding={Left=4,Top=0,Right=4,Bottom=0}
    tab.Slot.class=obj('HorizontalBoxSlot');tab.Slot.class.className='/Script/UMG.HorizontalBoxSlot'
    tab.Slot.Size={SizeRule=1,Value=1};tab.Slot.HorizontalAlignment=0;tab.Slot.VerticalAlignment=0
    return tab
end
function methods:Create(context,class,owner)
    if class.className=='/Script/Stalker2.PDAPage'then
        assert(context==pc and owner==pc,'Native page requires local player ownership')
        created=created+1;local page=obj('OwnedPage');page.class=class;page.WidgetTree=obj('OwnedTree');return page
    end
    assert(context==pc and owner==pc and class.className:find('W_TopBookButton',1,true),'Create must initialize a cooked native tab for local player')
    created=created+1;local tab=nativeTabFixture();tab.class=class;return tab
end
function methods:SetSize(value)self.Size=value end
function methods:InitClickTransition(id)self.transition=id end
function methods:ClickMenuButton(id)
    for i,tab in ipairs(self.SlotContainer.children)do
        if tab.ButtonId==id then
            view.Switcher:SetActiveWidgetIndex(i-1)
            self.directClick=id
            for j,sibling in ipairs(self.SlotContainer.children)do sibling.SelectLine:SetVisibility(i==j and 0 or 2)end
            return
        end
    end
    error('Unknown native tab id')
end
local function nativeMove(panel,direction)
    panel.moveCalls=(panel.moveCalls or 0)+1
    panel.moveDirection=direction
    local tabs=panel.SlotContainer.children
    local current=view.Switcher:GetActiveWidgetIndex()
    for _=1,#tabs do
        current=current+direction
        if current<0 or current>=#tabs then
            if panel.bShouldLoopMove==false then return end
            current=current%#tabs
        end
        local tab=tabs[current+1]
        if tab:GetVisibility()~=1 and tab:GetVisibility()~=2 and tab:GetIsEnabled()then panel:ClickMenuButton(tab.ButtonId);return end
    end
end
function methods:MoveSelectSlotToPreviousSlot()nativeMove(self,-1)end
function methods:MoveSelectSlotToNextSlot()nativeMove(self,1)end
function methods:GetLocalPlayerSubSystemFromPlayerController(player,class)assert(player==pc);return subsystem end
function methods:InjectInputForAction(action,value,modifiers,triggers)
    assert(action==hint.OpenPDA.MimicButtonElement.InputAction and #modifiers==0 and #triggers==1)
    injections[#injections+1]=value.Value.X
end
FText=function(v)return v end;FName=function(v)return v end
StaticFindObject=function(path)
    if path=='/Script/Stalker2.EPDAPageType'or path=='/Script/Stalker2:EPDAPageType'then
        classes[path]=classes[path]or obj('EPDAPageType')
        classes[path].GetNameByValue=function(self,value)
            local names={[0]='Map','Journal','Notes','Upgrades','Statistic','Bestiary','Tutorial','GetCount'}
            return {ToString=function()return names[value]and 'EPDAPageType::'..names[value]or 'None'end}
        end
        classes[path].ForEachName=function(self,visit)
            for name,value in pairs({Map=0,Journal=1,Notes=2,Upgrades=3,Statistic=4,Bestiary=5,Tutorial=6,GetCount=7})do
                visit({ToString=function()return 'EPDAPageType::'..name end},value)
            end
        end
        return classes[path]
    end
    if path=='/Script/Stalker2.EWidgetNameEx'or path=='/Script/Stalker2:EWidgetNameEx'then
        enumReads=enumReads+1
        if not enumAvailable or enumColonOnly and path=='/Script/Stalker2.EWidgetNameEx'then return nil end
        classes[path]=classes[path]or obj('EWidgetNameEx')
        classes[path].ForEachName=function(self,visit)
            assert(self==classes[path],'Reflected enum iteration retains its UObject receiver')
            for name,value in pairs({MainMenu=0,PDA=enumPDA,Upgrade=enumUpgrade})do
                -- Shipping UE4SS supplies FName wrappers, not Lua strings.
                visit({ToString=function()return 'EWidgetNameEx::'..name end},value)
            end
        end
        return classes[path]
    end
    if missingEnhanced and path=='/Script/EnhancedInput.EnhancedInputLocalPlayerSubsystem'then return nil end
    if missingUMG[path]then return nil end
    classes[path]=classes[path]or obj(path)
    if path:match('^/Script/UMG%.')then classes[path].className=path end
    if path=='/Script/Stalker2.PDAPage'then classes[path].className=path end
    return classes[path]
end
StaticConstructObject=function(class,outer)
    created=created+1;assert(outer.kind=='OwnedTree','Content must use its own initialized page tree')
    local widget=obj(class.kind);widget.outer=outer
    if class.className=='/Script/UMG.EditableTextBox'then
        widget.WidgetStyle={TextStyle={Font={Size=12}},ForegroundColor={},BackgroundColor={},FocusedForegroundColor={},ReadOnlyForegroundColor={}}
        for _,state in ipairs({'Normal','Hovered','Focused','ReadOnly'})do widget.WidgetStyle['BackgroundImage'..state]={DrawAs=1,TintColor={}}end
    end
    return widget
end
NotifyOnNewObject=function(path,fn)
    assert(path=='/Script/Stalker2.PDAView'or path=='/Game/GameLite/FPS_Game/UIRemaster/PDA/W_PDABookView.W_PDABookView_C');callback=fn
end
FindAllOf=function(name)
    globalSearches=globalSearches+1
    if name=='PDAView'then return nativeSeed and {view}or {}end
    if name=='W_PDABookView_C'then return blueprintSeed and {view}or {}end
    if name=='UIBaseManager'then return {manager}end
    if name=='HudHintsPanel'then return {hint}end
    return existingWidgets[name]or {}
end
local function nativePages(host)
    host.bShouldEnableNavigation=true;host.bShouldEnableClick=true
    host.NavigationPanel.bShouldEnableClick=true
    host.NavigationPanel.PrevPageHint=obj('PreviousPageHint');host.NavigationPanel.NextPageHint=obj('NextPageHint')
    host.NavigationPanel.SlotContainer.children={};host.Switcher.children={}
    for i=1,7 do
        local tab=nativeTabFixture();tab.ButtonId=i==1 and 'Map'or 'Native'..i
        host.NavigationPanel.SlotContainer.children[i]=tab
        local page=obj('NativePage'..i);page.class=StaticFindObject('/Script/Stalker2.PDAPage');page.PDAPage=i-1;page.bOpenedFromDialog=false
        host.Switcher.children[i]=page
    end
end
local function setup(navigationKeys,phased)
    world=obj('World');pc=obj('PC');pc.Pawn=obj('PlayerPawn');view=obj('PDA');view.WidgetName=enumPDA;view.viewport=true;view.Container=obj('Overlay');view.Switcher=obj('Switcher');view.WidgetTree=obj('Tree')
    view.class=obj('W_PDABookView_C');view.class.className='/Game/GameLite/FPS_Game/UIRemaster/PDA/W_PDABookView.W_PDABookView_C'
    manager=obj('Manager');manager.OpenViews={view};hint=obj('Hint')
    view.NavigationPanel=obj('Navigation');view.NavigationPanel.SlotContainer=obj('Tabs');view.NavigationPanel.PDASectionSwitch=0
    nativePages(view)
    hint.OpenPDA=obj('OpenPDA');hint.OpenPDA.MimicButtonElement=obj('Mimic')
    hint.OpenPDA.MimicButtonElement.InputAction=obj('Action');hint.OpenPDA.MimicButtonElement.InputTrigger=obj('Trigger')
    subsystem=obj('Subsystem');created=0
    snapshot={cfg={flight_mode='acro'}}
    local instance
    instance=M.new{root='',synchronousControls=not phased,snapshot=function()return snapshot end,
        execute=function(command)commands[#commands+1]=command;return true end,log=function(m)logs[#logs+1]=m end,
        geometry={query=function(widget)
            widget.geometryReads=(widget.geometryReads or 0)+1
            if widget.geometryUnavailable then return nil,'native_geometry_unavailable'end
            local g=widget.geometry or(widget==instance.body and {width=1600,height=900,x=0,y=0,scale=1})or {width=640,height=40,x=0,y=0,scale=1}
            return {width=g.width,height=g.height,x=(pointer.X-g.x)/(g.scale or 1),y=(pointer.Y-g.y)/(g.scale or 1)}
        end},
        tool=function()return true end,navigationKeys=navigationKeys}
    return instance
end
-- LuaMadeSimple registers the EngineTick state, not Lua coroutine.create()
-- states. Model that shipping bridge contract for every native-shaped call.
local rejectedBridgeCalls,nativeBridgeCalls=0,0
local function nativeCall(fn)
    return function(...)
        local _,main=coroutine.running()
        if not main then rejectedBridgeCalls=rejectedBridgeCalls+1;error('unregistered UE4SS Lua state')end
        nativeBridgeCalls=nativeBridgeCalls+1
        return fn(...)
    end
end
for name,fn in pairs(methods)do methods[name]=nativeCall(fn)end
StaticFindObject=nativeCall(StaticFindObject)
StaticConstructObject=nativeCall(StaticConstructObject)
FindAllOf=nativeCall(FindAllOf)
FText=nativeCall(FText);FName=nativeCall(FName)
local rejectedState=coroutine.create(function()return methods.IsValid({})end)
local acceptedState,stateError=coroutine.resume(rejectedState)
assert(not acceptedState and tostring(stateError):find('unregistered UE4SS Lua state',1,true)and rejectedBridgeCalls==1,
 'Fixture must reject the real shipping bridge failure before exercising PDA construction')
rejectedBridgeCalls=0
local menu=setup()
assert(menu:update(1,pc)==true and created>0)
assert(menu.theme,table.concat(logs,'; ',math.max(1,#logs-3)))
assert(menu.theme.colors.page.R<.01 and menu.theme.colors.page.R>menu.theme.colors.page.G and menu.theme.colors.page.G>menu.theme.colors.page.B,'Field instrument matches native reddish charcoal instead of olive black')
assert(menu.title.widget.color.SpecifiedColor.R==menu.theme.colors.heading.R and menu.sidebarTitle.widget.color.SpecifiedColor.G==menu.theme.colors.heading.G,'Native heading cream is applied without changing title font or placement')
local footerCount=0
for _,widget in ipairs(objects)do
    local a=widget.Slot and widget.Slot.anchors
    if widget.outer==menu.pageHost.tree and a and a.Minimum.X==0 and a.Minimum.Y==.917 and a.Maximum.X==1 then
        footerCount=footerCount+1
        assert(widget.color==menu.theme.colors.footer and widget.color.A==1,'Footer uses the native opaque warm charcoal instead of tinting the page texture')
    end
end
assert(footerCount==1,'Shade matching retains one footer at its established position')
assert(menu.rowWidgets[1].caption.widget.color.SpecifiedColor.R==menu.theme.colors.text.R
    and menu.rowWidgets[1].value.widget.color.SpecifiedColor.G==menu.theme.colors.amber.G,'Cream captions and amber values are applied directly to owned labels')
assert(menu.rowWidgets[1].activate.widget.color.R==1 and menu.rowWidgets[1].activate.widget.color.G==1,'Parent button modulation cannot dim the styled child value')
assert(menu.rowWidgets[1].background.color==menu.theme.colors.rowActive and menu.rowWidgets[1].rule.color==menu.theme.colors.ruleActive)
assert(menu.rowWidgets[1].edge:GetVisibility()==3 and menu.rowWidgets[2].edge:GetVisibility()==2,'Only the selected row shows its decorative amber edge')
for _,edge in ipairs(menu.surfaceFrame)do assert(edge:GetVisibility()==3,'Instrument frame never intercepts menu input')end
for _,row in ipairs(menu.rowWidgets)do assert(row.rule:GetVisibility()==3,'Row rules never intercept slider/click input')end
assert(menu.sectionTabs[1].background.color==menu.theme.colors.tabActive and menu.sectionTabs[1].background:GetVisibility()==3)
assert(menu.sectionTabs[1].text.widget.color.SpecifiedColor==menu.theme.colors.tabText and menu.sectionTabs[2].background:GetVisibility()==3)
assert(menu.description.widget.Font.Size==13 and menu.description.widget.color.SpecifiedColor.R==menu.theme.colors.muted.R,'Description is restrained prose rather than a large bold control label')
local sectionSlot=menu.sectionTabs[1].widget.Slot.anchors
assert(sectionSlot.Minimum.X==.272 and sectionSlot.Minimum.Y==.115 and sectionSlot.Maximum.X==.272+.167,'Four compact concept tabs fit the content column')
assert(menu.scroll.Slot.anchors.Minimum.X==.272 and menu.scroll.Slot.anchors.Minimum.Y==.25,'Existing content column and vertical scroll position remain unchanged')
local initial=created
assert(menu.pageHost.widget.parent==view.Switcher and menu.pageHost.tree.RootWidget==menu.root,
 'Content must be an initialized native page in the actual Switcher')
assert(menu.body.Slot.anchors.Minimum.Y==0 and menu.body.Slot.anchors.Maximum.Y==1,
 'Content uses native page bounds instead of guessed viewport coordinates')
assert(menu.pageHost.index==7 and menu.tab.widget.parent==view.NavigationPanel.SlotContainer and #view.NavigationPanel.SlotContainer.children==8,
 'ZoneFPV must join the native top row instead of using canvas coordinates')
assert(menu.buttons[1].widget==menu.tab.button and menu.tab.widget.ButtonId=='ZoneFPV')
local nativeSelectedColor={SpecifiedColor={R=1,G=.62,B=.18,A=1},ColorUseRule=0}
menu.tab.widget.ButtonText.CommonTextObj.color=nativeSelectedColor
menu.tab.widget.SelectLine:SetVisibility(0);view.Switcher:SetActiveWidgetIndex(menu.pageHost.index);menu:update(1.01,pc)
assert(menu.active and view.Switcher:GetVisibility()==0,'Native Q/E selection must show its actual page without hiding Switcher')
assert(menu.tab.widget.ButtonText.CommonTextObj.color==nativeSelectedColor,'Native Q/E highlight must retain the game style')
menu.tab.widget.SelectLine:SetVisibility(2);view.Switcher:SetActiveWidgetIndex(0);menu:update(1.02,pc)
assert(not menu.active and view.Switcher:GetVisibility()==0,'Native Q/E deselection must use the game page')
menu.tab.button.pressed=true;menu.tab.button.hovered=true;menu:update(1.03,pc)
assert(not menu.active,'Top-row tab must activate on release')
menu.tab.button.pressed=false;menu:update(1.04,pc)
assert(menu.active and view.NavigationPanel.directClick=='ZoneFPV'and not view.NavigationPanel.transition,
 'Mouse release must select the page synchronously without the traversal timer')
menu.tab.widget.SelectLine:SetVisibility(2)
for i=1,100 do menu:update(1.04+i*.05,pc)end
assert(menu.active,'Underline animation must not close a selected page after several seconds')
assert(menu:requestOpen(1,pc)and menu.active and view.Switcher:GetVisibility()==0)
assert(view.NavigationPanel.directClick=='ZoneFPV','F6/direct open uses native synchronous selection')
for i=1,100 do assert(menu:update(1+i*.02,pc)==true)end
assert(created==initial,'Opening/refreshing must reuse widgets')
menu.row=2 -- Flight mode follows the new aircraft build selector.
pc.keys={Right=true};menu:update(4,pc)
assert(commands[#commands]=='FPVMode 3d','Native keyboard controls dispatch shared handler')
view.NavigationPanel.SlotContainer.children[1].Button.pressed=true
view.NavigationPanel:ClickMenuButton('Map');menu:update(4.05,pc)
assert(not menu.active,'Clicking the same native tab must leave ZoneFPV')
view.NavigationPanel.SlotContainer.children[1].Button.pressed=false;menu:requestOpen(4.06,pc)
view.Switcher:SetActiveWidgetIndex(0);menu:update(4.1,pc)
assert(not menu.active and view.Switcher:GetVisibility()==0,'Original page selection stays native')
menu:requestOpen(4.2,pc);manager.OpenViews={};view.viewport=false;menu:update(4.31,pc)
assert(not menu.active and view.Switcher:GetVisibility()==0,'Closing actual PDA must keep the native switcher intact')
assert(menu:requestOpen(5,pc)and injections[#injections]==1,'Opener uses game input action, not a guessed keyboard binding')
menu:update(5.2,pc);assert(injections[#injections]==0,'Injected input must be released')
manager.OpenViews={view};view.viewport=true;menu:update(5.31,pc)
assert(menu.active,'Pending request selects ZoneFPV after native PDA appears')
local ownedTab=menu.tab.widget
local ownedPage=menu.pageHost.widget
menu:destroy();assert(menu.root==nil and ownedTab.removed and ownedPage.removed and #view.NavigationPanel.SlotContainer.children==7 and #view.Switcher.children==7,
 'Detach must remove only the ZoneFPV tab and page')
menu=setup();failFont=true;assert(menu:update(10,pc)==true,'Actual PDA pauses flight even if panel construction fails')
local failedCount=created
for i=1,50 do assert(menu:update(10+i*.05,pc)==true)end
assert(created==failedCount,'Failed builds must not leak widgets in a retry loop')
failFont=false;menu:destroy()
menu=setup();menu:update(20,pc);menu:requestOpen(20,pc)
menu.title.widget.SetText=function()error('Injected update error')end
menu.title.lastText=nil;assert(menu:update(21,pc)==true);local failedUpdateCount=created
for i=1,50 do assert(menu:update(21+i*.05,pc)==true)end
assert(created==failedUpdateCount,'Failed updates must not recreate a bad widget tree every tick')
assert(view.Switcher:GetVisibility()==0 and view.Switcher:GetActiveWidgetIndex()==0,'Error cleanup must restore original PDA page')
menu:destroy()
nativeSeed=false;blueprintSeed=false
menu=setup();manager.OpenViews={};menu:update(80,pc)
assert(created==0,'Empty seed must not manufacture a PDA')
manager.OpenViews={view};assert(menu:update(81,pc)and created>0,'Already-open manager PDA must become a candidate even with empty native/BP seeds and no observer callback')
menu:destroy()
blueprintSeed=true;menu=setup();manager.OpenViews={}
assert(menu:update(82,pc)and created>0,'Exact cooked Blueprint class is a supported seed')
menu:destroy()
-- A technician/other BookView can have the same reflected child bindings and
-- an obsolete enum ordinal. It must never receive our native page or tab.
nativeSeed=false;blueprintSeed=false
menu=setup();view.class=obj('UpgradeView');view.class.className='/Script/Stalker2.UpgradeView'
assert(not menu:update(82.1,pc)and created==0,'WidgetName=11 cannot identify an unrelated native book as the PDA')
callback(view);assert(not menu:update(82.2,pc)and created==0,'A stale construction callback must also prove the actual PDA class')
menu:destroy()
nativeSeed=true
menu=setup();view.viewport=false
local upgrade=obj('Upgrade');upgrade.WidgetName=11;upgrade.class=obj('UpgradeView');upgrade.class.className='/Script/Stalker2.UpgradeView'
upgrade.viewport=true;upgrade.Container=obj('Overlay');upgrade.Switcher=obj('Switcher');upgrade.NavigationPanel=obj('Navigation')
manager.OpenViews={upgrade}
assert(not menu:update(82.25,pc)and created==0,'A closed cached PDA must not be extended while the technician screen is open')
menu:destroy()
menu=setup();view.class=obj('UpgradeView');view.class.className='/Script/Stalker2.UpgradeView'
assert(not menu:update(82.3,pc)and created==0,'FindAllOf seeds must not bypass actual class validation')
menu:destroy()
menu=setup();view.class=obj('PDAView');view.class.className='/Script/Other.PDAView'
assert(not menu:update(82.35,pc)and created==0,'A matching short class name from another package is not proof of PDA identity')
menu:destroy()
menu=setup();view.class=obj('PDAView');view.class.className='/Script/Stalker2:PDAView';view.class.fullNameOverride='Object /Script/Stalker2:PDAView'
assert(menu:update(82.36,pc)and created>0,'Installed UE4SS Object/colon spelling identifies the exact native PDA class')
menu:destroy()
nativeSeed=false;blueprintSeed=false
menu=setup();view.class.className='/Game/GameLite/FPS_Game/UIRemaster/PDA/W_PDABookView:W_PDABookView_C'
view.class.fullNameOverride='Object '..view.class.className
assert(menu:update(82.37,pc)and created>0,'Manager-hosted cooked PDA in installed Object/colon format must attach without class seeds or callbacks')
assert(table.concat(logs,'\n'):find('Exact PDA host accepted: class='..view.class.className,1,true),'The accepted concrete runtime class is recorded')
menu:destroy()
menu=setup();view.class.className='/Game/GameLite/FPS_Game/UIRemaster/PDA/W_PDABookView:W_PDABookView_C'
view.class.fullNameOverride='Object '..view.class.className;view.WidgetName=enumUpgrade
assert(not menu:update(82.38,pc)and created==0,'Recognizing the cooked colon class must not authorize the technician context')
menu:destroy()
menu=setup();view.class.className='/Game/Other/W_PDABookView:W_PDABookView_C'
assert(not menu:update(82.39,pc)and created==0,'A copied short cooked class name in another package is not an authorized PDA')
menu:destroy()
menu=setup();manager.OpenViews={}
for i=1,20 do
    local book=obj('OtherBook');book.WidgetName=enumPDA;book.class=obj('OtherBookClass')
    book.class.className='/Game/Other/Book'..i..':Book_C';book.Container=obj('Overlay');book.Switcher=obj('Switcher');book.NavigationPanel=obj('Navigation')
    manager.OpenViews[#manager.OpenViews+1]=book
end
local diagnosticStart=#logs
assert(not menu:update(82.391,pc)and created==0)
local exclusions=0
for i=diagnosticStart+1,#logs do if logs[i]:find('Native book excluded:',1,true)then exclusions=exclusions+1 end end
assert(exclusions==12,'Rejected live native books have a bounded twelve-class diagnostic')
local diagnosticEnd=#logs
for i=1,20 do menu:update(82.391+i*.1,pc)end
assert(#logs==diagnosticEnd,'Rejected-book diagnostics must not repeat during normal polling')
menu:destroy();nativeSeed=true
menu=setup();view.WidgetName=enumUpgrade
assert(not menu:update(82.4,pc)and created==0,'The technician context must be rejected even when it reuses the supported PDA class')
menu:destroy()
menu=setup();local actualPDAClass=obj('PDAView');actualPDAClass.className='/Script/Stalker2.PDAView'
view.class=obj('UpgradeBook');view.class.className='/Game/Other/Upgrade.W_UpgradeBook_C';view.class.super=actualPDAClass
assert(not menu:update(82.5,pc)and created==0,'Another book cannot inherit permission to extend the PDA from a shared native class')
menu:destroy()
-- A shipping update may shift both ordinals. Read the live enum by name and
-- keep the exact-class and technician-context barriers at the shifted values.
enumPDA,enumUpgrade,enumColonOnly=12,17,true
menu=setup();view.class=obj('PDAView');view.class.className='/Script/Stalker2:PDAView'
view.class.fullNameOverride='Object /Script/Stalker2:PDAView'
assert(menu:update(82.51,pc)and created>0,'Live PDA=12 from the colon enum path accepts the exact native colon PDA class')
local successfulEnumReads=enumReads
menu:update(82.71,pc)
assert(enumReads==successfulEnumReads,'Successful enum resolution is cached instead of iterated on every update')
menu:destroy()
menu=setup();view.WidgetName=enumUpgrade
assert(not menu:update(82.52,pc)and created==0,'Live Upgrade=17 remains excluded even when the technician reuses the exact PDA class')
menu:destroy()
enumAvailable=false
menu=setup();local beforeEnumReads=enumReads
assert(not menu:update(82.53,pc)and created==0,'An unavailable live enum fails closed without constructing or changing native menus')
assert(enumReads==beforeEnumReads+2,'Only the two known native enum paths are probed')
assert(table.concat(logs,'\n'):find('PDA extension paused: live EWidgetNameEx.PDA unavailable',1,true),'Missing enum gives an actionable PDA diagnostic')
for i=1,40 do menu:update(82.53+i*.1,pc)end
assert(enumReads==beforeEnumReads+2,'Missing enum retries are bounded to five seconds')
enumAvailable=true
assert(menu:update(87.54,pc)and created>0,'A loaded-later live enum recovers the PDA after the bounded retry')
menu:destroy()
enumPDA,enumUpgrade,enumColonOnly=11,16,false
-- A native screen can be replaced while its cached UObject wrapper/address
-- still reports valid. Do not navigate or remove any old cached controls.
for _,changed in ipairs({'class','WidgetTree','Container','Switcher','NavigationPanel','SlotContainer'})do
    menu=setup();assert(menu:update(82.6,pc));assert(menu:requestOpen(82.6,pc))
    local oldTab,oldPage,oldRoot=menu.tab.widget,menu.pageHost.widget,menu.root
    local oldNavigation=view.NavigationPanel;local previousClick=oldNavigation.directClick
    local staleInputCalls=0
    menu.inject={releaseAt=82.605,mimic={IsValid=function()staleInputCalls=staleInputCalls+1;return true end,
        OnMouseButtonReleased=function()staleInputCalls=staleInputCalls+1 end}}
    if changed=='class'then
        view.class=obj('UpgradeView');view.class.className='/Script/Stalker2.UpgradeView'
    elseif changed=='SlotContainer'then oldNavigation.SlotContainer=obj('ReplacementTabs')
    else view[changed]=obj('Replacement'..changed)end
    -- Keep the native screen open. Abandoned widgets can still be present in
    -- an old native container, so rebuilding this host could duplicate them.
    local before=created;menu:update(82.61,pc)
    assert(menu.root==nil and not menu.active and created==before,'Replaced '..changed..' must abandon the attached host immediately')
    assert(not oldTab.removed and not oldPage.removed and not oldRoot.removed and oldNavigation.directClick==previousClick,
        'Stale '..changed..' cleanup must not write to cached native UI or controls')
    assert(staleInputCalls==0 and not menu.inject,'Abandon must cancel a pending input release without touching a stale hint')
    menu:destroy()
end
nativeSeed=true;blueprintSeed=false;menu=setup()
snapshot.resources={ram=953,commit=7853,known=true,used=364035,maximum=720896};snapshot.resourceLevel=0
menu:update(83,pc);menu:requestOpen(83,pc)
assert(menu.resources.lastText:find('Память: нормально',1,true),'Low physical RAM alone must not display critical pressure')
snapshot.resourceLevel=nil;menu:update(84,pc)
assert(menu.resources.lastText:find('Память: нормально',1,true),'Compatibility footer also uses commit headroom')
menu:destroy()
menu=setup();menu:update(84.5,pc);view.viewport=false;manager.OpenViews={};missingEnhanced=true
local mimic=hint.OpenPDA.MimicButtonElement
mimic.OnMouseButtonPressed=function(self)self.injectHeld=true end
mimic.OnMouseButtonReleased=function(self)self.injectHeld=false end
menu:update(85,pc);assert(menu:requestOpen(85,pc)and mimic.injectHeld,'Missing subsystem must use the existing native PDA hint handlers')
menu:update(85.2,pc);assert(mimic.injectHeld==false,'Native hint press must always be released')
menu:destroy();missingEnhanced=false
nativeSeed=false;blueprintSeed=false;menu=setup();manager.OpenViews={}
menu:update(86,pc);local staleManager=manager
manager=obj('ReplacementManager');manager.OpenViews={view}
assert(not menu:update(87,pc)and created==0,'Cached startup manager is intentionally stale in this regression')
assert(menu:update(91.1,pc)and created>0,'Five-second unbound reseed must recover a loaded-later PDA even with observer registration success and no callback')
local boundSearches=globalSearches
menu:update(97,pc);assert(globalSearches==boundSearches,'Bound PDA must stop the periodic global seed')
menu:destroy();nativeSeed=true
menu=setup()
snapshot.session={flight={v={x=1,y=0,z=0}}};snapshot.resourceLevel=1
snapshot.telemetry={speed=73.4}
snapshot.resources={ram=8192,commit=16384,known=true,used=100,maximum=1000}
menu:update(30,pc);menu:requestOpen(30,pc)
assert(menu.telemetry.lastText==''and menu.telemetry.widget:GetVisibility()==1,'PDA settings omit current-flight telemetry')
assert(menu.resources.lastText:find('Память: ограниченный запас',1,true),'Advisory level must describe memory headroom, not a streaming reduction')
snapshot.resourceLevel=0;menu:update(31,pc)
assert(menu.resources.lastText:find('Память: нормально',1,true),'Normal resource status returns after restriction ends')
menu:destroy()
menu=setup();manager.OpenViews={};view.GetWorld=function()error('Generic UObject virtual world is unavailable')end
hint.GetWorld=view.GetWorld;view.viewport=true
assert(menu:update(40,pc)and created>0,'Reflected owner/viewport must not depend on generic GetWorld or manager OpenViews')
menu:destroy()
menu=setup();view.ownerPending=true;view.viewport=false;manager.OpenViews={}
for i=1,100 do assert(not menu:update(50+i*.02,pc))end
assert(created==0,'Wait for actual local-player ownership before constructing UI')
view.ownerPending=false;view.viewport=true
assert(menu:update(53,pc)and created>0,'A PDA initialized after thirty frames must still be discovered')
menu:destroy()
menu=setup();view.ownerPending=true;view.viewport=false
manager.OpenViews={GetArrayNum=function()return 1 end,
    [1]={type=function()return 'RemoteUnrealParam'end,get=function()return view end},
    ForEach=function()error('Native array callback must not be used')end}
assert(menu:update(60,pc)and created>0,'Native manager-hosted PDA must work without direct viewport attachment or local-player context')
menu:destroy()
menu=setup();view.viewport=false;manager.OpenViews={}
menu:update(70,pc);local allocationBaseline,searchBaseline,ownershipBaseline=created,globalSearches,ownershipReads
for i=1,1000 do menu:update(70+i*.001,pc)end
assert(globalSearches==searchBaseline and created==allocationBaseline,'Closed PDA must not rescan global objects or create widgets')
assert(ownershipReads-ownershipBaseline<=12,'Closed PDA owner checks must be throttled to 10Hz')
menu:destroy()
-- Runtime regression: the actual PDA is present, but the native class path
-- lookup fails before any widget construction. Use a real widget's UClass.
missingUMG['/Script/UMG.CanvasPanel']=true
menu=setup()
local nativeCanvasClass=obj('CanvasPanelClass');nativeCanvasClass.className='/Script/UMG.CanvasPanel'
nativeCanvasClass.fullNameOverride='Object /Script/UMG:CanvasPanel'
local gameCanvas=obj('GameCanvas');gameCanvas.class=nativeCanvasClass
view.WidgetTree.RootWidget=gameCanvas
assert(menu:update(100,pc)and created>0 and menu.classes.CanvasPanel==nativeCanvasClass,'Missing StaticFindObject class must resolve from the existing native PDA tree')
assert(table.concat(logs,'\n'):find('Object /Script/UMG:CanvasPanel acquired via PDA widget GetClass',1,true),'Log must identify the runtime class spelling and actual acquisition method')
menu:destroy()
menu=setup();existingWidgets.CanvasPanel={gameCanvas}
assert(menu:update(101,pc)and created>0 and menu.classes.CanvasPanel==nativeCanvasClass,'An existing native widget elsewhere can supply a class absent from this PDA page')
menu:destroy();existingWidgets.CanvasPanel={}
menu=setup()
local cookedClass=obj('CookedCanvasClass');cookedClass.className='/Game/Mod/CanvasPanel.CanvasPanel_C'
local cookedCanvas=obj('CookedCanvas');cookedCanvas.class=cookedClass;view.WidgetTree.RootWidget=cookedCanvas
assert(menu:update(110,pc)and created==0,'Never construct an arbitrary cooked subclass in place of native UMG')
local searchesAfterMissing=globalSearches
assert(not menu:requestOpen(110.1,pc)and not menu.inject and not menu.selectRequested,'F6 must immediately decline while the panel is unavailable')
for i=1,40 do assert(menu:update(110+i*.1,pc))end
assert(created==0 and globalSearches==searchesAfterMissing,'Missing class retries must allocate nothing and remain bounded')
view.WidgetTree.RootWidget=gameCanvas
assert(menu:update(115.1,pc)and created>0,'A native class that becomes available later must recover without a reload')
local recoveredCount,recoveredSearches=created,globalSearches
menu:update(121,pc)
assert(created==recoveredCount and globalSearches==recoveredSearches,'Successful recovery must stop class scans and reuse its widgets')
menu:destroy();missingUMG={}
-- A live CommonTextBlock yields a constructible TextBlock ONLY through the
-- exact superclass, like the shipping scanner's successful class resolver.
do
 local guarded=setup()
 missingUMG['/Script/UMG.TextBlock']=true;missingUMG['/Script/UMG:TextBlock']=true
 local textClass=obj('NativeTextBlockClass');textClass.className='/Script/UMG:TextBlock'
 local commonClass=obj('CommonTextBlockClass');commonClass.className='/Script/CommonUI:CommonTextBlock';commonClass.super=textClass
 local instance=obj('LoadedCommonText');instance.class=commonClass
 local oldFirst=FindFirstOf
 FindFirstOf=nativeCall(function(name)if name=='TextBlock'then return instance end end)
 assert(guarded:update(122,pc)and guarded.controlsReady and guarded.classes.TextBlock==textClass,
  'A CommonTextBlock instance must provide its exact UTextBlock superclass, never its cooked/CommonUI class')
 assert(table.concat(logs,'\n'):find('existing TextBlock GetClass chain',1,true),'Cold resolver must identify its real class-chain source')
 guarded:destroy();missingUMG={};FindFirstOf=oldFirst
end
-- Actual failure: LMB from a distant native tab used to start a traversal
-- timer and close after an unrelated page/glow update. Own page has index7,
-- after the game's seven native pages and outside native activation cases0..6.
menu=setup()
menu:update(130,pc)
assert(menu.pageHost.index==7 and #view.Switcher.children==8)
local clickAllocationCount=created
for _,start in ipairs({0,2,6})do
    view.Switcher:SetActiveWidgetIndex(start);view.Switcher.transitions={}
    menu:update(130.01+start,pc)
    menu.tab.button.hovered=true;menu.tab.button.pressed=true;menu:update(130.02+start,pc)
    menu.tab.button.pressed=false;menu:update(130.03+start,pc)
    assert(menu.active and #view.Switcher.transitions==1 and view.Switcher.transitions[1]==7,
     'Each LMB click must go directly to ZoneFPV without visiting intermediate pages')
    assert(not view.NavigationPanel.transition,'LMB must never start the native traversal timer')
    menu.tab.widget.SelectLine:SetVisibility(2)
    for i=1,120 do menu:update(136+start+i*.05,pc)end
    assert(menu.active and created==clickAllocationCount,'Selected content stays visible without allocating more widgets')
end
assert(menu.body.parent==menu.root and not menu.root.parent and menu.pageHost.widget.parent==view.Switcher)
assert(menu.sidebar[1].left:GetVisibility()==3 and menu.sidebar[1].right:GetVisibility()==3)
assert(menu.resources.widget:GetVisibility()==2,'Normal PDA page must not show implementation counters')
local category=menu.sidebar[3]
category.widget.hovered=true;category.widget.pressed=true;menu:update(150,pc)
assert(category.background.color==menu.theme.colors.hover,'Category hover must render even with a transparent native button style')
category.widget.pressed=false;menu:update(150.01,pc)
assert(menu.page==3 and menu.title.lastText==menu.pages[3].label and menu.active,
 'Each category updates information inside the same selected PDA page')
assert(category.background.color==menu.theme.colors.rowActive,'Selected fill takes precedence over hover')
local activeSubtab,inactiveSubtab=menu.sectionTabs[1],menu.sectionTabs[2]
activeSubtab.widget.hovered=true;menu:update(150.02,pc)
assert(activeSubtab.background.color==menu.theme.colors.tabActive and activeSubtab.underline.color.A==0,
 'Selected subsection keeps its cream backing and clean rounded edge when hovered')
inactiveSubtab.widget.hovered=true;menu:update(150.03,pc)
assert(inactiveSubtab.background.color==menu.theme.colors.hover,'Unselected subsection uses the same restrained hover feedback')
activeSubtab.widget.hovered=false;inactiveSubtab.widget.hovered=false
view.NavigationPanel:ClickMenuButton('Native7');menu:update(150.1,pc)
assert(not menu.active and view.Switcher:GetActiveWidgetIndex()==6 and view.Switcher:GetVisibility()==0,
 'Native selection must leave the owned page through the real switcher')
-- Real Q/E key routing, rather than faking a page-index change.
local nav=view.NavigationPanel
local function selectOwn(now)
    pc.keys={};pc.down={};menu:requestOpen(now,pc);menu:update(now+.01,pc)
    view.Switcher.transitions={};nav.moveCalls=0
end
selectOwn(160);pc.keys={Q=true};pc.down={Q=true};menu:update(160.02,pc)
assert(menu.active and nav.moveCalls==0,'Give native input one update before bridging a press')
menu:update(160.05,pc)
assert(not menu.active and view.Switcher:GetActiveWidgetIndex()==6 and nav.moveCalls==1,'Q leaves ZoneFPV through one native previous-slot command')
for i=1,10 do menu:update(160.05+i*.01,pc)end
assert(nav.moveCalls==1,'Held Q must not step twice or take over a native page')
selectOwn(161)
nav.SlotContainer.children[1]:SetVisibility(2)
pc.keys={E=true};pc.down={E=true};menu:update(161.02,pc);menu:update(161.05,pc)
assert(not menu.active and view.Switcher:GetActiveWidgetIndex()==1 and nav.moveCalls==1,'E uses native wrap and skips the hidden first tab')
nav.SlotContainer.children[1]:SetVisibility(0)
selectOwn(162);pc.keys={Q=true};pc.down={Q=true};menu:update(162.02,pc)
nav:ClickMenuButton('Native7');menu:update(162.03,pc)
assert(nav.moveCalls==0 and #view.Switcher.transitions==1,'If native input handles the press, pending bridge must cancel')
pc.keys={E=true};pc.down={E=true};menu:update(162.04,pc);menu:update(162.05,pc)
assert(nav.moveCalls==0,'Native pages retain their own Q/E handler')
-- The E that entered ZoneFPV through native input must not leave it again.
nav:ClickMenuButton('ZoneFPV');menu:update(162.06,pc);menu:update(162.07,pc)
assert(menu.active and nav.moveCalls==0,'Entering with held E must not immediately advance again')
selectOwn(163);pc.unavailablePress=true;pc.down={Q=true}
menu:update(163.02,pc);menu:update(163.05,pc)
assert(not menu.active and nav.moveCalls==1,'Held-state edge works when JustPressed is unavailable')
pc.unavailablePress=false
selectOwn(164);pc.keys={Q=true};pc.down={Q=true};menu:update(164.02,pc)
manager.OpenViews={};view.viewport=false;menu:update(164.05,pc)
assert(nav.moveCalls==0 and not menu.navigationPending,'Closing PDA cancels a queued navigation press even before cached discovery expires')
manager.OpenViews={view};view.viewport=true;menu.nextDiscovery=0;pc.down={};menu:update(164.04,pc)
selectOwn(165);pc.keys={Q=true,E=true};pc.down={Q=true,E=true}
menu:update(165.02,pc);menu:update(165.03,pc)
assert(menu.active and nav.moveCalls==0,'Opposite simultaneous keys cancel instead of guessing a direction')
selectOwn(165.2);nav.PDASectionSwitch=.5;pc.keys={Q=true};pc.down={Q=true}
menu:update(165.22,pc);menu:update(165.5,pc)
assert(menu.active and nav.moveCalls==0,'Native first-movement timer gets its configured delay before bridging')
nav:ClickMenuButton('Native7');menu:update(165.72,pc);menu:update(165.9,pc)
assert(not menu.active and nav.moveCalls==0,'A delayed native transition cancels the bridge without another movement')
selectOwn(165.95);pc.keys={E=true};pc.down={E=true}
menu:update(165.97,pc);menu:update(166.3,pc)
assert(nav.moveCalls==0)
menu:update(166.51,pc)
assert(not menu.active and nav.moveCalls==1 and view.Switcher:GetActiveWidgetIndex()==0,
 'If native timer never changes the page, the bridge executes once after the grace interval')
nav.PDASectionSwitch=0
selectOwn(167);pc.keys={Q=true};pc.down={Q=true};menu:update(167.02,pc)
assert(menu.navigationPending)
local ownedBeforeDetach=menu.pageHost.widget;menu:destroy()
assert(not menu.navigationPending and ownedBeforeDetach.removed and nav.moveCalls==0,'Detach cancels pending navigation without dispatching it')
assert(#view.Switcher.children==7 and #view.NavigationPanel.SlotContainer.children==7)
-- UIOnly focus suppresses both engine key methods, so exercise the independent
-- input channel rather than assuming IsInputKeyDown remains available.
local input={q=false,e=false}
local inputCalls,inputError=0,false
menu=setup(function()
    inputCalls=inputCalls+1
    if inputError then error('Input bridge unavailable')end
    return input
end)
menu:update(180,pc);menu:requestOpen(180,pc);menu:update(180.01,pc)
nav=view.NavigationPanel;nav.PDASectionSwitch=.5;pc.keys={};pc.down={}
input.q=true;local callsBeforePress=inputCalls;menu:update(180.02,pc)
assert(inputCalls==callsBeforePress+1 and menu.navigationPending,
 'A UIOnly press reads one coherent independent Q/E sample per update')
menu:update(180.021,pc)
assert(not menu.active and nav.moveCalls==1 and nav.moveDirection==-1,
 'Independent Q switches on the next update without waiting for a half-second native timer')
menu:update(180.06,pc);nav:ClickMenuButton('ZoneFPV');menu:update(180.07,pc);menu:update(180.10,pc)
assert(menu.active and nav.moveCalls==1 and not menu.navigationPending,
 'Independent Q held while entering ZoneFPV cannot immediately leave it')
-- Native state can be cached down after switching into UIOnly. A valid false
-- provider state must remain false, including when JustPressed is cached true.
pc.keys={Q=true,E=true};pc.down={Q=true,E=true};input.q=false
menu:update(180.11,pc)
assert(not menu.navigationPending and pc.keys.Q and pc.keys.E,
 'Provider release is authoritative and never consults cached native Q/E')
input.e=true;menu:update(180.12,pc);menu:update(180.15,pc)
assert(not menu.active and nav.moveCalls==2 and nav.moveDirection==1,
 'Independent E leaves ZoneFPV after an authoritative false release')
input={q=false,e=false};menu:update(180.16,pc)
nav:ClickMenuButton('ZoneFPV');menu:update(180.17,pc)
input.q=true;menu:update(180.18,pc);assert(menu.navigationPending)
input=nil;menu:update(180.21,pc)
assert(menu.active and nav.moveCalls==2 and not menu.navigationPending,
 'A stale or unfocused provider cancels queued navigation before its due movement')
input={q=true,e=false};menu:update(180.22,pc);menu:update(180.25,pc)
assert(menu.active and nav.moveCalls==2 and not menu.navigationPending,
 'Availability restored with a held key requires release and cannot revive cached native input')
input.q=false;menu:update(180.26,pc);input.q=true;menu:update(180.27,pc)
nav:ClickMenuButton('Map');menu:update(180.28,pc);menu:update(180.31,pc)
assert(nav.moveCalls==2 and not menu.navigationPending,
 'Native movement gets priority over queued independent input')
input.q=false;input.e=true;menu:update(180.32,pc);menu:update(180.35,pc)
assert(nav.moveCalls==2,'Independent input never takes over native pages')
nav:ClickMenuButton('ZoneFPV');menu:update(180.36,pc);menu:update(180.39,pc)
assert(menu.active and nav.moveCalls==2,'Entering ZoneFPV with independent E held must remain selected')
input={q=false,e=false};menu:update(180.40,pc)
input={q=true,e=true};menu:update(180.41,pc);menu:update(180.44,pc)
assert(menu.active and not menu.navigationPending and nav.moveCalls==2,
 'Opposite independent keys cancel instead of choosing a direction')
input={q=false,e=false};menu:update(180.45,pc)
input.q=true;menu:update(180.46,pc);assert(menu.navigationPending)
input={q=true};menu:update(180.49,pc)
assert(menu.active and not menu.navigationPending and nav.moveCalls==2,
 'A partial input sample is unavailable and cancels pending movement')
inputError=true;menu:update(180.50,pc)
assert(menu.active and not menu.updateError,'A failed input provider cannot destroy the native PDA page')
inputError=false;input={q=false,e=false};menu:update(180.51,pc)
input.e=true;menu:update(180.52,pc);manager.OpenViews={};view.viewport=false;menu:update(180.55,pc)
assert(not menu.navigationPending and nav.moveCalls==2,'Closing PDA cancels independent navigation before its due movement')
menu:destroy()
-- Independent counters retain presses shorter than an idle Lua update. They
-- own the edge when present; held booleans cannot create a second press.
input={q=true,e=false,qSeq=5,eSeq=8}
menu=setup(function()return input end)
menu:update(190,pc);menu:requestOpen(190,pc);menu:update(190.01,pc)
nav=view.NavigationPanel;pc.keys={};pc.down={}
assert(menu.active and not menu.navigationPending,
 'The first sequence sample primes counters even with Q already held')
input.q=false;input.qSeq=6;menu:update(190.05,pc)
assert(menu.navigationPending,'A short Q tap retained in its counter must survive a released current state')
menu:update(190.08,pc)
assert(not menu.active and nav.moveCalls==1 and nav.moveDirection==-1,
 'A released short Q tap leaves ZoneFPV once through native navigation')
nav:ClickMenuButton('ZoneFPV');menu:update(190.09,pc)
input.q=true;menu:update(190.10,pc);menu:update(190.13,pc)
assert(menu.active and nav.moveCalls==1 and not menu.navigationPending,
 'A down-state change with the same sequence cannot fabricate another press')
input.qSeq=7;menu:update(190.14,pc);menu:update(190.17,pc);menu:update(190.20,pc)
assert(not menu.active and nav.moveCalls==2,'A changed counter dispatches exactly once while held')
input.e=true;input.eSeq=9;menu:update(190.21,pc)
nav:ClickMenuButton('ZoneFPV');menu:update(190.22,pc);menu:update(190.25,pc)
assert(menu.active and nav.moveCalls==2 and not menu.navigationPending,
 'Counters sampled on a native page cannot repeat its entering-held E on ZoneFPV')
input=nil;menu:update(190.26,pc)
input={q=true,e=true,qSeq=20,eSeq=30};menu:update(190.27,pc);menu:update(190.30,pc)
assert(menu.active and nav.moveCalls==2 and not menu.navigationPending,
 'The first valid counter sample after a focus gap primes without replaying held presses')
input.q=false;input.e=false;menu:update(190.31,pc)
input.eSeq=31;menu:update(190.32,pc);menu:update(190.35,pc)
assert(not menu.active and nav.moveCalls==3 and nav.moveDirection==1,
 'A new short E tap works after focus recovery and release')
nav:ClickMenuButton('ZoneFPV');menu:update(190.36,pc)
input.qSeq=21;menu:update(190.37,pc);assert(menu.navigationPending)
input.qSeq=-1;menu:update(190.40,pc)
assert(menu.active and nav.moveCalls==3 and not menu.navigationPending,
 'Invalid sequence counters cancel movement rather than falling back to held states')
input={q=false,e=false,qSeq=100,eSeq=200};menu:update(190.41,pc)
input={q=false,e=false,qSeq=0,eSeq=0};menu:update(190.42,pc);menu:update(190.45,pc)
assert(menu.active and nav.moveCalls==3 and not menu.navigationPending,
 'A fast producer restart resets counters without fabricating Q/E presses')
input.qSeq=1;menu:update(190.46,pc);menu:update(190.49,pc)
assert(not menu.active and nav.moveCalls==4 and nav.moveDirection==-1,
 'A real press after a producer counter reset uses the new baseline')
menu:destroy()
-- Real Slider controls are seeded without writing preferences. Mouse capture
-- prevents periodic refresh from pulling the thumb back to the saved value.
commands={};menu=setup()
snapshot.cfg.speed_preset=1.234567;snapshot.cfg.camera_tilt=37
menu:update(200,pc);menu:requestOpen(200,pc)
assert(#menu.sidebar==5 and #menu.pages==5 and #commands==0)
local function chooseSection(group,section)
    menu.sidebar[group].action();menu.sectionTabs[section].action()
    assert(menu.page==group and menu.section==section)
end
do
    local box=menu.scroll
    box.hovered=true
    function box:GetScrollOffsetOfEnd()return 100 end
    local function step(seq,wheel,time,blocked)
        menu:wheelScroll({writerSeq=seq,wheel=wheel},blocked,time)
        return box:GetScrollOffset()
    end
    assert(step(1,42,200)==0 and step(2,43,200.01)==72)
    assert(step(2,43,200.02)==72 and step(3,46,200.03)==100)
    assert(step(4,45,200.04)==28 and step(5,42,200.05)==0)
    box.hovered=false
    assert(step(6,43,200.06)==0)
    box.hovered=true
    assert(step(7,44,200.07,true)==0 and step(8,46,200.08)==0)
    assert(step(9,47,201)==0 and step(1,100,201.01)==0)
    box.hovered=false;box.GetScrollOffsetOfEnd=nil;menu.wheelState=nil
end
local slidersCreated=created
local speedRow=menu.rowWidgets[3]
assert(speedRow.slider:GetVisibility()==0 and speedRow.minus.widget:GetVisibility()==1
 and speedRow.plus.widget:GetVisibility()==1 and speedRow.slider:GetValue()==1.234567,
 'Multipliers use actual sliders and opening preserves the saved precision')
assert(menu.rowWidgets[2].minus.widget:GetVisibility()==0
 and menu.rowWidgets[4].activate.widget:GetVisibility()==0,
 'Choices keep arrows; toggles and actions have one clickable value')
speedRow.slider.captured=true
menu:update(200.01,pc);menu:update(200.3,pc)
assert(menu.active and menu.pageHost and not menu.updateError and #commands==0,
 'Holding a slider without moving it must survive refresh with no pending edit')
speedRow.slider.captured=true;speedRow.slider.value=1.87
menu:update(200.32,pc)
local writesDuringDrag=speedRow.slider.valueWrites
menu:update(200.5,pc)
assert(#commands==0 and speedRow.pending and speedRow.value.lastText=='1.85 ×'
 and speedRow.slider.valueWrites==writesDuringDrag and speedRow.slider:GetValue()==1.87,
 'Dragging previews the stepped value without rewriting preferences or resetting the thumb')
speedRow.slider.captured=false;menu:update(200.51,pc)
assert(#commands==1 and commands[1]=='FPVSettings 1.85 37',
 'Releasing a slider applies one command with the untouched camera angle')
for i=1,20 do menu:update(200.51+i*.02,pc)end
assert(#commands==1 and created==slidersCreated,'Repaint must neither reapply sliders nor allocate widgets')
-- A click completed between ticks still changes GetValue; it cannot be lost
-- simply because capture was never sampled true.
speedRow.slider.value=2.28;menu:update(201,pc);menu:update(201.13,pc)
assert(#commands==2 and commands[2]=='FPVSettings 2.30 37')
-- A fast category switch commits the final pending mouse value before reusing
-- the same slider widget for a different setting.
speedRow.slider.value=.67;menu:update(201.2,pc)
chooseSection(2,1)
assert(#commands==3 and commands[3]=='FPVSettings 1.00 37' and menu.page==2 and menu.section==1)
assert(menu.rowWidgets[1].slider:GetValue()==37 and not menu.rowWidgets[1].pending)
menu.rowWidgets[1].slider.value=44;menu:update(201.21,pc);menu:update(201.34,pc)
assert(commands[#commands]=='FPVSettings 1.234567 44',
 'Changing a camera slider must retain all stored speed precision')
chooseSection(4,1)
local geometry=menu.rowWidgets[4]
assert(geometry.slider.maxValue==6 and geometry.slider.stepSize==1)
geometry.slider.value=3.2;menu:update(201.4,pc)
assert(geometry.value.lastText=='2 ×','Geometry slider preview maps positions to actual distance factors')
menu:update(201.53,pc);assert(commands[#commands]=='FPVDistance 3')
chooseSection(4,3)
snapshot.radio={enabled=true,range=1275,attenuation=1.876543};menu.nextRefresh=0;menu:update(201.6,pc)
assert(menu.rowWidgets[2].slider:GetValue()==1275 and menu.rowWidgets[3].slider:GetValue()==1.876543,
 'Unaligned saved range and precise attenuation must not change on page open')
menu.rowWidgets[2].slider.value=1841;menu:update(201.61,pc);menu:update(201.74,pc)
assert(commands[#commands]=='FPVSignal 1 1850 1.876543')
chooseSection(3,3)
local impactRow
for _,r in ipairs(menu.rowWidgets)do
 local item=menu.pages[menu.page].sections[menu.section].rows[r.index]
 if item and item.key=='Множитель урона от столкновений'then impactRow=r end
end
assert(impactRow);impactRow.slider.value=4.04;menu:update(201.8,pc)
view.NavigationPanel:ClickMenuButton('Map');menu:update(201.81,pc)
assert(commands[#commands]=='FPVImpact 4.05' and not menu.active,
 'Leaving ZoneFPV commits a pending slider once through the same command handler')
assert(created==slidersCreated)
menu:destroy()
-- This adapter actually applies signal state, exposing stale closures that a
-- command-only recorder cannot detect when two related controls change fast.
commands={};menu=setup()
snapshot.radio={enabled=true,range=1500,attenuation=2}
menu.opts.execute=function(command)
    commands[#commands+1]=command
    local on,range,attenuation=command:match('^FPVSignal (%d) (%d+) ([%d%.]+)$')
    if on then snapshot.radio={enabled=on=='1',range=tonumber(range),attenuation=tonumber(attenuation)}end
    return true
end
menu:update(210,pc);menu:requestOpen(210,pc);chooseSection(4,3)
menu.rowWidgets[3].slider.value=3.17;menu:update(210.01,pc)
menu.rowWidgets[1].activate.action()
assert(#commands==2 and snapshot.radio.enabled==false and snapshot.radio.attenuation==3.15
 and commands[2]=='FPVSignal 0 1500 3.15',
 'A fast toggle uses fresh settings after committing a pending sibling slider')
menu.rowWidgets[2].slider.value=2222;menu.rowWidgets[3].slider.value=4.12
menu.rowWidgets[1].activate.action()
assert(snapshot.radio.enabled and snapshot.radio.range==2200 and snapshot.radio.attenuation==4.10,
 'Final polling and consecutive commits retain both quick sibling slider edits')
menu.rowWidgets[2].slider.value=2790;menu.rowWidgets[3].slider.value=1.13
menu:update(210.01,pc);menu:update(210.14,pc)
assert(snapshot.radio.range==2800 and snapshot.radio.attenuation==1.15,
 'Two settled slider clicks apply in order without restoring the previous sibling value')
local beforeSectionSwitch=#commands
menu.rowWidgets[3].slider.value=2.63
menu.sectionTabs[1].action()
assert(#commands==beforeSectionSwitch+1 and snapshot.radio.attenuation==2.65
 and menu.section==1 and menu.rowWidgets[1].caption.lastText=='Сильно замедлить мир в FPV',
 'An internal section switch commits the pending setting before the reused row changes its meaning')
menu.sectionTabs[3].action()
local beforeFinalExit=#commands
menu.rowWidgets[3].slider.value=.73
view.NavigationPanel:ClickMenuButton('Map');menu:update(210.15,pc)
assert(#commands==beforeFinalExit+1 and snapshot.radio.attenuation==.75 and not menu.active,
 'Closing the native page polls and commits the last position without an intervening slider update')
menu:destroy()
commands={};menu=setup()
snapshot.armament={mode=3,power=1.25,grenade=1,charges=3}
snapshot.session={weapons={mode=3,remaining=2}}
menu.opts.execute=function(command)
    commands[#commands+1]=command
    local values=command:match('^FPVArmament (.+)$')
    if values then snapshot.armament=assert(dofile('mod/Scripts/weapon_settings.lua').parse(values))end
    return true
end
menu:update(220,pc);menu:requestOpen(220,pc);chooseSection(3,1)
assert(menu.telemetry.lastText==''and menu.telemetry.widget:GetVisibility()==1,'PDA omits active-flight ammunition too')
assert(menu.pages[3].label=='Оснащение'and menu.pages[3].sections[1].label=='Боевой режим'
 and menu.rowWidgets[1].value.lastText=='Сброс + камикадзе'and menu.rowWidgets[2].slider:GetValue()==1.25)
for i=2,5 do assert(menu.rowWidgets[i].root:GetVisibility()==0,'Both combined payload parameter sets stay available')end
menu.rowWidgets[2].slider.value=2.13;menu.rowWidgets[5].slider.value=21
menu:update(220.01,pc);menu:update(220.14,pc)
assert(#commands==2 and snapshot.armament.power==2.25 and snapshot.armament.charges==0
 and snapshot.armament.grenade==1 and snapshot.armament.mode==3,
 'Rapid power/capacity edits preserve both accepted values and the selected grenade')
snapshot.session.weapons.remaining=math.huge;menu.nextRefresh=0;menu:update(220.3,pc)
assert(menu.telemetry.lastText=='','Unlimited ammunition also stays in the flight OSD, not the settings PDA')
local beforeModes=#commands
for mode=0,3 do
 snapshot.armament.mode=mode;menu.nextRefresh=0;menu:update(220.31+mode*.01,pc)
 local expected=({1,3,3,5})[mode+1]
 for i=1,15 do assert(menu.rowWidgets[i].root:GetVisibility()==(i<=expected and 0 or 1),'Conditional rows collapse without empty gaps')end
 assert(menu.rowWidgets[1].index==1 and menu.scroll.consumeWheel==1)
 if mode==2 then assert(menu.rowWidgets[2].caption.lastText=='Тип гранаты'and menu.rowWidgets[3].caption.lastText=='Количество зарядов')end
end
assert(#commands==beforeModes,'Repainting mode-dependent rows never changes stored weapons settings')
snapshot.armament.mode=2;menu.nextRefresh=0;menu:update(220.35,pc)
menu.rowWidgets[3].slider.captured=true;menu.rowWidgets[3].slider.value=17;menu:update(220.36,pc)
assert(menu.rowWidgets[3].pending,'Old charge slider has a real uncommitted edit')
snapshot.armament.mode=1;menu.nextRefresh=0;menu:update(220.37,pc)
assert(not menu.rowWidgets[3].pending and menu.rowWidgets[3].slider:GetValue()==snapshot.armament.impactSpeed,'Changed slider identity drops the old charge draft and uses actual impact speed')
menu.rowWidgets[3].slider.captured=false;menu:update(220.38,pc)
assert(#commands==beforeModes,'A released old slider cannot write into a new combat parameter')
snapshot.armament.mode=3;menu.nextRefresh=0;menu:update(220.39,pc)
-- Environment/F6 updates precede pda:update in the owner. A close/native Q/E
-- or section action can commit before refresh has repainted the changed slot.
local function primeCombatDraft(now,skipPoll)
 snapshot.armament={mode=2,power=3.75,grenade=1,charges=7,impactSpeed=65}
 menu:requestOpen(now,pc);chooseSection(3,1)
 local r=menu.rowWidgets[3];r.slider.captured=true;r.slider.value=17
 if not skipPoll then menu:update(now+.001,pc)end
 assert((skipPoll and not r.pending or not skipPoll and r.pending)and r.rowIdentity:find('Количество зарядов',1,true))
 snapshot.armament.mode=1
 return r,#commands
end
local function unchangedCombat(before)
 assert(#commands==before and snapshot.armament.mode==1 and snapshot.armament.impactSpeed==65
  and snapshot.armament.charges==7 and snapshot.armament.power==3.75 and snapshot.armament.grenade==1,
  'A stale pre-refresh charge thumb cannot write impact speed or restore any current sibling')
end
local r,before=primeCombatDraft(220.40);assert(not menu:commitSliders());unchangedCombat(before);r.slider.captured=false
r,before=primeCombatDraft(220.42);menu:close();unchangedCombat(before);r.slider.captured=false
r,before=primeCombatDraft(220.44);menu.sectionTabs[2].action();unchangedCombat(before);r.slider.captured=false
r,before=primeCombatDraft(220.46);menu.sidebar[5].action();unchangedCombat(before);r.slider.captured=false
r,before=primeCombatDraft(220.48);view.NavigationPanel:ClickMenuButton('Map');menu:update(220.482,pc)
assert(not menu.active,'Native Q/E selected another page before periodic refresh')
unchangedCombat(before);r.slider.captured=false
menu:requestOpen(220.49,pc);chooseSection(3,1)
r,before=primeCombatDraft(220.50,true);menu:close();unchangedCombat(before);r.slider.captured=false
menu:requestOpen(220.51,pc);chooseSection(3,1)
chooseSection(5,3)
assert(menu.pages[5].sections[3].label=='Кнопки'and #menu.pages[5].sections[3].rows==8 and #menu.rowWidgets==15)
assert(menu.sectionTabs[1].text.lastText=='Общие'and menu.sectionTabs[2].text.lastText=='Пульт'
 and menu.sectionTabs[3].text.lastText=='Кнопки'and menu.sectionTabs[3].widget:GetVisibility()==0)
snapshot.actionModes={}
snapshot.settings={available=true,eligible=true,connected=true,device=44,profile=1,devices={{id=44,backend=1,name='Pocket USB'}},
 bindings={117,119,120,0,0,3018,3011,0},modes={0,0,0,0,0,0,0,0},capture={row=-1},calibration={stage=0},
 language=0,theme=0,volume=20,axes={0,10000,20000,30000,40000,50000,60000,65535},objectLimit={has=true,value=3000000},status='Helper neutral'}
local osdModule=dofile('mod/Scripts/pda_osd.lua')
snapshot.osd=osdModule.defaults();snapshot.osd.selectedItemID=0;snapshot.osd.previewDown=false
snapshot.osd.preview,snapshot.osd.previewBounds=osdModule.preview(snapshot.osd)
local requests,contexts={},{}
menu.opts.tool=function()error('No external tool may open')end
menu.opts.settings={context=function(open,id,blocked)contexts[#contexts+1]={open,id,blocked}end,
 request=function(action,args)
  requests[#requests+1]={action=action,args=args};local st=snapshot.settings
  if action=='modes'then st.modes[args[1]+1]=args[2]
  elseif action=='capture'then st.capture={row=args[1],remainingMs=15000}
  elseif action=='cancel'then st.capture={row=-1}
  elseif action=='clear'then st.bindings[args[1]+1]=0
  elseif action=='device'then st.device=args[1]
  elseif action=='profile'then st.profile=args[1]
  elseif action=='calibrate'then st.calibration={stage=args[1]==1 and 0 or 1,axis=0};st.status='Leave sticks neutral'
  elseif action=='language'then st.language=args[1]
  elseif action=='theme'then st.theme=args[1]
  elseif action=='audio'then st.volume=args[1]
  elseif action=='limit'then st.objectLimit={has=true,value=args[1]}
  elseif action=='limitreset'then st.objectLimit={has=false,value=0}
  else error(action)end
  return true,'Настройки сохранены'
 end}
local osdWrites,osdCalls=0,{}
menu.opts.osd={execute=function(action,args)
 osdCalls[#osdCalls+1]={action=action,args=args};if action~='selectItem'and action~='previewDown'then osdWrites=osdWrites+1 end
 if action=='item'then snapshot.osd.items[args.id+1][args.field]=args.value
 elseif action=='selectItem'then snapshot.osd.selectedItemID=args.id
 elseif action=='position'then snapshot.osd.items[args.id+1].x,snapshot.osd.items[args.id+1].y=args.x,args.y
 elseif action=='resetLayout'then snapshot.osd=osdModule.defaults();snapshot.osd.selectedItemID=0
 elseif action=='profileSave'then
  local id=args.id or snapshot.osd.selectedProfile or 4;if id==0 then id=4 end
  snapshot.osd.profiles=snapshot.osd.profiles or {};snapshot.osd.profiles[id]={state='saved'};snapshot.osd.selectedProfile=id
  return true,'profile_saved'
 elseif action=='profileLoad'then snapshot.osd.selectedProfile=args.id;return true,'saved'
 elseif action=='exportLayout'then return true,'exported'
 elseif action=='importLayout'then return true,'imported'
 else snapshot.osd[action]=args.value end
 snapshot.osd.preview,snapshot.osd.previewBounds=osdModule.preview(snapshot.osd)
 return true,'saved'
end}
local beforeInlineAllocations=created
menu.nextRefresh=0;menu:update(221,pc)
for i=1,8 do
 local r=menu.rowWidgets[i];r.mode.action()
 assert(requests[#requests].action=='modes'and requests[#requests].args[1]==i-1 and requests[#requests].args[2]==1)
 assert(r.mode.text.lastText=='Удержание')
 r.activate.action();assert(requests[#requests].action=='capture'and requests[#requests].args[1]==i-1)
 assert(r.clear.text.lastText=='Отмена'and snapshot.settings.modes[i]==1)
 r.clear.action();assert(requests[#requests].action=='cancel'and snapshot.settings.capture.row==-1)
 r.clear.action();assert(requests[#requests].action=='clear'and requests[#requests].args[1]==i-1)
end
assert(created==beforeInlineAllocations,'Inline capture/mode/clear reuse every owned widget')
-- Q/E and row keyboard edges are captured without navigating or replaying.
menu.rowWidgets[6].activate.action();local nativeMoves=view.NavigationPanel.moveCalls or 0
menu.rowWidgets[6].clear.widget.hovered=true;menu.rowWidgets[6].clear.widget.pressed=true;menu:update(221.005,pc)
assert(contexts[#contexts][3]==true and snapshot.settings.capture.row==5,'Cancel mousedown is blocked from LMB capture before its release action')
menu.rowWidgets[6].clear.widget.hovered=false;menu.rowWidgets[6].clear.widget.pressed=false;menu:update(221.006,pc)
assert(contexts[#contexts][3]==false and snapshot.settings.capture.row==5,'Blank PDA content still accepts a mouse-button assignment')
menu.scroll.hovered=true;menu:update(221.0065,pc)
assert(contexts[#contexts][3]==true and snapshot.settings.capture.row==5,'Owned scrolling/scrollbar pointer input cannot become a Mouse1 assignment')
menu.scroll.hovered=false
view.NavigationPanel.SlotContainer.children[1].Button.hovered=true;menu:update(221.007,pc)
assert(contexts[#contexts][3]==true,'Native sibling-tab clicks are capture-reserved too')
view.NavigationPanel.SlotContainer.children[1].Button.hovered=false
pc.keys={Q=true,Enter=true,Right=true};pc.down={Q=true};menu:update(221.01,pc);menu:update(221.02,pc)
assert(menu.active and (view.NavigationPanel.moveCalls or 0)==nativeMoves and snapshot.settings.capture.row==5)
menu.rowWidgets[6].clear.action();pc.keys={};menu:update(221.03,pc)
assert(menu.active and snapshot.settings.capture.row==-1 and (view.NavigationPanel.moveCalls or 0)==nativeMoves)
pc.down={Q=false};menu:update(221.04,pc)
menu.rowWidgets[1].activate.action();snapshot.settings.capture={row=-1}
pc.keys={Q=true,Enter=true};pc.down={Q=true};menu:update(221.05,pc);menu:update(221.06,pc)
assert(menu.active and (view.NavigationPanel.moveCalls or 0)==nativeMoves,'Capture completion before the next UI update cannot replay its assigned Q/Enter')
pc.keys={};pc.down={Q=false};menu:update(221.07,pc)
-- General editing is inline, supports exact large uint31 limits and reset.
chooseSection(5,1)
assert(contexts[#contexts][1]and contexts[#contexts][2]==10)
assert(menu.rowWidgets[1].caption.lastText=='Язык'and menu.rowWidgets[2].caption.lastText=='Звук моторов и громкость')
menu.rowWidgets[1].plus.action()
assert(snapshot.settings.language==1 and snapshot.settings.theme==0,'Theme remains stored without a menu row or write')
menu.rowWidgets[2].slider.value=54;menu:update(222,pc);menu:update(222.2,pc)
assert(snapshot.settings.volume==54)
local function generalControl(key)
 local section=menu.pages[menu.page].sections[menu.section]
 for _,control in ipairs(menu.rowWidgets)do
  if section.rows[control.index]and section.rows[control.index].key==key then return control end
 end
 error('Missing General control: '..key)
end
local limit=generalControl('Лимит объектов игры');assert(limit.number:GetVisibility()==0 and limit.number.text=='3000000')
limit.number.text='2147483647';limit.activate.action();assert(snapshot.settings.objectLimit.value==2147483647)
limit.number.keyboardFocus=true;limit.number.text='2000123';pc.keys={Enter=true,Q=true};pc.down={Q=true};menu:update(222.3,pc)
assert(snapshot.settings.objectLimit.value==2000123 and menu.active,'Numeric Enter applies the exact value and owns navigation while focused')
limit.number.keyboardFocus=false;pc.down={Q=false};pc.keys={};menu:update(222.31,pc)
limit.number.text='2147483648';local n=#requests;limit.activate.action();assert(#requests==n and menu.statusError)
assert(menu.feedback.lastText:find('2147483647',1,true),'Local validation error survives neutral helper feedback')
generalControl('Восстановить лимит по умолчанию').activate.action();assert(not snapshot.settings.objectLimit.has)
-- Controller wizard and all eight live axes stay inside the same page.
chooseSection(5,2);assert(contexts[#contexts][2]==1)
assert(menu.rowWidgets[1].caption.lastText=='Устройство контроллера'and menu.rowWidgets[1].value.lastText=='Pocket USB [DirectInput]')
menu.rowWidgets[2].plus.action();assert(snapshot.settings.profile==2)
menu.rowWidgets[4].activate.action();assert(snapshot.settings.calibration.stage==1)
assert(menu.description.lastText=='Leave sticks neutral'and menu.rowWidgets[4].activate.text.lastText=='Зафиксировать нейтраль')
menu.rowWidgets[5].activate.action();assert(snapshot.settings.calibration.stage==0)
assert(menu.paging==nil and menu.contentPage==nil and menu.scroll.orientation==1 and menu.scroll.consumeWheel==1,'Actual native vertical ScrollBox owns wheel input; no pagination')
assert(menu.rowWidgets[9].caption.lastText=='CH3'and menu.rowWidgets[14].value.lastText=='65535')
for i=1,14 do assert(menu.rowWidgets[i].root:GetVisibility()==0 and menu.rowWidgets[i].root.parent==menu.rowList,'Every controller row is an owned continuous list item')end
assert(menu.rowWidgets[15].root:GetVisibility()==1,'Unused reusable row collapses without an empty gap')
menu.scroll.scrollOffset=270;local resets=menu.scroll.scrollResets;menu.nextRefresh=0;menu:update(222.4,pc)
assert(menu.scroll.scrollOffset==270 and menu.scroll.scrollResets==resets,'Live axis/status refresh retains the wheel offset')
menu.row=1;pc.keys={PageDown=true};menu:update(222.41,pc)
assert(menu.row==7 and menu.page==5 and menu.scroll.scrolledWidget==menu.rowWidgets[7].root,'PageDown scrolls vertically without changing groups')
pc.keys={PageDown=true};menu:update(222.42,pc);pc.keys={Down=true};menu:update(222.43,pc)
assert(menu.row==14 and menu.scroll.scrolledWidget==menu.rowWidgets[14].root,'Keyboard can reach the last live CH row')
pc.keys={PageUp=true};menu:update(222.44,pc)
assert(menu.row==8 and menu.scroll.scrolledWidget==menu.rowWidgets[8].root)
-- Complete OSD controls, item positions and independent styles are local.
chooseSection(2,2);assert(contexts[#contexts][2]==3 and menu.preview:GetVisibility()==4)
do
 local lib=menu.osdItemScroll
 lib.hovered=true;lib:SetScrollOffset(0)
 local start=menu.scroll:GetScrollOffset()
 menu:wheelScroll({writerSeq=10,wheel=2},false,220)
 menu:wheelScroll({writerSeq=11,wheel=3},false,220.01)
 assert(lib:GetScrollOffset()==48 and menu.scroll:GetScrollOffset()==start)
 lib.hovered=false;lib:SetScrollOffset(0);menu.wheelState=nil
end
assert(menu.osdItemTitle.lastText=='ЭЛЕМЕНТЫ OSD'and #menu.osdItemButtons==15
 and menu.osdItemScroll.orientation==1 and menu.osdItemScroll.consumeWheel==1,'All indicators have a native vertical scrollable selector')
assert(menu.osdColorButtons and #menu.osdColorButtons==12 and menu.osdSizeInput==nil and #menu.osdFonts==8,
 'Selected element uses nativeSlider without an intercepting overlay, five swatches and all eight real renderer font choices')
-- SlateCore EHorizontalAlignment is Fill0/Left1/Center2/Right3 (UE5.5).
-- Allocate the actual constructed scroll child before measuring descendants.
-- Previously this fixture silently substituted the scroll's width for its
-- right-aligned child, so the narrow far-right list could pass every caption test.
local function desiredListWidth(widget)
 if widget:GetVisibility()==1 then return 0 end
 if widget.kind=='/Script/UMG.CanvasPanel'then
  -- All owned row-canvas anchors stretch and their offsets are zero. Such a
  -- canvas supplies no intrinsic width to an Auto SizeBox/VerticalBox parent.
  return 0
 end
 if widget.kind=='/Script/UMG.TextBlock'then return widget:GetDesiredSize().X end
 local width=0
 for _,child in ipairs(widget.children or {})do
  local pad=child.Slot and child.Slot.padding or {}
  width=math.max(width,desiredListWidth(child)+(pad.Left or 0)+(pad.Right or 0))
 end
 local pad=widget.padding or {}
 return width+(pad.Left or 0)+(pad.Right or 0)
end
local function arrangedScrollList(scroll,list,viewportWidth)
 assert(list.parent==scroll,'Layout must follow the actual owned ScrollBox child')
 local anchor=assert(scroll.Slot.anchors)
 local left=anchor.Minimum.X*viewportWidth
 local available=(anchor.Maximum.X-anchor.Minimum.X)*viewportWidth
 local desired=math.min(available,desiredListWidth(list))
 local align=list.Slot.halign or 0
 if align==0 then return {x=left,width=available,available=available}end
 assert(align==1 or align==2 or align==3,'Known SlateCore horizontal alignment required')
 local fraction=align==1 and 0 or align==2 and .5 or 1
 return {x=left+(available-desired)*fraction,width=desired,available=available}
end
local function assertFullScrollList(scroll,list,viewportWidth)
 local rect=arrangedScrollList(scroll,list,viewportWidth)
 local left=scroll.Slot.anchors.Minimum.X*viewportWidth
 assert(math.abs(rect.x-left)<.001 and math.abs(rect.width-rect.available)<.001,
  string.format('Owned scroll list must start at its clip left and fill%.2fpx, got x%.2f width%.2f (alignment%s)',rect.available,rect.x-left,rect.width,tostring(list.Slot.halign)))
 return rect
end
assertFullScrollList(menu.scroll,menu.rowList,981)
assertFullScrollList(menu.osdItemScroll,menu.osdItemList,981)
assert(menu.osdPropertyTab==nil and menu.osdX.parent==menu.osdCoordinateCanvas
 and menu.osdCoordinateRow.parent==menu.rowList,'Coordinates and every style property share one vertical inspector')
for _,b in ipairs(menu.osdWorkbenchButtons)do assert(not b.osdPropertyTab,'No property tab control remains')end
assert(menu.osdItemScroll.Slot.anchors.Maximum.X<menu.preview.Slot.anchors.Minimum.X
  and menu.preview.Slot.anchors.Maximum.X<menu.scroll.Slot.anchors.Minimum.X
  and menu.osdItemScroll.Slot.anchors.Maximum.Y<=.915 and menu.scroll.Slot.anchors.Maximum.Y<=.915,
  'Studio has the full library left, preview center and one scrolling properties column right')
local listWrites=osdWrites
for i,b in ipairs(menu.osdItemButtons)do
 assert(b.root.parent==menu.osdItemList and b.root.heightOverride>=32 and b.text.lastText:gsub('\n',' ')==snapshot.osd.items[i].label,
  'Every indicator, including hidden ones, has a named owned vertical list entry')
 b.action()
 assert(snapshot.osd.selectedItemID==i-1 and menu.osdSelected==i-1 and menu.rowWidgets[3].value.lastText==snapshot.osd.items[i].label
  and b.background.color==menu.theme.colors.rowActive and menu.osdItemScroll.scrolledWidget==b.root,
  'Selecting any list entry synchronizes the inspector, highlight and scroll target')
end
assert(osdWrites==listWrites,'Selecting all indicators must not save or change visibility')
menu.osdItemButtons[1].action()
menu.osdItemScroll.scrollOffset=64;local listScrollCalls=menu.osdItemScroll.intoViewCalls
menu.nextRefresh=0;menu:update(222.45,pc)
assert(menu.osdItemScroll.scrollOffset==64 and menu.osdItemScroll.intoViewCalls==listScrollCalls,'Periodic refresh retains the list scroll position')
assert(menu.rowWidgets[3].minus.widget:GetVisibility()==1 and menu.rowWidgets[3].plus.widget:GetVisibility()==1
 and menu.osdRowWidgets[4].caption.lastText=='Отображать','Selected indicator uses the list; display permission has its requested label')
assert(menu.osdRowWidgets[1].caption.lastText=='OSD'and menu.paging==nil and menu.scroll.scrollOffset==0)
assert(#menu.osdRowWidgets==15 and menu.osdRowWidgets[4].root:GetVisibility()==0 and menu.osdRowWidgets[5].root:GetVisibility()==0
 and menu.osdRowWidgets[12].root:GetVisibility()==0 and menu.osdRowWidgets[1].root:GetVisibility()==0
 and menu.osdRowWidgets[13].root:GetVisibility()==0 and menu.osdRowWidgets[14].root:GetVisibility()==1
 and menu.osdX:GetVisibility()==0 and menu.osdY:GetVisibility()==0 and menu.row==1,
 'The single inspector exposes every property continuously and skips the duplicate selected-item status')
do
 local original=osdModule.serialize(snapshot.osd);local baselineWrites=osdWrites
 local function control(key,value,step)
  for _,b in ipairs(menu.osdWorkbenchButtons)do
   if b[key]==value and(step==nil or b.coordinateStep==step)then return b end
  end;error('Missing workbench control '..key..' '..tostring(value))
 end
 menu.osdSearch.text='БАТАРЕЯ';menu:update(222.451,pc)
 assert(menu.osdItemButtons[15].root:GetVisibility()==0 and menu.osdItemButtons[1].root:GetVisibility()==1 and osdWrites==baselineWrites,
  'Cyrillic search filters actual library entries without changing layout')
 menu.osdSearch.text='';menu:update(222.452,pc)
 local group=menu.osdGroupButtons[1];group.action()
 assert(menu.osdItemButtons[1].root:GetVisibility()==1 and menu.osdItemButtons[15].root:GetVisibility()==0)
 group.action();assert(menu.osdItemButtons[1].root:GetVisibility()==0)
 local visible=snapshot.osd.items[1].visible;menu.osdItemButtons[1].toggle.action()
 assert(snapshot.osd.items[1].visible~=visible and osdWrites==baselineWrites+1)
 menu.osdItemButtons[1].toggle.action();local y=snapshot.osd.items[1].y
 menu.osdX.keyboardFocus=true;menu.osdX.text='960';menu:update(222.453,pc)
 control('coordinateField','x').action()
 -- The first X control is the one-pixel decrement, based on the fresh item.
 assert(math.abs(snapshot.osd.items[1].x-(math.floor(.14*1920+.5)-1)/1920)<1e-12)
 menu.osdX.text='960';menu:update(222.454,pc)
 local apply;for _,b in ipairs(menu.osdWorkbenchButtons)do if b.coordinateField=='x'and b.coordinateStep==nil then apply=b end end
 apply.action();assert(snapshot.osd.items[1].x==.5 and snapshot.osd.items[1].y==y,
  'Typed pixel X commits exactly one field and preserves the fresh Y sibling')
 local writes=osdWrites;menu.osdX.text='1921';menu:update(222.455,pc);apply.action()
 assert(osdWrites==writes and menu.statusError and menu.feedback.lastText:find('0–1920',1,true),'Invalid coordinates show a bounded visible error')
 menu.osdX.text='288';menu:update(222.456,pc);apply.action();menu.osdX.keyboardFocus=false
 assert(menu.osdX:GetVisibility()==0 and menu.osdRowWidgets[6].root:GetVisibility()==0
  and menu.osdRowWidgets[5].root:GetVisibility()==0 and menu.osdRowWidgets[2].root:GetVisibility()==0,
  'Coordinates, size, color and font remain in the same scroll inspector')
 writes=osdWrites;menu.osdRowWidgets[5].slider.value=60;menu:update(222.457,pc);menu:update(222.457+.13,pc)
 assert(osdWrites==writes+1 and snapshot.osd.items[1].size==60,'Style size control changes the selected element')
 menu.osdProfileButtons[4].action();assert(snapshot.osd.selectedProfile==4 and menu.feedback.lastText=='Профиль сохранён'
  and menu.osdProfileButtons[4].background:GetVisibility()==4,'Profile cards contain interactive children and dispatch real profile actions')
 control('osdAction','exportLayout').action();assert(menu.feedback.lastText:find('osd-layout-export.txt',1,true))
 local execute=menu.opts.osd.execute;menu.opts.osd.execute=function()return false,'invalid_import'end
 control('osdAction','importLayout').action();assert(menu.statusError and menu.feedback.lastText:find('osd-layout-import.txt',1,true))
 menu.opts.osd.execute=execute
 snapshot.osd=assert(osdModule.parse(original));snapshot.osd.selectedItemID=0;menu.nextRefresh=0;menu:update(222.458,pc)
 assert(menu.osdGuideLines[1]:GetVisibility()==3 and menu.osdGuideLines[2]:GetVisibility()==3)
end
print('PASS OSD workbench native search/folds/toggles/XY/style/profile actions and visible validation errors')
do
 -- Exercise actual UMG-shaped press/release and native scalar geometry through
 -- the real rollback-safe controller, not the row command mock above.
 local original=osdModule.serialize(snapshot.osd);local oldAdapter=menu.opts.osd
 local files={['mouse/osd-layout.txt']=original};local publications=0
 local fs={read=function(path)return files[path],files[path]and nil or 'missing'end,
  write=function(path,value)files[path]=value;return true end,
  remove=function(path)files[path]=nil;return true end,
  rename=function(a,b)if not files[a]or files[b]then return false end;files[b],files[a]=files[a],nil
   if b=='mouse/osd-layout.txt'then publications=publications+1 end;return true end}
 local controller=osdModule.new('mouse',{fs=fs,clock=function()return 0 end})
 local now=222.4581
 local function tick()now=now+.000001;menu:update(now,pc)end
 local function sync()snapshot.osd=controller.snapshot();menu.nextRefresh=0;tick()end
 menu.opts.osd={execute=function(action,args)local ok,reason=controller.execute(action,args);snapshot.osd=controller.snapshot();return ok,reason end}
 sync()
 for i,b in ipairs(menu.osdColorButtons)do
  assert(b.widget:GetVisibility()==0 and b.background:GetVisibility()==3)
  local chip=b.background.color
  b.widget.hovered=true;b.widget.pressed=true;tick();b.widget.pressed=false;tick()
  assert(snapshot.osd.items[1].color==i-1 and b.outline:GetVisibility()==3 and b.background.color==chip,
   'Mouse chips persist the exact selected color and hover cannot recolor the chip')
  local expected=menu.theme:colorBytes(osdModule.colorRGB(i-1));local text=menu.previewTexts[1].widget.color.SpecifiedColor
  assert(math.abs(text.R-expected.R)<1e-12 and math.abs(text.G-expected.G)<1e-12,
   'The selected chip repaints the actual owned preview text')
  b.widget.hovered=false;tick()
 end
 assert(publications==#menu.osdColorButtons-1 and osdModule.new('mouse',{fs=fs}).snapshot().items[1].color==#menu.osdColorButtons-1,
  'Reopening the real serialized layout retains per-element color')
 local row=menu.osdRowWidgets[5];local input=row.slider
 local sizeBefore=snapshot.osd.items[1].size
 local siblings=osdModule.serialize(snapshot.osd);local writes=publications
 input.captured=true;input.value=43;tick()
 assert(row.dragging and row.pending.number==43 and snapshot.osd.items[1].size==sizeBefore,
  'The ordinary UMG Slider owns the mouse and previews without saving a held thumb')
 input.value=72;tick();assert(row.pending.number==72 and publications==writes and row.value.lastText=='72')
 input.value=66;input.captured=false;tick()
 assert(not row.dragging and publications==writes+1 and snapshot.osd.items[1].size==66,
  'Native Slider release reads its final value and publishes only once')
 local reopened=osdModule.new('mouse',{fs=fs}).snapshot();assert(reopened.items[1].size==66 and reopened.items[1].color==#menu.osdColorButtons-1)
 reopened.items[1].size=sizeBefore;assert(osdModule.serialize(reopened)==siblings,'Size saves no sibling/color/coordinate changes')
 writes=publications;input.captured=true;input.value=20;tick();assert(row.pending)
 controller.execute('selectItem',{id=1});snapshot.osd=controller.snapshot();tick()
 input.value=60;tick();assert(row.cancelledCapture and not row.pending and publications==writes,
  'External selection cancels the native capture until physical release')
 input.captured=false;tick();assert(publications==writes and not row.pending,
  'The stale native release cannot target another selected indicator')
 controller.execute('selectItem',{id=0});sync()
 -- All font choices are the exact existing renderer IDs, not invented UMG
 -- font assets. Exercise ordinary native Button press/release and reopen.
 local originalItems=osdModule.serialize(snapshot.osd):match('\n(.*)')
 for i,b in ipairs(menu.osdFonts)do
  menu.osdRowWidgets[2].activate.action()
  assert(b.text.lastText:gsub('\n',' ')==osdModule.fonts[i] and b.widget:GetVisibility()==0)
  b.widget.hovered=true;b.widget.pressed=true;tick();b.widget.pressed=false;tick();b.widget.hovered=false
  assert(snapshot.osd.fontChoice==i-1 and osdModule.new('mouse',{fs=fs}).snapshot().fontChoice==i-1,
   'Each native font button persists and reopens its exact live renderer ID')
  assert(osdModule.serialize(snapshot.osd):match('\n(.*)')==originalItems,'Font selection preserves every per-item value')
 end
 local number=snapshot.osd.items[1].size;row.plus.action();assert(snapshot.osd.items[1].size==number+1)
 row.minus.action();assert(snapshot.osd.items[1].size==number,'Real +/- buttons are a second working mouse size path')
 assert(menu.resources.widget:GetVisibility()==2 and menu.rowHelp.widget.Slot.anchors.Maximum.Y<=.915
  and menu.osdProfileButtons[1].background.Slot.anchors.Maximum.Y<menu.rowHelp.widget.Slot.anchors.Minimum.Y,
  'Resource diagnostics cannot overlay profile cards/help and help ends before the separate footer')
 for _,r in ipairs({menu.osdRowWidgets[4],menu.osdRowWidgets[5],menu.osdRowWidgets[6]})do
  assert(r.caption.widget.Slot.anchors.Minimum.X>r.edge.Slot.anchors.Maximum.X,
   'Every selected inspector caption starts strictly right of the orange rule')
 end
 assert(menu.osdItemButtons[1].text.widget.Slot.padding.Left>=10 and menu.osdItemButtons[1].text.widget.Slot.halign==0)
 assert(menu.osdSearch.WidgetStyle.BackgroundImageNormal.TintColor.SpecifiedColor==menu.theme.colors.row
  and menu.osdX.foregroundColor==menu.theme.colors.text and menu.osdSearch.WidgetStyle.TextStyle.Font.Size==14,
  'Search/coordinates use the same readable dark input treatment as other PDA numeric fields')
 menu.opts.osd=oldAdapter;snapshot.osd=assert(osdModule.parse(original));snapshot.osd.selectedItemID=0
 menu.nextRefresh=0;tick()
 print('PASS actual nativeSlider/swatches/eight-font buttons, real reopen, one-save release, stale-capture cancellation and separate footer')
end
do
 -- Resolve actual owned CanvasPanel/SizeBox fractions into local pixels.
 -- Follow the documented Slate slot allocation; never borrow ancestor width
 -- before checking whether the actual list child was arranged to fill it.
 local saved=menu.body.geometry
 local checked=0
 for _,viewport in ipairs({{981,548,1.5},{1600,900,1.25},{1920,1080,2}})do
  menu.body.geometry={width=viewport[1],height=viewport[2],scale=viewport[3],x=0,y=0}
  for _,selection in ipairs({{1,1},{3,1},{5,3},{2,2}})do
   menu.geometrySizes={};chooseSection(selection[1],selection[2])
   local listRect=assertFullScrollList(menu.scroll,menu.rowList,viewport[1])
   local width=listRect.width-16
   for _,r in ipairs(menu.rowWidgets)do if r.root:GetVisibility()==0 then
    local slot=r.caption.widget.Slot.anchors;local desired=r.caption.widget:GetDesiredSize()
    local availableWidth=(slot.Maximum.X-slot.Minimum.X)*width
    local availableHeight=(slot.Maximum.Y-slot.Minimum.Y)*(r.root.heightOverride-8)
    assert(desired.X<=availableWidth+.001 and desired.Y<=availableHeight+.001,
     string.format('Actual caption pixels overflow %dx%d section%d/%d row%d %s [%s]: desired%.2fx%.2f available%.2fx%.2f',viewport[1],viewport[2],selection[1],selection[2],r.index,r.caption.lastText,r.caption.captionLayout,desired.X,desired.Y,availableWidth,availableHeight))
    assert(not r.caption.widget.wrap and r.caption.widget.clipping==1,
     'Measured explicit linebreaks cannot acquire another asynchronous wrap below the next fixed row')
    checked=checked+1
   end end
  end
 end
 menu.body.geometry=saved;menu.geometrySizes={};chooseSection(2,2)
 local caption=menu.rowWidgets[4].caption
 caption.widget.desiredUnavailable=true;caption.naturalKey=nil;caption.captionLayout=nil
 menu.nextRefresh=0;menu:update(222.45890,pc)
 assert(not caption.naturalKey and not caption.captionLayout,
  'Initial zero Slate desired size cannot permanently cache estimated caption width or wrapping')
 local measurements=caption.widget.desiredReads
 caption.widget.desiredUnavailable=false;menu.nextRefresh=0;menu:update(222.45891,pc)
 assert(caption.naturalKey and caption.captionLayout and caption.widget.desiredReads>measurements,
  'The next fresh layout adopts real caption metrics after hidden first construction')
 local function offsets()
  local n=0;for _,w in ipairs(objects)do if w.Slot then n=n+(w.Slot.offsetWrites or 0)end end;return n
 end
 menu.nextRefresh=0;menu:update(222.45895,pc)
 local before=offsets();local reads=nativeBridgeCalls
 for i=1,4 do menu.nextRefresh=0;menu:update(222.45895+i*.000001,pc)end
 assert(offsets()==before and nativeBridgeCalls>reads,
  'Stable full refresh retains every native slot, while fresh ownership/input checks still run')
 -- Exercise all four enum branches against the same owned tree. Right must
 -- reproduce the rejected near-zero-width strip instead of being called Fill.
 local oldAlign=menu.rowList.Slot.halign
 for _,align in ipairs({1,2,3})do
  menu.rowList.Slot.halign=align
  local rect=arrangedScrollList(menu.scroll,menu.rowList,981)
  assert(rect.width<rect.available*.2,'Nonfill CanvasPanel-backed list uses its intrinsic narrow width')
  if align==3 then
   local left=menu.scroll.Slot.anchors.Minimum.X*981
   assert(math.abs(rect.x+rect.width-left-rect.available)<.001 and rect.x-left>rect.available*.8,
    'Right3 reproduces the sliver at the far-right edge of its actual scroll clip')
  end
 end
 menu.rowList.Slot.halign=oldAlign;assertFullScrollList(menu.scroll,menu.rowList,981)
 print(string.format('PASS Slate Fill0/Right3 owned scroll allocation across3viewport/DPI cases; %dcaptions bounded, rejected far-right sliver reproduced',checked))
end
if arg[2]then
 -- Optional scalar-only dump of the actual owned native-shaped widget tree.
 -- The offline renderer consumes these same anchors/children/texts; it is not
 -- a second product UI and provides no evidence about in-game Slate drawing.
 local oldBody,oldOuter,oldInner=menu.body.geometry,menu.preview.geometry,menu.previewBody.geometry
 local oldStatus,oldError=menu.status,menu.statusError
 if arg[3]=='font'then menu.osdRowWidgets[2].activate.action();menu.scroll:SetScrollOffset(128)
 elseif arg[3]=='top'then menu.row=4;menu.scroll:SetScrollOffset(0)
 else menu.row=5;menu.scroll:SetScrollOffset(112)end
 menu.status,menu.statusError='',false;menu.osdItemScroll:SetScrollOffset(0);menu.geometrySizes={}
 local studio=osdModule.workbench();local ow,oh=studio.preview.w*1920,studio.preview.h*1080
 local iw=math.min((ow-8)*.94,(oh-8)*.83*(16/9))
 menu.body.geometry={width=1920,height=1080,x=0,y=0,scale=1};menu.preview.geometry={width=ow,height=oh,x=0,y=0,scale=1}
 menu.previewBody.geometry={width=iw,height=iw/(16/9),x=0,y=0,scale=1};menu.nextRefresh=0;menu:update(222.459,pc)
 local n=0
 local function scalar(w,depth)
  assert(depth<=24 and n<2500);n=n+1
  local input=w.WidgetStyle and w.WidgetStyle.BackgroundImageNormal
  local inputFont=w.WidgetStyle and w.WidgetStyle.TextStyle and w.WidgetStyle.TextStyle.Font
  local v={kind=w.kind,visibility=w:GetVisibility(),text=w.text,fontSize=inputFont and inputFont.Size or w.Font and w.Font.Size,
   color=w.foregroundColor or w.color,inputBackground=input and input.TintColor,
   padding=w.padding,slotPadding=w.Slot and w.Slot.padding,anchors=w.Slot and w.Slot.anchors,z=w.Slot and w.Slot.z,
    height=w.heightOverride,scroll=w.scrollOffset,clipping=w.clipping,angle=w.angle,
    wrap=w.wrap,value=w.value,minValue=w.minValue,maxValue=w.maxValue,children={}}
  for _,child in ipairs(w.children or{})do v.children[#v.children+1]=scalar(child,depth+1)end
  return v
 end
 local function json(v)
  if type(v)=='string'then return '"'..v:gsub('[%z\1-\31\\"]',function(c)
   local map={['\n']='\\n',['\r']='\\r',['\t']='\\t',['"']='\\"',['\\']='\\\\'}
   return map[c]or string.format('\\u%04x',c:byte())end)..'"'
  elseif type(v)=='number'or type(v)=='boolean'then return tostring(v)
  elseif type(v)=='table'then local out={}
   if #v>0 then for _,value in ipairs(v)do out[#out+1]=json(value)end;return '['..table.concat(out,',')..']'end
   for key,value in pairs(v)do out[#out+1]=json(key)..':'..json(value)end;return '{'..table.concat(out,',')..'}'
  end;return 'null'
 end
 local f=assert(io.open(arg[2],'wb'));f:write(json({width=1920,height=1080,nativeWidgetTree=scalar(menu.root,0)}));f:close()
 menu.body.geometry,menu.preview.geometry,menu.previewBody.geometry=oldBody,oldOuter,oldInner
 menu.status,menu.statusError=oldStatus,oldError;menu.geometrySizes={}
 menu.nextRefresh=0;menu:update(222.4595,pc)
end
local beforeItemDraft=osdWrites
menu.rowWidgets[5].slider.captured=true;menu.rowWidgets[5].slider.value=83;menu:update(222.6,pc)
assert(menu.rowWidgets[5].pending,'Size edit is pending on the original item')
snapshot.osd.selectedItemID=2;menu.nextRefresh=0;menu:update(222.61,pc)
assert(not menu.rowWidgets[5].pending and menu.rowWidgets[5].slider:GetValue()==snapshot.osd.items[3].size,'External item selection drops the prior item draft')
menu.rowWidgets[5].slider.captured=false;menu:update(222.62,pc)
assert(osdWrites==beforeItemDraft,'Old size edit cannot become a new selected item write')
snapshot.osd.selectedItemID=0;menu.nextRefresh=0;menu:update(222.63,pc)
local function primeOSDDraft(now,skipPoll)
 snapshot.osd.selectedItemID=0;menu:requestOpen(now,pc);chooseSection(2,2)
 local r=menu.rowWidgets[5];r.slider.captured=true;r.slider.value=83
 if not skipPoll then menu:update(now+.001,pc)end
 assert(skipPoll and not r.pending or not skipPoll and r.pending)
 snapshot.osd.selectedItemID=2;snapshot.osd.items[3].x=.314159265358979;snapshot.osd.items[3].size=37
 snapshot.osd.items[3].color=4;snapshot.osd.items[1].x=.123456789012345
 return r,osdWrites
end
local function unchangedOSD(before)
 assert(osdWrites==before and snapshot.osd.selectedItemID==2 and snapshot.osd.items[3].x==.314159265358979 and snapshot.osd.items[3].size==37
  and snapshot.osd.items[3].color==4 and snapshot.osd.items[1].x==.123456789012345,
  'Old size thumb must not retarget the externally selected OSD item or restore its siblings')
end
r,before=primeOSDDraft(222.65);assert(not menu:commitSliders());unchangedOSD(before);r.slider.captured=false
r,before=primeOSDDraft(222.67);menu:close();unchangedOSD(before);r.slider.captured=false
r,before=primeOSDDraft(222.69);menu.sectionTabs[1].action();unchangedOSD(before);r.slider.captured=false
r,before=primeOSDDraft(222.71);menu.sidebar[5].action();unchangedOSD(before);r.slider.captured=false
r,before=primeOSDDraft(222.73);view.NavigationPanel:ClickMenuButton('Map');menu:update(222.732,pc)
assert(not menu.active);unchangedOSD(before);r.slider.captured=false
snapshot.osd.selectedItemID=0;menu:requestOpen(222.74,pc);chooseSection(2,2)
r,before=primeOSDDraft(222.75,true);assert(not menu:commitSliders());unchangedOSD(before);r.slider.captured=false
snapshot.osd.selectedItemID=0;menu:requestOpen(222.76,pc);chooseSection(2,2)
menu.rowWidgets[2].plus.action();assert(snapshot.osd.fontChoice==1 and menu.feedback.lastText=='Настройки сохранены')
local selectButton=menu.osdItemButtons[2]
selectButton.widget.hovered=true;selectButton.widget.pressed=true;menu:update(222.77,pc)
selectButton.widget.pressed=false;menu:update(222.78,pc)
assert(snapshot.osd.selectedItemID==1,'An indicator list click selects on release')
selectButton.widget.hovered=false
local targetSize=snapshot.osd.items[13].size;local priorItemWrites=osdWrites
menu.rowWidgets[5].slider.value=29;menu.osdItemButtons[13].action()
assert(osdWrites==priorItemWrites+1 and snapshot.osd.items[2].size==29 and snapshot.osd.items[13].size==targetSize
 and snapshot.osd.selectedItemID==12 and menu.rowWidgets[5].slider:GetValue()==targetSize,
 'List selection commits the final slider to its prior indicator before switching the inspector')
menu.osdItemButtons[2].action()
menu.rowWidgets[5].slider.value=27;menu:update(223,pc);menu:update(223.2,pc)
assert(snapshot.osd.items[2].size==27)
menu.rowWidgets[6].plus.action();assert(snapshot.osd.items[2].color==1)
menu.osdRowWidgets[7].activate.action();assert(snapshot.osd.items[5].visible==false and snapshot.osd.downCrossVisible)
menu.osdRowWidgets[9].activate.action();assert(snapshot.osd.downCrossVisible==false)
menu.osdRowWidgets[10].plus.action();assert(snapshot.osd.downCrossStyle==5)
menu.osdRowWidgets[11].activate.action();assert(snapshot.osd.previewDown)
local visibleLines=0;for _,line in ipairs(menu.previewLines)do if line:GetVisibility()~=1 then visibleLines=visibleLines+1 end end
assert(visibleLines==3,'Lower preview hides disabled crosshair/horizon and retains the home arrow')
-- Pointer selection and dragging use the actual preview BODY geometry, with
-- desktop origin/DPI conversion; neither title nor inspector is part of it.
menu.previewBody.geometry={x=410,y=230,width=800,height=450,scale=1.5}
local function point(nx,ny)
 local g=menu.previewBody.geometry;pointer={X=g.x+nx*g.width*g.scale,Y=g.y+ny*g.height*g.scale}
end
local function itemPoint(id)
 local b=menu.previewLayout.bounds[id+1];return b.x+b.width/2,b.y+b.height/2
end
menu.nextRefresh=0;menu:update(223.9,pc)
local px,py=itemPoint(11);local hp=snapshot.osd.items[12]
local ox,oy=hp.x,hp.y;local writesBeforeDrag=osdWrites
point(px,py);menu.previewInput.hovered=true;menu.previewInput.pressed=true;pc.keys={Enter=true,Right=true,PageDown=true};menu:update(224,pc)
assert(snapshot.osd.selectedItemID==11 and menu.previewDrag.id==11 and osdWrites==writesBeforeDrag,
 'Press selects the specific visible HP element without saving the layout')
assert(menu.osdSelected==11 and menu.osdItemButtons[12].background.color==menu.theme.colors.rowActive
 and menu.osdItemScroll.scrolledWidget==menu.osdItemButtons[12].root,'Preview selection reveals and highlights its list entry')
assert(menu.page==2 and menu.section==2 and snapshot.osd.fontChoice==1,'Same-frame keyboard actions cannot run while pointer drag starts')
assert(menu.previewOutline[1]:GetVisibility()==3,'Selected preview item has an amber outline')
point(px-.15,py+.20);menu:update(224.01,pc);menu:update(224.3,pc)
assert(math.abs(menu.previewDraft.x-(ox-.15))<1e-10 and math.abs(menu.previewDraft.y-(oy+.20))<1e-10
 and hp.x==ox and hp.y==oy and osdWrites==writesBeforeDrag,
 'Drag retains its grab offset and only updates local preview/inspector, including periodic refresh')
assert(menu.osdRowWidgets[5].caption.lastText=='Размер'and menu.osdRowWidgets[5].slider.value==hp.size,'Only size remains in inspector; pointer drafts do not become XY sliders')
-- Last movement can happen wholly between a held sample and release.
point(px-.18,py+.25);menu.previewInput.pressed=false;menu:update(224.31,pc)
assert(osdWrites==writesBeforeDrag+1 and osdCalls[#osdCalls].action=='position'
 and math.abs(hp.x-(ox-.18))<1e-10 and math.abs(hp.y-(oy+.25))<1e-10,
 'Release reads its final pointer and saves both coordinates exactly once')
menu:update(224.6,pc);assert(osdWrites==writesBeforeDrag+1)
px,py=itemPoint(11);point(px,py);menu.previewInput.pressed=true;menu:update(224.7,pc)
menu.previewInput.pressed=false;menu:update(224.71,pc)
assert(osdWrites==writesBeforeDrag+1,'A stationary click only selects; it cannot save/round existing coordinates')
-- Imported edge anchors survive a stationary click despite drag clamping.
hp.x=0;hp.y=.03;snapshot.osd.preview,snapshot.osd.previewBounds=osdModule.preview(snapshot.osd)
menu.nextRefresh=0;menu:update(224.79,pc)
px,py=itemPoint(11);point(px,py);menu.previewInput.pressed=true;menu:update(224.8,pc);menu:update(224.9,pc)
menu.previewInput.pressed=false;menu:update(224.91,pc)
assert(hp.x==0 and osdWrites==writesBeforeDrag+1,'Clicking an imported edge position does not apply drag bounds')
px,py=itemPoint(11);point(px,py);menu.previewInput.pressed=true;menu:update(225,pc)
point(-.5,1.7);menu:update(225.01,pc);menu.previewInput.pressed=false;menu.previewInput.hovered=false;menu:update(225.02,pc)
assert(hp.x==.02 and hp.y==.98 and osdWrites==writesBeforeDrag+2,'Captured drag release outside the preview clamps into the frame')
-- Empty preview space does not choose a nearest/hidden item.
point(.02,.5);menu.previewInput.hovered=true;menu.previewInput.pressed=true;menu:update(225.1,pc)
assert(not menu.previewDrag and snapshot.osd.selectedItemID==11)
menu.previewInput.pressed=false;menu:update(225.11,pc)
menu.osdRowWidgets[5].slider.value=54;menu:update(225.2,pc);menu:update(225.4,pc)
local previewHP;for _,t in ipairs(menu.previewTexts)do if t.lastText:find('DRONE HP',1,true)then previewHP=t end end
assert(previewHP and previewHP.widget.Font.Size==27,'Preview glyph size visibly follows selected size and actual preview height')
-- Leaving the section/closing/focus loss cancel the draft, never restore or
-- write an earlier imported/external layout snapshot.
local function startHPDrag(now)
 local x,y=itemPoint(11);point(x,y);menu.previewInput.hovered=true;menu.previewInput.pressed=true;menu:update(now,pc)
 point(x+.05,y-.2);menu:update(now+.01,pc);assert(menu.previewDrag)
end
local beforeCancel=osdWrites
startHPDrag(226);chooseSection(2,1);assert(not menu.previewDrag and osdWrites==beforeCancel)
menu.previewInput.pressed=false;menu:update(226.02,pc);chooseSection(2,2)
local navLive=true;menu.opts.navigationKeys=function()return navLive and {q=false,e=false,qSeq=0,eSeq=0}or nil end
startHPDrag(227);navLive=false;menu.previewInput.pressed=false;menu:update(227.02,pc)
assert(not menu.previewDrag and osdWrites==beforeCancel,'Focus/stale provider false cancels instead of committing on release')
navLive=true;menu:update(227.03,pc);menu.opts.navigationKeys=nil
startHPDrag(228);menu:close();assert(not menu.previewDrag and osdWrites==beforeCancel)
menu.previewInput.pressed=false;menu:requestOpen(228.1,pc);menu:update(228.11,pc)
assert(osdWrites==beforeCancel,'Opening cannot replay or save a cancelled drag')
startHPDrag(229);view.NavigationPanel:ClickMenuButton('Map');menu.previewInput.pressed=false;menu:update(229.02,pc)
assert(not menu.active and not menu.previewDrag and osdWrites==beforeCancel,'Native tab selection cancels an unfinished drag')
menu:requestOpen(229.1,pc);startHPDrag(230)
view.viewport=false;manager.OpenViews={};menu.previewInput.pressed=false;assert(not menu:update(230.02,pc))
assert(not menu.previewDrag and osdWrites==beforeCancel,'Actual PDA closing bypasses the 100ms discovery cache before any release save')
view.viewport=true;manager.OpenViews={view};menu:requestOpen(230.1,pc);startHPDrag(231)
menu.previewBody.geometryUnavailable=true;menu:update(231.02,pc)
assert(not menu.previewDrag and osdWrites==beforeCancel and not menu.updateError,'Missing pointer geometry cancels safely without tearing down the PDA')
menu.previewBody.geometryUnavailable=false;menu.previewInput.pressed=false;menu:update(231.03,pc)
startHPDrag(232);snapshot.osd.items[12].color=4;snapshot.osd.items[1].x=.123456789012345
menu.previewInput.pressed=false;menu:update(232.02,pc)
assert(snapshot.osd.items[12].color==4 and snapshot.osd.items[1].x==.123456789012345 and osdWrites==beforeCancel+1,
 'Position command contains only selected coordinates and preserves concurrent colors/precise sibling positions')
-- Real v51 QA produced this local body and HP pointer. The old900px hit box
-- rejected the visible lower half of the label even though native geometry succeeded.
local liveWidth,liveHeight=704.6590576171875,394.66571044921875
menu.previewBody.geometry={x=1165.558075,y=580.1650625,width=liveWidth,height=liveHeight,scale=1.25}
hp.x,hp.y,hp.size=.9,.09,14
snapshot.osd.enabled=false;snapshot.osd.selectedItemID=0
menu.nextRefresh=0;menu:update(233,pc)
local liveX,liveY=638.7535400390625/liveWidth,39.86795043945312/liveHeight
assert(osdModule.hit(snapshot.osd,liveX,liveY)~=11,'Fixture must expose the old default-dimension miss')
local hpText;for _,t in ipairs(menu.previewTexts)do if t.lastText:find('DRONE HP',1,true)then hpText=t end end
assert(hpText.widget.Font.Size==10 and hpText.widget.clipping==1,'Small real preview renders its local minimum font and clips only owned labels')
local liveWrites=osdWrites
point(liveX,liveY);menu.previewInput.hovered=true;menu.previewInput.pressed=true;menu:update(233.01,pc)
assert(snapshot.osd.selectedItemID==11 and menu.previewDrag and menu.previewDrag.id==11,
 'Exact real HP pointer selects its rendered lower half with master OSD off')
menu.previewInput.pressed=false;menu:update(233.02,pc)
assert(osdWrites==liveWrites,'A real HP click is selection only')
-- Retain a100x40 desktop-pixel drag at125% DPI, with a minimum-size Speed label.
local speed=snapshot.osd.items[1];speed.x,speed.y,speed.size=.12,.49,14
menu.nextRefresh=0;menu:update(233.03,pc)
point(.12,.4988);menu.previewInput.pressed=true;menu:update(233.04,pc)
assert(menu.previewDrag and menu.previewDrag.id==0,'Speed lower-half press starts the local draft')
local dragX,dragY=100/(liveWidth*1.25),40/(liveHeight*1.25)
point(.12+dragX,.4988+dragY);menu:update(233.05,pc)
assert(osdWrites==liveWrites and speed.x==.12 and speed.y==.49,'Held movement does not save')
menu.previewInput.pressed=false;menu:update(233.06,pc)
assert(osdWrites==liveWrites+1 and math.abs(speed.x-(.12+dragX))<1e-10 and math.abs(speed.y-(.49+dragY))<1e-10,
 'Final release saves the exact desktop movement divided by the real DPI/body extent once')
-- Slate point fonts can have a desired line height larger than our pixel estimate.
hp.x,hp.y=.64,.38;hpText.widget.desiredSize={X=170,Y=40};hpText.desiredWidth=nil
menu.nextRefresh=0;menu:update(234,pc)
local box=menu.previewLayout.bounds[12];local anchor=hpText.widget.Slot.anchors
assert(math.abs(box.width*liveWidth-170)<1e-10 and math.abs(box.height*liveHeight-40)<1e-10
 and anchor.Minimum.X==box.x and anchor.Minimum.Y==box.y
 and math.abs(anchor.Maximum.Y-anchor.Minimum.Y-box.height)<1e-10,'Measured drawing slot and hit rectangle are identical')
local lowerY=.38+18/liveHeight
assert(osdModule.hit(snapshot.osd,.64,lowerY,liveWidth,liveHeight)~=11,'Measured glyph must extend beyond the pure estimated rectangle')
point(.64,lowerY);menu.previewInput.pressed=true;menu:update(234.01,pc)
assert(menu.previewDrag and menu.previewDrag.id==11,'A rendered measured glyph can be selected outside the old estimate')
local outline=menu.previewOutline[1].Slot.anchors
assert(outline.Minimum.X==box.x and outline.Minimum.Y==box.y,'Selected outline uses the same measured bounds')
menu.previewInput.pressed=false;menu:update(234.02,pc)
local reads,prepasses=hpText.widget.desiredReads,hpText.widget.prepasses
menu.nextRefresh=0;menu:update(234.03,pc)
assert(hpText.widget.desiredReads==reads and hpText.widget.prepasses==prepasses,'Stable live refresh does not repeat text prepasses/measurements')
hpText.widget.desiredUnavailable=true;hpText.desiredWidth=nil
menu.nextRefresh=0;menu:update(234.04,pc)
assert(not hpText.desiredWidth,'An unavailable first Slate layout cannot become a permanent measured cache')
hpText.widget.desiredUnavailable=false;hpText.widget.desiredSize={X=180,Y=48}
menu.nextRefresh=0;menu:update(234.05,pc)
assert(hpText.desiredWidth==180 and hpText.desiredHeight==48 and hpText.widget.desiredReads==reads+2,
 'The next refresh retries a zero desired size and adopts the now-valid layout')
assert(osdWrites==liveWrites+1,'Measurements, redraw, click and fallback recovery never write layout preferences')
chooseSection(5,1)
assert(menu.rowWidgets[1].minus.widget.Slot.anchors.Minimum.X<.3,'Short labels no longer leave half a row empty before their values')
chooseSection(2,2)
-- A local OSD failure must not be replaced by an unrelated helper status.
menu.opts.osd.execute=function()return false,'OSD write failed'end
menu.osdRowWidgets[13].activate.action();assert(menu.feedback.lastText=='Не удалось сохранить настройки OSD.')
chooseSection(1,1);assert(menu.preview:GetVisibility()==1 and menu.sectionTabs[2].widget:GetVisibility()==0 and menu.sectionTabs[3].widget:GetVisibility()==1)
local choice=menu.rowWidgets[1]
local left,value,right=choice.minus.widget.Slot.anchors,choice.value.widget.Slot.anchors,choice.plus.widget.Slot.anchors
assert(left.Maximum.X<value.Minimum.X and value.Maximum.X<right.Minimum.X and right.Minimum.X-value.Maximum.X<.02,
 'Both arrows directly bracket the displayed choice, rather than the remaining row width')
assert(created==beforeInlineAllocations,'Scrolling, preview and settings do not allocate widgets during updates')
-- The complete Assembly page reuses the original fifteen physical rows.
do
 local profileSchema=dofile('mod/Scripts/aircraft_profiles.lua')
 snapshot.cfg.aircraftProfile=profileSchema.defaults()
 local oldRequest=menu.opts.settings.request
 menu.opts.settings.request=function(action,args)
  if action~='aircraftfield'then return oldRequest(action,args)end
  requests[#requests+1]={action=action,args=args}
  snapshot.cfg.aircraftProfile[profileSchema.fields[args[1]+1].name]=args[3]/1000000*(args[2]==1 and -1 or 1)
  return true,'saved'
 end
 for _,r in ipairs(menu.rowWidgets)do
  r.caption.widget.desiredSize=nil;r.caption.widget.desiredUnavailable=nil
  r.caption.naturalKey=nil;r.caption.captionLayout=nil
 end
 local oldGeometry=menu.body.geometry
 menu.body.geometry={width=900,height=900,x=0,y=0,scale=1};menu.geometrySizes={}
 chooseSection(1,2)
 assert(#menu.pages[1].sections[2].rows==45 and #menu.rowWidgets==15 and #menu.sectionTabs==4)
 assert(menu.rowBottomSpacer.heightOverride==30*54 and menu.rowTopSpacer:GetVisibility()==1)
 -- Real helper/profile reloads lag the request. The thumb must not jump
 -- through the old saved value, and mouse precision matches the preview.
 local immediateRequest=menu.opts.settings.request
 local queued,edits=nil,0
 snapshot.settings.pending=false;snapshot.settings.available=true;snapshot.settings.ack=17;snapshot.settings.ackOk=true
 menu.opts.settings.request=function(action,args)
  edits=edits+1;queued={action=action,args=args};snapshot.settings.pending=true
  return true,'queued'
 end
 local draft=menu.rowWidgets[4]
 draft.slider.captured=true;draft.slider.value=.734567;menu:update(239,pc)
 assert(draft.value.lastText=='0.73'and edits==0,'Dragging previews the representable step without sending edits')
 draft.slider.captured=false;menu:update(239.01,pc)
 assert(edits==1 and queued.args[3]==730000 and draft.value.lastText=='0.73','Release commits exactly the preview')
 menu.nextRefresh=0;menu:update(239.2,pc)
 assert(draft.submitted and math.abs(draft.slider.value-.73)<1e-6 and draft.value.lastText=='0.73'and edits==1,
  'Stale saved preferences cannot repaint or resend the submitted thumb')
 draft.slider.captured=true;draft.slider.value=.864567;menu.nextRefresh=0;menu:update(239.21,pc)
 assert(draft.slider.value==.864567 and draft.value.lastText=='0.86'and edits==1,
  'Refreshing an in-flight edit cannot overwrite a second native mouse capture')
 draft.slider.captured=false;menu:update(239.22,pc)
 assert(edits==2 and queued.args[3]==860000,'A new drag replaces the visual draft with its own quantized value')
 snapshot.cfg.aircraftProfile['physics.bodyMassKg']=.73
 menu.nextRefresh=0;menu:update(239.25,pc)
 assert(draft.submitted and math.abs(draft.slider.value-.86)<1e-6 and draft.value.lastText=='0.86',
  'An intermediate profile from the prior edit cannot repaint the newer submitted value')
 snapshot.cfg.aircraftProfile['physics.bodyMassKg']=.86
 snapshot.settings.pending=false;snapshot.settings.ack=18
 menu.nextRefresh=0;menu:update(239.3,pc)
 assert(not draft.submitted and draft.slider.value==.86,'Committed profile retires the display draft')
 menu.opts.settings.request=function()return false,'rejected'end
 draft.slider.captured=true;draft.slider.value=.904567;menu:update(239.31,pc)
 draft.slider.captured=false;menu:update(239.32,pc)
 assert(not draft.submitted and menu.statusError and draft.slider.value==.86,
  'An immediately rejected edit shows the saved value and cannot leave a false success draft')
 menu.opts.settings.request=immediateRequest
 local heights={}
 local function learn()
  for _,r in ipairs(menu.rowWidgets)do heights[r.index]=r.root.heightOverride end
 end
 local function sum(a,b)
  local total=0;for i=a,b do total=total+(heights[i]or 54)end;return total
 end
 learn();assert(heights[4]>54,'Actual caption measurement must produce a wrapped variable-height row')
 local oldField=menu.rowWidgets[4];oldField.slider.value=.8
 menu:update(240,pc);menu.scroll:SetScrollOffset(sum(1,10)+1);menu:update(240.01,pc)
 assert(snapshot.cfg.aircraftProfile['physics.bodyMassKg']==.8,'Virtual-row reuse commits the old logical field before rebinding')
 assert(menu.rowWidgets[1].index==10 and menu.rowTopSpacer.heightOverride==sum(1,9),
  'Measured wrapped row heights must determine logical scroll selection and omitted top extent')
 learn()
 local capturedField=menu.rowWidgets[2];local heldIndex=capturedField.index
 capturedField.slider.captured=true;menu.scroll:SetScrollOffset(sum(1,20)+1);menu:update(240.02,pc)
 assert(capturedField.index==heldIndex,'A captured slider cannot be rebound to another profile field')
 capturedField.slider.captured=false;menu:update(240.3,pc)
 assert(menu.rowWidgets[1].index==20,'The scroll window advances after capture ends')
 learn()
 menu.row=44;pc.keys={Down=true};menu:update(240.31,pc)
 assert(menu.row==45 and menu.rowWidgets[15].index==45 and menu.scroll.scrolledWidget==menu.rowWidgets[15].root,
  'Keyboard navigation reaches the last logical field and scrolls its owned pooled widget')
 learn()
 assert(menu.rowTopSpacer.heightOverride==sum(1,30)and menu.rowBottomSpacer.heightOverride==0
  and menu.rowTopSpacer.heightOverride+sum(31,45)==sum(1,45),'After observing all45 rows, omitted plus pooled heights equal the full exact content extent')
 assert(menu.scroll.scrollOffset==sum(1,43),'Keyboard target remains anchored when newly measured preceding rows grow')
 local last=menu.rowWidgets[15];last.slider.value=1.25;menu:update(240.32,pc);menu:commitSliders()
 assert(snapshot.cfg.aircraftProfile.surface_friction==1.25,'The last virtual row dispatches its own schema field')
 local beforeTop,beforeOffset=menu.rowTopSpacer.heightOverride,menu.scroll.scrollOffset
 local baseTranslate=dofile('mod/Scripts/pda_text.lua').new('').translate
 menu.opts.translate=function(value)return value=='Dry body mass (kg; excludes camera/battery)'and'Mass'or baseTranslate(value)end
 menu.nextRefresh=0;menu:update(240.4,pc)
 assert(menu.rowTopSpacer.heightOverride==beforeTop-(heights[4]-54)
  and menu.scroll.scrollOffset==beforeOffset-(heights[4]-54),'Offscreen changed caption identity invalidates its old height without jumping the visible logical anchor')
 menu.opts.translate=nil
 menu.body.geometry={width=650,height=900,x=0,y=0,scale=1};menu.geometrySizes={}
 menu.nextRefresh=0;menu:update(240.5,pc)
 assert(menu.rowWidgets[1].index==31 and menu.rowTopSpacer.heightOverride==30*54,
  'Viewport width invalidates old offscreen heights, keeps the logical anchor and estimates only unmeasured rows')
 menu.body.geometry=oldGeometry;menu.geometrySizes={}
 assert(created==beforeInlineAllocations,'All45 fields, wheel and keyboard navigation allocate no additional row widgets')
 chooseSection(2,2)
 assert(menu.rowTopSpacer:GetVisibility()==1 and menu.rowBottomSpacer:GetVisibility()==1 and menu.osdRowWidgets[5].index==5,
  'OSD hides both spacers and retains its independent fixed inspector indices')
 chooseSection(5,4);assert(contexts[#contexts][2]==11 and menu.sectionTabs[4].widget:GetVisibility()==0)
 chooseSection(1,1);menu.opts.settings.request=oldRequest
 print('PASS45 variable-height Assembly rows over15widgets, ready presets, exact measured prefix/extent, asynchronous thumb/preview agreement, anchored keyboard/identity/resize, old pending edit/capture/last field/OSD/fourth tab, zero update allocations')
end
menu:close();assert(contexts[#contexts][1]==false,'Closing immediately releases headless owner context')
menu:destroy();assert(contexts[#contexts][1]==false)
-- Installed bindings may require a colon object path or loaded CDO lookup.
-- FindFirstOf can return an ordinary library instance; accept only the CDO.
local cdoSlate,cdoLayout=obj('Default__SlateBlueprintLibrary'),obj('Default__WidgetLayoutLibrary')
local ordinarySlate,ordinaryLayout=obj('SlateBlueprintLibrary'),obj('WidgetLayoutLibrary')
for _,name in ipairs({'SlateBlueprintLibrary','WidgetLayoutLibrary'})do
 missingUMG['/Script/UMG.Default__'..name]=true
 missingUMG['/Script/UMG:Default__'..name]=true
end
existingWidgets.SlateBlueprintLibrary={ordinarySlate,cdoSlate}
existingWidgets.WidgetLayoutLibrary={ordinaryLayout,cdoLayout}
FindFirstOf=function(name)return name=='SlateBlueprintLibrary'and ordinarySlate or ordinaryLayout end
local fallbackMenu=setup();assert(fallbackMenu:update(300,pc))
assert(fallbackMenu.slateLibrary==cdoSlate and fallbackMenu.layoutLibrary==cdoLayout,
 'Geometry libraries resolve loaded exact-name CDOs when both object paths fail; ordinary instances are rejected')
fallbackMenu:destroy();FindFirstOf=nil
do
 local guarded=setup();snapshot.osd=osdModule.defaults();snapshot.osd.selectedItemID=0
 assert(not snapshot.osd.preview and guarded:update(400,pc)and guarded:requestOpen(400,pc))
 local previewText=guarded.previewTexts[1].widget
 local textWrites=previewText.textWrites
 guarded:update(400.3,pc);guarded:update(400.6,pc)
 assert(not guarded.preview.geometryReads and not guarded.previewBody.geometryReads and previewText.textWrites==textWrites
  and not previewText.Slot.offsetWrites,
  'Other sections must not query hidden OSD geometry or render its preview')
 guarded.sidebar[2].action();guarded.sectionTabs[2].action()
 assert(guarded.preview:GetVisibility()==4 and guarded.preview.geometryReads==1 and guarded.previewBody.geometryReads==1
  and guarded.previewLayout.width==640 and previewText.textWrites>textWrites and previewText.Slot.offsetWrites==1,
  'First OSD entry renders using actual geometry without precomputed snapshot primitives')
 guarded.previewBody.geometry={x=0,y=0,width=800,height=450,scale=1}
 guarded.nextRefresh=0;guarded:update(401,pc)
 assert(guarded.previewLayout.width==800 and guarded.previewLayout.height==450 and guarded.previewBody.geometryReads==2,
  'Visible OSD refresh still adopts resized geometry')
 guarded.sidebar[1].action()
 local outerReads,bodyReads=guarded.preview.geometryReads,guarded.previewBody.geometryReads
 textWrites=previewText.textWrites
 local offsetWrites=previewText.Slot.offsetWrites
 guarded:update(401.3,pc);guarded:update(401.6,pc)
 assert(guarded.preview:GetVisibility()==1 and guarded.preview.geometryReads==outerReads
  and guarded.previewBody.geometryReads==bodyReads and previewText.textWrites==textWrites and previewText.Slot.offsetWrites==offsetWrites,
  'Leaving OSD stops geometry queries and rendering on subsequent settings refreshes')
 guarded:destroy()
end
-- A native IsValid() can remain true after a book/controller is recycled.
-- Trap cached UI access instead of making those pointers conveniently invalid.
local function watchOwned(owner,allCalls)
 local saved,touches={},0
 local tree=owner.pageHost.tree
 local targets={[owner.root]=true,[owner.body]=true,[owner.pageHost.widget]=true,[tree]=true,
  [owner.tab.widget]=true,[owner.tab.button]=true}
 for _,widget in ipairs(objects)do if widget.outer==tree then targets[widget]=true end end
 for widget in pairs(targets)do
  for name in pairs(methods)do
   if allCalls or name:match('^Set')or name=='RemoveFromParent'or name=='ForceLayoutPrepass'then
    saved[#saved+1]={widget,name,rawget(widget,name)}
    widget[name]=function()touches=touches+1;error('Cached native UI was touched after authority loss')end
   end
  end
 end
 return function()return touches end,function()for _,entry in ipairs(saved)do entry[1][entry[2]]=entry[3]end end
end
do
 local guarded=setup();assert(guarded:update(500,pc)and guarded:requestOpen(500,pc))
 local before=created;local touches=watchOwned(guarded,true)
 local mimic=obj('StaleMimic');mimic.IsValid=function()error('Stale input must be dropped without querying it')end
 guarded.inject={mimic=mimic,releaseAt=0}
 guarded:invalidate('ClientRestart')
 assert(touches()==0 and not guarded.root and not guarded.view and not guarded.inject,
  'ClientRestart invalidation is pure Lua: neither owned widgets nor pending input are queried or released')
 guarded:update(500.01,pc);guarded:requestOpen(500.02,pc)
 local recreated=M.new(guarded.opts);recreated:update(500.2,pc)
 assert(touches()==0 and created==before and not recreated.root,
  'The retired graph cannot be injected again after invalidation or menu recreation')
 recreated:invalidate('fixture cleanup')
end
for _,changed in ipairs({'pawn','world','controllerName','pawnName'})do
 local guarded=setup();assert(guarded:update(501,pc)and guarded:requestOpen(501,pc))
 local before=created;local touches=watchOwned(guarded,true)
 if changed=='pawn'then pc.Pawn=obj('ReplacementPawn')
 elseif changed=='world'then pc.world=obj('ReplacementWorld')
 elseif changed=='controllerName'then pc.kind='RecycledPC'
 else pc.Pawn.kind='RecycledPawn'end
 guarded:update(501.01,pc)
 assert(touches()==0 and created==before and not guarded.root,
  'A valid but changed '..changed..' invalidates cached UI before the discovery cache or cleanup')
end
do
 local guarded=setup();assert(guarded:update(502,pc)and guarded:requestOpen(502,pc))
 local root,page,tab=guarded.root,guarded.pageHost.widget,guarded.tab.widget
 local before=created
 local upgrade=obj('TechnicianBook');upgrade.WidgetName=enumUpgrade;upgrade.viewport=true
 for cycle=1,2 do
  local now=502+cycle
  assert(guarded:update(now,pc)) -- refresh the ordinary100ms discovery cache first
  local touches,restore=watchOwned(guarded,true)
  guarded.navigationPending={host=guarded.pageHost,direction=1,after=0}
  guarded.rowWidgets[1].pending={after=0,item={},number=.5}
  manager.OpenViews={view,upgrade}
  assert(not guarded:update(now+.01,pc)and guarded.suspended and not guarded.active)
  assert(touches()==0 and guarded.root==root and not guarded.navigationPending and not guarded.rowWidgets[1].pending,
   'Separate Upgrade suspends without touching the cached PDA graph or retaining pending input')
  restore();manager.OpenViews={view}
  assert(guarded:update(now+.2,pc)and guarded.active and not guarded.suspended)
  assert(guarded.root==root and guarded.pageHost.widget==page and guarded.tab.widget==tab and created==before
   and #view.Switcher.children==8 and #view.NavigationPanel.SlotContainer.children==8,
   'Two technician cycles resume the existing verified PDA graph without a dead tab or duplicate children')
 end
 guarded:destroy()
end
do
 local guarded=setup();assert(guarded:update(506,pc)and guarded:requestOpen(506,pc))
 local before=created;local touches=watchOwned(guarded,false)
 for cycle=1,2 do
  view.WidgetName=enumUpgrade;assert(not guarded:update(506+cycle,pc))
  view.WidgetName=enumPDA;guarded:update(506+cycle+.2,pc);guarded:requestOpen(506+cycle+.21,pc)
  assert(not guarded.root and touches()==0 and created==before and #view.Switcher.children==8
   and #view.NavigationPanel.SlotContainer.children==8,
   'A repurposed same book remains retired across repeated PDA/Upgrade context flips')
 end
 -- A fresh wrapper backed by the retired native graph is not a new host.
 local old=view;old.viewport=false;view=obj('FreshPDAWrapper');view.class=old.class;view.WidgetName=enumPDA;view.viewport=true
 for _,field in ipairs({'WidgetTree','Container','Switcher','NavigationPanel'})do view[field]=old[field]end
 manager.OpenViews={view};callback(view);guarded:update(510,pc)
 assert(not guarded.root and created==before and touches()==0,'Retired backing graph identity survives a fresh view wrapper')
 view.viewport=false;view=obj('FreshPDAGraph');view.class=old.class;view.WidgetName=enumPDA;view.viewport=true
 view.WidgetTree=obj('FreshNativeTree');view.Container=obj('FreshOverlay');view.Switcher=obj('FreshSwitcher')
 view.NavigationPanel=obj('FreshNavigation');view.NavigationPanel.SlotContainer=obj('FreshTabs');nativePages(view)
 manager.OpenViews={view};callback(view)
 assert(guarded:update(510.2,pc)and guarded.root and created>before and touches()==0,
  'A genuinely fresh native graph can attach after the retired graph without accessing its old children: '..table.concat(logs,'; ',math.max(1,#logs-4)))
 guarded:destroy()
end
for _,changed in ipairs({'rootName','bodyParent','pageName','pageTree','treeRoot','tabParent','tabButton'})do
 local guarded=setup();assert(guarded:update(511,pc)and guarded:requestOpen(511,pc))
 local before=created;local touches=watchOwned(guarded,false)
 if changed=='rootName'then guarded.root.kind='RecycledCanvas'
 elseif changed=='bodyParent'then guarded.body.parent=nil
 elseif changed=='pageName'then guarded.pageHost.widget.kind='RecycledPage'
 elseif changed=='pageTree'then guarded.pageHost.widget.WidgetTree=obj('ReplacementPrivateTree')
 elseif changed=='treeRoot'then guarded.pageHost.tree.RootWidget=obj('ReplacementPrivateRoot')
 elseif changed=='tabParent'then guarded.tab.widget.parent=nil
 else guarded.tab.widget.Button=obj('ReplacementTabButton')end
 guarded:update(511.01,pc);guarded:update(511.2,pc)
 assert(not guarded.root and created==before and touches()==0,
  'Owned graph change '..changed..' abandons before refresh/setters/cleanup despite valid native host bindings')
end
do
 local find=FindAllOf
 local guarded=setup();local cdo=obj('Default__UIBaseManager')
 cdo.HasAnyFlags=function(_,flags)return flags&0x10~=0 end
 cdo.GetAddress=function()error('CDO manager must be discarded before identity or OpenViews access')end
 FindAllOf=function(name)if name=='UIBaseManager'then return {cdo,manager}end;return find(name)end
 assert(guarded:update(512,pc)and guarded.root and #guarded.managers==1 and guarded.managers[1]==manager,
  'A CDO before the live UI manager is filtered instead of permanently blocking native PDA discovery')
 local hud=obj('PassiveHUD');hud.WidgetName=0;hud.viewport=true
 hud.Container=view.Container;hud.Switcher=view.Switcher;hud.NavigationPanel=view.NavigationPanel
 manager.OpenViews={hud,view}
 assert(guarded:update(512.2,pc)and guarded:requestOpen(512.21,pc)and guarded.active and not guarded.suspended,
  'Passive HUD views, including lookalike child fields, coexist with the real PDA and its direct opener')
 local foreign=obj('PreviousPlayerUpgrade');foreign.WidgetName=enumUpgrade;foreign.viewport=true
 local foreignPC=obj('PreviousPlayer');foreign.GetOwningPlayer=function()return foreignPC end
 manager.OpenViews={foreign,view}
 assert(guarded:update(512.3,pc)and guarded.active and not guarded.suspended,
  'A still-valid previous-player Upgrade book cannot block the current player PDA')
 guarded:destroy();FindAllOf=find
end
-- The real technician reuses PDAView/WidgetName=PDA. Its native lock runs
-- before our late tab insertion, so no separate Upgrade book is required.
for _,mode in ipairs({'dialog','unknownPage'})do
 local guarded=setup();view.Switcher:SetActiveWidgetIndex(3)
 local upgrades=view.Switcher.children[4]
 if mode=='dialog'then
  upgrades.bOpenedFromDialog=true
  for i,tab in ipairs(view.NavigationPanel.SlotContainer.children)do tab.enabled=i==4 end
 else upgrades.bOpenedFromDialog=nil end
 local beforeInjections=#injections
 assert(not guarded:update(600,pc)and guarded.nativeBlocked,
  'First technician/initializing book must not allow a late tab selection: '..mode)
 if mode=='dialog'then
  assert(guarded.root and not guarded.tab.widget.enabled and guarded.tab.widget.visibility==0 and not guarded.tab.button.enabled
   and not guarded.pageHost.widget.enabled and guarded.pageHost.widget.visibility==2,
   'First technician entry retains a visible disabled ZoneFPV label and an inaccessible page')
  assert(created==4 and not guarded.controlsReady and not guarded.theme and not guarded.scroll,
   'A first technician visit constructs only its native page/tree and private canvas/border, with no settings rows, fonts or OSD preview')
  local allocations=created
  view.NavigationPanel:MoveSelectSlotToNextSlot();view.NavigationPanel:MoveSelectSlotToPreviousSlot()
  guarded:update(600.005,pc)
  assert(view.Switcher:GetActiveWidgetIndex()==3 and view.NavigationPanel.directClick~='ZoneFPV'and created==allocations,
   'Native Q/E skips the visible disabled tab and preserves the locked Upgrades page without rebuilding')
 else assert(created==0 and not guarded.root,'An unknown page mode must not fabricate a tab')end
 assert(not guarded:requestOpen(600.01,pc)and #injections==beforeInjections and view.Switcher:GetActiveWidgetIndex()==3,
  'A restricted first open must not dispatch a synthetic PDA open or select another page: '..mode)
 view.bShouldEnableNavigation=true;view.bShouldEnableClick=true;view.NavigationPanel.bShouldEnableClick=true
 view.NavigationPanel.PrevPageHint.enabled=true;view.NavigationPanel.NextPageHint.enabled=true
 for i,tab in ipairs(view.NavigationPanel.SlotContainer.children)do if i<=7 then tab.enabled=true end end
 view.Switcher:SetActiveWidgetIndex(0)
 assert(guarded:update(600.2,pc)and guarded.root)
 for i=1,200 do if guarded.controlsReady then break end;guarded:update(600.2+i*.01,pc)end
 assert(guarded.controlsReady and guarded.tab.widget.enabled and guarded.pageHost.widget.enabled,
  'Ordinary PDA remains available after the first technician visit, even with an inactive dialog flag: '..mode)
 guarded:destroy()
end
for _,policy in ipairs({'hints','bookNavigation','bookClicks','navigationClicks','all'})do
 local guarded=setup()
 if policy=='hints'or policy=='all'then view.NavigationPanel.PrevPageHint.enabled=false;view.NavigationPanel.NextPageHint.enabled=false end
 if policy=='bookNavigation'or policy=='all'then view.bShouldEnableNavigation=false end
 if policy=='bookClicks'or policy=='all'then view.bShouldEnableClick=false end
 if policy=='navigationClicks'or policy=='all'then view.NavigationPanel.bShouldEnableClick=false end
 assert(guarded:update(605,pc)and guarded.root and guarded.tab.widget.enabled and guarded.pageHost.widget.enabled,
  'Ordinary native page=false must remain available under normal binding/presentation policy: '..policy)
 assert(guarded:requestOpen(605.01,pc)and guarded.active and guarded:update(605.02,pc)and not guarded.nativeBlocked,
  'Own-page selection retains the same native acknowledgement despite config flags/hints: '..policy)
 view.Switcher:SetActiveWidgetIndex(3);view.Switcher.children[4].bOpenedFromDialog=true
 assert(not guarded:update(605.03,pc)and guarded.nativeBlocked and not guarded.tab.widget.enabled and not guarded.pageHost.widget.enabled,
  'Actual technician mode still revokes availability with the same config policy: '..policy)
 guarded:invalidate('policy fixture cleanup')
end
do
 local guarded=setup();assert(guarded:update(610,pc)and guarded:requestOpen(610,pc))
 local root,page,tab=guarded.root,guarded.pageHost.widget,guarded.tab.widget
 local before=created;local commandCount=#commands
 local upgrades=view.Switcher.children[4];local nativeTab=view.NavigationPanel.SlotContainer.children[4]
 local nativeEnabled,nativeVisibility=upgrades.enabled,upgrades.visibility
 local nativeClick,nativeTabVisibility=nativeTab.bShouldEnableClick,nativeTab.visibility
 upgrades.bOpenedFromDialog=true;view.Switcher:SetActiveWidgetIndex(3)
 view.NavigationPanel.PrevPageHint.enabled=false;view.NavigationPanel.NextPageHint.enabled=false
 guarded.navigationPending={host=guarded.pageHost,direction=1,after=0}
 guarded.rowWidgets[1].pending={after=0,item={},number=.5};guarded.tab.button.hovered=true;guarded.tab.button.pressed=true
 assert(not guarded:update(610.01,pc)and guarded.nativeBlocked and guarded.root==root and not guarded.active)
 assert(not tab.enabled and tab.visibility==0 and not guarded.tab.button.enabled and not page.enabled and page.visibility==2,
  'An existing owned tab stays visibly disabled while its button/page respect the native dialog lock')
 assert(not guarded.navigationPending and not guarded.rowWidgets[1].pending and #commands==commandCount,
  'Entering technician mode cancels deferred navigation and edits without committing or selecting')
 assert(not guarded:requestOpen(610.02,pc)and view.Switcher:GetActiveWidgetIndex()==3)
 view.Switcher:SetActiveWidgetIndex(7) -- A stale native click must not grant itself ordinary mode.
 guarded.tab.button.pressed=false;guarded:update(610.03,pc)
 assert(guarded.nativeBlocked and not tab.enabled and not page.enabled and #commands==commandCount,
  'The last native dialog acknowledgement blocks an escaped own page; its default-false flag cannot grant access')
 view.NavigationPanel.PrevPageHint.enabled=true;view.NavigationPanel.NextPageHint.enabled=true
 view.Switcher:SetActiveWidgetIndex(0) -- Native reopen acknowledges ordinary mode on its current Map page.
 assert(guarded:update(610.2,pc)and guarded.root==root and guarded.pageHost.widget==page and guarded.tab.widget==tab
  and tab.enabled and page.enabled and created==before and #view.Switcher.children==8,
  'Normal reopening restores only the existing owned controls without allocating or reopening the book')
 assert(upgrades.bOpenedFromDialog and upgrades.enabled==nativeEnabled and upgrades.visibility==nativeVisibility
  and nativeTab.bShouldEnableClick==nativeClick and nativeTab.visibility==nativeTabVisibility,
  'Inactive old dialog flags cannot block normal PDA, and native page/tab settings remain untouched')
 assert(guarded:requestOpen(610.21,pc)and guarded.active,'ZoneFPV is selectable again in the ordinary PDA')
 guarded:destroy()
end
do
 local guarded=setup();assert(guarded:update(620,pc)and guarded:requestOpen(620,pc))
 local original=view;local touches=watchOwned(guarded,true);local class=original.class
 local function freshBook(name,dialog)
  local book=obj(name);book.class=class;book.WidgetName=enumPDA;book.viewport=true
  book.WidgetTree=obj(name..'Tree');book.Container=obj(name..'Overlay');book.Switcher=obj(name..'Switcher')
  book.NavigationPanel=obj(name..'Navigation');book.NavigationPanel.SlotContainer=obj(name..'Tabs');nativePages(book)
  if dialog then
   book.Switcher:SetActiveWidgetIndex(3);book.Switcher.children[4].bOpenedFromDialog=true
   book.NavigationPanel.PrevPageHint.enabled=false;book.NavigationPanel.NextPageHint.enabled=false
  end
  return book
 end
 view=freshBook('TechnicianFreshBook',true);manager.OpenViews={original,view};callback(view)
 assert(not guarded:update(620.01,pc)and guarded.nativeBlocked and guarded.view==view and guarded.root
  and not guarded.tab.widget.enabled and guarded.tab.widget.visibility==0 and touches()==0,
  'A current restricted book supersedes a still-valid selected old PDA before any old owned-child read')
 view=freshBook('OrdinaryFreshBook',false);manager.OpenViews={original,view};callback(view)
 assert(guarded:update(620.2,pc)and guarded.view==view and guarded.root and guarded.tab.widget.enabled and touches()==0,
  'A fresh ordinary book rebinds after a technician without stale-book permission deadlock: '..table.concat(logs,'; ',math.max(1,#logs-5))..'; old touches='..touches())
 assert(#original.Switcher.children==8 and #view.Switcher.children==8 and not view.NavigationPanel.directClick,
  'Retired candidates cannot starve the fresh book, duplicate old children or trigger an automatic reopen/selection')
 guarded:destroy()
end
-- The lightweight technician pair can later acquire its private controls in
-- ordinary PDA mode, in bounded batches. No partial controls consume input.
do
 local guarded=setup();view.Switcher:SetActiveWidgetIndex(3)
 view.Switcher.children[4].bOpenedFromDialog=true
 assert(not guarded:update(630,pc)and created==4 and not guarded.controlsReady)
 local root,page,tab=guarded.root,guarded.pageHost.widget,guarded.tab.widget
 view.Switcher:SetActiveWidgetIndex(0)
 local before=created
 assert(guarded:update(630.2,pc)and not guarded.controlsReady and created-before<=19)
 assert(guarded.controlBuilder and not guarded.active and guarded.body.visibility==1)
 assert(guarded.tab.widget.enabled and guarded.pageHost.widget.enabled and guarded.loading.widget.visibility==3,
  'Ordinary pending page remains selectable and has visible loading content outside its hidden settings body')
 guarded.tab.button.hovered=true;guarded.tab.button.pressed=true;guarded:update(630.205,pc)
 guarded.tab.button.pressed=false;guarded:update(630.21,pc)
 assert(view.Switcher:GetActiveWidgetIndex()==7 and not guarded.active and view.NavigationPanel.directClick=='ZoneFPV',
  'LMB selects the native page before deferred settings are ready without exposing partial controls')
 assert(guarded:requestOpen(630.215,pc)and not guarded.active,'Partial settings do not process controls before completion')
 view.Switcher:SetActiveWidgetIndex(3)
 before=created;local pending=guarded.controlBuilder
 for i=1,5 do assert(not guarded:update(630.22+i*.01,pc))end
 assert(created==before and guarded.controlBuilder==pending and not guarded.active,
  'A technician interruption pauses construction without touching or replacing its private control continuation')
 view.Switcher:SetActiveWidgetIndex(0)
 local frames=0
 repeat
  frames=frames+1;before=created
  assert(guarded:update(631+frames*.01,pc))
  assert(created-before<=19,'Each main-state PDA phase constructs at most one complete row (nineteen widgets) per EngineTick')
 until guarded.controlsReady or frames>=200
 assert(guarded.controlsReady and not guarded.controlBuilder and frames>1 and frames<200)
 assert(guarded.loading.widget.visibility==2,'Completed controls replace the temporary loading label')
 assert(guarded.root==root and guarded.pageHost.widget==page and guarded.tab.widget==tab,
  'Deferred controls complete inside the original safe page/tab pair without native selection or duplicates')
 assert(guarded:requestOpen(634,pc)and guarded.active and guarded.previewInput and guarded.rowWidgets[15])
 guarded:destroy()
end
-- A departed host cannot resume a suspended private widget constructor.
do
 local guarded=setup();view.Switcher:SetActiveWidgetIndex(3);view.Switcher.children[4].bOpenedFromDialog=true
 assert(not guarded:update(640,pc));view.Switcher:SetActiveWidgetIndex(0);assert(guarded:update(640.2,pc))
 assert(guarded.controlBuilder and not guarded.controlsReady)
 local touches=watchOwned(guarded,true);local before=created
 guarded:invalidate('deferred construction fixture retired')
 assert(not guarded.controlBuilder and not guarded.root and touches()==0 and created==before,
  'Invalidation discards the suspended constructor with zero reads or cleanup calls through its old widgets')
end
do
 local guarded=setup();view.Switcher:SetActiveWidgetIndex(3);view.Switcher.children[4].bOpenedFromDialog=true
 assert(not guarded:update(650,pc)and created==4)
 local sliderPath='/Script/UMG.Slider';missingUMG[sliderPath]=true
 view.Switcher:SetActiveWidgetIndex(0)
 local before=created
 assert(guarded:update(650.2,pc)and created==before and guarded.nextControlBuild and not guarded.controlBuilder)
 local probes=globalSearches
 for i=1,10 do assert(guarded:update(650.2+i*.1,pc))end
 assert(created==before and globalSearches==probes,'Missing deferred UMG classes use a five-second retry, not scans/allocations each frame')
 missingUMG[sliderPath]=nil
 for i=1,200 do guarded:update(656+i*.01,pc);if guarded.controlsReady then break end end
 assert(guarded.controlsReady,'A later-loaded primitive class recovers the original ordinary PDA graph')
 guarded:destroy()
end
do
 local guarded=setup();view.viewport=false;view.ownerPending=true;manager.OpenViews={}
 assert(not guarded:update(700,pc))
 local beforeSearches=globalSearches
 assert(not guarded:update(705.1,pc))
 assert(globalSearches-beforeSearches==1,'Periodic reseed first reconciles one manager search')
 beforeSearches=globalSearches;assert(not guarded:update(705.21,pc))
 assert(globalSearches-beforeSearches==1,'Next bounded discovery callback runs only one global native view fallback')
 beforeSearches=globalSearches;assert(not guarded:update(705.32,pc))
 assert(globalSearches-beforeSearches==1,'Third bounded discovery callback runs only one Blueprint view fallback')
 local oldManager=manager;manager=obj('ReplacementManager');manager.OpenViews={view};view.viewport=true;view.ownerPending=false
 assert(guarded:update(710.2,pc)and guarded.root,'Manager reconciliation recovers a fresh native view without construction notifications')
 oldManager.dead=true;guarded:destroy()
 nativeSeed=false;blueprintSeed=false
 guarded=setup();view.viewport=false;manager.OpenViews={}
 assert(not guarded:update(715,pc))
 nativeSeed=true;view.viewport=true
 assert(not guarded:update(720.1,pc),'Manager missing a viewport book does not invent completeness')
 assert(guarded:update(720.21,pc)and guarded.root,'Periodic global view fallback recovers a late viewport PDA omitted from OpenViews without notifications')
 guarded:destroy();nativeSeed=true
 guarded=setup();view.viewport=false;manager.OpenViews=nil
 assert(not guarded:update(720,pc))
 beforeSearches=globalSearches;assert(not guarded:update(725.1,pc))
 assert(globalSearches-beforeSearches==1,'Unreadable manager still starts with one periodic manager search')
 beforeSearches=globalSearches;assert(not guarded:update(725.21,pc))
 assert(globalSearches-beforeSearches==1,'Unreadable manager preserves bounded native view fallback')
 beforeSearches=globalSearches;assert(not guarded:update(725.32,pc))
 assert(globalSearches-beforeSearches==1,'Unreadable manager preserves bounded Blueprint view fallback')
 guarded:destroy()
 guarded=setup();view.viewport=false;manager.OpenViews={}
 assert(not guarded:update(700,pc))
 local before=nativeBridgeCalls
 for i=1,99 do assert(not guarded:update(700+i*.001,pc))end
 assert(nativeBridgeCalls==before,'Closed PDA skipped frames must inspect no native graph/controller object')
 guarded:update(700.101,pc)
 assert(nativeBridgeCalls>before,'Closed PDA still probes at its bounded 100ms deadline')
 guarded:destroy()
 local function idleCalls(hz)
  local g=setup();view.viewport=false;manager.OpenViews={};g:update(800,pc)
  local first=nativeBridgeCalls
  for i=1,hz do g:update(800+i/hz,pc)end
  local calls=nativeBridgeCalls-first;g:destroy();return calls
 end
 local sparse,dense=idleCalls(100),idleCalls(1000)
 assert(dense>0 and dense<=sparse*1.25,'Closed PDA native cost must follow elapsed probe deadlines rather than frame count')
 print(string.format('PASS closed PDA 100ms pure-Lua skips; native calls over1s at100Hz=%d at1000Hz=%d',sparse,dense))
 guarded=setup();view.viewport=false;manager.OpenViews={};guarded:update(900,pc)
 before=nativeBridgeCalls;view.viewport=true;manager.OpenViews={view};callback(view)
 assert(guarded:update(900.001,pc)and guarded.root and nativeBridgeCalls>before,
  'A native construction observer wakes a closed PDA inside its idle window')
 assert(guarded:requestOpen(900.002,pc)and guarded.active)
 for i=1,50 do
  before=nativeBridgeCalls;assert(guarded:update(900.002+i*.001,pc)and nativeBridgeCalls>before,
   'Active native PDA input/liveness must run on every EngineTick')
 end
 view.viewport=false;manager.OpenViews={};assert(not guarded:update(901,pc))
 before=nativeBridgeCalls;local oldInjections=#injections
 assert(guarded:requestOpen(901.001,pc)and nativeBridgeCalls>before and #injections>oldInjections,
  'Explicit F6 request bypasses the closed PDA gate and dispatches the native opener immediately')
 guarded:destroy()
 print('PASS native observer and F6 wake idle PDA immediately; active UI remains responsive every frame')
end
assert(rejectedBridgeCalls==0,'All UObject methods/factories must execute on the registered main EngineTick state')
do
 local guarded=setup(nil,true)
 assert(guarded.opts.synchronousControls==false and guarded:update(1000,pc)and created==4
  and not guarded.theme and not guarded.controlsReady,
  'Production first-open constructs only the genuine page/tab pair, not every editor widget in the same callback')
 assert(guarded:requestOpen(1000.001,pc)and not guarded.active and view.Switcher:GetActiveWidgetIndex()==7,
  'The real page acknowledges selection while its owned controls prepare')
 local root,page=guarded.root,guarded.pageHost.widget
 local frames=0;local maximum=0
 repeat
  frames=frames+1;local before=created
  guarded:update(1000.001+frames/60,pc)
  assert(not guarded.updateError,'Cold phase '..frames..': '..table.concat(logs,'; ',math.max(1,#logs-5)))
  maximum=math.max(maximum,created-before)
  assert(created-before<=19,'Every cold construction callback stays within one existing complete row phase')
  if frames==3 then
   local phase=guarded.controlPreparation
   view.Switcher:SetActiveWidgetIndex(3);view.Switcher.children[4].bOpenedFromDialog=true
   before=created;assert(not guarded:update(1000.002+frames/60,pc)and created==before and guarded.controlPreparation==phase,
    'A technician page interrupts class/resource preparation before any continuation is advanced')
   view.Switcher.children[4].bOpenedFromDialog=false;view.Switcher:SetActiveWidgetIndex(0)
  end
 until guarded.controlsReady or frames==200
 assert(guarded.controlsReady and frames>20 and frames<200 and guarded.root==root and guarded.pageHost.widget==page
  and not guarded.active and view.Switcher:GetActiveWidgetIndex()==0,
  'Cold preparation retains its exact native host and cannot reopen a page the user left while loading')
 assert(guarded:requestOpen(1004,pc)and guarded.active)
 local count=created;for i=1,20 do guarded:update(1004+i*.01,pc)end
 assert(created==count,'Later ordinary opens and live updates reuse the complete controls')
 guarded:destroy()
 guarded=setup(nil,true);guarded:update(1010,pc)
 assert(guarded.controlPreparation and not guarded.controlBuilder)
 local touches=watchOwned(guarded,true);count=created
 guarded:invalidate('cold preparation owner retired')
 assert(not guarded.controlPreparation and not guarded.controlBuilder and not guarded.root and touches()==0 and created==count,
  'Pure abandonment discards pending resource preparation without invoking any old native object')
 print(string.format('PASS default cold PDA phased preparation, dialog pause, navigation away and pure abandonment; phases=%d maxwidgets=%d',frames,maximum))
end
do
 local guarded=setup(nil,true);guarded:update(1100,pc)
 local now=1100
 while not guarded.controlBuilder do now=now+.01;guarded:update(now,pc)end
 local builder=guarded.controlBuilder;local index=builder.index;local clock=0
 guarded.opts.clock=function()local value=clock;clock=clock+.004;return value end
 local before=created;now=now+.01;guarded:update(now,pc)
 assert(builder.index==index+1 and created-before<=19 and guarded.loading.lastText:match('%d+%%'),
  'An already-costly phase defers the exact next phase and exposes finite progress, without widening the nineteen-widget bound')
 guarded:destroy()
 print('PASS cold constructor exact continuation under soft3msclock guard and explicit bounded progress')
end
print('PASS native PDA ownership, reusable controls/OSD, context invalidation, first-open technician restrictions, inactive dialog flags and fresh-book recovery')
