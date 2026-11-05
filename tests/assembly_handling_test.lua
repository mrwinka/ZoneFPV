package.path='mod/Scripts/?.lua;'..package.path
local f=require('flight');local a=require('aircraft_physics');local profiles=require('aircraft_profiles')
local base=require('config');local battery=require('battery')
local total=0
local function test(name,fn)fn();total=total+1;print('PASS '..name)end
local function setup(id,axis,angle)
    local c=setmetatable({},{__index=base});local pack={};assert(profiles.apply(profiles.preset(id),c,pack));c.flight_mode='acro'
    local s=f.new({x=0,y=0,z=1},0);s.battery=battery.new(pack)
    s.q=f.axis(axis=='roll'and 1 or 0,axis=='pitch'and 1 or 0,0,math.rad(angle or 0))
    a.ensure(s,c)
    local function floor(body)
        local support=a.support(body,{x=0,y=0,z=1})
        if body.p.z+support.minimum<=0 then
            local pos={x=body.p.x,y=body.p.y,z=-support.minimum}
            f.collide(body,pos,{x=0,y=0,z=1},c.restitution,c.surface_friction,c.speed_preset,{surfacePoint={x=body.p.x,y=body.p.y,z=0},radius=1})
        end
    end
    s.p.z=-a.support(s,{x=0,y=0,z=1}).minimum
    return s,c,floor
end
local zero={roll=0,pitch=0,yaw=0,throttle=0}
test('every ready build tracks both pitch and roll signs without oscillating after release',function()
    for id=1,3 do for _,axis in ipairs({'roll','pitch'})do for _,sign in ipairs({-1,1})do
        local s,c=setup(id,axis,0);s.p.z=100;c.linear_drag=0;c.quadratic_drag=0
        local u={roll=0,pitch=0,yaw=0,throttle=.4};u[axis]=sign*.35
        local maximum=0
        for _=1,240 do f.step(s,u,c,c.step);maximum=math.max(maximum,math.abs(s.omega[axis=='roll'and'x'or'y']))end
        local target=f.rate(.35,c[axis..'_rate'],c.expo,c.deadband)
        local actual=s.omega[axis=='roll'and'x'or'y']*sign*(axis=='roll'and -1 or 1)
        assert(actual>target*.80 and actual<target*1.15,'ready rate tracking '..id..axis..' '..actual..' target '..target)
        assert(maximum<target*1.3,'ready rate oscillation')
        for _=1,240 do f.step(s,zero,c,c.step)end
        assert(math.abs(s.omega.x)+math.abs(s.omega.y)+math.abs(s.omega.z)<.05,'ready release braking')
    end end end
end)
test('custom XYZ changes inertia without destabilizing the actual rate controller',function()
    for _,dimension in ipairs({'x','y','z'})do for _,axis in ipairs({'roll','pitch'})do for _,sign in ipairs({-1,1})do
        local s,c=setup(2,axis,0);s.p.z=100
        c.aircraftPhysics.bodySizeM[dimension]=dimension=='z'and .2 or .6
        local u={roll=0,pitch=0,yaw=0,throttle=.4};u[axis]=sign*.35
        local target=f.rate(.35,c[axis..'_rate'],c.expo,c.deadband)
        local maximum=0
        for _=1,480 do
            f.step(s,u,c,c.step)
            local actual=math.abs(s.omega[axis=='roll'and'x'or'y']);maximum=math.max(maximum,actual)
            assert(s.q.w==s.q.w and actual<target*1.35,'custom dimensions caused rate oscillation')
        end
        local actual=s.omega[axis=='roll'and'x'or'y']*sign*(axis=='roll'and-1 or 1)
        assert(actual>target*.85 and actual<target*1.15,'custom dimension rate failed to converge')
        for _=1,480 do f.step(s,zero,c,c.step)end
        assert(math.abs(s.omega.x)+math.abs(s.omega.y)+math.abs(s.omega.z)<.05,'custom release failed to settle')
    end end end
end)
test('ready builds manually leave upright support and right side/inverted poses on either axis',function()
    local maximum=0
    for id=1,3 do for _,axis in ipairs({'roll','pitch'})do for _,sign in ipairs({-1,1})do for _,angle in ipairs({0,90,180})do
        local s,c,floor=setup(id,axis,angle)
        for _=1,30 do f.advance(s,zero,c,1/120,floor)end
        local u={roll=0,pitch=0,yaw=0,throttle=0};u[axis]=sign
        local tipped=angle~=0;local done=false
        for i=1,480 do
            f.advance(s,u,c,1/120,floor)
            local up=f.rotate(s.q,{x=0,y=0,z=1}).z
            if up<0 then tipped=true end
            if tipped and up>=.9 then maximum=math.max(maximum,i/120);done=true;break end
        end
        assert(done,string.format('ground rotation build%d %s sign%d start%d',id,axis,sign,angle))
        for _=1,240 do f.advance(s,zero,c,1/120,floor)end
        assert(f.rotate(s.q,{x=0,y=0,z=1}).z>.9,'must settle upright after release')
        local height=s.p.z
        for _=1,120 do f.advance(s,{roll=0,pitch=0,yaw=0,throttle=.7},c,1/120,floor)end
        assert(s.p.z>height+.5,'ready build lift after ground recovery')
    end end end end
    print(string.format('METRIC ready_all_axes_poses36 max_full_rotation_or_recovery_seconds %.4f',maximum))
end)
print('PASS '..total..' assembly handling groups')
