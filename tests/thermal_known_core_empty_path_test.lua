-- Repeated native discovery after the selected core disappears. These are
-- production modules with injected loaded objects, not rendered-game proof.
if arg[1]then
 local original=dofile
 function dofile(path)
  if path=='mod/Scripts/vision.lua'then
   local f=assert(io.open(arg[1],'rb'));local text=f:read('*a');f:close()
   return assert(load(text,'@mod/Scripts/vision.lua'))()
  end
  return original(path)
 end
end
ZONEFPV_THERMAL_EVENT_FIXTURE_ONLY=true
local E=dofile('tests/thermal_event_repair_test.lua');ZONEFPV_THERMAL_EVENT_FIXTURE_ONLY=nil
local a,n,roots=E.fixture(1,3,4);local root=roots[1]
root.body.asset.GetFullName=function()return'/Game/SK_chevron.SK_chevron'end
E.ready(a,n)
local g=a.session.vision;local tracked=g.actors[root.body.entry.key]
assert(tracked.core and tracked.core.mesh==root.rows[2].mesh,'fixture must initially choose a full outfit after its patch-only primary')
local known=g.meshes[root.rows[3].mesh:GetAddress()]
assert(known and #known.ownership.path==0,'native known outfit must carry the actual empty advisory path')
root.rows[2].mesh.alive=false -- Actual disappearance invalidates the saved hint.
table.remove(root.components,2)
local fresh=E.A.V.fieldComponent(a,{type=3,actor=root.body.entry.actor,name='NPC:ReplacementBody',assetName='/Game/SK_ful_replacement.SK_ful_replacement'})
table.remove(a.session.worldExperiments.entries);fresh.entry=root.body.entry;fresh.mesh.parent=root.body.mesh
fresh.mesh.bRenderCustomDepth=false;fresh.mesh.CustomDepthStencilValue=18;fresh.mesh.CustomDepthStencilWriteMask=4
root.components[#root.components+1]=fresh.mesh
local handle='component-'..fresh.mesh:GetAddress()
n.proofs[handle]={identity=n.identity(fresh.mesh),owner=n.identity(root.body.entry.actor),root='area-root-1',rootToken='area-root-1',world='world-1',path={},nativeToken=handle}
local hotAt
for frame=1,150 do a.tick();if fresh.mesh.bRenderCustomDepth then hotAt=frame;break end end
assert(not g.logged['native-discovery'],'knownCore must not read legacy path[1].actors on an empty native path')
assert(hotAt and tracked.core and tracked.core.mesh==root.rows[3].mesh,'known native outfit must select a replacement core and discover the fresh body')
E.A.V.untouched(fresh);assert(a.maxActiveCalls()<=1)
print('PASS a disappeared native core reuses a known empty-path outfit and prepares its fresh replacement at update'..hotAt)
