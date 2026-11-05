-- Model UE4SS's deferred native unregistration: fade callbacks stay installed
-- until their native function next runs. Reentry must not multiply that list
-- or keep any previous session alive through a callback closure.
local START='/Script/Engine.PlayerCameraManager:StartCameraFade'
local MANUAL='/Script/Engine.PlayerCameraManager:SetManualCameraFade'
local nextID=0
local function object(fields)
    nextID=nextID+1;local o=fields or {};o.id=nextID
    function o:IsValid()return true end
    function o:GetAddress()return self.id end
    return o
end
local function parameter(value)
    return {value=value,get=function(s)return s.value end,set=function(s,v)s.value=v end}
end
local function context(value)return {get=function()return value end}end
local function fixture(failManual)
    local callbacks,registrations,unregisters={},{},0
    FName=nil;NotifyOnNewObject=nil;FindAllOf=nil
    StaticFindObject=function(path)return (path==START or path==MANUAL)and object()or nil end
    RegisterHook=function(path,pre,post)
        registrations[path]=(registrations[path]or 0)+1
        if path==MANUAL and failManual then failManual=false;error('temporary registration failure')end
        callbacks[path]=callbacks[path]or {}
        callbacks[path][#callbacks[path]+1]={pre=pre,post=post}
        nextID=nextID+2;return nextID-1,nextID
    end
    UnregisterHook=function()unregisters=unregisters+1 end -- deliberately no immediate removal
    local guard=dofile('mod/Scripts/visual_guard.lua')
    local world=object()
    local function session()
        local cm=object({StopAllCameraShakes=function()end,StopCameraFade=function()end})
        return {world=world,pc=object({PlayerCameraManager=cm}),camera=object()},cm
    end
    local function fade(cm,expected)
        local from,to,duration,audio,hold=parameter(.2),parameter(1),parameter(2),parameter(true),parameter(true)
        for _,h in ipairs(callbacks[START]or {})do h.pre(context(cm),from,to,duration,parameter({}),audio,hold)end
        assert(to.value==expected and (expected~=0 or from.value==0 and duration.value==0 and not audio.value and not hold.value))
        local amount,sound=parameter(1),parameter(true)
        for _,h in ipairs(callbacks[MANUAL]or {})do h.pre(context(cm),amount,parameter({}),sound)end
        assert(amount.value==expected and (expected~=0 or not sound.value))
    end
    return guard,session,fade,callbacks,registrations,function()return unregisters end
end

do
    local guard,session,fade,callbacks,registrations,unregisters=fixture(false)
    local foreign=object()
    for cycle=1,30 do
        local s,cm=session();guard.update(s,cycle,nil)
        local weak=setmetatable({s.visualGuard},{__mode='v'})
        fade(cm,0);fade(foreign,1)
        if cycle%2==0 then guard.abandon(s)else guard.restore(s)end
        for _,path in ipairs({START,MANUAL})do
            assert(#callbacks[path]==1 and registrations[path]==1,'native fade callback pairs must stay bounded across30entries')
            callbacks[path][1].pre({get=function()error('inactive callback must not inspect any old UObject')end})
        end
        s=nil;collectgarbage('collect');collectgarbage('collect')
        assert(weak[1]==nil,'shared native callback must not retain the exited guard/session')
    end
    assert(unregisters()==0,'permanent inert fade callbacks must not be scheduled for deferred disposal')
end
print('PASS30repeat flights keep exactly2native fade pairs, release old guards under real deferred-unregister semantics, and reject foreign/inactive contexts')

do
    local guard,session,fade,callbacks,registrations=fixture(true)
    local first,oldCamera=session();guard.update(first,1,nil);guard.update(first,1.1,nil)
    assert(registrations[START]==1 and registrations[MANUAL]==1,'failed registration is not retried every frame')
    guard.restore(first)
    local second,newCamera=session();guard.update(second,2,nil)
    assert(registrations[START]==1 and registrations[MANUAL]==2 and #callbacks[MANUAL]==1,
        'next entry retries only the missing pair and does not duplicate the successful pair')
    fade(oldCamera,1);fade(newCamera,0)
    guard.restore(first);fade(newCamera,0) -- stale teardown cannot disarm the current guard
    guard.abandon(second)
    callbacks[START][1].pre({get=function()error('abandoned world must never be queried')end})
end
print('PASS partial registration failure retries only on next entry, replacement camera routes correctly, and stale teardown cannot disarm the new scope')
