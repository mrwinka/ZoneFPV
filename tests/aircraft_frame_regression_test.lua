package.path='mod/Scripts/?.lua;'..package.path
local flight=require('flight')
local aircraft=require('aircraft_physics')
local profiles=require('aircraft_profiles')
local base=require('config')
local count,failures=0,0
local function test(name,fn)
    local ok,reason=pcall(fn)
    if ok then count=count+1;print('PASS '..name)else failures=failures+1;print('FAIL '..name..': '..tostring(reason))end
end
local function near(a,b,t)assert(math.abs(a-b)<(t or 1e-9),tostring(a)..' ~= '..tostring(b))end
local function config(id)
    local c=setmetatable({},{__index=base});assert(profiles.apply(profiles.preset(id or 2),c,{}));return c
end
local function state(c)
    local s=flight.new({x=0,y=0,z=100},0);aircraft.ensure(s,c);return s
end
local function energy(s,c)
    local p=s.aircraftPhysics;local scale=flight.horizontal_scale(c.speed_preset)
    return .5*p.massKg*((s.v.x*scale)^2+(s.v.y*scale)^2+(s.v.z*1.5)^2)
        +.5*(p.inertia.x*s.omega.x^2+p.inertia.y*s.omega.y^2+p.inertia.z*s.omega.z^2)
