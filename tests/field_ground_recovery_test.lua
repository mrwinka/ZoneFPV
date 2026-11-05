-- Real field profile, real flight/main collision and the established analytic
-- native OBB-plane adapter. This is not a Chaos or game-pixels claim.
local originalDofile=dofile
if arg[1]then
    local h=assert(io.open(arg[1],'rb'));local source=h:read('*a');h:close()
    local before=assert(load(source,'@mod/Scripts/aircraft_physics.lua'))()
    package.loaded.aircraft_physics=before
    dofile=function(path)
        if path:match('[/\\]aircraft_physics%.lua$')then return before end
        return originalDofile(path)
    end
end
ZONEFPV_ASSEMBLY_RECOVERY_FIXTURE_ONLY=true
local fixture=dofile('tests/assembly_recovery_inertia_test.lua')
ZONEFPV_ASSEMBLY_RECOVERY_FIXTURE_ONLY=nil;dofile=originalDofile
local a,f,profiles=fixture.physics,fixture.flight,fixture.profiles
local profilePath='build/rc3-field-debug-1926/diagnostic/runtime/aircraft-profile.txt'
local function close(x,y,tolerance)assert(math.abs(x-y)<=(tolerance or 1e-7)*math.max(1,math.abs(x),math.abs(y)),x..' ~= '..y)end
local samples,opposed,maxPower,maxCurrent,maxUsed=0,0,0,0,0
local function physical(s,c,n)
    local p=s.aircraftPhysics;local sum,absolute,load,tx,ty,tz=0,0,0,0,0,0
    local sx,sy,spin={1,1,-1,-1},{1,-1,-1,1},{1,-1,1,-1}
    for i,force in ipairs(p.rotorForces)do
        assert(force==force and math.abs(force)<=p.maximumRotorForceN+1e-7,'battery-derived individual motor limit')
        sum=sum+force;absolute=absolute+math.abs(force);load=load+math.abs(force)^1.5
        tx=tx+(sy[i]*p.configuration.armLengthM-p.centerOfMass.y)*force
        ty=ty-(sx[i]*p.configuration.armLengthM-p.centerOfMass.x)*force
        tz=tz+spin[i]*p.configuration.yawMomentArmM*force
    end
    close(s.thrust*p.massKg,sum);close(p.torque.x,tx);close(p.torque.y,ty);close(p.torque.z,tz)
    if p.manualRecovery then
        samples=samples+1
        assert(math.abs(sum)<=math.min(4*p.maximumRotorForceN,.95*p.massKg*c.gravity*n.z)+1e-7,'no-launch collective/physical total limit')
        if absolute>math.abs(sum)+1e-5 then opposed=opposed+1 end
        close(p.motorLoad,absolute/(4*p.maximumRotorForceN))
        local watts=load/math.sqrt(2*1.225*math.pi*(p.configuration.propDiameterM/2)^2)/.55
            +90*load/(.650*c.gravity)^1.5
        local correction=math.abs(tx)/p.configuration.torqueNm.roll+math.abs(ty)/p.configuration.torqueNm.pitch+math.abs(tz)/p.configuration.torqueNm.yaw
        watts=watts+p.configuration.correctionPowerW*math.min(1,correction/3)
        close(p.rotorPowerW,watts)
        if s.battery.enabled and not s.battery.depleted then
            close(s.battery.requestedPowerW,10+watts)
            if p.groundPowerBudgetW~=nil then assert(watts<=p.groundPowerBudgetW+1e-6,'same-step rotor power budget')end
            assert(s.battery.requestedPowerW<=s.battery.voltage*s.battery.currentA+1e-6,'no rotor work beyond actual delivered electrical power')
        end
    end
    maxPower=math.max(maxPower,p.rotorPowerW);maxCurrent=math.max(maxCurrent,s.battery.currentA)
    maxUsed=math.max(maxUsed,s.battery.usedMah)
end
local maxRight,maxTurn=0,0
local starts=arg[2]=='inverted'and{180}or{0,45,90,135,180}
for _,axis in ipairs({'roll','pitch'})do for _,angle in ipairs(starts)do for _,yaw in ipairs({0,45})do
    local r=fixture.run(0,axis,angle,yaw,0,0,1/60,true,{profilePath=profilePath,inspect=physical})
    assert(r.found,'saved 73x72cm field build must recover with available power')
    if angle>=90 then maxRight=math.max(maxRight,r.found)else maxTurn=math.max(maxTurn,r.found)end
end end end
assert(samples>0 and opposed>0 and maxUsed>0,'actual opposed motor work must be exercised and charged')
print('PASS twenty exact-field poses self-right, release and lift with bounded real per-rotor force, net lift and charged opposed-motor power')

for _,axis in ipairs({'roll','pitch'})do
    local r=fixture.run(0,axis,180,0,0,0,1/60,true,{profilePath=profilePath,soc=.2,noAftercare=true,inspect=physical})
    assert(r.found and not r.state.battery.depleted,'20 percent field pack retains a real powered recovery')
    maxRight=math.max(maxRight,r.found)
end
print('PASS field pack at20 percent still rights under its real loaded voltage/current/remaining-charge model')

