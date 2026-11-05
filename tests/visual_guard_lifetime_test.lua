-- Native hook disposal is deferred in the shipped UE4SS host. All feedback
-- observers must stay bounded, release exited guards and route only fresh scope.
local paths={
    '/Script/Engine.PlayerCameraManager:StartCameraFade',
    '/Script/Engine.PlayerCameraManager:SetManualCameraFade',
    '/Script/Engine.PlayerCameraManager:StartCameraShake',
    '/Script/Engine.CameraModifier:EnableModifier',
    '/Script/Engine.MaterialInstanceDynamic:SetScalarParameterValue',
}
local id=0
local function object(fields)
    id=id+1;local o=fields or {};o.id=id
    function o:IsValid()return true end
    function o:GetAddress()return self.id end
    return o
end
local function param(v)return {value=v,get=function(s)return s.value end,set=function(s,x)s.value=x end}end
local function context(o)return {get=function()return o end}end
local function fixture()
    local callbacks,registrations,lookups={},{},{}
    local names,nextName={},0
    FName=function(name)
        if not names[name]then nextName=nextName+1;names[name]=nextName end
        return {GetComparisonIndex=function()return names[name]end}
    end
    FindAllOf=nil;NotifyOnNewObject=nil
    local functions={};for _,path in ipairs(paths)do functions[path]=object()end
    local parent=object({GetFName=function()return FName('MI_PP_Concussion')end})
    StaticFindObject=function(path)
        if functions[path]then lookups[path]=(lookups[path]or 0)+1;return functions[path]end
        if path=='/Game/_Stalker_2/Materials/PostProcess/Concussion/MI_PP_Concussion.MI_PP_Concussion'then return parent end
    end
    RegisterHook=function(path,pre,post)
        registrations[path]=(registrations[path]or 0)+1
        callbacks[path]=callbacks[path]or {};callbacks[path][#callbacks[path]+1]={pre=pre,post=post}
        id=id+2;return id-1,id
    end
    UnregisterHook=function()end -- Host keeps callbacks until a later native event.
    local guard=dofile('mod/Scripts/visual_guard.lua');guard.nativeBridge=nil
    local world=object()
    local function session()
        local cm=object({ModifierList={GetArrayNum=function()return 0 end},
            StopAllCameraShakes=function()end,StopCameraFade=function()end})
        return {world=world,pc=object({PlayerCameraManager=cm}),pawn=object(),camera=object()},cm
    end
    local function dispatch(s,cm)
        local foreign=object()
        for _,camera in ipairs({cm,foreign})do
            local wanted=camera==cm and 0 or 1
            local from,to,duration,color,audio,hold=param(1),param(1),param(1),param({}),param(true),param(true)
            for _,h in ipairs(callbacks[paths[1]])do h.pre(context(camera),from,to,duration,color,audio,hold)end
            assert(to.value==wanted)
            local amount=param(1)
            for _,h in ipairs(callbacks[paths[2]])do h.pre(context(camera),amount,color,audio)end
            assert(amount.value==wanted)
            local scale=param(1)
            for _,h in ipairs(callbacks[paths[3]])do h.pre(context(camera),param({}),scale,param(0),param({}))end
            assert(scale.value==wanted,'shake callback must use the current camera scope')
            local modifier=object({CameraOwner=camera,disabled=false,IsDisabled=function(o)return o.disabled end,
                DisableModifier=function(o)o.disabled=true end,EnableModifier=function(o)o.disabled=false end})
            for _,h in ipairs(callbacks[paths[4]])do h.pre(context(modifier));h.post(context(modifier))end
            assert(modifier.disabled==(camera==cm),'modifier callback must reject foreign cameras')
        end
        local mid=object({Parent=parent,K2_GetScalarParameterValue=function()return .7 end})
        local value=param(1)
        for _,h in ipairs(callbacks[paths[5]])do h.pre(context(mid),param(FName('ConcussionIntensity')),value)end
        assert(value.value==0,'shared material observer must keep the existing exact-parent filter')
    end
    local function inert()
        local poison={get=function()error('inactive observer inspected an old UObject or parameter')end}
        for _,path in ipairs(paths)do for _,h in ipairs(callbacks[path]or {})do
            h.pre(poison,poison,poison,poison,poison,poison,poison)
            if h.post then h.post(poison)end
        end end
    end
    return guard,session,dispatch,inert,callbacks,registrations,lookups
end

do
    local guard,session,dispatch,inert,callbacks,registrations,lookups=fixture()
    for cycle=1,30 do
        local s,cm=session();guard.update(s,cycle,nil)
        for _,path in ipairs(paths)do
            assert(registrations[path]==1 and #callbacks[path]==1 and lookups[path]==1,
                'repeat entry must not search/register another feedback observer: '..path)
        end
        dispatch(s,cm)
        local weak=setmetatable({s.visualGuard},{__mode='v'})
        if cycle%2==0 then guard.abandon(s)else guard.restore(s)end
        inert();s=nil;cm=nil;collectgarbage('collect');collectgarbage('collect')
        assert(weak[1]==nil,'persistent observer retained an exited guard/session')
    end
end
print('PASS all5 feedback observers keep one native pair and one function lookup over30entries, reject foreign scopes and release exited guards')

do
    local guard,session,dispatch,inert,callbacks,registrations,lookups=fixture()
    assert(type(guard.prepareHooks)=='function','idle observer preparation must be available')
    for step=1,5 do
        assert(guard.prepareHooks()==true)
        local count=0;for _,n in pairs(registrations)do count=count+n end
        assert(count==step,'one idle preparation may register at most one observer')
        inert()
    end
    assert(guard.prepareHooks()==false and guard.prepareHooks()==false,'ready idle path must be a no-op')
    local s,cm=session();guard.update(s,1,nil);dispatch(s,cm)
    for _,path in ipairs(paths)do assert(registrations[path]==1 and lookups[path]==1 and #callbacks[path]==1)end
    guard.restore(s);inert()
end
print('PASS idle preparation performs at most one inert native registration per existing tick; ready entry performs no repeated function search')

do
    local guard,session,dispatch,inert,callbacks=fixture()
    local first,cm=session();guard.update(first,1,nil)
    local modifier=object({CameraOwner=cm,disabled=false,IsDisabled=function(o)return o.disabled end,
        DisableModifier=function(o)o.disabled=true end,EnableModifier=function(o)o.disabled=false end})
    callbacks[paths[4]][1].pre(context(modifier))
    guard.restore(first)
    local replacement=session();replacement.pc.PlayerCameraManager=cm
    guard.update(replacement,2,nil)
    -- A native EnableModifier may finish after a guarded callback changed the
    -- flight scope. The post observer must acquire its own current baseline.
    callbacks[paths[4]][1].post(context(modifier))
    assert(modifier.disabled,'replacement guard owns current camera suppression')
    guard.restore(replacement)
    assert(not modifier.disabled,'post callback must not disable a modifier without a current restoration snapshot')
    inert()
end
print('PASS callback scope replacement takes a fresh modifier baseline before its post-write and restores it')
