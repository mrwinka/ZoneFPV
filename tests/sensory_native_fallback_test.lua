-- Documented UE4SS type methods + a genuinely unavailable optional UFunction.
-- This audits frame ordering and call counts, not real engine/FPS timing.
local factoryPath='tests/sensory_guard_test.lua'
local file=assert(io.open(factoryPath,'rb'));local text=file:read('a');file:close()
local prefix=assert(text:match('^(.-)\ntest%('),'owned fixture prefix absent')
local function replace(a,b)
    local first,last=prefix:find(a,1,true)
    assert(first,'fixture contract changed: '..a)
    assert(not prefix:find(a,last+1,true),'ambiguous fixture insertion')
    prefix=prefix:sub(1,first-1)..b..prefix:sub(last+1)
end
-- UScriptStruct.cpp157 and LuaUObject.cpp both register type(). Modeling it
-- as a missing FWeightedBlendable field would invent an unsupported failure.
replace('local methods={','local methods={type=callable(name..\'.type\',function()return \'UObject\'end),')
replace("local address=callable(name..'.GetAddress',function()return state.id end)",
    "local address=callable(name..'.GetAddress',function()return state.id end)\n        local scriptType=callable(name..'.type',function()return 'UScriptStruct'end)")
replace("if key=='Object'then return state.object", "if key=='type'then return scriptType elseif key=='Object'then return state.object")
local fixture=assert(load(prefix..'\nreturn fixture','@'..factoryPath))()
local total=0
local function test(name,fn)fn();total=total+1;print('PASS '..name)end
local realPcall=pcall
local function counted(fn)
    local failures={}
    pcall=function(callable,...)
        local result=table.pack(realPcall(callable,...))
        if not result[1]then local value=tostring(result[2]);failures[value]=(failures[value]or 0)+1 end
        return table.unpack(result,1,result.n)
    end
    local ok,value=realPcall(fn)
    pcall=realPcall
    assert(ok,value)
    return failures
end
local function calls(f)
    local out={total=0,native_methods=0,field_reads=0,array_indices=0}
    for label,value in pairs(f.calls)do
        out.total=out.total+value
        if label:find('.read:',1,true)then out.field_reads=out.field_reads+value end
        if label:match('^[^.]+%.[A-Z]')or label:match('%.type$')then out.native_methods=out.native_methods+value end
        if label:find('array.index:',1,true)==1 then out.array_indices=out.array_indices+value end
    end
    return out
end
local function diff(a,b)
    local out={};for key,value in pairs(b)do out[key]=value-(a[key]or 0)end;return out
end
local function count(t)local n=0;for _,value in pairs(t)do n=n+value end;return n end
local function metric(name,data,errors,frames)
    print(string.format('METRIC %s frames=%d callbacks=%d native_methods=%d field_reads=%d array_indices=%d protected_errors=%d',
        name,frames,data.total,data.native_methods,data.field_reads,data.array_indices,count(errors)))
    for message,n in pairs(errors)do print('ERROR_CLASS '..name..' count='..n..' '..message)end
end
local function noHook(f)
    RegisterHook=function(path)
        f.hookAttempts=(f.hookAttempts or 0)+1
        error('RegisterHook: UFunction '..path..' not found; current runtime has no reflected hook')
    end
end

test('unsupported hook is one failed attempt while existing perframe target correction still works',function()
    local f=fixture();noHook(f)
    local startup=counted(function()f.update(0)end)
    assert(f.hookAttempts==1 and f.hook==nil)
    assert(f.cnppState.weight==0 and f.faradayState.weight==0,'optional hook failure must not disable frame correction')
    metric('initial_no_hook',calls(f),startup,1)
    local before=calls(f)
    local steady=counted(function()
        for i=1,15 do
            f.cnppState.weight=.2+i/100;f.faradayState.weight=.4+i/100
            f.update(i*.05)
            assert(f.cnppState.weight==0 and f.faradayState.weight==0)
        end
    end)
    metric('steady_cached_no_hook',diff(before,calls(f)),steady,15)
    assert(count(steady)==0,'documented supported type methods must not cause repeated missing-type exceptions')
    assert(f.hookAttempts==1 and f.calls['find:CameraManager']==1 and f.calls['find:WeatherController']==1)
    f.restore();assert(f.cnppState.weight==.35 and f.faradayState.weight==.55,'latest frame-observed requests restore without a hook')
end)

test('no reflected hook cannot intercept a native contribution written after the guard callback',function()
    local f=fixture();noHook(f);f.update(0)
    f.cnppState.weight=.91 -- Native render/effect work after this Lua callback.
    assert(f.cnppState.weight==.91,'no hook exists to mutate this later request')
    f.update(.05);assert(f.cnppState.weight==0,'the next current callback performs the documented fallback')
    assert(f.hookAttempts==1)
end)

test('a55entry world pass uses bounded full sweeps and reports cached versus discovery work honestly',function()
    local f=fixture();noHook(f)
    local rows={}
    for i=1,53 do rows[i]=f.row('neutral'..i,f.weatherMaterial,.2)end
    rows[54]=f.cnppRow;rows[55]=f.faradayRow;f.rows=rows
    local initial=counted(function()f.update(0)end)
    assert(f.cnppState.weight==0 and f.faradayState.weight==0)
    metric('initial55_no_hook',calls(f),initial,1)
    local before=calls(f)
    local cached=counted(function()f.cnppState.weight=.7;f.update(.05)end)
    local data=diff(before,calls(f));metric('cached55_no_hook',data,cached,1)
    assert(data.array_indices<=4,'steady frame must validate/correct only the two owned slots')
    assert(count(cached)==0 and f.cnppState.weight==0)
    before=calls(f)
    local sweep=counted(function()f.update(1.05)end)
    data=diff(before,calls(f));metric('periodic55_no_hook',data,sweep,1)
    assert(data.array_indices==55,'discovery sweep remains explicit rather than being mislabeled cached work')
    assert(f.hookAttempts==1 and f.calls['find:WeatherController']==1,'a row sweep is not a full UObject scan')
end)
print('PASS '..total..' sensory native fallback groups; call counts and frame-order limitations only')
