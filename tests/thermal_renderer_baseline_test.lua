-- Actual production Vision/Backend/Port/Lease, loaded objects,9ms RPC/30Hz.
-- A positive asset identity transition is an advisory refresh event; it grants
-- no native authority and does not prove render-thread/GPU publication.
ZONEFPV_THERMAL_EVENT_FIXTURE_ONLY=true
local E=dofile('tests/thermal_event_repair_test.lua');ZONEFPV_THERMAL_EVENT_FIXTURE_ONLY=nil
local V=E.A.V.vision
local function check(v,m)assert(v,m or'check failed')end
local passed=0
local focus=os.getenv('ZONEFPV_RENDERER_BASELINE_FOCUS')
local function test(name,fn)if focus and not name:find(focus,1,true)then return end;fn();passed=passed+1;print('PASS '..name)end
local function fixture(cap)
 local a,n,roots,rows=E.fixture(1,1,4);n.ready.componentRenderRefreshNoToggle=cap~=false;E.ready(a,n)
 local row=rows[1];local r=a.session.vision.meshes[row.mesh:GetAddress()]
 check(r and n.backend:status().assignedSlots==1,'positive ARM before first observer')
 return a,n,row,r
end
local function change(row,kind,name)
 local asset=E.A.V.f.object();asset.GetFullName=function()return name or'/Game/SK_clo_after_arm.SK_clo_after_arm'end
 if kind=='static'then row.mesh.GetSkinnedAsset=function()return nil end;row.mesh.StaticMesh=asset
 else row.mesh.GetSkinnedAsset=function()return asset end end
 return asset
end
local function wait(a,fn,cap)for i=1,cap or 90 do a.tick();if fn()then return i end end end
local function refresh(n,first)return E.actions(n,first).refresh end

test('positive asset change after ARM before first audit receives one safe dirty event',function()
 local a,n,row,r=fixture();local old=row.asset;check(old~=nil);change(row)
 local first=#n.events+1;local frame=wait(a,function()return refresh(n,first)==1 end,90)
 print('MODEL initialRendererTransition eventUpdate='..tostring(frame)..' refresh='..refresh(n,first))
 check(frame,'initial discovery asset cannot disappear into the first healthy baseline')
 E.advance(a,150);check(refresh(n,first)==1,'one event only, no periodic refresh flood')
 check(row.mesh.bRenderCustomDepth and n.backend:status().componentCleanupDebt==0)
 E.A.V.untouched(row)
end)
test('stable discovery asset is retained immediately and produces zero extra initial repaint',function()
 local a,n,row,r=fixture();check(r.nativeRendererIdentity and r.nativeRendererIdentity.object==row.asset)
 check(r.nativeRendererKind=='skinned','initial kind must accompany the exact asset snapshot')
 local first=#n.events+1;E.advance(a,930);local c=E.actions(n,first)
 check(c.refresh==0 and c.arm==0 and c.capture==0,'stable fields remain event driven')
 check(a.session.vision.nativeLocalHealthy>0)
end)
test('first positive renderer transition survives three local enqueue rejections',function()
 local a,n,row,r=fixture();local audit=n.backend.auditComponent;local denied=0
 n.backend.auditComponent=function(self,record,tier,distance,changed)
  if changed and denied<3 then denied=denied+1;return false,'phase pending'end
  return audit(self,record,tier,distance,changed)
 end
 change(row);local first=#n.events+1
 check(wait(a,function()return refresh(n,first)==1 end,120),'queue pressure cannot consume the initial positive event')
 check(denied==3);E.advance(a,90);check(refresh(n,first)==1)
end)
test('older native without no-toggle capability keeps ordinary guarded ARM',function()
 local a,n,row=fixture(false);change(row);local first=#n.events+1;E.advance(a,120);local c=E.actions(n,first)
 check(c.refresh==0 and c.arm>=1,'old DLL cannot receive an off-on refresh request')
 check(row.mesh.bRenderCustomDepth)
end)
test('renderer identity reuse with another FName remains an observed transition',function()
 local a,n,row=fixture();row.asset.fname='ReusedRendererNewIdentity';local first=#n.events+1
 check(wait(a,function()return refresh(n,first)==1 end,90),'saved initial FName is an identity value, not just an address')
 check(n.backend:status().componentCleanupDebt==0)
end)
test('first renderer kind transition is compared with discovery kind rather than silently adopted',function()
 local a,n,row=fixture();change(row,'static');local first=#n.events+1
 check(wait(a,function()return refresh(n,first)==1 end,90),'skinned-to-static transition must retain the initial baseline')
 check(a.session.vision.meshes[row.mesh:GetAddress()].nativeRendererKind=='static')
end)
test('an invalid replacement renderer cannot mint a positive refresh event',function()
 local a,n,row=fixture();local asset=change(row);asset.alive=false;local first=#n.events+1;E.advance(a,90)
 local c=E.actions(n,first);check(c.refresh==0 and c.arm==0,'physical renderer validation must precede the advisory identity comparison')
end)
test('owner transfer before first audit cannot become a dirty request on the old actor',function()
 local a,n,row=fixture();change(row);local foreign=E.A.V.f.object();row.mesh.GetOwner=function()return foreign end
 local first=#n.events+1;E.advance(a,90);local c=E.actions(n,first)
 check(c.refresh==0 and c.arm==0 and c.capture==0,'fresh owner closure precedes use of renderer hint')
end)
test('stale leaf before first audit cannot be queried or refreshed as a renderer transition',function()
 local a,n,row=fixture();change(row);row.mesh.alive=false;local first=#n.events+1;E.advance(a,90);local c=E.actions(n,first)
 check(c.refresh==0 and c.arm==0,'retired leaf identity grants no refresh authority')
end)
test('a later positive renderer event still works after the initial baseline was observed',function()
 local a,n,row=fixture();E.advance(a,90);change(row);local first=#n.events+1
 check(wait(a,function()return refresh(n,first)==1 end,90));E.advance(a,120);check(refresh(n,first)==1)
end)
test('mode cancellation discards a pending initial renderer event without ordinary work',function()
 local a,n,row=fixture();change(row);local first=#n.events+1;V.stop(a.session,'renderer event cancelled')
 E.advance(a,120);local c=E.actions(n,first);check(c.refresh==0 and c.arm==0 and c.capture==0)
end)
print('PASS all '..passed..' initial renderer baseline contracts; injected only')
