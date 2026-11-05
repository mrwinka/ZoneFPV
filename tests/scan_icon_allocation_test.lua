-- Actual renderer/loader with the retained native-shaped UMG fixture. No game calls.
local sourcePath=arg[1]or'mod/Scripts/scan_view.lua'
local file=assert(io.open(sourcePath,'rb'));local text=file:read('a');file:close()
_G.__iconAllocationView=assert(load(text,'@mod/Scripts/scan_view.lua'))()
file=assert(io.open('tests/scan_view_test.lua','rb'));text=file:read('a');file:close()
local stop=assert(text:find('\ndo\n',1,true))
local prefix=text:sub(1,stop-1):gsub("local M=dofile%('mod/Scripts/scan_view.lua'%)",'local M=__iconAllocationView',1)
local H=assert(load(prefix..'\nreturn {setup=setup,marker=marker,object=object,methods=methods,M=M,fixture=function()return fixture end}',
    '@tests/scan_icon_allocation_test.lua'))()
local path='/Game/GameLite/FPS_Game/UIRemaster/UITextures/Binoculars/T_binocular_faction_icon_bandits.T_binocular_faction_icon_bandits'
local passed,failed=0,0
local function check(value,why)assert(value,why)end
local function test(name,body)
    local ok,why=xpcall(body,debug.traceback)
    if ok then passed=passed+1;print('PASS '..name)else failed=failed+1;print('FAIL '..name..': '..tostring(why))end
