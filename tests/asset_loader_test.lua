local M=dofile('mod/Scripts/asset_loader.lua')
local function object()return {IsValid=function()return true end}end
local asset,library=object(),object()
local registryCalls,blockingCalls=0,0
StaticFindObject=function(path)if path:find('KismetSystemLibrary',1,true)then return library end end
LoadAsset=function()registryCalls=registryCalls+1;return nil,false,false end
function library:MakeSoftObjectPath(path)assert(path=='/Game/Test.Test');return {path=path}end
function library:Conv_SoftObjPathToSoftObjRef(path)return {soft=path}end
function library:LoadAsset_Blocking(ref)
    assert(ref.soft.path=='/Game/Test.Test');blockingCalls=blockingCalls+1;return asset
end
local client=M.new()
assert(client:load('/Game/Test.Test')==asset and blockingCalls==1)
assert(client:load('/Game/Test.Test')==asset and blockingCalls==1 and registryCalls==1)
LoadAsset=function()return asset,true,true end
assert(M.new():load('/Game/Test.Test')==asset and blockingCalls==1)
LoadAsset=function()return nil,false,false end
StaticFindObject=function(path)if path=='/Script/Engine:Default__KismetSystemLibrary'then return library end end
assert(M.new():load('/Game/Test.Test')==asset and blockingCalls==2,'Colon-only native CDO lookup retains the same cooked soft-load fallback')
LoadAsset=function()error('Function LoadAsset can only be called from within the game thread')end
local result,why=M.new():load('/Game/Test.Test')
assert(not result and why:find('game thread',1,true) and blockingCalls==2)
LoadAsset=function()return nil,false,false end
function library:LoadAsset_Blocking()error('package unavailable')end
result,why=M.new():load('/Game/Test.Test');assert(not result and why:find('registry found=false') and why:find('package unavailable'))
-- Guarded path must stop before inspecting any object returned after retirement.
local guarded=0
for _,loss in ipairs({'find','load','valid','make','convert','blocking','lookup'})do
    local active=true;local calls={};local target,lib={},{}
    local function event(name)
        assert(active,'old wrapper/native access after '..loss..': '..name);calls[#calls+1]=name
        if loss==name then active=false end
    end
    function target:IsValid()event('valid');return true end
    function lib:IsValid()event('library_valid');return true end
    function lib:MakeSoftObjectPath(path)event('make');return {path=path}end
    function lib:Conv_SoftObjPathToSoftObjRef(path)event('convert');return path end
    function lib:LoadAsset_Blocking()event('blocking');return target end
    if loss=='lookup'then setmetatable(lib,{__index=function(_,key)
        if key=='MakeSoftObjectPath'then event('lookup');return function()error('retired method invoked')end end
    end});lib.MakeSoftObjectPath=nil end
    StaticFindObject=function(path)
        event(path=='/Game/Test.Test'and'find'or'library_find')
        if path:find('KismetSystemLibrary',1,true)then return lib end
        if loss=='find'then return target end
    end
    LoadAsset=function()event('load');if loss=='load'or loss=='valid'then return target end end
    local value,detail,fatal=M.new(function()return active end):load('/Game/Test.Test')
    assert(value==nil and fatal==true and detail=='scope_changed',loss..' must stop guarded fallback')
    assert(calls[#calls]==loss,'no next native/getter after '..loss)
    guarded=guarded+1
end
for _,which in ipairs({'find','load','valid','make'})do
    local calls={};local obj,lib={},{}
    local function touch(name)calls[#calls+1]=name;if name==which then error('callback fault')end end
    function obj:IsValid()touch('valid');return true end
    function lib:IsValid()touch('library_valid');return true end
    function lib:MakeSoftObjectPath()touch('make')end
    StaticFindObject=function(path)touch(path=='/Game/Test.Test'and'find'or'library_find');if path:find('KismetSystemLibrary',1,true)then return lib end end
    LoadAsset=function()touch('load');return which=='valid'and obj or nil end
    local value,detail,fatal=M.new(function()return true end):load('/Game/Test.Test')
    assert(value==nil and fatal==true and detail=='callback_exception'and calls[#calls]==which)
    guarded=guarded+1
end
do
    local active=true;local touches=0;local cached={IsValid=function()touches=touches+1;return true end}
    StaticFindObject=function()return cached end
    local loader=M.new(function()return active end)
    assert(loader:load('/Game/Test.Test')==cached);active=false;local before=touches
    local value,detail,fatal=loader:load('/Game/Test.Test')
    assert(not value and fatal and detail=='scope_changed'and touches==before,'retired cached wrapper never inspected')
    local value2,detail2,fatal2=M.new(function()error('scope callback exception')end):load('/Game/Test.Test')
    assert(not value2 and fatal2 and detail2=='guard_exception')
    guarded=guarded+1
end
do
    local loads=0
    StaticFindObject=function()end;LoadAsset=function()loads=loads+1 end
    local value,detail,fatal=M.new(function(stage)return stage~='load'end):load('/Game/Test.Test')
    assert(not value and fatal and detail=='scope_changed'and loads==0,'load-stage admission stops before allocation')
    guarded=guarded+1
end
do
    -- UE4SS reflected UFunctions are userdata with __call. A callable table
    -- models the same Lua call dispatch without loading any native module.
    local target={IsValid=function()return true end};local lib={IsValid=function()return true end}
    local function callable(fn)return setmetatable({},{__call=function(_,...)return fn(...)end})end
    lib.MakeSoftObjectPath=callable(function(self,path)assert(self==lib);return {path=path}end)
    lib.Conv_SoftObjPathToSoftObjRef=callable(function(self,path)assert(self==lib);return path end)
    lib.LoadAsset_Blocking=callable(function(self,ref)assert(self==lib and ref.path=='/Game/Test.Test');return target end)
    StaticFindObject=function(path)if path:find('KismetSystemLibrary',1,true)then return lib end end
    LoadAsset=function()return nil,false,false end
    assert(M.new(function()return true end):load('/Game/Test.Test')==target,'guarded reflected callable method supported')
    lib.MakeSoftObjectPath=false
    local value,detail,fatal=M.new(function()return true end):load('/Game/Test.Test')
    assert(not value and fatal and detail=='callback_exception','noncallable fails closed without unsafe fallback')
    guarded=guarded+1
end
do
    local allowed=false;local loads,finds=0,0;local target=object()
    StaticFindObject=function()finds=finds+1 end
    LoadAsset=function()loads=loads+1;return target end
    local loader=M.new(function(stage)
        if stage=='load'and not allowed then return false,'admission_deferred','physical_below_256',{ram=229}end
        return true
    end)
    local value,detail,fatal,reason,sample=loader:load('/Game/Test.Test')
    assert(not value and detail=='admission_deferred'and fatal==false and reason=='physical_below_256'and sample.ram==229)
    assert(loads==0 and finds==1,'PRE-load denial must stop without allocation or fallback')
    allowed=true;assert(loader:load('/Game/Test.Test')==target and loads==1 and finds==2,'fresh next-phase request can recover')
    assert(loader:load('/Game/Test.Test')==target and loads==1 and finds==2,'successful result is cached once')
    guarded=guarded+1
end
do
    local loads,blocked,checks=0,0,0;local lib=object()
    function lib:MakeSoftObjectPath(path)return path end
    function lib:Conv_SoftObjPathToSoftObjRef(path)return path end
    function lib:LoadAsset_Blocking()blocked=blocked+1;error('denied fallback invoked')end
    StaticFindObject=function(path)if path:find('KismetSystemLibrary',1,true)then return lib end end
    LoadAsset=function()loads=loads+1 end
    local value,detail,fatal=M.new(function(stage)
        if stage=='load'then checks=checks+1;if checks==2 then return false,'admission_deferred','physical_below_256'end end
        return true
    end):load('/Game/Test.Test')
    assert(not value and detail=='admission_deferred'and fatal==true and loads==1 and blocked==0 and checks==2,
        'an earlier attempted loader makes later admission loss terminal')
    guarded=guarded+1
end
do
    local after=false;local loads,queries=0,0
    local target={IsValid=function()queries=queries+1;error('returned old wrapper inspected')end}
    StaticFindObject=function()end
    LoadAsset=function()loads=loads+1;after=true;return target end
    local value,detail,fatal=M.new(function()
        if after then return false,'admission_deferred','physical_below_256'end
        return true
    end):load('/Game/Test.Test')
    assert(not value and detail=='scope_changed'and fatal==true and loads==1 and queries==0,
        'post-callback cancellation cannot be reclassified as a safe PRE-load wait')
    guarded=guarded+1
end
print('PASS cached native asset load, cooked registry-miss fallback, wrong-thread rejection and exact diagnostics')
print('PASS '..guarded..' guarded asset load scope/exception/cache/admission contracts')
local residentContracts=0
do
    local target=object();local finds,loads,loadChecks=0,0,0
    StaticFindObject=function(path)assert(path=='/Game/Resident.Resident');finds=finds+1;return target end
    LoadAsset=function()loads=loads+1;error('resident probe attempted allocation')end
    local loader=M.new(function(stage)if stage=='load'then loadChecks=loadChecks+1 end;return true end)
    assert(loader:find('/Game/Resident.Resident')==target and finds==1)
    assert(loader:find('/Game/Resident.Resident')==target and finds==1,'positive cache is revalidated without another registry lookup')
    assert(loader:load('/Game/Resident.Resident')==target and finds==1,'guarded load shares the revalidated resident cache')
    assert(loads==0 and loadChecks==0,'probe must not request allocation admission')
    residentContracts=residentContracts+1
end
do
    for _,invalid in ipairs({false,{IsValid=function()return false end}})do
        local finds,loads=0,0
        StaticFindObject=function(path)assert(not path:find('KismetSystemLibrary',1,true));finds=finds+1;return invalid or nil end
        LoadAsset=function()loads=loads+1;error('resident miss attempted allocation')end
        local value,detail,fatal=M.new(function(stage)assert(stage~='load');return true end):find('/Game/Missing.Missing')
        assert(value==nil and detail=='not_resident'and fatal==false and finds==1 and loads==0,
            'nil and invalid resident results are clean misses without fallback or ownership')
    end
    residentContracts=residentContracts+1
end
do
    local oldValid=true;local old={IsValid=function()return oldValid end};local fresh=object();local finds=0
    StaticFindObject=function()finds=finds+1;return finds==1 and old or fresh end
    LoadAsset=function()error('invalid resident cache attempted allocation')end
    local loader=M.new(function()return true end)
    assert(loader:find('/Game/Resident.Resident')==old);oldValid=false
    assert(loader:find('/Game/Resident.Resident')==fresh and finds==2,'invalid cached wrapper must not hide a fresh resident result')
    residentContracts=residentContracts+1
end
for _,loss in ipairs({'before','find','lookup','valid'})do
    local active=loss~='before';local calls={};local target={}
    local function event(name)
        assert(active,'old resident access after '..loss..': '..name);calls[#calls+1]=name
        if name==loss then active=false end
    end
    setmetatable(target,{__index=function(_,key)
        if key=='IsValid'then event('lookup');return function()event('valid');return true end end
    end})
    StaticFindObject=function()event('find');return target end
    LoadAsset=function()error('retired resident probe attempted allocation')end
    local value,detail,fatal=M.new(function()return active end):find('/Game/Resident.Resident')
    assert(value==nil and detail=='scope_changed'and fatal==true)
    assert(loss=='before'and #calls==0 or calls[#calls]==loss,'no next resident native/getter after '..loss)
    residentContracts=residentContracts+1
end
for _,fault in ipairs({'find','lookup','valid'})do
    local calls={};local target={}
    local function event(name)calls[#calls+1]=name;if name==fault then error('resident callback fault')end end
    setmetatable(target,{__index=function(_,key)
        if key=='IsValid'then event('lookup');return function()event('valid');return true end end
    end})
    StaticFindObject=function()event('find');return target end
    LoadAsset=function()error('failed resident probe attempted allocation')end
    local value,detail,fatal=M.new(function()return true end):find('/Game/Resident.Resident')
    assert(value==nil and detail=='callback_exception'and fatal==true and calls[#calls]==fault,
        'resident callback exception must stay fatal without a fallback')
    residentContracts=residentContracts+1
end
do
    local active=true;local touches=0;local target={IsValid=function()touches=touches+1;return true end}
    StaticFindObject=function()return target end
    LoadAsset=function()error('cached resident probe attempted allocation')end
    local loader=M.new(function()return active end)
    assert(loader:find('/Game/Resident.Resident')==target);active=false;local before=touches
    local value,detail,fatal=loader:find('/Game/Resident.Resident')
    assert(value==nil and detail=='scope_changed'and fatal==true and touches==before,'retired resident cache cannot inspect its wrapper')
    value,detail,fatal=M.new(function()error('resident guard fault')end):find('/Game/Resident.Resident')
    assert(value==nil and detail=='guard_exception'and fatal==true)
    residentContracts=residentContracts+1
end
do
    local target=object();StaticFindObject=function()return target end
    LoadAsset=function()error('unguarded resident probe attempted allocation')end
    assert(M.new():find('/Game/Resident.Resident')==target,'ordinary resident lookup also has no allocation fallback')
    StaticFindObject=function()return nil end
    local value,detail,fatal=M.new():find('/Game/Missing.Missing')
    assert(value==nil and detail=='not_resident'and fatal==false)
    residentContracts=residentContracts+1
end
print('PASS '..residentContracts..' resident-only probe cache/scope/exception/no-allocation contracts')

local softFirstContracts=0
do
    local paths={
        '/ZoneFPVThermal/Thermal/M_PP_ThermalStencilComposite.M_PP_ThermalStencilComposite',
        '/ZoneFPVThermal/Thermal/M_ThermalEncoder.M_ThermalEncoder',
        '/ZoneFPVThermal/Thermal/BP_ThermalRetentionHolder.BP_ThermalRetentionHolder_C',
    }
    local registry,blocking=0,0;local lib=object();local handles={}
    -- A real full userdata with __call, as used by reflected UE4SS UFunctions.
    -- Its original file metatable is retained so close/GC remain ordinary Lua IO.
    local function callable(fn)
        local handle=assert(io.tmpfile());local original=getmetatable(handle);local mt={};for k,v in pairs(original)do mt[k]=v end
        mt.__gc=function(value)debug.setmetatable(value,original);original.__gc(value)end
        mt.__call=function(_,...)return fn(...)end;debug.setmetatable(handle,mt);handles[#handles+1]={handle,original}
        assert(type(handle)=='userdata');return handle
    end
    lib.MakeSoftObjectPath=callable(function(self,path)assert(self==lib);return {path=path}end)
    lib.Conv_SoftObjPathToSoftObjRef=callable(function(self,path)assert(self==lib);return {soft=path}end)
    lib.LoadAsset_Blocking=callable(function(self,ref)
        assert(self==lib and ref.soft.path==paths[blocking+1]);blocking=blocking+1;return object()
    end)
    StaticFindObject=function(path)if path=='/Script/Engine.Default__KismetSystemLibrary'then return lib end end
    LoadAsset=function()registry=registry+1;return nil,false,false end
    local loader=M.new(function()return true end)
    for _,path in ipairs(paths)do assert((loader.loadSoftFirst or loader.load)(loader,path))end
    for _,row in ipairs(handles)do debug.setmetatable(row[1],row[2]);row[1]:close()end
    print('SOFT_FIRST_TRACE fixed_assets=3 registry='..registry..' blocking='..blocking..' callable_userdata=3')
    assert(registry==0 and blocking==3,'dedicated soft success must not first invoke failing registry loader')
    softFirstContracts=softFirstContracts+1
end

local function softFixture(loss,fault)
    local state={active=loss~='before',calls={},registry=0,blocking=0,queries=0}
    local function event(name)
        assert(state.active,'old native/wrapper access after '..tostring(loss)..': '..name)
        state.calls[#state.calls+1]=name
        if name==fault then error('soft callback fault')end
        if name==loss then state.active=false end
    end
    local target,lib={},{};state.target,state.lib=target,lib
    function target:IsValid()state.queries=state.queries+1;event('valid');return true end
    function lib:IsValid()event('library_valid');return true end
    function lib:MakeSoftObjectPath(path)event('make');return {path=path}end
    function lib:Conv_SoftObjPathToSoftObjRef(path)event('convert');return path end
    function lib:LoadAsset_Blocking()state.blocking=state.blocking+1;event('blocking');return target end
    if loss=='lookup'or fault=='lookup'then
        local make=lib.MakeSoftObjectPath;lib.MakeSoftObjectPath=nil
        setmetatable(lib,{__index=function(_,key)if key=='MakeSoftObjectPath'then event('lookup');return make end end})
    end
    StaticFindObject=function(path)
        event(path=='/Game/Test.Test'and'find'or'library_find')
        if path:find('KismetSystemLibrary',1,true)then return lib end
        if loss=='find'then return target end
    end
    LoadAsset=function()state.registry=state.registry+1;event('registry');return target,true,true end
    state.event=event;return state
end
for _,loss in ipairs({'before','find','library_find','library_valid','lookup','make','convert','blocking','valid'})do
    local state=softFixture(loss)
    local value,detail,fatal=M.new(function()return state.active end):loadSoftFirst('/Game/Test.Test')
    assert(not value and fatal==true and detail=='scope_changed'and state.registry==0)
    assert(loss=='before'and #state.calls==0 or state.calls[#state.calls]==loss,'no next soft native/getter after '..loss)
    softFirstContracts=softFirstContracts+1
end
for _,fault in ipairs({'find','library_find','library_valid','lookup','make','convert','blocking','valid'})do
    local state=softFixture(nil,fault)
    local value,detail,fatal=M.new(function()return true end):loadSoftFirst('/Game/Test.Test')
    assert(not value and fatal==true and detail=='callback_exception'and state.registry==0 and state.calls[#state.calls]==fault,
        'callback fault must not authorize registry fallback: '..fault)
    softFirstContracts=softFirstContracts+1
end
do
    local state=softFixture();local allowed=false
    local loader=M.new(function(stage)
        if stage=='load'and not allowed then return false,'admission_deferred','physical_below_256',{ram=229}end
        return true
    end)
    local value,detail,fatal,reason,sample=loader:loadSoftFirst('/Game/Test.Test')
    assert(not value and detail=='admission_deferred'and fatal==false and reason=='physical_below_256'and sample.ram==229)
    assert(state.blocking==0 and state.registry==0,'PRE-load wait cannot attempt either loader')
    allowed=true;assert(loader:loadSoftFirst('/Game/Test.Test')==state.target and state.blocking==1 and state.registry==0)
    assert(loader:loadSoftFirst('/Game/Test.Test')==state.target and state.blocking==1,'freshly validated positive cache avoids another load')
    softFirstContracts=softFirstContracts+1
end
do
    local state=softFixture();local loader=M.new(function()return state.active end)
    assert(loader:loadSoftFirst('/Game/Test.Test')==state.target);state.active=false;local before=state.queries
    local value,detail,fatal=loader:loadSoftFirst('/Game/Test.Test')
    assert(not value and fatal and detail=='scope_changed'and state.queries==before and state.registry==0,
        'retired cached soft wrapper must not be inspected')
    softFirstContracts=softFirstContracts+1
end
do
    local state=softFixture();local checks=0
    function state.lib:LoadAsset_Blocking()state.blocking=state.blocking+1;return nil end
    local value,detail,fatal=M.new(function(stage)
        if stage=='load'then checks=checks+1;if checks==2 then return false,'admission_deferred','commit_below_2048'end end
        return true
    end):loadSoftFirst('/Game/Test.Test')
    assert(not value and fatal==true and detail=='admission_deferred'and state.blocking==1 and state.registry==0 and checks==2,
        'completed soft miss still attempted a loader; later PRE-registry denial is terminal')
    softFirstContracts=softFirstContracts+1
end
for _,partial in ipairs({'make','convert','invalid_result','missing_method'})do
    local state=softFixture()
    if partial=='make'then function state.lib:MakeSoftObjectPath()return nil end
    elseif partial=='convert'then function state.lib:Conv_SoftObjPathToSoftObjRef()return nil end
    elseif partial=='invalid_result'then function state.target:IsValid()return false end
    else state.lib.MakeSoftObjectPath=nil end
    local value,detail,fatal=M.new(function()return true end):loadSoftFirst('/Game/Test.Test')
    assert(not value and fatal and detail==(partial=='missing_method'and'method_unavailable'or'partial_loader')and state.registry==0,
        'partial/missing soft method cannot fall through: '..partial)
    softFirstContracts=softFirstContracts+1
end
for _,miss in ipairs({'no_library','blocking_nil','colon_library'})do
    local state=softFixture();local finds=0
    StaticFindObject=function(path)
        if path:find('KismetSystemLibrary',1,true)then
            finds=finds+1
            if miss=='colon_library'and path=='/Script/Engine:Default__KismetSystemLibrary'then return state.lib end
            if miss=='blocking_nil'then return state.lib end
        end
    end
    if miss=='blocking_nil'then function state.lib:LoadAsset_Blocking()state.blocking=state.blocking+1;return nil end end
    local value=M.new(function()return true end):loadSoftFirst('/Game/Test.Test')
    assert(value==state.target)
    if miss=='colon_library'then assert(finds==2 and state.registry==0 and state.blocking==1)
    else assert(state.registry==1 and state.blocking==(miss=='blocking_nil'and 1 or 0))end
    softFirstContracts=softFirstContracts+1
end
for _,failure in ipairs({'exception','scope','partial_flag','invalid_wrapper'})do
    local state=softFixture()
    function state.lib:LoadAsset_Blocking()state.blocking=state.blocking+1;return nil end
    LoadAsset=function()
        state.registry=state.registry+1
        if failure=='exception'then error('registry callback fault')end
        if failure=='scope'then state.active=false;return state.target end
        if failure=='partial_flag'then return nil,true,true end
        function state.target:IsValid()return false end;return state.target,false,false
    end
    local value,detail,fatal=M.new(function()return state.active end):loadSoftFirst('/Game/Test.Test')
    local expected=failure=='exception'and'callback_exception'or failure=='scope'and'scope_changed'or'partial_loader'
    assert(not value and fatal and detail==expected and state.registry==1 and state.blocking==1)
    if failure=='scope'then assert(state.queries==0,'returned registry wrapper is not inspected after cancellation')end
    softFirstContracts=softFirstContracts+1
end
do
    local state=softFixture();local value,detail,fatal=M.new():loadSoftFirst('/Game/Test.Test')
    assert(not value and detail=='scope_guard_required'and fatal and #state.calls==0 and state.registry==0)
    value,detail,fatal=M.new(function()error('scope callback fault')end):loadSoftFirst('/Game/Test.Test')
    assert(not value and detail=='guard_exception'and fatal and #state.calls==0)
    softFirstContracts=softFirstContracts+1
end
print('PASS '..softFirstContracts..' opt-in soft-first scope/admission/callable-userdata/clean-fallback contracts')
