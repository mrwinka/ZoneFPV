-- PlayerController's projection can still use the previous camera cache in
-- our EngineTick pre-callback. Calibrate that native lens once, then project
-- all targets through the current CameraActor pose from the same frame.
local M={}
local function finite(v)return type(v)=='number' and v==v and math.abs(v)<math.huge end
local function read(o,k)local ok,v=pcall(function()return o[k]end);if ok then return v end end
local function invoke(o,k,...)
    return o[k](o,...)
end
local function call(o,k,...)
    local ok,v=pcall(invoke,o,k,...)
    if ok then return v end
end
local function valid(o)return o~=nil and call(o,'IsValid')==true end
local function identity(o)
    if not valid(o)then return end
    local address=call(o,'GetAddress')
    if finite(address) and address>0 and address%1==0 then return address end
end
local function point(v)
    local x,y,z=read(v,'X'),read(v,'Y'),read(v,'Z')
    if finite(x) and finite(y) and finite(z) and math.max(math.abs(x),math.abs(y),math.abs(z))<=1e12 then
        return {X=x,Y=y,Z=z}
    end
end
local function rotation(v)
    local p,y,r=read(v,'Pitch'),read(v,'Yaw'),read(v,'Roll')
    if finite(p) and finite(y) and finite(r)then return {Pitch=p%360,Yaw=y%360,Roll=r%360}end
end
local function lens(v)return finite(v) and v>1 and v<179 end
local function basis(r)
    local p,y,t=math.rad(r.Pitch),math.rad(r.Yaw),math.rad(r.Roll)
    local cp,sp,cy,sy,cr,sr=math.cos(p),math.sin(p),math.cos(y),math.sin(y),math.cos(t),math.sin(t)
    -- Unreal's X-forward, Y-right, Z-up basis; positive pitch looks up and
    -- positive roll turns the right axis down. No Euler singularity branch.
    return {X=cp*cy,Y=cp*sy,Z=sp},
        {X=sr*sp*cy-cr*sy,Y=sr*sp*sy+cr*cy,Z=-sr*cp},
        {X=-(cr*sp*cy+sr*sy),Y=sr*cy-cr*sp*sy,Z=cr*cp}
end
local function unchangedPoint(a,b)
    return a and b and math.abs(a.X-b.X)<=1e-6 and math.abs(a.Y-b.Y)<=1e-6 and math.abs(a.Z-b.Z)<=1e-6
end
local function unchangedRotation(a,b)
    if not a or not b then return false end
    for _,k in ipairs({'Pitch','Yaw','Roll'})do if math.abs((a[k]-b[k]+180)%360-180)>1e-6 then return false end end
    return true
end
local function snapshot(s,ownerOnly)
    local pc,camera=read(s,'pc'),read(s,'camera')
    local pcID,cameraID=identity(pc),identity(camera)
    if not pcID or not cameraID then return nil,'camera_objects_unavailable' end
    if identity(call(pc,'GetViewTarget'))~=cameraID then return nil,'view_target_not_camera' end
    local manager,component=read(pc,'PlayerCameraManager'),read(camera,'CameraComponent')
    local managerID,componentID=identity(manager),identity(component)
    if not managerID or not componentID then return nil,'camera_components_unavailable' end
    local cachedPosition=not ownerOnly and point(call(manager,'GetCameraLocation'))
    local cachedRotation=not ownerOnly and rotation(call(manager,'GetCameraRotation'))
    local position=not ownerOnly and point(call(camera,'K2_GetActorLocation'))
    local orientation=not ownerOnly and rotation(call(camera,'K2_GetActorRotation'))
    local cachedFOV,currentFOV=call(manager,'GetFOVAngle'),read(component,'FieldOfView')
    if not ownerOnly and(not cachedPosition or not cachedRotation or not position or not orientation)then return nil,'camera_pose_unavailable' end
    if not lens(cachedFOV) or not lens(currentFOV) then return nil,'camera_lens_unavailable' end
    -- The cache's lens must match the current mount. Do not display a stale
    -- lens during FOV changes or force a second CameraManager update.
    if math.abs(cachedFOV-currentFOV)>.001 then return nil,'camera_lens_pending' end
    return {pcID=pcID,cameraID=cameraID,managerID=managerID,componentID=componentID,
        cachedPosition=cachedPosition,cachedRotation=cachedRotation,
        position=position,orientation=orientation,cachedFOV=cachedFOV,currentFOV=currentFOV}
end
local function unchanged(a,b)
    return b and a.pcID==b.pcID and a.cameraID==b.cameraID and a.managerID==b.managerID and a.componentID==b.componentID
        and unchangedPoint(a.cachedPosition,b.cachedPosition) and unchangedPoint(a.position,b.position)
        and unchangedRotation(a.cachedRotation,b.cachedRotation) and unchangedRotation(a.orientation,b.orientation)
        and math.abs(a.cachedFOV-b.cachedFOV)<=1e-6 and math.abs(a.currentFOV-b.currentFOV)<=1e-6
