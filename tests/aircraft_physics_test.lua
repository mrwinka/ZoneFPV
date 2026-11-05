package.path='mod/Scripts/?.lua;'..package.path
local f=require('flight')
local a=require('aircraft_physics')
local battery=require('battery')
local collision=require('drone_collision')
local rates=require('rates')
local base=require('config')
local n=0
local function test(name,fn)fn();n=n+1;print('PASS '..name)end
local function near(x,y,t)assert(math.abs(x-y)<(t or 1e-9),tostring(x)..' ~= '..tostring(y))end
local function config(opts,other)
    local c=other or{};c.aircraftPhysics=opts or{};c.aircraftPhysics.enabled=true
    return setmetatable(c,{__index=base})
end
local zero={roll=0,pitch=0,yaw=0,throttle=0}
local roll={roll=1,pitch=0,yaw=0,throttle=0}
local function state(b)local s=f.new({x=0,y=0,z=100},0);s.battery=b;return s end
local function step(s,u,c,count)for _=1,count do f.step(s,u,c,c.step)end end
local function energy(s)
    local p=s.aircraftPhysics;local scale=f.horizontal_scale(s.previousPreset or 2)
    return .5*p.massKg*((s.v.x*scale)^2+(s.v.y*scale)^2+(s.v.z*1.5)^2)
        +.5*(p.inertia.x*s.omega.x^2+p.inertia.y*s.omega.y^2+p.inertia.z*s.omega.z^2)
