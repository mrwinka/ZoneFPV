-- Explicit game-thread asset loading. Registry misses are distinct from errors;
-- cooked assets absent from the registry can use the engine's soft-load path.
local M={}
local function valid(o)local ok,v=pcall(function()return o and o:IsValid()end);return ok and v==true end
-- Optional diagnostic scope guard. Ordinary callers retain their old behavior.
-- A guarded call never falls through to another loader after any callback
-- exception or scope loss, and never validates an old returned wrapper.
local function guardedLoad(client,path,guard,residentOnly,softFirst)
    local stopped,deferred,denialReason,denialSample,allocationAttempted
    local function current(stage)
        local ok,value,kind,reason,sample=pcall(guard,stage)
        if not ok then stopped='guard_exception';return false end
        if value~=true then
            if stage=='load'and kind=='admission_deferred'then
                stopped='admission_deferred';deferred=not allocationAttempted
                denialReason,denialSample=reason,sample
            else stopped='scope_changed'end
            return false
        end
        return true
    end
    local function call(fn,stage,...)
        if stopped or not current(stage)then return false end
        if stage=='load'then allocationAttempted=true end -- intent before callback, including a throwing/partial loader
        local ok,a,b,c=pcall(fn,...)
        if not current()then return false end
        if not ok then stopped='callback_exception';return false end
        return true,a,b,c
    end
    local function method(object,key,...)
        local ok,fn=call(function()return object[key]end,nil)
        if not ok then return false end
        -- Reflected UE4SS UFunctions are callable userdata, not Lua functions.
        -- pcall below invokes __call under the same scope/exception guards.
        if fn==nil then stopped='method_unavailable';return false end
        return call(fn,key=='LoadAsset_Blocking'and'load'or nil,object,...)
    end
    local function isValid(object)
        if not object then return false end
        local ok,value=method(object,'IsValid')
        return ok and value==true
    end
    local function failed(why)return nil,stopped or why,stopped~=nil and not deferred,denialReason,denialSample end
    if not current()then return failed('scope_changed')end
    local cached=client.cache[path]
    if isValid(cached)then return cached end
    if stopped then return failed()end
    local ok,object=call(StaticFindObject,nil,path)
    if not ok then return failed()end
    if isValid(object)then client.cache[path]=object;return object end
    if stopped then return failed()end
    -- A resident probe never crosses an allocation boundary or looks up a
    -- fallback library. A clean miss carries no attempted acquisition.
    if residentOnly then return nil,'not_resident',false end
    if softFirst then
        -- Explicit opt-in for fixed cooked assets whose registry route is known
        -- to miss. Keep every callback inside the same pre/post scope guards.
        local library
        for _,libraryPath in ipairs({'/Script/Engine.Default__KismetSystemLibrary','/Script/Engine:Default__KismetSystemLibrary'})do
            local found,candidate=call(StaticFindObject,nil,libraryPath)
            if not found then return failed()end
            if isValid(candidate)then library=candidate;break end
            if stopped then return failed()end
        end
        if library then
            local made,softPath=method(library,'MakeSoftObjectPath',path)
            if not made then return failed()end
            if not softPath then stopped='partial_loader';return failed()end
            local converted,softRef=method(library,'Conv_SoftObjPathToSoftObjRef',softPath)
            if not converted then return failed()end
            if not softRef then stopped='partial_loader';return failed()end
            local loaded,result=method(library,'LoadAsset_Blocking',softRef)
            if not loaded then return failed()end
            if isValid(result)then client.cache[path]=result;return result end
            if stopped then return failed()end
            -- A completed null result is a clean miss. A non-null invalid
            -- wrapper is uncertain/partial and cannot authorize another loader.
            if result then stopped='partial_loader';return failed()end
        end
        -- Only no library or a completed clean soft miss reaches the registry.
        -- The allocation latch above stays set across this fallback, so a later
        -- admission denial can never become a retry of an attempted load.
        local found,didLoad
        ok,object,found,didLoad=call(LoadAsset,'load',path)
        if not ok then return failed()end
        if isValid(object)then client.cache[path]=object;return object end
        if stopped then return failed()end
        if object or didLoad==true then stopped='partial_loader';return failed()end
        return failed('registry fallback returned no object')
    end
    ok,object=call(LoadAsset,'load',path)
    if not ok then return failed()end
    if isValid(object)then client.cache[path]=object;return object end
    if stopped then return failed()end
    local library
    for _,libraryPath in ipairs({'/Script/Engine.Default__KismetSystemLibrary','/Script/Engine:Default__KismetSystemLibrary'})do
        local found,candidate=call(StaticFindObject,nil,libraryPath)
        if not found then return failed()end
        if isValid(candidate)then library=candidate;break end
        if stopped then return failed()end
    end
    if not library then return failed('KismetSystemLibrary unavailable')end
    local made,softPath=method(library,'MakeSoftObjectPath',path)
    if not made then return failed()end
    local converted,softRef=method(library,'Conv_SoftObjPathToSoftObjRef',softPath)
    if not converted then return failed()end
    local loaded,result=method(library,'LoadAsset_Blocking',softRef)
    if not loaded then return failed()end
    if isValid(result)then client.cache[path]=result;return result end
    return failed('blocking loader returned no object')
