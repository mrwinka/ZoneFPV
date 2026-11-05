-- Opt-in, bounded quadrotor approximation. SI units; body X forward/Y right/Z up.
-- Cuboids and a parallel-axis sum supply a diagonal inertia approximation. The
-- products of inertia, propeller gyroscopic forces and structural flex are omitted.
-- References: Matthias Mueller, Basic Rigid Body Simulation (Ten Minute Physics,
-- inertia/contact inverse mass); Betaflight 4.3 Tuning Notes (Airmode mixer shift).
local M={}
local here=debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])')
local batteryModel=dofile(here..'battery.lua')
local function clamp(v,a,b)return math.max(a,math.min(b,v))end
local function finite(v)return type(v)=='number'and v==v and math.abs(v)<math.huge end
local axes={'x','y','z'}
local torqueAxes={'roll','pitch','yaw'}
local torqueNames={x='roll',y='pitch',z='yaw'}
local referenceGain={x=.0015,y=.0017,z=.0030}
-- Match the existing exponential rate_response at 90 percent: a critically
-- damped response reaches it when (1+x)*exp(-x)=.1, at x=3.88972016986743.
local criticalResponseRatio=math.log(10)/3.88972016986743
local defaults={bodyMassKg=.3751612903225807,bodySizeM={x=.20,y=.20,z=.045},
    batteryMassKg=.23983870967741935,batteryPosition={x=-.015,y=0,z=.035},batterySizeM={x=.075,y=.035,z=.04},
    cameraMassKg=.035,cameraPosition={x=.065,y=0,z=.015},cameraSizeM={x=.025,y=.025,z=.025},
    torqueNm={roll=.32,pitch=.32,yaw=.10},angularDamping=.006,correctionPowerW=0,
    armLengthM=.09,yawMomentArmM=.012,propDiameterM=.127}
local scalarRanges={bodyMassKg={.05,5},batteryMassKg={.01,5},cameraMassKg={0,3},
    angularDamping={0,.1},correctionPowerW={0,200},armLengthM={.02,.5},yawMomentArmM={.001,.1},propDiameterM={.03,.6}}
local vectorRanges={bodySizeM={.005,2},batterySizeM={.005,1},cameraSizeM={.001,1},
    batteryPosition={-.75,.75},cameraPosition={-.75,.75},torqueNm={.001,5}}
local function component(c,key,axis)
    local v=c[key];return type(v)=='table'and v[axis]or defaults[key][axis]
end
local function scalar(c,key)return c[key]==nil and defaults[key]or c[key]end
function M.validate(c)
    if c==nil then return end
    assert(type(c)=='table'and(c.enabled==nil or type(c.enabled)=='boolean'),'Invalid aircraft physics settings')
    for key,r in pairs(scalarRanges)do
        local v=scalar(c,key);assert(finite(v)and v>=r[1]and v<=r[2],'Invalid aircraft physics: '..key)
    end
    for key,r in pairs(vectorRanges)do
        assert(c[key]==nil or type(c[key])=='table','Invalid aircraft physics: '..key)
        for _,axis in ipairs(key=='torqueNm'and torqueAxes or axes)do
            local v=component(c,key,axis);assert(finite(v)and v>=r[1]and v<=r[2],'Invalid aircraft physics: '..key..'.'..axis)
        end
    end
end
local function cross(a,b)return{x=a.y*b.z-a.z*b.y,y=a.z*b.x-a.x*b.z,z=a.x*b.y-a.y*b.x}end
local function dot(a,b)return a.x*b.x+a.y*b.y+a.z*b.z end
local function rotate(q,v)
    local w,x,y,z=q.w,q.x,q.y,q.z
    return{x=(w*w+x*x-y*y-z*z)*v.x+2*(x*y-w*z)*v.y+2*(x*z+w*y)*v.z,
        y=2*(x*y+w*z)*v.x+(w*w-x*x+y*y-z*z)*v.y+2*(y*z-w*x)*v.z,
        z=2*(x*z-w*y)*v.x+2*(y*z+w*x)*v.y+(w*w-x*x-y*y+z*z)*v.z}
end
local function inverseRotate(q,v)return rotate({w=q.w,x=-q.x,y=-q.y,z=-q.z},v)end
local function batteryMass(b)
    return b and finite(b.capacity)and finite(b.cells)and(.025+3.7*b.cells*(b.capacity/1000)/155)or defaults.batteryMassKg
end
function M.mass(c,b)
    c=c or{};return scalar(c,'bodyMassKg')+(c.batteryMassKg or batteryMass(b))+scalar(c,'cameraMassKg')
end
function M.supply(c,b)
    if not(b and b.enabled)then return 1 end
    local supply=b.powerScale*b.massKg/.650
    if c.aircraftPower then supply=supply*(6/c.aircraftPower.cells)^2 end
    return clamp(supply,0,2)
