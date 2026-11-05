-- Actual sensory module + owner_context; protected public callable/TArray models.
local source=arg[1] or 'mod/Scripts/visual_guard.lua'
local CNPP='/Game/_Stalker_2/Materials/PostProcess/Archanomaly/MI_Archianomaly_Proto_Inst.MI_Archianomaly_Proto_Inst'
local FARADAY='/Game/_Stalker_2/Materials/PostProcess/Faraday/PPI_Faraday.PPI_Faraday'
local AUDIO='/Game/_STALKER2/Audio/WwiseAudio/Events/DLC-1/AudioScatterer/AS_IronForest/SFX_AS_IronForest_FaradayDetails_2D.SFX_AS_IronForest_FaradayDetails_2D'
local HOOK='/Script/Engine.PostProcessComponent:AddOrUpdateBlendable'
local total=0
local function test(name,fn)fn();total=total+1;print('PASS '..name)end
local function loadGuard()
    local f=assert(io.open(source,'rb'));local text=f:read('a');f:close()
    local block=text:match('%-%- BEGIN FPV SENSORY GUARD\r?\n(.-)\r?\n%-%- END FPV SENSORY GUARD')
    if block then
        return assert(load(block..'\nreturn sensoryGuard','@mod/Scripts/visual_guard.lua'))()
    end
    -- Exact installed pre-feature source control, using its original chunk
    -- directory for existing sibling dependencies. No synthetic no-op module.
    return assert(load(text,'@mod/Scripts/visual_guard.lua'))()
