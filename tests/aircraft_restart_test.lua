local root=assert(arg[2])..'/'
local cpp=assert(arg[1])..'/'
local modulePath=arg[3]or'mod/Scripts/flight_settings.lua'
local source=assert(io.open(modulePath,'rb'));local text=source:read('a');source:close()
local settings=assert(load(text,'@mod/Scripts/flight_settings.lua'))()
local profiles=dofile('mod/Scripts/aircraft_profiles.lua')
local flight=dofile('mod/Scripts/flight.lua')
local physics=dofile('mod/Scripts/aircraft_physics.lua')
local battery=dofile('mod/Scripts/battery.lua')
local storage=dofile('mod/Scripts/battery_settings.lua')
local function read(path)local f=io.open(path,'rb');if not f then return end;local v=f:read('a');f:close();return v end
local function write(path,value)local f=assert(io.open(path,'wb'));assert(f:write(value));assert(f:close())end
local original=assert(read(cpp..'saved-custom.txt'))
local function near(a,b)assert(math.abs(a-b)<1e-9,tostring(a)..' ~= '..tostring(b))end
local function equal(a,b)for _,field in ipairs(profiles.fields)do near(a[field.name],b[field.name])end end
local function fresh()return dofile('mod/Scripts/config.lua'),{}end
local function prepare(id)
    write(root..'aircraft-profile.txt',original);os.remove(root..'aircraft-preset.txt')
    local c,b=fresh();assert(settings.loadAircraft(root,c,b));assert(settings.selectAircraftPreset(root,c,b,id));return c,b
end
local function response(c,b)
    local s=flight.new({x=0,y=0,z=100},0);s.battery=battery.new(b)
    for _=1,60 do flight.step(s,{roll=.5,pitch=-.3,yaw=.2,throttle=.5},c,1/240);battery.step(s.battery,s,c,1/240)end
    return s
end
local function restartEqual(c,b)
    local restarted,pack=fresh();assert(settings.loadAircraft(root,restarted,pack));equal(c.aircraftProfile,restarted.aircraftProfile)
    assert(c.aircraftPreset==restarted.aircraftPreset and c.rates.model==restarted.rates.model)
    near(c.aircraftPower.massKg,restarted.aircraftPower.massKg);near(c.aircraftPower.cells,restarted.aircraftPower.cells)
    for _,key in ipairs({'enabled','capacity','cells'})do assert(b[key]==pack[key])end
    local p,q=physics.properties(c.aircraftPhysics,b),physics.properties(restarted.aircraftPhysics,pack)
    near(p.massKg,q.massKg);for _,axis in ipairs({'x','y','z'})do near(p.inertia[axis],q.inertia[axis])end
    local a,z=response(c,b),response(restarted,pack)
    for _,group in ipairs({'q','omega','p','v'})do for key,value in pairs(a[group])do near(value,z[group][key])end end
