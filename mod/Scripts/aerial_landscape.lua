local M={}
local START_HEIGHT,STOP_HEIGHT=220,150
local TILE_TOLERANCE=100
-- Bound work per tick, never the number of already resident cells. At 10x
-- the CNPP start alone has 54 L0 cells, including centers beyond 2 km.
local GROUPS_PER_TICK=12
local detailedClass,proxyClass='LandscapeComponent','LandscapeMeshProxyComponent'
local generated='/WorldMap_WP/_Generated_/'
local stockMaterial='/mi_landscape_v8_hlod.mi_landscape_v8_hlod'
local center,extent,sphereRadius={},{},{}
local retired
local discoveryVersion,observing=0,nil

local function finite(n)return type(n)=='number'and n==n and math.abs(n)<math.huge end
local function valid(object)return object and object:IsValid()and not object:HasAnyFlags(0x18030)end
local function descriptor(component,world,kind)
    if not valid(component)then return end
    local name=component:GetFullName()
    if type(name)~='string'or not name:find(generated..kind,1,true)then return end
    local componentWorld=component:GetWorld()
    if not valid(componentWorld)or componentWorld:GetAddress()~=world then return end
    local id=component:GetAddress()
    if not finite(id)or id<=0 then return end
    return {id=id,name=name,component=component}
end
local function bounds(row,system)
    center.X,center.Y,center.Z,extent.X,extent.Y,extent.Z=nil,nil,nil,nil,nil,nil
    system:GetComponentBounds(row.component,center,extent,sphereRadius)
    if finite(center.X)and finite(center.Y)and finite(center.Z)and finite(extent.X)and finite(extent.Y)and finite(extent.Z)
        and extent.X>0 and extent.Y>0 and extent.Z>=0 then
        row.x,row.y,row.top=center.X,center.Y,center.Z+extent.Z
        row.halfX,row.halfY=extent.X,extent.Y
        return true
    end
end
local function same(a,b)return a and b and a.id==b.id and a.name==b.name end
local function identity(row)return {id=row.id,name=row.name}end
local function snapshot(world,live)
    local detail,proxies={},{}
    local function collect(kind,path,out)
        if not live()then return false end
        local components=FindAllOf(kind)or{}
        if type(components)~='table'or #components>2048 then return false end
        for _,component in ipairs(components)do
            if not live()then return false end
            local row=descriptor(component,world,path)
            if row then
                if kind==proxyClass then
                    row.l1=row.name:find(generated..'HLOD_Terrain_L1_',1,true)~=nil
                    if not row.l1 and not row.name:find(generated..'HLOD_Terrain_L0_',1,true)then row=nil end
                end
                if row then out[row.id]=row end
            end
        end
        return true
    end
    if collect(detailedClass,'Terrain_',detail)and collect(proxyClass,'HLOD_Terrain_',proxies)then return detail,proxies end
end
local function setVisible(row,value,live)
    if not live()or not valid(row.component)then return false end
    if row.component:GetAddress()~=row.id or row.component:GetFullName()~=row.name then return false end
    if row.component:IsVisible()~=value then row.component:SetVisibility(value,false)end
    return live()and valid(row.component)and row.component:IsVisible()==value
end
local function restoreGroup(group,detail,proxies,live)
    -- Restore the detailed terrain first so there is always a rendered surface.
    local remaining,allPresent=0,true
    for _,old in ipairs(group.detail)do
        local row=detail[old.id]
        if not same(row,old)or not valid(row.component)then allPresent=false
        elseif not setVisible(row,true,live)then remaining=remaining+1 end
    end
    if remaining>0 or not live()then return false end
    local proxy=proxies[group.proxy.id]
    -- When any detailed tile streamed out, the native HLOD may now be the
    -- only renderer for its cell. Leave its visibility to World Partition.
    return not group.proxyOwned or not allPresent or not same(proxy,group.proxy)
        or not valid(proxy.component)or setVisible(proxy,false,live)
end
local function restoreAll(state,live)
    local detail,proxies=snapshot(state.world,live)
    if not detail then return end
    for id,group in pairs(state.groups)do
        if restoreGroup(group,detail,proxies,live)then state.groups[id]=nil end
    end
    return next(state.groups)==nil
end
-- Tiny baked openings (e.g. unloaded building interiors) expose the sky
-- even with all 256 proxies drawn. Use the map's own landscape material
-- below its minimum elevation (-59.51 m). Manual attachment keeps the
-- surface fixed in world space while the FPV camera owns its lifetime.
local function addBacking(state,camera,material,live)
    if not valid(camera)or not live()or not valid(material)then return end
    local path='/Engine/BasicShapes/Plane.Plane'
    local mesh=StaticFindObject(path)
    if not valid(mesh)then mesh=LoadAsset(path)end
    local class=StaticFindObject('/Script/Engine.StaticMeshComponent')
    if not live()or not valid(mesh)or not valid(class)or not valid(camera)then return end
    local t={Translation={X=406400,Y=406400,Z=-7000},Rotation={X=0,Y=0,Z=0,W=1},
        Scale3D={X=8128,Y=8128,Z=1}}
    local c=camera:AddComponentByClass(class,true,t,true)
    if not valid(c)then return end
    state.backing=c
    c:SetMobility(2)
    c:SetCollisionEnabled(0)
    c:SetGenerateOverlapEvents(false)
    c:SetCastShadow(false)
    assert(c:SetStaticMesh(mesh),'missing stock plane')
    c:SetMaterial(0,material)
    camera:FinishAddComponent(c,true,t)
    c:K2_SetWorldTransform(t,false,{},true)
    return true
