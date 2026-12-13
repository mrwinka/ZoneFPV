package.path='mod/Scripts/?.lua;'..package.path
local f=require('flight')
local c=setmetatable({gravity=0,linear_drag=0,quadratic_drag=0},{__index=require('config')})
local s=f.new({x=0,y=0,z=10},0)
local baseline=f.new({x=0,y=0,z=10},0)
s.v.x=12;baseline.v.x=12
local u={throttle=0,roll=0,pitch=0,yaw=0}
local last,raw,err,oldErr,time=nil,nil,0,0,0
for i=1,600 do
 local dt=1/({59,72,81,98,144,61})[i%6+1]
 time=time+dt
 f.advance(s,u,c,dt,function()end)
 f.advance(baseline,u,c,dt)
 local view=f.camera_sample(s,c.step)
 assert(s.p.x==baseline.p.x and s.p.z==baseline.p.z and s.q.w==baseline.q.w)
 assert(view.p.x<=s.p.x+1e-8 and view.p.x>=s.cameraPrevious.x-1e-8)
 if last then
  local expect=12*f.horizontal_scale(c.speed_preset)*dt
  err=math.max(err,math.abs(view.p.x-last-expect))
  oldErr=math.max(oldErr,math.abs(s.p.x-raw-expect))
 end
 last=view.p.x;raw=s.p.x
end
print('METRIC camera max displacement error m',oldErr,err)
assert(err<1e-8 and oldErr>.001)
s.cameraPrevious.q={w=-1,x=0,y=0,z=0}
s.q={w=1,x=0,y=0,z=0}
s.accumulator=c.step*.5
assert(math.abs(f.camera_sample(s,c.step).q.w)==1)
f.collide(s,{x=1,y=2,z=3},{x=0,y=0,z=1},0,0,2)
assert(f.camera_sample(s,c.step)==s)
f.advance(s,u,c,.2,function()end)
assert(f.camera_sample(s,c.step)==s)
