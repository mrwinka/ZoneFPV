-- ZoneFPV: SI units, body X forward/Y right/Z up; Unreal conversion at boundary.
local M = {}
local here=debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])')
local battery=dofile(here..'battery.lua')
local aircraft=dofile(here..'aircraft_physics.lua')
local rates=dofile(here..'rates.lua')
local function clamp(x,a,b) return math.max(a,math.min(b,x)) end
M.clamp=clamp
-- Low presets use a transmitter-style throttle SCALE limit. Their translation
-- and aerodynamic coefficients are the same as 2x; no artificial braking.
function M.horizontal_scale(preset) return preset<2 and 1 or preset/2 end
local function throttle_limit(preset)
    if preset<=1 then return .7 end
    if preset<2 then return 0.7+(preset-1)*0.3 end
    return 1
end
function M.validate(c)
    assert(type(c.speed_preset)=='number' and c.speed_preset==c.speed_preset and c.speed_preset>=1 and c.speed_preset<=5,'Invalid config: speed_preset')
    local ranges={step={1/2000,1/60},gravity={0.1,30},thrust_to_weight={1.1,20},
        throttle_curve={0,1},expo={0,1},deadband={0,0.25},rate_response={0.001,1},
        motor_response={0.001,1},roll_rate={10,2000},pitch_rate={10,2000},yaw_rate={10,2000},
        linear_drag={0,10},quadratic_drag={0,2},restitution={0,1},fov={40,150},
        camera_tilt={-45,85},radius={0.02,1},max_distance={0,5000},surface_friction={0,2}}
    for name,range in pairs(ranges) do
        local v=c[name]
        assert(type(v)=='number' and v==v and v>=range[1] and v<=range[2], 'Invalid config: '..name)
    end
    aircraft.validate(c.aircraftPhysics)
end
function M.mul(a,b)
    return {w=a.w*b.w-a.x*b.x-a.y*b.y-a.z*b.z,
      x=a.w*b.x+a.x*b.w+a.y*b.z-a.z*b.y,
      y=a.w*b.y-a.x*b.z+a.y*b.w+a.z*b.x,
      z=a.w*b.z+a.x*b.y-a.y*b.x+a.z*b.w}
end
function M.rotate(q,v)
    -- Expanded q * v * conjugate(q), including non-unit quaternions. Avoid
    -- four temporary quaternion tables for a vector rotation.
    local w,x,y,z=q.w,q.x,q.y,q.z
    return {x=(w*w+x*x-y*y-z*z)*v.x+2*(x*y-w*z)*v.y+2*(x*z+w*y)*v.z,
        y=2*(x*y+w*z)*v.x+(w*w-x*x+y*y-z*z)*v.y+2*(y*z-w*x)*v.z,
        z=2*(x*z-w*y)*v.x+2*(y*z+w*x)*v.y+(w*w-x*x-y*y+z*z)*v.z}
end
function M.axis(x,y,z,angle)
    local s=math.sin(angle/2)
    return {w=math.cos(angle/2),x=x*s,y=y*s,z=z*s}
end
function M.new(p,yaw)
    return {p={x=p.x,y=p.y,z=p.z},v={x=0,y=0,z=0},q=M.axis(0,0,1,math.rad(yaw)),
        omega={x=0,y=0,z=0},thrust=0,accumulator=0}
end
function M.describe(c,b)
    local p=aircraft.properties(c.aircraftPhysics,b)
    local choice=c.aircraftPreset or 0;local profile=c.aircraftProfile and c.aircraftProfile.presetId or 0
    local model=c.rates and c.rates.model or 'LEGACY'
    if model~='LEGACY'and model~='ACTUAL'and model~='BETAFLIGHT'then model='UNKNOWN'end
    return string.format('Aircraft profile: choice=%d profile=%d dynamics=%d mass_kg=%.6g inertia_kgm2=%.6g/%.6g/%.6g pack=%dS/%dmAh battery=%d rates=%s rate_max_dps=%.4g/%.4g/%.4g mode=%s TWR=%.4g motor_reference=%.6gkg/%dS friction=%.4g',
        choice,profile,c.aircraftPhysics and c.aircraftPhysics.enabled and 1 or 0,p.massKg,p.inertia.x,p.inertia.y,p.inertia.z,
        b and b.cells or 6,b and b.capacity or 1500,b and b.enabled and 1 or 0,model,
        rates.degrees(c.rates,'roll',1,c.roll_rate,c.expo),rates.degrees(c.rates,'pitch',1,c.pitch_rate,c.expo),rates.degrees(c.rates,'yaw',1,c.yaw_rate,c.expo),
        c.flight_mode or 'acro',c.thrust_to_weight,
        c.aircraftPower and c.aircraftPower.massKg or .650,c.aircraftPower and c.aircraftPower.cells or 6,c.surface_friction)