end
local function removeBacking(state,camera)
    local c=state.backing
    if valid(c)and valid(camera)and c:GetOwner():GetAddress()==camera:GetAddress()then
        c:SetVisibility(false,false)
        c:K2_DestroyComponent(camera)
    end
    state.backing=nil
end
function M.retire(s)
    local state=s.aerialLandscape
    if state then
        state.scan=nil
        state.backing=nil -- on owner loss the camera itself releases its component
        if next(state.groups)then retired=state end
    end
    s.aerialLandscape=nil
end
function M.recover(world,now,live,log)
    local state=retired
    if not state or not live()then return end
    if type(world)~='number'then world=world:GetAddress()end
    if state.world~=world then retired=nil;return end
    if state.retryAt and now<state.retryAt then return end
    state.retryAt=now+.25
    local ok,restored=pcall(restoreAll,state,live)
    if ok and restored then retired=nil;log('Aerial landscape visibility restored')end
end
function M.restore(s,world,now,live,log)
    if s.aerialLandscape then
        if live()then pcall(removeBacking,s.aerialLandscape,s.camera)end
        M.retire(s)
        M.recover(world,now,live,log)
    end
end
local function stockProxy(row)
    local material=row.component:GetMaterial(0)
    if not valid(material)then return false end
    local name=material:GetFullName():lower():gsub(':','.')
    return name:sub(-#stockMaterial)==stockMaterial
end
local function candidate(proxy,detail)
    local quadrants,occupied={},false
    local first,last=1,#detail+1
    local left=proxy.x-proxy.halfX*2-TILE_TOLERANCE
    while first<last do
        local mid=(first+last)//2
        if detail[mid].x<left then first=mid+1 else last=mid end
    end
    for i=first,#detail do
        local row=detail[i]
        local dx,dy=row.x-proxy.x,row.y-proxy.y
        if dx>proxy.halfX*2+TILE_TOLERANCE then break end
        if math.abs(dx)<proxy.halfX+row.halfX-TILE_TOLERANCE and math.abs(dy)<proxy.halfY+row.halfY-TILE_TOLERANCE then occupied=true end
        if math.abs(math.abs(dx)-proxy.halfX*.5)<=TILE_TOLERANCE and math.abs(math.abs(dy)-proxy.halfY*.5)<=TILE_TOLERANCE
            and math.abs(row.halfX-proxy.halfX*.5)<=TILE_TOLERANCE and math.abs(row.halfY-proxy.halfY*.5)<=TILE_TOLERANCE then
            local quadrant=(dx<0 and 1 or 2)+(dy<0 and 0 or 2)
            if quadrants[quadrant]then return end
            quadrants[quadrant]=row
        end
    end
    -- Some stock L1 cells are hidden even outside the detailed radius.
    -- They have the same footprint as L0 but no local detail to replace.
    if proxy.l1 and not occupied then return {} end
    if quadrants[1]and quadrants[2]and quadrants[3]and quadrants[4]then return quadrants end
end
local function scanTerrain(state,system,position,now,selection,live)
    if observing==nil then
        local function nextVersion()discoveryVersion=discoveryVersion+1 end
        observing=false
        if type(NotifyOnNewObject)=='function'then
            local nearby=pcall(NotifyOnNewObject,'/Script/Landscape.'..detailedClass,nextVersion)
            local distant=pcall(NotifyOnNewObject,'/Script/Landscape.'..proxyClass,nextVersion)
            observing=nearby and distant
        end
    end
    local old=state.scan
    if old then
        local dx,dy=position.x-old.x,position.y-old.y
        local changed=old.incomplete or old.version~=discoveryVersion or old.selection~=selection or dx*dx+dy*dy>=100^2
        if now<old.at+.5 or not changed and (observing or now<old.at+4)then return old end
    end
    local detail,proxies=snapshot(state.world,live)
    if not detail then return end
    -- Streaming can announce components before their bounds are registered.
    -- Keep identities for restoration and retry these bounds even at hover.
    local scan={detail=detail,proxies=proxies,x=position.x,y=position.y,at=now,selection=selection,
        version=discoveryVersion,plans={}}
    local ordered={}
    for _,row in pairs(detail)do
        if not live()then return end
        if bounds(row,system)then ordered[#ordered+1]=row else scan.incomplete=true end
    end
    table.sort(ordered,function(a,b)return a.x<b.x end)
    for _,proxy in pairs(proxies)do
        if not live()then return end
        if not bounds(proxy,system)then scan.incomplete=true end
    end
    for _,proxy in pairs(proxies)do
        if proxy.x then
            local tiles=candidate(proxy,ordered)
            if tiles and #tiles==0 then
                for _,other in pairs(proxies)do
                    if other~=proxy and not other.l1 and other.x and math.abs(other.x-proxy.x)<=TILE_TOLERANCE
                        and math.abs(other.y-proxy.y)<=TILE_TOLERANCE then tiles=nil;break end
                end
            end
            if tiles then
                proxy.tileCount=#tiles
                local x,y=proxy.x-position.x*100,proxy.y-position.y*100
                scan.plans[#scan.plans+1]={proxy=proxy,tiles=tiles,distance=x*x+y*y}
            end
        end
    end
    table.sort(scan.plans,function(a,b)return a.distance<b.distance end)
    state.scan=scan
    return scan
end
local function eligible(plan,maxHeight)
    if #plan.tiles==0 and (plan.proxy.top>maxHeight or not valid(plan.proxy.component)or plan.proxy.component:IsVisible())then return false end
    for _,row in ipairs(plan.tiles)do
        if row.top>maxHeight or not valid(row.component)or not row.component:IsVisible()then return false end
    end
    return valid(plan.proxy.component)and stockProxy(plan.proxy)
end
local function reconcile(state,system,position,now,admit,selection,live,log,camera)
    local scan=scanTerrain(state,system,position,now,selection,live)
    if not scan then return end
    local detail,proxies=scan.detail,scan.proxies
    local wasActive=next(state.groups)~=nil
    local retained=0
    for id,group in pairs(state.groups)do
        local proxy=proxies[id]
        local coverage=same(proxy,group.proxy)and proxy.tileCount==#group.detail and valid(proxy.component)and proxy.component:IsVisible()
        for _,old in ipairs(group.detail)do
            local row=detail[old.id]
            if not same(row,old)or not valid(row.component)or row.component:IsVisible()
                or old.top>(position.z-STOP_HEIGHT)*100 then coverage=false;break end
        end
        if not coverage then
            if not restoreGroup(group,detail,proxies,live)then return end
            state.groups[id]=nil
        else retained=retained+1 end
    end
    if wasActive and retained==0 then log('Aerial landscape visibility restored')end
    if not admit then return end
    if camera and not state.triedBacking then
        for _,proxy in pairs(proxies)do
            if valid(proxy.component)and stockProxy(proxy)then
                state.triedBacking=true
                local ok,ready=pcall(addBacking,state,camera,proxy.component:GetMaterial(0),live)
                if ok and ready then log('Aerial landscape backing active')
                else
                    if live()then pcall(removeBacking,state,camera)end
                    log('Aerial landscape backing unavailable: '..tostring(ready))
                end
                break
            end
        end
    end
    local added=0
    for _,plan in ipairs(scan.plans)do
        if not live()or added>=GROUPS_PER_TICK then break end
        local proxy=plan.proxy
        if not state.groups[proxy.id]and eligible(plan,(position.z-START_HEIGHT)*100)then
            local group={proxy=identity(proxy),proxyOwned=not proxy.component:IsVisible(),detail={}}
            for _,row in ipairs(plan.tiles)do
                local saved=identity(row);saved.top=row.top;group.detail[#group.detail+1]=saved
            end
            state.groups[proxy.id]=group
            assert(setVisible(proxy,true,live),'stock HLOD could not be displayed')
            for _,row in ipairs(plan.tiles)do
                assert(setVisible(row,false,live),'detailed terrain visibility did not change')
            end
            added=added+1
        end
    end
    if added>0 and (retained==0 or added<GROUPS_PER_TICK)then
        log('Aerial landscape using covered native HLOD cells: '..(retained+added))
    end
end
function M.update(s,system,world,now,admit,live,log,selection)
    local state=s.aerialLandscape
    local p=s.flight and s.flight.p
    local altitude=p and s.origin and finite(p.z)and finite(s.origin.z)and p.z-s.origin.z
    if not finite(altitude)or s.thermalExitReason or altitude<(state and STOP_HEIGHT or START_HEIGHT)then
        return M.restore(s,world,now,live,log)
    end
    if retired or s.aerialLandscapeUnavailable or not finite(p.x)or not finite(p.y)or not live()or(not state and not admit)then return end
    if not state then
        local address=type(world)=='number'and world or world:GetAddress()
        state={world=address,groups={}};s.aerialLandscape=state
    end
    if state.nextAt and now<state.nextAt then return end
    state.nextAt=now+.25
    local ok,err=pcall(reconcile,state,system,p,now,admit,selection,live,log,s.camera)
    if not ok then
        M.restore(s,world,now,live,log)
        s.aerialLandscapeUnavailable=true
        log('Aerial landscape visibility unavailable: '..tostring(err))
    end
end
return M
