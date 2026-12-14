-- ZoneFPV's tab belongs to NavigationPanel.SlotContainer; its page belongs to
-- PDAView.Switcher as an initialized PDAPage. All engine calls
-- run from the owner's EngineTick update. No viewport overlay, delegates,
-- Blueprint bytecode patch or per-frame widget creation. Opaque geometry is
-- queried through the guarded native adapter and returns scalar values only.
local here=debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])')
local model=dofile(here..'pda_model.lua')
local weaponSettings=dofile(here..'weapon_settings.lua')
local textLanguage=dofile(here..'pda_text.lua')
local nativeTab=dofile(here..'pda_tab.lua')
local nativePage=dofile(here..'pda_page.lua')
local nativeTheme=dofile(here..'pda_theme.lua')
local osdLayout=dofile(here..'pda_osd.lua')
local nativeGeometry=dofile(here..'pda_geometry.lua')
local M={}
-- Abandoning a host leaves its native children in place: it grants no
-- authority to remove them after a context/lifecycle change. Remember scalar
-- identities across M.new instances so that context flips cannot duplicate
-- those children in the same native book later.
local retiredHosts,retiredOrder={},{}
local observerInstalled,blueprintObserverInstalled,observerTarget=false,false,nil
local pdaBlueprint='/Game/GameLite/FPS_Game/UIRemaster/PDA/W_PDABookView.W_PDABookView_C'
local pdaBlueprintColon='/Game/GameLite/FPS_Game/UIRemaster/PDA/W_PDABookView:W_PDABookView_C'
local function invoke(o,k,...)return o[k](o,...)end
local function call(o,k,...)
    local ok,a,b=pcall(invoke,o,k,...)
    if ok then return a,b end
end
local function read(o,k)local ok,v=pcall(function()return o[k]end);if ok then return v end end
local function valid(o)return o~=nil and call(o,'IsValid')==true end
local function same(a,b)
    if a==b and a~=nil then return valid(a) end
    if not valid(a)or not valid(b)then return false end
    return call(a,'GetAddress')==call(b,'GetAddress')
end
local function identity(o)
    if not valid(o)or call(o,'HasAnyFlags',0x18030)==true then return end
    local address=call(o,'GetAddress');local name=call(call(o,'GetFName'),'ToString')
    local class=call(o,'GetClass');local classAddress=valid(class)and call(class,'GetAddress')
    if type(address)~='number'or address<=0 or type(name)~='string'or type(classAddress)~='number'or classAddress<=0 then return end
    return {address=address,name=name,classAddress=classAddress,key=tostring(address)..':'..name..':'..tostring(classAddress)}
end
local function identityMatches(saved,o)
    local current=identity(o)
    return saved~=nil and current~=nil and saved.key==current.key