end
function M.rate(x,rate,expo,deadband)
    x=clamp(x,-1,1)
    if math.abs(x)<=deadband then return 0 end
    x=(x<0 and -1 or 1)*(math.abs(x)-deadband)/(1-deadband)
    return math.rad(rate)*((1-expo)*x+expo*x*x*x)
end
local function configuredRate(u,c,axis,legacyRate)
    if c.rates and c.rates.model and c.rates.model~='LEGACY'then
        return rates.angularVelocity(c.rates,axis,u,legacyRate,c.expo,c.deadband)
    end
    return M.rate(u,legacyRate,c.expo,c.deadband)
end
local function targetRates(s,u,c)
    -- Acro sticks command body angular velocity. A finite motor response models
    -- the closed-loop rate controller; there is deliberately no angle levelling.
    local targetX=-configuredRate(u.roll,c,'roll',c.roll_rate)
    local targetY=configuredRate(u.pitch,c,'pitch',c.pitch_rate)
    local targetZ=configuredRate(u.yaw,c,'yaw',c.yaw_rate)
    if c.flight_mode=='angle' then
        -- Desired bank/pitch are angles, yaw remains an Acro rate.
        local q=s.q
        local roll=math.atan(2*(q.w*q.x+q.y*q.z),1-2*(q.x*q.x+q.y*q.y))
        local pitch=math.asin(clamp(2*(q.w*q.y-q.z*q.x),-1,1))
        local limit=math.rad(50)
        local rx=clamp(u.roll,-1,1);local py=clamp(u.pitch,-1,1)
        if math.abs(rx)<c.deadband then rx=0 end;if math.abs(py)<c.deadband then py=0 end
        local rollLimit,pitchLimit=math.rad(c.roll_rate),math.rad(c.pitch_rate)
        if c.rates and c.rates.model and c.rates.model~='LEGACY'then
            rollLimit=math.abs(configuredRate(1,c,'roll',c.roll_rate))
            pitchLimit=math.abs(configuredRate(1,c,'pitch',c.pitch_rate))
        end
        targetX=clamp((-rx*limit-roll)*6,-rollLimit,rollLimit)
        targetY=clamp((py*limit-pitch)*6,-pitchLimit,pitchLimit)
    end
    return targetX,targetY,targetZ
end
local function integrateAttitude(s,dt)
    local o=s.omega
    local speed=math.sqrt(o.x*o.x+o.y*o.y+o.z*o.z)
    if speed>1e-9 then s.q=M.mul(s.q,M.axis(o.x/speed,o.y/speed,o.z/speed,speed*dt)) end
    local q=s.q
    local norm=math.sqrt(q.w*q.w+q.x*q.x+q.y*q.y+q.z*q.z)
    q.w,q.x,q.y,q.z=q.w/norm,q.x/norm,q.y/norm,q.z/norm
end
local function attitude(s,u,c,dt)
    local targetX,targetY,targetZ=targetRates(s,u,c)
    local a=1-math.exp(-dt/c.rate_response)
    local o=s.omega
    o.x=o.x+(targetX-o.x)*a
    o.y=o.y+(targetY-o.y)*a
    o.z=o.z+(targetZ-o.z)*a
    integrateAttitude(s,dt)