end
local function recoveryPowerBudget(b)
    if not(b and b.enabled)then return end
    if b.depleted or not(finite(b.capacity)and b.capacity>0 and finite(b.cells)and b.cells>0
        and finite(b.remainingMah)and finite(b.temperatureC)and finite(b.polarization))then return 0 end
    -- The same pack model's instantaneous electrical maximum, including its
    -- existing C/current cap. Do not wait one simulation step for powerScale
    -- feedback when opposed motors can demand far more than net lift suggests.
    local soc=clamp(b.remainingMah/b.capacity,0,1)
    local resistance=b.cells*.004*(1500/b.capacity)^.85*(1+1.8*(1-soc)^3)
        *(1+math.max(0,20-b.temperatureC)*.025)
    local effective=math.max(.1,batteryModel.openCell(soc)*b.cells-b.polarization)
    local current=math.min(60*b.capacity/1000,effective/(2*resistance),1000)
    return math.max(0,current*(effective-current*resistance)-10)*(1-1e-9)
end
local function value(c,key,axis,b)
    if key=='batteryMassKg'and c[key]==nil then return batteryMass(b)end
    return axis and component(c,key,axis)or scalar(c,key)
end
local function configChanged(p,c,b)
    if not p then return true end
    for key in pairs(scalarRanges)do if p.configuration[key]~=value(c,key,nil,b)then return true end end
    for key in pairs(vectorRanges)do
        for _,axis in ipairs(key=='torqueNm'and torqueAxes or axes)do
            if p.configuration[key][axis]~=value(c,key,axis,b)then return true end
        end
    end
    return false
end
function M.properties(c,b)
    c=c or{};M.validate(c)
    local cfg={}
    for key in pairs(scalarRanges)do cfg[key]=value(c,key,nil,b)end
    for key in pairs(vectorRanges)do
        cfg[key]={}
        for _,axis in ipairs(key=='torqueNm'and torqueAxes or axes)do cfg[key][axis]=value(c,key,axis,b)end
    end
    local mass=cfg.bodyMassKg+cfg.batteryMassKg+cfg.cameraMassKg
    local com={x=0,y=0,z=0}
    for _,axis in ipairs(axes)do com[axis]=(cfg.batteryMassKg*cfg.batteryPosition[axis]+cfg.cameraMassKg*cfg.cameraPosition[axis])/mass end
    local inertia={x=0,y=0,z=0}
    local parts={{cfg.bodyMassKg,cfg.bodySizeM,{x=0,y=0,z=0}},
        {cfg.batteryMassKg,cfg.batterySizeM,cfg.batteryPosition},{cfg.cameraMassKg,cfg.cameraSizeM,cfg.cameraPosition}}
    for _,part in ipairs(parts)do
        local m,size,pos=part[1],part[2],part[3]
        local x,y,z=pos.x-com.x,pos.y-com.y,pos.z-com.z
        inertia.x=inertia.x+m*((size.y^2+size.z^2)/12+y*y+z*z)
        inertia.y=inertia.y+m*((size.x^2+size.z^2)/12+x*x+z*z)
        inertia.z=inertia.z+m*((size.x^2+size.y^2)/12+x*x+y*y)
    end
    return{massKg=mass,inertia=inertia,centerOfMass=com,configuration=cfg}
end
-- Recentring keeps the same aircraft. Carry only persistent wear; actuator,
-- contact, integration and body state belong to the fresh flight instance.
function M.carryWear(previous,current)
    assert(type(current)=='table','Flight state required for wear transfer')
    local prior=type(previous)=='table'and previous or{}
    local wear=type(prior.aircraftPhysics)=='table'and prior.aircraftPhysics.damage or prior.aircraftWearDamage
    wear=finite(wear)and clamp(wear,0,1)or 0
    current.aircraftWearDamage=wear
    if type(current.aircraftPhysics)=='table'then current.aircraftPhysics.damage=wear end
    return wear
end
function M.ensure(s,c)
    local opts=c.aircraftPhysics or{}
    local old=s.aircraftPhysics
    if not configChanged(old,opts,s.battery)then
        if not old.enabled then
            old.commandTorque.x,old.commandTorque.y,old.commandTorque.z=0,0,0
            old.collectiveForce=(s.thrust or 0)*old.massKg
            old.previousRate=nil;old.previousRateStep=nil
        end
        old.enabled=true;return old
    end
    local p=M.properties(opts,s.battery)
    p.enabled=true;p.elapsed=old and old.elapsed or 0
    p.damage=old and old.damage or(finite(s.aircraftWearDamage)and clamp(s.aircraftWearDamage,0,1)or 0)
    p.lastImpactTime=old and old.lastImpactTime or-math.huge
    p.contactCount=old and old.contactCount or 0;p.impactCount=old and old.impactCount or 0
    p.collectiveForce=old and old.collectiveForce or(s.thrust or 0)*p.massKg
    p.commandTorque={x=0,y=0,z=0};p.torque={x=0,y=0,z=0};p.rotorForces={0,0,0,0}
    p.headroom=1;p.motorLoad=0;p.correctionPowerW=0;p.rotorPowerW=0;p.contactDamage=0
    s.aircraftPhysics=p;return p
end
-- Equal-load actuator disk approximation, extended to four unequal rotor loads.
-- This counts Airmode corrections at zero collective and reverse/3D thrust.
function M.rotorPower(forces,gravity,diameter)
    local load=0
    for i=1,4 do load=load+math.abs(forces[i])^1.5 end
    local disk=math.pi*((diameter or .127)/2)^2
    return load/math.sqrt(2*1.225*disk)/.55+90*load/(.650*(gravity or 9.81))^1.5