end
local function retire(saved)
    if not saved or retiredHosts[saved.key]then return end
    retiredHosts[saved.key]=true;retiredOrder[#retiredOrder+1]=saved.key
    if #retiredOrder>256 then retiredHosts[table.remove(retiredOrder,1)]=nil end
end
local function unwrap(x)
    local kind=call(x,'type')
    if kind=='RemoteUnrealParam'or kind=='LocalUnrealParam'then return call(x,'get')end
    return x
end
local function each(array,fn)
    if type(array)=='table'and type(array.GetArrayNum)~='function'then
        for i,v in ipairs(array)do if i>64 then return false end;fn(v)end;return true
    end
    -- Use fresh bounded indexing, never UE4SS TArray:ForEach callbacks (the
    -- installed binding documents a Lua stack/GC failure for that iterator).
    return pcall(function()
        local n=array:GetArrayNum();assert(type(n)=='number'and n>=0 and n<=64 and n%1==0,'PDA array outside 0..64')
        for i=1,n do fn(unwrap(array[i]))end
    end)
end
local function color(r,g,b,a)return {R=r,G=g,B=b,A=a or 1}end
local function visible(o)
    if not valid(o)then return false end
    local v=call(o,'GetVisibility')
    return v~=nil and v~=1 and v~=2 and (call(o,'GetRenderOpacity')or 1)>.01
end
local function find(path)local ok,v=pcall(StaticFindObject,path);return ok and valid(v)and v or nil end
local function list(name)local ok,v=pcall(FindAllOf,name);return ok and v or {} end
local function exactPDAClass(view)
    if not valid(view)then return false end
    -- Other native books can inherit PDAView too. Only the known concrete
    -- PDA class (or its exact native class) is an authorized extension host.
    local class=call(view,'GetClass')
    if not valid(class)or call(class,'IsAnyClass')~=true then return false end
    local full=call(class,'GetFullName')
    local path=type(full)=='string'and (full:match('^%S+%s+(/.+)$')or full)
    -- The installed UE4SS build prints package/object separators as colons
    -- (including cooked generated classes), whereas the asset/notification
    -- path uses a dot. These are the same exact package and class; accepting
    -- only the asset spelling discarded the real manager-hosted PDA.
    local actual=path==pdaBlueprint or path==pdaBlueprintColon
        or path=='/Script/Stalker2.PDAView'or path=='/Script/Stalker2:PDAView'
    return actual,path
end
local function text(o,value)
    if o.lastText==value then return end
    o.widget:SetText(FText(value));o.lastText=value
end
function M.new(opts)
    assert(type(opts)=='table'and type(opts.snapshot)=='function'and type(opts.execute)=='function')
    local self={pending={},candidates={},rejected={},pages={},opts=opts,page=1,section=1,sectionSelections={},row=1,active=false,
        nextRefresh=0,selectRequested=false,keys={},status='',root=nil,pc=nil,seeded=false,nextProbe=0,
        nextDiscovery=0,diagnostics={},geometrySizes={},classCache={}}
    self.osdSearchText='';self.osdFolded={};self.osdGridVisible=true;self.paintCache={};self.placements={}
    self.geometry=opts.geometry or nativeGeometry.new(opts.root)
    local diagnose
    local build,detach,completeControls
    local function selectedSection(pages)
        local group=(pages or self.pages)[self.page]
        return group and group.sections[self.section]
    end
    local function rowsFor(section)
        section=section or selectedSection()
        return section and section.id==3 and self.osdRowWidgets or self.rowWidgets or {}
    end
    local function rowPrefix(cells,count)
        local prefix={[0]=0}
        for index=1,count do prefix[index]=prefix[index-1]+cells[index].height end
        return prefix
    end
    local function rowAnchor(state,offset)
        if not state or state.count==0 then return 1,0 end
        for index=1,state.count do
            if offset<state.prefix[index]then return index,math.max(0,offset-state.prefix[index-1])end
        end
        return state.count,math.max(0,offset-state.prefix[state.count-1])
    end
    local function anchoredRowOffset(state,index,within)
        if state.count==0 then return 0 end
        index=math.max(1,math.min(state.count,index))
        return state.prefix[index-1]+math.min(within,math.max(0,state.cells[index].height-1))
    end
    local function rowIdentity(section,item,index,snapshot)
        if not section or not item then return nil end
        local identity=section.id..':'..(item.key or item.label)
        if section.id==3 and index>=4 and index<=6 then
            identity=identity..':'..tostring(snapshot.osd and snapshot.osd.selectedItemID or 0)
        end
        return identity
    end
    local function cancelPreviewDrag(reason)
        local drag=self.previewDrag
        if drag and reason then
            self.dragCancellationCount=(self.dragCancellationCount or 0)+1
            local now=self.currentNow
            if type(now)=='number'and now==now and math.abs(now)<math.huge
                and now>=(self.nextDragDiagnostic or -math.huge)then
                self.nextDragDiagnostic=now+5
                if opts.log then pcall(opts.log,'PDA: OSD drag canceled: reason='..reason..'; item='..drag.id
                    ..'; mouse_seq='..tostring(drag.mouseSequence)..'; source_seq='..tostring(drag.sourceSequence)
                    ..'; pointer='..tostring(drag.lastX or drag.startX)..','..tostring(drag.lastY or drag.startY)
                    ..'; geometry='..tostring(drag.lastWidth)..'x'..tostring(drag.lastHeight)
                    ..'; suspended='..tostring(drag.suspended==true)..'; total='..self.dragCancellationCount)end
            end
        end
        if self.previewDrag then self.previewLayout=nil;self.nextRefresh=0 end
        self.previewDrag=nil;self.previewDraft=nil
    end
    local function geometrySize(widget)
        local cached=self.geometrySizes[widget]
        if cached and (self.currentNow or 0)<cached.untilTime and valid(widget)then return cached.width,cached.height end
        local ok,result=pcall(self.geometry.query,widget,self.slateLibrary,self.layoutLibrary)
        if ok and result then
            self.geometrySizes[widget]={width=result.width,height=result.height,untilTime=(self.currentNow or 0)+.1}
            return result.width,result.height
        end
    end
    local function defaultLibrary(name)
        local expected='Default__'..name
        local function accept(object,source)
            if not valid(object)or call(call(object,'GetFName'),'ToString')~=expected then return end
            diagnose('library-'..name,name..' resolved via '..source);return object
        end
        for _,path in ipairs({'/Script/UMG.'..expected,'/Script/UMG:'..expected})do
            local object=accept(find(path),'StaticFindObject');if object then return object end
        end
        if type(FindFirstOf)=='function'then
            local ok,object=pcall(FindFirstOf,name)
            object=ok and accept(object,'FindFirstOf')or nil;if object then return object end
        end
        local result
        each(list(name),function(object)if not result then result=accept(object,'FindAllOf')end end)
        if not result then diagnose('library-missing-'..name,'Default '..name..' unavailable')end
        return result
    end
    local function previewPointer()
        local ok,result,reason=pcall(self.geometry.query,self.previewBody,self.slateLibrary,self.layoutLibrary)
        if ok and result then
            self.geometrySizes[self.previewBody]={width=result.width,height=result.height,untilTime=(self.currentNow or 0)+.1}
            return result.x/result.width,result.y/result.height,result.width,result.height
        end
        diagnose('preview-pointer-'..tostring(reason),'OSD drag unavailable: '..tostring(reason or 'query failed')..'; saved positions retained')
    end
    local function previewHit(state,x,y,width,height)
        local layout=self.previewLayout
        if not layout or layout.width~=width or layout.height~=height then return osdLayout.hit(state,x,y,width,height)end
        if x<0 or x>1 or y<0 or y>1 then return end
        for i=#layout.bounds,1,-1 do
            local b=layout.bounds[i]
            if b.visible and b.width>0 and b.height>0 and x>=b.x and y>=b.y and x<b.x+b.width and y<b.y+b.height then return b.id end
        end
    end
    local function previewSelection(state,x,y,width,height)
        -- A handle near a clipped edge must not capture a fresh press from
        -- the neighbouring inspector. Existing captures may still move outside.
        if not(x>=0 and x<=1 and y>=0 and y<=1)then return end
        local id=state and state.selectedItemID or 0
        local box=self.previewLayout and self.previewLayout.bounds[id+1]
        if box and box.visible and math.abs(x-box.x-box.width)*width<=12 and math.abs(y-box.y-box.height)*height<=12 then
            return id,box
        end
        return previewHit(state,x,y,width,height)
    end
    local function previewDraftAt(drag,state,x,y)
        if not state or state.selectedItemID~=drag.id then return end
        if drag.resize then return osdLayout.dragSize(state,drag.id,x,y,drag.startX,drag.startY,drag.size,drag.width,drag.height)end
        return osdLayout.dragPosition(state,drag.id,x,y,drag.offsetX,drag.offsetY)
    end
    local capturing
    local function blockCaptureMouse()
        if not self.active or not capturing or not capturing()then return false end
        if visible(self.scroll)and call(self.scroll,'IsHovered')==true then return true end
        for _,b in ipairs(self.buttons or {})do
            if visible(b.widget)and call(b.widget,'IsHovered')==true then return true end
        end
        for _,r in ipairs(rowsFor())do if visible(r.root)then
            if visible(r.slider)and call(r.slider,'IsHovered')==true or visible(r.number)and call(r.number,'IsHovered')==true then return true end
        end end
        -- Native sibling tab buttons also cancel this capture on selection.
        -- Read only the already-bound, bounded navigation children.
        local hovered=false
        local tabs=read(read(self.view,'NavigationPanel'),'SlotContainer')
        each(call(tabs,'GetAllChildren'),function(tab)
            local button=read(tab,'Button')
            if visible(button)and call(button,'IsHovered')==true then hovered=true end
        end)
        return hovered
    end
    local function settingsContext(open)
        local section=selectedSection()
        self.mouseBlocked=open==true and blockCaptureMouse()or false
        if opts.settings and opts.settings.context then
            local ok,err=pcall(opts.settings.context,open==true,section and section.id or 0,self.mouseBlocked)
            if not ok and opts.log then opts.log('PDA settings context: '..tostring(err))end
        end
    end
    capturing=function()
        local current=opts.snapshot()or self.snapshot
        local capture=current and current.settings and current.settings.capture
        local active=capture and type(capture.row)=='number'and capture.row>=0
        local pending=self.capturePending and current and current.settings and current.settings.pending
        if not pending then self.capturePending=false end
        return active or pending
    end
    local function editingNumber()
        for _,widget in ipairs({self.osdSearch,self.osdX,self.osdY})do
            if visible(widget)and call(widget,'HasKeyboardFocus')==true then return true end
        end
        for _,r in ipairs(rowsFor())do
            if visible(r.number)and call(r.number,'HasKeyboardFocus')==true then return true end
        end
        return false
    end
    local language=textLanguage.new(opts.root or '')
    local function log(message)if opts.log then opts.log('PDA: '..message)end end
    diagnose=function(key,message)
        if self.diagnostics[key]then return end
        self.diagnostics[key]=true;log(message)
    end
    local function pdaOrdinal()
        if self.pdaOrdinal~=nil then return self.pdaOrdinal end
        local now=self.currentNow or 0
        if now<(self.nextEnumProbe or 0)then return end
        self.nextEnumProbe=now+5
        -- The reference SDK's ordinals can differ from the shipping build.
        -- Resolve the live enum through its two known native path spellings;
        -- no global object search or guessed ordinal authorizes native writes.
        for _,path in ipairs({'/Script/Stalker2.EWidgetNameEx','/Script/Stalker2:EWidgetNameEx'})do
            local enum=find(path)
            if enum then
                local ordinal
                local ok=pcall(function()
                    enum:ForEachName(function(name,value)
                        local full=call(name,'ToString')
                        local short=type(full)=='string'and full:match('([^:]+)$')
                        if short=='Upgrade'and type(value)=='number'and value>=0 and value<=2147483647 and value%1==0 then self.upgradeOrdinal=value end
                        if short=='PDA'
                            and type(value)=='number'and value>=0 and value<=2147483647 and value%1==0 then
                            ordinal=value
                        end
                    end)
                end)
                if ok and ordinal~=nil then
                    self.pdaOrdinal=ordinal
                    diagnose('enum-ready','Live EWidgetNameEx.PDA='..ordinal..'; exact PDA class and context checks enabled')
                    return ordinal
                end
            end
        end
        diagnose('enum-unavailable','PDA extension paused: live EWidgetNameEx.PDA unavailable; retrying every five seconds without changing native menus')
    end
    local function isPDAView(view)
        local actual,path=exactPDAClass(view)
        if not actual then
            -- Log only books with all PDA-like bindings, once per class and
            -- at most twelve classes per owner. This makes an incompatible
            -- native host visible without a per-frame/global-object dump.
            if valid(read(view,'Container'))and valid(read(view,'Switcher'))and valid(read(view,'NavigationPanel'))then
                local key='identity-class-'..tostring(path)
                if not self.diagnostics[key]and (self.classDiagnostics or 0)<12 then
                    self.classDiagnostics=(self.classDiagnostics or 0)+1
                    diagnose(key,'Native book excluded: class='..tostring(path)..'; WidgetName='..tostring(read(view,'WidgetName')))
                end
            end
            return false
        end
        local ordinal=pdaOrdinal()
        if ordinal==nil then return false end
        local context=read(view,'WidgetName')
        if context~=ordinal then
            diagnose('identity-context','Exact PDA class rejected for non-PDA context: class='..path..'; WidgetName='..tostring(context)..'; expected='..ordinal)
            return false
        end
        if not valid(read(view,'Container'))or not valid(read(view,'Switcher'))or not valid(read(view,'NavigationPanel'))then
            diagnose('identity-bindings','Exact PDA context is waiting for Container, Switcher and NavigationPanel bindings')
            return false
        end
        diagnose('identity-ready-'..path,'Exact PDA host accepted: class='..path..'; WidgetName='..tostring(context))
        return true
    end
    local function ownedByPlayer(widget,pc)
        -- UUserWidget ownership is reflected and is the actual local UI context.
        -- Do not use UE4SS's generic UObject:GetWorld virtual-table call here:
        -- it differs from the AActor helper. A missing/mismatched generic world
        -- used to discard every PDA/HUD candidate without a diagnostic.
        if not valid(widget)then return false end
        local owner=call(widget,'GetOwningPlayer')
        if valid(owner)then return same(owner,pc)end
        local player=call(widget,'GetOwningLocalPlayer')
        if valid(player)then return same(player,read(pc,'Player'))end
        -- Some game-created views have no FLocalPlayerContext until opened.
        -- A live native manager entry is sufficient in this single-player UI;
        -- a widget explicitly owned by a different player is never accepted.
        return self.managerViews and self.managerViews[call(widget,'GetAddress')]==true
    end
    local function observe()
        observerTarget=self
        if type(NotifyOnNewObject)~='function'then return end
        local function notify(object)
            local owner=observerTarget
            if owner and #owner.pending<16 then
                owner.pending[#owner.pending+1]={object=object,tries=0};owner.idleUntil=nil
            end
        end
        if not observerInstalled then observerInstalled=pcall(NotifyOnNewObject,'/Script/Stalker2.PDAView',notify)end
        if not blueprintObserverInstalled then blueprintObserverInstalled=pcall(NotifyOnNewObject,pdaBlueprint,notify)end
    end
    observe()
    local function make(class,parent,method)
        if self.controlBuilder then self.buildUnits=(self.buildUnits or 0)+1 end
        self.buildStage='construct '..class
        local object=StaticConstructObject(assert(self.classes[class],class),self.outer)
        assert(valid(object),'Failed to create '..class)
        if parent then assert(valid(parent[method or 'AddChild'](parent,object)),'Failed to parent '..class)end
        return object
    end
    local function label(parent,value,size,tint,role)
        local w=make('TextBlock',parent)
        self.buildStage='TextBlock.Font'
        local ok,err=self.theme:label(w,size or 16,tint or self.theme.colors.text,role)
        assert(ok,err)
        w:SetText(FText(value or ''))
        w:SetVisibility(3) -- decorative text cannot intercept its parent's mouse click.
        return {widget=w,lastText=value or ''}
    end
    local function at(w,x,y,width,height,z)
        local old=self.placements[w]
        if old and old[1]==x and old[2]==y and old[3]==width and old[4]==height and old[5]==z then return end
        local slot=w.Slot
        slot:SetAnchors({Minimum={X=x,Y=y},Maximum={X=x+width,Y=y+height}})
        slot:SetOffsets({Left=0,Top=0,Right=0,Bottom=0})
        if z then slot:SetZOrder(z)end
        self.placements[w]={x,y,width,height,z}
    end
    -- These are painting hints for our private widgets only. Host, ownership
    -- and input guards still run afresh; no native authority is cached here.
    local function paint(w,method,value)
        local key
        if type(value)=='table'then
            local c=value.SpecifiedColor or value
            key=table.concat({c.R or '',c.G or '',c.B or '',c.A or '',c.X or '',c.Y or '',value.ColorUseRule or ''},':')
        else key=tostring(value)end
        local cache=self.paintCache[w]or {};self.paintCache[w]=cache
        if cache[method]==key then return end
        w[method](w,value);cache[method]=key
    end
    local function naturalCaptionWidth(entry,value,fontSize)
        local key=value..':'..fontSize
        if entry.naturalKey==key then return entry.naturalWidth end
        call(entry.widget,'SetAutoWrapText',false);text(entry,value)
        call(entry.widget,'ForceLayoutPrepass')
        local size=call(entry.widget,'GetDesiredSize');local width=read(size,'X')
        local measured=type(width)=='number'and width>0 and width<1000000
        entry.naturalKey=measured and key or nil
        entry.naturalWidth=measured and width or (utf8.len(value)or #value)*fontSize
        return entry.naturalWidth
    end
    local function fitCaption(entry,value,width,fontSize)
        local key=value..':'..math.floor(width)..':'..fontSize
        if entry.captionLayout==key then text(entry,entry.captionRendered);return entry.captionHeight end
        -- SetWrapTextAt is not a reflected UFunction in this engine version.
        -- Measure our real font through the existing small UWidget methods,
        -- and insert explicit line breaks. No opaque Slate geometry crosses
        -- Lua, and a stale automatic wrap cannot overflow a fixed list row.
        call(entry.widget,'SetAutoWrapText',false)
        call(entry.widget,'SetClipping',1)
        local measurements=0;local allMeasured=true
        local function measure(value)
            text(entry,value);call(entry.widget,'ForceLayoutPrepass')
            local desired=call(entry.widget,'GetDesiredSize')
            local w,h=read(desired,'X'),read(desired,'Y')
            measurements=measurements+1
            if type(w)=='number'and w>0 and w<1000000 and type(h)=='number'and h>0 and h<1000000 then return w,h end
            allMeasured=false
            return (utf8.len(value)or #value)*fontSize, fontSize*1.9
        end
        local lines,line={},''
        local full=measure(value)
        if full<=width then line=value else
            for word in value:gmatch('[^ \t\r\n\v\f]+')do -- keep UTF-8 bytes intact across locales
                local candidate=line==''and word or line..' '..word
                if measure(candidate)>width and line~=''then lines[#lines+1]=line;line=''end
                if line~=''then line=line..' '..word else line=word end
                if measure(line)>width then
                    -- Bound pathological unbroken tokens too, at UTF-8 code
                    -- point boundaries; ordinary labels have only short words.
                    local chars={};for _,cp in utf8.codes(line)do chars[#chars+1]=utf8.char(cp)end
                    while #chars>0 do
                        local low,high,best=1,#chars,1
                        while low<=high do
                            local middle=math.floor((low+high)/2)
                            if measure(table.concat(chars,'',1,middle))<=width then best=middle;low=middle+1 else high=middle-1 end
                        end
                        local chunk=table.concat(chars,'',1,best)
                        for _=1,best do table.remove(chars,1)end
                        if #chars>0 then lines[#lines+1]=chunk else line=chunk end
                    end
                end
                assert(measurements<256,'PDA caption measurement outside bounded label')
            end
        end
        lines[#lines+1]=line
        local rendered=table.concat(lines,'\n');local _,height=measure(rendered)
        entry.captionRendered=rendered
        entry.captionLayout,entry.captionHeight=allMeasured and key or nil,math.max(height,#lines*fontSize*1.6)
        return entry.captionHeight
    end
    local function decoration(parent,x,y,width,height,tint)
        local w=make('Border',parent);at(w,x,y,width,height)
        w:SetBrushColor(tint);w:SetVisibility(3) -- visual only, never intercept input.
        return w
    end
    local function button(parent,caption,fn,tint)
        local w=make('Button',parent)
        local ok,err=self.theme:button(w,false,false);assert(ok,err)
        local t=label(w,caption,17,tint)
        local value={widget=w,text=t,action=fn,pressed=false,tint=tint}
        self.buttons[#self.buttons+1]=value;return value
    end
    local function attachedIdentity()
        local binding=self.viewBindings
        local tokens=binding and binding.identities
        if not tokens or not identityMatches(tokens.view,self.view)or not isPDAView(self.view)then return false end
        local navigation=read(self.view,'NavigationPanel')
        local hostMatches=identityMatches(tokens.tree,read(self.view,'WidgetTree'))
            and identityMatches(tokens.container,read(self.view,'Container'))
            and identityMatches(tokens.switcher,read(self.view,'Switcher'))
            and identityMatches(tokens.navigation,navigation)
            and identityMatches(tokens.tabs,read(navigation,'SlotContainer'))
        if not hostMatches or self.constructing or not self.root then return hostMatches end
        local owned=self.ownedBindings
        if not owned or not self.pageHost or not self.tab
            or not identityMatches(owned.root,self.root)or not identityMatches(owned.body,self.body)
            or not identityMatches(owned.page,self.pageHost.widget)or not identityMatches(owned.tab,self.tab.widget)then return false end
        local tree=read(self.pageHost.widget,'WidgetTree')
        return identityMatches(owned.tree,tree)and identityMatches(owned.root,read(tree,'RootWidget'))
            and identityMatches(owned.tree,call(self.root,'GetOuter'))
            and identityMatches(owned.root,call(self.body,'GetParent'))
            and identityMatches(tokens.switcher,call(self.pageHost.widget,'GetParent'))
            and identityMatches(tokens.tabs,call(self.tab.widget,'GetParent'))
            and identityMatches(owned.button,read(self.tab.widget,'Button'))and identityMatches(owned.button,self.tab.button)
    end
    local function clearPanel()
        self.root,self.view,self.body,self.buttons,self.rowWidgets,self.sidebar,self.sectionTabs=nil,nil,nil,nil,nil,nil,nil
        self.preview,self.previewTexts,self.previewLines,self.previewResizeHandle,self.previewScene=nil,nil,nil,nil,nil
        self.previewLayout=nil
        self.osdRowWidgets,self.previewBody,self.previewInput,self.previewOutline=nil,nil,nil,nil
        self.osdItemTitle,self.osdItemScroll,self.osdItemList,self.osdItemButtons,self.osdSelected=nil,nil,nil,nil,nil
        self.osdSearch,self.osdX,self.osdY,self.osdWorkbenchButtons,self.osdGroupButtons,self.osdChrome=nil,nil,nil,nil,nil,nil
        self.osdPropertyTitle,self.osdProfileButtons,self.osdGuideLines=nil,nil,nil
        self.osdGridButton,self.osdGridWidgets=nil,nil
        self.osdFonts,self.osdCoordinateRow=nil,nil
        self.fontPreviewLibrary,self.fontPreviewTextures=nil,nil
        self.osdSearchHint,self.osdFontExpanded=nil,nil
        self.osdColorButtons=nil
        self.osdCoordinateCaptions,self.osdCoordinateTexts,self.osdCoordinateDraft,self.osdCoordinateID=nil,nil,nil,nil
        self.sidebarBackground,self.sidebarDivider=nil,nil
        self.scroll,self.rowList,self.scrolledSection=nil,nil,nil
        self.wheelBox,self.wheelBridge,self.wheelState=nil,nil,nil
        self.rowTopSpacer,self.rowBottomSpacer,self.rowWindowStart,self.rowScrollOffset=nil,nil,nil,nil
        self.rowHeightState=nil
        self.theme,self.previousIndex,self.viewBindings,self.surfaceFrame=nil,nil,nil,nil
        self.previewDrag,self.previewDraft,self.capturePending=nil,nil,nil
        self.active=false;self.geometrySizes={};self.paintCache={};self.placements={}
        self.navigationPending,self.navigationKeys,self.navigationSequences=nil,nil,nil
        self.outer,self.classes,self.slateLibrary,self.layoutLibrary=nil,nil,nil,nil
        self.title,self.description,self.feedback,self.resources,self.rowHelp,self.sidebarTitle=nil,nil,nil,nil,nil,nil
        self.loading=nil
        self.rateGraph,self.rateGraphLines,self.rateGraphLabels=nil,nil,nil
        self.exitHint,self.telemetry,self.previewTitle,self.previewHint=nil,nil,nil,nil
        self.ownedBindings,self.constructing=nil,nil
        self.controlBuilder,self.controlPreparation,self.controlsReady,self.buildUnits,self.nextControlBuild=nil,nil,nil,nil,nil
        self.idleFrom,self.idleUntil=nil,nil
        self.previewMouseSequence=nil
        self.permissionHostKey,self.permissionAllowed,self.ownedAvailable,self.modeRestriction=nil,nil,nil,nil
    end
    local function abandon(reason)
        -- A valid UObject address can now refer to a replaced native screen.
        -- Do not navigate it, commit edits, or call any cached widget cleanup.
        local identities=self.viewBindings and self.viewBindings.identities
        local saved=identities and identities.view
        for _,entry in pairs(identities or{})do retire(entry)end
        if saved then self.rejected[saved.address]=true end
        if self.tab then self.tab:abandon();self.tab=nil end
        if self.pageHost then self.pageHost:abandon();self.pageHost=nil end
        nativeTab.forget(self.view);nativePage.forget(self.view)
        clearPanel();self.nativeOpen=false;self.openView=nil;self.nextDiscovery=0
        self.inject=nil;self.selectRequested=false;self.requestUntil=nil
        self.pending={};self.candidates={};self.candidateIdentities={};self.managers={};self.managerIdentities={}
        self.managerViews={};self.nativeViews={};self.seeded=false;self.nextProbe=0;self.nextFallbackProbe=nil;self.deferredViewSeed=nil;self.probedOnce=nil
        settingsContext(false)
        log((reason or 'PDA host identity changed')..'; cached handles abandoned without native UI writes')
    end
    function self:invalidate(reason)
        -- Called before any cached UObject access after ClientRestart/load.
        -- All operations here and in abandon() are Lua bookkeeping only.
        abandon(reason or 'PDA lifecycle invalidated')
        self.ownerContext=nil;self.pc=nil;self.rejected={};self.diagnostics={};self.classDiagnostics=0
        self.nativeBlocked=false
    end
    local function contextSnapshot(pc)
        local controller=identity(pc)
        if not controller then return end
        local pawn=identity(read(pc,'Pawn'));local world=identity(call(pc,'GetWorld'))
        if not pawn or not world then return end
        return {key=controller.key..'|'..pawn.key..'|'..world.key}
    end
    local function ensureContext(pc)
        local fresh=contextSnapshot(pc)
        if not fresh then
            if self.ownerContext or self.view or self.inject then self:invalidate('PDA player context unavailable')end
            return false
        end
        if self.ownerContext and self.ownerContext.key~=fresh.key then self:invalidate('PDA controller, pawn or world changed')end
        self.ownerContext=fresh;self.pc=pc;return true
    end
    local function suspend()
        -- A separate native book can temporarily cover an unchanged PDA.
        -- Retain the graph, but perform no reads/writes through its handles
        -- until ownership and the entire graph have been revalidated later.
        self.active=false;self.suspended=true;self.nativeOpen=false;self.openView=nil
        self.inject=nil;self.selectRequested=false;self.requestUntil=nil
        self.navigationPending,self.navigationKeys,self.navigationSequences=nil,nil,nil
        cancelPreviewDrag();self.capturePending=false
        for _,button in ipairs(self.buttons or{})do button.pressed=false end
        for _,rows in ipairs({self.rowWidgets or{},self.osdRowWidgets or{}})do
            for _,row in ipairs(rows)do row.pending=nil;row.submitted=nil;row.dragging=false end
        end
        settingsContext(false)
    end
    local function nativeBook(v)
        local class=call(v,'GetClass');local stamp=identity(class)
        self.bookClasses=self.bookClasses or{}
        if stamp and self.bookClasses[stamp.key]~=nil then return self.bookClasses[stamp.key]end
        local book=exactPDAClass(v)
        if not book then
            for _=1,16 do
                if not valid(class)then break end
                local full=call(class,'GetFullName')
                if type(full)=='string'and full:match('/Script/Stalker2[%.:]BookViewBase$')then book=true;break end
                class=call(class,'GetSuperStruct')
            end
        end
        if stamp then self.bookClasses[stamp.key]=book==true end
        return book==true
    end
    local function retiredView(view,saved)
        if saved and retiredHosts[saved.key]then return true end
        for _,field in ipairs({'WidgetTree','Container','Switcher','NavigationPanel'})do
            local node=identity(read(view,field))
            if node and retiredHosts[node.key]then return true end
        end
        local tabs=identity(read(read(view,'NavigationPanel'),'SlotContainer'))
        return tabs~=nil and retiredHosts[tabs.key]==true
    end
    local function nativeRestriction(view)
        -- Book binding flags and hint enabled states also change in ordinary
        -- PDA setup. They do not establish a technician/dialog mode. Only
        -- the active native page's dialog state can authorize this book.
        local switcher=read(view,'Switcher')
        local hostID,switcherID=identity(view),identity(switcher)
        if not hostID or not switcherID then return 'waiting for native book' end
        local key=hostID.key..'|'..switcherID.key
        local page=call(switcher,'GetActiveWidget')
        if not valid(page)then
            local index=call(switcher,'GetActiveWidgetIndex')
            if type(index)=='number'and index>=0 and index<64 then page=call(switcher,'GetChildAt',index)end
        end
        local own=self.ownedBindings and self.ownedBindings.page
        if own and identityMatches(own,page)then
            -- Our default-false dialog flag cannot grant access. Retain the
            -- last actual native page's mode for this exact book and switcher.
            if self.permissionHostKey==key and self.permissionAllowed then return end
            return 'no ordinary native page acknowledgement'
        end
        local fromDialog=read(page,'bOpenedFromDialog')
        if type(fromDialog)~='boolean'then return 'waiting for native page mode (type='..type(fromDialog)..')' end
        -- Inactive Upgrades can retain true after the technician closes.
        self.permissionHostKey=key;self.permissionAllowed=not fromDialog
        if fromDialog then return 'active page opened from dialog' end
    end
    local function ownedAvailability(allowed)
        if not self.root or not self.tab or not self.pageHost then return true end
        if not attachedIdentity()then abandon('PDA graph changed before availability update');return false end
        if self.ownedAvailable==allowed then return true end
        local ok,err=self.tab:setAvailable(allowed)
        if ok then ok,err=self.pageHost:setAvailable(allowed)end
        if not ok then abandon('Owned PDA availability failed: '..tostring(err));return false end
        self.ownedAvailable=allowed
        if not allowed then call(self.body,'SetVisibility',1)end
        return true
    end
    local function restrictOwned(reason)
        if self.modeRestriction~=reason then log('ZoneFPV unavailable in native PDA mode: '..reason)end
        self.modeRestriction=reason
        ownedAvailability(false);suspend()
        self.nativeBlocked=true;return true
    end
    local function blockedByNativeBook()
        self.nativeBlocked=false
        local ordinal=pdaOrdinal();if ordinal==nil then return false end
        local nativeCandidates={}
        for i,manager in ipairs(self.managers or {})do
            if i>4 then break end
            local saved=self.managerIdentities and self.managerIdentities[i]
            if not identityMatches(saved,manager)then
                abandon('PDA UI manager identity changed');self.nativeBlocked=true;return true
            end
            local blocked=false;local blockedIdentity
            each(read(manager,'OpenViews'),function(v)
                if blocked or not valid(v)then return end
                -- A still-valid manager from a previous player/world may
                -- remain in the seed. An explicit foreign owner cannot
                -- cover this player's PDA; ownerless native books remain
                -- eligible because their manager is the visibility source.
                local owner=call(v,'GetOwningPlayer')
                if valid(owner)and not same(owner,self.pc)then return end
                local context=read(v,'WidgetName')
                local book=false
                if self.upgradeOrdinal~=nil and context==self.upgradeOrdinal then book=true
                elseif context~=ordinal then book=nativeBook(v)end
                if not book and context==ordinal and visible(v)and #nativeCandidates<64 then nativeCandidates[#nativeCandidates+1]=v end
                -- OpenViews is read fresh, including inside discovery's cache
                -- window. An open technician/book screen takes precedence
                -- over a cached PDA that still claims viewport visibility.
                if book and visible(v)then blocked=true;blockedIdentity=identity(v)end
            end)
            if blocked then
                local saved=self.viewBindings and self.viewBindings.identities and self.viewBindings.identities.view
                if saved and blockedIdentity and saved.address==blockedIdentity.address then abandon('PDA host repurposed for a non-PDA book')
                else suspend()end
                self.nativeBlocked=true;self.nativeOpen=false;self.openView=nil
                return true
            end
        end
        -- Covering native books take precedence over every cached PDA read,
        -- including when another manager lists the old ordinary book first.
        local currentPDA={}
        for _,view in ipairs(nativeCandidates)do
            if isPDAView(view)and not retiredView(view,identity(view))then currentPDA[#currentPDA+1]=view end
        end
        local saved=self.viewBindings and self.viewBindings.identities and self.viewBindings.identities.view
        if saved then
            for _,view in ipairs(currentPDA)do
                local fresh=identity(view)
                if fresh and fresh.key~=saved.key then
                    -- A new manager-owned book supersedes the old one even
                    -- while its wrappers and old selected page remain valid.
                    -- Drop authority before querying any old owned children.
                    local managers,identities=self.managers,self.managerIdentities
                    abandon('Native PDA manager switched hosts')
                    -- This frame's managers were already revalidated. Keep
                    -- that current authority when constructing a disabled
                    -- dialog tab, so a later ordinary host can be observed.
                    self.managers,self.managerIdentities=managers,identities
                    break
                end
            end
        end
        for _,view in ipairs(currentPDA)do
            if not retiredView(view,identity(view))then
                local reason=nativeRestriction(view)
                if reason then
                    -- Keep the owned tab in the technician's top row as a
                    -- disabled label. Unknown/initializing modes still wait;
                    -- only a confirmed native dialog may create this pair.
                    if reason=='active page opened from dialog'and not self.root and not self.constructing then
                        local id=call(view,'GetAddress');local now=self.currentNow or 0
                        if type(self.rejected[id])=='number'and now>=self.rejected[id]then self.rejected[id]=nil end
                        if not self.rejected[id]then
                            local ok,err=pcall(build,view,true)
                            if not ok then
                                local retryClasses=self.classPending==true
                                detach(true);self.rejected[id]=retryClasses and now+5 or true
                                diagnose('dialog-build-'..tostring(id)..'-'..tostring(err),'Disabled technician tab unavailable: '..tostring(err))
                            end
                        end
                    end
                    return restrictOwned(reason)
                end
            end
        end
        if self.view and self.root then
            if not attachedIdentity()then abandon();self.nativeBlocked=true;return true end
            local reason=nativeRestriction(self.view)
            if reason then return restrictOwned(reason)end
            if not ownedAvailability(true)then self.nativeBlocked=true;return true end
        end
        if self.modeRestriction then log('Ordinary PDA mode restored; ZoneFPV available');self.modeRestriction=nil end
        self.suspended=false
        return false
    end
    local function show(value,nativeSelection)
        self.wheelState=nil
        local fresh=contextSnapshot(self.pc)
        if not fresh or not self.ownerContext or fresh.key~=self.ownerContext.key then abandon('PDA player context changed before selection');return end
        if blockedByNativeBook()then return end
        if self.view and not attachedIdentity()then abandon();return end
        if not value then cancelPreviewDrag();settingsContext(false)end
        if not self.root or not valid(self.body)then return end
        if not value and self.commitSliders then self:commitSliders()end
        local sw=read(self.view,'Switcher')
        if value and not nativeSelection then
            local previous=call(sw,'GetActiveWidgetIndex')
            if previous~=self.pageHost.index then self.previousIndex=previous end
            -- This synchronously dispatches the native BookView selection.
            -- InitClickTransition schedules a timer that visits every tab.
            call(read(self.view,'NavigationPanel'),'ClickMenuButton',FName('ZoneFPV'))
            value=call(sw,'GetActiveWidgetIndex')==self.pageHost.index
            if not value then diagnose('select','Native ZoneFPV page selection was not acknowledged')end
        end
        value=value and self.controlsReady==true
        self.active=value
        if value then self.previewPressed=call(self.previewInput,'IsPressed')==true end
        settingsContext(value)
        -- Page index owns selection. The animated underline can temporarily
        -- fade out and must not close the page or overwrite native styles.
        if self.tab and value and not nativeSelection then self.tab:setActive(true)end
        self.body:SetVisibility(value and 0 or 1)
        self.nextRefresh=0
    end
    function self:close()show(false)end
    detach=function(withoutNavigation)
        if self.view and not attachedIdentity()then abandon();return end
        if not withoutNavigation and self.pageHost and valid(self.view)and call(read(self.view,'Switcher'),'GetActiveWidgetIndex')==self.pageHost.index then
            local sibling=call(read(read(self.view,'NavigationPanel'),'SlotContainer'),'GetChildAt',self.previousIndex or 0)
            local id=read(sibling,'ButtonId')
            if id then call(read(self.view,'NavigationPanel'),'ClickMenuButton',id)end
        end
        if withoutNavigation then cancelPreviewDrag();settingsContext(false);self.active=false else show(false)end
        if self.tab then self.tab:destroy();self.tab=nil end
        if self.pageHost then self.pageHost:destroy();self.pageHost=nil end
        if valid(self.root)then call(self.root,'RemoveFromParent')end
        clearPanel()
    end
    local function refresh()
        if not self.controlsReady then return end
        if self.view and not self.constructing and not attachedIdentity()then abandon();return end
        -- A missing pointer publication keeps only the already painted draft.
        -- It cannot query geometry, repaint from a stale pointer or publish.
        if self.previewDrag and self.previewDrag.suspended then return end
        local snapshot=opts.snapshot()or {}
        if self.previewDrag and self.previewDraft and type(snapshot.osd)=='table'then
            local copy={};for k,v in pairs(snapshot)do copy[k]=v end;copy.osd={}
            for k,v in pairs(snapshot.osd)do copy.osd[k]=v end;copy.osd.items={}
            for i,item in ipairs(snapshot.osd.items or {})do local entry={};for k,v in pairs(item)do entry[k]=v end;copy.osd.items[i]=entry end
            local item=copy.osd.items[self.previewDraft.id+1]
            if item then
                if self.previewDraft.size then item.size=self.previewDraft.size
                else item.x,item.y=self.previewDraft.x,self.previewDraft.y end
            end
            snapshot=copy
        end
        local sizeRow=self.osdRowWidgets and self.osdRowWidgets[5]
        if sizeRow and sizeRow.pending and snapshot.osd
            and sizeRow.pending.selectedID==(snapshot.osd.selectedItemID or 0) then
            local copy={};for k,v in pairs(snapshot)do copy[k]=v end;copy.osd={}
            for k,v in pairs(snapshot.osd)do copy.osd[k]=v end;copy.osd.items={}
            for i,item in ipairs(snapshot.osd.items or {})do local entry={};for k,v in pairs(item)do entry[k]=v end;copy.osd.items[i]=entry end
            local item=copy.osd.items[(snapshot.osd.selectedItemID or 0)+1]
            if item then item.size=sizeRow.pending.number end
            snapshot=copy
        end
        self.snapshot=snapshot
        local tr=opts.translate or language.translate
        if self.exitHint then text(self.exitHint,'Esc  '..tr('Выход'))end
        self.pages=model.pages(snapshot,tr)
        self.page=math.max(1,math.min(#self.pages,self.page))
        local group=self.pages[self.page]
        self.section=math.max(1,math.min(#group.sections,self.section))
        local p=selectedSection();local preview=p.id==3;self.row=math.max(1,math.min(#p.rows,self.row))
        if p.id~=3 then cancelPreviewDrag()end
        settingsContext(self.active)
        text(self.title,preview and tr('Редактор OSD · Рабочее поле')or group.label);text(self.description,p.description)
        at(self.title.widget,preview and .240 or .272,.035,preview and .580 or .70,.065)
        paint(self.description.widget,'SetVisibility',preview and 1 or 3)
        paint(self.sidebarTitle.widget,'SetVisibility',preview and 1 or 3)
        if self.sidebarBackground then paint(self.sidebarBackground,'SetVisibility',preview and 1 or 3);self.sidebarDivider:SetVisibility(preview and 1 or 3)end
        for i,b in ipairs(self.sectionTabs or {})do
            local section=group.sections[i];paint(b.widget,'SetVisibility',section and not preview and 0 or 1)
            paint(b.background,'SetVisibility',section and not preview and 3 or 1);b.underline:SetVisibility(section and not preview and 3 or 1)
            if section then
                local selected=i==self.section
                text(b.text,section.label);self.theme:button(b.widget,selected,b.hovered==true)
                paint(b.text.widget,'SetColorAndOpacity',{SpecifiedColor=selected and self.theme.colors.tabText or b.hovered and self.theme.colors.text or self.theme.colors.muted,ColorUseRule=0})
                self.theme:tabBacking(b.background,selected,b.hovered==true)
                paint(b.underline,'SetBrushColor',selected and self.theme.colors.transparent or self.theme.colors.rule)
            end
        end
        for i,b in ipairs(self.sidebar)do
            paint(b.widget,'SetVisibility',preview and 1 or 0);b.background:SetVisibility(preview and 1 or 3)
            text(b.text,self.pages[i].label)
            local selected=i==self.page
            paint(b.background,'SetBrushColor',selected and self.theme.colors.rowActive or b.hovered and self.theme.colors.hover or self.theme.colors.transparent)
            paint(b.left,'SetVisibility',not preview and selected and 3 or 2);b.right:SetVisibility(not preview and selected and 3 or 2)
            paint(b.text.widget,'SetColorAndOpacity',{SpecifiedColor=selected and self.theme.colors.amber or b.hovered and self.theme.colors.text or self.theme.colors.navText,ColorUseRule=0})
        end
        local bodyWidth,bodyHeight=geometrySize(self.body)
        local workbench=osdLayout.workbench(bodyWidth,bodyHeight)
        local rowX,rowWidth=preview and workbench.properties.x or .272,preview and workbench.properties.w or .70
        at(self.scroll,rowX,preview and workbench.properties.y or p.id==11 and .49 or .25,rowWidth,preview and workbench.properties.h or p.id==11 and .325 or .565)
        if self.rateGraph then
            local graph=p.id==11 and model.rateCurves(snapshot)
            paint(self.rateGraph,'SetVisibility',graph and 3 or 1)
            if p.id==11 then
                if graph then
                    local gw,gh=(bodyWidth or 1600)*.70,(bodyHeight or 900)*.22
                    for axis,curve in ipairs(graph.axes)do for i=1,20 do
                        local a,b=curve.points[i],curve.points[i+1];local x,y=.075+a.x*.90,.88-a.value/graph.maximum*.69
                        local dx,dy=(b.x-a.x)*.90*gw,-(b.value-a.value)/graph.maximum*.69*gh
                        local line=self.rateGraphLines[(axis-1)*20+i]
                        at(line,x,y,math.sqrt(dx*dx+dy*dy)/gw,2/gh,3)
                        local angle=math.deg(math.atan(dy,dx));if line.rateAngle~=angle then line:SetRenderTransformAngle(angle);line.rateAngle=angle end
                    end end
                    text(self.rateGraphLabels[4],string.format('%d °/s     0 → 100%%',graph.maximum))
                end
            end
        end
        if self.osdCoordinateRow then paint(self.osdCoordinateRow,'SetVisibility',preview and 0 or 1)end
        if self.osdSearch then
            local hint=tr('Найти элемент')
            if self.osdSearchHint~=hint then call(self.osdSearch,'SetHintText',FText(hint));self.osdSearchHint=hint end
            paint(self.osdSearch,'SetVisibility',preview and 0 or 1)
            paint(self.osdX,'SetVisibility',preview and 0 or 1)
            paint(self.osdY,'SetVisibility',preview and 0 or 1)
            for _,w in ipairs(self.osdChrome or {})do paint(w,'SetVisibility',preview and 3 or 1)end
            for _,b in ipairs(self.osdWorkbenchButtons or {})do
                paint(b.widget,'SetVisibility',preview and 0 or 1)
                if b.osdLabel then text(b.text,(b.osdBack and '←  'or '')..tr(b.osdLabel))end
            end
            local grid=self.osdGridVisible~=false
            text(self.osdGridButton.text,tr('Сетка')..(grid and '  ✓'or '  —'))
            self.theme:button(self.osdGridButton.widget,grid,self.osdGridButton.hovered==true)
            paint(self.osdGridButton.background,'SetBrushColor',grid and self.theme.colors.rowActive or self.theme.colors.tab)
            for _,widget in ipairs(self.osdGridWidgets or {})do paint(widget,'SetVisibility',preview and grid and 3 or 1)end
            local osd=snapshot.osd or {};local selected=osd.selectedItemID or 0;local item=osd.items and osd.items[selected+1]
            self.osdProfileSelected=osd.selectedProfile or 0
            local title=workbench.propertyTitle
            at(self.osdPropertyTitle.widget,title.x,title.y,title.w,title.h)
            fitCaption(self.osdPropertyTitle,item and tr(item.label)or tr('СВОЙСТВА'),
                workbench.propertyTitle.w*(bodyWidth or 1600),14)
            if item then
                local changed=self.osdCoordinateID~=selected;self.osdCoordinateID=selected
                if changed then self.osdCoordinateDraft={}end
                self.osdCoordinateTexts=self.osdCoordinateTexts or {};self.osdCoordinateDraft=self.osdCoordinateDraft or {}
                for _,entry in ipairs({{self.osdX,item.x,1920,'x'},{self.osdY,item.y,1080,'y'}})do
                    if changed or not self.osdCoordinateDraft[entry[4]]and call(entry[1],'HasKeyboardFocus')~=true then
                        local value=tostring(math.floor(entry[2]*entry[3]+.5))
                        if self.osdCoordinateTexts[entry[4]]~=value or changed then call(entry[1],'SetText',FText(value))end
                        self.osdCoordinateTexts[entry[4]]=value
                    end
                end
            end
            for _,caption in ipairs(self.osdCoordinateCaptions or {})do paint(caption,'SetVisibility',preview and 3 or 1)end
            for _,b in ipairs(self.osdFonts or{})do
                paint(b.widget,'SetVisibility',preview and self.osdFontExpanded and 0 or 1)
                paint(b.background,'SetVisibility',preview and self.osdFontExpanded and 3 or 1)
                if b.image then paint(b.image,'SetVisibility',preview and self.osdFontExpanded and b.fontTexture and 3 or 1)end
                if b.image and preview and self.osdFontExpanded then
                    local height=.446*math.max(100,workbench.properties.w*(bodyWidth or 1600)-16)*(64/400)/320
                    at(b.image,((b.fontID%2)*.5+.015)+.012,.27+math.floor(b.fontID/2)*.17+(.155-height)/2,.446,height,6)
                end
                if b.fontTexture then paint(b.text.widget,'SetVisibility',1)
                elseif preview and self.osdFontExpanded then fitCaption(b.text,osdLayout.fonts[b.fontID+1],math.max(40,(workbench.properties.w*(bodyWidth or 1600)-16)*.47),13)end
                paint(b.background,'SetBrushColor',osd.fontChoice==b.fontID and self.theme.colors.rowActive or self.theme.colors.tab)
                paint(b.text.widget,'SetColorAndOpacity',{SpecifiedColor=osd.fontChoice==b.fontID and self.theme.colors.amber or self.theme.colors.text,ColorUseRule=0})
            end
            for i,b in ipairs(self.osdProfileButtons or {})do
                paint(b.background,'SetVisibility',preview and 4 or 1)
                local profile=osd.profiles and osd.profiles[i]
                local caption=i==4 and(not profile or profile.state=='preset')and '+  '..tr('Мой профиль')or tr(osdLayout.profileNames[i])
                fitCaption(b.text,caption,workbench.profiles.w*(bodyWidth or 1600)/4-22,12)
                local active=i==self.osdProfileSelected
                self.theme:button(b.widget,active,b.hovered==true)
                paint(b.background,'SetBrushColor',active and self.theme.colors.rowActive or self.theme.colors.tab)
            end
        end
        if self.osdItemScroll then
            paint(self.osdItemTitle.widget,'SetVisibility',preview and 3 or 1)
            paint(self.osdItemScroll,'SetVisibility',preview and 0 or 1)
            if preview then
                text(self.osdItemTitle,tr('ЭЛЕМЕНТЫ OSD'))
                local selected=snapshot.osd and snapshot.osd.selectedItemID or 0
                local selectionChanged=self.osdSelected~=selected
                self.osdSelected=selected
                for i,b in ipairs(self.osdItemButtons)do
                    local item=p.osdItems[i]
                    local shown=osdLayout.matchesSearch(item.label,self.osdSearchText)and not self.osdFolded[b.groupKey]
                    paint(b.root,'SetVisibility',shown and 0 or 1);b.widget:SetVisibility(shown and 0 or 1);b.toggle.widget:SetVisibility(shown and 0 or 1)
                    local width=math.max(40,(workbench.library.w*(bodyWidth or 1600)-12)*.86-16)
                    local height=fitCaption(b.text,item.label,width,14)
                    paint(b.root,'SetHeightOverride',math.max(32,math.ceil(height+6)))
                    local entry=snapshot.osd and snapshot.osd.items[i];text(b.toggle.text,entry and entry.visible and '●'or '○')
                    self.theme:button(b.widget,item.selected,b.hovered==true)
                    paint(b.text.widget,'SetColorAndOpacity',{SpecifiedColor=item.selected and self.theme.colors.amber or self.theme.colors.text,ColorUseRule=0})
                    paint(b.background,'SetBrushColor',item.selected and self.theme.colors.rowActive or b.hovered and self.theme.colors.hover or self.theme.colors.transparent)
                    if item.selected and selectionChanged then call(self.osdItemScroll,'ScrollWidgetIntoView',b.root,false,0,0)end
                end
                for _,b in ipairs(self.osdGroupButtons or {})do
                    local matches=false
                    for _,id in ipairs(b.ids)do if osdLayout.matchesSearch(p.osdItems[id+1].label,self.osdSearchText)then matches=true;break end end
                    paint(b.root,'SetVisibility',matches and 0 or 1);b.widget:SetVisibility(matches and 0 or 1)
                    text(b.text,(self.osdFolded[b.groupKey]and '▸  'or '▾  ')..tr(b.groupLabel))
                end
            end
        end
        -- Native ScrollBox owns clipping, wheel input and its scrollbar. A
        -- refresh must retain the user's offset; only changing section resets it.
        if self.scrolledSection~=p.id then
            self.scroll:SetScrollOffset(0);self.scrolledSection=p.id;self.rowWindowStart=nil;self.rowHeightState=nil
        end
        local rowHeight=preview and 72 or 54
        local activeRows=rowsFor(p)
        local offset=call(self.scroll,'GetScrollOffset')or 0
        local heights,anchor,within
        if not preview then
            local previous=self.rowHeightState
            anchor,within=rowAnchor(previous,offset)
            local layout=math.floor(rowWidth*(bodyWidth or 1600))..':14'
            local old=previous and previous.layout==layout and previous.cells or {}
            local cells={}
            for index,item in ipairs(p.rows)do
                local key=(item.key or item.label)..':'..item.label..':'..item.kind
                local cell=old[index]
                cells[index]=cell and cell.key==key and cell or {key=key,height=54}
            end
            heights={section=p.id,layout=layout,cells=cells,count=#p.rows,prefix=rowPrefix(cells,#p.rows)}
            self.rowHeightState=heights
            if previous then
                local nextOffset=anchoredRowOffset(heights,anchor,within)
                if math.abs(nextOffset-offset)>.1 then self.scroll:SetScrollOffset(nextOffset);offset=nextOffset end
            end
            anchor,within=rowAnchor(heights,offset)
        end
        local first=not preview and math.max(0,math.min(math.max(0,#p.rows-#activeRows),anchor-2))or 0
        if self.rowWindowStart~=nil and first~=self.rowWindowStart then
            local captured=false
            for _,r in ipairs(activeRows)do if call(r.slider,'HasMouseCapture')==true then captured=true;break end end
            if captured then first=self.rowWindowStart
            else self:commitSliders()end -- consume the OLD logical row before reusing its widget.
        end
        self.rowWindowStart=first
        if preview and self.row==3 then self.row=4 end
        for i,r in ipairs(activeRows)do
            r.index=i+first
            local item=p.rows[r.index]
            local shown=item and(not preview or i~=3)
            paint(r.root,'SetVisibility',shown and 0 or 1)
            -- A combat-mode change may reuse this slot for a different slider.
            -- Never reinterpret an old pending charge edit as impact speed.
            local identity=rowIdentity(p,item,r.index,snapshot)
            local changed=r.rowIdentity~=identity
            if changed then r.pending=nil;r.submitted=nil;r.sliderNumber=nil;r.dragging=false;r.rowIdentity=identity end
            local slider=item and item.kind=='slider'
            local binding=item and item.kind=='binding'
            local numeric=item and item.kind=='number'
            local readonly=item and item.kind=='status'
            local swatches=preview and i==6
            local action=item and (item.kind=='action'or item.kind=='toggle'or binding)
            paint(r.slider,'SetVisibility',shown and slider and 0 or 1)
            local sizeControl=preview and i==5
            local fontControl=preview and i==2
            paint(r.minus.widget,'SetVisibility',shown and item and (sizeControl or not slider and not action and not numeric and not readonly and not swatches and not fontControl)and 0 or 1)
            paint(r.plus.widget,'SetVisibility',shown and item and (sizeControl or not slider and not action and not numeric and not readonly and not swatches and not fontControl)and 0 or 1)
            paint(r.activate.widget,'SetVisibility',shown and(action or numeric or fontControl)and 0 or 1)
            paint(r.mode.widget,'SetVisibility',shown and binding and 0 or 1)
            paint(r.clear.widget,'SetVisibility',shown and binding and 0 or 1)
            paint(r.number,'SetVisibility',shown and numeric and 0 or 1)
            paint(r.value.widget,'SetVisibility',item and not action and not numeric and not swatches and not fontControl and 3 or 1)
            if i==6 then for _,b in ipairs(self.osdColorButtons or {})do
                paint(b.widget,'SetVisibility',shown and swatches and 0 or 1)
                paint(b.background,'SetVisibility',shown and swatches and 3 or 1)
                local state=snapshot.osd;local selected=state and state.items and state.items[(state.selectedItemID or 0)+1]
                paint(b.outline,'SetVisibility',shown and swatches and selected and selected.color==b.colorID and 3 or 1)
            end end
            if item then
                text(r.value,item.value)
                text(r.activate.text,numeric and tr('Применить')or fontControl and(item.value..(self.osdFontExpanded and '  ▴'or '  ▾'))or item.value)
                paint(r.activate.widget,'SetIsEnabled',item.disabled~=true)
                local fontSize=14
                if r.fontSize~=fontSize then
                    for _,entry in ipairs({r.caption,r.minus.text,r.plus.text,r.clear.text})do self.theme:label(entry.widget,fontSize,self.theme.colors.text,'control')end
                    for _,entry in ipairs({r.value,r.activate.text,r.mode.text})do self.theme:label(entry.widget,fontSize,self.theme.colors.amber,'control')end
                    r.fontSize=fontSize
                end
                local pixels=math.max(100,rowWidth*(bodyWidth or 1600)-16)
                -- The selection rule and the caption occupy separate space.
                -- Keep a real twelve-pixel inset even on the narrow inspector.
                local inset=math.min(.09,12/pixels)
                local natural=naturalCaptionWidth(r.caption,preview and item.compactLabel or item.label,fontSize)
                local labelWidth=preview and 1 or math.max(.16,math.min(.45,(natural+24)/pixels))
                local controls=labelWidth+.015
                if preview then
                    at(r.caption.widget,inset,fontControl and self.osdFontExpanded and 0 or .02,1-inset,
                        fontControl and self.osdFontExpanded and .08 or .34)
                    at(r.activate.widget,.015,fontControl and self.osdFontExpanded and .10 or .40,.97,
                        fontControl and self.osdFontExpanded and .125 or .57)
                    if sizeControl then
                        at(r.minus.widget,.015,.42,.10,.55);at(r.slider,.125,.42,.60,.55)
                        at(r.plus.widget,.735,.42,.10,.55)
                    else
                        at(r.minus.widget,.015,.40,.10,.57);at(r.value.widget,.13,.40,.72,.57)
                        at(r.plus.widget,.87,.40,.10,.57)
                    end
                elseif binding then
                    text(r.mode.text,item.modeValue)
                    text(r.clear.text,item.clearValue)
                    at(r.caption.widget,inset,.1,.32-inset,.8);at(r.activate.widget,.33,0,.29,1)
                    at(r.clear.widget,.63,0,.10,1);at(r.mode.widget,.74,0,.255,1)
                elseif numeric then
                    at(r.caption.widget,inset,.1,.45-inset,.8);at(r.number,.46,0,.33,1);at(r.activate.widget,.81,0,.185,1)
                    if r.numberKey~=p.id..':'..r.index or call(r.number,'HasKeyboardFocus')~=true then
                        call(r.number,'SetText',FText(item.value));r.numberKey=p.id..':'..r.index
                    end
                    call(r.number,'SetHintText',FText(item.placeholder or ''))
                else
                    at(r.caption.widget,inset,.1,labelWidth-inset,.8)
                    at(r.activate.widget,controls,0,1-controls,1)
                    local arrow=math.max(.025,math.min(.08,30/pixels))
                    local gap=math.max(.003,6/pixels)
                    local valueWidth=math.max(.04,math.min(1-controls-2*arrow-2*gap,
                        ((utf8.len(item.value)or #item.value)*fontSize*.60+12)/pixels))
                    r.choiceValueX,r.choiceValueWidth=controls+arrow+gap,valueWidth
                    at(r.minus.widget,controls,0,arrow,1)
                    at(r.plus.widget,r.choiceValueX+valueWidth+gap,0,arrow,1)
                    at(r.slider,controls,.12,math.max(.10,.83-controls),.76)
                end
                local captionWidth=math.max(40,(labelWidth-inset)*pixels)
                if binding then captionWidth=math.max(40,(.32-inset)*pixels)end
                local desiredHeight=fitCaption(r.caption,preview and item.compactLabel or item.label,captionWidth,fontSize)
                local height=math.max(rowHeight,math.ceil(((desiredHeight or fontSize*1.8)+2)/(preview and .34 or .8)+8))
                if fontControl then
                    height=self.osdFontExpanded and 320 or height
                end
                paint(r.root,'SetHeightOverride',height)
                if heights then heights.cells[r.index].height=height end -- existing caption measurement; no new query.
                if slider then
                    -- Aircraft edits are acknowledged asynchronously. Retain the
                    -- submitted thumb until the profile catches up, rather than
                    -- painting the old preference between request and reload.
                    local submitted=r.submitted
                    if submitted then
                        local backend=snapshot.settings or {}
                        local failed=not backend.pending and backend.ack~=submitted.ack and backend.ackOk==false
                        local arrived=math.abs(item.number-submitted.number)<.0000005
                        if failed or arrived or backend.available==false
                            or (self.currentNow or 0)-submitted.at>3 then r.submitted=nil end
                    end
                    -- Reuse each owned native Slider. A pending mouse edit must
                    -- not be overwritten by the periodic preference refresh.
                    if changed or not r.pending and not r.submitted and call(r.slider,'HasMouseCapture')~=true then
                        paint(r.slider,'SetMinValue',item.min);paint(r.slider,'SetMaxValue',item.max)
                        paint(r.slider,'SetStepSize',item.step)
                        local actual=r.slider:GetValue()
                        if actual~=item.number then r.slider:SetValue(item.number);actual=r.slider:GetValue()end
                        r.sliderNumber=actual
                    elseif r.pending then text(r.value,r.pending.item.format(r.pending.number))
                    elseif r.submitted then
                        if call(r.slider,'HasMouseCapture')~=true then
                            r.slider:SetValue(r.submitted.number);r.sliderNumber=r.slider:GetValue()
                        end
                        text(r.value,item.format(r.submitted.number))
                    end
                    at(r.value.widget,.85,preview and .40 or .1,.145,preview and .57 or .8)
                else
                    r.pending=nil;r.submitted=nil;r.sliderNumber=nil
                    if not preview and not binding and not numeric then
                        at(r.value.widget,readonly and controls or r.choiceValueX,.1,
                            readonly and math.max(.1,1-controls)or r.choiceValueWidth,.8)
                    end
                end
                paint(r.background,'SetBrushColor',r.index==self.row and self.theme.colors.rowActive or self.theme.colors.transparent)
                paint(r.rule,'SetBrushColor',r.index==self.row and self.theme.colors.ruleActive or self.theme.colors.rule)
                paint(r.edge,'SetVisibility',r.index==self.row and 3 or 2)
            end
        end
        if heights then
            heights.prefix=rowPrefix(heights.cells,heights.count)
            local nextOffset=anchoredRowOffset(heights,anchor,within)
            if math.abs(nextOffset-offset)>.1 then self.scroll:SetScrollOffset(nextOffset);offset=nextOffset end
        end
        self.rowScrollOffset=offset
        if self.rowTopSpacer then
            local bottom=heights and heights.prefix[heights.count]-heights.prefix[math.min(heights.count,first+#activeRows)]or 0
            paint(self.rowTopSpacer,'SetHeightOverride',heights and heights.prefix[first]or 0)
            paint(self.rowBottomSpacer,'SetHeightOverride',bottom)
            paint(self.rowTopSpacer,'SetVisibility',not preview and first>0 and 3 or 1)
            paint(self.rowBottomSpacer,'SetVisibility',not preview and bottom>0 and 3 or 1)
        end
        if self.preview then paint(self.preview,'SetVisibility',preview and 4 or 1)end
        if self.preview and preview then
            text(self.previewTitle,tr('ПРЕДПРОСМОТР')..'   1920 × 1080')
            text(self.previewHint,tr('Перетащите элемент или потяните его угол.'))
            local outerWidth,outerHeight=geometrySize(self.preview)
            if outerWidth then
                -- The frame has four local pixels of padding on every edge.
                -- Fit the actual child canvas, keeping title/hint outside its
                -- 16:9 clipped coordinate space even on a narrow PDA.
                local width,height=math.max(1,outerWidth-8),math.max(1,outerHeight-8)
                local h=math.min(.83,.94*width/(16/9)/height)
                local w=math.min(.94,h*height*(16/9)/width)
                at(self.previewBody,(1-w)/2,.07+(.83-h)/2,w,h)
            end
            local previewWidth,previewHeight=geometrySize(self.previewBody)
            previewWidth,previewHeight=previewWidth or 560,previewHeight or 315
            local osd=snapshot.osd or {}
            -- The preview's minimum glyph size is in local pixels. Drawing at
            -- one size and testing at the default1600x900 made visible small
            -- labels extend below their clickable bounds on the real PDA.
            local primitives,bounds=osdLayout.preview(osd,previewWidth,previewHeight)
            self.previewLayout={width=previewWidth,height=previewHeight,bounds=bounds}
            local texts,lines=0,0
            for _,primitive in ipairs(primitives)do
                if primitive.visible~=false and (primitive.kind=='text'or primitive.text)then
                    texts=texts+1;local target=self.previewTexts[texts]
                    if target then
                        local textChanged=target.lastText~=(primitive.text or '')
                        paint(target.widget,'SetVisibility',3);text(target,primitive.text or '')
                        local c=primitive.colorRGB or {1,1,1}
                        local fontSize=math.max(8,math.min(90,math.floor((primitive.height or .02)*previewHeight+.5)))
                        local fontChanged=target.previewFontSize~=fontSize
                        if fontChanged then
                            self.theme:label(target.widget,fontSize,nil,'body');target.previewFontSize=fontSize
                            self.paintCache[target.widget]=nil
                        end
                        -- Slate font Size is points. Measure this OWN text's
                        -- desired local-pixel rectangle instead of assuming
                        -- the font value is also its rendered line height.
                        if textChanged or fontChanged or not target.desiredWidth or target.previewWidth~=previewWidth or target.previewHeight~=previewHeight then
                            call(target.widget,'ForceLayoutPrepass')
                            local desired=call(target.widget,'GetDesiredSize')
                            local w,h=read(desired,'X'),read(desired,'Y')
                            local function extent(v)return type(v)=='number'and v==v and v>0 and v<1000000 end
                            target.desiredWidth,target.desiredHeight=nil,nil
                            if extent(w)and extent(h)then target.desiredWidth,target.desiredHeight=w,h end
                            target.previewWidth,target.previewHeight=previewWidth,previewHeight
                        end
                        local w=math.min(previewWidth,target.desiredWidth or (primitive.width or .35)*previewWidth)
                        local h=math.min(previewHeight,target.desiredHeight or (primitive.height or .09)*previewHeight)
                        local item=osd.items and osd.items[(primitive.id or 0)+1]
                        local x=item and math.max(0,math.min(previewWidth-w,item.x*previewWidth-w/2))/previewWidth or primitive.x or 0
                        local y=item and math.max(0,math.min(previewHeight-h,item.y*previewHeight-h/2))/previewHeight or primitive.y or 0
                        w,h=w/previewWidth,h/previewHeight
                        local box=bounds[(primitive.id or 0)+1]
                        if box then box.x,box.y,box.width,box.height=x,y,w,h end
                        paint(target.widget,'SetColorAndOpacity',{SpecifiedColor=color(c[1]or c.R or 1,c[2]or c.G or 1,c[3]or c.B or 1),ColorUseRule=0})
                        at(target.widget,x,y,w,h,(primitive.id or 0)*2)
                    end
                elseif primitive.visible~=false then
                    lines=lines+1;local target=self.previewLines[lines]
                    if target then
                        paint(target,'SetVisibility',3)
                        local c=primitive.colorRGB or {1,1,1};paint(target,'SetBrushColor',color(c[1]or c.R or 1,c[2]or c.G or 1,c[3]or c.B or 1))
                        local x,y=primitive.x or 0,primitive.y or 0
                        local x2,y2=primitive.x2 or x,primitive.y2 or y
                        local dx,dy=(x2-x)*previewWidth,(y2-y)*previewHeight
                        local length=math.sqrt(dx*dx+dy*dy)
                        at(target,x,y,math.max(.002,length/previewWidth),math.max(.002,(primitive.thickness or 2)/previewHeight),(primitive.id or 0)*2)
                        paint(target,'SetRenderTransformPivot',{X=0,Y=0})
                        paint(target,'SetRenderTransformAngle',math.atan(dy,dx)*180/math.pi)
                    end
                end
            end
            for i=texts+1,#self.previewTexts do paint(self.previewTexts[i].widget,'SetVisibility',1)end
            for i=lines+1,#self.previewLines do paint(self.previewLines[i],'SetVisibility',1)end
            local box=bounds[(osd.selectedItemID or 0)+1]
            for _,edge in ipairs(self.previewOutline)do paint(edge,'SetVisibility',box and box.visible and 3 or 1)end
            if box and box.visible then
                local x,y,w,h=box.x,box.y,math.max(.006,box.width),math.max(.008,box.height)
                at(self.previewOutline[1],x,y,w,.003,90);at(self.previewOutline[2],x,y+h,w,.003,90)
                at(self.previewOutline[3],x,y,.002,h,90);at(self.previewOutline[4],x+w,y,.002,h,90)
            end
            paint(self.previewResizeHandle,'SetVisibility',box and box.visible and 3 or 1)
            if box and box.visible then at(self.previewResizeHandle,box.x+box.width-.008,box.y+box.height-.008,.016,.016,91)end
            if self.osdGuideLines then
                local selected=osd.items and osd.items[(osd.selectedItemID or 0)+1]
                for _,line in ipairs(self.osdGuideLines)do paint(line,'SetVisibility',self.osdGridVisible~=false and box and box.visible and 3 or 1)end
                if selected then at(self.osdGuideLines[1],selected.x,0,.0015,1,80);at(self.osdGuideLines[2],0,selected.y,1,.002,80)end
            end
        end
        if self.osdSearch then
            local help,feedback=workbench.help,workbench.feedback
            at(self.rowHelp.widget,preview and help.x or .272,preview and help.y or .826,preview and help.w or .70,preview and help.h or .050)
            at(self.feedback.widget,preview and feedback.x or .272,preview and feedback.y or .882,preview and feedback.w or .70,preview and feedback.h or .028)
            paint(self.telemetry.widget,'SetVisibility',1)
        end
        local selected=p.rows[self.row]
        text(self.rowHelp,selected and((selected.help or'')..(selected.rateFile and'  '..(opts.root or'')..selected.rateFile or''))or'')
        -- Flight telemetry belongs to the OSD. The settings PDA has no second
        -- STANDBY/speed/RSSI/HP strip competing with its editable content.
        text(self.telemetry,'');paint(self.telemetry.widget,'SetVisibility',1)
        local resources=snapshot.resources
        if resources then
            local pressure=snapshot.resourceLevel~=nil and snapshot.resourceLevel>=2
                or snapshot.resourceLevel==nil and resources.commit<256
            local reduced=snapshot.resourceLevel~=nil and snapshot.resourceLevel>0
                or snapshot.resourceLevel==nil and (pressure or resources.commit<2048 or resources.known and resources.used>=resources.maximum*.9)
            text(self.resources,string.format('%s  |  RAM %.1f GB  |  OBJECTS %s',
                tr(pressure and 'Память: критически мало' or reduced and 'Память: ограниченный запас' or 'Память: нормально'),
                resources.ram/1024,resources.known and string.format('%d / %d',resources.used,resources.maximum)or '--'))
        else text(self.resources,'')end
        -- Keep developer resource counters available to diagnostics/tests;
        -- ordinary PDA content does not expose engine object counts or RAM.
        paint(self.resources.widget,'SetVisibility',2)
        local backend=snapshot.settings
        local feedback=self.status
        local helperSection=p.id==1 or p.id==9 or p.id==10 or p.id>=11 and p.id<=14
        if helperSection and backend and type(backend.status)=='string'and backend.status~=''and not self.statusError then
            local capture=backend.capture or {};local calibration=backend.calibration or {}
            if feedback==''or self.statusSource=='settings'or backend.pending or (capture.row or -1)>=0 or (calibration.stage or 0)>0 then feedback=tr(backend.status)end
        end
        text(self.feedback,feedback)
    end
    local function dispatch(command,argument)
        local ok,result,detail
        if command==nil then return end
        settingsContext(self.active)
        if command=='settings'then
            if opts.settings and opts.settings.request then ok,result,detail=pcall(opts.settings.request,argument.action,argument.args)else ok,result,detail=true,false,'Программа ввода не готова'end
            if ok and result and argument.action=='capture'then
                self.capturePending=true;self.captureWasActive=true;self.navigationPending=nil
            end
        elseif command=='osd'then
            if opts.osd and opts.osd.execute then ok,result,detail=pcall(opts.osd.execute,argument.action,argument.args)else ok,result,detail=true,false,'read_failed'end
        elseif command=='flight'or command=='reset'then
            if opts.action then ok,result,detail=pcall(opts.action,command)else ok,result,detail=true,false,'Close PDA and use the flight hotkey'end
        else ok,result,detail=pcall(opts.execute,command)end
        local tr=opts.translate or language.translate
        self.statusSource=command;self.statusError=not(ok and result)
        if command=='osd'then
            if ok and result then
                detail=({profile_saved='Профиль сохранён',exported='Экспорт: osd-layout-export.txt',
                    imported='Раскладка импортирована'})[detail]or (detail=='selected'or detail=='preview')and 'Обновлено'or 'Настройки сохранены'
            else
                log('OSD command failed: '..tostring(detail or result))
                detail=({invalid_file='Файл OSD повреждён. Сбросьте расположение OSD.',
                    conflict='OSD изменён в другом меню. Повторите настройку.',read_failed='Не удалось прочитать настройки OSD.',
                    invalid_profile='Файл профиля повреждён. Исходный файл сохранён.',
                    profile_recovery_needed='Незавершённое сохранение профиля: исходный файл сохранён.',
                    profile_missing='Сначала сохраните свой профиль.',
                    invalid_import='Проверьте файл osd-layout-import.txt: требуется корректная раскладка OSD.'})[detail]or 'Не удалось сохранить настройки OSD.'
            end
        end
        if not ok then detail='Не удалось применить'end
        self.status=ok and result and tr(detail or 'Настройки сохранены')or tr(tostring(detail or result or 'Не удалось применить'))
        if not ok then log('Command failed: '..tostring(result))end
        if command=='settings'and argument.action=='aircraftfield'and not(ok and result)then
            log('Aircraft field request refused: index='..tostring(argument.args[1])..'; sign='..tostring(argument.args[2])
                ..'; micro='..tostring(argument.args[3])..'; reason='..tostring(detail or result))
        end
        return ok and result==true
    end
    local function submitSlider(r,item,number)
        -- Native mouse motion is continuous even when SetStepSize is set.
        -- Preview and commit must use the same representable value; direct
        -- scalar callers may still retain the profile's transport precision.
        number=item.snap and item.snap(number)or number
        r.submitted=nil
        if dispatch(item.set(number))and item.aircraftField then
            local backend=(opts.snapshot()or {}).settings or {}
            r.submitted={number=number,at=self.currentNow or 0,ack=backend.ack}
        end
    end
    function self:commitSliders()
        local changed=false
        local p=selectedSection()
        local snapshot,current
        local function latestRows()
            snapshot=opts.snapshot()or {}
            current=selectedSection(model.pages(snapshot,opts.translate or language.translate))
        end
        latestRows()
        for i,r in ipairs(rowsFor(p))do
            -- Closing/native Q/E or a section click can precede the next
            -- periodic refresh. Validate the fresh target BEFORE polling the
            -- old thumb, not only while repainting reused widget slots.
            local index=r.index or i
            local item=current and current.rows[index]
            local matches=not r.cancelledCapture and r.rowIdentity~=nil and r.rowIdentity==rowIdentity(current,item,index,snapshot)
                and item.kind=='slider'and type(item.set)=='function'and visible(r.root)
            if not matches then r.pending=nil;r.sliderNumber=nil;r.dragging=false end
            -- Native tab selection/closing precedes ordinary slider polling.
            -- Read the final thumb position too, including clicks completed
            -- wholly between updates and the last movement before Q/E.
            if matches and self.active and valid(r.slider)then
                local number=r.slider:GetValue()
                if type(number)=='number'and number==number and math.abs(number-(r.sliderNumber or number))>1e-5 then
                    r.sliderNumber=number;r.pending={item=item,number=number}
                end
            end
            local pending=r.pending
            if pending and matches then
                r.pending=nil
                -- Two quick edits can concern related controls. Build a fresh
                -- command after each commit so its untouched sibling retains
                -- the value just saved, rather than a previous closure's copy.
                submitSlider(r,item,pending.number)
                changed=true
                latestRows()
            end
        end
        return changed,current
    end
    local function executeRow(index,direction)
        local context,view,controller=self.ownerContext,self.view,self.pc
        local changed,p=self:commitSliders()
        if changed then refresh()end
        if not self.active or self.ownerContext~=context or self.view~=view or self.pc~=controller then return end
        -- commitSliders already built current rows, even without an edit.
        -- Use that fresh authority instead of a closure from the last paint.
        local row=p and p.rows[index]
        if not row then return end
        if row.disabled then return end
        self.row=index
        if row.kind=='number'then
            local widget
            for _,candidate in ipairs(rowsFor(p))do if candidate.index==index then widget=candidate.number end end
            local value=call(widget,'GetText');value=type(value)=='string'and value or call(value,'ToString')
            local command,argument=row.set(value)
            if command then dispatch(command,argument)else
                self.status=(opts.translate or language.translate)('Введите целое число от 1 до 2147483647.');self.statusError=true;self.statusSource='settings'
            end
        else dispatch(row.command(direction or 1))end
        refresh()
    end
    local function executeClear(index)
        local p=selectedSection();local row=p and p.rows[index]
        if row and row.kind=='binding'then self.row=index;dispatch(row.clearCommand());refresh()end
    end
    local function selectVertical(direction,step)
        local p=selectedSection()
        if p.id==3 then
            local visibleRows={};local current=1
            for i,r in ipairs(rowsFor())do if visible(r.root)then
                visibleRows[#visibleRows+1]=i;if self.row==i then current=#visibleRows end
            end end
            self.row=visibleRows[math.max(1,math.min(#visibleRows,current+direction*(step or 1)))]or self.row
        else self.row=math.max(1,math.min(#p.rows,self.row+direction*(step or 1)))end
        local row
        for _,candidate in ipairs(rowsFor())do if candidate.index==self.row then row=candidate;break end end
        if not row and p.id~=3 then
            local state=self.rowHeightState
            self.scroll:SetScrollOffset(state and state.prefix[math.max(0,self.row-2)]or math.max(0,(self.row-2)*54));refresh()
            for _,candidate in ipairs(rowsFor())do if candidate.index==self.row then row=candidate;break end end
        end
        if row then call(self.scroll,'ScrollWidgetIntoView',row.root,false,0,0)end
        self.nextRefresh=0
    end
    local function executeMode(index)
        if self:commitSliders()then refresh()end
        local p=selectedSection();local row=p and p.rows[index]
        if row and row.kind=='binding'then self.row=index;dispatch(row.modeCommand());refresh()end
    end
    local function selectGroup(index)
        cancelPreviewDrag();self:commitSliders();self.sectionSelections[self.page]=self.section
        self.page=index;self.section=self.sectionSelections[index]or 1;self.row=1;refresh()
    end
    local function selectOSDItem(id)
        self:commitSliders();cancelPreviewDrag()
        dispatch('osd',{action='selectItem',args={id=id}});refresh()
    end
    local function coordinate(field,step)
        local state=(opts.snapshot()or {}).osd
        local id=state and state.selectedItemID or 0
        if not state or id~=self.osdCoordinateID then refresh();return false end
        local item=state.items and state.items[id+1];if not item then return false end
        local widget=field=='x'and self.osdX or self.osdY;local extent=field=='x'and 1920 or 1080
        local value
        if step then value=math.max(0,math.min(extent,math.floor(item[field]*extent+.5)+step))
        else
            local raw=self.osdCoordinateDraft[field]or call(widget,'GetText');raw=type(raw)=='string'and raw or call(raw,'ToString')
            if raw==self.osdCoordinateTexts[field]then return true end
            value=type(raw)=='string'and #raw<=12 and raw:match('^%s*(%d+)%s*$')or nil;value=tonumber(value)
        end
        if not value or value<0 or value>extent then
            self.status=(opts.translate or language.translate)('Координата вне рабочего поля')..' (0–'..extent..')'
            self.statusError=true;refresh();return false
        end
        dispatch('osd',{action='item',args={id=id,field=field,value=value/extent}})
        if not self.statusError then self.osdCoordinateDraft[field]=nil end
        refresh()
        return not self.statusError
    end
    local function profileAction(action,id)
        self:commitSliders();cancelPreviewDrag()
        if action=='profileSave'or action=='exportLayout'then
            if not coordinate('x')or not coordinate('y')then return end
        end
        dispatch('osd',{action=action,args=id and {id=id}or {}});refresh()
    end
    local controlClasses={'CanvasPanel','Border','TextBlock','Button','Slider','EditableTextBox','ScrollBox','VerticalBox','SizeBox','Image'}
    local function resolveClasses(view,names)
        self.classes=self.classes or{};self.classPending=true;self.buildStage='resolve UMG classes'
        local wanted={};for _,name in ipairs(names)do wanted[name]=true end
        local function accept(name,cls,source)
            -- GetClass constructs a UClass wrapper in the installed UE4SS
            -- binding. Only accept the exact engine class, never an arbitrary
            -- cooked subclass with initialization/event requirements.
            local full=valid(cls)and call(cls,'GetFullName')
            -- This game's binding may label a UClass as Object and separate
            -- its native package with ':'; the type check is authoritative.
            local path=type(full)=='string'and (full:match('^%S+%s+(/Script/.*)$')or full)
            if call(cls,'IsAnyClass')~=true or (path~='/Script/UMG.'..name and path~='/Script/UMG:'..name)then return false end
            self.classes[name]=cls
            self.classCache[name]=cls
            diagnose('class-'..name,'UMG class '..full..' acquired via '..source)
            return true
        end
        for _,name in ipairs(names)do if not self.classes[name]then
            accept(name,self.classCache[name],'cached exact native class')
        end end
        for _,name in ipairs(names)do if not self.classes[name]then
            for _,separator in ipairs({'.',':'})do
                if accept(name,find('/Script/UMG'..separator..name),'StaticFindObject')then break end
            end
        end end
        local function inspect(widget,source)
            if not valid(widget)then return end
            local cls=call(widget,'GetClass')
            local seen={}
            for _=1,16 do
                local id=valid(cls)and call(cls,'GetAddress')
                if not id or seen[id]then break end
                seen[id]=true
                local full=call(cls,'GetFullName')
                local path=type(full)=='string'and (full:match('^%S+%s+(/Script/.*)$')or full)
                local name=type(path)=='string'and path:match('^/Script/UMG[.:]([^.:]+)$')
                if name and wanted[name]then
                    if self.classes[name]or accept(name,cls,source..' chain')then return end
                end
                -- CommonTextBlock inherits TextBlock. Only its exact engine
                -- base is a constructible primitive; never use the subclass.
                cls=call(cls,'GetSuperStruct')
            end
        end
        local function complete()
            for _,name in ipairs(names)do if not self.classes[name]then return false end end
            return true
        end
        if not complete()then
            -- Same bounded class path used by the live scanner. Avoid whole
            -- object arrays/tree traversal when one loaded instance suffices.
            if type(FindFirstOf)=='function'then
                for _,name in ipairs(names)do if not self.classes[name]then
                    local ok,widget=pcall(FindFirstOf,name)
                    if ok then inspect(widget,'existing '..name..' GetClass')end
                end end
            end
        end
        if not complete()then
            -- A loaded PDA can exist while StaticFindObject cannot resolve a
            -- native class path. Its real widgets provide reflected UClasses.
            local queue,seen={},{}
            local function enqueue(widget)
                if #queue>=256 or not valid(widget)then return end
                local id=call(widget,'GetAddress')
                if id and not seen[id]then seen[id]=true;queue[#queue+1]=widget end
            end
            enqueue(view);enqueue(read(view,'Container'));enqueue(read(view,'Switcher'));enqueue(read(view,'NavigationPanel'))
            local i=1
            while i<=#queue and not complete()do
                local widget=queue[i];i=i+1;inspect(widget,'PDA widget GetClass')
                enqueue(read(read(widget,'WidgetTree'),'RootWidget'))
                each(call(widget,'GetAllChildren'),enqueue)
            end
            -- Not all primitive classes occur in every PDA page. Resolve
            -- remaining classes from existing instances only during a bounded
            -- build attempt, never during the ordinary per-frame UI update.
            for _,name in ipairs(names)do
                if not self.classes[name]then
                    for j,widget in ipairs(list(name))do
                        if j>32 then break end
                        inspect(widget,'existing '..name..' GetClass')
                        if self.classes[name]then break end
                    end
                end
            end
        end
        for _,name in ipairs(names)do assert(self.classes[name],'Missing UMG '..name)end
        self.classPending=false -- From here failures retain the allocation circuit breaker.
    end
    build=function(view,headerOnly)
        -- Production first-open uses the same guarded incremental builder as
        -- technician recovery. The synchronous option belongs to offline
        -- adapters; the game never needs hundreds of controls in one tick.
        headerOnly=headerOnly or opts.synchronousControls~=true
        self.constructing=true
        assert(isPDAView(view),'Exact PDA class and bindings unavailable')
        self.classes={}
        resolveClasses(view,headerOnly and {'CanvasPanel','Border'}or controlClasses)
        local container=read(view,'Container');assert(valid(container),'PDA container unavailable')
        self.view,self.buttons,self.rowWidgets,self.sidebar,self.sectionTabs=view,{},{},{},{}
        self.viewBindings={class=call(view,'GetClass'),tree=read(view,'WidgetTree'),container=container,
            switcher=read(view,'Switcher'),navigation=read(view,'NavigationPanel'),
            tabs=read(read(view,'NavigationPanel'),'SlotContainer')}
        local binding=self.viewBindings
        binding.identities={view=identity(view),tree=identity(binding.tree),container=identity(binding.container),
            switcher=identity(binding.switcher),navigation=identity(binding.navigation),tabs=identity(binding.tabs)}
        assert(attachedIdentity(),'PDA host bindings changed before construction')
        self.osdRowWidgets={}
        log('Creating native PDA page and navigation host')
        local navigation=read(view,'NavigationPanel')
        local tabs=read(navigation,'SlotContainer')
        local children=call(tabs,'GetAllChildren')
        local tabIndex=0
        assert(each(children,function()tabIndex=tabIndex+1 end),'PDA navigation count unavailable')
        self.buildStage='native PDA page host'
        local pageHost,pageError=nativePage.new(view,self.pc,tabIndex,nativeTab.library)
        assert(pageHost,pageError or 'Native PDA page unavailable');self.pageHost=pageHost
        self.outer=self.pageHost.tree
        self.previousIndex=call(read(view,'Switcher'),'GetActiveWidgetIndex')
        self.root=make('CanvasPanel')
        local attached,attachError=self.pageHost:attach(self.root);assert(attached,attachError)
        self.root:SetVisibility(4) -- controls remain interactive inside the native page.
        self.buildStage='native PDA navigation tab'
        local tab,tabError=nativeTab.new(view,self.pc,log)
        assert(tab,tabError or 'Native PDA tab unavailable')
        self.tab=tab
        log('Native PDA page and tab attached')
        self.buttons[1]={widget=tab.button,action=function()show(true);refresh()end,pressed=false}
        self.body=make('Border',self.root);at(self.body,0,0,1,1)
        self.ownedBindings={root=identity(self.root),body=identity(self.body),page=identity(self.pageHost.widget),
            tree=identity(self.pageHost.tree),tab=identity(self.tab.widget),button=identity(self.tab.button)}
        self.body:SetVisibility(1);self.active=false;self.controlsReady=false
        self.constructing=nil
        assert(attachedIdentity(),'Owned PDA tree changed during construction')
        local restriction=nativeRestriction(view)
        assert(ownedAvailability(not restriction),'Owned PDA availability initialization failed')
        if restriction then restrictOwned(restriction)end
        if not headerOnly then completeControls()end
        log('ZoneFPV tab attached to NavigationPanel.SlotContainer; native PDAPage attached to PDAView.Switcher at index '..tabIndex..'; reserved page type='..tostring(self.pageHost.pageID))
    end
    completeControls=function(deferred,prepared)
        -- First technician entry needs only its disabled header and a genuine
        -- native PDAPage. Fonts, OSD previews and hundreds of settings widgets
        -- are deferred until the same graph is in ordinary PDA mode.
        if not prepared then
            resolveClasses(self.view,controlClasses)
            self.slateLibrary=defaultLibrary('SlateBlueprintLibrary')
            self.layoutLibrary=defaultLibrary('WidgetLayoutLibrary')
            self.theme=nativeTheme.new(self.view)
        end
        local styled,styleError=self.theme:page(self.body);assert(styled,styleError)
        log('Field instrument backing='..tostring(self.theme.backgroundApplied and self.theme.pageBrushPath or 'charcoal fallback')
            ..'; controlFont='..self.theme.controlFontPath..'; bodyFont='..self.theme.bodyFontPath)
        self.body:SetPadding({Left=0,Top=0,Right=0,Bottom=0})
        if deferred then
            self.loading=label(self.root,'ZoneFPV · 0%',16,self.theme.colors.text,'body')
            at(self.loading.widget,.272,.035,.70,.065)
        end
        -- Lua coroutine states are not registered in this UE4SS build. Every
        -- native operation below runs as a whole phase on the original
        -- EngineTick state; the queue itself contains only Lua closures.
        local steps={}
        local function step(fn,cost)steps[#steps+1]={run=fn,cost=cost or 19}end
        local canvas,previewCanvas,previewBody
        local workbench=osdLayout.workbench()
        local pageCount=#model.pages(opts.snapshot()or {})
        local pageStep=.80/math.max(5,pageCount)
        step(function()
        canvas=make('CanvasPanel',self.body)
        local sidebarBackground=make('Border',canvas);at(sidebarBackground,0,0,.25,.915)
        self.sidebarBackground=sidebarBackground
        sidebarBackground:SetBrushColor(self.theme.backgroundApplied and self.theme.colors.panelOverlay or self.theme.colors.sidebar)
        local divider=make('Border',canvas);at(divider,.25,0,.002,.915)
        self.sidebarDivider=divider
        divider:SetBrushColor(self.theme.colors.rule)
        self.surfaceFrame={decoration(canvas,0,0,1,.0015,self.theme.colors.rule),
            decoration(canvas,0,0,.0015,.915,self.theme.colors.rule),decoration(canvas,.9985,0,.0015,.915,self.theme.colors.rule)}
        self.sidebarTitle=label(canvas,'ZoneFPV',23,self.theme.colors.heading);at(self.sidebarTitle.widget,.02,.024,.22,.06)
        end,7)
        for i=1,pageCount do
            step(function()
            local y=.11+(i-1)*pageStep
            local background=make('Border',canvas);at(background,0,y,.25,pageStep-.01)
            local b=button(canvas,'',function()selectGroup(i)end)
            at(b.widget,.008,y,.234,pageStep-.01)
            call(b.text.widget,'SetJustification',0)
            call(read(b.text.widget,'Slot'),'SetHorizontalAlignment',0)
            call(read(b.text.widget,'Slot'),'SetPadding',{Left=14,Top=0,Right=0,Bottom=0})
            local left=make('Border',canvas);at(left,0,y,.003,pageStep-.01)
            local right=make('Border',canvas);at(right,.247,y,.003,pageStep-.01)
            left:SetBrushColor(self.theme.colors.amber);right:SetBrushColor(self.theme.colors.amber)
            b.background,b.left,b.right,b.sidebarItem=background,left,right,true;self.sidebar[i]=b
            end,5)
        end
        step(function()
        self.title=label(canvas,'ZoneFPV',24,self.theme.colors.heading);at(self.title.widget,.272,.035,.70,.065)
        local headingLine=make('Border',canvas);at(headingLine,.272,.106,.70,.0015)
        headingLine:SetBrushColor(self.theme.colors.rule)
        end,2)
        for i=1,4 do
            step(function()
            local background=decoration(canvas,.272+(i-1)*.176,.115,.167,.049,self.theme.colors.tab)
            local b=button(canvas,'',function()cancelPreviewDrag();self:commitSliders();self.section=i;self.sectionSelections[self.page]=i;self.row=1;refresh()end)
            at(b.widget,.272+(i-1)*.176,.115,.167,.049)
            b.background=background;b.underline=decoration(canvas,.272+(i-1)*.176,.162,.167,.002,self.theme.colors.rule)
            b.sectionId=i;self.sectionTabs[i]=b
            end,4)
        end
        step(function()
        self.description=label(canvas,'',13,self.theme.colors.muted,'body');at(self.description.widget,.272,.176,.70,.065)
        self.description.widget:SetAutoWrapText(true)
        self.scroll=make('ScrollBox',canvas);at(self.scroll,.272,.25,.70,.565)
        self.scroll:SetOrientation(1) -- Orient_Vertical.
        self.scroll:SetConsumeMouseWheel(1) -- Always: never leak an owned list's wheel to the world.
        self.rowList=make('VerticalBox',self.scroll)
        -- SlateCore HAlign_Fill=0 (Right=3). Stretch the actual ScrollBox
        -- child: its CanvasPanel-backed rows have almost no intrinsic width.
        call(read(self.rowList,'Slot'),'SetHorizontalAlignment',0)
        self.rowTopSpacer=make('SizeBox',self.rowList);self.rowTopSpacer:SetHeightOverride(0)
        self.osdCoordinateRow=make('SizeBox',self.rowList);self.osdCoordinateRow:SetHeightOverride(96)
        self.osdCoordinateCanvas=make('CanvasPanel',self.osdCoordinateRow)
        end,6)
        for i=1,15 do
            step(function()
            local rowSize=make('SizeBox',self.rowList);rowSize:SetHeightOverride(54)
            local border=make('Border',rowSize)
            border:SetPadding({Left=8,Top=4,Right=8,Bottom=4})
            local rowCanvas=make('CanvasPanel',border)
            local rule=decoration(rowCanvas,0,.98,1,.02,self.theme.colors.rule)
            local edge=decoration(rowCanvas,0,0,.0025,1,self.theme.colors.amber)
            local caption=label(rowCanvas,'',16);at(caption.widget,0,.1,.48,.8)
            caption.widget:SetAutoWrapText(true)
            local value=label(rowCanvas,'',16,self.theme.colors.amber);at(value.widget,.57,.1,.36,.8)
            value.widget:SetAutoWrapText(true)
            local minus=button(rowCanvas,'<',function()executeRow(self.osdRowWidgets[i].index,-1)end);at(minus.widget,.495,0,.055,1)
            local plus=button(rowCanvas,'>',function()executeRow(self.osdRowWidgets[i].index,1)end);at(plus.widget,.945,0,.055,1)
            local activate=button(rowCanvas,'',function()
                if selectedSection().id==3 and i==2 then
                    self:commitSliders();self.row=2;self.osdFontExpanded=not self.osdFontExpanded;refresh()
                else executeRow(self.osdRowWidgets[i].index,1)end
            end,self.theme.colors.amber);at(activate.widget,.50,0,.49,1)
            local mode=button(rowCanvas,'',function()executeMode(self.osdRowWidgets[i].index)end,self.theme.colors.amber);at(mode.widget,.72,0,.275,1)
            local clear=button(rowCanvas,'',function()executeClear(self.osdRowWidgets[i].index)end)
            local number=make('EditableTextBox',rowCanvas);call(number,'SetSelectAllTextWhenFocused',true)
            assert(self.theme:editable(number))
            local slider=make('Slider',rowCanvas);at(slider,.495,.12,.335,.76)
            -- Whole FSliderStyle arguments exceed UE4SS's fixed parameter
            -- buffer. Native defaults plus small reflected setters are enough.
            slider:SetSliderBarColor(self.theme.colors.muted)
            slider:SetSliderHandleColor(self.theme.colors.amber)
            if type(read(slider,'IsFocusable'))=='boolean'then slider.IsFocusable=false end
            local entry={root=rowSize,background=border,rule=rule,edge=edge,caption=caption,value=value,minus=minus,plus=plus,activate=activate,mode=mode,clear=clear,number=number,slider=slider}
            self.osdRowWidgets[i]=entry;self.rowWidgets[i]=entry
            entry.canvas=rowCanvas
            end)
        end
        step(function()
            self.rowBottomSpacer=make('SizeBox',self.rowList);self.rowBottomSpacer:SetHeightOverride(0)
        end,1)
        step(function()
            local row=self.osdRowWidgets[5]
            self.osdColorButtons={};self.osdFonts={}
        end,0)
        for id,name in ipairs(osdLayout.fonts)do step(function()
            local row=self.osdRowWidgets[2];local x=((id-1)%2)*.5+.015;local y=.27+math.floor((id-1)/2)*.17
            local background=decoration(row.canvas,x,y,.47,.155,self.theme.colors.tab)
            local b=button(row.canvas,name,function()
                self:commitSliders();dispatch('osd',{action='fontChoice',args={value=id-1}});self.osdFontExpanded=false;refresh()
            end)
            at(b.widget,x,y,.47,.155,5);self.theme:label(b.text.widget,13,nil,'body')
            b.osdOnly,b.fontID,b.background=true,id-1,background
            self.osdFonts[#self.osdFonts+1]=b
            b.image=make('Image',row.canvas);at(b.image,x+.012,y+.016,.446,.123,6)
            b.image:SetVisibility(1)
            local context,pc,view=self.ownerContext,self.pc,self.view
            local function ownerCurrent()return self.ownerContext==context and self.pc==pc and self.view==view and view~=nil end
            local function current()
                if not ownerCurrent()then return false end
                local attached=attachedIdentity()
                return attached and ownerCurrent()
            end
            if not current()then return end
            if self.fontPreviewLibrary==nil then
                self.fontPreviewLibrary=find('/Script/Engine.Default__KismetRenderingLibrary')or find('/Script/Engine:Default__KismetRenderingLibrary')or false
            end
            if not current()then return end
            local texture=self.fontPreviewLibrary and call(self.fontPreviewLibrary,'ImportFileAsTexture2D',pc,(opts.root or'')..osdLayout.fontPreviewFile(id-1))
            if not current()then return end
            if valid(texture)then
                local ok=pcall(function()b.image:SetBrushFromTexture(texture,true)end)
                if not current()then return end
                if ok then
                    self.fontPreviewTextures=self.fontPreviewTextures or{};self.fontPreviewTextures[id]=texture;b.fontTexture=true
                    b.text.widget:SetVisibility(1)
                end
            else diagnose('font-preview-'..id,'Font preview unavailable: '..name..'; family name retained')end
        end,4)end
        for id=0,osdLayout.colorCount-1 do step(function()
            local row=self.osdRowWidgets[6];local x=.025+(id%6)*.16;local y=.36+math.floor(id/6)*.29
            local outline=decoration(row.canvas,x-.005,y,.147,.265,self.theme.colors.amber)
            local background=decoration(row.canvas,x,y+.025,.137,.215,self.theme:colorBytes(osdLayout.colorRGB(id)))
            local b=button(row.canvas,'',function()
                self:commitSliders();cancelPreviewDrag()
                local state=(opts.snapshot()or {}).osd;local selected=state and state.selectedItemID or 0
                if state and state.items and state.items[selected+1]then
                    dispatch('osd',{action='item',args={id=selected,field='color',value=id}});refresh()
                end
            end)
            at(b.widget,x-.005,y,.147,.265,5)
            b.osdOnly,b.colorID,b.background,b.outline=true,id,background,outline
            -- Colored chips are constant; generic button-hover painting must
            -- not replace their exact per-element color with a row tint.
            b.fixedBackground=true
            self.osdColorButtons[#self.osdColorButtons+1]=b
        end,4)end
        step(function()
        self.osdItemTitle=label(canvas,'',15,nil,'body');at(self.osdItemTitle.widget,workbench.library.x,workbench.library.y,workbench.library.w,.028)
        self.osdItemScroll=make('ScrollBox',canvas);at(self.osdItemScroll,workbench.library.x,workbench.library.y+.025,workbench.library.w,workbench.library.h-.025)
        self.osdItemScroll:SetOrientation(1);self.osdItemScroll:SetConsumeMouseWheel(1)
        self.osdItemList=make('VerticalBox',self.osdItemScroll)
        call(read(self.osdItemList,'Slot'),'SetHorizontalAlignment',0) -- HAlign_Fill.
        self.osdItemButtons={};self.osdGroupButtons={};self.osdChrome={};self.osdWorkbenchButtons={};self.osdProfileButtons={}
        end,3)
        for _,group in ipairs(osdLayout.groups)do
            step(function()
            local root=make('SizeBox',self.osdItemList);root:SetHeightOverride(28)
            local b=button(root,'',function()self.osdFolded[group.key]=not self.osdFolded[group.key];refresh()end,self.theme.colors.amber)
            self.theme:label(b.text.widget,14,self.theme.colors.amber,'body')
            call(b.text.widget,'SetJustification',0);call(read(b.text.widget,'Slot'),'SetHorizontalAlignment',0)
            call(read(b.text.widget,'Slot'),'SetPadding',{Left=10,Top=0,Right=6,Bottom=0})
            b.osdOnly,b.root,b.groupKey,b.groupLabel,b.ids=true,root,group.key,group.label,group.ids
            self.osdGroupButtons[#self.osdGroupButtons+1]=b
            end,3)
            for _,id in ipairs(group.ids)do step(function()
            local rowSize=make('SizeBox',self.osdItemList);rowSize:SetHeightOverride(32)
            local border=make('Border',rowSize);border:SetPadding({Left=6,Top=3,Right=6,Bottom=3})
            local row=make('CanvasPanel',border)
            local b=button(row,'',function()selectOSDItem(id)end);at(b.widget,0,0,.86,1)
            self.theme:label(b.text.widget,14,nil,'body')
            b.text.widget:SetAutoWrapText(true);call(b.text.widget,'SetJustification',0)
            call(read(b.text.widget,'Slot'),'SetHorizontalAlignment',0)
            call(read(b.text.widget,'Slot'),'SetPadding',{Left=10,Top=0,Right=6,Bottom=0})
            local toggle=button(row,'',function()
                local state=(opts.snapshot()or {}).osd;local item=state and state.items and state.items[id+1]
                if item then dispatch('osd',{action='item',args={id=id,field='visible',value=not item.visible}});refresh()end
            end,self.theme.colors.amber);at(toggle.widget,.86,0,.14,1);toggle.osdItemID=id
            b.osdItemID,b.background,b.root,b.groupKey,b.toggle=id,border,rowSize,group.key,toggle;self.osdItemButtons[id+1]=b
            end,8)end
        end
        step(function()
        self.osdSearch=make('EditableTextBox',canvas);at(self.osdSearch,workbench.search.x,workbench.search.y,workbench.search.w,workbench.search.h)
        assert(self.theme:editable(self.osdSearch))
        self.osdSearch:SetHintText(FText('Найти элемент'));self.osdSearch:SetText(FText(self.osdSearchText))
        local title=workbench.propertyTitle
        self.osdPropertyTitle=label(canvas,'',14,self.theme.colors.amber,'body');at(self.osdPropertyTitle.widget,title.x,title.y,title.w,title.h)
        self.osdChrome[#self.osdChrome+1]=self.osdPropertyTitle.widget
        for _,x in ipairs({.230,.750})do
            self.osdChrome[#self.osdChrome+1]=decoration(canvas,x,.125,.001,.770,self.theme.colors.rule)
        end
        local back=button(canvas,'←  Изображение',function()
            cancelPreviewDrag();self:commitSliders();self.page=2;self.section=1;self.sectionSelections[2]=1;self.row=1;refresh()
        end);at(back.widget,.015,.035,.175,.060);back.osdOnly=true;back.osdBack=true;back.osdLabel='Изображение';self.osdWorkbenchButtons[#self.osdWorkbenchButtons+1]=back
        local gridBacking=decoration(canvas,.845,.035,.140,.060,self.theme.colors.tab)
        self.osdChrome[#self.osdChrome+1]=gridBacking
        local grid=button(canvas,'',function()self.osdGridVisible=not self.osdGridVisible;refresh()end)
        at(grid.widget,.845,.035,.140,.060);self.theme:label(grid.text.widget,14,nil,'body')
        grid.osdOnly,grid.osdGrid,grid.background=true,true,gridBacking;self.osdGridButton=grid
        self.osdWorkbenchButtons[#self.osdWorkbenchButtons+1]=grid
        end,9)
        for _,field in ipairs({'x','y'})do step(function()
            local parent=self.osdCoordinateCanvas;local y=field=='x'and .04 or .54
            local caption=label(parent,field:upper(),13,nil,'body');at(caption.widget,.025,y,.07,.40)
            local input=make('EditableTextBox',parent);at(input,.115,y,.35,.40);call(input,'SetSelectAllTextWhenFocused',true)
            assert(self.theme:editable(input))
            if field=='x'then self.osdX=input else self.osdY=input end
            self.osdCoordinateTexts=self.osdCoordinateTexts or {};self.osdCoordinateDraft=self.osdCoordinateDraft or {}
            for _,stepValue in ipairs({-1,1})do
                local b=button(parent,stepValue==-1 and '−'or '+',function()coordinate(field,stepValue)end)
                at(b.widget,stepValue==-1 and .49 or .64,y,.13,.40)
                b.osdOnly=true;b.positionOnly=true;self.osdWorkbenchButtons[#self.osdWorkbenchButtons+1]=b
                b.coordinateField,b.coordinateStep=field,stepValue
            end
            local apply=button(parent,'↵',function()coordinate(field)end);at(apply.widget,.79,y,.18,.40)
            apply.osdOnly=true;apply.positionOnly=true;self.osdWorkbenchButtons[#self.osdWorkbenchButtons+1]=apply
            apply.coordinateField=field
            self.osdCoordinateCaptions=self.osdCoordinateCaptions or {};self.osdCoordinateCaptions[#self.osdCoordinateCaptions+1]=caption.widget
        end,8)end
        step(function()
        self.preview=make('Border',canvas);at(self.preview,workbench.preview.x,workbench.preview.y,workbench.preview.w,workbench.preview.h)
        self.preview:SetBrushColor(self.theme.colors.preview);self.preview:SetPadding({Left=4,Top=4,Right=4,Bottom=4})
        previewCanvas=make('CanvasPanel',self.preview)
        self.previewTitle=label(previewCanvas,'',13);at(self.previewTitle.widget,.025,.005,.95,.035)
        previewBody=make('CanvasPanel',previewCanvas);at(previewBody,.06,.07,.88,.88);self.previewBody=previewBody
        call(previewBody,'SetClipping',1)
        self.previewHint=label(previewCanvas,'',11,nil,'body');at(self.previewHint.widget,.025,.940,.95,.055)
        self.previewHint.widget:SetAutoWrapText(true)
        self.previewTexts,self.previewLines,self.osdGridWidgets={},{},{}
        end,5)
        step(function()
            -- Quiet, static terrain makes the editing canvas distinct from
            -- its chrome. These owned decorative borders are built once;
            -- this is an illustration, not a live flight/camera image.
            self.previewScene={}
            local bands={{0,0,1,1,{43,55,48},0},{-.08,.43,1.16,.22,{57,65,50},-4},
                {-.08,.54,1.16,.24,{42,52,39},3},{0,.72,1,.28,{30,42,31},0}}
            for _,band in ipairs(bands)do
                local w=decoration(previewBody,band[1],band[2],band[3],band[4],self.theme:colorBytes(band[5]))
                if band[6]~=0 then w:SetRenderTransformPivot({X=.5,Y=.5});w:SetRenderTransformAngle(band[6])end
                self.previewScene[#self.previewScene+1]=w
            end
        end,4)
        for axis=1,2 do for tick=0,6 do step(function()
            local value=axis==1 and tick*320 or tick*180
            local t=label(previewBody,tostring(value),9,self.theme.colors.muted,'body')
            at(t.widget,axis==1 and tick/6*.92 or .005,axis==2 and tick/6*.92 or .005,.07,.035,1)
            self.osdGridWidgets[#self.osdGridWidgets+1]=t.widget
            self.osdGridWidgets[#self.osdGridWidgets+1]=decoration(previewBody,axis==1 and tick/6 or 0,axis==2 and tick/6 or 0,axis==1 and .001 or 1,axis==2 and .0015 or 1,self.theme.colors.rule)
        end,3)end end
        step(function()
            for _,r in ipairs({{.02,.02,.96,.0015},{.02,.98,.96,.0015},{.02,.02,.001,.96},{.98,.02,.001,.96}})do
                self.osdGridWidgets[#self.osdGridWidgets+1]=decoration(previewBody,r[1],r[2],r[3],r[4],self.theme.colors.muted)
            end
            self.osdGuideLines={decoration(previewBody,.5,0,.0015,1,self.theme.colors.ruleActive),decoration(previewBody,0,.5,1,.002,self.theme.colors.ruleActive)}
        end,6)
        for i=1,32 do
            step(function()
            if i<=15 then
                self.previewTexts[i]=label(previewBody,'',11)
                call(self.previewTexts[i].widget,'SetClipping',1)
            end
            self.previewLines[i]=make('Border',previewBody)
            end,i<=15 and 2 or 1)
        end
        step(function()
        self.previewOutline={};for i=1,4 do local edge=make('Border',previewBody);edge:SetBrushColor(self.theme.colors.amber);self.previewOutline[i]=edge end
        self.previewInput=make('Button',previewBody);self.theme:button(self.previewInput,false,false);at(self.previewInput,0,0,1,1,100)
        self.previewResizeHandle=decoration(previewBody,0,0,.016,.016,self.theme.colors.amber)
        if type(read(self.previewInput,'IsFocusable'))=='boolean'then self.previewInput.IsFocusable=false end
        end,6)
        for id=1,4 do step(function()
            local x=workbench.profiles.x+(id-1)*(workbench.profiles.w/4)
            local background=make('Border',canvas);at(background,x,workbench.profiles.y,workbench.profiles.w/4-.008,workbench.profiles.h)
            background:SetPadding({Left=5,Top=2,Right=5,Bottom=2})
            local b=button(background,'',function()
                local state=(opts.snapshot()or {}).osd;local profile=state and state.profiles and state.profiles[id]
                profileAction(id==4 and(not profile or profile.state=='preset')and 'profileSave'or 'profileLoad',id)
            end)
            self.theme:label(b.text.widget,12,nil,'body');b.text.widget:SetAutoWrapText(true)
            b.osdOnly,b.profileID,b.background=true,id,background;self.osdProfileButtons[id]=b
            self.osdWorkbenchButtons[#self.osdWorkbenchButtons+1]=b
        end,3)end
        step(function()
            local specs={{'Сохранить профиль','profileSave',.54,.22},{'Экспорт','exportLayout',.77,.10},{'Импорт','importLayout',.88,.10}}
            for _,spec in ipairs(specs)do
                local b=button(canvas,spec[1],function()profileAction(spec[2])end,self.theme.colors.amber)
                at(b.widget,spec[3],.935,spec[4],.052,20);b.osdOnly=true;b.osdAction=spec[2];b.osdLabel=spec[1];self.osdWorkbenchButtons[#self.osdWorkbenchButtons+1]=b
            end
        end,6)
        step(function()
        self.rateGraph=make('CanvasPanel',canvas);at(self.rateGraph,.272,.25,.70,.22)
        self.rateGraphLines,self.rateGraphLabels={},{}
        local graphColors={color(.95,.62,.15),color(.22,.73,.95),color(.9,.35,.72)}
        for i,name in ipairs({'Roll','Pitch','Yaw',''})do
            local entry=label(self.rateGraph,name,12,graphColors[i]or self.theme.colors.muted,'body')
            at(entry.widget,(i-1)*.24,.01,.24,.12);self.rateGraphLabels[i]=entry
        end
        end,5)
        for index=1,60 do step(function()
            local c=({color(.95,.62,.15),color(.22,.73,.95),color(.9,.35,.72)})[math.floor((index-1)/20)+1]
            local line=decoration(self.rateGraph,0,0,0,0,c);line:SetRenderTransformPivot({X=0,Y=.5});self.rateGraphLines[index]=line
        end,1)end
        step(function()
        self.rowHelp=label(canvas,'',13,self.theme.colors.muted,'body');at(self.rowHelp.widget,.272,.836,.70,.045)
        self.rowHelp.widget:SetAutoWrapText(true)
        call(self.rowHelp.widget,'SetClipping',1)
        self.resources=label(canvas,'',12,self.theme.colors.muted,'body');at(self.resources.widget,.272,.86,.70,.026)
        self.feedback=label(canvas,'',14,self.theme.colors.amber,'body');at(self.feedback.widget,.272,.885,.70,.027)
        self.feedback.widget:SetAutoWrapText(true);call(self.feedback.widget,'SetClipping',1)
        local footer=make('Border',canvas);at(footer,0,.917,1,.083)
        footer:SetBrushColor(self.theme.colors.footer)
        local footerLine=make('Border',canvas);at(footerLine,0,.915,1,.002)
        footerLine:SetBrushColor(self.theme.colors.rule)
        self.exitHint=label(canvas,'Esc',17);at(self.exitHint.widget,.02,.938,.20,.044)
        self.telemetry=label(canvas,'',12,self.theme.colors.muted,'body');at(self.telemetry.widget,.272,.94,.70,.04)
        end,7)
        step(function()
        self.controlsReady=true
        if self.loading then self.loading.widget:SetVisibility(2)end
        assert(ownedAvailability(true),'Completed PDA availability initialization failed')
        refresh()
        log('ZoneFPV private settings controls ready')
        end,0)
        self.controlBuilder={steps=steps,index=1}
        if not deferred then
            for _,phase in ipairs(steps)do phase.run()end
            self.controlBuilder=nil
        end
    end
    local function stepControls()
        if self.controlsReady then return true end
        if self.nextControlBuild and (self.currentNow or 0)<self.nextControlBuild then return false end
        -- Each phase is synchronous on EngineTick. The largest phase is one
        -- complete settings row (19 widgets); partial settings stay hidden
        -- behind the loading label, with context/mode checks before each phase.
        self.buildUnits=0
        local ok,err=pcall(function()
            if not self.controlBuilder then
                if opts.synchronousControls==true then completeControls(true)
                else
                    local phase=self.controlPreparation or 1
                    self.controlPreparation=phase+1
                    if phase<=#controlClasses then resolveClasses(self.view,{controlClasses[phase]});return
                    elseif phase==#controlClasses+1 then self.slateLibrary=defaultLibrary('SlateBlueprintLibrary');return
                    elseif phase==#controlClasses+2 then self.layoutLibrary=defaultLibrary('WidgetLayoutLibrary');return
                    elseif phase==#controlClasses+3 then self.theme=nativeTheme.new(self.view);return end
                    self.controlPreparation=nil;completeControls(true,true)
                end
            end
            local builder=self.controlBuilder
            local started=(opts.clock or os.clock)();local reserved,phases=0,0
            while builder.index<=#builder.steps do
                local phase=builder.steps[builder.index]
                if phases>0 and(reserved+phase.cost>19 or (opts.clock or os.clock)()-started>=.003 or phases>=8)then break end
                phase.run();reserved=reserved+phase.cost;phases=phases+1
                builder.index=builder.index+1
                assert(self.buildUnits<=19,'PDA constructor exceeded nineteen private widgets')
            end
            if builder.index>#builder.steps then self.controlBuilder=nil end
            if self.loading and not self.controlsReady then
                text(self.loading,'ZoneFPV · '..math.floor((builder.index-1)/#builder.steps*100)..'%')
            end
        end)
        if not ok then
            if self.classPending then
                -- As with an ordinary full-build attempt, missing unloaded
                -- primitive classes are retryable. No private controls have
                -- been allocated before resolveClasses completes.
                self.controlBuilder=nil;self.controlPreparation=nil;self.nextControlBuild=(self.currentNow or 0)+5
                diagnose('deferred-classes-'..tostring(err),'Private PDA controls waiting for UMG classes: '..tostring(err))
                return false
            end
            error('Deferred PDA controls: '..tostring(err))
        end
        self.nextControlBuild=nil
        return self.controlsReady==true
    end
    local function viewOpen(view)
        if not visible(view)then return false end
        -- The actual screen attachment takes precedence. OpenViews is an
        -- implementation detail and can omit an animated/native root page.
        if call(view,'IsInViewport')==true then return true end
        if self.managerViews and self.managerViews[call(view,'GetAddress')]then return true end
        -- A child PDA can be hosted inside another native UserWidget. Verify
        -- its visible ancestors instead of treating any cached parent as open.
        local parent=call(view,'GetParent')
        for _=1,8 do
            if not valid(parent)or not visible(parent)then return false end
            if call(parent,'IsInViewport')==true then return true end
            parent=call(parent,'GetParent')
        end
        return false
    end
    local function currentDiscoveryCache(pc)
        -- A closed local book is useful discovery evidence before our own tab
        -- exists. It never grants permission to write or navigate that book.
        local count=0
        for i,manager in ipairs(self.managers or{})do
            if i>4 then break end
            if not identityMatches(self.managerIdentities and self.managerIdentities[i],manager)then return false end
            if read(manager,'OpenViews')==nil then return false end
            count=count+1
        end
        if count==0 then return false end
        for id,view in pairs(self.candidates)do
            local saved=self.candidateIdentities and self.candidateIdentities[id]
            if identityMatches(saved,view)and isPDAView(view)and not retiredView(view,saved)and ownedByPlayer(view,pc)then return view end
        end
        return false
    end
    local function discovery(now,pc,suspendFallback)
        if not ensureContext(pc)then return end
        -- Discovery/closed-PDA work is limited to 10 Hz; active UI input is
        -- still polled every EngineTick. Never scan the global array per frame.
        if now<self.nextDiscovery and #self.pending==0 then
            return self.nativeOpen and self.openView or nil
        end
        self.nextDiscovery=now+.1
        self.nativeOpen=false;self.openView=nil
        -- Keep the5s fallback when no current local book/manager is known.
        -- A positively revalidated closed book avoids these repeated global
        -- scans; the30s seed still covers simultaneous missed notification and
        -- manager omission. Opening on demand can force a fresh seed below.
        -- Active FPV defers only global fallback searches. Keep queued views,
        -- current manager OpenViews and native ownership checks below alive.
        if not suspendFallback and now>=self.nextProbe and not valid(self.root)then
            if self.seeded and now<(self.nextFallbackProbe or 0)and currentDiscoveryCache(pc)then self.nextProbe=now+5
            else self.seeded=false end
        end
        if not suspendFallback and not self.seeded and now>=self.nextProbe then
            self.seeded=true;self.nextProbe=now+5;self.nextFallbackProbe=now+30
            -- Keep all fallback class searches: a valid manager can omit a
            -- viewport book and construction notifications can be missed.
            -- After the first seed, distribute the three global searches
            -- across existing100ms discovery callbacks instead of batching
            -- them into one45-55ms flight callback.
            local views,blueprintViews={},{}
            if self.probedOnce then
                self.deferredViewSeed={index=1,after=now+.1}
            else
                views=list('PDAView')
                for i,v in ipairs(views)do if i<=16 then self.pending[#self.pending+1]={object=v,tries=0}end end
                blueprintViews=list('W_PDABookView_C')
                for i,v in ipairs(blueprintViews)do if i<=16 then self.pending[#self.pending+1]={object=v,tries=0}end end
            end
            self.probedOnce=true
            self.managers={};self.managerIdentities={}
            for i,manager in ipairs(list('UIBaseManager'))do
                if i>16 or #self.managers>=4 then break end
                local stamp=identity(manager)
                if stamp then self.managers[#self.managers+1]=manager;self.managerIdentities[#self.managers]=stamp end
            end
            diagnose('seed','Discovery seeded: PDAView='..#views..'; W_PDABookView_C='..#blueprintViews..'; managers='..#self.managers..'; observer='..tostring(observerInstalled))
        end
        if valid(self.root)then self.deferredViewSeed=nil end
        local seed=self.deferredViewSeed
        if not suspendFallback and seed and now>=seed.after then
            local found=list(seed.index==1 and 'PDAView'or 'W_PDABookView_C')
            for i,v in ipairs(found)do if i<=16 then self.pending[#self.pending+1]={object=v,tries=0}end end
            if seed.index==1 then seed.index=2;seed.after=now+.1 else self.deferredViewSeed=nil end
        end
        if blockedByNativeBook()then return end
        self.managerViews={};self.nativeViews={}
        for i,manager in ipairs(self.managers or {})do
            if i>4 then break end
            if valid(manager)then each(read(manager,'OpenViews'),function(v)
                if valid(v)then
                    local id=call(v,'GetAddress');self.managerViews[id]=true
                    if #self.nativeViews<64 then self.nativeViews[#self.nativeViews+1]=v end
                    -- OpenViews was only a visibility flag in v12: when the
                    -- initial class search was empty and no observer arrived,
                    -- the actual open PDA could never become a candidate.
                    if not self.candidates[id]and isPDAView(v)then
                        self.candidates[id]=v;self.candidateIdentities=self.candidateIdentities or {};self.candidateIdentities[id]=identity(v)
                        diagnose('manager-'..id,'PDA candidate acquired from native manager OpenViews')
                    end
                end
            end)end
        end
        for _=1,math.min(4,#self.pending)do
            local entry=table.remove(self.pending,1);local v=entry.object
            if isPDAView(v)then
                -- Construction notification can precede local-player setup by
                -- seconds during a load. Keep the bounded candidate, not a
                -- thirty-frame retry which permanently misses that PDA.
                local id=call(v,'GetAddress');self.candidates[id]=v
                self.candidateIdentities=self.candidateIdentities or {};self.candidateIdentities[id]=identity(v)
            end
        end
        for id,v in pairs(self.candidates)do
            local saved=self.candidateIdentities and self.candidateIdentities[id]
            if not identityMatches(saved,v)or not isPDAView(v)then self.candidates[id]=nil;self.rejected[id]=nil
            elseif ownedByPlayer(v,pc)then
                local opened=viewOpen(v)
                self.nativeOpen=self.nativeOpen or opened
                if opened then self.openView=v end
                diagnose('owner-'..id,'Local PDA found; viewport='..tostring(call(v,'IsInViewport'))..'; visibility='..tostring(call(v,'GetVisibility')))
                if type(self.rejected[id])=='number'and now>=self.rejected[id]then self.rejected[id]=nil end
                if retiredView(v,saved)then self.candidates[id]=nil
                elseif self.rejected[id]then if opened then return v end
                elseif valid(read(v,'Container'))then
                    if opened and (not same(self.view,v)or not valid(self.root))then
                        detach();local ok,err=pcall(build,v)
                        if not ok then
                            detach();self.rejected[id]=self.classPending and now+5 or true
                            diagnose('build-'..id..'-'..tostring(err),'Native panel unavailable at '..tostring(self.buildStage)..': '..tostring(err))
                            if opened then return v end
                        end
                    end
                    if opened then return v end
                else diagnose('container-'..id,'Local PDA is waiting for its Container binding')end
            else diagnose('owner-wait-'..id,'PDA candidate waiting for its owning local player')
            end
        end
    end
    local function releaseInput()
        local inject=self.inject
        if not inject then return end
        self.inject=nil
        if valid(inject.mimic)then call(inject.mimic,'OnMouseButtonReleased');return end
        if valid(inject.subsystem)and valid(inject.action)then
            call(inject.subsystem,'InjectInputForAction',inject.action,{Value={X=0,Y=0,Z=0},ValueType=0},{},inject.triggers)
        end
    end
    function self:requestOpen(now,pc)
        self.idleUntil=nil;self.currentNow=now or 0
        pc=pc or self.pc
        if not ensureContext(pc)or blockedByNativeBook()then return false end
        if self.view and not attachedIdentity()then abandon()end
        self.selectRequested=true;self.requestUntil=(now or 0)+3
        if not valid(pc)then return false end
        local known=not valid(self.root)and currentDiscoveryCache(pc)
        if not valid(self.root)and not(known and viewOpen(known))then
            -- An explicit open must not wait for a closed candidate's sparse
            -- fallback when the new viewport book was omitted by both sources.
            self.seeded=false;self.nextProbe=0;self.probedOnce=nil;self.deferredViewSeed=nil
        end
        self.nextDiscovery=0
        discovery(now or 0,pc,false) -- An explicit request retains immediate discovery during FPV.
        if self.nativeBlocked then self.selectRequested=false;return false end
        if not valid(self.root)then
            self.selectRequested=false
            diagnose('not-ready','Native panel not ready; immediate desktop fallback')
            return false
        end
        if self.view and ownedByPlayer(self.view,pc)and viewOpen(self.view)and valid(self.root)then
            self.selectRequested=false;show(true);refresh();return true
        end
        local lib=find('/Script/Engine.Default__SubsystemBlueprintLibrary')
        local cls=find('/Script/EnhancedInput.EnhancedInputLocalPlayerSubsystem')
        local subsystem=valid(lib)and valid(cls)and call(lib,'GetLocalPlayerSubSystemFromPlayerController',pc,cls)
        if not valid(subsystem)then
            diagnose('subsystem','EnhancedInput subsystem unavailable; trying the game PDA hint button')
        end
        local hints=list('HudHintsPanel');local localHints,readyActions=0,0
        -- Blueprint HUDs can also be absent from a native class search. Reuse
        -- the manager's small live view list and its reflected HUD binding.
        for _,v in ipairs(self.nativeViews or {})do
            local h=read(v,'HudHintsPanel')
            if valid(h)and #hints<64 then hints[#hints+1]=h end
        end
        for _,h in ipairs(hints)do
            if ownedByPlayer(h,pc)then
                localHints=localHints+1
                local hint=read(h,'OpenPDA');local mimic=read(hint,'MimicButtonElement')
                local action=read(mimic,'InputAction');local trigger=read(mimic,'InputTrigger')
                if valid(subsystem)and valid(action)and valid(trigger)then
                    readyActions=readyActions+1
                    local ok,err=pcall(function()subsystem:InjectInputForAction(action,{Value={X=1,Y=0,Z=0},ValueType=0},{},{trigger})end)
                    if ok then
                        self.inject={subsystem=subsystem,action=action,triggers={trigger},releaseAt=(now or 0)+.12}
                        diagnose('inject-ready','Native PDA action injected; waiting for visible PDA acknowledgement');return true
                    end
                    diagnose('inject','Native input injection failed: '..tostring(err))
                end
                -- These are the game's own UActionMimicButton handlers, whose
                -- pressed state is consumed by its native UI tick. No guessed
                -- keyboard binding or subsystem class is needed. Acknowledge
                -- success only when the real PDA is subsequently visible.
                local press,release=read(mimic,'OnMouseButtonPressed'),read(mimic,'OnMouseButtonReleased')
                if (type(press)=='function'or valid(press))and (type(release)=='function'or valid(release))then
                    local ok=pcall(function()mimic:OnMouseButtonPressed()end)
                    if ok then
                        self.inject={mimic=mimic,releaseAt=(now or 0)+.12}
                        diagnose('mimic','Game PDA hint pressed; waiting for visible PDA acknowledgement');return true
                    end
                end
            end
        end
        diagnose('hints','Native opener unavailable: HudHintsPanel='..#hints..'; local='..localHints..'; ready actions='..readyActions..'. Open the PDA with its normal game binding, then select ZoneFPV')
        return false
    end
    local function keyPressed(pc,key)
        local fkey=self.keys[key]
        if not fkey then fkey={KeyName=FName(key)};self.keys[key]=fkey end
        return call(pc,'WasInputKeyJustPressed',fkey)==true
    end
    local function navigationSample()
        if opts.navigationKeys==nil then return nil end
        -- UIOnly focus can suppress both player-controller key methods. The
        -- independent provider supplies one coherent, fresh foreground sample.
        -- Once configured, it owns Q/E: unavailable data never falls back to
        -- an engine key state that may have remained down before UI focus.
        self.navigationUnavailable=nil
        local ok,keys,detail=pcall(opts.navigationKeys)
        if ok and type(keys)=='table'and type(keys.q)=='boolean'and type(keys.e)=='boolean'then
            local function sequence(value)
                return type(value)=='number'and value>=0 and value<math.huge and value%1==0
            end
            local pointer={wheel=keys.wheel,writerSeq=keys.writerSeq}
            if type(keys.mouse)=='boolean'and sequence(keys.mouseSeq)then pointer.mouse=keys.mouse;pointer.mouseSeq=keys.mouseSeq end
            if type(detail)=='table'and detail.reason=='current'and sequence(detail.sourceSequence)
                and type(detail.leaseUntil)=='number'and detail.leaseUntil==detail.leaseUntil
                and math.abs(detail.leaseUntil)<math.huge and detail.mouseSeq==keys.mouseSeq then
                pointer.sourceSequence=detail.sourceSequence;pointer.leaseUntil=detail.leaseUntil
            end
            if keys.qSeq==nil and keys.eSeq==nil then
                self.navigationSequences=nil
                pointer.Q,pointer.E=keys.q,keys.e;return pointer
            elseif sequence(keys.qSeq)and sequence(keys.eSeq)then
                pointer.Q,pointer.E,pointer.sequences=keys.q,keys.e,{Q=keys.qSeq,E=keys.eSeq};return pointer
            end
        end
        self.navigationUnavailable=ok and type(detail)=='table'and detail or {reason='unknown_sample'}
        self.navigationPending=nil
        self.navigationSequences=nil
        -- After a sample gap, require release before accepting another press.
        -- A key held while returning from another window must not move a tab.
        self.navigationKeys={Q=true,E=true}
        return false
    end
    function self:wheelScroll(sample,blocked,now)
        local prev=self.wheelState
        self.wheelState=nil
        local bridged=self.active and sample and type(sample.wheel)=='number' and sample.writerSeq~=nil or false
        if self.wheelBridge~=bridged or self.wheelBox~=self.scroll then
            -- Do not apply a second native step when Slate also receives the physical wheel.
            self.wheelBridge,self.wheelBox=bridged,self.scroll
            call(self.scroll,'SetWheelScrollMultiplier',bridged and 0 or 1)
            call(self.osdItemScroll,'SetWheelScrollMultiplier',bridged and 0 or 1)
        end
        if not bridged then return end
        local section=selectedSection()
        local box=self.scroll
        local library=false
        if section.id==3 and visible(self.osdItemScroll) then
            library=call(self.osdItemScroll,'IsHovered')
            if not library and prev and prev.n~=sample.wheel then
                for _,b in ipairs(self.osdItemButtons or {})do
                    if visible(b.root) and call(b.root,'IsHovered') then library=true;break end
                end
            end
            if library then box=self.osdItemScroll end
        end
        if blocked or self.previewDrag or sample.mouse or not visible(box) then return end
        self.wheelState={n=sample.wheel,seq=sample.writerSeq,id=section.id,time=now}
        if not prev or prev.id~=section.id or sample.writerSeq<=prev.seq or now-prev.time>.25 then return end
        local delta=sample.wheel-prev.n
        if delta==0 then return end
        local hover=library or call(box,'IsHovered')
        if not hover and box==self.scroll then
            for _,r in ipairs(rowsFor(section))do
                if visible(r.root) and call(r.root,'IsHovered') then hover=true;break end
            end
        end
        if not hover then return end
        local offset=call(box,'GetScrollOffset')or 0
        local limit=call(box,'GetScrollOffsetOfEnd')
        local goal=math.max(0,offset+math.max(-10,math.min(10,delta))*(box==self.osdItemScroll and 48 or 72))
        if type(limit)=='number' and limit>=0 then goal=math.min(goal,limit)end
        if goal~=offset then call(box,'SetScrollOffset',goal);self.nextRefresh=0 end
    end
    local function pointerContinuity(sample,now)
        local drag=self.previewDrag
        if not drag or not opts.navigationKeys then return end
        local function finite(v)return type(v)=='number'and v==v and math.abs(v)<math.huge end
        if type(sample)~='table'then
            local detail=self.navigationUnavailable or {}
            if detail.reason=='read_unavailable'and finite(now)and finite(drag.lastNavigationAt)and finite(drag.leaseUntil)
                and now>=drag.lastNavigationAt and now<=drag.leaseUntil
                and detail.leaseUntil==drag.leaseUntil and detail.mouseSeq==drag.mouseSequence
                and detail.sourceSequence==drag.sourceSequence then
                drag.suspended=true;drag.suspendedUntil=drag.suspendedUntil or drag.leaseUntil
            else
                cancelPreviewDrag(detail.reason or 'unknown_sample');self.previewMouseSequence=nil
            end
        elseif drag.mouseSequence~=nil and(type(sample.mouse)~='boolean'or sample.mouseSeq==nil
            or drag.sourceSequence~=nil and(sample.sourceSequence==nil or not finite(sample.leaseUntil)))then
            -- Keyboard-only v1 samples remain valid for Q/E, but cannot release
            -- or complete a gesture captured from the v2 physical mouse lane.
            cancelPreviewDrag('pointer_schema_changed');self.previewMouseSequence=nil
        elseif drag.suspended then
            if sample.mouse==true and sample.mouseSeq==drag.mouseSequence
                and finite(now)and finite(drag.lastNavigationAt)and now>=drag.lastNavigationAt and now<=drag.suspendedUntil
                and sample.sourceSequence and sample.sourceSequence>=drag.sourceSequence then
                drag.suspended=nil;drag.suspendedUntil=nil
            else
                cancelPreviewDrag(sample.mouse==false and 'release_after_gap'or 'changed_or_expired_pointer')
                self.previewMouseSequence=sample.mouseSeq
            end
        elseif sample.sourceSequence and drag.sourceSequence and sample.sourceSequence<drag.sourceSequence then
            cancelPreviewDrag('restarted_pointer');self.previewMouseSequence=sample.mouseSeq
        end
        drag=self.previewDrag
        if drag and not drag.suspended and type(sample)=='table'and sample.mouseSeq==drag.mouseSequence
            and sample.sourceSequence and finite(sample.leaseUntil)and finite(now)and sample.leaseUntil>=now then
            drag.sourceSequence,drag.leaseUntil,drag.lastNavigationAt=sample.sourceSequence,sample.leaseUntil,now
        end
    end
    local function navigationEdge(pc,key,sample)
        if sample==false then return false end
        if sample and sample.sequences then
            -- The producer counts rising presses, retaining taps that begin
            -- and end between Lua updates. The first sample primes counters;
            -- focus recovery or entering the PDA cannot replay an old press.
            self.navigationSequences=self.navigationSequences or {}
            local previous=self.navigationSequences[key]
            local current=sample.sequences[key]
            self.navigationSequences[key]=current
            self.navigationKeys=self.navigationKeys or {}
            self.navigationKeys[key]=sample[key]
            -- A freshly restarted producer resets counters. Adopt that lower
            -- baseline without treating the reset as a physical key press.
            return previous~=nil and current>previous
        end
        local pressed,down
        if sample then down=sample[key];pressed=false
        else
            pressed=keyPressed(pc,key)
            down=call(pc,'IsInputKeyDown',self.keys[key])
        end
        -- Sample on native pages too so E held while entering ZoneFPV cannot
        -- immediately leave it again. Held keys produce a single movement.
        self.navigationKeys=self.navigationKeys or {}
        local previous=self.navigationKeys[key]
        local current=type(down)=='boolean'and down or pressed
        local edge=current and not previous or pressed and not previous
        self.navigationKeys[key]=current or pressed
        return edge==true
    end
    local function pollTab()
        local b=self.buttons and self.buttons[1]
        if not b then return end
        -- Native top-row mouse input must remain live while the hidden
        -- settings tree is constructed. Selection shows the loading label;
        -- the final phase exposes the complete controls at the same index.
        local enabled=visible(b.widget)and call(b.widget,'GetIsEnabled')~=false
        local pressed=enabled and call(b.widget,'IsPressed')==true
        if b.pressed and not pressed and enabled and call(b.widget,'IsHovered')==true then b.action()end
        b.pressed=pressed
    end
    local function update(now,pc,suspendFallback)
        self.currentNow=now
        if not ensureContext(pc)or blockedByNativeBook()then return false end
        -- Revalidate even inside the discovery cache window: another native
        -- menu can replace a view/binding between two adjacent EngineTicks.
        if self.view and not attachedIdentity()then abandon()end
        if self.inject and now>=self.inject.releaseAt then releaseInput()end
        -- The usual 100ms discovery cache can outlive a closed PDA. Refresh
        -- its bounded open-state check before dispatching a queued movement.
        if self.previewDrag or self.navigationPending and now>=self.navigationPending.after then self.nextDiscovery=0 end
        local view=discovery(now,pc,suspendFallback)
        if not view then
            self.navigationPending=nil;self.navigationKeys=nil;self.navigationSequences=nil
            if self.active then show(false)end;return false
        end
        pollTab()
        if self.root and not self.controlsReady and not stepControls()then return true end
        language.update(now)
        local captureActive=capturing()
        self.keyboardReserved=captureActive or self.captureWasActive or editingNumber()or self.previewDrag~=nil
        self.captureWasActive=captureActive
        local wasActive=self.active
        if self.selectRequested and now<=self.requestUntil then show(true);self.selectRequested=false end
        if self.requestUntil and now>self.requestUntil then self.selectRequested=false end
        local navigationState
        if self.tab and self.pageHost then
            navigationState=navigationSample();local sample=navigationState
            local index=call(read(view,'Switcher'),'GetActiveWidgetIndex')
            local selected=index==self.pageHost.index
            if index~=nil and not selected then self.previousIndex=index end
            if selected and not self.active then show(true,true);refresh()
            elseif not selected and self.active then show(false,true)end
            local captureInput=self.keyboardReserved
            if captureInput then self.navigationPending=nil end
            local pending=self.navigationPending
            if pending and (not selected or not wasActive or pending.host~=self.pageHost)then
                self.navigationPending=nil;pending=nil
            end
            if pending and now>=pending.after then
                -- Independent UIOnly input gives native synchronous handling
                -- one update to run first. Legacy controller input also waits
                -- for the game's first-movement timer; never start one here.
                self.navigationPending=nil
                local nav=read(view,'NavigationPanel')
                call(nav,pending.direction<0 and 'MoveSelectSlotToPreviousSlot'or 'MoveSelectSlotToNextSlot')
                index=call(read(view,'Switcher'),'GetActiveWidgetIndex')
                selected=index==self.pageHost.index
                if not selected then self.previousIndex=index;show(false,true)end
            end
            local previousEdge=navigationEdge(pc,'Q',sample)
            local nextEdge=navigationEdge(pc,'E',sample)
            if selected and wasActive and not captureInput then
                if previousEdge and nextEdge then self.navigationPending=nil
                elseif previousEdge or nextEdge then
                    local delay=0
                    if not sample then
                        delay=read(read(view,'NavigationPanel'),'PDASectionSwitch')
                        if type(delay)~='number'or delay~=delay or delay<0 or delay>10 then delay=.5 end
                        delay=delay+.02
                    end
                    self.navigationPending={host=self.pageHost,direction=previousEdge and -1 or 1,after=now+delay}
                end
            end
        end
        pointerContinuity(navigationState,now)
        self:wheelScroll(navigationState,captureActive or self.previewDrag~=nil,now)
        local pointerSuspended=self.previewDrag and self.previewDrag.suspended
        if self.active and not pointerSuspended and selectedSection().id==3 and self.osdCoordinateTexts then
            for _,entry in ipairs({{'x',self.osdX},{'y',self.osdY}})do
                local value=call(entry[2],'GetText');value=type(value)=='string'and value or call(value,'ToString')
                if type(value)=='string'and value~=self.osdCoordinateTexts[entry[1]]then self.osdCoordinateDraft[entry[1]]=value:sub(1,160)end
            end
        end
        for index,b in ipairs(self.buttons or {})do if index>1 and not pointerSuspended then
            -- Buttons only react on release while still hovered. A press-drag
            -- outside the control cancels exactly as it does in ordinary UMG.
            local osdVisible=not b.osdOnly and b.osdItemID==nil or self.active and selectedSection().id==3
            local enabled=osdVisible and visible(b.widget)and call(b.widget,'GetIsEnabled')~=false and (b==self.buttons[1]or self.active)
            local pressed=enabled and call(b.widget,'IsPressed')==true
            if b.pressed and not pressed and enabled and call(b.widget,'IsHovered')==true then b.action()end
            b.pressed=pressed
            if b~=self.buttons[1]and enabled then
                local hovered=call(b.widget,'IsHovered')==true
                if b.hovered~=hovered then
                    local selected=b.osdItemID~=nil and b.osdItemID==self.osdSelected or b.sectionId~=nil and b.sectionId==self.section or b==self.sidebar[self.page]
                        or b.profileID~=nil and b.profileID==self.osdProfileSelected or b.osdGrid and self.osdGridVisible~=false or b.fontID~=nil and b.fontID==((self.snapshot.osd or{}).fontChoice or 0)
                    self.theme:button(b.widget,selected,hovered);b.hovered=hovered
                    if b.text then
                        local tint=b.tint or selected and self.theme.colors.amber or self.theme.colors.text
                        if b.sectionId~=nil then tint=selected and self.theme.colors.tabText or hovered and self.theme.colors.text or self.theme.colors.muted
                        elseif b.sidebarItem and not selected and not hovered then tint=self.theme.colors.navText end
                        b.text.widget:SetColorAndOpacity({SpecifiedColor=tint,ColorUseRule=0})
                    end
                    if b.background and not b.fixedBackground then
                        if b.sectionId~=nil then self.theme:tabBacking(b.background,selected,hovered)
                        else b.background:SetBrushColor(selected and self.theme.colors.rowActive or hovered and self.theme.colors.hover or self.theme.colors.transparent)end
                    end
                    if b.underline then b.underline:SetBrushColor(selected and self.theme.colors.transparent or self.theme.colors.rule)end
                end
            end
        end end
        if self.active and not pointerSuspended then
            local section=selectedSection()
            if section.id==3 and self.osdSearch then
                local query=call(self.osdSearch,'GetText');query=type(query)=='string'and query or call(query,'ToString')
                query=type(query)=='string'and query:sub(1,160)or ''
                if query~=self.osdSearchText then self.osdSearchText=query;refresh()end
            end
            if section.id==3 and self.previewInput then
                local rawMouse=type(navigationState)=='table'and type(navigationState.mouse)=='boolean'
                local pressed=rawMouse and navigationState.mouse or not rawMouse and call(self.previewInput,'IsPressed')==true
                local edge=pressed and not self.previewPressed
                if rawMouse then
                    local previous=self.previewMouseSequence
                    if previous~=nil and navigationState.mouseSeq<previous then cancelPreviewDrag()end
                    edge=pressed and previous~=nil and navigationState.mouseSeq>previous
                    self.previewMouseSequence=navigationState.mouseSeq
                end
                local focusOK=not opts.navigationKeys or type(navigationState)=='table'
                if not focusOK then cancelPreviewDrag();self.previewMouseSequence=nil
                elseif edge and(rawMouse or call(self.previewInput,'IsHovered')==true)then
                    local x,y,width,height=previewPointer();local state=(opts.snapshot()or {}).osd
                    if x and (not self.previewLayout or self.previewLayout.width~=width or self.previewLayout.height~=height)then refresh()end
                    local id,box
                    if x then id,box=previewSelection(state,x,y,width,height)end
                    if id~=nil then
                        self:commitSliders();dispatch('osd',{action='selectItem',args={id=id}})
                        state=(opts.snapshot()or {}).osd;local item=state and state.items and state.items[id+1]
                        if not self.statusError and item then
                            local rendered=self.previewLayout and self.previewLayout.bounds[id+1]
                            local offsetX,offsetY=osdLayout.dragOffsets(state,id,x,y,rendered)
                            if box or offsetX then
                                self.previewDrag={id=id,x=item.x,y=item.y,size=item.size,startX=x,startY=y,offsetX=offsetX,offsetY=offsetY,
                                    resize=box~=nil,width=box and box.width,height=box and box.height,
                                    mouseSequence=navigationState and navigationState.mouseSeq,
                                    sourceSequence=navigationState and navigationState.sourceSequence,
                                    leaseUntil=navigationState and navigationState.leaseUntil,lastNavigationAt=now,
                                    lastWidth=width,lastHeight=height}
                                self.previewDraft=box and{id=id,size=item.size}or{id=id,x=item.x,y=item.y}
                                self.keyboardReserved=true;self.navigationPending=nil;refresh()
                            end
                        end
                    end
                elseif pressed and self.previewDrag then
                    local x,y,width,height=previewPointer();local drag=self.previewDrag
                    drag.lastX,drag.lastY,drag.lastWidth,drag.lastHeight=x,y,width,height
                    local moved=x and (math.abs(x-drag.startX)>.001 or math.abs(y-drag.startY)>.001)
                    local position=x and(moved or drag.moved)and previewDraftAt(drag,(opts.snapshot()or{}).osd,x,y)
                    if not x then cancelPreviewDrag('geometry_unavailable')
                    elseif position then
                        drag.moved=true
                        if position.size~=self.previewDraft.size or position.x~=self.previewDraft.x or position.y~=self.previewDraft.y then
                            self.previewDraft=position;refresh()
                        end
                    end
                elseif not pressed and self.previewPressed and self.previewDrag then
                    local drag=self.previewDrag;local x,y=previewPointer()
                    local moved=x and (math.abs(x-drag.startX)>.001 or math.abs(y-drag.startY)>.001)
                    local position=x and(moved or drag.moved)and previewDraftAt(drag,(opts.snapshot()or{}).osd,x,y)
                    cancelPreviewDrag()
                    if position then
                        if position.size and position.size~=drag.size then dispatch('osd',{action='item',args={id=drag.id,field='size',value=position.size}})
                        elseif not position.size and(math.abs(position.x-drag.x)>1e-6 or math.abs(position.y-drag.y)>1e-6)then dispatch('osd',{action='position',args=position})end
                    end
                    refresh()
                end
                self.previewPressed=pressed
            else cancelPreviewDrag();self.previewPressed=false;self.previewMouseSequence=nil end
            local liveSnapshot=opts.snapshot()or{}
            local liveSection=selectedSection(model.pages(liveSnapshot,opts.translate or language.translate))
            for i,r in ipairs(rowsFor(section))do
                local index=r.index or i
                local item=selectedSection().rows[index]
                if item and visible(r.root)and call(r.root,'IsHovered')==true and not r.hovered then self.row=index;self.nextRefresh=0 end
                r.hovered=item and visible(r.root)and call(r.root,'IsHovered')==true
                local liveItem=liveSection and liveSection.rows[index]
                local matches=liveItem and r.rowIdentity==rowIdentity(liveSection,liveItem,index,liveSnapshot)
                if item and item.kind=='slider'and not matches then
                    r.cancelledCapture=call(r.slider,'HasMouseCapture')==true or nil
                    r.pending=nil;r.sliderNumber=nil;r.dragging=false;self.nextRefresh=0
                end
                if r.cancelledCapture and call(r.slider,'HasMouseCapture')~=true then
                    r.cancelledCapture=nil;r.rowIdentity=nil;self.nextRefresh=0;matches=false
                end
                if item and visible(r.root)and item.kind=='slider'and matches and not r.cancelledCapture then
                    local captured=call(r.slider,'HasMouseCapture')==true
                    local number=r.slider:GetValue()
                    if type(number)=='number'and number==number and math.abs(number-(r.sliderNumber or number))>1e-5 then
                        r.sliderNumber=number;self.row=index
                        r.pending={item=item,number=number,after=now+.12,selectedID=liveSnapshot.osd and liveSnapshot.osd.selectedItemID or 0}
                        text(r.value,item.format(number));text(self.rowHelp,item.help or '')
                        if section.id==3 and index==5 then refresh()end
                    end
                    if r.pending and not captured and (r.dragging or now>=r.pending.after)then
                        local pending=r.pending;r.pending=nil
                        submitSlider(r,item,pending.number);refresh()
                    end
                    r.dragging=captured
                end
            end
            if not self.keyboardReserved and not capturing()and not editingNumber()then
                if keyPressed(pc,'Up')or keyPressed(pc,'Gamepad_DPad_Up')then selectVertical(-1)end
                if keyPressed(pc,'Down')or keyPressed(pc,'Gamepad_DPad_Down')then selectVertical(1)end
                local selected=selectedSection().rows[self.row]
                if keyPressed(pc,'Left')or keyPressed(pc,'Gamepad_DPad_Left')then
                    if selected and selected.kind=='binding'then executeMode(self.row)else executeRow(self.row,-1)end
                end
                if keyPressed(pc,'Right')or keyPressed(pc,'Gamepad_DPad_Right')then
                    if selected and selected.kind=='binding'then executeMode(self.row)else executeRow(self.row,1)end
                end
                if keyPressed(pc,'Enter')or keyPressed(pc,'Gamepad_FaceButton_Bottom')then executeRow(self.row,1)end
                if not capturing()then
                    if keyPressed(pc,'PageUp')then selectVertical(-1,6)end
                    if keyPressed(pc,'PageDown')then selectVertical(1,6)end
                    if keyPressed(pc,'Gamepad_LeftShoulder')then selectGroup((self.page-2)%#self.pages+1);self.nextRefresh=0 end
                    if keyPressed(pc,'Gamepad_RightShoulder')then selectGroup(self.page%#self.pages+1);self.nextRefresh=0 end
                end
            else
                if not capturing()and editingNumber()and keyPressed(pc,'Enter')then
                    if visible(self.osdX)and call(self.osdX,'HasKeyboardFocus')==true then coordinate('x')
                    elseif visible(self.osdY)and call(self.osdY,'HasKeyboardFocus')==true then coordinate('y')
                    else for _,r in ipairs(rowsFor())do if visible(r.number)and call(r.number,'HasKeyboardFocus')==true then executeRow(r.index);break end end end
                end
                -- Consume our own adapter edges during capture and its release
                -- frame; the helper observes hardware independently. A key
                -- assigned in the wizard cannot replay as PDA navigation.
                for _,key in ipairs({'Up','Down','Left','Right','Enter','PageUp','PageDown','Gamepad_DPad_Up','Gamepad_DPad_Down','Gamepad_DPad_Left','Gamepad_DPad_Right','Gamepad_FaceButton_Bottom','Gamepad_LeftShoulder','Gamepad_RightShoulder'})do keyPressed(pc,key)end
            end
            local offset=call(self.scroll,'GetScrollOffset')
            if now>=self.nextRefresh or type(offset)=='number'and offset~=self.rowScrollOffset then refresh();self.nextRefresh=now+.25 end
            settingsContext(true)
        end
        return true -- Every native PDA page pauses FPV, including map/notes.
    end
    function self:update(now,pc)
        -- The optional owner predicate reads Lua session state only. Missing
        -- or failed providers retain ordinary five-second character recovery.
        local suspendFallback=false
        if type(opts.inFlight)=='function'then
            local ok,value=pcall(opts.inFlight);suspendFallback=ok and value==true
        end
        if self.fallbackSuspended and not suspendFallback then
            self.idleUntil=nil;self.nextDiscovery=0
        end
        self.fallbackSuspended=suspendFallback
        -- The owner checks current player authority before calling us. Between
        -- bounded closed-screen probes, use only Lua state: no cached widget,
        -- manager, PC or graph is inspected on these idle EngineTicks.
        if self.idleUntil and now>=self.idleFrom and now<self.idleUntil
            and not self.active and not self.nativeOpen and not self.nativeBlocked
            and not self.selectRequested and not self.inject and #self.pending==0 then return false end
        self.idleUntil=nil
        local ok,result=pcall(update,now,pc,suspendFallback)
        if ok then
            if result==false and not self.active and not self.nativeOpen and not self.nativeBlocked
                and not self.selectRequested and not self.inject and #self.pending==0 then
                self.idleFrom=now;self.idleUntil=now+.1
            end
            return result
        end
        if not self.updateError then self.updateError=true;log('Panel update failed: '..tostring(result))end
        if not ensureContext(pc)or blockedByNativeBook()then return false end
        if self.view and not attachedIdentity()then abandon();return false end
        local id=call(self.view,'GetAddress')
        if id then self.rejected[id]=true end -- never rebuild an incompatible panel every tick.
        releaseInput();detach();return self.nativeOpen==true
    end
    function self:destroy()
        local fresh=contextSnapshot(self.pc)
        if not fresh or not self.ownerContext or fresh.key~=self.ownerContext.key or blockedByNativeBook()then
            self:invalidate('PDA owner disposed after context change')
            if observerTarget==self then observerTarget=nil end
            return
        end
        if self.view and not attachedIdentity()then abandon()end
        releaseInput();detach();self.pending={};self.candidates={}
        if observerTarget==self then observerTarget=nil end
    end
    return self
end
return M