end
local function legacyAttitudeStep(s,u,c,dt)
    if not s.linkLost and not(s.battery and s.battery.enabled and s.battery.depleted)then
        -- The link experiment is independently selectable. Without the inertia
        -- model there is no passive angular drag, but unavailable controls still
        -- cannot apply rate-controller braking or freeze the existing body spin.
        if s.controlLost then integrateAttitude(s,dt)else attitude(s,u,c,dt)end
    end
end
local function throttle(u,c,preset)
    local t=clamp(u.throttle,0,1)*throttle_limit(preset)
    if c.flight_mode=='3d' then
        local signed=clamp(u.throttle,0,1)*2-1
        t=math.abs(signed)<=0.06 and 0 or (signed<0 and -1 or 1)*(math.abs(signed)-0.06)/0.94*throttle_limit(preset)
    end
    return t
end
local function experimentalStep(s,u,c,dt,preset)
    local x,y,z=targetRates(s,u,c)
    local available=not(s.linkLost or s.controlLost or s.motorsOff or preset==0
        or s.battery and s.battery.enabled and s.battery.depleted)
    local pilotTilt=math.abs(u.roll)>c.deadband or math.abs(u.pitch)>c.deadband
    local pilotRotation=pilotTilt or math.abs(u.yaw)>c.deadband
    local p=aircraft.step(s,{x=x,y=y,z=z},c,dt,throttle(u,c,preset),available,pilotRotation,pilotTilt)
    p.radius=c.radius
end
function M.step(s,u,c,dt)
    -- Zero remains an invalid-config fail-safe motor cutoff for old callers,
    -- never a selectable speed. Saved settings migrate before validation.
    local preset=c.speed_preset or 2
    if preset>0 then preset=clamp(preset,1,5)end
    local scale=M.horizontal_scale(preset)
    if s.previousPreset and s.previousPreset~=preset and (s.previousPreset<2 or preset<2) then
        -- Changing motor power must not instantly destroy existing momentum.
        local ratio=M.horizontal_scale(s.previousPreset)/scale
        s.v.x,s.v.y=s.v.x*ratio,s.v.y*ratio
    end
    s.previousPreset=preset
    local experimental=c.aircraftPhysics and c.aircraftPhysics.enabled==true
    if experimental then experimentalStep(s,u,c,dt,preset)
    else
        if s.aircraftPhysics then s.aircraftPhysics.enabled=false end
        legacyAttitudeStep(s,u,c,dt)
        local t=throttle(u,c,preset)
        local power=s.battery and s.battery.enabled and s.battery.powerScale or 1
        if c.aircraftPower then power=c.aircraftPower.massKg/aircraft.mass(c.aircraftPhysics,s.battery)*aircraft.supply(c,s.battery)end
        local thrust=c.gravity*c.thrust_to_weight*((1-c.throttle_curve)*t+c.throttle_curve*t*math.abs(t))*power
        s.thrust=s.thrust+(thrust-s.thrust)*(1-math.exp(-dt/c.motor_response))
        if s.linkLost or s.controlLost or preset==0 or s.battery and s.battery.enabled and s.battery.depleted then s.thrust=0 end
    end
    battery.step(s.battery,s,c,dt)
    if s.battery and s.battery.enabled and s.battery.depleted then s.thrust=0;if experimental then aircraft.cutoff(s)end end
    local q,v,p=s.q,s.v,s.p
    -- Rotate only the body up axis; no vector or quaternion scratch tables.
    local upX=2*(q.x*q.z+q.w*q.y)
    local upY=2*(q.y*q.z-q.w*q.x)
    local upZ=q.w*q.w-q.x*q.x-q.y*q.y+q.z*q.z
    local wx,wy,wz=0,0,0
    local wind=c.aircraftPhysics and c.aircraftPhysics.wind
    if type(wind)=='table'and(wind.enabled==true or experimental and wind.enabled~=false)then
            -- Wind is world air-mass velocity in m/s, not another acceleration.
            local function finiteWind(x)return type(x)=='number'and x==x and math.abs(x)<math.huge and clamp(x,-100,100)or 0 end
            wx,wy,wz=finiteWind(wind.x),finiteWind(wind.y),finiteWind(wind.z)
            -- Displacement retains the accepted speed/vertical calibration;
            -- convert world wind once into the stored velocity coordinates.
            wx,wy,wz=wx/scale,wy/scale,wz/1.5
    end
    local ax,ay,az=v.x-wx,v.y-wy,v.z-wz
    local velocity=math.sqrt(ax^2+ay^2+az^2)
    local drag=c.linear_drag+c.quadratic_drag*velocity
    if experimental then
        -- Positive implicit damping remains stable for light custom airframes,
        -- large supported fixed steps and strong wind/drag combinations.
        local denominator=1+drag*dt
        v.x=(v.x+(upX*s.thrust+drag*wx)*dt)/denominator
        v.y=(v.y+(upY*s.thrust+drag*wy)*dt)/denominator
        v.z=(v.z+(upZ*s.thrust+drag*wz-c.gravity)*dt)/denominator
    else
        v.x=v.x+(upX*s.thrust-drag*ax)*dt
        v.y=v.y+(upY*s.thrust-drag*ay)*dt
        v.z=v.z+(upZ*s.thrust-drag*az-c.gravity)*dt
    end
    -- Keep the accepted gravity calibration. Low power affects the full
    -- body thrust vector, not gravity, time, angular rates or displacement.
    p.x=p.x+v.x*dt*scale
    p.y=p.y+v.y*dt*scale
    p.z=p.z+v.z*dt*1.5