end
local function equalPower(force,gravity,diameter)
    local f=math.abs(force)/4;return M.rotorPower({f,f,f,f},gravity,diameter)
end
local sx={1,1,-1,-1};local sy={1,-1,-1,1};local yaw={1,-1,1,-1}
local function mix(p,force,torque,maximum,supported,reversible,powerBudget,gravity)
    local direction=force<0 and-1 or 1
    -- Individual reversal is a deliberate grounded operation only. Ordinary
    -- flight and its Airmode allocation retain the nonreversible interval.
    local minimum=reversible and-maximum or 0
    local cfg=p.configuration;local base=clamp(math.abs(force)/4,0,maximum)
    local d,weight={},{}
    for i=1,4 do
        -- COM trim belongs to the allocated collective, including any Airmode
        -- shift. Trimming the requested force then scaling it with the control
        -- correction leaves a false torque whenever the motors saturate.
        weight[i]=1+sy[i]*p.centerOfMass.y/cfg.armLengthM+sx[i]*p.centerOfMass.x/cfg.armLengthM
        d[i]=sy[i]*torque.x*direction/(4*cfg.armLengthM)
            -sx[i]*torque.y*direction/(4*cfg.armLengthM)
            +yaw[i]*torque.z*direction/(4*cfg.yawMomentArmM)
    end
    local powerCoefficient=powerBudget and(1/math.sqrt(2*1.225*math.pi*(cfg.propDiameterM/2)^2)/.55
        +90/(.650*(gravity or 9.81))^1.5)
    local powerAt
    if powerBudget then powerAt=function(candidate,k)
        local load,tx,ty,tz=0,0,0,0
        for i=1,4 do
            local f=(candidate*weight[i]+d[i]*k)*direction
            load=load+math.abs(f)^1.5
            tx=tx+(sy[i]*cfg.armLengthM-p.centerOfMass.y)*f
            ty=ty-(sx[i]*cfg.armLengthM-p.centerOfMass.x)*f
            tz=tz+yaw[i]*cfg.yawMomentArmM*f
        end
        local correction=math.abs(tx)/cfg.torqueNm.roll+math.abs(ty)/cfg.torqueNm.pitch+math.abs(tz)/cfg.torqueNm.yaw
        return powerCoefficient*load+cfg.correctionPowerW*clamp(correction/3,0,1)
    end end
    if reversible then
        for i=1,4 do if math.abs(weight[i])>1e-12 then base=math.min(base,maximum/math.abs(weight[i]))end end
        if powerBudget and powerAt(base,0)>powerBudget then
            local low,high=0,base
            for _=1,16 do local mid=(low+high)/2;if powerAt(mid,0)<=powerBudget then low=mid else high=mid end end
            base=low
        end
    end
    -- Airmode may move collective by at most a quarter of motor capacity.
    -- Beyond that reserve, scale corrections rather than invent motor headroom.
    local reserve=supported and 0 or .25*maximum
    local minBase,maxBase=math.max(0,base-reserve),math.min(maximum,base+reserve)
    local function interval(k)
        local low,high=minBase,maxBase
        for i=1,4 do
            if math.abs(weight[i])<1e-12 then
                if d[i]*k<minimum or d[i]*k>maximum then return 1,0 end
            else
                local a,b=(minimum-d[i]*k)/weight[i],(maximum-d[i]*k)/weight[i]
                low=math.max(low,math.min(a,b));high=math.min(high,math.max(a,b))
            end
        end
        return low,high
    end
    local function fits(k)
        local low,high=interval(k)
        return low<=high and(not powerBudget or powerAt(clamp(base,low,high),k)<=powerBudget)
    end
    -- Heavy/asymmetric builds can need more than the normal Airmode reserve
    -- just to carry their own COM. Sacrifice lift before uncommanded rotation.
    if not fits(0)then minBase=0 end
    local allocation=1
    if not fits(1)then
        local a,b=0,1
        for _=1,20 do local mid=(a+b)/2;if fits(mid)then a=mid else b=mid end end
        allocation=a
    end
    local low,high=interval(allocation);base=clamp(base,low,high)
    local actual={x=0,y=0,z=0};local sum,absolute,minForce,maxForce=0,0,math.huge,0
    for i=1,4 do
        local f=clamp(base*weight[i]+d[i]*allocation,minimum,maximum)*direction
        p.rotorForces[i]=f;sum=sum+f;absolute=absolute+math.abs(f)
        minForce=math.min(minForce,math.abs(f));maxForce=math.max(maxForce,math.abs(f))
        actual.x=actual.x+(sy[i]*cfg.armLengthM-p.centerOfMass.y)*f
        actual.y=actual.y-(sx[i]*cfg.armLengthM-p.centerOfMass.x)*f
        actual.z=actual.z+yaw[i]*cfg.yawMomentArmM*f
    end
    p.allocationScale=allocation
    p.headroom=maximum>0 and(reversible and clamp(1-maxForce/maximum,0,1)or clamp(2*math.min(minForce,maximum-maxForce)/maximum,0,1))or 0
    -- Opposed motors can cancel net lift while still drawing real power.
    p.motorLoad=maximum>0 and absolute/(4*maximum)or 0
    p.maximumRotorForceN=maximum
    return sum,actual
