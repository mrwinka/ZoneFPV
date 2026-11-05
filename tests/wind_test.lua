local wind=dofile('mod/Scripts/wind.lua')
local function close(a,b)assert(math.abs(a-b)<1e-8)end
local off=wind.new();for _=1,120 do
    local v=off:update(1/60);assert(not v.enabled and v.x==0 and v.y==0 and v.z==0)
end
local steady=wind.new({enabled=true,speed=4,heading=90,vertical=-1,gust=0,period=5})
local v=steady:sample(100);close(v.x,0);close(v.y,4);close(v.z,-1);assert(v.gust==0)
local options={enabled=true,speed=3,heading=43,vertical=.5,gust=5,period=4}
local a,b,c=wind.new(options,42),wind.new(options,42),wind.new(options,43)
local random=math.random;math.random=function()error('wind must not alter/use global RNG')end
for i=0,5000 do
    local time=i*.017;local x,y,z=a:sample(time),b:sample(time),c:sample(time)
    close(x.x,y.x);close(x.y,y.y);close(x.z,y.z)
    assert(x.gust>=0 and x.gust<=options.gust and x.speed<=options.speed+math.abs(options.vertical)+options.gust+1e-9)
    assert(x.x==x.x and x.y==x.y and x.z==x.z)
    if i==100 then assert(math.abs(x.x-z.x)+math.abs(x.y-z.y)+math.abs(x.z-z.z)>.01)end
end
math.random=random
for _=1,600 do a:update(1/60)end
for _=1,350 do b:update(1/35)end
v=a:sample(a.elapsed);local other=b:sample(b.elapsed);close(v.x,other.x);close(v.y,other.y);close(v.z,other.z)
local elapsed=a.elapsed;v=a:update(0);close(elapsed,a.elapsed)
local stable=a:sample(elapsed);close(v.x,stable.x);v.x=999;close(a:sample(elapsed).x,stable.x)
a:update(-1);assert(a.elapsed==elapsed)
local bounded=wind.new({enabled=true,speed=math.huge,gust=1000,period=0,heading=0/0,vertical=-100})
assert(bounded.settings.speed==3 and bounded.settings.gust==20 and bounded.settings.period==.5 and bounded.settings.vertical==-5)
local before=bounded.elapsed;bounded:update(1000);assert(bounded.elapsed-before==1,'long frames must not catch up in an unbounded loop')
local time=a.elapsed;a:configure({enabled=false});assert(a:update(0).speed==0 and a.elapsed==time)
a:configure(options);close(a:sample(time).x,stable.x)
print('PASS opt-in deterministic SI wind: constant/gust vectors, independent seeds/global RNG, bounded smooth magnitude, FPS/paused timing and defensive inputs')