end
function M.advance(s,u,c,dt,collision,attitudeClearance)
    if s.aircraftPhysics then s.aircraftPhysics.holdSupport=false end
    -- Bounded fixed steps: stalls do not produce a huge jump or a catch-up spiral.
    s.accumulator=s.accumulator+clamp(dt,0,0.1)
    while s.accumulator+1e-12>=c.step do
        local old=collision and {x=s.p.x,y=s.p.y,z=s.p.z,q={w=s.q.w,x=s.q.x,y=s.q.y,z=s.q.z}}
        -- Reuse the collision snapshot. Never extrapolate beyond a swept pose.
        s.cameraPrevious=old
        M.step(s,u,c,c.step)
        if collision and collision(s,old)==false then
            -- An impact-triggered payload ends this movement segment. Keep
            -- its contact position rather than stepping through the surface.
            s.accumulator=0;return false
        end
        s.accumulator=s.accumulator-c.step
    end
    -- Collision work stays bounded to 100 ms, but do not slow Acro rotation when
    -- streaming produces a long frame. No extra Unreal traces for these steps.
    local remaining=clamp(dt,0,1)-clamp(dt,0,0.1)
    if remaining>0 then s.cameraPrevious=nil end
    local prior=remaining>0 and attitudeClearance and {q={w=s.q.w,x=s.q.x,y=s.q.y,z=s.q.z},omega={x=s.omega.x,y=s.omega.y,z=s.omega.z}}
    while remaining>1e-12 do
        local step=math.min(remaining,c.step)
        if c.aircraftPhysics and c.aircraftPhysics.enabled==true then
            experimentalStep(s,u,c,step,c.speed_preset or 2);aircraft.holdContact(s)
        else legacyAttitudeStep(s,u,c,step)end
        battery.step(s.battery,s,c,step)
        if c.aircraftPhysics and c.aircraftPhysics.enabled==true and s.battery and s.battery.enabled and s.battery.depleted then aircraft.cutoff(s)end
        remaining=remaining-step
    end
    -- A long callback may contain multiple full turns. A single shortest-arc
    -- OBB sweep cannot prove that path clear. The optional bounded enclosing-
    -- sphere check admits the tail only in empty space; near geometry retain
    -- the last queried pose/rate rather than rotate through a wall unchecked.
    if prior and not attitudeClearance(s,prior)then
        s.q=prior.q;s.omega=prior.omega
        if s.aircraftPhysics then s.aircraftPhysics.previousRate={x=s.omega.x,y=s.omega.y,z=s.omega.z};s.aircraftPhysics.previousRateStep=c.step end
    end