end
-- Explicit alternative for the installed UE4SS soft-pointer ABI. Its old
-- TSoftObjectPtr copy drops PackageName.Number on UE5.5 (e.g. SK_fac_30_19).
-- Reflected FAssetData uses runtime struct fields and full eight-byte FNames.
-- Keep this opt-in separate: existing registry/soft callers retain their order.
local function reflectedLoad(client,path,guard)
    local package,assetName
    if type(path)=='string'then package,assetName=path:match('^(/Game/[^:]+)%.([^./:]+)$')end
    if not package or not assetName then return nil,'invalid_object_path',true end
    local stopped,deferred,attempted,denialReason,denialSample
    local function current(stage)
        local ok,value,kind,reason,sample=pcall(guard,stage)
        if not ok then stopped='guard_exception';return false end
        if value~=true then
            if stage=='load'and kind=='admission_deferred'then
                stopped='admission_deferred';deferred=not attempted;denialReason,denialSample=reason,sample
            else stopped='scope_changed'end
            return false
        end
        return true
    end
    local function call(fn,stage,...)
        if stopped or not current(stage)then return false end
        if stage=='load'then attempted=true end
        local ok,value=pcall(fn,...)
        if not current()then return false end
        if not ok then stopped='callback_exception';return false end
        return true,value
    end
    local function member(object,key,...)
        local ok,fn=call(function()return object[key]end)
        if not ok then return false end
        if fn==nil then stopped='method_unavailable';return false end
        return call(fn,nil,object,...)
    end
    local function validObject(object)
        if not object then return false end
        local ok,value=member(object,'IsValid');return ok and value==true
    end
    local function failure(why)return nil,stopped or why,stopped~=nil and not deferred,denialReason,denialSample end
    local function metadata(object)
        local ok,full=member(object,'GetFullName')
        if ok and type(full)=='string'then return(full:match('^%S+%s+(/.+)$')or full):gsub(':','.')end
    end
    local function reflected(object,key,owner)
        local ok,fn=call(function()return object[key]end)
        if not ok or not fn then return end
        local typed,kind=member(fn,'type')
        if not typed or kind~='UFunction'or not validObject(fn)then return end
        if metadata(fn)~='/Script/AssetRegistry.'..owner..'.'..key then return end
        return fn
    end
    local function nameText(name)
        if not name then return end
        local ok,kind=member(name,'type')
        if not ok or kind~='FName'then return end
        local read,text=member(name,'ToString');if read and type(text)=='string'then return text end
    end
    if not current()then return failure()end
    local cached=client.cache[path]
    if validObject(cached)then return cached end
    if stopped then return failure()end
    local ok,resident=call(StaticFindObject,nil,path)
    if not ok then return failure()end
    if validObject(resident)then client.cache[path]=resident;return resident end
    if stopped then return failure()end
    local helper
    for _,helperPath in ipairs({'/Script/AssetRegistry.Default__AssetRegistryHelpers','/Script/AssetRegistry:Default__AssetRegistryHelpers'})do
        local found,candidate=call(StaticFindObject,nil,helperPath)
        if not found then return failure()end
        if validObject(candidate)then
            local got,class=member(candidate,'GetClass')
            if got and validObject(class)and metadata(class)=='/Script/AssetRegistry.AssetRegistryHelpers'then helper=candidate;break end
        end
        if stopped then return failure()end
    end
    if not helper then return failure('AssetRegistryHelpers unavailable')end
    local getRegistry=reflected(helper,'GetAssetRegistry','AssetRegistryHelpers')
    if not getRegistry then return failure('reflected GetAssetRegistry unavailable')end
    local got,registry=call(getRegistry,nil,helper)
    if not got then return failure()end
    if not validObject(registry)then return failure('asset registry unavailable')end
    local getData=reflected(registry,'GetAssetByObjectPath','AssetRegistry')
    local getAsset=not stopped and reflected(helper,'GetAsset','AssetRegistryHelpers')
    if not getData or not getAsset then return failure('reflected asset function unavailable')end
    local made,objectPath=call(FName,nil,path)
    if not made then return failure()end
    if nameText(objectPath)~=path then return failure('object path FName differs')end
    local queried,data=call(getData,nil,registry,objectPath,false)
    if not queried then return failure()end
    -- GetNonTrivialLocal of the generic StructProperty produces a Lua table.
    -- Read back the complete FNames before requesting the one blocking load.
    if type(data)~='table'then return failure('reflected asset data unavailable')end
    local readPackage,packageName=call(function()return data.PackageName end)
    if not readPackage then return failure()end
    if nameText(packageName)~=package then return failure('asset package differs')end
    local readAsset,name=call(function()return data.AssetName end)
    if not readAsset then return failure()end
    if nameText(name)~=assetName then return failure('asset name differs')end
    local loaded,result=call(getAsset,'load',helper,data)
    if not loaded then return failure()end
    if validObject(result)then client.cache[path]=result;return result end
    if stopped then return failure()end
    -- UObject(nullptr) is a truthy invalid wrapper in UE4SS. Either form is a
    -- completed miss here; this explicit route never falls into a soft loader.
    return failure('reflected GetAsset returned no object')
