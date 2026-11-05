local M={}
local transparent={R=0,G=0,B=0,A=0}
local representations={false,true}
local function finite(v) return type(v)=='number' and v==v and math.abs(v)<math.huge end
local function point(p)return p and finite(p.X)and finite(p.Y)and finite(p.Z)end
-- This proof belongs to one synchronous flight.advance call. Dynamic actors
-- must be queried again on the next game callback; never retain clear space
-- across callbacks, or cache/replay a hit after gameplay reacts to it.
function M.beginFrame(session,steps)
    session.traceClearanceFrame=nil
    if not finite(steps)or steps<2 then return end
    session.traceClearanceFrame={steps=math.min(200,math.floor(steps)),first=true}
end
local function samePoint(a,b)
    return a and b and a.X==b.X and a.Y==b.Y and a.Z==b.Z
end
local function distance2(p,a,b)
    local dx,dy,dz=b.X-a.X,b.Y-a.Y,b.Z-a.Z
    local length2=dx*dx+dy*dy+dz*dz
    local t=length2>0 and math.max(0,math.min(1,((p.X-a.X)*dx+(p.Y-a.Y)*dy+(p.Z-a.Z)*dz)/length2))or 0
    local x,y,z=p.X-a.X-t*dx,p.Y-a.Y-t*dy,p.Z-a.Z-t*dz
    return x*x+y*y+z*z
end
local function proofMatches(proof,system,session,ignore,radius)
    if proof.system~=system or proof.world~=session.world or proof.pc~=session.pc or proof.pawn~=session.pawn or proof.camera~=session.camera
        or proof.profile~=session.traceProfile or proof.ignore~=ignore or proof.radius~=radius or #ignore~=#proof.objects then return false end
    for i=1,#proof.objects do if ignore[i]~=proof.objects[i]then return false end end
    return true
end
function M.isPenetrating(hit)
    if not hit.bStartPenetrating then return false end
    -- UE4SS's out-struct BoolProperty conversion can read the whole packed byte,
    -- aliasing bBlockingHit into bStartPenetrating. A positive sweep Time with
    -- no depenetration depth is an ordinary impact; keep Time=0 overlaps intact.
    if finite(hit.Time)and hit.Time>0 and hit.Time<=1
        and finite(hit.PenetrationDepth)and hit.PenetrationDepth<=0 then return false end
    return true
end
-- Pure conversion of an existing sweep result; this performs no native query.
-- Hit.Location is the sphere centre, whereas ImpactPoint is the surface point.
-- Some UE4SS result wrappers omit ImpactPoint: use the conservative sphere
-- surface then, and reject unrelated/default (0,0,0) points outside the envelope.
-- surfacePoint identifies a native sweep plane. The assembly response chooses
-- finite frame support levers; point alone remains an explicit rigid contact.
function M.contact(hit,center,normal,radius)
    local r=finite(radius)and radius>0 and radius or .12
    local n=normal or{x=0,y=0,z=1}
    local length=math.sqrt(n.x*n.x+n.y*n.y+n.z*n.z)
    if length<1e-8 then n={x=0,y=0,z=1};length=1 end
    local fallback={x=center.x-n.x/length*r,y=center.y-n.y/length*r,z=center.z-n.z/length*r}
    local ok,impact=pcall(function()return hit and hit.ImpactPoint end)
    if ok and impact then
        local read,p=pcall(function()
            if point(impact)then return{x=impact.X/100,y=impact.Y/100,z=impact.Z/100}end
        end)
        if read and p then
            local dx,dy,dz=p.x-center.x,p.y-center.y,p.z-center.z
            if dx*dx+dy*dy+dz*dz<=(2*r+.05)^2 then return{point=p,surfacePoint=p,radius=r,fromImpactPoint=true}end
        end
    end
    return{point=fallback,surfacePoint=fallback,radius=r,fromImpactPoint=false}