end
local function integrate(s,p,torque,dt)
    local o,I=s.omega,p.inertia
    -- Implicit midpoint for the diagonal Euler equation. Four bounded fixed
    -- point iterations reduce free-spin energy drift without an unbounded solve.
    local x,y,z=o.x,o.y,o.z;local nx,ny,nz=x,y,z
    local damping=p.configuration.angularDamping
    for _=1,4 do
        local mx,my,mz=(x+nx)/2,(y+ny)/2,(z+nz)/2
        nx=clamp((x+dt*(torque.x-(I.z-I.y)*my*mz)/I.x)/(1+dt*damping/I.x),-80,80)
        ny=clamp((y+dt*(torque.y-(I.x-I.z)*mz*mx)/I.y)/(1+dt*damping/I.y),-80,80)
        nz=clamp((z+dt*(torque.z-(I.y-I.x)*mx*my)/I.z)/(1+dt*damping/I.z),-80,80)
    end
    -- Numerical envelope only; normal configured rates stay well below this.
    o.x,o.y,o.z=clamp(nx,-80,80),clamp(ny,-80,80),clamp(nz,-80,80)
    local speed=math.sqrt(o.x^2+o.y^2+o.z^2)
    if speed>1e-10 then
        local half=speed*dt/2;local a=math.cos(half);local k=math.sin(half)/speed
        local bx,by,bz=o.x*k,o.y*k,o.z*k;local q=s.q
        local w,qx,qy,qz=q.w,q.x,q.y,q.z
        q.w=w*a-qx*bx-qy*by-qz*bz;q.x=w*bx+qx*a+qy*bz-qz*by
        q.y=w*by-qx*bz+qy*a+qz*bx;q.z=w*bz+qx*by-qy*bx+qz*a
        local norm=math.sqrt(q.w^2+q.x^2+q.y^2+q.z^2)
        q.w,q.x,q.y,q.z=q.w/norm,q.x/norm,q.y/norm,q.z/norm
    end
