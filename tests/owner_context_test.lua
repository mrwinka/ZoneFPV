local M=dofile('mod/Scripts/owner_context.lua')
local serial=0
local function object(fields)
    serial=serial+1
    local o=fields or {};o.address=o.address or serial;o.name=o.name or ('Object_'..serial)
    function o:IsValid()return not self.invalid end
    function o:GetAddress()return self.address end
    function o:GetFName()return {ToString=function()return self.name end}end
    return o
end
local world=object();local pawn=object({GetWorld=function()return world end})
local pc=object({Pawn=pawn,GetWorld=function()return world end})
local monitor=M.new();local first,changed=monitor:update(pc)
assert(first and not changed and M.same(first,M.capture(pc)))
assert(not select(2,monitor:update(pc)),'normal frames must retain the epoch')
local oldWorld,oldPawn=world,pawn
local oldReads=0
for _,old in ipairs({oldWorld,oldPawn})do
    for key,value in pairs(old)do if type(value)=='function'then old[key]=function()oldReads=oldReads+1;error('retired wrapper read')end end end
end
world=object();pawn=object({GetWorld=function()return world end});pc.Pawn=pawn
local second,turnover=monitor:update(pc)
assert(second and turnover and oldReads==0,'only fresh pawn/world may authorize a new epoch')
local address=pawn.address
pc.Pawn=object({address=address,name='ReusedPawn',GetWorld=function()return world end})
assert(select(2,monitor:update(pc)),'same address with a different UObject name must retire the epoch')
pc.Pawn=nil;assert(select(2,monitor:update(pc))and monitor.current==nil)
assert(not select(2,monitor:update(pc)),'an unavailable interval cannot repeatedly manufacture epochs')
pc.Pawn=pawn;assert(select(2,monitor:update(pc)))
local restart,forced=monitor:update(pc,'ClientRestart')
assert(restart and forced and monitor.generation==5)
world.bIsTearingDown=true;assert(M.capture(pc)==nil)
world.bIsTearingDown=false;pawn.IsActorBeingDestroyed=function()return true end
assert(M.capture(pc)==nil)
print('PASS fresh owner epochs, no retired wrapper reads, reused-address rejection, unavailable interval, restart and teardown guards')
