local link=dofile('mod/Scripts/experiment_link.lua')
local radio
if arg[1]then
    local f=assert(io.open(arg[1],'r'));local text=f:read('*a');f:close()
    radio=assert(load(text,'@mod/Scripts/radio_link.lua'))()
else radio=dofile('mod/Scripts/radio_link.lua')end
local owner,epoch={},{}
local off=link.new(nil,owner,epoch)
assert(not off.enabled and not off:update(1,{controlBlocked=true,videoBlocked=true},owner,epoch).controlLost)
local model=link.new({enabled=true,recoverSeconds=.25},owner,epoch)
for _=1,2 do assert(not model:update(1/60,{controlRSSI=0,videoRSSI=90},owner,epoch).controlLost)end
local r=model:update(1/60,{controlRSSI=0,videoRSSI=90},owner,epoch)
assert(r.controlLost and r.videoAvailable and r.controlLosses==1)
for _=1,60 do r=model:update(0,{controlRSSI=100,videoRSSI=100},owner,epoch)end
assert(r.controlLost,'paused/second zero-delta update may not advance recovery')
for _=1,60 do r=model:update(1/60,{controlRSSI=7,videoRSSI=100},owner,epoch)end
assert(r.controlLost,'weak positive signal may not chatter through the recovery hysteresis')
for _=1,14 do assert(model:update(1/60,{controlRSSI=100},owner,epoch).controlLost)end
r=model:update(1/60,{controlRSSI=100},owner,epoch);assert(r.controlAvailable and r.controlRecoveries==1)
local time=model.elapsed;local losses=model.control.losses
assert(model:update(1,{controlRSSI=0},{},epoch)==nil)
assert(model:update(1,{controlRSSI=0},owner,{})==nil)
assert(model.elapsed==time and model.control.losses==losses,'stale owner/epoch has zero state authority')
assert(not model:close(owner,{}));assert(model:close(owner,epoch));assert(not model:update(1,{},owner,epoch))

model=link.new({enabled=true,controlDropEvery=2,controlDropFor=.2,videoDropEvery=3,videoDropFor=.3,recoverSeconds=.1},owner,epoch)
local controlOnly,videoOnly=false,false
for _=1,400 do
    r=model:update(.01,{controlRSSI=100,videoRSSI=100},owner,epoch)
    controlOnly=controlOnly or r.controlLost and not r.videoLost
    videoOnly=videoOnly or r.videoLost and not r.controlLost
end
assert(controlOnly and videoOnly and r.controlRecoveries>=1 and r.videoRecoveries>=1)

local function session()return {origin={x=0,y=0,z=0},flight={p={x=100,y=0,z=0},thrust=25}}end
local s=session();local settings={enabled=true,range=100,attenuation=2}
local sources={experiment={enabled=true,controlRangeScale=1.25,videoRangeScale=1,recoverSeconds=.1},epoch=epoch}
r=assert(radio.update(s,settings,.1,sources))
assert(r.experimental and r.videoLost and not r.controlLost and r.rssi==0 and r.controlRSSI==20)
assert(not r.lost and not s.flight.linkLost and s.flight.controlLost==false and not radio.finished(s))
s.flight.p.x=130;r=radio.update(s,settings,.1,sources)
assert(r.controlLost and s.flight.controlLost and s.flight.thrust==0 and not radio.finished(s))
s.flight.p.x=10;r=radio.update(s,settings,.1,sources)
assert(r.controlAvailable and r.videoAvailable and not s.flight.controlLost and not s.flight.linkLost)
local modelTime=r.model.elapsed;sources.epoch={}
assert(radio.update(s,settings,1,sources)==nil and r.model.elapsed==modelTime)
sources.epoch=epoch
radio.lose(s,'destroyed')
s.flight.p.x=0;settings.enabled=false
for _=1,40 do r=radio.update(s,settings,.1,sources)end
assert(r.lost and r.reason=='destroyed' and s.flight.linkLost and radio.finished(s),
    'experiment recovery/settings may never clear the permanent destruction latch')
s=session();s.flight.p.x=0;settings.enabled=true
assert(radio.update(s,settings,.1,{experiment={enabled=true}})==nil and not s.radio,
    'experimental activation requires an explicit epoch')
sources.epoch=epoch;local old=radio.update(s,settings,.1,sources).model
r=radio.update(s,settings,0,{})
assert(not r.experimental and not s.flight.controlLost and not r.lost and old.closed,'OFF returns to ordinary behavior and retires recovery authority')
print('PASS independent recoverable control/video links: fade confirmation, hysteresis, paused timing, short bursts, exact epoch authority, range separation and permanent-latch isolation')
-- An explicit separate-link mode activates its ranges even when the legacy
-- single-channel simulation is OFF. Exercise the real profile/radio/flight
-- path rather than feeding precomputed qualities to the channel model.
local profiles=dofile('mod/Scripts/aircraft_profiles.lua')
local flight=dofile('mod/Scripts/flight.lua');local config=dofile('mod/Scripts/config.lua')
local p=profiles.defaults();p['link.enabled']=1;p['link.controlRangeScale']=1.25;p['link.videoRangeScale']=1
assert(profiles.apply(p,config))
local current={origin={x=0,y=0,z=100},flight=flight.new({x=100,y=0,z=100},0)}
local offSettings={enabled=false,range=100,attenuation=2}
local separate={experiment=config.experiments.link,epoch={}}
r=assert(radio.update(current,offSettings,.1,separate))
assert(r.videoLost and r.controlAvailable and not current.flight.controlLost,
    'separate-link ON silently acts as OFF when the legacy checkbox is disabled')
current.flight.p.x=130;r=radio.update(current,offSettings,.1,separate);assert(r.controlLost)
flight.advance(current.flight,{roll=1,pitch=1,yaw=1,throttle=1},config,.1)
assert(current.flight.thrust==0,'actual flight must obey a lost independent control channel')
current.flight.p.x=0
for _=1,4 do r=radio.update(current,offSettings,.1,separate)end
assert(r.controlAvailable and r.videoAvailable and not current.flight.controlLost and not current.flight.linkLost)
radio.update(current,offSettings,0,{})
current.flight.p.x=10000;assert(not radio.update(current,offSettings,.1).lost,'both OFF remains no spatial signal simulation')
print('PASS saved profile -> separate radio -> real flight cutoff/recovery with legacy signal OFF')