end
local function fraction(hit,startPos,endPos)
    if M.isPenetrating(hit)then return 0 end
    if finite(hit.Time) then return math.max(0,math.min(1,hit.Time)) end
    local dx,dy,dz=endPos.X-startPos.X,endPos.Y-startPos.Y,endPos.Z-startPos.Z
    local length2=dx*dx+dy*dy+dz*dz
    if length2==0 then return 0 end
    local p=hit.Location
    return math.max(0,math.min(1,((p.X-startPos.X)*dx+(p.Y-startPos.Y)*dy+(p.Z-startPos.Z)*dz)/length2))
end
local function consider(best,bestTime,yes,hit,startPos,endPos)
    if not yes then return best,bestTime end
    local time=fraction(hit,startPos,endPos)
    if time<bestTime or (time==bestTime and M.isPenetrating(hit)and not(best and M.isPenetrating(best)))then
        return hit,time
    end
    return best,bestTime
end
-- UE4SS keeps registry references to reflected out tables. Reuse only their
-- empty holders, never a collision result or clearance from a previous query.
-- Each nearest-hit set needs four distinct slots until its winner is copied.
local function outHolder(holders,slot)
    local hit=holders[slot]
    if not hit then hit={};holders[slot]=hit end
    for key in next,hit do rawset(hit,key,nil)end
    return hit
end
-- Teleports still populate the reflected sweep result. The binding retains the
-- supplied table, so keep just one empty holder per nested call across flights.
local teleportOutputs,teleportDepth={},0
local function teleport(actor,position,out)
    return actor:K2_SetActorLocation(position,false,out,true)
end
function M.teleport(actor,position)
    teleportDepth=teleportDepth+1
    local out=outHolder(teleportOutputs,teleportDepth)
    local ok,moved=pcall(teleport,actor,position,out)
    for key in next,out do rawset(out,key,nil)end
    teleportDepth=teleportDepth-1
    if not ok then error(moved,0)end
    return moved
end
local function copyHit(hit)
    local result={}
    for key,value in next,hit do result[key]=value end
    return result
end
local function withHolders(session,kind,query,...)
    local pools=session.traceOutHolders
    if not pools then pools={};session.traceOutHolders=pools end
    local pool=pools[kind]
    if not pool then pool={};pools[kind]=pool end
    -- Reentrant binding callbacks cannot overwrite an outer query's winner.
    -- Only the ordinary four-slot lane is retained by the session.
    local acquired=not pool.busy
    local holders=acquired and pool or {}
    if acquired then pool.busy=true end
    local ok,yes,hit=pcall(query,holders,...)
    if acquired then pool.busy=false end
    if not ok then error(yes,0)end
    return yes,hit
end
local function sphereSweep(holders,system,session,startPos,endPos,radius,ignore)
    local best,bestTime=nil,math.huge
    -- Always compare hits, even if an earlier query hit something: a complex-only
    -- wall can be nearer than a simple collider behind it. Sweep the full segment
    -- with the drone radius, not rays or endpoint overlaps (high-speed tunnelling).
    -- Each query set is bounded to four sweeps, with no actor scans, synchronous
    -- streaming or extra callbacks. At most one additional enlarged set is
    -- attempted per frame; a failed proof keeps every exact movement sweep.
    local slot=0
    for _,complex in ipairs(representations) do
        slot=slot+1;local hit=outHolder(holders,slot)
        best,bestTime=consider(best,bestTime,system:SphereTraceSingle(session.pawn,startPos,endPos,radius,
            0,complex,ignore,0,hit,true,transparent,transparent,0),hit,startPos,endPos)
        if session.traceProfile then
            slot=slot+1;hit=outHolder(holders,slot)
            best,bestTime=consider(best,bestTime,system:SphereTraceSingleByProfile(session.pawn,startPos,endPos,radius,
                session.traceProfile,complex,ignore,0,hit,true,transparent,transparent,0),hit,startPos,endPos)
        end
    end
    return best~=nil,best and copyHit(best)or {}
end
local function sweep(system,session,startPos,endPos,radius,ignore)
    return withHolders(session,'sphere',sphereSweep,system,session,startPos,endPos,radius,ignore)