end
function M.collide(s,position,normal,restitution,friction,speedPreset,contact)
    s.cameraPrevious=nil
    s.p={x=position.x,y=position.y,z=position.z}
    -- Resolve impulses using actual world velocity after axis scaling.
    local scale=M.horizontal_scale(speedPreset or 2)
    if aircraft.contact(s,position,normal,restitution,friction,scale,contact)then return end
    local vx,vy,vz=s.v.x*scale,s.v.y*scale,s.v.z*1.5
    local dot=vx*normal.x+vy*normal.y+vz*normal.z
    if dot<0 then
        -- Suppress tiny resting bounces. Coulomb friction consumes tangential
        -- momentum in proportion to the normal impulse, independent of FPS.
        local bounce=dot < -0.5 and restitution or 0
        local impulse=-(1+bounce)*dot
        local tx,ty,tz=vx-dot*normal.x,vy-dot*normal.y,vz-dot*normal.z
        local speed=math.sqrt(tx^2+ty^2+tz^2)
        local tangentScale=speed>0 and math.max(0,1-(friction or 0)*impulse/speed) or 0
        vx=tx*tangentScale-bounce*dot*normal.x
        vy=ty*tangentScale-bounce*dot*normal.y
        vz=tz*tangentScale-bounce*dot*normal.z
    end
    s.v.x,s.v.y,s.v.z=vx/scale,vy/scale,vz/1.5
end
-- Presentation only. Fixed-step motion, contacts and gameplay use s itself.
function M.camera_sample(s,step)
    local old=s.cameraPrevious
    if not old then return s end
    local t=clamp(s.accumulator/step,0,1)
    local a,b=old.q,s.q
    local u=1-t
    local v=(a.w*b.w+a.x*b.x+a.y*b.y+a.z*b.z<0) and -t or t
    local w,x,y,z=u*a.w+v*b.w,u*a.x+v*b.x,u*a.y+v*b.y,u*a.z+v*b.z
    local r=1/math.sqrt(w*w+x*x+y*y+z*z)
    local p=s.p
    return {p={x=u*old.x+t*p.x,y=u*old.y+t*p.y,z=u*old.z+t*p.z},
            q={w=w*r,x=x*r,y=y*r,z=z*r},aircraftPhysics=s.aircraftPhysics}
end
function M.camera_rotation(s,tilt,down)
    -- Both cameras are rigid mounts on the body. The lower camera's forward
    -- axis is body -Z; tilting/rolling/flipping the drone carries it along.
    local q=M.mul(s.q,M.axis(0,1,0,down and math.pi/2 or -math.rad(tilt)))
    -- Unreal FRotator conventions: positive pitch up, positive roll clockwise.
    local fx,fy,fz=1-2*(q.y*q.y+q.z*q.z),2*(q.x*q.y+q.w*q.z),2*(q.x*q.z-q.w*q.y)
    local horizontal=math.sqrt(fx*fx+fy*fy)
    if horizontal<1e-8 then
        -- At vertical pitch yaw and roll share an axis. Choose roll zero and
        -- preserve their combined rotation; atan2(0,0) would lose the mount.
        return {Pitch=math.deg(math.atan(fz,horizontal)),
            Yaw=math.deg(math.atan(2*(q.w*q.z-q.x*q.y),1-2*(q.x*q.x+q.z*q.z))),Roll=0}
    end
    return {Pitch=math.deg(math.atan(fz,horizontal)),
        Yaw=math.deg(math.atan(fy,fx)),
        Roll=-math.deg(math.atan(2*(q.w*q.x+q.y*q.z),1-2*(q.x*q.x+q.y*q.y)))}
end
function M.camera_position(s,down,radius)
    local p=s.p
    if not down then return p end
    -- Keep the mount inside the collision envelope so the lower view cannot
    -- protrude through a surface the drone itself has safely stopped against.
    local lower=-(radius or 0)*.75
    local body=s.aircraftPhysics
    if body and body.enabled then lower=(-body.configuration.bodySizeM.z/2-body.centerOfMass.z)*.75 end
    local offset=M.rotate(s.q,{x=0,y=0,z=lower})
    return {x=p.x+offset.x,y=p.y+offset.y,z=p.z+offset.z}
end
return M