end
function M.new(guard)
    assert(guard==nil or type(guard)=='function','optional asset scope guard must be a function')
    local client={cache={}}
    function client:loadReflected(path)
        if not guard then return nil,'scope_guard_required',true end
        return reflectedLoad(self,path,guard)
    end
    function client:find(path)
        -- Use the same guarded member lookups and pre/post callback checks as
        -- load(), including cached-wrapper validation. Never retain a guard
        -- from another client or treat a pointer cache as current authority.
        return guardedLoad(self,path,guard or function()return true end,true)
    end
    function client:loadSoftFirst(path)
        -- This alternative ordering requires an explicit caller scope. Legacy
        -- load() remains registry-first, including its unguarded behavior.
        if not guard then return nil,'scope_guard_required',true end
        return guardedLoad(self,path,guard,false,true)
    end
    function client:load(path)
        if guard then return guardedLoad(self,path,guard)end
        local cached=self.cache[path]
        if valid(cached) then return cached end
        local ok,o=pcall(StaticFindObject,path)
        if ok and valid(o)then self.cache[path]=o;return o end
        local why={}
        local loaded,asset,found,didLoad=pcall(LoadAsset,path)
        if loaded and valid(asset)then self.cache[path]=asset;return asset end
        why[#why+1]=loaded and ('registry found='..tostring(found)..' loaded='..tostring(didLoad)) or tostring(asset)
        -- A wrong-thread error must not be followed by another engine loader.
        if not loaded and tostring(asset):lower():find('game thread',1,true)then return nil,table.concat(why,'; ')end
        local library
        for _,libraryPath in ipairs({'/Script/Engine.Default__KismetSystemLibrary','/Script/Engine:Default__KismetSystemLibrary'})do
            local libraryOK,candidate=pcall(StaticFindObject,libraryPath)
            if libraryOK and valid(candidate)then library=candidate;break end
        end
        if library then
            local blocked,result=pcall(function()
                local softPath=library:MakeSoftObjectPath(path)
                local softRef=library:Conv_SoftObjPathToSoftObjRef(softPath)
                return library:LoadAsset_Blocking(softRef)
            end)
            if blocked and valid(result)then self.cache[path]=result;return result end
            why[#why+1]=blocked and 'blocking loader returned no object' or tostring(result)
        else why[#why+1]='KismetSystemLibrary unavailable'end
        return nil,table.concat(why,'; ')
    end
    return client
end
return M
