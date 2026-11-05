-- Observable trajectory regression, independent of recovery implementation flags.
package.path=(arg[1]or'mod/Scripts')..'/?.lua;'..package.path
local f=require('flight');local profiles=require('aircraft_profiles')
local battery=require('battery');local base=require('config')
local c=setmetatable({},{__index=base});local pack={}
assert(profiles.apply(profiles.preset(2),c,pack));c.flight_mode='acro'
local s=f.new({x=0,y=0,z=c.radius},0);s.battery=battery.new(pack)
s.q=f.axis(1,0,0,math.pi/2)
local function floor(b)
 if b.p.z<c.radius then
  f.collide(b,{x=b.p.x,y=b.p.y,z=c.radius},{x=0,y=0,z=1},c.restitution,c.surface_friction,c.speed_preset,
   {surfacePoint={x=b.p.x,y=b.p.y,z=0},radius=c.radius})
 end
end
local zero={roll=0,pitch=0,yaw=0,throttle=0}
for _=1,30 do f.advance(s,zero,c,1/120,floor)end
local best=-1;local elapsed=0
for i=1,240 do
 f.advance(s,{roll=-1,pitch=0,yaw=0,throttle=0},c,1/120,floor)
 best=math.max(best,f.rotate(s.q,{x=0,y=0,z=1}).z);elapsed=i/120
 if best>=.9 then break end
end
print(string.format('METRIC side-to-upright best_up%.9f seconds%.4f',best,elapsed))
assert(best>=.9,'manual low-gas Acro must right a grounded sideways frame within two seconds')
print('PASS observable grounded Acro side-to-upright trajectory')