end
-- LOS has a separate self policy. Query the entire segment without consuming
-- or changing a flight movement clearance proof or its physical ignore list.
function M.traceRadio(system,session,startPos,endPos,radius,ignore)
    if session.traceProfile==nil then
        local capsule=session.pawn.CapsuleComponent
        session.traceProfile=capsule and capsule:IsValid() and capsule:GetCollisionProfileName() or false
    end
    return sweep(system,session,startPos,endPos,radius,ignore)
end
function M.trace(system,session,startPos,endPos,radius,proofOnly)
    session.traceIgnore=session.traceIgnore or {session.pawn,session.camera}
    local ignore=session.traceIgnore
    -- Resolve once per flight, before the optional pawn anchor moves. The profile
    -- includes the game's custom responses; do not guess custom channel numbers.
    if session.traceProfile==nil then
        local capsule=session.pawn.CapsuleComponent
        session.traceProfile=capsule and capsule:IsValid() and capsule:GetCollisionProfileName() or false
    end
    local frame=session.traceClearanceFrame
    if frame then
        local proof=frame.proof
        if frame.lastEnd and not samePoint(frame.lastEnd,startPos)then
            -- Teleports/discontinuous movement retire all same-frame evidence.
            frame.proof=nil;frame.first=false;proof=nil
        end
        frame.lastEnd={X=endPos.X,Y=endPos.Y,Z=endPos.Z}
        if proof then
            if not proofMatches(proof,system,session,ignore,radius)then frame.proof=nil;frame.first=false
            elseif point(startPos)and point(endPos)
                and distance2(startPos,proof.startPos,proof.endPos)<proof.margin2
                and distance2(endPos,proof.startPos,proof.endPos)<proof.margin2 then
                -- Capsules are convex. If both centres lie inside the proved
                -- capsule shrunk by the drone radius, the entire new sphere
                -- sweep is inside empty space, including curves/reversals.
                return false,{}
            end
        end
        if frame.first then
            frame.first=false
            if point(startPos)and point(endPos)and finite(radius)and radius>0 and #ignore<=32 then
                local dx,dy,dz=endPos.X-startPos.X,endPos.Y-startPos.Y,endPos.Z-startPos.Z
                local margin=math.max(25,math.min(300,math.sqrt(dx*dx+dy*dy+dz*dz)*math.min(12,frame.steps-1)))
                local blocked=sweep(system,session,startPos,endPos,radius+margin,ignore)
                if not blocked then
                    local objects={};for i=1,#ignore do objects[i]=ignore[i]end
                    frame.proof={system=system,world=session.world,pc=session.pc,pawn=session.pawn,camera=session.camera,
                        profile=session.traceProfile,ignore=ignore,objects=objects,radius=radius,margin2=margin*margin,
                        startPos={X=startPos.X,Y=startPos.Y,Z=startPos.Z},endPos={X=endPos.X,Y=endPos.Y,Z=endPos.Z}}
                    return false,{}
                end
                -- An enlarged hit is only a failed empty-space proof. Query the
                -- original radius and retain the exact nearest impact/normal.
            end
        end
    end
    -- An assembly can reuse a proved empty enclosing sphere, but an enclosing
    -- sphere hit is not an assembly hit. Its exact query below remains an OBB.
    if proofOnly then return nil end
    local yes,hit=sweep(system,session,startPos,endPos,radius,ignore)
    if yes and frame then frame.proof=nil;frame.first=false end
    return yes,hit
end
local function rotate(q,v)
    local w,x,y,z=q.w,q.x,q.y,q.z
    return{x=(w*w+x*x-y*y-z*z)*v.x+2*(x*y-w*z)*v.y+2*(x*z+w*y)*v.z,
        y=2*(x*y+w*z)*v.x+(w*w-x*x+y*y-z*z)*v.y+2*(y*z-w*x)*v.z,
        z=2*(x*z-w*y)*v.x+2*(y*z+w*x)*v.y+(w*w-x*x-y*y+z*z)*v.z}
