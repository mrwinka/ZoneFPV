-- Scanner brackets belong to the game frame, not to an independently queued
-- desktop window. Only newly constructed, privately owned UMG objects are
-- written here. Discovery, NPCs and native game UI are never modified.
local M={}
local function finite(v)return type(v)=='number'and v==v and math.abs(v)<math.huge end
local function read(o,k)local ok,v=pcall(function()return o[k]end);if ok then return v end end
local function invoke(o,k,...)return o[k](o,...)end
local function call(o,k,...)local ok,v=pcall(invoke,o,k,...);if ok then return v end end
local function continued(current,fn,...)
    assert(current(),'Scanner icon scope changed before callback')
    local ok,value=pcall(fn,...)
    assert(current(),'Scanner icon scope changed after callback')
    if not ok then error(value,0)end
    return value
end
local function scopedLookup(current,fn,...)
    -- Native script-path lookup can throw on this UE4SS build. Like the
    -- active resolver, treat that read-only lookup failure as a miss while
    -- preserving the independent continuation check even on the error path.
    assert(current(),'Scanner icon scope changed before lookup')
    local ok,value=pcall(fn,...)
    assert(current(),'Scanner icon scope changed after lookup')
    if ok then return value end
end
local function scopedQuery(current,object,key,...)
    assert(current(),'Scanner texture scope changed before member lookup')
    local ok,fn=pcall(function()return object[key]end)
    assert(current(),'Scanner texture scope changed after member lookup')
    if not ok or fn==nil then return end
    local called,value=pcall(fn,object,...)
    assert(current(),'Scanner texture scope changed after metadata query')
    if called then return value end
end
local function scopedInvoke(current,object,key,...)
    local fn=continued(current,function()return object[key]end)
    assert(fn~=nil,'Scanner icon method unavailable: '..key)
    return continued(current,fn,object,...)
end
local function valid(o)return o~=nil and call(o,'IsValid')==true end
local function address(o)local id=valid(o)and call(o,'GetAddress');if finite(id)and id>0 and id%1==0 then return id end end
local function same(a,b)local id=address(a);return id~=nil and id==address(b)end
local function name(o)local v=call(o,'GetFName');return type(v)=='string'and v or call(v,'ToString')end
local function capture(o)
    local id,cls,n=address(o),call(o,'GetClass'),call(o,'GetFName')
    local classID=address(cls)
    if id and classID and n~=nil then return {object=o,address=id,class=classID,name=n}end
end
local function current(identity)
    if not identity or address(identity.object)~=identity.address
        or address(call(identity.object,'GetClass'))~=identity.class then return false end
    -- UE4SS copies FName values, including instance number. Compare those
    -- supported values directly rather than stringify five owner identities
    -- on every rendered frame. String-only adapters retain value equality.
    local actual=call(identity.object,'GetFName')
    local ok,equal=pcall(function()return actual~=nil and actual==identity.name end)
    return ok and equal
end
local function scopedAddress(scope,object)
    if scopedQuery(scope,object,'IsValid')~=true then return end
    local id=scopedQuery(scope,object,'GetAddress')
    if finite(id)and id>0 and id%1==0 then return id end
end
local function scopedSame(scope,a,b)
    local id=scopedAddress(scope,a);return id~=nil and id==scopedAddress(scope,b)
end
local function scopedCurrent(scope,identity)
    if not identity or scopedAddress(scope,identity.object)~=identity.address
        or scopedAddress(scope,scopedQuery(scope,identity.object,'GetClass'))~=identity.class then return false end
    local actual=scopedQuery(scope,identity.object,'GetFName')
    return continued(scope,function()return actual~=nil and actual==identity.name end)
end
local function scopedCapture(scope,object)
    local id=scopedAddress(scope,object)
    local class=scopedAddress(scope,scopedQuery(scope,object,'GetClass'))
    local fname=scopedQuery(scope,object,'GetFName')
    if id and class and fname~=nil then return {object=object,address=id,class=class,name=fname}end
end
local function find(path)
    if type(StaticFindObject)~='function'then return end
    local ok,o=pcall(StaticFindObject,path);if ok and valid(o)then return o end
end
local function nativeClass(package,class,log,cache,scope)
    local dot,colon='/Script/'..package..'.'..class,'/Script/'..package..':'..class
    local function query(object,key,...)if scope then return scopedQuery(scope,object,key,...)end;return call(object,key,...)end
    local function live(object)return query(object,'IsValid')==true end
    local function lookup(path)
        if scope then return type(StaticFindObject)=='function'and scopedLookup(scope,StaticFindObject,path)end
        return find(path)
    end
    local function exact(o)
        if not live(o)then return false end
        local full=o and query(o,'GetFullName')
        full=type(full)=='string'and (full:match('^%S+%s+(.+)$')or full)
        return query(o,'IsAnyClass')==true and (full==dot or full==colon)
    end
    local key=package..'.'..class
    -- Native engine classes outlive a normal flight. The cache is only a
    -- lookup hint: recheck the complete native path/type before construction.
    -- Epoch abandonment discards every saved wrapper without inspecting it.
    if cache and exact(cache[key])then return cache[key]end
    if cache then cache[key]=nil end
    for _,separator in ipairs({'.',':'})do
        local path='/Script/'..package..separator..class
        local o=lookup(path)
        if exact(o)then if cache then cache[key]=o end;return o end
    end
    -- On this UE4SS build exact native class lookup can fail while existing
    -- widgets expose a valid reflected UClass. A cold, single-object lookup
    -- and at most sixteen superclass reads resolve the SAME engine class;
    -- cooked subclasses themselves must never be constructed as primitives.
    if type(FindFirstOf)=='function'then
        local ok,instance
        if scope then ok,instance=true,scopedLookup(scope,FindFirstOf,class)else ok,instance=pcall(FindFirstOf,class)end
        local candidate=ok and query(instance,'GetClass')
        local seen={}
        for _=1,16 do
            local id;if scope then id=scopedAddress(scope,candidate)else id=address(candidate)end
            if not id or seen[id]then break end
            seen[id]=true
            if exact(candidate)then
                if log then
                    local message='Scanner UMG class '..dot..' acquired via existing '..class..' GetClass chain.'
                    if scope then continued(scope,log,message)else log(message)end
                end
                if cache then cache[key]=candidate end;return candidate
            end
            candidate=query(candidate,'GetSuperStruct')
        end
    end
