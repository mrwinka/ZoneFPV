local reads=0
local poison=setmetatable({},{__index=function()reads=reads+1;error('retired native object read')end})
local visual=dofile('mod/Scripts/visual_guard.lua')
local visualState={active=true,camera=poison,pc=poison,world=poison,system=poison,
    playerCameraManager=poison,materials={poison},materialQueue={poison},nativeVisual=poison,
    nativeConcussion=poison,nativeConcussionSource=poison,pendingHooks={poison}}
local s={visualGuard=visualState,visualRecoveryToken={}}
visual.abandon(s);visual.abandon(s);visual.abandon(nil)
assert(not visualState.active and s.visualGuard==nil and s.visualRecoveryToken==nil and reads==0)
assert(visualState.camera==nil and visualState.nativeConcussion==nil and #visualState.materials==0)
local disarms={visual=0,concussion=0,source=0}
local nativeClient={
    visualDisarm=function()disarms.visual=disarms.visual+1 end,
    concussionDisarm=function()disarms.concussion=disarms.concussion+1 end,
    concussionSourceDisarm=function()disarms.source=disarms.source+1 end,
}
local gated={active=true,camera=poison,pc=poison,world=poison,nativeVisual=nativeClient,
    nativeConcussion=nativeClient,nativeConcussionSource=nativeClient}
s={visualGuard=gated};visual.abandon(s);visual.abandon(s)
assert(disarms.visual==1 and disarms.concussion==1 and disarms.source==1 and reads==0,
    'native gate disposal clears all three scalar client gates once without querying their old UObjects')
local weapons=dofile('mod/Scripts/drone_weapons.lua')
s={weapons={open=true,actor=poison,component=poison,world=poison}}
local owned=s.weapons
weapons.abandon(s);weapons.abandon(s);weapons.abandon(nil)
assert(not owned.open and s.weapons==nil and reads==0)
print('PASS explicit visual/weapon epoch abandonment is idempotent and makes no native queries or writes')