end
local function inverse(q,v)return rotate({w=q.w,x=-q.x,y=-q.y,z=-q.z},v)end
local function dotq(a,b)return a.w*b.w+a.x*b.x+a.y*b.y+a.z*b.z end
local function interpolate(a,b,t)
    local dot=dotq(a,b);local sign=dot<0 and -1 or 1;dot=math.abs(dot)
    local x,y=1-t,t
    if dot<.999999 then local angle=math.acos(math.min(1,dot));local sine=math.sin(angle);x=math.sin((1-t)*angle)/sine;y=math.sin(t*angle)/sine end
    y=y*sign
    local q={w=a.w*x+b.w*y,x=a.x*x+b.x*y,y=a.y*x+b.y*y,z=a.z*x+b.z*y}
    local n=math.sqrt(dotq(q,q));for _,key in ipairs({'w','x','y','z'})do q[key]=q[key]/n end
    return q
end
local function rotator(q)
    local fx,fy,fz=1-2*(q.y*q.y+q.z*q.z),2*(q.x*q.y+q.w*q.z),2*(q.x*q.z-q.w*q.y)
    local h=math.sqrt(fx*fx+fy*fy)
    if h<1e-8 then return{Pitch=math.deg(math.atan(fz,h)),Yaw=math.deg(math.atan(2*(q.w*q.z-q.x*q.y),1-2*(q.x*q.x+q.z*q.z))),Roll=0}end
    return{Pitch=math.deg(math.atan(fz,h)),Yaw=math.deg(math.atan(fy,fx)),Roll=-math.deg(math.atan(2*(q.w*q.x+q.y*q.z),1-2*(q.x*q.x+q.y*q.y)))}
end
local boxParameters={{'WorldContextObject','ObjectProperty'},{'Start','StructProperty','Vector'},
    {'End','StructProperty','Vector'},{'HalfSize','StructProperty','Vector'},{'Orientation','StructProperty','Rotator'},
    {'TraceChannel','ByteProperty'},{'bTraceComplex','BoolProperty'},{'ActorsToIgnore','ArrayProperty'},
    {'DrawDebugType','ByteProperty'},{'OutHit','StructProperty','HitResult'},{'bIgnoreSelf','BoolProperty'},
    {'TraceColor','StructProperty','LinearColor'},{'TraceHitColor','StructProperty','LinearColor'},{'DrawTime','FloatProperty'}}