end
local function fixture()
    local f={nextID=100,calls={},trace={},writes={},hookRegistrations=0,poison=false,classes={},audioStops={}}
    local function hit(label)
        if f.poison then error('departed UObject accessed: '..label)end
        f.calls[label]=(f.calls[label]or 0)+1;f.trace[#f.trace+1]=label
        if f.onHit then f.onHit(label,f.calls[label])end
    end
    local function callable(label,fn)
        return setmetatable({}, {__metatable='protected native callable',__call=function(_,...)hit(label);return fn(...)end})
    end
    local object
    local function class(name)
        if not f.classes[name]then f.classes[name]=object(name..'Class',{},'Class')end
        return f.classes[name]
    end
    object=function(name,fields,kind)
        f.nextID=f.nextID+1
        local state={id=f.nextID,name=name,valid=true,flags=0,fields=fields or {},kind=kind or 'Actor'}
        local o={};state.object=o
        local methods={
            IsValid=callable(name..'.IsValid',function()return state.valid end),
            HasAnyFlags=callable(name..'.HasAnyFlags',function(_,mask)return state.flags&mask~=0 end),
            GetAddress=callable(name..'.GetAddress',function()return state.id end),
            GetFName=callable(name..'.GetFName',function()return state.name end),
            GetName=callable(name..'.GetName',function()return state.name end),
            GetFullName=callable(name..'.GetFullName',function()return state.kind..' '..(state.fields.path or name)end),
            GetPathName=callable(name..'.GetPathName',function()return state.fields.path or name end),
            GetClass=callable(name..'.GetClass',function()return class(state.kind)end),
            GetWorld=callable(name..'.GetWorld',function()return state.fields.world or f.world end),
            GetOuter=callable(name..'.GetOuter',function()return state.fields.outer end),
            GetOwner=callable(name..'.GetOwner',function()return state.fields.owner end),
            IsActorBeingDestroyed=callable(name..'.IsActorBeingDestroyed',function()return false end),
        }
        setmetatable(o,{__metatable='protected UObject',__index=function(_,key)
            hit(name..'.read:'..key)
            return state.fields[key]~=nil and state.fields[key]or methods[key]
        end,__newindex=function()error('unexpected UObject mutation')end})
        return o,state
    end
    f.object=object
    f.world=object('world',{bIsTearingDown=false},'World')
    f.foreignWorld=object('foreignWorld',{bIsTearingDown=false},'World')
    f.pawn=object('pawn',{world=f.world},'Pawn')
    f.pcm=object('pcm',{},'PlayerCameraManager')
    f.pc,f.pcState=object('pc',{world=f.world,Pawn=f.pawn,PlayerCameraManager=f.pcm},'PlayerController')
    f.manager,f.managerState=object('manager',{PlayerCameraManager=f.pcm,world=f.world},'CameraManager')
    f.foreignPCM=object('foreignPCM',{},'PlayerCameraManager')
    f.foreignManager=object('foreignManager',{PlayerCameraManager=f.foreignPCM,world=f.foreignWorld},'CameraManager')
    f.cnpp=object('cnppAsset',{path=CNPP},'MaterialInstanceConstant')
    f.faraday=object('faradayAsset',{path=FARADAY},'MaterialInstanceConstant')
    f.weatherMaterial=object('weatherMaterial',{},'MaterialInstanceConstant')
    f.thermalMaterial=object('thermalMaterial',{},'MaterialInstanceConstant')
    function f.mid(name,parent,outer)
        return object(name,{Parent=parent,outer=outer or f.manager},'MaterialInstanceDynamic')
    end
    f.cnppMID=f.mid('cnppMID',f.cnpp)
    f.faradayMID=f.mid('faradayMID',f.faraday)
    f.foreignMID=f.mid('foreignMID',f.cnpp,f.foreignManager)
    f.decoy=object('nameOnlyDecoy',{path='/Foreign/MI_Archianomaly_Proto_Inst.MI_Archianomaly_Proto_Inst'},'MaterialInstanceConstant')
    f.decoyMID=f.mid('decoyMID',f.decoy)
    -- Exact current reflected2bd API: ActionType,Actor,PlayingID,TransitionDuration,FadeCurve.
    f.audioPackage=object('faradayPackage',{path=AUDIO:match('^(.-)%.')},'Package')
    f.audioEvent=object('faradayEvent',{path=AUDIO,outer=f.audioPackage,ExecuteAction=callable('faradayEvent.ExecuteAction',function(_,action,actor,playingID,transition,curve)
        f.audioStops[#f.audioStops+1]={action=action,actor=actor,transition=transition,curve=curve,playingID=playingID}
        return 1
    end)},'AkAudioEvent')
    function f.row(name,material,weight)
        f.nextID=f.nextID+1
        local state={object=material,weight=weight,id=f.nextID,name=name};local row={}
        local address=callable(name..'.GetAddress',function()return state.id end)
        setmetatable(row,{__metatable='native FWeightedBlendable',__index=function(_,key)
            hit(name..'.read:'..key)
            if key=='Object'then return state.object elseif key=='Weight'then return state.weight
            elseif key=='GetAddress'then return address end
        end,__newindex=function(_,key,value)
            hit(name..'.write:'..key);assert(key=='Weight','only exact entry.Weight may be written')
            f.writes[#f.writes+1]={name=name,value=value,old=state.weight}
            if not f.firstWriteOwnerCount then f.firstWriteOwnerCount=f.calls['component.GetOwner']or 0 end
            state.weight=value
        end})
        return row,state
    end
    f.cnppRow,f.cnppState=f.row('cnppRow',f.cnppMID,.75)
    f.faradayRow,f.faradayState=f.row('faradayRow',f.faradayMID,.4)
    f.weatherRow,f.weatherState=f.row('weatherRow',f.weatherMaterial,.23)
    f.thermalRow,f.thermalState=f.row('thermalRow',f.thermalMaterial,.61)
    f.foreignRow,f.foreignState=f.row('foreignRow',f.foreignMID,.8)
    f.decoyRow,f.decoyState=f.row('decoyRow',f.decoyMID,.9)
    f.rows={f.cnppRow,f.weatherRow,f.faradayRow,f.thermalRow,f.foreignRow,f.decoyRow}
    local arrays={GetArrayNum=callable('array.GetArrayNum',function()return #f.rows end),
        GetArrayAddress=callable('array.GetArrayAddress',function()return 0x3000 end),
        GetArrayDataAddress=callable('array.GetArrayDataAddress',function()return 0x4000 end)}
    f.array=setmetatable({}, {__metatable='TArray',__index=function(_,key)
        if type(key)=='number'then
            hit('array.index:'..key);assert(key>=1 and key<=#f.rows,'UE4SS LuaTArray is1-based, source subtracts1')
            return f.rows[key]
        end
        hit('array.read:'..key);return arrays[key]
    end,__newindex=function()error('array/container rewrite forbidden')end})
    f.weather,f.weatherStateObject=object('weather',{world=f.world},'WeatherController')
    f.component,f.componentState=object('component',{owner=f.weather,Settings={WeightedBlendables={Array=f.array}}},'PostProcessComponent')
    f.weatherStateObject.fields.PostProcess=f.component
    f.foreignWeather=object('foreignWeather',{world=f.foreignWorld,PostProcess=f.component},'WeatherController')
    f.wrongOwnerWeather=object('wrongOwnerWeather',{world=f.world,PostProcess=f.component},'WeatherController')
    f.managers={f.foreignManager,f.manager};f.weathers={f.foreignWeather,f.wrongOwnerWeather,f.weather}
    StaticFindObject=function(path)
        hit('lookup:'..tostring(path))
        if path==CNPP then return f.cnpp elseif path==FARADAY then return f.faraday elseif path==AUDIO then return f.audioEvent end
        error('unapproved asset/class/MPC lookup: '..tostring(path))
    end
    FindAllOf=function(name)
        hit('find:'..name)
        if name=='CameraManager'then return f.managers elseif name=='WeatherController'then return f.weathers end
        error('global material/volume inventory forbidden: '..tostring(name))
    end
    RegisterHook=function(path,pre)
        hit('register:'..path);assert(path==HOOK);f.hookRegistrations=f.hookRegistrations+1;f.hook=pre;return 1,2
    end
    f.module=loadGuard()
    f.s={world=f.world,pc=f.pc,pawn=f.pawn,camera=object('fpvCamera',{},'CameraActor')}
    function f.update(now)f.module.update(f.s,now or 0)end
    function f.restore()f.module.restore(f.s)end
    function f.parameter(value,label)
        local p={value=value}
        p.get=callable(label..'.get',function()return p.value end)
        p.set=callable(label..'.set',function(_,v)p.value=v end)
        return p
    end
    function f.hookWeight(material,value,component)
        assert(f.hook,'expected exact blendable hook')
        local weight=f.parameter(value,'hookWeight')
        f.hook(f.parameter(component or f.component,'hookOwner'),f.parameter(material,'hookObject'),weight)
        return weight.value
    end
    return f
end

test('exact local manager-owned target passes alone are suppressed through Lua1based rows',function()
    local f=fixture();f.update(0)
    assert(f.cnppState.weight==0 and f.faradayState.weight==0,'owned CNPP/Faraday entries must be held atzero')
    assert(f.weatherState.weight==.23 and f.thermalState.weight==.61 and f.foreignState.weight==.8 and f.decoyState.weight==.9,
        'weather, thermal, foreign-owned and same-name foreign parents remain untouched')
    assert(#f.writes==2 and f.hookRegistrations==1)
    assert(f.calls['array.index:0']==nil and f.calls['array.index:7']==nil,'never use native0-based offsets in Lua indexing')
    for i=1,20 do f.update(i/5)end
    assert(f.calls['find:CameraManager']==1 and f.calls['find:WeatherController']==1,'stable valid providers do not repeat global discovery over20updates/4s')
end)

test('perframe and AddOrUpdateBlendable late cycles preserve the latest native requested weight',function()
    local f=fixture();f.update(0)
    f.cnppState.weight=.6;f.faradayState.weight=.9;f.update(.05)
    assert(f.cnppState.weight==0 and f.faradayState.weight==0,'late perframe native writes cannot re-enable target effects')
    assert(f.hookWeight(f.cnppMID,.81)==0,'exact native hook must intercept next phase')
    assert(f.hookWeight(f.weatherMaterial,.42)==.42 and f.hookWeight(f.foreignMID,.67)==.67,'hook cannot suppress unrelated ownership')
    f.restore()
    assert(f.cnppState.weight==.81 and f.faradayState.weight==.9,'ordinary exit restores latest observed native contribution')
    assert(f.weatherState.weight==.23 and f.thermalState.weight==.61)
end)

test('array reorder restores by current object identity without touching replacements or foreign writes',function()
    local f=fixture();f.update(0)
    f.rows={f.weatherRow,f.faradayRow,f.thermalRow,f.cnppRow,f.foreignRow,f.decoyRow}
    f.cnppState.weight=.52;f.faradayState.weight=.62;f.update(.05)
    assert(f.cnppState.weight==0 and f.faradayState.weight==0 and f.weatherState.weight==.23,
        'same-frame cached-slot mismatch forces a fresh exact-row sweep after reorder')
    f.restore()
    assert(f.cnppState.weight==.52 and f.faradayState.weight==.62 and f.weatherState.weight==.23,'reorder cannot restore the wrong slot')
    f=fixture();f.update(0)
    local replacement=f.mid('replacementMID',f.cnpp);local row,state=f.row('replacementRow',replacement,0)
    f.rows[1]=row;f.faradayState.weight=.83;f.restore()
    assert(state.weight==0 and f.cnppState.weight==0,'new slot/object is not the old lease')
    assert(f.faradayState.weight==.83,'a later external nonzero write wins over restore')
end)

test('explicit native phase-zero is remembered while our own perframe zero never erases restore value',function()
    local f=fixture();f.update(0);f.update(.05)
    assert(f.hookWeight(f.cnppMID,0)==0,'native phase ending is an explicit zero request')
    f.update(.1);f.restore()
    assert(f.cnppState.weight==0,'exit cannot resurrect a phase the native processor already ended')
    assert(f.faradayState.weight==.4,'our own repeated zero is not a native phase-end request')
end)

test('only the exact Faraday audio event is stopped while the current FPV session is valid',function()
    local f=fixture();f.update(0);f.update(.05)
    assert(#f.audioStops==2,'new native event instances are stopped each active update')
    for _,stop in ipairs(f.audioStops)do
        assert(stop.action==0 and stop.actor==nil and stop.playingID==0 and stop.transition==0 and stop.curve==4,
            'exact event Stop contract; no global mixer/RTPC/tick mutation')
    end
    assert(f.calls['lookup:'..AUDIO]==1,'resolve only the exact event asset once per valid lease')
    local before=#f.audioStops
    f.s.pawn=f.object('foreignSessionPawn',{world=f.foreignWorld},'Pawn') -- Does not match current controller backlink.
    f.update(.1);assert(#f.audioStops==before,'foreign session mismatch cannot stop the event')
    f.module.restore(f.s);assert(#f.audioStops==before,'ordinary teardown does not write persistent audio state')
end)

test('foreign world wrong component owner and excessive discovery lists never authorize writes',function()
    local f=fixture();f.weathers={f.foreignWeather,f.wrongOwnerWeather};f.update(0)
    assert(#f.writes==0 and f.cnppState.weight==.75)
    f=fixture();f.managers={};for i=1,9 do f.managers[i]=f.manager end;f.update(0)
    assert(#f.writes==0,'more than8 manager candidates cannot be adopted')
    f=fixture();f.weathers={};for i=1,17 do f.weathers[i]=f.weather end;f.update(0)
    assert(#f.writes==0,'more than16 weather candidates cannot be adopted')
end)

test('world or pawn transition discards old journal and abandon is completely UObject-free',function()
    for _,change in ipairs({'world','pawn'})do
        local f=fixture();f.update(0);local writes=#f.writes
        if change=='world'then f.s.world=f.foreignWorld;f.pcState.fields.world=f.foreignWorld
        else local replacement=f.object('newPawn',{world=f.world},'Pawn');f.s.pawn=replacement;f.pcState.fields.Pawn=replacement end
        f.restore();assert(#f.writes==writes and f.cnppState.weight==0,'departed ownership cannot restore old entries')
    end
    local f=fixture();f.update(0);f.poison=true
    assert(pcall(f.module.abandon,f.s),'abandon cannot dereference or mutate old UObjects')
end)

test('ordinary repeat entry restores independently and installs one persistent inert native observer',function()
    local f=fixture()
    for cycle=1,20 do
        f.cnppState.weight=.1+cycle/100;f.faradayState.weight=.2+cycle/100
        f.update(cycle);assert(f.cnppState.weight==0 and f.faradayState.weight==0)
        f.restore();assert(f.cnppState.weight==.1+cycle/100 and f.faradayState.weight==.2+cycle/100)
        local poison=setmetatable({}, {__index=function()error('inactive callback inspected parameters')end})
        assert(pcall(f.hook,poison,poison,poison),'disarmed persistent callback must be inert')
    end
    assert(f.hookRegistrations==1,'repeat entries cannot retain one new native observer per flight')
end)

test('abandon from final native owner getter cannot permit a later stale zero write',function()
    local baseline=fixture();baseline.update(0)
    local occurrence=assert(baseline.firstWriteOwnerCount)
    local f=fixture();local canceled=false
    f.onHit=function(label,count)
        if not canceled and label=='component.GetOwner'and count==occurrence then
            canceled=true;f.module.abandon(f.s)
        end
    end
    f.update(0)
    assert(canceled,'injected native callback boundary was exercised')
    assert(#f.writes==0,'a final GetOwner callback retired this lease before the row write')
end)
print('PASS '..total..' sensory pass ownership and restore groups; injected public bindings only')
