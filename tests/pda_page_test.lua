local methods,serial,fixture,creates={},0,nil,0
function methods:IsValid()return not self.dead end
function methods:GetAddress()return self.id end
function methods:IsAnyClass()return self.classObject==true end
function methods:GetFName()return {ToString=function()return self.name end}end
function methods:GetFullName()return self.full end
function methods:GetClass()return self.class end
function methods:GetOuter()return self.outer end
function methods:GetSuperStruct()return self.super end
function methods:GetAllChildren()return self.children or {}end
function methods:GetChildrenCount()return self.badCount or #(self.children or {})end
function methods:SetIsEnabled(value)self.enabled=value end
function methods:SetVisibility(value)self.visibility=value end
function methods:SetHorizontalAlignment(value)self.horizontal=value end
function methods:SetVerticalAlignment(value)self.vertical=value end
function methods:RemoveFromParent()
    self.removed=(self.removed or 0)+1
    if self.parent then
        for i,w in ipairs(self.parent.children)do if w==self then table.remove(self.parent.children,i);break end end
    end
    self.parent=nil
end
local function obj(name)
    serial=serial+1;return setmetatable({name=name,id=serial},{__index=methods})
end
function methods:AddChild(widget)
    assert(self==fixture.switcher and widget==fixture.created,'Only owned page may be parented')
    assert(widget.WidgetTree.RootWidget==fixture.root,'Page tree must be ready before Slate parent insertion')
    assert(widget.enabled==false and widget.visibility==2,'Late page insertion must not bypass native dialog restrictions')
    self.children[#self.children+1]=widget;widget.parent=self
    if fixture.failAttach then error('Failed after parent insertion')end
    fixture.slot=obj('WidgetSwitcherSlot');return fixture.slot
end
function methods:Create(context,class,owner)
    creates=creates+1
    assert(self==fixture.lib and context==fixture.pc and owner==fixture.pc and class==fixture.base,'Exact native base and owner required')
    if fixture.alias then return fixture.pages[1]end
    local widget=obj('ZoneFPVPage');widget.class=fixture.wrongClass and fixture.cooked or class
    widget.PDAPage=0 -- The native PDAPage constructor defaults to Map.
    if fixture.ignorePageID then
        widget.PDAPage=nil
        setmetatable(widget,{__index=function(_,key)if key=='PDAPage'then return 0 end;return methods[key]end,
            __newindex=function(t,key,value)if key~='PDAPage'then rawset(t,key,value)end end})
    end
    widget.WidgetTree=obj('PrivateTree');fixture.created=widget
    if fixture.existingRoot then widget.WidgetTree.RootWidget=obj('UnexpectedNativeContent')end
    return widget
end
StaticFindObject=function(path)
    if path=='/Script/Stalker2.PDAPage'or path=='/Script/Stalker2:PDAPage'then return fixture.findBase and fixture.base or nil end
    assert(path=='/Script/Stalker2.EPDAPageType'or path=='/Script/Stalker2:EPDAPageType')
    if fixture.missingEnum or fixture.colonEnum and path:find('%.EPDAPageType$')then return nil end
    return fixture.enum
end
local function setup(count)
    creates=0;fixture={}
    fixture.ancestor=obj('PageViewBase');fixture.ancestor.classObject=true;fixture.ancestor.full='Class /Script/Stalker2.PageViewBase'
    fixture.base=obj('PDAPage');fixture.base.classObject=true;fixture.base.full='Class /Script/Stalker2.PDAPage';fixture.base.super=fixture.ancestor
    fixture.cooked=obj('W_PDAMap_C');fixture.cooked.classObject=true;fixture.cooked.super=fixture.base
    fixture.enum=obj('EPDAPageType')
    fixture.enumValues={Map=0,Journal=1,Notes=2,Upgrades=3,Statistic=4,Bestiary=5,Tutorial=6,GetCount=7,EPDAPageType_MAX=8}
    function fixture.enum:ForEachName(fn)
        if fixture.badEnum then error('Unconstructed enum')end
        for name,value in pairs(fixture.enumValues)do
            fn({ToString=function()local full='EPDAPageType::'..name;return fixture.lowercaseNames and full:lower()or full end},value)
        end
    end
    fixture.pc=obj('Controller');fixture.view=obj('PDAView');fixture.view.WidgetTree=obj('NativeBookTree')
    fixture.switcher=obj('Switcher');fixture.switcher.children={};fixture.view.Switcher=fixture.switcher
    fixture.lib=obj('Default__WidgetBlueprintLibrary');fixture.pages={};fixture.root=obj('OwnCanvasRoot')
    for i=1,count or 2 do
        local page=obj('NativePage'..i);page.class=fixture.cooked;page.PDAPage=(i-1)%7
        fixture.pages[i]=page;fixture.switcher.children[i]=page
    end
    return dofile('mod/Scripts/pda_page.lua')
end
local function create(M,index)
    local page,err=M.new(fixture.view,fixture.pc,index or #fixture.pages,function()return fixture.lib end)
    if page then fixture.root.outer=page.tree end
    return page,err
end
local M=setup(7)
local page,err=create(M,7);assert(page,err)
assert(page.index==7 and page.tree==fixture.created.WidgetTree and creates==1)
assert(#fixture.switcher.children==7 and not page.attached,'Construction does not prematurely parent unfinished content')
assert(page.widget.bShouldBindWidgetInputs==false and page.widget.bShoudIgnoreInputOnPouse==false)
assert(page.widget.PDAPage==7 and page.pageID==7,'Owned PDAPage must not retain the default Map ID')
assert(page:attach(fixture.root));assert(#fixture.switcher.children==8 and fixture.switcher.children[8]==page.widget)
assert(not page.widget.enabled and page.widget.visibility==2)
assert(page:setAvailable(true)and page.widget.enabled and page.widget.visibility==0)
assert(page:setAvailable(false)and not page.widget.enabled and page.widget.visibility==2)
assert(page:setAvailable(true))
assert(fixture.slot.horizontal==0 and fixture.slot.vertical==0)
for i,original in ipairs(fixture.pages)do assert(fixture.switcher.children[i]==original and not original.removed)end
for _=1,1000 do assert(create(M,7)==page)end
assert(creates==1,'Host must be reused without repeated native creation')
assert(page:attach(fixture.root));page:destroy();page:destroy()
assert(#fixture.switcher.children==7 and fixture.created.removed==1)
for _,original in ipairs(fixture.pages)do assert(not original.removed)end

M=setup(2);assert(not create(M,3));assert(creates==0,'Index mismatch must fail before native creation')
fixture.switcher.badCount=3;assert(not create(M,2));assert(creates==0)

M=setup(6);assert(not create(M,6)and creates==0,'A shortened native book cannot inject our page at a builtin index')

M=setup(7);fixture.findBase=true;fixture.cooked.super=nil
assert(create(M,7),'Exact reflected class lookup can initialize a blank host')

M=setup(7);fixture.colonEnum=true
assert(create(M,7),'Installed colon enum path can establish the reserved page ID')
M=setup(7);fixture.lowercaseNames=true
assert(create(M,7),'Canonical FName casing cannot hide the live sentinel or builtin IDs')
M=setup(7);fixture.badEnum=true
local nameQueries=0
function fixture.enum:GetNameByValue(requested)
    nameQueries=nameQueries+1
    for name,value in pairs(fixture.enumValues)do
        if value==requested then return {ToString=function()return ('EPDAPageType::'..name):lower()end}end
    end
    return {ToString=function()return 'None'end}
end
page=assert(create(M,7))
assert(page.pageID==7 and nameQueries==8,'Native value lookup resolves the real sentinel without entering a failing callback')
assert(page:attach(fixture.root)and nameQueries==16,'Attachment rechecks the live IDs through the same bounded lookup')
page:destroy()
for _,fault in ipairs({'missing','throw','absentCount','fractionalCount','collidingCount','nativeReserved','nativeUnknown','wrongBase'})do
    M=setup(7)
    if fault=='missing'then fixture.missingEnum=true
    elseif fault=='throw'then fixture.badEnum=true
    elseif fault=='absentCount'then fixture.enumValues.GetCount=nil
    elseif fault=='fractionalCount'then fixture.enumValues.GetCount=7.5
    elseif fault=='collidingCount'then fixture.enumValues.GetCount=3
    elseif fault=='nativeReserved'then fixture.pages[1].PDAPage=7
    elseif fault=='nativeUnknown'then fixture.pages[1].PDAPage=nil
    else fixture.cooked.super=fixture.ancestor end
    assert(not create(M,7)and creates==0,fault..' must fail closed before native allocation')
end
M=setup(7);fixture.enumValues.GetCount=nil
local missingPage,missingError=create(M,7)
assert(not missingPage and missingError:find('observed ',1,true)and missingError:find('EPDAPageType::Upgrades=3',1,true),
    'A live compatibility failure includes bounded scalar enum evidence instead of discarding its reason')
M=setup(7);fixture.ignorePageID=true
assert(not create(M,7)and fixture.created.removed==1,'A no-op native page ID setter must fail readback and clean up')
M=setup(7);page=assert(create(M,7));fixture.enumValues.GetCount=8
assert(not page:attach(fixture.root)and fixture.created.removed==1,'Changed live enum must prevent attachment')
M=setup(7);page=assert(create(M,7));page.widget.PDAPage=0
assert(not page:attach(fixture.root),'A changed default-Map ID cannot enter the native Switcher')

-- Reproduce the installed native selector, not just AddChild: it casts every
-- child to PDAPage before reading the enum, including the appended index 7.
local function nativeSelect(switcher,requested)
    local found
    for index,child in ipairs(switcher.children)do
        local class=child:GetClass();local isPDAPage=false
        for _=1,16 do
            if not class then break end
            if class==fixture.base then isPDAPage=true;break end
            class=class:GetSuperStruct()
        end
        assert(isPDAPage,'Native PDAPage cast failed before its unconditional +0x2e8 read')
        if child.PDAPage==requested then found=index-1 end
    end
    switcher.selected=found;return found
end
M=setup(7)
local plain=obj('PlainPageViewBase');plain.class=fixture.ancestor;plain.PDAPage=7
fixture.switcher.children[8]=plain
assert(not pcall(nativeSelect,fixture.switcher,3),'Regression must reject the previously injected exact PageViewBase')
for technicianVisit=1,2 do
    M=setup(7);page=assert(create(M,7));assert(page:attach(fixture.root))
    assert(nativeSelect(fixture.switcher,3)==3,'Technician must find the native Upgrades page across new hosts')
    assert(nativeSelect(fixture.switcher,0)==0,'Owned page cannot collide with native Map')
    assert(#fixture.switcher.children==8 and page.widget.PDAPage==7,'Custom page keeps a reserved non-native ID')
    page:destroy()
    assert(nativeSelect(fixture.switcher,3)==3 and #fixture.switcher.children==7,'Cleanup preserves native technician pages')
end

M=setup(7);fixture.alias=true;assert(not create(M,7));assert(not fixture.pages[1].removed)
fixture.alias=false;assert(not create(M,7)and creates==1,'Attempted native factory failure is latched')

M=setup(7);fixture.wrongClass=true;assert(not create(M,7));assert(fixture.created.removed==1)
M=setup(7);fixture.existingRoot=true;assert(not create(M,7));assert(fixture.created.removed==1)

M=setup(7);page=assert(create(M,7));fixture.switcher.children[1],fixture.switcher.children[2]=fixture.switcher.children[2],fixture.switcher.children[1]
assert(not page:attach(fixture.root));assert(#fixture.switcher.children==7 and not page.attached)

M=setup(7);page=assert(create(M,7));fixture.failAttach=true
assert(not page:attach(fixture.root));assert(#fixture.switcher.children==7 and fixture.created.removed==1)
assert(not page:attach(fixture.root),'Failed host cannot reparent every tick')
M=setup(7);page=assert(create(M,7));fixture.root.outer=fixture.view.WidgetTree
assert(not page:attach(fixture.root),'An existing native tree root must never be shared with the owned page')
M=setup(7);page=assert(create(M,7));assert(page:attach(fixture.root))
local abandonedPage,abandonedSwitcher=page.widget,fixture.switcher
local staleAccesses=0
abandonedPage.IsValid=function()staleAccesses=staleAccesses+1;error('Recycled page must not be accessed')end
abandonedPage.RemoveFromParent=function()staleAccesses=staleAccesses+1;error('Recycled page must not be detached')end
page:abandon();page:abandon();page:destroy()
assert(staleAccesses==0 and #abandonedSwitcher.children==8,'Abandon releases Lua authority without native cleanup')
fixture.switcher=obj('ReplacementSwitcher');fixture.switcher.children={table.unpack(fixture.pages)}
fixture.view.Switcher=fixture.switcher
local fresh=assert(create(M,7));assert(fresh~=page and creates==2,'Abandon clears owner cache before same-wrapper reuse')
fresh:destroy()

M=setup(7);fixture.existingRoot=true;assert(not create(M,7))
fixture.existingRoot=false;M.forget(fixture.view)
assert(create(M,7),'Forgetting an old owner also releases its failed-construction marker')
print('pda_page_test: passed (native PDAPage selector contract, live reserved ID, two technician visits, initialized tree, ownership, bounded reuse and no-call abandonment)')