end
local groups=0
local function test(name,fn)if not arg[4]or name:find(arg[4],1,true)then fn();groups=groups+1;print('PASS '..name)end end
test('all3 selected ready profiles restart with complete identical body/rates/inertia/battery/control response',function()
    for id=1,3 do local c,b=prepare(id);restartEqual(c,b)end
end)
test('actual native writer output is adopted without rewrite; explicit basics remain the same build after restart',function()
    for id=1,3 do for _,kind in ipairs({'flight','battery'})do
        local c,b=prepare(id);local path=cpp..'restart-'..id..'-'..kind..'/'
        local raw,choice=assert(read(path..'aircraft-profile.txt')),assert(read(path..'aircraft-preset.txt'))
        write(root..'aircraft-profile.txt',raw);write(root..'aircraft-preset.txt',choice)
        if kind=='flight'then assert(settings.save(root,c,2.75,33))else assert(storage.save(root,b,'1 1750 5'))end
        assert(settings.syncAircraftBasics(c,b,root));assert(c.aircraftPreset==0 and c.aircraftProfile.presetId==0,'explicit basic edit must retire the named identity')
        equal(c.aircraftProfile,assert(profiles.parse(assert(read(path..'expected.txt')))))
        assert(read(root..'aircraft-profile.txt')==raw and read(root..'aircraft-preset.txt')==choice,'native snapshot must be adopted without writeback')
        restartEqual(c,b)
    end end
end)
test('Lua-originated speed and battery commands persist the effective selected build, not old custom',function()
    for id=1,3 do for _,kind in ipairs({'flight','battery'})do
        local c,b=prepare(id)
        if kind=='flight'then assert(settings.save(root,c,3.25,37))else assert(storage.save(root,b,'0 2200 6'))end
        assert(settings.syncAircraftBasics(c,b,root));assert(c.aircraftPreset==0 and c.aircraftProfile.presetId==0)
        near(c.aircraftProfile['physics.bodySizeM.x'],profiles.preset(id)['physics.bodySizeM.x']);restartEqual(c,b)
    end end
end)
test('select after native custom replacement stamps current validated bytes; ready/custom reselect survives restart',function()
    local c,b=prepare(1);local raw=assert(read(cpp..'restart-1-flight/aircraft-profile.txt'));write(root..'aircraft-profile.txt',raw)
    assert(settings.selectAircraftPreset(root,c,b,3));restartEqual(c,b)
    assert(settings.selectAircraftPreset(root,c,b,0));near(c.aircraftPhysics.bodySizeM.x,.14);near(c.camera_tilt,33);restartEqual(c,b)
end)
test('different current custom and changes during staged write are never overwritten from cached options',function()
    local c,b=prepare(1);local foreign=profiles.defaults();foreign['physics.bodySizeM.x']=.42;local raw=assert(profiles.serialize(foreign))
    write(root..'aircraft-profile.txt',raw);local profile=c.aircraftProfile;c.camera_tilt=31
    local ok,reason=settings.syncAircraftBasics(c,b,root);assert(not ok and reason=='profile_changed'and c.aircraftProfile==profile and read(root..'aircraft-profile.txt')==raw)
    c,b=prepare(2);c.camera_tilt=32;local open=io.open
    io.open=function(path,mode)
        local f,err,code=open(path,mode)
        if path==root..'aircraft-basics.tmp'and mode=='wb'and f then
            return{write=function(_,value)local v,e=f:write(value);write(root..'aircraft-profile.txt',raw);return v,e end,close=function()return f:close()end}
        end
        return f,err,code
    end
    ok,reason=settings.syncAircraftBasics(c,b,root);io.open=open
    assert(not ok and reason=='profile_changed'and read(root..'aircraft-profile.txt')==raw and not read(root..'aircraft-basics.tmp'))
    c,b=prepare(2);c.camera_tilt=32;local rename=os.rename
    os.rename=function(a,z)if a==root..'aircraft-profile.txt'then write(a,raw)end;return rename(a,z)end
    ok,reason=settings.syncAircraftBasics(c,b,root);os.rename=rename
    assert(not ok and reason=='profile_changed'and read(root..'aircraft-profile.txt')==raw and not read(root..'aircraft-basics.rollback'),'source replacement at rename boundary must survive')
end)
test('failed staged replacement rolls back exact previous custom; invalid profiles and ambiguous existing stamps stay untouched',function()
    local c,b=prepare(1);c.camera_tilt=34;local rename=os.rename
    os.rename=function(a,z)if a==root..'aircraft-basics.tmp'then return nil,'injected'end;return rename(a,z)end
    local ok=settings.syncAircraftBasics(c,b,root);os.rename=rename
    assert(not ok and read(root..'aircraft-profile.txt')==original and not read(root..'aircraft-basics.tmp')and not read(root..'aircraft-basics.rollback'))
    write(root..'aircraft-profile.txt','invalid\n');local before=c.aircraftProfile
    assert(not settings.selectAircraftPreset(root,c,b,2)and c.aircraftProfile==before and read(root..'aircraft-profile.txt')=='invalid\n')
    local observed=assert(read('build/rc3-field-debug-1926/diagnostic/runtime/aircraft-preset.txt'));write(root..'aircraft-profile.txt',original);write(root..'aircraft-preset.txt',observed)
    c,b=fresh();assert(settings.loadAircraft(root,c,b));assert(c.aircraftPreset==0 and c.aircraftPhysics.bodySizeM.x==.73)
    assert(read(root..'aircraft-profile.txt')==original and read(root..'aircraft-preset.txt')==observed,'do not guess/migrate an already ambiguous old selection')
    local open=io.open
    io.open=function(path,mode)if path==root..'aircraft-profile.txt'and mode=='rb'then return nil,'denied',13 end;return open(path,mode)end
    local ok,why=settings.selectAircraftPreset(root,c,b,2);io.open=open
    assert(not ok and why=='io_error'and read(root..'aircraft-profile.txt')==original,'unreadable must not be mistaken for an absent custom profile')
end)
print('PASS groups='..groups..'; source persistence and modeled control parity only; no game/controller QA claim')