end
local function fixture(gate)
    local _,s=H.setup(false);local f=H.fixture();local logs={}
    f.unloadedIcons=true;f.texture.full='Texture2D '..path
    f.loadPolicy=function(wanted)if wanted==path then return f.texture end end
    local view=H.M.new(function(line)logs[#logs+1]=line end,gate or function(c)return c==s end)
    return view,s,f,logs
end
local function imports(f)return #(f.assetLoads or{})end
local function warm(view,s,now)
    check(type(view.prewarm)=='function','idle prewarm API missing')
    return view:prewarm(s,now)
end
local function render(view,s,marker)
    check(view:update(s,{marker or H.marker()},3440,1440),'current view unavailable')
    return assert(view.pool[1])
end
test('active callbacks never import textures and preserve readable group/distance/current geometry',function()
    local view,s,f=fixture();local m=H.marker();m.faction=1
    local item=render(view,s,m)
    check(imports(f)==0,'active view imported a faction texture')
    check(item.label.text=='Bandits  43 m'and item.icon.visibility==1,'missing icon must retain a readable group and distance')
    m.x=.65;render(view,s,m)
    check(math.abs(item.slot.anchors.Minimum.X-(m.x-m.width/2))<1e-12,'fallback marker must track current camera geometry')
    check(imports(f)==0,'repeated active frames imported a texture')
end)
test('one optional idle warm then active brush adoption without an import',function()
    local view,s,f=fixture();check(warm(view,s,0),'admitted bandit warm failed')
    check(imports(f)==1 and f.creates==0 and f.allocations==0,'idle warm must load one asset without creating UI')
    check(not warm(view,s,.1)and imports(f)==1,'warm cooldown must not batch imports')
    local item=render(view,s)
    check(item.icon.texture==f.texture and item.icon.visibility==3 and item.label.text=='43 m','validated warmed icon must keep its brush/normal distance')
    check(imports(f)==1 and not warm(view,s,2),'active session cannot perform idle imports')
    view:update(s,{{type=1,x=.4,y=.4,width=.1,height=.2,distance=9,faction=1,relation=2}},3440,1440)
    check(imports(f)==1 and view.assetHolders[1].texture==f.texture,'owned hidden brush must retain warmed texture')
end)
test('denied queued warm consumes no attempts or error logs',function()
    local allowed=false;local expected
    local view,s,f,logs=fixture(function(c)return allowed and c==expected end);expected=s
    for i=1,20 do check(not warm(view,s,i),'denied optional warm ran')end
    check(imports(f)==0 and f.creates==0,'denied work crossed a loader or widget boundary')
    for _,line in ipairs(logs)do check(not line:lower():find('unavailable',1,true),'queued icon created error log')end
    allowed=true;check(warm(view,s,21)and imports(f)==1,'denied queue exhausted actual acquisition attempts')
end)
test('owner retirement in loader discards result and leaves fallback usable',function()
    local current=true;local view,s,f=fixture(function()return current end)
    f.loadPolicy=function()current=false;return f.texture end
    check(not warm(view,s,0),'retired warm accepted an old result')
    local item=render(view,s)
    check(not item.icon.texture and item.label.text=='Bandits  43 m'and imports(f)==1,'retired warm cannot install old brush or retry during flight')
end)
test('admission callback retirement revokes the load boundary before import',function()
    for _,action in ipairs({'abandon','active'})do
        local view,s,f
        view,s,f=fixture(function(_,stage)
            if stage=='load'then
                if action=='abandon'then view:abandon()else view:update(s,{},3440,1440)end
            end
            return true
        end)
        check(not warm(view,s,0),'retired admission accepted a warm asset')
        check(imports(f)==0,'admission retirement crossed import boundary')
    end
end)
test('budget denial at the exact load boundary stays queued without an attempt or error',function()
    local allowLoad=false;local denied=0;local seen
    local view,s,f,logs=fixture(function(context,stage)
        seen=context
        if stage=='load'and not allowLoad then denied=denied+1;return false,'admission_deferred','fixture pressure' end
        return true
    end)
    for i=0,41 do check(not warm(view,s,i),'denied allocation boundary imported')end
    check(seen==s and denied==42 and imports(f)==0,'admission must recheck the exact context at each allocation boundary')
    check(#logs==1,'queued admission denial generated an icon error')
    allowLoad=true
    for i=42,55 do check(warm(view,s,i)==(i==42),'only the bandit fixture texture can become ready')end
    check(imports(f)==14 and render(view,s).icon.texture==f.texture,'deferrals exhausted an icon attempt or lost a permitted warm result')
end)
test('nested idle prewarm and throwing loader cannot wedge the single warm slot',function()
    local view,s,f=fixture();local nested
    f.loadPolicy=function()nested=warm(view,s,2);error('fixture loader error')end
    check(not warm(view,s,0)and nested==false and imports(f)==1,'nested or failed import escaped the one-slot guard')
    f.loadPolicy=function(wanted)if wanted==path then return f.texture end end
    for i=1,14 do warm(view,s,i+2)end
    check(render(view,s).icon.texture==f.texture and imports(f)==15,'throwing loader left the warm slot stuck or prevented the bounded retry')
end)
test('active publication during idle loader cancels old warm without nested imports',function()
    local view,s,f=fixture();local nested
    f.loadPolicy=function()nested=render(view,s);return f.texture end
    check(not warm(view,s,0),'in-flight idle result survived active publication')
    check(nested and not nested.icon.texture and nested.label.text=='Bandits  43 m','nested active view must use group fallback')
    for _=1,60 do render(view,s)end
    check(imports(f)==1,'nested/repeated active view retried a cold import')
end)
test('abandonment in loader cancels result without inspecting departed asset',function()
    local view,s,f=fixture()
    f.loadPolicy=function()
        view:abandon();f.texture.GetClass=function()error('departed warm asset inspected')end
        return f.texture
    end
    check(not warm(view,s,0),'abandoned idle import committed')
    check(#view.pool==0 and not view.shown,'abandon retained departed UI')
end)
test('wrong path/class or collected hints keep group fallback without active imports',function()
    for _,kind in ipairs({'path','class','collected'})do
        local view,s,f=fixture()
        if kind=='path'then f.texture.full='Texture2D /Game/Wrong.Wrong'end
        if kind=='class'then f.texture.class=f.meta end
        local ready=warm(view,s,0)
        if kind=='collected'then check(ready);f.texture.dead=true else check(not ready)end
        local before=imports(f);local item=render(view,s)
        check(imports(f)==before and not item.icon.texture and item.label.text=='Bandits  43 m','invalid hint lost group fallback or initiated a flight load')
    end
end)
test('missing renderer bindings cannot spend the optional import budget',function()
    local _,s,f=fixture();local saved=StaticConstructObject;StaticConstructObject=nil
    local view=H.M.new(nil,function()return true end);StaticConstructObject=saved
    check(not warm(view,s,0)and imports(f)==0,'disabled renderer imported unused icons')
end)
test('overlay third return forwards the exact current context and time to real view prewarm',function()
    local _,s,f=fixture();local overlay=dofile('mod/Scripts/scan_overlay.lua');local seen
    overlay.view=H.M
    local publish,abandon,prewarm=overlay.new('icon-warm-fixture/',{}, {},nil,function(context)
        seen=context;return context==s
    end)
    check(type(publish)=='function'and type(abandon)=='function'and type(prewarm)=='function','public scanner API lost a lifecycle function')
    check(prewarm(s,0)and seen==s and imports(f)==1,'overlay did not forward real prewarm admission')
    abandon();check(f.creates==0,'idle warm or abandon constructed UI')
end)
print(string.format('RESULT icon allocation %d passed %d failed',passed,failed))
check(failed==0,'icon allocation regression groups failed')
