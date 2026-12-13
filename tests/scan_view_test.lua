-- Exercise the real rendering adapter with a restricted reflected UI model:
-- no native game object is a writable widget, and every UMG node has one tree.
local M=dofile('mod/Scripts/scan_view.lua')
local methods,serial,fixture={},0,nil
local fnameMeta={__eq=function(a,b)return a.value==b.value and a.number==b.number end}
local function object(n,class,owned)
    serial=serial+1
    return setmetatable({id=serial,name=n,class=class,owned=owned,children={},Font={Size=24}}, {__index=methods})
end
function methods:IsValid()return not self.dead end
function methods:GetAddress()return self.id end
function methods:GetFName()
    return setmetatable({value=self.name,number=self.instance or 0,ToString=function(value)
        if fixture then fixture.fnameStrings=(fixture.fnameStrings or 0)+1 end
        return value.value
    end},fnameMeta)
end
function methods:GetClass()return self.class end
function methods:GetSuperStruct()fixture.superReads=(fixture.superReads or 0)+1;return self.super end
function methods:GetFullName()return self.full end
function methods:IsAnyClass()return self.classObject==true end
function methods:GetOuter()return self.outer end
function methods:GetWorld()return self.world or self.owner and self.owner.world end
function methods:GetOwningPlayer()return self.owner end
function methods:GetViewportSize()return {X=3440,Y=1440}end
function methods:GetViewportScale()fixture.scaleReads=(fixture.scaleReads or 0)+1;return fixture.viewportScale or 1 end
function methods:GetDesiredSize()return {X=#(self.text or '')*self.Font.Size*.65,Y=self.Font.Size*(fixture.lineHeight or 4/3)}end
function methods:IsInViewport()return self.viewport==true end
function methods:IsA(path)
    fixture.stringTypeQueries=(fixture.stringTypeQueries or 0)+1
    -- Shipping UE4SS string IsA resolves the class through StaticFindObject.
    -- The real log already proved that native classes can be unavailable by
    -- this path even when an existing object's reflected UClass is valid.
    if fixture.nativeClassPathMiss then return false end
    return self.texture and path=='/Script/Engine.Texture2D'
end
local function writable(o)
    assert(o.owned,'Scanner must never write native game actors/UI')
    fixture.writes=fixture.writes+1
end
-- Bound below after writable is defined, so measurements never bypass the
-- same ownership assertion used by normal rendering setters.
function methods:ForceLayoutPrepass()writable(self);fixture.prepasses=(fixture.prepasses or 0)+1 end
function methods:SetRenderTransformPivot(v)writable(self);self.pivot=v end
function methods:SetRenderTransformAngle(v)writable(self);self.angle=v end
function methods:SetVisibility(v)
    writable(self);if fixture.failVisibility and self==fixture.host then error('visibility failure')end
    self.visibility=v
end
function methods:SetAnchors(v)
    writable(self);self.anchors=v;fixture.anchorWrites=fixture.anchorWrites+1
end
function methods:SetOffsets(v)writable(self);self.offsets=v;fixture.offsetWrites=(fixture.offsetWrites or 0)+1 end
function methods:SetPadding(v)writable(self);self.padding=v end
function methods:SetClipping(v)writable(self);self.clipping=v end
function methods:SetBrushColor(v)writable(self);self.color=v;fixture.tintWrites=fixture.tintWrites+1 end
function methods:SetJustification(v)writable(self);self.justification=v end
function methods:SetFont(v)writable(self);self.Font=v;fixture.fontWrites=(fixture.fontWrites or 0)+1 end
function methods:SetColorAndOpacity(v)writable(self);self.color=v end
function methods:SetText(v)writable(self);self.text=v;fixture.textWrites=fixture.textWrites+1 end
function methods:SetBrushFromTexture(v,match)
    writable(self);assert(v.texture and match==false);self.texture=v;fixture.textureWrites=fixture.textureWrites+1
end
function methods:AddToViewport(z)
    writable(self);assert(z==50 and self.WidgetTree.RootWidget,'Root must be privately initialized before attachment')
    self.viewport=true;fixture.viewportAdds=fixture.viewportAdds+1
end
function methods:RemoveFromParent()
    writable(self);if fixture.failRemove then error('detach failure')end
    self.viewport=false;fixture.removes=fixture.removes+1
end
function methods:AddChild(widget)
    writable(self);assert(widget.owned and widget.outer==fixture.tree)
    self.children[#self.children+1]=widget
    widget.Slot=object('Slot',fixture.meta,true);widget.Slot.outer=fixture.tree
    return widget.Slot
end
function methods:Create(pc,class,owner)
    assert(self==fixture.library and pc==fixture.pc and owner==pc and class==fixture.base)
    fixture.creates=fixture.creates+1
    if fixture.failFactory then error('factory unavailable')end
    local host=object('ZoneFPVScanner',class,true);host.owner=pc
    fixture.tree=object('PrivateWidgetTree',fixture.meta,true);host.WidgetTree=fixture.tree
    fixture.host=host
    return host
end
FText=function(s)return s end
FindAllOf=function()error('Scanner renderer must not globally enumerate UI or NPCs')end
FindFirstOf=FindAllOf
local function setup(warm)
    fixture={writes=0,anchorWrites=0,tintWrites=0,textWrites=0,textureWrites=0,viewportAdds=0,removes=0,creates=0,allocations=0,lookups=0}
    fixture.meta=object('Class');fixture.meta.class=fixture.meta
    fixture.world=object('GameWorld',fixture.meta)
    fixture.pc=object('PlayerController',fixture.meta);fixture.pc.world=fixture.world
    fixture.base=object('PageViewBase',fixture.meta);fixture.base.classObject=true;fixture.base.full='Class /Script/Stalker2:PageViewBase'
    fixture.classes={}
    for _,n in ipairs({'CanvasPanel','Border','TextBlock','Image'})do
        local class=object(n,fixture.meta);class.classObject=true;class.full='Class /Script/UMG:'..n
        fixture.classes[n]=class
    end
    fixture.library=object('Default__WidgetBlueprintLibrary',fixture.meta)
    fixture.layout=object('Default__WidgetLayoutLibrary',fixture.meta)
    fixture.library.full='WidgetBlueprintLibrary /Script/UMG:Default__WidgetBlueprintLibrary'
    fixture.layout.full='WidgetLayoutLibrary /Script/UMG.Default__WidgetLayoutLibrary'
    fixture.textureClass=object('Texture2D',fixture.meta);fixture.textureClass.classObject=true;fixture.textureClass.full='Class /Script/Engine:Texture2D'
    fixture.texture=object('PrivateAtlas',fixture.textureClass);fixture.texture.texture=true
    fixture.texture.full='Texture2D /Engine/Transient.PrivateAtlas'
    local s={pc=fixture.pc,world=fixture.world,key='fixture epoch'};s.ownerContext=s
    fixture.renderLibrary=object('Default__KismetRenderingLibrary',fixture.meta)
    fixture.renderLibrary.full='KismetRenderingLibrary /Script/Engine.Default__KismetRenderingLibrary'
    fixture.importFn=object('ImportFileAsTexture2D',fixture.meta)
    function fixture.importFn:type()return 'UFunction'end
    setmetatable(fixture.importFn,{__index=methods,__call=function(_,owner,context,path)
        assert(owner==fixture.renderLibrary and context==s.pc,'Importer must receive its CDO and fresh current controller')
        assert(path=='scanner-fixture/icons/binoculars/faction_atlas.png','Importer must use the fixed installed atlas path')
        fixture.imports=(fixture.imports or 0)+1
        if fixture.importPolicy then return fixture.importPolicy(path)end
        return fixture.texture
    end})
    fixture.renderLibrary.ImportFileAsTexture2D=fixture.importFn
    StaticFindObject=function(path)
        fixture.lookups=fixture.lookups+1
        if path:match('[/.:]CanvasPanel$')or path:match('[/.:]Border$')or path:match('[/.:]TextBlock$')
            or path:match('[/.:]Image$')or path:match('[/.:]PageViewBase$')then
            fixture.nativeClassQueries=(fixture.nativeClassQueries or 0)+1
        end
        if not fixture.classesUnavailable and path==(fixture.dotOnly and '/Script/Stalker2.PageViewBase'or '/Script/Stalker2:PageViewBase')then return fixture.base end
        if path=='/Script/UMG:Default__WidgetBlueprintLibrary'then return fixture.library end
        if path=='/Script/UMG.Default__WidgetLayoutLibrary'then return fixture.layout end
        if path=='/Script/Engine.Default__KismetRenderingLibrary'then return fixture.renderLibrary end
        local class=path:match(fixture.dotOnly and '^/Script/UMG%.(.+)$'or '^/Script/UMG:(.+)$')
        if class and not fixture.classesUnavailable then return fixture.classes[class]end
        assert(not path:find('/Game/',1,true),'Atlas renderer must never discover cooked faction textures')
    end
    LoadAsset=function(path)
        fixture.assetLoads=fixture.assetLoads or {};fixture.assetLoads[#fixture.assetLoads+1]=path
        error('Atlas renderer must never enter cooked LoadAsset')
    end
    StaticConstructObject=function(class,outer)
        assert(outer==fixture.tree and class.classObject and class~=fixture.base)
        fixture.allocations=fixture.allocations+1
        local o=object('Own'..class.name..fixture.allocations,class,true);o.outer=outer
        return o
    end
    local logs={}
    local view=M.new(function(v)logs[#logs+1]=v end,function(context)return context==s and fixture.pc.world==s.world end,'scanner-fixture/')
    if warm~=false then assert(view:prewarm(s,0),'fixed atlas must be admitted while idle')end
    return view,s,logs
end
local function marker(x,faction)
    return {type=1,x=x or .5,y=.5,width=.1,height=.2,distance=43.2,relation=0,faction=faction or 1}
end
-- Replay the observed combat-profile rejection at the actual Windows file
-- boundary. A verified metadata response must still reach the real UMG
-- adapter's texture brush; no synthesized faction may fill a rejected row.
do
    local bridge=dofile(arg[1]or 'mod/Scripts/native_bridge.lua')
    local overlay=dofile('mod/Scripts/scan_overlay.lua')
    local root='build/scanner-metadata-pipeline-'
    local control,status,combat=root..'native-metadata-control.txt',root..'native-metadata-status.txt',root..'native-combat-status.txt'
    local function write(path,text)
        local f=assert(io.open(path,'wb'));assert(f:write(text));assert(f:close())
    end
    local function read(path)
        local f=assert(io.open(path,'rb'));local value=f:read('*a');assert(f:close());return value
    end
    write(combat,'ZFPVN7 0 0 0 0 0 0 0 2\n')
    write(status,'ZFPVM7 1 1 1 0\n200000 0 1 472\n') -- stale process response
    local combatLoads,queries,mode=0,0,'known'
    local client=bridge.new(root,function(path,export)
        assert(path==root..'ZoneFPVNative.dll')
        if export:match('^zonefpv_combat_')then
            combatLoads=combatLoads+1
            return function()write(combat,'ZFPVN7 0 0 0 0 0 0 0 2\n')end
        end
        assert(export=='zonefpv_metadata_query')
        return function()
            queries=queries+1
            local previous=io.open(status,'rb');if previous then previous:close();error('stale metadata status was not removed')end
            local token=assert(read(control):match('^ZFPVM7 (%d+) 100000 1\n200000\n$'))
            local row=mode=='known'and '200000 0 2 471 472\n'or mode=='mutant'and '200000 2 2 473 472\n'or
                mode=='unknown'and '200000 2 1 474\n'or '200000 0 1 0\n'
            write(status,'ZFPVM7 1 '..token..' 1 0\n'..row)
        end
    end)
    local pawn={IsValid=function()return true end,GetAddress=function()return 0x100000 end}
    local npc={IsValid=function()return true end,GetAddress=function()return 0x200000 end}
    local records,reason=client:metadata(pawn,{npc})
    assert(records,'independent scanner metadata was blocked by combat profile: '..tostring(reason))
    assert(combatLoads==0 and not client.opened and read(combat)=='ZFPVN7 0 0 0 0 0 0 0 2\n',
        'passive scanner metadata must not load combat hooks or rewrite their rejected profile status')
    local rendered,currentSession=setup()
    local previousName=FName
    local indices,nextIndex={Bandits=472,Mutant=473},1000
    FName=function(value)
        if not indices[value]then nextIndex=nextIndex+1;indices[value]=nextIndex end
        return {GetComparisonIndex=function()return indices[value]end}
    end
    overlay.nativeBridge={new=function(path)assert(path==root);return client end}
    overlay.view={new=function()return rendered end}
    overlay.targets={markerCurrent=function()return true end}
    overlay.projection={new=function(_,project)return project end}
    currentSession.pawn=pawn;currentSession.flight={p={x=0,y=0,z=0}}
    local position={X=500,Y=500,Z=50}
    npc.K2_GetActorLocation=function()return position end
    currentSession.pc.ProjectWorldLocationToScreen=function(_,p,out)
        out.X=p.X/1000*3440;out.Y=p.Y/1000*1440;return true
    end
    currentSession.worldExperiments={markers={{actor=npc,type=1,actorPosition=position,
        position=position,extent={X=50,Y=100,Z=20}}}}
    local publish=overlay.new(root,{}, {})
    FName=previousName
    local function update(now)
        publish(now,currentSession)
        return rendered.pool[1]
    end
    local item=update(0)
    assert(item.iconClip.visibility==3 and item.icon.texture==fixture.texture and item.label.text=='7 m',
        'native row must pass production overlay FName mapping and reach the owned native Texture2D Image brush')
    mode='mutant';item=update(.2)
    assert(item.iconClip.visibility==1,'explicit Mutant NULL must stop a mapped parent icon')
    mode='unknown';item=update(.4)
    assert(item.iconClip.visibility==1,'unknown native faction has no invented insignia')
    mode='malformed';item=update(.6)
    assert(item.iconClip.visibility==1 and item.label.text=='7 m','malformed native faction cannot revive a previous badge')
    assert(queries==5 and combatLoads==0)
    rendered:destroy(currentSession)
    for _,path in ipairs({control,status,combat,root..'scan-frame-a.txt',root..'scan-frame-b.txt'})do assert(os.remove(path))end
    print('PASS offline scanner metadata: real Windows request/status reopen -> production overlay FName parent map -> owned visible UMG texture brush; combat profile rejected; Mutant/unknown/malformed remain iconless')
end

do
    local cold,s=setup()
    local crowd={};for i=1,16 do crowd[i]=marker(.4+i*.001)end
    assert(cold:update(s,crowd,3440,1440))
    assert(#cold.pool==1,'Cold scanner must construct only one complete16-widget marker per frame')
    local allocated=fixture.allocations
    assert(cold:update(s,crowd,3440,1440)and #cold.pool==2)
    assert(fixture.allocations-allocated==16,'An already attached scanner must not stack two new marker trees in one frame')
    local classQueries=fixture.nativeClassQueries
    local host=fixture.host
    assert(not cold:update(nil,{},3440,1440,s))
    assert(cold:update(s,{marker()},3440,1440)and #cold.pool==2 and fixture.creates==1 and fixture.host==host)
    assert(fixture.nativeClassQueries==classQueries,'Same-owner re-entry reuses its private native tree without repeating global class discovery')
    cold:abandon()
    assert(cold:prewarm(s,1),'A retired atlas is prepared again only while idle')
    assert(cold:update(s,{marker()},3440,1440))
    assert(fixture.nativeClassQueries>classQueries,'Epoch abandonment drops class wrappers before another flight')
    cold:destroy(s)
end
do
    local cached,s=setup()
    assert(cached:update(s,{marker()},3440,1440))
    assert(cached:retire(s))
    local allocated=fixture.allocations
    fixture.classes.CanvasPanel.full='Class /Script/Foreign.CanvasPanel'
    assert(not cached:prewarm(s,1),'Idle construction must reject a cached class with a changed exact identity')
    assert(not cached:update(s,{marker()},3440,1440))
    assert(fixture.allocations==allocated and #cached.pool==0,'Cached native classes must reprove exact type/path before any new construction')
    cached:abandon()
end
local view,s,logs=setup()
assert(view:update(s,{marker()},3440,1440))
assert(fixture.creates==1 and fixture.viewportAdds==1 and #view.pool==1)
assert(fixture.host.visibility==3 and fixture.host.bShouldBindWidgetInputs==false and fixture.host.bShoudIgnoreInputOnPouse==false)
assert(view.pool[1].panel.visibility==3 and #view.pool[1].lines==12)
assert(view.pool[1].iconClip.visibility==3 and view.pool[1].label.text=='43 m')
local function srgb(channel)return channel<=.0031308 and channel*12.92 or 1.055*channel^(1/2.4)-.055 end
local red=view.pool[1].lines[1].color
assert(math.abs(srgb(red.R)*255-239)<1e-10 and math.abs(srgb(red.G)*255-70)<1e-10 and math.abs(srgb(red.B)*255-78)<1e-10,'UMG linear colour must reproduce the original red, not the pink caused by treating sRGB bytes as linear')
local a,t,text,lookups,alloc=fixture.anchorWrites,fixture.tintWrites,fixture.textWrites,fixture.lookups,fixture.allocations
for i=1,144 do
    local x=.5+.2*math.sin(i)
    assert(view:update(s,{marker(x)},3440,1440))
    local slot=view.pool[1].slot
    assert(math.abs(slot.anchors.Minimum.X-(x-.05))<1e-12,'Every game camera frame writes the exact current rectangle without temporal filtering')
end
assert(fixture.anchorWrites-a==144,'Exactly one root rectangle update per target/frame; corner geometry is static')
assert(fixture.tintWrites==t and fixture.textWrites==text and fixture.lookups==lookups and fixture.allocations==alloc,'No repeated styles, text, texture searches or widget construction')
assert(#logs==4 and logs[1]:find('Scanner renderer bindings:',1,true)and logs[2]:find('Scanner renderer: game-frame UMG',1,true)
    and logs[3]:find('Scanner faction atlas ready:',1,true)and logs[4]:find('Scanner pixel style:',1,true))
assert(view:update(s,{marker(.6,3)},3440,1440))
assert(view.pool[1].label.text=='43 m'and view.pool[1].iconClip.visibility==3,'The shared atlas supplies Duty without another import')
assert(view:update(s,{},3440,1440)and fixture.host.visibility==1)
assert(view:update(s,{marker()},3440,1440)and fixture.host.visibility==3)
s.inputPaused=true;assert(view:update(s,{marker()},3440,1440)and fixture.host.visibility==1)
s.inputPaused=false;s.radio={lost=true};assert(view:update(s,{marker()},3440,1440)and fixture.host.visibility==1)
s.radio.lost=false
local many={};for i=1,64 do many[i]=marker(.4+i*.001)end
for i=1,20 do assert(view:update(s,many,3440,1440));assert(#view.pool<=16)end
assert(#view.pool==16 and fixture.creates==1,'Marker pool is bounded and reused')
assert(view:update(s,{marker()},3440,1440))
for i=2,16 do assert(view.pool[i].panel.visibility==1)end
assert(not view:update(nil,{},3440,1440,s)and fixture.removes==0 and #view.pool==16 and fixture.host.visibility==1,
    'Ordinary FPV exit hides and preserves its qualified atlas tree')
assert(view:retire(s)and fixture.removes==1 and #view.pool==0,'Explicit qualified retirement removes the private viewport')
view:destroy(s);assert(fixture.removes==1)

view,s,logs=setup();fixture.nativeClassPathMiss=true
assert(view:update(s,{marker()},3440,1440))
assert(view.pool[1].iconClip.visibility==3 and view.pool[1].icon.texture==fixture.texture,
    'A loaded native Texture2D must reach the icon even when the shipping string-IsA class lookup cannot resolve it')
assert(not fixture.stringTypeQueries,'Loaded texture validation must use its reflected exact UClass, not repeat the failed native class lookup')
view:destroy(s)

view,s,logs=setup(false);fixture.nativeClassPathMiss=true
fixture.textureClass.full='Object /Script/Engine.Texture2D'
assert(view:prewarm(s,0)and view:update(s,{marker()},3440,1440)and view.pool[1].iconClip.visibility==3,'The dot identity and shipping Object-labelled UClass wrapper are accepted too')
assert(view.assetHolders.atlas.texture==fixture.texture,'The accepted exact texture type is retained by an owned brush')
view:destroy(s)

view,s=setup(false);fixture.nativeClassPathMiss=true
local textureSubclass=object('StreamingTexture',fixture.meta);textureSubclass.classObject=true
textureSubclass.full='Class /Game/Textures.StreamingTexture';textureSubclass.super=fixture.textureClass
fixture.texture.class=textureSubclass
assert(view:prewarm(s,0)and view:update(s,{marker()},3440,1440)and view.pool[1].iconClip.visibility==3,'A genuine texture subclass retains its proven native Texture2D base')
view:destroy(s)

for _,falseClass in ipairs({'/Script/AnotherPlugin.Texture2D','/Script/CoreUObject.Package'})do
    view,s,logs=setup(false);fixture.nativeClassPathMiss=true
    fixture.textureClass.full='Class '..falseClass
    assert(not view:prewarm(s,0))
    for _=1,601 do assert(not view:update(s,{marker()},3440,1440))end
    assert(#view.pool==0 and not view.assetHolders.atlas and not view.shown,'A valid wrong-type UObject never becomes a texture brush')
    assert(logs[3]:find('returned_class=Class '..falseClass,1,true),'Rejection diagnostics expose the actual asset class instead of a userdata pointer')
    assert(fixture.imports==1,'Wrong-type imported assets are never retried by active frames')
    view:destroy(s)
end

view,s=setup(false);fixture.nativeClassPathMiss=true
fixture.textureClass.classObject=false
assert(not view:prewarm(s,0))
for _=1,601 do assert(not view:update(s,{marker()},3440,1440))end
assert(#view.pool==0 and not view.shown,'A matching class path without a real UClass cannot grant texture authority')
view:destroy(s)

-- Real UE4SS FText is callable userdata, rather than a Lua/C function. Keep
-- both table adapters and the actual userdata shape covered, including opaque
-- metatables: capability is the protected call, not metatable introspection.
local previousText=FText
local textCalls=0
FText=setmetatable({}, {__call=function(_,value)textCalls=textCalls+1;return value end,__metatable='protected constructor'})
view,s,logs=setup()
assert(type(FText)=='table'and view:update(s,{marker()},3440,1440))
assert(textCalls==2 and logs[1]:find('FText=table',1,true),'Callable table performs one probe and one initial label construction')
for i=1,100 do assert(view:update(s,{marker(.5+i*.0001)},3440,1440))end
assert(textCalls==2,'The constructor capability probe is not repeated per frame')
view:destroy(s);FText=previousText

local textUserdata=assert(io.tmpfile())
local userdataMeta=debug.getmetatable(textUserdata)
textCalls=0
debug.setmetatable(textUserdata,{__call=function(_,value)textCalls=textCalls+1;return value end,__metatable='protected constructor'})
FText=textUserdata
local userdataOK,userdataError=xpcall(function()
    assert(type(FText)=='userdata')
    view,s,logs=setup()
    assert(view:update(s,{marker()},3440,1440)and fixture.viewportAdds==1,'Actual callable userdata enters the game renderer')
    assert(textCalls==2 and logs[1]:find('FText=userdata',1,true))
    view:destroy(s)
end,debug.traceback)
FText=previousText;debug.setmetatable(textUserdata,userdataMeta);textUserdata:close()
assert(userdataOK,userdataError)

FText={}
view,s,logs=setup(false)
assert(not view:update(s,{marker(.5,0)},3440,1440)and fixture.creates==0,'Non-callable text binding fails before native UI allocation')
assert(#logs==2 and logs[2]:find('Game-frame scanner unavailable; desktop fallback:',1,true),'Constructor failure reports the actual cause instead of silently returning')
for _=1,1000 do assert(not view:update(s,{marker(.5,0)},3440,1440))end
assert(#logs==2 and fixture.creates==0,'Unavailable constructor diagnostics and retries are bounded')
FText=previousText

view,s=setup(false);fixture.dotOnly=true
assert(view:update(s,{marker(.5,0)},3440,1440),'Dot-only reflected lookup accepts the exact colon-form class identity returned by UE4SS')
view:destroy(s)

-- Runtime class resolution mirrors the shipping UE4SS log: library CDOs
-- resolve by path, while primitive/page classes come from existing widgets.
local previousFirst=FindFirstOf
view,s,logs=setup(false);fixture.classesUnavailable=true
local firstLookups,instances=0,{}
for _,kind in ipairs({'CanvasPanel','Border','TextBlock','Image','PageViewBase'})do
    local native=kind=='PageViewBase'and fixture.base or fixture.classes[kind]
    local cooked=object('Cooked'..kind,fixture.meta);cooked.classObject=true;cooked.full='Class /Game/Existing.Cooked'..kind;cooked.super=native
    instances[kind]=object('ExistingNativeUI'..kind,cooked)
end
FindFirstOf=function(kind)
    assert(instances[kind],'Only a known primitive/page may be queried, never arbitrary Class or world actors')
    firstLookups=firstLookups+1;return instances[kind]
end
assert(view:update(s,{marker(.5,0)},3440,1440)and fixture.viewportAdds==1,'Existing instance UClasses initialize the real scanner when direct native lookup fails')
assert(firstLookups==5 and fixture.superReads==5 and #logs==8)
for i=1,144 do assert(view:update(s,{marker(.5+i*.0001,0)},3440,1440))end
assert(firstLookups==5 and fixture.superReads==5,'Cold class lookups and superclass reads never repeat per frame')
for _,nativeWidget in pairs(instances)do assert(not nativeWidget.owned and #nativeWidget.children==0 and not nativeWidget.visibility,'Existing game widgets remain read-only')end
view:destroy(s)

view,s,logs=setup(false);fixture.classesUnavailable=true
local foreign=object('PluginCanvas',fixture.meta);foreign.classObject=true;foreign.full='Class /Script/AnotherPlugin.CanvasPanel'
firstLookups=0
FindFirstOf=function(kind)assert(kind=='CanvasPanel');firstLookups=firstLookups+1;return object('ForeignUI',foreign)end
assert(not view:update(s,{marker(.5,0)},3440,1440)and fixture.creates==0,'A matching short name from another package never grants construction authority')
for _=1,1000 do assert(not view:update(s,{marker(.5,0)},3440,1440))end
assert(firstLookups==1 and #logs==2,'Unavailable exact classes are diagnosed and latched without recurring global lookups')

view,s=setup(false);fixture.classesUnavailable=true
local chain=fixture.classes.CanvasPanel
for i=1,17 do
    local subclass=object('CookedLevel'..i,fixture.meta);subclass.classObject=true;subclass.full='Class /Game/Existing.CookedLevel'..i;subclass.super=chain;chain=subclass
end
FindFirstOf=function(kind)assert(kind=='CanvasPanel');return object('DeepNativeUI',chain)end
assert(not view:update(s,{marker(.5,0)},3440,1440)and fixture.superReads==16 and fixture.creates==0,'Superclass validation has a hard sixteen-read bound')
FindFirstOf=previousFirst

view,s=setup(false);fixture.failFactory=true
assert(not view:update(s,{marker(.5,0)},3440,1440));assert(fixture.creates==1)
for _=1,1000 do assert(not view:update(s,{marker(.5,0)},3440,1440))end
assert(fixture.creates==1,'Failed UI allocation is latched for the session')

view,s=setup();assert(view:update(s,{marker()},3440,1440))
local writes=fixture.writes
fixture.pc.name='RecycledController'
assert(not view:update(s,{marker()},3440,1440)and fixture.removes==0 and #view.pool==0,'A changed current PC revokes authority before any retained private-host query')
local afterCleanup=fixture.writes
view:destroy(s);assert(fixture.writes==afterCleanup,'Private host cleanup is idempotent')

view,s=setup();assert(view:update(s,{marker()},3440,1440))
fixture.pc.world=object('NextWorld',fixture.meta)
assert(not view:update(s,{marker()},3440,1440)and fixture.removes==0 and #view.pool==0,'World travel abandons retained native wrappers before querying a departed viewport')

view,s=setup();assert(view:update(s,{marker()},3440,1440))
fixture.host.name='RecycledNativeWidget';writes=fixture.writes
assert(not view:update(s,{marker()},3440,1440)and fixture.writes==writes,'Recycled host identity revokes cleanup authority as well as rendering')

view,s=setup();assert(view:update(s,{marker()},3440,1440))
fixture.host.WidgetTree=object('ReplacementNativeTree',fixture.meta)
writes=fixture.writes
assert(not view:update(s,{marker()},3440,1440)and fixture.writes==writes,'A replaced tree cannot receive writes')

view,s=setup();assert(view:update(s,{marker()},3440,1440))
fixture.host.owner=object('OtherPlayer',fixture.meta);writes=fixture.writes
assert(not view:update(s,{marker()},3440,1440)and fixture.writes==writes,'An altered owning-player binding revokes private cleanup authority')

view,s,logs=setup();assert(view:update(s,{marker()},3440,1440))
fixture.failRemove=true;view:destroy(s)
assert(fixture.host.visibility==1 and view.cleanupPending and #view.pool==1 and #logs>=2,
    'Failed detach hides and retains the qualified private atlas tree for retry')
fixture.failRemove=false
view:update(nil,{},3440,1440,s)
assert(not view.cleanupPending and fixture.removes==1 and #view.pool==0,'A later qualified update detaches the retained hidden tree')

view,s,logs=setup();assert(view:update(s,{marker()},3440,1440))
fixture.failRemove=true;fixture.failVisibility=true;view:destroy(s)
assert(view.cleanupPending and #view.pool==1 and fixture.host.viewport,'If both cleanup calls fail the still-visible private host retains its ownership references')
fixture.failRemove=false;fixture.failVisibility=false
view:update(nil,{},3440,1440,s)
assert(not view.cleanupPending and fixture.removes==1 and #view.pool==0,'Retained cleanup can complete on a later update')

view,s=setup();assert(view:update(s,{marker()},3440,1440))
fixture.host.viewport=false;writes=fixture.writes
assert(not view:update(s,{marker()},3440,1440)and fixture.removes==1,'A detached still-private viewport host is safely cleaned up')

-- Compare actual UMG offsets after DPI scaling with the former GDI pixel
-- contract. A fixed twelve-logical-pixel arm and an unscaled font fail these
-- cases, as does passing the old sRGB bytes directly into linear UMG colour.
for _,screen in ipairs({{1920,1080,1},{3440,1440,1.5},{3840,2160,2},{1280,720,.75}})do
    local width,height,scale=table.unpack(screen)
    view,s=setup();fixture.viewportScale=scale
    local m=marker();assert(view:update(s,{m},width,height))
    local item=view.pool[1]
    local half=math.min(math.max(2,math.floor(m.width*width/2+.5)),math.max(2,math.floor(m.height*height/2+.5)))
    local oldCorner=math.min(half,math.max(3,math.min(14,math.floor(half/5))))
    local oldRound=math.min(4,math.floor(oldCorner/2))
    local oldThickness=math.max(2,math.min(3,math.floor(height/550)))
    local arms=item.corners[1].arms
    assert(math.abs(arms[1].offsets.Right*scale-(oldCorner-oldRound))<1e-10)
    assert(math.abs(arms[2].offsets.Right*scale-oldRound*math.sqrt(2))<1e-10)
    assert(math.abs(arms[3].offsets.Right*scale-oldThickness)<1e-10)
    local labelHeight=math.max(12,math.min(20,math.floor(height/75)))
    local renderedHeight=item.label.Font.Size*(4/3)*scale
    assert(math.abs(renderedHeight-labelHeight)<=scale*2/3+.01,'Font points must yield the compact physical pixel height at '..scale..' DPI')
    assert(math.abs(item.iconSlot.offsets.Right*scale-math.max(16,math.min(32,math.floor(height/45))))<1e-10)
    assert(item.label.text=='43 m')
    local offsets,fonts,probes=fixture.offsetWrites,fixture.fontWrites,fixture.prepasses
    for i=1,144 do assert(view:update(s,{marker(.5+.1*math.sin(i))},width,height))end
    assert(fixture.offsetWrites==offsets and fixture.fontWrites==fonts and fixture.prepasses==probes,'Camera rotation/translation never rewrites cached corner, font or label geometry')
    local distant=marker();distant.width=.005;distant.height=.015
    assert(view:update(s,{distant},width,height))
    local farHalf=math.min(math.max(2,math.floor(distant.width*width/2+.5)),math.max(2,math.floor(distant.height*height/2+.5)))
    local farCorner=math.min(farHalf,math.max(3,math.min(14,math.floor(farHalf/5))))
    local farRound=math.min(4,math.floor(farCorner/2))
    assert(math.abs(item.corners[1].arms[1].offsets.Right*scale-(farCorner-farRound))<1e-10,'Distant NPCs keep short proportional corner arms')
    view:destroy(s)
end

if os.getenv('ZONEFPV_SCAN_VIEW_TEST_FOCUS')~='soft-first'then do
    local stable,currentSession=setup();assert(stable:update(currentSession,{marker()},3440,1440))
    local conversions=fixture.fnameStrings or 0
    for frame=1,144 do assert(stable:update(currentSession,{marker(.5+frame*.00001)},3440,1440))end
    assert((fixture.fnameStrings or 0)==conversions,'per-frame owner proofs compare copied FName values without native string conversion')
    print('TRACE scanner copied FName guards:144updates additional owner ToString=0; address/class/name+instance proof retained')
    fixture.pc.instance=1
    assert(not stable:update(currentSession,{marker()},3440,1440)and fixture.removes==0 and #stable.pool==0,
        'same controller address and base name with another FName instance revokes rendering')
    stable:destroy(currentSession)
end end

view,s=setup();fixture.viewportScale=1.25;fixture.lineHeight=2
assert(view:update(s,{marker()},3440,1440))
assert(fixture.prepasses==1 and fixture.fontWrites==2,'One measurement and at most one correction account for actual font line metrics')
assert(math.abs(view.pool[1].label.Font.Size*2*1.25-19)<=1.25)
view:destroy(s)

-- The fixed private PNG is imported through the exact reflected RenderingLibrary
-- UFunction ABI only while idle. All faction cells share one engine-held brush.
if os.getenv('ZONEFPV_SCAN_VIEW_TEST_FOCUS')~='fname'then do
    local atlas,currentSession=setup(false)
    assert(atlas:prewarm(currentSession,0)and fixture.creates==1 and fixture.host.visibility==1)
    assert(fixture.imports==1 and not fixture.assetLoads,'Prelaunch performs one PNG import and no cooked asset load')
    assert(atlas.assetHolders.atlas.texture==fixture.texture and atlas.assetHolders.atlas.visibility==1,
        'The hidden owned brush roots the exact imported transient Texture2D')
    local rows={};for faction=1,14 do rows[faction]=marker(.5,faction)end
    for _=1,14 do assert(atlas:update(currentSession,rows,3440,1440))end
    assert(#atlas.pool==14)
    for faction,item in ipairs(atlas.pool)do
        assert(item.icon.texture==fixture.texture and item.iconClip.visibility==3 and item.iconClip.clipping==1)
        local cell=item.iconImageSlot.offsets
        assert(cell.Left==-(faction-1)*32 and cell.Right==448 and cell.Bottom==32,
            'Every faction selects its exact cell through the actual clipped atlas image')
        assert(item.label.text=='43 m')
    end
    local textureWrites,allocated=fixture.textureWrites,fixture.allocations
    for _=1,144 do assert(atlas:update(currentSession,rows,3440,1440))end
    assert(fixture.imports==1 and not fixture.assetLoads and fixture.textureWrites==textureWrites and fixture.allocations==allocated,
        'Active rendering imports no textures and reuses all native brushes and widgets')
    local noFaction=marker();noFaction.faction=0
    assert(atlas:update(currentSession,{noFaction},3440,1440))
    local brushRoots={}
    local function collectBrushes(widget)
        if type(widget.texture)=='table'then brushRoots[widget.texture]=true end
        for _,child in ipairs(widget.children)do collectBrushes(child)end
    end
    collectBrushes(fixture.tree.RootWidget)
    assert(brushRoots[fixture.texture]and atlas.assetHolders.atlas.texture==fixture.texture,
        'An unused faction cannot release the atlas engine-resource reference')
    print('TRACE private scanner atlas: admitted PNG imports=1; cooked loads=0;14 clipped cells; hidden GC brush held through144updates')
    atlas:destroy(currentSession)
end end

for _,fault in ipairs({'before_import','after_import'})do
    local guarded,currentSession=setup(false)
    if fault=='before_import'then
        -- Lookup itself is a native boundary: a newly retired owner must not
        -- proceed into its previously retrieved importer.
        local previousFind=StaticFindObject
        StaticFindObject=function(path)
            local value=previousFind(path)
            if path=='/Script/Engine.Default__KismetRenderingLibrary'then guarded:abandon()end
            return value
        end
    else
        fixture.importPolicy=function()guarded:abandon();return fixture.texture end
    end
    assert(not guarded:prewarm(currentSession,0),'Retired idle acquisition cannot retain an import result')
    assert((fixture.imports or 0)==(fault=='before_import'and 0 or 1),'Only an entered native PNG import counts as an attempt')
    assert(not guarded.assetHolders.atlas and #guarded.pool==0 and fixture.removes==0,
        'Retirement crosses no further retained widget boundary')
    guarded:destroy(currentSession)
end

view,s=setup(false)
fixture.importPolicy=function()
    if fixture.imports==1 then return nil end
    return fixture.texture
end
assert(not view:prewarm(s,0)and fixture.imports==1)
assert(not view:prewarm(s,.1)and fixture.imports==1,'Idle import cooldown prevents an immediate retry')
assert(view:prewarm(s,2)and fixture.imports==2,'A later admitted prelaunch step can recover the fixed PNG')
assert(view:update(s,{marker()},3440,1440)and view.pool[1].iconClip.visibility==3)
for _=1,300 do assert(view:update(s,{marker()},3440,1440))end
assert(fixture.imports==2 and not fixture.assetLoads,'Active frames never retry a missing or ready texture')
view:destroy(s)

view,s,logs=setup(false)
fixture.importPolicy=function()return nil end
for i=0,199 do assert(not view:prewarm(s,i))end
assert(fixture.imports==3,'The fixed optional PNG stops after three actual idle attempts')
local diagnosticCount=#logs
for _=1,1200 do assert(not view:update(s,{marker()},3440,1440))end
assert(fixture.imports==3 and not fixture.assetLoads and #logs==diagnosticCount+1,
    'Flight adds one bounded desktop-faction disposition and no missing-icon retry loop')
assert(#view.pool==0 and not view.shown and fixture.host.visibility==1,'Missing atlas leaves valid faction rows to the existing mask renderer')
view:destroy(s)

view,s=setup(false);local bad=marker();bad.x=0/0
assert(not view:update(s,{bad},3440,1440)and fixture.creates==0,'Invalid/unbounded geometry never constructs UI')
StaticConstructObject=nil
logs={};view=M.new(function(line)logs[#logs+1]=line end)
assert(not view:update(s,{marker()},3440,1440),'Non-game consumers retain desktop protocol fallback')
assert(#logs==1 and logs[1]:find('missing constructor binding',1,true)and logs[1]:find('StaticConstructObject=nil',1,true),'Missing UI APIs have an explicit diagnostic')

-- Actual producer + actual UMG renderer: every camera-frame rectangle reaches
-- the game tree, while the desktop protocol carries only a slow empty lease.
local Overlay=dofile('mod/Scripts/scan_overlay.lua')
Overlay.nativeBridge=nil
Overlay.projection={new=function(_,native)return native end}
Overlay.targets={markerCurrent=function(_,m)return m.actor:IsValid()end}
view,s=setup()
local integrated
Overlay.view={new=function(log)integrated=M.new(log);return integrated end}
local actor=object('NPC',fixture.meta)
actor.position={X=500,Y=500,Z=50}
function actor:K2_GetActorLocation()return self.position end
function fixture.pc:ProjectWorldLocationToScreen(p,out,relative)
    assert(relative==true);out.X=p.X/1000*3440;out.Y=p.Y/1000*1440;return p.Z>0
end
s.flight={p={x=0,y=0,z=0}}
s.worldExperiments={markers={{actor=actor,type=1,actorPosition={X=500,Y=500,Z=50},
    position={X=500,Y=500,Z=50},extent={X=50,Y=100,Z=30}}}}
local previousOpen=io.open
local publications={}
io.open=function(path,mode)
    if mode=='r'then return nil end
    assert(mode=='w'and path:match('^native%-scanner%-fixture/scan%-frame%-[ab]%.txt$'))
    local chunks={};local file={}
    function file:write(...)
        for i=1,select('#',...)do chunks[#chunks+1]=tostring(select(i,...))end
        return self
    end
    function file:close()publications[#publications+1]=table.concat(chunks);return true end
    return file
end
local ok,err=xpcall(function()
    local writer,abandonPublisher=Overlay.new('native-scanner-fixture/',{}, {})
    for i=0,143 do
        actor.position.X=500+100*math.sin(i)
        writer(i/144,s)
        local rootSlot=integrated.pool[1].slot
        local expected=(actor.position.X-50)/1000
        assert(math.abs(rootSlot.anchors.Minimum.X-expected)<1e-12,'Producer and game tree share this frame, without any file poll or WM_PAINT')
    end
    assert(#publications>=9 and #publications<=11,'Only a 10 Hz empty heartbeat remains in desktop transport')
    for _,packet in ipairs(publications)do assert(packet:match('^4 %d+ %d+ 0\n'),'Desktop frames cannot duplicate game-rendered markers')end
    s.inputPaused=true;writer(1,s);assert(fixture.host.visibility==1,'Opening PDA/F6 hides game-frame markers')
    s.inputPaused=false;writer(1.01,s);assert(fixture.host.visibility==3)
    writer(1.02,nil,false,s)
    assert(fixture.removes==0 and fixture.host.visibility==1 and #integrated.pool==1,
        'Qualified ordinary exit preserves the hidden private tree')
    writer(1.025,nil,true,s)
    assert(fixture.removes==1 and #integrated.pool==0 and publications[#publications]:match('^4 %d+ %d+ 0\n'))
    -- UI unavailable is reversible: an independent new session keeps the
    -- original complete desktop packet, rather than silently losing scanning.
    fixture.failFactory=true
    local nextSession={pc=s.pc,world=s.world,flight=s.flight,worldExperiments=s.worldExperiments}
    writer(1.03,nextSession)
    assert(publications[#publications]:match('^4 %d+ %d+ 1\n'),'UI failure retains the validated desktop fallback')
    fixture.failFactory=false
    local recovered={pc=s.pc,world=s.world,flight=s.flight,worldExperiments=s.worldExperiments}
    writer(1.04,recovered);assert(integrated.shown)
    local nativeCalls=0
    for _,wrapper in ipairs({fixture.host,fixture.tree,fixture.tree.RootWidget,fixture.pc,fixture.world})do
        for key in pairs(methods)do wrapper[key]=function()nativeCalls=nativeCalls+1;error('departed scanner epoch queried')end end
    end
    local previousPublications=#publications
    abandonPublisher();abandonPublisher()
    assert(nativeCalls==0 and #publications==previousPublications and #integrated.pool==0 and not integrated.shown,
        'publisher abandonment is pure Lua: no old viewport query, cleanup or stale packet publication')
end,debug.traceback)
io.open=previousOpen;assert(ok,err)
do
    local abandoned,oldSession=setup();assert(abandoned:update(oldSession,{marker()},3440,1440))
    local oldHost=fixture.host;local nativeCalls=0
    for _,wrapper in ipairs({oldHost,fixture.tree,fixture.tree.RootWidget,fixture.pc,fixture.world})do
        for key in pairs(methods)do wrapper[key]=function()nativeCalls=nativeCalls+1;error('departed UI epoch queried')end end
    end
    abandoned:abandon();abandoned:abandon();abandoned:hide();abandoned:destroy()
    assert(nativeCalls==0 and #abandoned.pool==0 and not abandoned.shown)
    local _,freshSession=setup()
    assert(abandoned:update(freshSession,{marker(.5,0)},3440,1440)and nativeCalls==0 and fixture.host~=oldHost,
        'a fresh epoch can build scanner UI without accessing the abandoned old graph')
    abandoned:destroy(freshSession)
end
print('scan_view_test: passed (current-frame UMG, compact DPI-aware corners/font, exact sRGB colours, one private PNG atlas/GC brush, pause, qualified exit and stale ownership)')
