-- Reuse the frozen native OBB floor matrix, replacing only its small collision
-- adapter with the actual main.lua collide/attitudeClearance closures. No copy
-- of production collision policy lives in this integration fixture.
local function read(path)local f=assert(io.open(path,'rb'));local text=f:read('*a');f:close();return text end
local matrix=read('tests/assembly_native_contact_test.lua')
local actual=assert(read('mod/Scripts/main.lua'):match('(local function collide%(s,old%).-)%s*local function actionsAllowed'))
local old=assert(matrix:match('    local function collide%(body,old%).-\n    end\n    for _=1,30'))
local replacement=[[    local env={session=session,cfg=c,droneCollision=d,aircraftPhysics=a,flight=f,vec=vec,
        meters=function(p)return{x=p.X/100,y=p.Y/100,z=p.Z/100}end,system=system,
        weaponSettings={hasKamikaze=function()return false end},experiments={},math=math,ipairs=ipairs}
    local collide=assert(load(]]..string.format('%q',actual..'\nreturn collide')..[[,'@actual-main-assembly-contact','t',env))()
    for _=1,30]]
local first,last=assert(matrix:find(old,1,true))
matrix=matrix:sub(1,first-1)..replacement..matrix:sub(last+1)
assert(load(matrix,'@actual-main-native-OBB-floor-matrix','t',_ENV))()
print('PASS actual main assembly dispatch, native depenetration, deliberate upright support margin and contact radius integration')
local calls=0
local env={session={pawn={},camera={},noclip=true,weaponMode='normal'},cfg={collision=false,aircraftPhysics={enabled=true}},
    droneCollision={rotationClear=function()calls=calls+1;return false end},
    aircraftPhysics={collisionEnvelope=function()return{radius=.2}end},vec=function(p)return{X=p.x*100,Y=p.y*100,Z=p.z*100}end,
    weaponSettings={hasKamikaze=function(mode)return mode=='kamikaze'end}}
local tail=assert(load(actual..'\nreturn attitudeClearance','@actual-main-angular-clearance','t',env))()
assert(tail({p={x=0,y=0,z=1}})and calls==0,'ordinary noclip retains no-collision policy')
env.session.weaponMode='kamikaze'
assert(not tail({p={x=0,y=0,z=1}})and calls==1,'armed payload still needs bounded angular clearance when noclip/basic collision disabled')
env.cfg.aircraftPhysics.enabled=false
assert(tail({p={x=0,y=0,z=1}})and calls==1,'legacy mode keeps existing angular behavior')
env.session=nil;assert(not tail({p={x=0,y=0,z=1}})and calls==1,'retired session cannot approve geometry')
print('PASS actual main long-frame angular authority matches armed payload, noclip, legacy and retired-session policy')