function M.qualifyAssembly(system)
    -- Inspect the current public wrapper before any native box call. The out
    -- HitResult remains the usual Lua holder; UE4SS dispatches its reflected
    -- OutParm/ReferenceParm flags. No guessed private layout or overload retry.
    local ok,why=pcall(function()
        for _,name in ipairs({'BoxTraceSingle','BoxTraceSingleByProfile'})do
            local count,returned=0,false
            system[name]:ForEachProperty(function(property)
                local key=property:GetFName():ToString()
                local kind=property:GetClass():GetFName():ToString()
                if key=='ReturnValue'then assert(not returned and kind=='BoolProperty','box return type');returned=true;return end
                count=count+1;local expected=boxParameters[count]
                local expectedName=count==6 and name=='BoxTraceSingleByProfile'and'ProfileName'or(expected and expected[1])
                local expectedKind=count==6 and name=='BoxTraceSingleByProfile'and'NameProperty'or(expected and expected[2])
                assert(expected and key==expectedName and kind==expectedKind,'unsupported '..name..' argument '..tostring(key))
                if expected[3]then assert(property:GetStruct():GetFName():ToString()==expected[3],'unsupported box struct '..key)end
                if key=='ActorsToIgnore'then assert(property:GetInner():GetClass():GetFName():ToString()=='ObjectProperty','unsupported box ignore array')end
            end)
            assert(count==#boxParameters and returned,'box trace signature unavailable')
        end
    end)
    return ok,ok and nil or tostring(why)
end
-- Native box sweeps keep orientation fixed. Enclose every old/new/intermediate
-- body orientation about its COM in the midpoint frame, expanding by the arc's
-- sagitta. This deliberately COM-centred hull also contains the final attitude
-- at an earlier translation TOI: collision can stop movement without locking
-- all ground rotation at a native zero-Time contact.
-- Translation remains a continuous native sweep, including long fast segments.
function M.assemblySweep(startPos,endPos,oldQ,newQ,shape)
    oldQ=oldQ or newQ;local mid=interpolate(oldQ,newQ,.5)
    local start={X=startPos.X,Y=startPos.Y,Z=startPos.Z}
    local finish={X=endPos.X,Y=endPos.Y,Z=endPos.Z}
    local half={x=0,y=0,z=0}
    for _,q in ipairs({oldQ,newQ})do
        local hx,hy,hz=0,0,0
        for _,v in ipairs({{x=shape.half.x,y=0,z=0},{x=0,y=shape.half.y,z=0},{x=0,y=0,z=shape.half.z}})do
            local r=inverse(mid,rotate(q,v));hx=hx+math.abs(r.x);hy=hy+math.abs(r.y);hz=hz+math.abs(r.z)
        end
        local center=inverse(mid,rotate(q,shape.center))
        half.x=math.max(half.x,math.abs(center.x)+hx);half.y=math.max(half.y,math.abs(center.y)+hy);half.z=math.max(half.z,math.abs(center.z)+hz)
    end
    local angle=2*math.acos(math.min(1,math.abs(dotq(oldQ,newQ))))
    local r=math.sqrt(shape.half.x^2+shape.half.y^2+shape.half.z^2)+math.sqrt(shape.center.x^2+shape.center.y^2+shape.center.z^2)
    local margin=r*(1-math.cos(angle/2))
    return start,finish,{X=(half.x+margin)*100,Y=(half.y+margin)*100,Z=(half.z+margin)*100},rotator(mid)
end
local function boxSweep(holders,system,session,a,b,half,orientation,ignore)
    local best,bestTime=nil,math.huge;local slot=0
    for _,complex in ipairs(representations)do
        slot=slot+1;local hit=outHolder(holders,slot)
        best,bestTime=consider(best,bestTime,system:BoxTraceSingle(session.pawn,a,b,half,orientation,
            0,complex,ignore,0,hit,true,transparent,transparent,0),hit,a,b)
        if session.traceProfile then
            slot=slot+1;hit=outHolder(holders,slot)
            best,bestTime=consider(best,bestTime,system:BoxTraceSingleByProfile(session.pawn,a,b,half,orientation,
                session.traceProfile,complex,ignore,0,hit,true,transparent,transparent,0),hit,a,b)
        end
    end
    if not best then return false,{}end
    return true,copyHit(best)
end
function M.traceAssembly(system,session,startPos,endPos,oldQ,newQ,shape)
    assert(shape and shape.radius>0,'Assembly collision envelope required')
    if session.assemblyQualifiedSystem~=system then
        local ok,why=M.qualifyAssembly(system);assert(ok,why)
        session.assemblyQualifiedSystem=system
    end
    if M.trace(system,session,startPos,endPos,shape.radius*100,true)==false then return false,{}end
    local a,b,half,orientation=M.assemblySweep(startPos,endPos,oldQ,newQ,shape)
    local yes,best=withHolders(session,'box',boxSweep,system,session,a,b,half,orientation,session.traceIgnore)
    if not yes then return false,best end
    if session.traceClearanceFrame then session.traceClearanceFrame.proof=nil;session.traceClearanceFrame.first=false end
    -- Location is already the COM. The queried box contains the entire angular
    -- path at every centre, so the final attitude is safe at the returned TOI.
    -- Prescribing oldQ at Time=0 would prevent deliberate floor rocking.
    best.AssemblyQ=newQ;best.AssemblyRadius=shape.radius
    return true,best
end
function M.rotationClear(system,session,position,shape)
    session.traceIgnore=session.traceIgnore or{session.pawn,session.camera}
    if session.traceProfile==nil then
        local capsule=session.pawn.CapsuleComponent
        session.traceProfile=capsule and capsule:IsValid()and capsule:GetCollisionProfileName()or false
    end
    -- Covers every orientation, including complete turns during a long frame.
    -- A positive hit is only a failed empty-space proof, never a contact impulse.
    return not sweep(system,session,position,position,shape.radius*100,session.traceIgnore)
end
return M
