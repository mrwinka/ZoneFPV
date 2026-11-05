-- Actual loader; native-shaped FNames and callable UFunction userdata.
-- The byte-copy defect is independently pinned in the exact DLL/EXE report.
local modulePath=arg and arg[1]or'mod/Scripts/asset_loader.lua'
local M=dofile(modulePath)
local FACE='/Game/_STALKER2/SkeletalMeshes/characters/_fac/fac_30_19/SK_fac_30_19.SK_fac_30_19'
local PACKAGE,ASSET=FACE:match('^(.*)%.([^%.]+)$')
local groups=0
local function test(name,fn)fn();groups=groups+1;print('PASS '..name)end
local function fixture(options)
    options=options or{}
    local active=true;local events={};local handles={};local registryLoads,softLoads=0,0
    local function touch(name)
        assert(active,'old native/member access after retirement: '..name)
        events[#events+1]=name
        if options.retire==#events then active=false end
        if options.throw==name then error('injected '..name)end
    end
    local function object(name,methods)
        return setmetatable({},{__index=function(_,key)
            touch(name..'.lookup.'..key);return methods[key]
        end})
    end
    local function fname(text,label)
        local plain,number=text,0;local prefix,digits=text:match('^(.*)_(%d+)$')
        if digits and(#digits==1 or digits:sub(1,1)~='0')then plain,number=prefix,tonumber(digits)+1 end
        return object(label or'name',{
            type=function()touch((label or'name')..'.type');return options.badFName and'Object'or'FName'end,
            ToString=function(self)touch((label or'name')..'.string');return plain..(number>0 and'_'..(number-1)or'')end,
            GetNumber=function()return number end,
        }),{plain=plain,number=number}
    end
    local asset=object('result',{IsValid=function()touch('result.valid');return not options.invalidResult end})
    local function callable(name,body)
        local handle=assert(io.tmpfile());local original=getmetatable(handle);local mt={}
        for k,v in pairs(original)do mt[k]=v end
        local methods={type=function()touch(name..'.type');return options.badFunction==name and'UObject'or'UFunction'end,
            IsValid=function()touch(name..'.valid');return true end,
            GetFullName=function()touch(name..'.full');return'Function /Script/AssetRegistry.'..(options.wrongOwner==name and'Wrong.'or name)..(options.wrongOwner==name and name or'')end}
        mt.__index=function(_,key)touch(name..'.lookup.'..key);return methods[key]end
        mt.__call=function(_,...)touch(name..'.call');return body(...)end
        mt.__gc=function(value)debug.setmetatable(value,original);original.__gc(value)end
        debug.setmetatable(handle,mt);handles[#handles+1]={handle,original};return handle
    end
    local class=object('helperClass',{IsValid=function()touch('helperClass.valid');return true end,
        GetFullName=function()touch('helperClass.full');return'Class /Script/AssetRegistry.'..(options.badClass and'Wrong'or'AssetRegistryHelpers')end})
    local registry,helper
    local getData=callable('AssetRegistry.GetAssetByObjectPath',function(self,path,onDisk)
        assert(self==registry and onDisk==false,'legacy reflected registry signature differs')
        assert(path:ToString()==FACE and path:GetNumber()==20,'full object-path FName Number20 must enter query')
        if options.noData then return nil end
        if options.nonTable then return asset end
        local package=options.wrongPackage and'/Game/Wrong/Wrong'or PACKAGE
        local name=options.wrongName and'Other'or ASSET
        local values={PackageName=fname(package,'packageName'),AssetName=fname(name,'assetName')}
        return setmetatable({},{__index=function(_,key)touch('data.lookup.'..key);return values[key]end})
    end)
    local getRegistry=callable('AssetRegistryHelpers.GetAssetRegistry',function(self)assert(self==helper);return registry end)
    local getAsset=callable('AssetRegistryHelpers.GetAsset',function(self,data)
        assert(self==helper);registryLoads=registryLoads+1
        assert(data.PackageName:ToString()==PACKAGE and data.PackageName:GetNumber()==20,'numbered head package must preserve Number20')
        assert(data.AssetName:ToString()==ASSET and data.AssetName:GetNumber()==20)
        if options.noResult then return nil end
        return asset
    end)
    registry=object('registry',{IsValid=function()touch('registry.valid');return true end,GetAssetByObjectPath=getData})
    helper=object('helper',{IsValid=function()touch('helper.valid');return true end,GetClass=function()touch('helper.class');return class end,
        GetAssetRegistry=getRegistry,GetAsset=getAsset})
    local soft={IsValid=function()return true end,MakeSoftObjectPath=function(_,path)return path end,
        Conv_SoftObjPathToSoftObjRef=function(_,path)
            local package,name=path:match('^(.*)%.([^%.]+)$');local _,raw=fname(package)
            -- Installed GET/SET copies0:8,8:4,16:8,FString24; PackageName.Number12 is omitted.
            return{package=raw.plain,name=name,number=0}
        end,
        LoadAsset_Blocking=function(_,ref)softLoads=softLoads+1;if ref.package==PACKAGE then return asset end end}
    StaticFindObject=function(path)
        touch('find.'..path)
        if path==FACE then if options.resident then return asset end;return nil end
        if path:find('AssetRegistryHelpers',1,true)then return helper end
        if path:find('KismetSystemLibrary',1,true)then return soft end
    end
    LoadAsset=function()touch('globalLoad');return nil,true,false end
    FName=function(path)touch('makeFName');return fname(path,'queryName')end
    local client=M.new(function(stage)
        if not active then return false end
        if stage=='load'and options.denied then return false,'admission_deferred','test_budget',{allowed=false}end
        return true
    end)
    local function run()
        if client.loadReflected then return client:loadReflected(FACE)end
        return client:load(FACE) -- exact previous path for semantic RED
    end
    local function close()for _,row in ipairs(handles)do debug.setmetatable(row[1],row[2]);row[1]:close()end end
    return{run=run,client=client,asset=asset,events=events,close=close,loads=function()return registryLoads,softLoads end,
        retire=function()active=false end}
end
test('numbered head package survives reflected FName and FAssetData route',function()
    local f=fixture();local result=f.run()
    assert(result==f.asset,'numbered head package must preserve Number20 through actual loader')
    local registry,soft=f.loads();assert(registry==1 and soft==0)
    assert(f.client:loadReflected(FACE)==f.asset and f.loads()==1,'positive reflected cache avoids another allocation')
    f.close()
end)
test('resident face uses no registry allocation and retired cache is not inspected',function()
    local f=fixture({resident=true});assert(f.run()==f.asset and f.loads()==0)
    f.retire();local before=#f.events;local value,why,fatal=f.run()
    assert(not value and why=='scope_changed'and fatal and #f.events==before);f.close()
end)
test('all native calls and member reads close on reentry',function()
    local clean=fixture();assert(clean.run()==clean.asset);local count=#clean.events;clean.close()
    for i=1,count do
        local f=fixture({retire=i});local value,why,fatal=f.run()
        assert(not value and why=='scope_changed'and fatal,'retirement at '..i..' '..tostring(f.events[i]))
        assert(#f.events==i,'native access continued after retirement at '..i);f.close()
    end
    print('PASS '..count..' reflected loader call/member retirement boundaries')
end)
test('metadata and typed FName mismatches stop before blocking load',function()
    for _,key in ipairs({'badClass','badFName','wrongPackage','wrongName','noData','nonTable'})do
        local f=fixture({[key]=true});local value=f.run();assert(not value and f.loads()==0,key..' reached blocking load');f.close()
    end
    for _,key in ipairs({'badFunction','wrongOwner'})do
        for _,name in ipairs({'AssetRegistryHelpers.GetAssetRegistry','AssetRegistry.GetAssetByObjectPath','AssetRegistryHelpers.GetAsset'})do
            local f=fixture({[key]=name});assert(not f.run()and f.loads()==0,key..' '..name);f.close()
        end
    end
end)
test('allocation admission is requested only for GetAsset',function()
    local f=fixture({denied=true});local value,why,fatal,reason,sample=f.run()
    assert(not value and why=='admission_deferred'and fatal==false and reason=='test_budget'and sample.allowed==false and f.loads()==0);f.close()
end)
test('callback faults and completed null/invalid results never enter old loaders',function()
    for _,name in ipairs({'find.'..FACE,'makeFName','AssetRegistryHelpers.GetAssetRegistry.call','AssetRegistry.GetAssetByObjectPath.call','AssetRegistryHelpers.GetAsset.call','packageName.string'})do
        local f=fixture({throw=name});local value,why,fatal=f.run()
        assert(not value and why=='callback_exception'and fatal,name);local _,soft=f.loads();assert(soft==0);f.close()
    end
    for _,key in ipairs({'noResult','invalidResult'})do
        local f=fixture({[key]=true});local value,why=f.run();local registry,soft=f.loads()
        assert(not value and why=='reflected GetAsset returned no object'and registry==1 and soft==0);f.close()
    end
end)
test('explicit scope and canonical object path required',function()
    assert(M.new():loadReflected(FACE)==nil)
    local f=fixture();local before=#f.events
    for _,path in ipairs({'','/Script/Engine.SkeletalMesh','/Game/NoObject','/Game/X.X:Sub'})do assert(not f.client:loadReflected(path))end
    assert(#f.events==before);f.close()
end)
print('PASS '..groups..' reflected numbered asset loader groups')