end
local function projector(state,lens)
    local forward,right,up=basis(state.orientation)
    local position=state.position
    return function(world)
        local p=point(world)
        if not p then return end
        local x,y,z=p.X-position.X,p.Y-position.Y,p.Z-position.Z
        local depth=x*forward.X+y*forward.Y+z*forward.Z
        if not finite(depth) or depth<=1 then return end
        local h=(x*right.X+y*right.Y+z*right.Z)/depth
        local v=(x*up.X+y*up.Y+z*up.Z)/depth
        local sx,sy=lens.x+lens.rx*h+lens.ux*v,lens.y+lens.ry*h+lens.uy*v
        if finite(sx) and finite(sy)then return sx,sy,depth end
    end
end
local function calibrate(s,nativeProject,state)
    local forward,right,up=basis(state.cachedRotation)
    local function probe(depth,horizontal,vertical)
        local p=state.cachedPosition
        local world={X=p.X+forward.X*depth+right.X*horizontal+up.X*vertical,
            Y=p.Y+forward.Y*depth+right.Y*horizontal+up.Y*vertical,
            Z=p.Z+forward.Z*depth+right.Z*horizontal+up.Z*vertical}
        local ok,x,y=pcall(nativeProject,world)
        if ok and finite(x) and finite(y) then return x,y end
    end
    local distance=1000 -- Centimetres; these samples query projection, not visibility/occlusion.
    local x0,y0=probe(distance,0,0)
    local xr,yr=probe(distance,distance,0)
    local xu,yu=probe(distance,0,distance)
    if not x0 or not xr or not xu then return nil,'native_calibration_failed' end
    local rx,ry,ux,uy=xr-x0,yr-y0,xu-x0,yu-y0
    local determinant=rx*uy-ux*ry
    if not finite(determinant) or math.abs(determinant)<1e-8 or math.max(math.abs(rx),math.abs(ry),math.abs(ux),math.abs(uy))>1000
        or math.abs(x0)>2 or math.abs(y0)>2 then return nil,'native_calibration_degenerate' end
    -- Validate perspective at independent depths and both screen axes. This
    -- fails closed for orthographic, inconsistent or nonlinear projections.
    for _,v in ipairs({{2,.35,.2},{.5,-.1,.3}})do
        local x,y=probe(distance*v[1],distance*v[2],distance*v[3])
        if not x then return nil,'native_calibration_failed' end
        local h,z=v[2]/v[1],v[3]/v[1]
        if math.abs(x-(x0+rx*h+ux*z))>1e-5 or math.abs(y-(y0+ry*h+uy*z))>1e-5 then
            return nil,'native_calibration_inconsistent'
        end
    end
    local after=snapshot(s)
    if not unchanged(state,after)then return nil,'camera_changed_during_calibration' end
    return {x=x0,y=y0,rx=rx,ry=ry,ux=ux,uy=uy}
end
function M.new(s,nativeProject)
    if type(nativeProject)~='function'then return nil,'native_projection_unavailable' end
    local state,reason=snapshot(s)
    if not state then return nil,reason end
    local lens; lens,reason=calibrate(s,nativeProject,state)
    if not lens then return nil,reason end
    return projector(state,lens)
end
local function key(s,state,width,height)
    local component=read(read(s,'camera'),'CameraComponent')
    local world=read(s,'world')
    local worldID=world and identity(world)
    if world and not worldID then return end
    local function scalar(name)
        local v=read(component,name)
        if type(v)=='boolean'or finite(v)then return v end
    end
    return {session=s,pc=state.pcID,camera=state.cameraID,manager=state.managerID,component=state.componentID,
        world=worldID,width=width,height=height,fov=state.currentFOV,
        aspect=scalar('AspectRatio'),constrain=scalar('bConstrainAspectRatio'),
        mode=scalar('ProjectionMode'),ortho=scalar('OrthoWidth')}
end
local function sameKey(a,b)
    if not a or not b then return false end
    for _,name in ipairs({'session','pc','camera','manager','component','world','width','height','fov','aspect','constrain','mode','ortho'})do
        if a[name]~=b[name]then return false end
    end
    return true
end
-- Only the dimensionless lens is reusable. Camera/PCM poses and the view
-- owner are read again for every camera frame; no projected rectangle or
-- target geometry crosses this cache. Periodic calibration also catches
-- projection changes that are not reflected by the public lens fields.
function M.cached(s,nativeProject,cache,now,width,height,current)
    if type(cache)~='table'or not finite(now)or not finite(width)or not finite(height)then return nil,'camera_cache_unavailable' end
    if current and not current()then cache.lens=nil;return nil,'camera_owner_retired' end
    local state,reason=snapshot(s)
    if not state then cache.lens=nil;return nil,reason end
    local stamp=key(s,state,width,height)
    if not stamp then cache.lens=nil;return nil,'camera_world_unavailable' end
    if current and not current()then cache.lens=nil;return nil,'camera_owner_retired' end
    local lens=cache.lens
    if not lens or not sameKey(cache.key,stamp)or not finite(cache.at)or now<cache.at or now>=cache.at+.25 then
        lens,reason=calibrate(s,nativeProject,state)
        if not lens or current and not current()then cache.lens=nil;return nil,reason or'camera_owner_retired' end
        cache.key,cache.lens,cache.at=stamp,lens,now
    end
    local function owned()
        local latest=snapshot(s,true)
        return latest~=nil and sameKey(stamp,key(s,latest,width,height))and(not current or current())
    end
    return projector(state,lens),nil,owned
end
return M
