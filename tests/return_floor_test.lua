local Guard=dofile('mod/Scripts/teleport_guard.lua')
local function pos(z,x)return {X=x or 100,Y=50,Z=z}end
local movement={MovementMode=1,stopped=0}
function movement:StopMovementImmediately()self.stopped=self.stopped+1 end
local pawn={CharacterMovement=movement}
function pawn:IsValid()return true end
function pawn:K2_GetActorLocation()return self.pos end
local current={pawn=pawn,pawnID=1,pcID=2,worldID=3}
local function move(p,target)p.pos=pos(target.Z,target.X)end
local function log()end
local function start(mode,hand,proxy,at)
 pawn.pos=at or pos(200);movement.MovementMode=mode
 local body={position=pos(200),lastPosition=pos(1800,800)}
 local s={pawn=pawn,previousMovementMode=mode,teleportGuard={origin=pos(200),handoff=hand}}
 if proxy then s.combat={proxy=body} else s.npcAnchor=body end
 Guard.prepareReturn(s)
 Guard.checkReturn(s,current,0,move,log)
end
start(1,false,true,pos(1800,800))
assert(pawn.pos.Z==200 and Guard.watching())
movement.MovementMode=3;pawn.pos=pos(174)
Guard.recover(current,.1,move,log)
assert(pawn.pos.Z==200 and movement.stopped==1)
pawn.pos=pos(163);Guard.recover(current,.45,move,log)
assert(pawn.pos.Z==200 and movement.stopped==2)
movement.MovementMode=1
Guard.recover(current,.5,move,log);Guard.recover(current,2.2,move,log)
assert(not Guard.watching())
start(1,true);assert(not Guard.watching())
start(3);assert(not Guard.watching())
start(1,false,false,pos(5000,3500));assert(pawn.pos.Z==5000 and not Guard.watching())
for _,at in ipairs({pos(250),pos(150,160),pos(-500)})do
 start(2);pawn.pos=at;movement.MovementMode=3;Guard.recover(current,.2,move,log)
 assert(pawn.pos==at and not Guard.watching())
end
start(1);movement.MovementMode=3;pawn.pos=pos(170)
Guard.recover({worldID=9,pawn=pawn,pawnID=1,pcID=2},.1,move,log)
assert(pawn.pos.Z==170 and not Guard.watching())
start(1);movement.MovementMode=3;pawn.pos=pos(165)
Guard.recover(current,5.1,move,log);assert(pawn.pos.Z==165 and not Guard.watching())
print('PASS return retry, late ground, landing, jump, teleport, ownership, expiry')
pawn.pos=pos(200)
local stationary={pawn=pawn,previousMovementMode=1,teleportGuard={origin=pos(200)}}
Guard.prepareReturn(stationary);Guard.checkReturn(stationary,current,0,move,log)
assert(Guard.watching())
movement.MovementMode=3;pawn.pos=pos(150)
Guard.recover(current,.1,function()error('transient')end,log)
Guard.recover(current,.2,move,log)
assert(pawn.pos.Z==200)
print('PASS stationary return and transient move refusal')