end
function M.step(s,target,c,dt,throttle,available,pilotRotation,pilotTilt)
    local p=M.ensure(s,c);local cfg=p.configuration
    p.integrationStep=dt
    p.elapsed=p.elapsed+dt;p.motorsAvailable=available;p.contactDamage=0
    local b=s.battery
    local supply=M.supply(c,b)
    local referenceMass=c.aircraftPower and c.aircraftPower.massKg or .650
    local maximum=referenceMass*c.gravity*c.thrust_to_weight*supply*(1-.25*p.damage)/4
    local requestedForce=referenceMass*c.gravity*c.thrust_to_weight*((1-c.throttle_curve)*throttle+c.throttle_curve*throttle*math.abs(throttle))*supply
    p.collectiveForce=p.collectiveForce+(requestedForce-p.collectiveForce)*(1-math.exp(-dt/c.motor_response))
    local command=p.commandTorque;local lag=1-math.exp(-dt/c.motor_response)
    local floorContact=p.supportTime and p.elapsed-p.supportTime<=dt*1.5
    if pilotRotation==nil then pilotRotation=target.x~=0 or target.y~=0 or target.z~=0 end
    if pilotTilt==nil then pilotTilt=target.x~=0 or target.y~=0 end
    -- Record intent before the first floor hit, but authorize the recovery
    -- controller/motors only with fresh support. Actual world velocity keeps
    -- a fast glancing flight contact out of the manual ground operation.
    local scale=(c.speed_preset or 2)<2 and 1 or(c.speed_preset or 2)/2
    local slowRecovery=(s.v.x*scale)^2+(s.v.y*scale)^2+(s.v.z*1.5)^2<=2.5^2
    local recoveryCollective=c.flight_mode=='3d'and math.abs(throttle)<=1e-9
        or c.flight_mode~='3d'and throttle>=0 and throttle<=.12
    p.contactRecoveryRequested=available and maximum>0 and pilotTilt and recoveryCollective and slowRecovery
    local manualRates=floorContact and p.contactRecoveryRequested and c.flight_mode~='3d'
    local constrainedRates=floorContact or c.flight_mode=='3d'and math.abs(throttle)<=1e-9
    -- Tune the airborne rate servo to the actual inertia and the existing
    -- rate_response timing. Finite actuator lag, motor forces and torque caps
    -- still limit large commands. Derivative damping uses measured motion,
    -- so a stick step cannot create a derivative kick. Contact and reversible
    -- zero-collective recovery have a constrained/saturated plant: retain that
    -- proven rate law throughout the recovery, rather than feeding contact
    -- impulses into the free-body derivative when the feet briefly lift.
    local responseTime=math.max(c.rate_response,2*dt)
    local naturalTime=math.max(responseTime*criticalResponseRatio,2*dt)
    p.previousRate=p.previousRate or{x=s.omega.x,y=s.omega.y,z=s.omega.z}
    for _,axis in ipairs(axes)do
        local inertia=p.inertia[axis]
        -- Fast actuators already have a separate fast pole. Do not reduce
        -- feedback below the first-order gain when the requested response is slow.
        -- A wide/heavy custom frame must use its actual inertia during an
        -- explicitly requested ground flip too. The fixed reference gain can
        -- otherwise remain far below the existing torque limit and stall on
        -- an edge. Preserve the constrained derivative law and all actuator
        -- limits; neutral contact and ordinary airborne response are unchanged.
        local contactGain=manualRates and math.max(referenceGain[axis],inertia)or referenceGain[axis]
        local kp=constrainedRates and contactGain/c.rate_response
            or math.max(inertia/responseTime,inertia*c.motor_response/(naturalTime*naturalTime))
        -- I*tau*s^2 + (I + damping*tau + kd)*s + kp.
        local kd=not constrainedRates and math.max(0,2*math.sqrt(inertia*c.motor_response*kp)-inertia-cfg.angularDamping*c.motor_response)or 0
        local acceleration=(s.omega[axis]-p.previousRate[axis])/(p.previousRateStep or dt)
        p.previousRate[axis]=s.omega[axis]
        local desired=clamp(kp*(target[axis]-s.omega[axis])-kd*acceleration+cfg.angularDamping*s.omega[axis],
            -cfg.torqueNm[torqueNames[axis]],cfg.torqueNm[torqueNames[axis]])
        command[axis]=command[axis]+(desired-command[axis])*lag
    end
    p.previousRateStep=dt
    local force,torque=0,{x=0,y=0,z=0}
    -- Resting controller corrections must not start a ground roll. A deliberate
    -- stick command still needs the ordinary bounded motor reserve to tip the
    -- frame; suppressing that reserve also suppressed recovery from inversion.
    -- Explicit pilot intent distinguishes Angle levelling from stick input.
    local supported=floorContact
        and math.abs(p.collectiveForce)<=p.massKg*c.gravity*1.05 and not pilotRotation
    p.groundRecovery=false;p.manualRecovery=false;p.groundReversible=false;p.groundPowerBudgetW=nil
    p.groundRollLeverage=1;p.groundPitchLeverage=1
    if available and maximum>0 then
        local collective=p.collectiveForce
        local away=p.supportNormal and dot(rotate(s.q,{x=0,y=0,z=1}),p.supportNormal)or 1
        if c.flight_mode~='3d'and p.contactRecoveryRequested and floorContact then
            -- Complete the same bounded operation through the partial-upright
            -- edge pose. Reverting to the ordinary low-gas mixer at dot .35
            -- can stall before the frame reaches an upright support polygon.
            -- A low-gas roll/pitch command can rock a sideways/inverted frame.
            -- Emulate a manual turtle operation with the ordinary torque mixer:
            -- unload the feet below normal weight so this is not an automatic
            -- launch. Use the available four-rotor capacity, not one rotor's
            -- force as an accidental total limit. Opposed forward/reverse
            -- motors supply the requested tipping moment without extra lift.
            -- Every rotor remains bounded by the same battery-derived maximum
            -- and its absolute load is charged by rotorPower below.
            local reserve=math.min(4*maximum,p.massKg*c.gravity*p.supportNormal.z*.95)
            -- At a side contact, spinning the motors against the floor wastes
            -- the available moment. Choose the direction that loads the raised
            -- side for the commanded roll/pitch; on the flat back use reverse.
            local normal=inverseRotate(s.q,p.supportNormal)
            local raised=command.x*normal.y-command.y*normal.x
            local direction=math.abs(raised)>1e-8 and(raised<0 and-1 or 1)or(away<0 and-1 or 1)
            -- A body wider than its motor arms needs more ground leverage
            -- than the ordinary airborne servo. The geometry scales only this
            -- explicit low-gas operation; the real allocation, supply and COM
            -- trim still limit the delivered moment. No pose/impulse is set.
            local shape=p.collisionEnvelope or M.collisionEnvelope(s,c)
            local roll=math.max(1,(math.abs(shape.center.y)+shape.half.y)/cfg.armLengthM)
            local pitch=math.max(1,(math.abs(shape.center.x)+shape.half.x)/cfg.armLengthM)
            p.groundRollLeverage=roll;p.groundPitchLeverage=pitch
            local budget=recoveryPowerBudget(b);p.groundPowerBudgetW=budget
            force,torque=mix(p,direction*reserve,
                {x=command.x*2*roll,y=command.y*2*pitch,z=0},maximum,true,true,budget,c.gravity)
            p.groundRecovery=true;p.manualRecovery=true;p.groundReversible=true
        elseif c.flight_mode=='3d'and p.contactRecoveryRequested and floorContact and p.supportNormal then
            if collective*away<=p.massKg*c.gravity*1.05 then
                -- Explicit 3D roll/pitch at centre throttle requests reversible-motor
                -- recovery. Unload the finite feet with the existing quarter
                -- capacity reserve, directed away from the known floor.
                -- Neutral sticks, noncentre throttle and airborne control keep ordinary
                -- collective; no attitude or angular velocity is prescribed.
                collective=(away<0 and -1 or 1)*maximum
                supported=true;p.groundRecovery=true
            end
        end
        if not p.manualRecovery then force,torque=mix(p,collective,command,maximum,supported)end
        if supported then command.x,command.y,command.z=torque.x,torque.y,torque.z end
    else
        p.collectiveForce=0;p.commandTorque.x,p.commandTorque.y,p.commandTorque.z=0,0,0
        for i=1,4 do p.rotorForces[i]=0 end
        p.headroom=0;p.motorLoad=0;p.allocationScale=0;p.maximumRotorForceN=0
    end
    p.torque=torque;s.thrust=force/p.massKg
    p.rotorPowerW=M.rotorPower(p.rotorForces,c.gravity,cfg.propDiameterM)
    p.correctionPowerW=math.max(0,p.rotorPowerW-equalPower(p.collectiveForce,c.gravity,cfg.propDiameterM))
    if available then
        local correction=math.abs(torque.x)/cfg.torqueNm.roll+math.abs(torque.y)/cfg.torqueNm.pitch+math.abs(torque.z)/cfg.torqueNm.yaw
        local extra=cfg.correctionPowerW*clamp(correction/3,0,1)
        p.rotorPowerW=p.rotorPowerW+extra;p.correctionPowerW=p.correctionPowerW+extra
    end
    integrate(s,p,torque,dt)
    return p