end
test('neutral sticks keep every build still through the entire collective range',function()
    for id=1,3 do for _,mode in ipairs({'acro','3d'})do
        local c=config(id);c.flight_mode=mode
        -- Exercise both COM axes as well as the presets' actual camera/battery offset.
        for _,offset in ipairs({false,true})do
            if offset then c.aircraftPhysics.batteryPosition.y=.015;c.aircraftPhysics.cameraPosition.x=.065 end
            for _,throttle in ipairs({0,.12,.5,.75,.95,1})do
                local s=state(c)
                for _=1,480 do flight.step(s,{roll=0,pitch=0,yaw=0,throttle=throttle},c,c.step)end
                local p=s.aircraftPhysics
                near(s.omega.x,0,1e-8);near(s.omega.y,0,1e-8);near(s.omega.z,0,1e-8)
                near(p.torque.x,0,1e-10);near(p.torque.y,0,1e-10);near(p.torque.z,0,1e-10)
                for _,f in ipairs(p.rotorForces)do assert(math.abs(f)<=p.maximumRotorForceN+1e-10)end
            end
        end
    end end
end)
test('each commanded control axis retains its sign at saturation and in reverse',function()
    for _,mode in ipairs({'acro','3d'})do for _,throttle in ipairs({0,.3,1})do
        local c=config();c.flight_mode=mode
        for _,axis in ipairs({'roll','pitch','yaw'})do for _,sign in ipairs({-1,1})do
            local s=state(c);local u={roll=0,pitch=0,yaw=0,throttle=throttle};u[axis]=sign
            for _=1,90 do flight.step(s,u,c,c.step)end
            local field=({roll='x',pitch='y',yaw='z'})[axis]
            assert(s.omega[field]*sign*(axis=='roll'and -1 or 1)>.1,axis..' must keep deliberate control authority')
        end end
    end end
end)
test('frame support is orientation dependent and includes the top mounted pack',function()
    local c=config();local s=state(c);local n={x=0,y=0,z=1}
    local upright=aircraft.support(s,n)
    assert(#upright.points>=3,'an upright X frame needs a support polygon')
    local p=s.aircraftPhysics;near(upright.minimum,-p.configuration.bodySizeM.z/2-p.centerOfMass.z)
    s.q=flight.axis(1,0,0,math.pi)
    local inverted=aircraft.support(s,n)
    assert(#inverted.points>=3)
    near(inverted.minimum,-(p.configuration.batteryPosition.z+p.configuration.batterySizeM.z/2-p.centerOfMass.z))
    s.q=flight.axis(1,0,0,math.pi/2)
    local side=aircraft.support(s,n)
    assert(-side.minimum>-upright.minimum*2,'a side landing reaches the motors instead of a constant sphere radius')
end)
local function floor(s,c)
    if s.p.z<c.radius then
        flight.collide(s,{x=s.p.x,y=s.p.y,z=c.radius},{x=0,y=0,z=1},c.restitution,c.surface_friction,c.speed_preset,
            {surfacePoint={x=s.p.x,y=s.p.y,z=0},radius=c.radius})
        return true
    end
end
test('upright inverted and side frame landings settle without an upright clamp',function()
    for _,angle in ipairs({0,math.pi,math.pi/2,-math.pi/2})do
        local c=config();local s=state(c);s.motorsOff=true;s.p.z=.3;s.q=flight.axis(1,0,0,angle)
        s.v={x=.35,y=.2,z=-.5};local contacts=0;local initialUp=flight.rotate(s.q,{x=0,y=0,z=1}).z
        for _=1,1440 do
            flight.step(s,{roll=0,pitch=0,yaw=0,throttle=0},c,c.step)
            local before=energy(s,c)
            if floor(s,c)then contacts=contacts+1;assert(energy(s,c)<=before+1e-9,'contact must stay passive')end
        end
        assert(contacts>500 and math.abs(s.omega.x)+math.abs(s.omega.y)+math.abs(s.omega.z)<.05,
            string.format('angle=%g contacts=%d omega=%g/%g/%g height=%g up=%g/%g/%g points=%d v=%g/%g/%g',angle,contacts,s.omega.x,s.omega.y,s.omega.z,s.p.z,
                flight.rotate(s.q,{x=0,y=0,z=1}).x,flight.rotate(s.q,{x=0,y=0,z=1}).y,flight.rotate(s.q,{x=0,y=0,z=1}).z,
                s.aircraftPhysics.contactPointCount or -1,s.v.x,s.v.y,s.v.z))
        local finalUp=flight.rotate(s.q,{x=0,y=0,z=1}).z
        if initialUp<-.99 then assert(finalUp<-.99,'an inverted landing must remain possible')end
        near(s.p.z,c.radius,1e-8) -- response must preserve the actual native swept clearance
    end
end)
test('a real angular impact can overturn the frame and dissipate its spin',function()
    local c=config();local s=state(c);s.motorsOff=true;s.p.z=.3;s.omega.x=30
    local inverted=false
    for _=1,1800 do
        flight.step(s,{roll=0,pitch=0,yaw=0,throttle=0},c,c.step)
        floor(s,c);inverted=inverted or flight.rotate(s.q,{x=0,y=0,z=1}).z<-.5
    end
    assert(inverted,'finite frame support must permit a physical flip')
    assert(math.abs(s.omega.x)+math.abs(s.omega.y)+math.abs(s.omega.z)<.05,
        string.format('passive frame contact must end the tumble; omega=%g/%g/%g',s.omega.x,s.omega.y,s.omega.z))
end)
test('rotated finite frame impacts remain passive and retain frictionless rebound',function()
    math.randomseed(220761)
    local function random(a,b)return a+(b-a)*math.random()end
    for i=1,1200 do
        local c=config(i%3+1);local s=state(c)
        s.q=flight.mul(flight.axis(1,0,0,random(-math.pi,math.pi)),flight.axis(0,1,0,random(-math.pi,math.pi)))
        s.v={x=random(-8,8),y=random(-8,8),z=random(-8,8)}
        s.omega={x=random(-25,25),y=random(-25,25),z=random(-25,25)}
        local azimuth=random(-math.pi,math.pi);local slope=random(-1,1)
        local n={x=math.sqrt(1-slope*slope)*math.cos(azimuth),y=math.sqrt(1-slope*slope)*math.sin(azimuth),z=slope}
        local position={x=s.p.x,y=s.p.y,z=s.p.z};local before=energy(s,c)
        flight.collide(s,position,n,random(0,1),random(0,2),c.speed_preset,
            {surfacePoint={x=position.x-n.x*c.radius,y=position.y-n.y*c.radius,z=position.z-n.z*c.radius},radius=c.radius})
        assert(energy(s,c)<=before+1e-8,'frame contact created energy at sample '..i)
        near(s.p.x,position.x);near(s.p.y,position.y);near(s.p.z,position.z)
    end
    local c=config();local s=state(c);s.v.z=-2/1.5
    flight.collide(s,s.p,{x=0,y=0,z=1},.5,0,c.speed_preset,{point={x=s.p.x,y=s.p.y,z=s.p.z-c.radius},radius=c.radius})
    near(s.v.z*1.5,1,1e-8)
end)
test('long frame held support expires before the next callback and does not add queries',function()
    local c=config();local s=state(c);s.p.z=c.radius;s.omega.x=1
    local queries=0
    local function collide(body)queries=queries+1;floor(body,c)end
    flight.advance(s,{roll=0,pitch=0,yaw=0,throttle=0},c,.4,collide)
    assert(queries==24,'held support must use no additional native sweeps')
    local contacts=s.aircraftPhysics.contactCount
    -- Keep the next callback inside the old position tolerance, so this
    -- negative case specifically proves callback cancellation, not separation.
    local at=s.aircraftPhysics.supportPosition
    s.p={x=at.x,y=at.y,z=at.z};s.v={x=0,y=0,z=0};c.gravity=.1
    flight.advance(s,{roll=0,pitch=0,yaw=0,throttle=0},c,.4)
    assert((s.p.x-at.x)^2+(s.p.y-at.y)^2+(s.p.z-at.z)^2<.002^2)
    assert(s.aircraftPhysics.contactCount==contacts,'an old callback floor must not replay when collision is disabled')
end)
assert(failures==0,tostring(failures)..' aircraft frame regressions failed')
print('PASS '..count..' aircraft frame regression tests')