for _,soc in ipairs({.05,.01,0})do for _,axis in ipairs({'roll','pitch'})do
    local r=fixture.run(0,axis,180,0,0,0,1/60,true,{profilePath=profilePath,soc=soc,noAftercare=true,expectedCutoff=true,inspect=physical})
    assert(not r.found and r.state.battery.depleted,'very weak field pack must reach unchanged battery cutoff instead of inventing a flip')
    local p=r.state.aircraftPhysics
    assert(not p.manualRecovery and not p.contactRecoveryRequested and not p.groundReversible)
    for _,force in ipairs(p.rotorForces)do assert(force==0,'empty pack cannot keep opposed motors powered')end
    assert(r.state.thrust==0 and p.rotorPowerW==0)
end end
print('PASS5 percent,1 percent and empty field packs retain physical voltage/charge cutoff and cannot fabricate recovery or free force')

local correction=fixture.run(0,'roll',180,0,0,0,1/60,true,{profilePath=profilePath,noAftercare=true,
    profileChanges={['physics.correctionPowerW']=100},inspect=physical})
assert(correction.active>0,'optional correction consumption must exercise the powered operation')
print('PASS configured correction consumption is included in the same-step available-power constraint')

local before=assert(loadfile('build/rc3-field-debug-1926/physics/aircraft_physics.before.lua'))()
local file=assert(io.open(profilePath,'rb'));local profile=assert(profiles.parse(file:read('*a')));file:close()
for _,kind in ipairs({'air','neutral','yaw','highgas','highspeed','wall','ceiling','stale','unavailable','3d'})do
    local c=setmetatable({},{__index=fixture.base});assert(profiles.apply(profile,c))
    if kind=='3d'then c.flight_mode='3d'end
    local states={f.new({x=0,y=0,z=10},0),f.new({x=0,y=0,z=10},0)}
    for i,m in ipairs({before,a})do
        local s=states[i];s.q=f.axis(1,0,0,math.pi);m.ensure(s,c)
        if kind~='air'then
            m.contact(s,s.p,kind=='wall'and{x=1,y=0,z=0}or kind=='ceiling'and{x=0,y=0,z=-1}or{x=0,y=0,z=1},0,.8,1,{surfacePoint=s.p,radius=.6})
        end
        if kind=='stale'then s.aircraftPhysics.elapsed=s.aircraftPhysics.elapsed+c.step*3 end
        if kind=='highspeed'then s.v.x=3 end
        local tilt=kind~='neutral'and kind~='yaw';local gas=kind=='highgas'and .2 or 0
        for _=1,8 do m.step(s,{x=tilt and 2 or 0,y=0,z=kind=='yaw'and 1 or 0},c,c.step,gas,kind~='unavailable',tilt or kind=='yaw',tilt)end
    end
    for _,key in ipairs({'w','x','y','z'})do assert(states[1].q[key]==states[2].q[key],'ordinary pose changed: '..kind)end
    for _,key in ipairs({'x','y','z'})do assert(states[1].omega[key]==states[2].omega[key],'ordinary torque response changed: '..kind)end
    for i=1,4 do assert(states[1].aircraftPhysics.rotorForces[i]==states[2].aircraftPhysics.rotorForces[i],'ordinary motor interval changed: '..kind)end
    assert(states[1].thrust==states[2].thrust,'ordinary thrust changed: '..kind)
end
print('PASS ten ordinary/stale/neutral/high-gas/high-speed/wall/ceiling/unavailable/3D controls preserve exact pre-fix response')

do
    local c=setmetatable({},{__index=fixture.base});assert(profiles.apply(profile,c))
    local s=f.new({x=0,y=0,z=1},0);s.q=f.axis(1,0,0,math.pi)
    s.battery={enabled=true,powerScale=1,massKg=.65}
    a.ensure(s,c);a.contact(s,s.p,{x=0,y=0,z=1},0,.8,1,{surfacePoint=s.p,radius=.6})
    a.step(s,{x=2,y=0,z=0},c,c.step,0,true,true,true)
    assert(s.aircraftPhysics.groundPowerBudgetW==0,'unknown pack cannot acquire a powered recovery budget')
    for _,force in ipairs(s.aircraftPhysics.rotorForces)do assert(force==0)end
    a.cutoff(s)
    assert(not s.aircraftPhysics.contactRecoveryRequested and not s.aircraftPhysics.manualRecovery and not s.aircraftPhysics.groundReversible)
end
print('PASS unknown electrical state grants no recovery power and same-step cutoff clears all powered-operation flags')

-- The persisted end-of-run input is character/unfocused, not an attempted flip.
-- Decode it with the exact captured calibration without inferring live intent.
local input=dofile('mod/Scripts/input.lua')
local h=assert(io.open('build/rc3-field-debug-1926/diagnostic/runtime/input.txt','rb'));local packet=assert(input.parse(h:read('*a')));h:close()
local calibration=assert(loadfile('build/rc3-field-debug-1926/diagnostic/calibration/calibration-1306801106.lua','t',{}))()
local control=input.controls(packet,fixture.base,calibration)
close(control.throttle,12544/65535);assert(not packet.focused and math.abs(control.roll)<fixture.base.deadband and math.abs(control.pitch)<fixture.base.deadband)
print('PASS captured raw input/calibration is decoded accurately without claiming it describes the earlier failed flip')
print(string.format('METRIC field_right_max_s=%.6f commanded_turn_max_s=%.6f physical_samples=%d opposed_samples=%d max_rotor_power_w=%.3f max_current_a=%.3f',maxRight,maxTurn,samples,opposed,maxPower,maxCurrent))