end
function M.cutoff(s)
    local p=s.aircraftPhysics
    if not p or not p.enabled then return end
    p.collectiveForce=0;p.commandTorque.x,p.commandTorque.y,p.commandTorque.z=0,0,0
    p.contactRecoveryRequested=false;p.groundRecovery=false;p.manualRecovery=false;p.groundReversible=false
    p.torque.x,p.torque.y,p.torque.z=0,0,0
    for i=1,4 do p.rotorForces[i]=0 end
    p.motorsAvailable=false;p.headroom=0;p.motorLoad=0;p.allocationScale=0;p.maximumRotorForceN=0;p.groundRecovery=false;p.manualRecovery=false;p.contactRecoveryRequested=false
    p.rotorPowerW=0;p.correctionPowerW=0;s.thrust=0
end
local function inverseInertia(s,p,v)
    local body=inverseRotate(s.q,v)
    return rotate(s.q,{x=body.x/p.inertia.x,y=body.y/p.inertia.y,z=body.z/p.inertia.z})
end
local function frameVertices(p)
    if p.frameVertices then return p.frameVertices end
    local cfg,com=p.configuration,p.centerOfMass
    local vertices={}
    local function box(center,hx,hy,hz)
        for _,x in ipairs({-hx,hx})do for _,y in ipairs({-hy,hy})do for _,z in ipairs({-hz,hz})do
            vertices[#vertices+1]={x=center.x+x-com.x,y=center.y+y-com.y,z=center.z+z-com.z}
        end end end
    end
    -- The editable body dimensions are physical geometry, not an inertia-only
    -- cuboid. Do not silently clamp their contact footprint to the arm length.
    -- Props are flexible and are not rigid landing surfaces.
    local arm=cfg.armLengthM;local halfZ=cfg.bodySizeM.z/2
    box({x=0,y=0,z=0},cfg.bodySizeM.x/2,cfg.bodySizeM.y/2,halfZ)
    local pod=math.min(cfg.propDiameterM*.12,arm*.2,halfZ)
    for i=1,4 do box({x=sx[i]*arm,y=sy[i]*arm,z=0},pod,pod,halfZ)end
    box(cfg.batteryPosition,cfg.batterySizeM.x/2,cfg.batterySizeM.y/2,cfg.batterySizeM.z/2)
    if cfg.cameraMassKg>0 then box(cfg.cameraPosition,cfg.cameraSizeM.x/2,cfg.cameraSizeM.y/2,cfg.cameraSizeM.z/2)end
    p.frameVertices=vertices;return vertices
end
-- An oriented conservative hull of the rigid assembly and spinning prop discs.
-- The native box sweep uses this actual X/Y/Z envelope, relative to the COM;
-- the legacy radius only applies when assembly dynamics are disabled. A box
-- intentionally includes the empty corners between arms, bounding native work
-- to one shape rather than tracing every rotor/body part independently.
function M.collisionEnvelope(s,c)
    local p=M.ensure(s,c)
    if p.collisionEnvelope then return p.collisionEnvelope end
    local low={x=math.huge,y=math.huge,z=math.huge}
    local high={x=-math.huge,y=-math.huge,z=-math.huge}
    local function include(v)
        for _,axis in ipairs(axes)do low[axis]=math.min(low[axis],v[axis]);high[axis]=math.max(high[axis],v[axis])end
    end
    for _,v in ipairs(frameVertices(p))do include(v)end
    local cfg,com=p.configuration,p.centerOfMass
    local prop=cfg.propDiameterM/2
    for i=1,4 do
        for _,x in ipairs({-prop,prop})do for _,y in ipairs({-prop,prop})do
            include({x=sx[i]*cfg.armLengthM+x-com.x,y=sy[i]*cfg.armLengthM+y-com.y,z=-com.z})
        end end
    end
    local center,half={},{}
    for _,axis in ipairs(axes)do center[axis]=(low[axis]+high[axis])/2;half[axis]=(high[axis]-low[axis])/2 end
    local radius=math.sqrt((math.abs(center.x)+half.x)^2+(math.abs(center.y)+half.y)^2+(math.abs(center.z)+half.z)^2)
    p.collisionEnvelope={center=center,half=half,radius=radius}
    return p.collisionEnvelope
end
-- World-space COM-relative support manifold of the configured assembly. The
-- native sweep supplies a local surface plane, not the quad's contact shape.
function M.support(s,normal,lookahead)
    local p=s.aircraftPhysics;if not p or not p.enabled then return end
    local minimum=math.huge;local all={}
    for _,v in ipairs(frameVertices(p))do
        local point=rotate(s.q,v);local projection=dot(point,normal)
        minimum=math.min(minimum,projection);all[#all+1]={point=point,projection=projection}
    end
    local candidates,centroid={},{x=0,y=0,z=0}
    -- Two millimetres represent finite pad/strap compliance, avoiding a
    -- perpetual edge-to-edge chatter at an otherwise flat resting contact.
    for _,v in ipairs(all)do if v.projection<=minimum+.002+(lookahead or 0)then
        candidates[#candidates+1]=v.point
        centroid.x,centroid.y,centroid.z=centroid.x+v.point.x,centroid.y+v.point.y,centroid.z+v.point.z
    end end
    centroid.x,centroid.y,centroid.z=centroid.x/#candidates,centroid.y/#candidates,centroid.z/#candidates
    local selected={}
    -- Four separated points retain a landing polygon while bounding solver work.
    for _=1,math.min(4,#candidates)do
        local best,bestDistance=nil,-1
        for i,v in ipairs(candidates)do
            local nearest=math.huge
            for _,other in ipairs(#selected>0 and selected or{centroid})do
                nearest=math.min(nearest,(v.x-other.x)^2+(v.y-other.y)^2+(v.z-other.z)^2)
            end
            if nearest>bestDistance then best,bestDistance=i,nearest end
        end
        selected[#selected+1]=table.remove(candidates,best)
    end
    return{points=selected,minimum=minimum}
end
function M.contact(s,position,normal,restitution,friction,scale,info)
    local p=s.aircraftPhysics
    if not p or not p.enabled then return false end
    local length=math.sqrt(dot(normal,normal));if length<1e-8 then return true end
    local n={x=normal.x/length,y=normal.y/length,z=normal.z/length}
    local radius=info and info.radius or p.radius or .12
    local surface=info and info.surfacePoint
    local point=info and info.point
    local arms
    if surface or not point then
        -- Include feet reached during one integration step of the incoming
        -- descent. Otherwise a small bank can receive a one-edge impulse that
        -- numerically overshoots the opposite feet before the next 240 Hz step.
        local descent=math.max(0,-(s.v.x*scale*n.x+s.v.y*scale*n.y+s.v.z*1.5*n.z))
        local support=M.support(s,n,descent*(p.integrationStep or 1/240));arms=support.points
        -- Keep the native sweep's safe centre. The response uses the assembly's
        -- real support levers; it never moves inward across unqueried geometry.
        -- This is a frame-response proxy, not a native compound-shape sweep.
        p.supportDistance=-support.minimum
    else
        local r={x=point.x-position.x,y=point.y-position.y,z=point.z-position.z}
        if not finite(r.x)or not finite(r.y)or not finite(r.z)or dot(r,r)>(radius*2+.05)^2 then
            r={x=-n.x*radius,y=-n.y*radius,z=-n.z*radius}
        end
        arms={r}
    end
    local v={x=s.v.x*scale,y=s.v.y*scale,z=s.v.z*1.5}
    local incomingV={x=v.x,y=v.y,z=v.z}
    local incomingOmega={x=s.omega.x,y=s.omega.y,z=s.omega.z}
    local function contactVelocity(arm)
        local angular=cross(rotate(s.q,s.omega),arm)
        return{x=v.x+angular.x,y=v.y+angular.y,z=v.z+angular.z}
    end
    local function inverseMass(direction,pointArm)
        local arm=cross(pointArm,direction);return 1/p.massKg+dot(arm,inverseInertia(s,p,arm))
    end
    local function apply(direction,impulse,pointArm)
        local j={x=direction.x*impulse,y=direction.y*impulse,z=direction.z*impulse}
        v.x,v.y,v.z=v.x+j.x/p.massKg,v.y+j.y/p.massKg,v.z+j.z/p.massKg
        local angular=inverseRotate(s.q,cross(pointArm,j))
        s.omega.x=s.omega.x+angular.x/p.inertia.x
        s.omega.y=s.omega.y+angular.y/p.inertia.y
        s.omega.z=s.omega.z+angular.z/p.inertia.z
    end
    local approach=0
    for _,r in ipairs(arms)do approach=math.min(approach,dot(contactVelocity(r),n))end
    if n.z>.6 then
        p.supportTime=p.elapsed;p.supportPosition={x=position.x,y=position.y,z=position.z}
        p.supportNormal={x=n.x,y=n.y,z=n.z};p.supportFriction=friction;p.supportScale=scale
        p.holdSupport=true
    end
    p.contactCount=p.contactCount+1;p.contactDamage=0;p.contactSpeed=math.max(0,-approach);p.contactEnergy=0
    p.contactPointCount=#arms
    -- Coupled normal and Coulomb constraints share the real support levers.
    -- Accumulated impulses can be redistributed between feet as friction loads
    -- the front/rear pair, without an upright or angular-velocity constraint.
    local normalImpulse,rebound,frictionImpulse={}, {}, {}
    local tangent1=math.abs(n.z)<.9 and cross(n,{x=0,y=0,z=1})or cross(n,{x=0,y=1,z=0})
    local tangentLength=math.sqrt(dot(tangent1,tangent1))
    tangent1={x=tangent1.x/tangentLength,y=tangent1.y/tangentLength,z=tangent1.z/tangentLength}
    local tangent2=cross(n,tangent1)
    local tangentMass={}
    for i,r in ipairs(arms)do
        normalImpulse[i]=0;frictionImpulse[i]={x=0,y=0}
        local vn=dot(contactVelocity(r),n)
        rebound[i]=vn<-.5 and -clamp(restitution or 0,0,1)*vn or 0
        local a,b=cross(r,tangent1),cross(r,tangent2)
        local aa,bb,ab=1/p.massKg+dot(a,inverseInertia(s,p,a)),1/p.massKg+dot(b,inverseInertia(s,p,b)),dot(a,inverseInertia(s,p,b))
        tangentMass[i]={aa=aa,bb=bb,ab=ab,det=aa*bb-ab*ab}
    end
    for pass=1,12 do for i,r in ipairs(arms)do
        local vn=dot(contactVelocity(r),n)
        local inv=inverseMass(n,r)
        local nextImpulse=math.max(0,normalImpulse[i]+(rebound[i]-vn)/inv)
        local impulse=nextImpulse-normalImpulse[i];normalImpulse[i]=nextImpulse
        if pass==1 and vn<0 then p.contactEnergy=math.max(p.contactEnergy,.5*vn^2/inv)end
        apply(n,impulse,r)
        local slip=contactVelocity(r);local v1,v2=dot(slip,tangent1),dot(slip,tangent2)
        local k,old=tangentMass[i],frictionImpulse[i]
        local tx=old.x-(k.bb*v1-k.ab*v2)/k.det
        local ty=old.y-(k.aa*v2-k.ab*v1)/k.det
        local magnitude=math.sqrt(tx*tx+ty*ty);local limit=clamp(friction or 0,0,2)*normalImpulse[i]
        if magnitude>limit then tx,ty=tx*limit/magnitude,ty*limit/magnitude end
        apply(tangent1,tx-old.x,r);apply(tangent2,ty-old.y,r)
        old.x,old.y=tx,ty
    end end
    -- Coupled Newton restitution and Coulomb constraints can demand more
    -- outgoing energy than the incoming impact carries. Keep the same net
    -- impulse direction (and its Coulomb ratio), limited analytically by the
    -- zero-work boundary of E(alpha)=E(0)+alpha*A+alpha^2*B. This is an impact
    -- energy bound, not an orientation or angular-rate clamp.
    local dv={x=v.x-incomingV.x,y=v.y-incomingV.y,z=v.z-incomingV.z}
    local dw={x=s.omega.x-incomingOmega.x,y=s.omega.y-incomingOmega.y,z=s.omega.z-incomingOmega.z}
    local work=p.massKg*dot(incomingV,dv)
    local quadratic=.5*p.massKg*dot(dv,dv)
    for _,axis in ipairs(axes)do
        work=work+p.inertia[axis]*incomingOmega[axis]*dw[axis]
        quadratic=quadratic+.5*p.inertia[axis]*dw[axis]^2
    end
    p.contactPassivityScale=1
    if work+quadratic>1e-12 and quadratic>0 then
        local alpha=clamp(-work/quadratic,0,1)*(1-1e-12)
        p.contactPassivityScale=alpha
        for _,axis in ipairs(axes)do
            v[axis]=incomingV[axis]+alpha*dv[axis]
            s.omega[axis]=incomingOmega[axis]+alpha*dw[axis]
        end
    end
    if approach< -2 and p.elapsed-p.lastImpactTime>=.12 then
            local damage=clamp((p.contactEnergy-.5)*.012,0,.35)
            if damage>0 then
                p.contactDamage=damage;p.damage=clamp(p.damage+damage,0,1)
                p.lastImpactTime=p.elapsed;p.impactCount=p.impactCount+1
            end
    end
    s.v.x,s.v.y,s.v.z=v.x/scale,v.y/scale,v.z/1.5
    return true
end
-- During the same long callback, attitude-only integration has no swept
-- translation. Reuse that callback's established floor support at the held
-- position, so a remaining spin cannot integrate through its other feet.
-- This does not cache native clearance or query moving actors across frames.
function M.holdContact(s)
    local p=s.aircraftPhysics;local at=p and p.supportPosition
    if not(p and p.enabled and p.holdSupport and at and p.supportNormal and p.elapsed-p.supportTime<=1)then return end
    if (s.p.x-at.x)^2+(s.p.y-at.y)^2+(s.p.z-at.z)^2>.002^2 then return end
    return M.contact(s,s.p,p.supportNormal,0,p.supportFriction,p.supportScale,{surfacePoint=s.p,radius=p.radius})
end
return M