end
test('computed mass and three inertias include the battery and camera',function()
    local p=a.properties({})
    near(p.massKg,.650);assert(p.inertia.x>0 and p.inertia.y>p.inertia.x and p.inertia.z>p.inertia.y)
    local center=a.properties({cameraPosition={x=0,y=0,z=.015}})
    local forward=a.properties({cameraPosition={x=.2,y=0,z=.015}})
    near(center.inertia.x,forward.inertia.x)
    assert(forward.inertia.y>center.inertia.y*1.4 and forward.inertia.z>center.inertia.z*1.2)
end)
test('pack capacity changes physical inertia even with battery simulation off',function()
    local small=battery.new({enabled=false,capacity=1000,cells=6})
    local large=battery.new({enabled=false,capacity=3000,cells=6})
    local p,q=a.properties({},small),a.properties({},large)
    assert(q.massKg>p.massKg and q.inertia.x>p.inertia.x and q.inertia.y>p.inertia.y)
    near(p.massKg,small.massKg)
    local s=state(small);local c=config();f.step(s,zero,c,c.step)
    local first=s.aircraftPhysics.inertia.y
    c.aircraftPhysics.cameraMassKg=.5;f.step(s,zero,c,c.step)
    assert(s.aircraftPhysics.inertia.y>first,'in-place profile changes must invalidate mass properties')
end)
test('invalid mass geometry and torque settings fail validation',function()
    for _,bad in ipairs({{bodyMassKg=0},{cameraMassKg=0/0},{bodySizeM={x=-1}},
        {torqueNm={yaw=math.huge}},{batteryPosition={z=2}},{enabled=1}})do
        assert(not pcall(a.validate,bad))
    end
end)
test('finite torque and motor response bound angular acceleration',function()
    local s=state();local c=config({angularDamping=0})
    f.step(s,roll,c,c.step)
    local p=s.aircraftPhysics
    assert(s.omega.x<0 and math.abs(s.omega.x)<.5)
    assert(math.abs(p.torque.x)<=p.configuration.torqueNm.roll+1e-9)
    assert(math.abs(s.omega.x)<math.rad(c.roll_rate)*.1,'one step must not reach requested rate')
    local light,heavy=state(),state()
    local low=config({angularDamping=0,cameraMassKg=0,cameraPosition={x=.2,y=0,z=0}})
    local high=config({angularDamping=0,cameraMassKg=.5,cameraPosition={x=.2,y=0,z=0}})
    local pitch={roll=0,pitch=1,yaw=0,throttle=0}
    step(light,pitch,low,8);step(heavy,pitch,high,8)
    assert(light.omega.y>heavy.omega.y*1.5,'extra camera inertia must slow the same torque')
end)
test('release and reverse sticks brake through finite angular velocity',function()
    local s=state();local c=config()
    step(s,roll,c,60);local before=s.omega.x
    f.step(s,zero,c,c.step)
    assert(before< -1 and s.omega.x< -.5,'releasing a stick cannot erase spin')
    step(s,{roll=-1,pitch=0,yaw=0,throttle=0},c,120)
    assert(s.omega.x>1,'bounded braking must eventually reverse the body')
end)
test('four motors respect force limits and finite differential headroom',function()
    local c=config({torqueNm={roll=5,pitch=5,yaw=5}}, {rate_response=.001})
    local s=state();local all={roll=1,pitch=1,yaw=1,throttle=1}
    local saturated=false
    for _=1,180 do
        f.step(s,all,c,c.step);local p=s.aircraftPhysics
        for _,force in ipairs(p.rotorForces)do assert(force>=0 and force<=p.maximumRotorForceN+1e-8)end
        assert(p.motorLoad>=0 and p.motorLoad<=1+1e-9 and p.headroom>=0 and p.headroom<=1)
        saturated=saturated or p.allocationScale<.99
    end
    assert(saturated,'simultaneous excessive axis commands must exhaust the mixer reserve')
end)
test('battery sag limits motor force and body thrust accounts for added mass',function()
    local b=battery.new({enabled=true,capacity=1500,cells=6});b.powerScale=.25
    local low,full=state(b),state()
    local c=config();f.step(low,roll,c,c.step);f.step(full,roll,c,c.step)
    assert(low.aircraftPhysics.maximumRotorForceN<full.aircraftPhysics.maximumRotorForceN*.3)
    local light,heavy=state(),state()
    local u={roll=0,pitch=0,yaw=0,throttle=.5}
    step(light,u,config({cameraMassKg=0}),240);step(heavy,u,config({cameraMassKg=.5}),240)
    assert(light.thrust>heavy.thrust*1.5)
end)
test('motor off link loss recoverable control loss and preset zero coast spin',function()
    for _,reason in ipairs({'motorsOff','linkLost','controlLost','preset0','depleted'})do
        local s=state();s.omega.x=5
        local c=config()
        if reason=='preset0'then c.speed_preset=0
        elseif reason=='depleted'then s.battery=battery.new({enabled=true,capacity=1500,cells=6});s.battery.depleted=true
        else s[reason]=true end
        local old=s.q.x;f.step(s,roll,c,c.step)
        assert(s.omega.x>4 and s.omega.x<5 and s.q.x~=old,reason..' must coast with damping')
        near(s.thrust,0);near(s.aircraftPhysics.rotorPowerW,0)
        assert(not s.aircraftPhysics.motorsAvailable)
        if reason=='controlLost'then
            s.controlLost=false;f.step(s,roll,c,c.step)
            assert(s.aircraftPhysics.motorsAvailable and s.aircraftPhysics.rotorPowerW>0)
            assert(not s.linkLost,'recovering control must not create a permanent legacy latch')
        end
    end
end)
test('zero throttle corrections use physical rotor energy and battery charge',function()
    local idle=state(battery.new({enabled=true,capacity=1500,cells=6}))
    local busy=state(battery.new({enabled=true,capacity=1500,cells=6}))
    local c=config()
    local sawCorrection=false
    for i=1,240 do
        local u={roll=i%60<30 and 1 or-1,pitch=0,yaw=.4,throttle=0}
        f.step(idle,zero,c,c.step);f.step(busy,u,c,c.step)
        sawCorrection=sawCorrection or busy.aircraftPhysics.correctionPowerW>1
        near(busy.battery.requestedPowerW,10+busy.aircraftPhysics.rotorPowerW)
    end
    assert(sawCorrection and busy.battery.usedMah>idle.battery.usedMah*2)
    local f0=3;local equal=a.rotorPower({f0,f0,f0,f0},c.gravity)
    local unequal=a.rotorPower({0,0,2*f0,2*f0},c.gravity)
    assert(unequal>equal,'unequal rotor loading has extra induced power')
    assert(a.rotorPower({f0,f0,f0,f0},c.gravity,.0762)>a.rotorPower({f0,f0,f0,f0},c.gravity,.1778),
        'the same load requires more induced power with smaller propeller disks')
end)
test('3D reverse collective consumes power and keeps bounded rotor forces',function()
    local s=state(battery.new({enabled=true,capacity=1500,cells=6}));local c=config({}, {flight_mode='3d'})
    step(s,zero,c,120)
    assert(s.thrust<0 and s.aircraftPhysics.rotorPowerW>0 and s.battery.usedMah>0)
    for _,force in ipairs(s.aircraftPhysics.rotorForces)do assert(force<=0)end
end)
test('contact offset converts impulse into rotation without adding kinetic energy',function()
    local c=config({angularDamping=0});local s=state();f.step(s,zero,c,c.step)
    s.v={x=5,y=0,z=0};s.omega={x=0,y=0,z=0}
    local before=energy(s)
    f.collide(s,{x=0,y=0,z=0},{x=-1,y=0,z=0},.1,.5,2,
        {point={x=.1,y=.08,z=0},radius=.12})
    assert(math.abs(s.omega.z)>1,'off-centre contact must generate angular impulse')
    assert(energy(s)<=before+1e-8,'passive collision must not create energy')
    assert(s.aircraftPhysics.contactDamage>0 and s.aircraftPhysics.contactDamage<.2)
end)
test('finite frame support absorbs a skid without sphere rolling energy',function()
    local c=config();local s=state();f.step(s,zero,c,c.step)
    s.v={x=2,y=0,z=-1};s.omega={x=0,y=0,z=0}
    local before=energy(s)
    f.collide(s,{x=0,y=0,z=0},{x=0,y=0,z=1},0,.8,2)
    assert(s.aircraftPhysics.contactPointCount==4,'a flat landing must distribute support over the frame feet')
    assert(math.abs(s.omega.y)<6,'distributed feet must bound skid-induced rotation: '..s.omega.y)
    assert(s.v.x<2);assert(energy(s)<=before+1e-9)
    near(s.aircraftPhysics.damage,0)
    for _=1,1000 do
        f.step(s,zero,c,c.step)
        f.collide(s,{x=0,y=0,z=0},{x=0,y=0,z=1},.1,.8,2)
    end
    near(s.aircraftPhysics.damage,0)
end)
test('deterministic rotated off-centre contacts never add rigid-body kinetic energy',function()
    math.randomseed(813027)
    local function random(a,b)return a+(b-a)*math.random()end
    for i=1,1000 do
        local s=state();local c=config({cameraMassKg=random(0,.5),cameraPosition={x=random(-.1,.2),y=random(-.05,.05),z=.02}})
        a.ensure(s,c)
        local angle=random(-math.pi,math.pi);local azimuth=random(-math.pi,math.pi)
        s.q=f.mul(f.axis(1,0,0,angle),f.axis(0,0,1,azimuth))
        s.omega={x=random(-20,20),y=random(-20,20),z=random(-20,20)}
        s.v={x=random(-15,15),y=random(-15,15),z=random(-15,15)}
        local preset=i%2==0 and 4 or .5;s.previousPreset=preset
        local normal={x=math.cos(azimuth),y=math.sin(azimuth),z=0}
        local offset=random(-.1,.1)
        local point={x=-normal.x*.12-normal.y*offset,y=-normal.y*.12+normal.x*offset,z=random(-.08,.08)}
        local before=energy(s)
        f.collide(s,{x=0,y=0,z=0},normal,random(0,1),random(0,2),preset,{point=point,radius=.12})
        assert(energy(s)<=before+1e-7,'contact created energy at deterministic sample '..i)
    end
end)
test('impact damage has an event cooldown and reduces motor capacity moderately',function()
    local c=config();local s=state();f.step(s,zero,c,c.step)
    local full=s.aircraftPhysics.maximumRotorForceN
    local function impact()
        s.v={x=10,y=0,z=0};s.omega={x=0,y=0,z=0}
        f.collide(s,{x=0,y=0,z=0},{x=-1,y=0,z=0},0,0,2)
    end
    impact();local damage=s.aircraftPhysics.damage
    assert(damage>0 and damage<=.35)
    impact();near(s.aircraftPhysics.damage,damage)
    step(s,zero,c,30);impact();assert(s.aircraftPhysics.damage>damage)
    f.step(s,zero,c,c.step)
    assert(s.aircraftPhysics.maximumRotorForceN<full and s.aircraftPhysics.maximumRotorForceN>full*.74)
end)
test('hit conversion handles ImpactPoint cm and missing or unrelated native fields',function()
    local center={x=10,y=20,z=30};local nrm={x=0,y=0,z=1}
    local hit=collision.contact({ImpactPoint={X=1000,Y=2000,Z=2988}},center,nrm,.12)
    assert(hit.fromImpactPoint);near(hit.point.z,29.88)
    for _,bad in ipairs({{}, {ImpactPoint={X=0,Y=0,Z=0}},setmetatable({},{__index=function()error('unsupported field')end})})do
        local p=collision.contact(bad,center,nrm,.12)
        assert(not p.fromImpactPoint);near(p.point.z,29.88)
    end
end)
test('fixed-step dynamics battery and wind agree at 30 and 144 rendering FPS',function()
    local function run(fps)
        local c=config({wind={x=3,y=-2,z=.5}});local s=state(battery.new({enabled=true,capacity=1500,cells=6}))
        for _=1,fps*2 do f.advance(s,{roll=.1,pitch=-.2,yaw=.3,throttle=.3},c,1/fps)end
        return s
    end
    local x,y=run(30),run(144)
    near(x.p.x,y.p.x);near(x.p.y,y.p.y);near(x.q.w,y.q.w);near(x.battery.usedMah,y.battery.usedMah)
end)
test('world wind is converted once through accepted displacement calibration',function()
    for _,preset in ipairs({2,4})do
        local c=config({wind={x=4,y=0,z=3}},{speed_preset=preset,linear_drag=1,quadratic_drag=0})
        local s=state();s.motorsOff=true
        s.v={x=4/f.horizontal_scale(preset),y=0,z=3/1.5}
        f.step(s,zero,c,c.step)
        near(s.v.x,4/f.horizontal_scale(preset));near(s.v.z,3/1.5-c.gravity*c.step/(1+c.step))
        local normal=state();local stable=setmetatable({aircraftPhysics={enabled=false,wind={x=50,y=50,z=50}}},{__index=base})
        f.step(normal,zero,stable,c.step);near(normal.v.x,0);near(normal.v.y,0)
    end
end)
test('long frames retain bounded collision work while motors-off rotation continues',function()
    local s=state();s.omega.x=5;s.controlLost=true
    local count=0;local c=config()
    f.advance(s,zero,c,.5,function()count=count+1 end)
    near(count,24);assert(s.omega.x>0 and s.q.x~=0)
    near(s.aircraftPhysics.elapsed,.5,1e-8)
    local q=s.q.x;local elapsed=s.aircraftPhysics.elapsed
    f.advance(s,zero,c,0,function()error('zero dt cannot query collision')end)
    near(s.q.x,q);near(s.aircraftPhysics.elapsed,elapsed)
end)
test('experimental battery cutoff clears motors on that integration step',function()
    for _,longFrame in ipairs({false,true})do
        local b=battery.new({enabled=true,capacity=1500,cells=6});b.usedMah=b.capacity-.000001;b.remainingMah=.000001
        local s=state(b);s.omega.x=3;local c=config()
        if longFrame then f.advance(s,roll,c,.5)else f.step(s,roll,c,c.step)end
        assert(b.depleted and not s.aircraftPhysics.motorsAvailable)
        near(s.thrust,0);near(s.aircraftPhysics.rotorPowerW,0);assert(s.omega.x~=0)
    end
end)
test('opt-in rates reach the selected target independently of the physics toggle',function()
    local profile=rates.defaults('ACTUAL');profile.roll={rcRate=10,superRate=30,expo=0,limit=250}
    local expected=-rates.angularVelocity(profile,'roll',.7,base.roll_rate,base.expo,base.deadband)
    local c=setmetatable({rates=profile,aircraftPhysics={enabled=false}},{__index=base})
    local s=state();local u={roll=.7,pitch=0,yaw=0,throttle=0}
    step(s,u,c,480);near(s.omega.x,expected,1e-8)
    local physical=state();local experiment=config({cameraPosition={x=0,y=0,z=0},batteryPosition={x=0,y=0,z=0}},{rates=profile})
    step(physical,u,experiment,960);near(physical.omega.x,expected,.05)
    local angle=state();c.flight_mode='angle';c.motor_response=.001
    for _=1,240 do f.step(angle,roll,c,c.step);assert(math.abs(angle.omega.x)<=math.rad(profile.roll.limit)+1e-9)end
end)
test('mode toggling preserves body momentum and a fresh flight clears damage',function()
    local s=state();local c=config();step(s,roll,c,30)
    local omega=s.omega.x;local damage=.4;s.aircraftPhysics.damage=damage
    c.aircraftPhysics.enabled=false
    local legacy=setmetatable({aircraftPhysics={enabled=false}},{__index=base})
    local reference=state();reference.q={w=s.q.w,x=s.q.x,y=s.q.y,z=s.q.z};reference.omega={x=omega,y=s.omega.y,z=s.omega.z};reference.v={x=s.v.x,y=s.v.y,z=s.v.z};reference.thrust=s.thrust
    f.step(s,zero,legacy,c.step);f.step(reference,zero,legacy,c.step)
    near(s.omega.x,reference.omega.x);assert(not s.aircraftPhysics.enabled)
    c.aircraftPhysics.enabled=true;f.step(s,zero,c,c.step);near(s.aircraftPhysics.damage,damage)
    local fresh=state();f.step(fresh,zero,c,c.step);near(fresh.aircraftPhysics.damage,0)
end)
test('recenter carries only bounded wear and keeps fresh body actuator and contact state',function()
    local c=config();local old=state();step(old,roll,c,60)
    local p=old.aircraftPhysics;p.damage=.42;p.elapsed=300;p.contactCount=71;p.impactCount=9;p.lastImpactTime=299
    p.commandTorque.x=.3;p.collectiveForce=20
    local fresh=f.new({x=1,y=2,z=3},90)
    near(a.carryWear(old,fresh),.42)
    assert(not fresh.aircraftPhysics,'carry helper must not reuse or initialize the physics body')
    near(fresh.omega.x,0);near(fresh.thrust,0);near(fresh.accumulator,0);near(fresh.p.x,1)
    f.step(fresh,zero,c,c.step)
    local q=fresh.aircraftPhysics
    near(q.damage,.42);near(q.elapsed,c.step);near(q.contactCount,0);near(q.impactCount,0)
    near(q.commandTorque.x,0);near(q.collectiveForce,0)
    assert(q.lastImpactTime==-math.huge and q.configuration~=p.configuration)
    near(p.damage,.42);near(p.elapsed,300)
    -- A second recenter before the first physics step still keeps pending wear.
    local pending=state();a.carryWear(old,pending)
    local pendingAgain=state();a.carryWear(pending,pendingAgain);f.step(pendingAgain,zero,c,c.step)
    near(pendingAgain.aircraftPhysics.damage,.42)
    for _,value in ipairs({-2,3,0/0,math.huge})do
        local target=state();a.carryWear({aircraftPhysics={damage=value,elapsed=500}},target)
        near(target.aircraftWearDamage,value==value and math.abs(value)<math.huge and math.max(0,math.min(1,value))or 0)
        assert(target.aircraftPhysics==nil)
    end
end)
test('sustained mixed-axis commands keep quaternion and state bounded',function()
    local s=state();local c=config({angularDamping=0})
    for i=1,12000 do
        f.step(s,{roll=math.sin(i*.03),pitch=math.cos(i*.021),yaw=math.sin(i*.01),throttle=.3},c,c.step)
        assert(s.omega.x==s.omega.x and math.abs(s.omega.x)<=80)
    end
    near(s.q.w^2+s.q.x^2+s.q.y^2+s.q.z^2,1)
end)
test('light airframes and the largest supported fixed step stay finite under drag',function()
    local c=config({bodyMassKg=.05,batteryMassKg=.01,cameraMassKg=0,
        bodySizeM={x=.005,y=.005,z=.005},batteryPosition={x=0,y=0,z=0},
        torqueNm={roll=5,pitch=5,yaw=5},wind={x=100,y=-100,z=100}},
        {step=1/60,gravity=30,thrust_to_weight=20,linear_drag=10,quadratic_drag=2})
    local s=state()
    for i=1,600 do
        f.step(s,{roll=1,pitch=-1,yaw=1,throttle=1},c,c.step)
        for _,v in ipairs({s.v.x,s.v.y,s.v.z,s.q.w,s.q.x,s.q.y,s.q.z,s.omega.x,s.omega.y,s.omega.z})do
            assert(v==v and math.abs(v)<math.huge,'supported boundary settings must remain finite')
        end
    end
end)
local profiles=require('aircraft_profiles')
test('all named builds use their own nominal pack and loaded mass for hover',function()
    for id=1,3 do
        local c=setmetatable({},{__index=base});local pack={};assert(profiles.apply(profiles.preset(id),c,pack))
        local s=state(battery.new(pack));local nominal=c.aircraftPower.massKg
        local ideal=(-.75+math.sqrt(.75^2+1/c.thrust_to_weight))/.5
        assert(ideal>.23 and ideal<.35,'build hover must be a usable lower-stick point')
        step(s,{roll=0,pitch=0,yaw=0,throttle=ideal},c,240)
        local p=s.aircraftPhysics
        near(p.massKg,nominal);assert(s.thrust/c.gravity>.82 and s.thrust/c.gravity<1.03,
            'nominal hover must survive actual pack sag without a 6S/650g mismatch')
        local other=state(battery.new(pack));step(other,{roll=0,pitch=0,yaw=0,throttle=.5},c,160)
        assert(other.v.z>1,'each build must take off well below full throttle')
        local loaded=state(battery.new(pack));c.aircraftPhysics.cameraMassKg=c.aircraftPhysics.cameraMassKg+.20
        step(loaded,{roll=0,pitch=0,yaw=0,throttle=ideal},c,240)
        assert(loaded.thrust<s.thrust*.85,'added payload must still cost lift after nominal calibration')
        local simple=setmetatable({},{__index=base});local simplePack={};assert(profiles.apply(profiles.preset(id),simple,simplePack))
        simple.aircraftPhysics.enabled=false
        local legacy=state(battery.new(simplePack));step(legacy,{roll=0,pitch=0,yaw=0,throttle=ideal},simple,240)
        assert(legacy.thrust/c.gravity>.82 and legacy.thrust/c.gravity<1.03,
            'disabling inertia must keep the selected motor/pack rating')
    end
end)
test('gentle upright landings settle on finite feet without zero-throttle Airmode launch',function()
    for id=1,3 do
        local c=setmetatable({},{__index=base});local pack={};assert(profiles.apply(profiles.preset(id),c,pack))
        local s=f.new({x=0,y=0,z=c.radius+.1},0);s.battery=battery.new(pack)
        s.v.x=.25;s.v.z=-.2;s.q=f.axis(1,0,0,math.rad(4))
        local contacts=0
        local function floor(body)
            if body.p.z<=c.radius then
                contacts=contacts+1
                f.collide(body,{x=body.p.x,y=body.p.y,z=c.radius},{x=0,y=0,z=1},c.restitution,c.surface_friction,c.speed_preset)
            end
        end
        for _=1,600 do f.advance(s,zero,c,1/120,floor)end
        local up=f.rotate(s.q,{x=0,y=0,z=1});local p=s.aircraftPhysics
        assert(contacts>200 and up.z>.95,'a gentle landing must not roll onto its back')
        assert(s.p.z<c.radius+.01 and math.abs(s.omega.x)+math.abs(s.omega.y)<.1)
        assert(p.rotorPowerW<.001 and p.damage==0,'resting controller must not inject motor energy or damage')
        for _=1,120 do f.advance(s,{roll=0,pitch=0,yaw=0,throttle=.5},c,1/120,floor)end
        assert(s.p.z>c.radius+1,'fresh support must not latch after a takeoff command')
    end
end)
test('all builds settle floor skids and resolve wall impacts passively including long frames',function()
    -- Independent data projection of actual aircraft-profile.txt SHA e9ec8993...
    -- Defaults below are only unspecified schema cells; these are observed values.
    local saved=profiles.defaults();saved.presetId=1;saved['physics.enabled']=1
    local snapshot={['physics.bodyMassKg']=.22,['physics.batteryMassKg']=.105,['physics.batteryMassAuto']=0,
        ['physics.cameraMassKg']=.025,['physics.bodySizeM.x']=.14,['physics.bodySizeM.y']=.14,['physics.bodySizeM.z']=.04,
        ['physics.batterySizeM.x']=.055,['physics.batterySizeM.y']=.03,['physics.batterySizeM.z']=.035,
        ['physics.armLengthM']=.06,['physics.cameraPosition.x']=.045,['physics.propDiameterM']=.0762,
        ['physics.torqueNm.roll']=.12,['physics.torqueNm.pitch']=.12,['physics.torqueNm.yaw']=.045,
        ['battery.enabled']=1,['battery.capacity']=850,['battery.cells']=4,radius=.1,thrust_to_weight=3.5,
        surface_friction=.8,speed_preset=2,rate_response=.035,motor_response=.045}
    for k,v in pairs(snapshot)do saved[k]=v end
    for _,profile in ipairs({saved,profiles.preset(2),profiles.preset(3)})do
    for _,dt in ipairs({1/60,.4})do for _,wall in ipairs({false,true})do for _,gas in ipairs({0,.12})do
        local c=setmetatable({},{__index=base});local pack={};assert(profiles.apply(profile,c,pack))
        local s=f.new({x=0,y=0,z=c.radius+.05},0);s.battery=battery.new(pack)
        s.v={x=2,y=0,z=-1};s.q=f.axis(1,0,0,math.rad(4))
        local contacts,spin=0,0
        local function collide(body)
            local point,normal
            if wall and body.p.x>.4 then point={x=.4,y=body.p.y,z=body.p.z};normal={x=-1,y=0,z=0}
            elseif not wall and body.p.z<c.radius then point={x=body.p.x,y=body.p.y,z=c.radius};normal={x=0,y=0,z=1}end
            if point then
                contacts=contacts+1;local before=energy(body)
                f.collide(body,point,normal,c.restitution,c.surface_friction,c.speed_preset)
                assert(energy(body)<=before+1e-8,'every contact must remain passive, including repeated sliding')
                spin=math.max(spin,math.sqrt(body.omega.x^2+body.omega.y^2+body.omega.z^2))
            end
        end
        for _=1,math.ceil(3/dt)do
            f.advance(s,{roll=0,pitch=0,yaw=0,throttle=gas},c,dt,collide)
            spin=math.max(spin,math.sqrt(s.omega.x^2+s.omega.y^2+s.omega.z^2))
            if not wall then assert(f.rotate(s.q,{x=0,y=0,z=1}).z>.95,
                string.format('moderate floor skid must not flip: id=%d dt=%g gas=%g up=%g',profile.presetId,dt,gas,f.rotate(s.q,{x=0,y=0,z=1}).z))end
        end
        assert(contacts>0,'every skid fixture must exercise contact')
        if not wall then
            assert(spin>math.rad(5),'a banked landing must still transmit contact feedback')
            assert(math.sqrt(s.omega.x^2+s.omega.y^2+s.omega.z^2)<.1,
                string.format('floor skid must dissipate its spin: id=%d dt=%g gas=%g',profile.presetId,dt,gas))
        end
        near(s.aircraftPhysics.massKg,c.aircraftPower.massKg)
        if gas==0 and not wall then assert(s.aircraftPhysics.rotorPowerW<.001)end
    end end end end
    local c=setmetatable({},{__index=base});local pack={};assert(profiles.apply(saved,c,pack))
    local hit=state();a.ensure(hit,c);hit.v={x=3,y=0,z=0}
    local before=energy(hit)
    f.collide(hit,{x=0,y=0,z=0},{x=-1,y=0,z=0},.1,.8,2,{point={x=.1,y=.04,z=0},radius=.1})
    assert(math.abs(hit.omega.z)>1 and energy(hit)<=before+1e-8,'true off-centre normal impulse still rotates passively')
    local text=f.describe(c,battery.new(pack));assert(#text<400 and text:find('profile=1 dynamics=1 mass_kg=0.35',1,true)
        and text:find('pack=4S/850mAh',1,true)and text:find('rates=LEGACY rate_max_dps=650/650/500',1,true))
end)
print('PASS '..n..' experimental aircraft physics tests')