end
local function texture2D(asset,query)
    if query(asset,'IsValid')~=true then return false,'loader returned no valid object'end
    local class=query(asset,'GetClass')
    local original=query(class,'GetFullName')
    if original==nil then
        local value=query(class,'GetFName')
        original=type(value)=='string'and value or query(value,'ToString')or 'unavailable'
    end
    local seen={}
    for _=1,16 do
        local id=query(class,'IsValid')==true and query(class,'GetAddress')
        if not finite(id)or id<=0 or id%1~=0 then break end
        if not id or seen[id]then break end
        seen[id]=true
        local full=query(class,'GetFullName')
        full=type(full)=='string'and (full:match('^%S+%s+(.+)$')or full)
        if query(class,'IsAnyClass')==true and (full=='/Script/Engine.Texture2D'or full=='/Script/Engine:Texture2D')then
            return true,full
        end
        class=query(class,'GetSuperStruct')
    end
    -- UE4SS IsA(string) internally calls StaticFindObject for the UClass.
    -- That lookup can fail in this game even though LoadAsset returned a
    -- genuine Texture2D, just as it does for the existing UMG primitives.
    -- Validate this loaded object's actual reflected class chain instead.
    return false,'expected native Texture2D; returned_class='..(type(original)=='string'and original or 'unavailable')
end
local function anchors(slot,x,y,w,h)
    slot:SetAnchors({Minimum={X=x,Y=y},Maximum={X=x+w,Y=y+h}})
end
-- Same faction order as the native helper's exact64px alpha masks. One small
-- private atlas supplies every group without cooked-package loading in flight.
local textures={'bandits','corpus','duty','freedom','ipsf','loners','mercenaries','monolith',
    'noontide','scientists','spark','ward','ndichaz','x'}
local factionLabels={'Bandits','Corps','Duty','Freedom','IPSF','Loners','Mercenaries','Monolith',
    'Noon','Scientists','Spark','Ward','NDICHAZ','X'}
local function linear(channel)
    local value=channel/255
    return value<=.04045 and value/12.92 or ((value+.055)/1.055)^2.4
end
local function color(r,g,b)return {R=linear(r),G=linear(g),B=linear(b),A=1}end
local colors={anomaly=color(255,211,60),artifact=color(55,224,255),enemy=color(239,70,78),
    friendly=color(80,220,115),neutral=color(232,229,207),unknown=color(170,170,165)}
local function tint(marker)
    local key='unknown'
    if marker.type==3 then key='anomaly' elseif marker.type==4 then key='artifact'
    elseif marker.relation==0 or marker.relation==1 then key='enemy'
    elseif marker.relation==3 or marker.relation==4 then key='friendly'
    elseif marker.relation==2 then key='neutral'end
    -- GDI scanColor is sRGB. UMG accepts linear colour: passing byte/255
    -- directly brightens the green/blue channels into a pale pink marker.
    return colors[key],key
end
local function clamp(value,low,high)return math.max(low,math.min(high,value))end
local function safeMarker(m)
    return type(m)=='table'and finite(m.x)and finite(m.y)and finite(m.width)and finite(m.height)
        and finite(m.distance)and m.distance>=0 and m.distance<=1e8
        and m.width>0 and m.height>0 and m.width<=1 and m.height<=1
        and m.x-m.width/2>=-1e-5 and m.x+m.width/2<=1.00001
        and m.y-m.height/2>=-1e-5 and m.y+m.height/2<=1.00001
        and finite(m.type)and m.type%1==0 and m.type>=1 and m.type<=4
end
local nextTimingRun=0
local function beginTiming(s)
    if not s then return end
    local p=s.scannerViewPerformance
    if type(p)~='table'then p={};s.scannerViewPerformance=p end
    nextTimingRun=nextTimingRun+1;p._run=nextTimingRun
    p.ownershipMs,p.iconsMs,p.poolMs,p.settersMs,p.totalMs=0,0,0,0,0
    return p,os.clock(),nextTimingRun
end
local function recordTiming(p,key,maxKey,started,accumulate,run)
    if not p or p._run~=run then return end
    local elapsed=math.max(0,(os.clock()-started)*1000)
    local value=elapsed+(accumulate and p[key]or 0)
    p[key]=value;p[maxKey]=math.max(p[maxKey]or 0,value)
end
local function timedResult(p,started,result,run)
    if p and p._run~=run then
        -- A native loading callback may publish the same session again.
        -- Keep its last-owned phases coherent; retain only scalar debt here.
        local elapsed=math.max(0,(os.clock()-started)*1000)
        p.supersededSamples=(p.supersededSamples or 0)+1
        p.supersededMaxMs=math.max(p.supersededMaxMs or 0,elapsed)
    else recordTiming(p,'totalMs','totalMaxMs',started,nil,run)end
    return result
