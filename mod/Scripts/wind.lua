-- Opt-in deterministic air-mass velocity, world axes in metres/second.
-- Pure Lua: no global random seed, engine access, frame impulses or I/O.
local M={}
local tau=2*math.pi
local function finite(v)return type(v)=='number'and v==v and math.abs(v)<math.huge end
local function bounded(v,a,b,d)return finite(v)and math.max(a,math.min(b,v))or d end
function M.defaults()return {enabled=false,speed=3,heading=0,vertical=0,gust=2,period=5}end
function M.normalize(settings)
    local s=type(settings)=='table'and settings or {}
    return {enabled=s.enabled==true,speed=bounded(s.speed,0,30,3),heading=bounded(s.heading,0,359,0),
        vertical=bounded(s.vertical,-5,5,0),gust=bounded(s.gust,0,20,2),period=bounded(s.period,.5,120,5)}
end
function M.new(settings,seed)
    local cfg=M.normalize(settings)
    seed=math.floor(bounded(seed,1,2147483646,1))
    local function phase()seed=(seed*16807)%2147483647;return seed/2147483647*tau end
    local a,b,c=phase(),phase(),phase()
    local heading=math.rad(cfg.heading)
    local steadyX,steadyY=cfg.speed*math.cos(heading),cfg.speed*math.sin(heading)
    local self={enabled=cfg.enabled,elapsed=0,settings=cfg}
    function self:configure(settings)
        cfg=M.normalize(settings);self.settings=cfg;self.enabled=cfg.enabled
        heading=math.rad(cfg.heading)
        steadyX,steadyY=cfg.speed*math.cos(heading),cfg.speed*math.sin(heading)
    end
    function self:sample(time)
        time=bounded(time,0,1e9,self.elapsed)
        if not self.enabled then return {x=0,y=0,z=0,speed=0,gust=0,enabled=false}end
        -- Smooth analytic gusts make the same time/seed independent of FPS.
        -- The gust direction is a unit vector, so its magnitude never exceeds
        -- the configured gust speed. No instantaneous position/rotation kick.
        local t=time/cfg.period*tau
        local magnitude=cfg.gust*(.5+.5*math.sin(t+a))^2
        local azimuth=heading+.55*math.sin(t*.73+b)
        local elevation=.15*math.sin(t*.47+c)
        local horizontal=magnitude*math.cos(elevation)
        local x=steadyX+horizontal*math.cos(azimuth)
        local y=steadyY+horizontal*math.sin(azimuth)
        local z=cfg.vertical+magnitude*math.sin(elevation)
        return {x=x,y=y,z=z,speed=math.sqrt(x*x+y*y+z*z),gust=magnitude,enabled=true}
    end
    function self:update(dt)
        self.elapsed=self.elapsed+bounded(dt,0,1,0)
        return self:sample(self.elapsed)
    end
    return self
end
return M
