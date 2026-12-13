local here=debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])')
local stencil=dofile(here..'../mod/Scripts/thermal_stencil_fields.lua')
local function fixture(depth,tag,mask)
    local mesh={bRenderCustomDepth=depth,CustomDepthStencilValue=tag,CustomDepthStencilWriteMask=mask,writes=0}
    function mesh:SetRenderCustomDepth(value)self.bRenderCustomDepth=value;self.writes=self.writes+1 end
    function mesh:SetCustomDepthStencilValue(value)self.CustomDepthStencilValue=value;self.writes=self.writes+1 end
    function mesh:SetCustomDepthStencilWriteMask(value)self.CustomDepthStencilWriteMask=value;self.writes=self.writes+1 end
    return {mesh=mesh},mesh
end
local function current()return true end

local body,mesh=fixture(false,0,3)
assert(stencil.apply(body,current,'clothing'))
assert(mesh.bRenderCustomDepth and mesh.CustomDepthStencilValue==242 and mesh.CustomDepthStencilWriteMask==0)
assert(stencil.apply(body,current,'clothing') and mesh.writes==3)
assert(stencil.apply(body,current,'skin') and mesh.CustomDepthStencilValue==241)
assert(stencil.release(body,current) and body.reflectedFields==nil)
assert(not mesh.bRenderCustomDepth and mesh.CustomDepthStencilValue==0 and mesh.CustomDepthStencilWriteMask==3)

local foreign,ownedElsewhere=fixture(true,29,1)
assert(not stencil.apply(foreign,current,'skin') and ownedElsewhere.writes==0)
assert(stencil.apply(body,current,'gear'))
mesh.CustomDepthStencilValue=29
assert(stencil.release(body,current) and mesh.CustomDepthStencilValue==29)

local partial,target=fixture(false,0,3)
function target:SetRenderCustomDepth(value)
    self.bRenderCustomDepth=value
    if value then error('failure after setter changed the component') end
end
assert(not stencil.apply(partial,current,'metal'))
assert(not target.bRenderCustomDepth and target.CustomDepthStencilValue==0 and target.CustomDepthStencilWriteMask==3)
assert(partial.reflectedFields==nil)

assert(stencil.apply(body,current,'skin'))
assert(not stencil.release(body,function()return false end))
assert(mesh.bRenderCustomDepth and body.reflectedFields)
assert(stencil.release(body,current) and not mesh.bRenderCustomDepth)
print('PASS reflected thermal visor component tuple, idempotence, foreign stencil, partial writes and retry')