end
function M.new(log,canPrewarmIcon,assetRoot)
    -- UE4SS installs FText as userdata with an __call metamethod. A function
    -- type check silently disables the renderer in the real game, even though
    -- function-only offline adapters pass. Probe its actual invocation below,
    -- inside the first game-thread build; do not inspect a protected metatable.
    local self={enabled=StaticConstructObject~=nil and FText~=nil,pool={},shown=false,assetHolders={}}
    local bindings='StaticConstructObject='..type(StaticConstructObject)..'; FText='..type(FText)
    if log then
        if self.enabled then log('Scanner renderer bindings: '..bindings..'; game-thread constructor probe pending.')
        else log('Game-frame scanner unavailable; desktop fallback: missing constructor binding ('..bindings..').')end
    end
    local textReady=false
    local session,pcIdentity,worldIdentity,hostIdentity,treeIdentity,rootIdentity
    local host,tree,root,classes,failed,lastFailure,attached
    local buildComplete,attachAttempted,retiring=false,false,false
    local iconCache,frame={},0
    local atlas,atlasIdentity,atlasOwnerKey,warmAttempts,nextWarm,warmSerial,warming=nil,nil,nil,0,0,0,false
    local atlasFile=(type(assetRoot)=='string'and assetRoot or'')..'icons/binoculars/faction_atlas.png'
    local classCache={}
    local warmProbeCount,nextWarmProbe=0,0
    local warmLibrary
    local warmDiagnosticCount,warmDiagnosticSeen=0,{}
    local function warmDiagnostic(kind,detail,scope)
        -- At most one message per disposition and eight total per adapter.
        -- Only scalar diagnostics survive; logging may reenter, so callers
        -- recheck their local serial before any later native query.
        if not log or scope and not scope()or warmDiagnosticSeen[kind]or warmDiagnosticCount>=8 then return end
        warmDiagnosticSeen[kind]=true;warmDiagnosticCount=warmDiagnosticCount+1
        local text=type(detail)=='string'and detail:sub(1,320)or'unspecified'
        pcall(log,'Scanner faction atlas prewarm: '..kind..'; '..text)
    end
    local layout,viewport,nextScaleProbe,pixelStyleLogged=nil,nil,0,false
    local function freshOwner(context,scope)
        if type(context)~='table'or not context.pc or not context.world then return false end
        -- These are the caller's current local-player backlinks. Compare their
        -- copied identities before touching ANY retained viewport/owner handle.
        local pcNow=scopedCapture(scope,context.pc)
        if not pcNow then return false end
        -- The world comes from the current controller backlink, never from a
        -- retained context/world wrapper during epoch cleanup.
        local worldNow=scopedCapture(scope,scopedQuery(scope,context.pc,'GetWorld'))
        local function equal(a,b)
            return a and b and a.address==b.address and a.class==b.class
                and continued(scope,function()return a.name==b.name end)
        end
        return equal(pcNow,pcIdentity)and equal(worldNow,worldIdentity)
    end
    local function privateTree()
        return current(hostIdentity)and current(treeIdentity)and current(rootIdentity)
            and pcIdentity and address(call(host,'GetOwningPlayer'))==pcIdentity.address
            and same(read(host,'WidgetTree'),tree)
            and same(read(tree,'RootWidget'),root)and same(call(root,'GetOuter'),tree)
    end
    local function owns(scope,detaching)
        if scope then
            local function query(object,key,...)return scopedQuery(scope,object,key,...)end
            local function field(object,key)return continued(scope,function()return object[key]end)end
            return scopedCurrent(scope,pcIdentity)and scopedCurrent(scope,worldIdentity)
                and scopedSame(scope,query(pcIdentity.object,'GetWorld'),worldIdentity.object)
                and scopedSame(scope,query(host,'GetOwningPlayer'),pcIdentity.object)
                and scopedCurrent(scope,hostIdentity)and scopedCurrent(scope,treeIdentity)and scopedCurrent(scope,rootIdentity)
                and scopedAddress(scope,query(host,'GetOwningPlayer'))==pcIdentity.address
                and scopedSame(scope,field(host,'WidgetTree'),tree)
                and scopedSame(scope,field(tree,'RootWidget'),root)and scopedSame(scope,query(root,'GetOuter'),tree)
                and(detaching or not attached or query(host,'IsInViewport')==true)
        end
        return current(pcIdentity)and current(worldIdentity)and same(call(pcIdentity.object,'GetWorld'),worldIdentity.object)
            and same(call(host,'GetOwningPlayer'),pcIdentity.object)and privateTree()
            and (not attached or call(host,'IsInViewport')==true)
    end
    local function abandon()
        self.pool={};self.shown=false;host,tree,root,classes=nil,nil,nil,nil;attached=false
        hostIdentity,treeIdentity,rootIdentity,pcIdentity,worldIdentity=nil,nil,nil,nil,nil
        self.assetHolders={};layout,viewport=nil,nil
        buildComplete,attachAttempted=false,false
        atlas,atlasIdentity,atlasOwnerKey=nil,nil,nil;iconCache={};warmAttempts=0;nextWarm=0
    end
    local function destroy()
        -- A world/controller change revokes rendering, but a proven private
        -- tree still belongs to this adapter and must leave the viewport.
        -- Recycled widget wrappers or replaced trees are never touched.
        if host and privateTree()then
            local hidden=pcall(invoke,host,'SetVisibility',1)
            local detached=privateTree()and pcall(invoke,host,'RemoveFromParent')
            if log and (not hidden or not detached or call(host,'IsInViewport')==true)then
                log('Scanner private viewport cleanup incomplete; owned host was hidden where possible.')
            end
            if not hidden and call(host,'IsInViewport')==true then
                -- Keep ownership references for another cleanup attempt. Do
                -- not silently abandon a still-visible privately owned host.
                self.cleanupPending=true;return false
            end
        end
        self.cleanupPending=false;abandon();return true
    end
    local function fail(reason)
        destroy();failed=true
        local message=tostring(reason)
        if log and message~=lastFailure then log('Game-frame scanner unavailable; desktop fallback: '..message);lastFailure=message end
    end
    local function make(kind,parent,current)
        if current then
            -- Icon adoption alone uses this continuation. Existing marker
            -- construction is unchanged; a reentrant icon callback cannot
            -- chase a departed wrapper or continue into a new private tree.
            local function query(object,key,...)return scopedQuery(current,object,key,...)end
            local function live(object)return query(object,'IsValid')==true end
            local function id(object)return live(object)and query(object,'GetAddress')end
            local function equal(a,b)local aID=id(a);return finite(aID)and aID>0 and aID==id(b)end
            local widget=continued(current,StaticConstructObject,assert(classes[kind],'Missing UMG '..kind),tree)
            assert(live(widget)and equal(query(widget,'GetOuter'),tree),'Unowned scanner '..kind)
            assert(equal(query(widget,'GetClass'),classes[kind]),'Unexpected scanner widget class')
            if parent then assert(live(scopedInvoke(current,parent,'AddChild',widget)),'Scanner parenting failed')end
            scopedInvoke(current,widget,'SetVisibility',3)
            return widget
        end
        local widget=StaticConstructObject(assert(classes[kind],'Missing UMG '..kind),tree)
        assert(valid(widget)and same(call(widget,'GetOuter'),tree),'Unowned scanner '..kind)
        assert(same(call(widget,'GetClass'),classes[kind]),'Unexpected scanner widget class')
        if parent then assert(valid(parent:AddChild(widget)),'Scanner parenting failed')end
        widget:SetVisibility(3) -- HitTestInvisible, including descendants.
        return widget
    end
    local function build(s,scope,hidden)
        local function query(object,key,...)if scope then return scopedQuery(scope,object,key,...)end;return call(object,key,...)end
        local function write(object,key,...)if scope then return scopedInvoke(scope,object,key,...)end;return invoke(object,key,...)end
        local function field(object,key)if scope then return continued(scope,function()return object[key]end)end;return read(object,key)end
        local function set(object,key,value)
            if scope then continued(scope,function()object[key]=value end)else object[key]=value end
        end
        local function live(object)return query(object,'IsValid')==true end
        local function equal(a,b)if scope then return scopedSame(scope,a,b)end;return same(a,b)end
        local function identity(object)if scope then return scopedCapture(scope,object)end;return capture(object)end
        local function lookup(path)
            if scope then
                if type(StaticFindObject)~='function'then return end
                local object=scopedLookup(scope,StaticFindObject,path)
                if scopedQuery(scope,object,'IsValid')==true then return object end
                return
            end
            return find(path)
        end
        pcIdentity,worldIdentity=identity(s.pc),identity(s.world)
        assert(pcIdentity and worldIdentity and equal(query(s.pc,'GetWorld'),s.world),'Scanner PC/world unavailable')
        classes={}
        for _,kind in ipairs({'CanvasPanel','Border','TextBlock','Image'})do
            classes[kind]=assert(nativeClass('UMG',kind,log,classCache,scope),'Exact UMG '..kind..' class unavailable')
        end
        local base=assert(nativeClass('Stalker2','PageViewBase',log,classCache,scope),'Exact blank native page class unavailable')
        local library=lookup('/Script/UMG.Default__WidgetBlueprintLibrary')or lookup('/Script/UMG:Default__WidgetBlueprintLibrary')
        local full=query(library,'GetFullName')
        full=type(full)=='string'and(full:match('^%S+%s+(.+)$')or full)
        -- A matching short name in another script package is not this CDO.
        assert(live(library)and(full=='/Script/UMG.Default__WidgetBlueprintLibrary'or full=='/Script/UMG:Default__WidgetBlueprintLibrary'),'Widget factory unavailable')
        host=write(library,'Create',s.pc,base,s.pc)
        assert(live(host)and equal(query(host,'GetClass'),base)and equal(query(host,'GetOwningPlayer'),s.pc),'Scanner factory returned wrong owner/class')
        tree=field(host,'WidgetTree');assert(live(tree)and not live(field(tree,'RootWidget')),'Scanner host must have an empty private tree')
        set(host,'bShouldBindWidgetInputs',false);set(host,'bShoudIgnoreInputOnPouse',false)
        root=make('CanvasPanel',nil,scope);set(tree,'RootWidget',root)
        hostIdentity,treeIdentity,rootIdentity=identity(host),identity(tree),identity(root)
        assert(owns(scope),'Scanner tree ownership mismatch')
        write(host,'SetVisibility',hidden and 1 or 3)
        attachAttempted=true -- intent before a throwing/partially successful call
        write(host,'AddToViewport',50)
        assert(query(host,'IsInViewport')==true,'Scanner viewport attachment failed')
        attached=true;self.shown=not hidden
        layout=lookup('/Script/UMG.Default__WidgetLayoutLibrary')or lookup('/Script/UMG:Default__WidgetLayoutLibrary')
        buildComplete=true
        if log then
            local message='Scanner renderer: game-frame UMG; desktop scanner disabled.'
            if scope then continued(scope,log,message)else log(message)end
        end
    end
    local function markerSlot()
        local panel=make('CanvasPanel',root)
        local slot=read(panel,'Slot');assert(valid(slot),'Scanner canvas slot unavailable')
        slot:SetOffsets({Left=0,Top=0,Right=0,Bottom=0})
        local item={panel=panel,slot=slot,lines={},corners={},visible=true}
        -- Each corner matches the old GDI polyline: horizontal, short bevel,
        -- vertical. Only quantized pixel size or DPI changes rebuild offsets;
        -- camera movement still changes one parent anchor per target/frame.
        for _,x in ipairs({0,1})do for _,y in ipairs({0,1})do
            local corner={x=x,y=y,arms={}}
            for segment=1,3 do
                local arm=make('Border',panel);local armSlot=read(arm,'Slot')
                anchors(armSlot,x,y,0,0)
                arm:SetPadding({Left=0,Top=0,Right=0,Bottom=0})
                if segment==2 then
                    arm:SetRenderTransformPivot({X=0,Y=.5})
                    arm:SetRenderTransformAngle((x==0 and (y==0 and 135 or -135)or (y==0 and 45 or -45)))
                end
                item.lines[#item.lines+1]=arm
                corner.arms[segment]=armSlot
            end
            item.corners[#item.corners+1]=corner
        end end
        item.iconClip=make('CanvasPanel',panel);item.iconClip:SetClipping(1)
        item.iconSlot=read(item.iconClip,'Slot')
        anchors(item.iconSlot,.5,1,0,0)
        item.icon=make('Image',item.iconClip);item.iconImageSlot=read(item.icon,'Slot')
        anchors(item.iconImageSlot,0,0,0,0)
        item.iconClip:SetVisibility(1)
        item.label=make('TextBlock',panel);item.labelSlot=read(item.label,'Slot')
        anchors(item.labelSlot,.5,1,0,0)
        item.label:SetJustification(1)
        self.pool[#self.pool+1]=item
        return item
    end
    local function factionOf(marker)
        local faction=marker.faction
        return marker.type<=2 and finite(faction)and faction%1==0 and textures[faction]and faction or 0
    end
    function self:prewarm(context,now)
        -- One fixed224KiB atlas is an essential presentation resource. The
        -- caller admits it before flight; no cooked package loader is used.
        if not self.enabled or failed or warming or retiring then return false end
        if session then warmDiagnostic('view-session','view still has an active session');return false end
        if type(context)~='table'or not finite(now)or type(canPrewarmIcon)~='function'then
            warmDiagnostic('arguments','missing context, clock or admission callback');return false
        end
        if not self.cleanupPending and atlas and type(context.key)=='string'and context.key==atlasOwnerKey then return true end
        if now<nextWarm or(not self.cleanupPending and(now<nextWarmProbe or warmAttempts>=3))then return false end
        warmSerial=warmSerial+1
        local serial=warmSerial
        local function continuing()return serial==warmSerial and session==nil end
        local function admitted(stage)
            if not continuing()then return false end
            local ok,value,kind,reason,sample=pcall(canPrewarmIcon,context,stage)
            if not ok or not continuing()then return false end
            return value,kind,reason,sample
        end
        local allowed,admissionKind,admissionReason=admitted()
        if allowed~=true then
            warmDiagnostic('admission',admissionReason or admissionKind or'gate returned false',continuing)
            return false
        end
        nextWarm=now+.5 -- bound unavailable-library/constructor probes too
        if self.cleanupPending then self:retire(context);return false end
        -- Reserve before native lookup/build callbacks, including clean misses.
        -- Three quick probes permit normal loading; later cold misses retry
        -- once per 30s without permanently disabling a late native library.
        warmProbeCount=math.min(warmProbeCount+1,3)
        nextWarmProbe=now+(warmProbeCount<3 and .5 or 30)
        warming=true
        local attempted=false
        local prewarmStage='owner'
        local ok,result=pcall(function()
            if host and not freshOwner(context,continuing)then
                abandon() -- no native query through an unqualified saved owner
            end
            nextWarm=now+.5
            prewarmStage='build'
            if not host then build(context,continuing,true)end
            assert(freshOwner(context,continuing)and owns(continuing),'Scanner atlas owner unavailable')
            if atlas then atlasOwnerKey=context.key;return true end
            prewarmStage='rendering-library'
            local function exactLibrary(candidate)
                if scopedQuery(continuing,candidate,'IsValid')~=true then return end
                local full=scopedQuery(continuing,candidate,'GetFullName')
                full=type(full)=='string'and(full:match('^%S+%s+(.+)$')or full)
                if full=='/Script/Engine.Default__KismetRenderingLibrary'or full=='/Script/Engine:Default__KismetRenderingLibrary'then return candidate end
            end
            -- One native CDO hint avoids global searches while the resource
            -- gate is deferred. Its exact path/validity and reflected importer
            -- are proved again before every use; the hint grants no authority.
            local library=exactLibrary(warmLibrary)
            if not library then
                warmLibrary=nil
                for _,path in ipairs({'/Script/Engine.Default__KismetRenderingLibrary','/Script/Engine:Default__KismetRenderingLibrary'})do
                    library=exactLibrary(scopedLookup(continuing,StaticFindObject,path))
                    if library then break end
                end
            end
            if not library then warmDiagnostic('rendering-library','no exact valid native CDO',continuing);return false end
            prewarmStage='import-function'
            local fn=continued(continuing,function()return library.ImportFileAsTexture2D end)
            if scopedQuery(continuing,fn,'type')~='UFunction'or scopedQuery(continuing,fn,'IsValid')~=true then warmDiagnostic('import-function','no valid reflected ImportFileAsTexture2D',continuing);return false end
            warmLibrary=library;warmProbeCount,nextWarmProbe=0,0
            prewarmStage='load-admission'
            local allowed,kind,reason=admitted('load')
            if allowed~=true then warmDiagnostic('load-admission',reason or kind or'gate returned false',continuing);return false end
            attempted=true;warmAttempts=warmAttempts+1;nextWarm=now+2
            local object=continued(continuing,fn,library,context.pc,atlasFile)
            local allowed,kind,reason=admitted('import-return')
            if allowed~=true then warmDiagnostic('import-return',reason or kind or'gate returned false',continuing);return false end
            local typed,detail=texture2D(object,function(value,key,...)return scopedQuery(continuing,value,key,...)end)
            assert(typed,'Scanner atlas import returned wrong type: '..tostring(detail))
            local identity=assert(scopedCapture(continuing,object),'Scanner atlas identity unavailable')
            local allowed,kind,reason=admitted('texture-ready')
            if allowed~=true then warmDiagnostic('texture-ready',reason or kind or'gate returned false',continuing);return false end
            local holder=make('Image',root,continuing)
            scopedInvoke(continuing,holder,'SetVisibility',1)
            assert(freshOwner(context,continuing)and owns(continuing)and scopedCurrent(continuing,identity),'Scanner atlas changed before brush retention')
            scopedInvoke(continuing,holder,'SetBrushFromTexture',object,false)
            local allowed,kind,reason=admitted('brush-retained')
            if allowed~=true then warmDiagnostic('brush-retained',reason or kind or'gate returned false',continuing);return false end
            atlas,atlasIdentity,atlasOwnerKey=object,identity,context.key;self.assetHolders.atlas=holder
            warmProbeCount,nextWarmProbe=0,0
            for faction=1,#textures do iconCache[faction]={texture=object}end
            if log then continued(continuing,log,'Scanner faction atlas ready:14 groups;896x64; private PNG; owned brush retained.')end
            return true
        end)
        warming=false
        if not continuing()then return false end
        if not ok and not attempted then
            warmDiagnostic(prewarmStage,type(result)=='string'and result or'pre-import callback failed',continuing)
            if not continuing()then return false end
        end
        if not ok and not buildComplete then
            if attachAttempted then
                -- The native call may have attached before throwing. Full
                -- private-tree identities were captured before that boundary.
                local cleanupSerial=warmSerial+1
                self:retire(context)
                if warmSerial==cleanupSerial then nextWarm=math.max(nextWarm,now+.5)end
            else
                -- No viewport attachment was entered: these private objects
                -- have no engine viewport root and can be discarded in Lua.
                abandon();session=nil;nextWarm=now+.5
            end
            return false
        end
        if not ok and attempted and log then
            continued(continuing,log,'Scanner faction atlas unavailable: attempt '..warmAttempts..'/3; '..(type(result)=='string'and result or'import failed'))
        end
        return ok and result==true
    end
    local function prepareIcon()
        -- All14 cells already share one strongly retained texture. Rendering
        -- never performs a file import, package load or faction lookup.
    end
    local function viewportStyle(width,height)
        if not viewport or viewport.width~=width or viewport.height~=height or frame>=nextScaleProbe then
            nextScaleProbe=frame+60
            local measured=call(layout,'GetViewportScale',pcIdentity.object)
            local measuredOK=finite(measured)and measured>=.25 and measured<=8
            local scale=measuredOK and measured or viewport and viewport.scale or 1
            viewport={width=width,height=height,scale=scale,thickness=clamp(math.floor(height/550),2,3),
                labelHeight=clamp(math.floor(height/75),12,20),iconSize=clamp(math.floor(height/45),16,32)}
            if log and not pixelStyleLogged then
                pixelStyleLogged=true
                log(string.format('Scanner pixel style: viewport=%dx%d scale=%.3f source=%s label=%dpx stroke=%dpx icon=%dpx corners=3..14px.',
                    width,height,scale,measuredOK and 'UMG' or 'fallback',viewport.labelHeight,viewport.thickness,viewport.iconSize))
            end
        end
        return viewport
    end
    local function cornerStyle(item,m,v)
        local half=math.min(math.max(2,math.floor(m.width*v.width/2+.5)),math.max(2,math.floor(m.height*v.height/2+.5)))
        local corner=math.min(half,clamp(math.floor(half/5),3,14))
        local rounding=math.min(4,math.floor(corner/2))
        local key=corner..':'..v.thickness..':'..v.scale
        if key==item.cornerStyle then return end
        item.cornerStyle=key
        local arm,bevel,thickness=(corner-rounding)/v.scale,rounding/v.scale,v.thickness/v.scale
        for _,c in ipairs(item.corners)do
            c.arms[1]:SetOffsets({Left=c.x==1 and -corner/v.scale or bevel,Top=-thickness/2,Right=arm,Bottom=thickness})
            c.arms[2]:SetOffsets({Left=c.x==1 and -bevel or bevel,Top=-thickness/2,Right=bevel*math.sqrt(2),Bottom=thickness})
            c.arms[3]:SetOffsets({Left=-thickness/2,Top=c.y==1 and -corner/v.scale or bevel,Right=thickness,Bottom=arm})
        end
    end
    local function labelStyle(item,v)
        local key=v.labelHeight..':'..v.scale
        if key==item.fontStyle then return end
        item.fontStyle=key
        local font=assert(read(item.label,'Font'),'Scanner label font unavailable')
        font.Size=clamp(math.floor(v.labelHeight*.75/v.scale+.5),1,64)
        if FName~=nil then pcall(function()font.TypefaceFontName=FName('Bold')end)end
        item.label:SetFont(font)
        -- Slate Size is points, not physical pixels. One bounded measurement
        -- calibrates the owned text; at most one correction per style change.
        call(item.label,'ForceLayoutPrepass')
        local desired=call(item.label,'GetDesiredSize');local h=read(desired,'Y')
        if finite(h)and h>0 and h<256 then
            local size=clamp(math.floor(font.Size*v.labelHeight/(h*v.scale)+.5),1,64)
            if size~=font.Size then font.Size=size;item.label:SetFont(font)end
        end
    end
    local function contentOffsets(item,m,v)
        local bottom=(m.y+m.height/2)*v.height
        local iconTop=math.min(v.height-v.iconSize,bottom+4)-bottom
        local iconKey=v.scale..':'..v.iconSize..':'..iconTop
        if iconKey~=item.iconStyle then
            item.iconSlot:SetOffsets({Left=-v.iconSize/2/v.scale,Top=iconTop/v.scale,Right=v.iconSize/v.scale,Bottom=v.iconSize/v.scale})
            item.iconStyle=iconKey
        end
        local cropKey=v.scale..':'..v.iconSize..':'..(item.faction or 0)
        if cropKey~=item.iconCrop then
            item.iconImageSlot:SetOffsets({Left=-math.max(0,(item.faction or 1)-1)*v.iconSize/v.scale,Top=0,
                Right=#textures*v.iconSize/v.scale,Bottom=v.iconSize/v.scale})
            item.iconCrop=cropKey
        end
        local x=m.x*v.width;local left=math.max(0,x-100)-x;local width=math.min(v.width,x+100)-math.max(0,x-100)
        local top=math.min(v.height-v.labelHeight-2,bottom+3+(item.hasIcon and v.iconSize+4 or 0))-bottom
        local key=v.scale..':'..left..':'..top..':'..width..':'..v.labelHeight
        if key~=item.labelStyle then
            item.labelSlot:SetOffsets({Left=left/v.scale,Top=top/v.scale,Right=width/v.scale,Bottom=(v.labelHeight+2)/v.scale})
            item.labelStyle=key
        end
    end
    local function updateItem(item,m,v)
        anchors(item.slot,m.x-m.width/2,m.y-m.height/2,m.width,m.height)
        cornerStyle(item,m,v)
        if not item.visible then item.panel:SetVisibility(3);item.visible=true end
        local color,key=tint(m)
        if key~=item.tint then
            for _,arm in ipairs(item.lines)do arm:SetBrushColor(color)end
            item.label:SetColorAndOpacity({SpecifiedColor=color,ColorUseRule=0})
            item.icon:SetColorAndOpacity(color);item.tint=key
        end
        local faction=factionOf(m)
        local icon=faction>0 and iconCache[faction]and iconCache[faction].texture or nil
        if faction~=item.faction or icon~=item.texture then
            if icon then item.icon:SetBrushFromTexture(icon,false)end
            item.iconClip:SetVisibility(icon and 3 or 1);item.hasIcon=icon~=nil
            item.faction,item.texture=faction,icon
        end
        local label=string.format('%.0f m',m.distance)
        if m.type==3 then label='ANOMALY  '..label elseif m.type==4 then label='ARTIFACT  '..label end
        if m.type<=2 and not item.hasIcon and factionLabels[faction]then label=factionLabels[faction]..'  '..label end
        if label~=item.text then item.label:SetText(FText(label));item.text=label end
        labelStyle(item,v);contentOffsets(item,m,v)
    end
    -- This helper is private: update reaches it only after owns() and pure
    -- local visibility/row checks, with no intervening engine call.
    local function hideValidated(performance,ownershipStarted,run)
        recordTiming(performance,'ownershipMs','ownershipMaxMs',ownershipStarted,nil,run)
        if self.shown then
            local ok,reason=pcall(invoke,host,'SetVisibility',1)
            if not ok then fail(reason);return end
            self.shown=false
        end
    end
    function self:hide(context)
        if not host then return end
        warmSerial=warmSerial+1
        local serial=warmSerial
        local function continuing()return warmSerial==serial end
        local ok=pcall(function()
            assert(freshOwner(context,continuing)and owns(continuing),'Scanner hide owner unavailable')
            scopedInvoke(continuing,host,'SetVisibility',1);self.shown=false
        end)
        if not ok and continuing()then abandon();session=nil;failed=true end
    end
    function self:update(s,markers,width,height,context)
        warmSerial=warmSerial+1 -- revoke any in-flight idle import
        local viewSerial=warmSerial
        local function continuing()return warmSerial==viewSerial end
        local performance,totalStarted,run=beginTiming(s)
        if not self.enabled then return timedResult(performance,totalStarted,false,run)end
        if host and not buildComplete then
            -- A native prelaunch constructor/attachment callback can publish
            -- recursively. It cannot turn that in-flight partial tree into a
            -- ready game frame, or remove it before AddToViewport unwinds.
            self.cleanupPending=true;session=s;failed=false
            if warming or retiring then return timedResult(performance,totalStarted,false,run)end
        end
        if host then
            local ok,fresh=pcall(freshOwner,context or s and(s.ownerContext or s),continuing)
            if warmSerial~=viewSerial then return timedResult(performance,totalStarted,false,run)end
            if not ok or not fresh then
                abandon();session=nil;failed=false
                return timedResult(performance,totalStarted,false,run)
            end
        end
        if self.cleanupPending then
            self:retire(context or s and(s.ownerContext or s))
            return timedResult(performance,totalStarted,self.cleanupPending==true,run)
        end
        if s~=session then
            -- Keep the private brush GC root across ordinary same-owner exits
            -- and entries. A changed owner was rejected above without querying
            -- the saved viewport; explicit epoch cleanup uses retire(context).
            session=s;failed=false;pixelStyleLogged=false
        end
        if not s then
            if host then
                local ok=pcall(function()
                    assert(owns(continuing),'Scanner idle viewport owner changed')
                    scopedInvoke(continuing,host,'SetVisibility',1);self.shown=false
                end)
                if not ok and continuing()then abandon()end
            end
            return false
        end
        frame=frame+1
        local ownershipStarted=os.clock()
        if host and not owns()then
            recordTiming(performance,'ownershipMs','ownershipMaxMs',ownershipStarted,nil,run)
            destroy();failed=true;return timedResult(performance,totalStarted,false,run)
        end
        if failed then
            recordTiming(performance,'ownershipMs','ownershipMaxMs',ownershipStarted,nil,run)
            return timedResult(performance,totalStarted,false,run)
        end
        local hidden=s.inputPaused or s.radio and s.radio.lost or not finite(width)or not finite(height)or width<320 or height<200
        if hidden or #markers==0 then
            if host then hideValidated(performance,ownershipStarted,run)
            else recordTiming(performance,'ownershipMs','ownershipMaxMs',ownershipStarted,nil,run)end
            return timedResult(performance,totalStarted,host~=nil,run)
        end
        local selected={}
        for _,marker in ipairs(markers)do
            if safeMarker(marker)then selected[#selected+1]=marker;if #selected==16 then break end end
        end
        if #selected==0 then
            if host then hideValidated(performance,ownershipStarted,run)
            else recordTiming(performance,'ownershipMs','ownershipMaxMs',ownershipStarted,nil,run)end
            return timedResult(performance,totalStarted,host~=nil,run)
        end
        -- A complete native faction row already has an installed64px alpha
        -- mask fallback. Do not suppress that renderer with an incomplete
        -- UMG text-only frame while the essential atlas is unavailable.
        if not atlas then
            local needsFaction=false
            for _,marker in ipairs(selected)do if factionOf(marker)>0 then needsFaction=true;break end end
            if needsFaction then
                if host and self.shown then
                    local hidden=pcall(scopedInvoke,continuing,host,'SetVisibility',1)
                    if not continuing()then return timedResult(performance,totalStarted,true,run)end
                    if hidden then self.shown=false else
                        local cleanupSerial=warmSerial+1
                        self:retire(context or s.ownerContext or s)
                        if warmSerial~=cleanupSerial then return timedResult(performance,totalStarted,true,run)end
                        recordTiming(performance,'ownershipMs','ownershipMaxMs',ownershipStarted,nil,run)
                        return timedResult(performance,totalStarted,self.cleanupPending==true,run)
                    end
                end
                warmDiagnostic('desktop-faction-fallback','atlas not ready; current faction rows retained for existing mask renderer',continuing)
                if not continuing()then return timedResult(performance,totalStarted,true,run)end
                -- A still-visible root with failed cleanup must not acquire a
                -- second renderer. Its qualified retirement retry is retained.
                recordTiming(performance,'ownershipMs','ownershipMaxMs',ownershipStarted,nil,run)
                return timedResult(performance,totalStarted,self.cleanupPending==true,run)
            end
        end
        recordTiming(performance,'ownershipMs','ownershipMaxMs',ownershipStarted,nil,run)
        local stage,stageMax,stageStarted
        local ok,reason=pcall(function()
            stage,stageMax,stageStarted='poolMs','poolMaxMs',os.clock()
            if not textReady then
                assert(FText('')~=nil,'FText constructor returned no text')
                textReady=true
            end
            if not host then build(s)end
            local style=viewportStyle(width,height)
            recordTiming(performance,stage,stageMax,stageStarted,true,run)
            stage,stageMax,stageStarted='iconsMs','iconsMaxMs',os.clock()
            prepareIcon(selected)
            recordTiming(performance,stage,stageMax,stageStarted,nil,run)
            -- Each marker creates16 widgets and their style/layout setters.
            -- Do not stack two such trees into an already expensive flight
            -- callback. Existing markers still follow the current camera.
            local missing=math.min(1,#selected-#self.pool)
            stage,stageMax,stageStarted='poolMs','poolMaxMs',os.clock()
            for _=1,missing do markerSlot()end
            recordTiming(performance,stage,stageMax,stageStarted,true,run)
            stage,stageMax,stageStarted='settersMs','settersMaxMs',os.clock()
            for i,item in ipairs(self.pool)do
                if selected[i]then updateItem(item,selected[i],style)
                elseif item.visible then item.panel:SetVisibility(1);item.visible=false end
            end
            if not self.shown then host:SetVisibility(3);self.shown=true end
            recordTiming(performance,stage,stageMax,stageStarted,nil,run)
            stageStarted=nil
        end)
        if not ok then
            if stageStarted then recordTiming(performance,stage,stageMax,stageStarted,stage=='poolMs',run)end
            if warmSerial~=viewSerial or session~=s then return timedResult(performance,totalStarted,false,run)end
            fail(reason);return timedResult(performance,totalStarted,false,run)
        end
        return timedResult(performance,totalStarted,true,run)
    end
    function self:destroy(context)
        return self:retire(context)
    end
    function self:retire(context)
        if retiring then return false end
        retiring=true
        local wasPending=self.cleanupPending
        warmSerial=warmSerial+1
        local serial=warmSerial
        local function continuing()return warmSerial==serial end
        local qualified=false
        local ok,result=pcall(function()
            if not host then return true end
            if not freshOwner(context,continuing)or not owns(continuing)then return false end
            qualified=true
            pcall(scopedInvoke,continuing,host,'SetVisibility',1)
            if not continuing()then return false end
            if not freshOwner(context,continuing)or not owns(continuing,true)then qualified=false;return false end
            pcall(scopedInvoke,continuing,host,'RemoveFromParent')
            if not continuing()then return false end
            if not freshOwner(context,continuing)or not owns(continuing,true)then qualified=false;return false end
            return scopedQuery(continuing,host,'IsInViewport')~=true
        end)
        if continuing()then
            if qualified and(not ok or result~=true)then
                -- Preserve the still-owned root for a qualified cleanup retry.
                -- Forgetting it could leave visible UI and the atlas rooted.
                self.cleanupPending=true;session=nil;failed=false
                if not wasPending then nextWarm=0 end -- first retry is not an import cooldown
                if log then pcall(continued,continuing,log,'Scanner private viewport cleanup incomplete; owned root retained for retry.')end
            else abandon();self.cleanupPending=false;session=nil;failed=false end
        end
        retiring=false
        return ok and result==true
    end
    function self:park()
        -- No current local-player backlink during loading: revoke the active
        -- invocation and release the session/NPC graph without inspecting the
        -- owned viewport. Fresh context retirement will settle that one root.
        warmSerial=warmSerial+1;session=nil;failed=false
    end
    function self:abandon()
        -- World/player turnover revokes even cleanup authority. Native UI
        -- teardown owns the departed viewport; do not query retained widgets.
        abandon();session=nil;failed=false;lastFailure=nil;self.cleanupPending=false
        warmSerial=warmSerial+1;warmAttempts=0;nextWarm=0
        iconCache={};frame=0;textReady=false;pixelStyleLogged=false
        classCache={};warmLibrary=nil;warmProbeCount,nextWarmProbe=0,0
    end
    return self
end
return M
