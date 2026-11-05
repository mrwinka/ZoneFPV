-- Material authority is narrower than sharing a world. Capture a component,
-- its native owner and the actual attachment chain back to this one NPC.
-- No visibility, AI, animation or actor ownership state is written here.
local M={}
local function read(o,k)local ok,value=pcall(function()return o[k]end);if ok then return value end end
local function invoke(o,k,...)return o[k](o,...)end
local function call(o,k,...)
    local ok,v=pcall(invoke,o,k,...);if ok then return v end
end
local function valid(o)
    return call(o,'IsValid')==true and call(o,'HasAnyFlags',0x18030)~=true
        and call(o,'IsBeingDestroyed')~=true and call(o,'IsActorBeingDestroyed')~=true
end
local function null(o)return o==nil or call(o,'GetAddress')==0 end
function M.identity(o)
    if not valid(o)then return end
    local id,name,class=call(o,'GetAddress'),call(o,'GetFName'),call(o,'GetClass')
    local classId=call(class,'GetAddress')
    if type(id)=='number'and id>0 and name~=nil and type(classId)=='number'and classId>0 then
        return {object=o,address=id,name=name,class=classId}
    end
end
function M.matches(saved,o)
    if not saved or not valid(o)or call(o,'GetAddress')~=saved.address
        or call(call(o,'GetClass'),'GetAddress')~=saved.class then return false end
    local name=call(o,'GetFName')
    local ok,equal=pcall(function()return name~=nil and name==saved.name end)
    return ok and equal
end
function M.nativeCandidate(root,mesh)
    -- Advisory candidates only. The production native componentCapture must
    -- independently prove actor/world/path/exclusions before minting a lease.
    -- No caller may use this empty Lua path for a legacy material setter.
    local identity=M.identity(mesh);if not identity then return end
    local owner=call(mesh,'GetOwner')
    if not M.matches(identity,mesh)then return end
    local ownerIdentity=M.identity(owner)
    if not ownerIdentity or not M.matches(identity,mesh)
        or not M.matches(ownerIdentity,call(mesh,'GetOwner'))or not M.matches(identity,mesh)then return end
    return {root=root,path={},identity=identity,owner=ownerIdentity}
end
local function sameIdentity(a,b)
    if not a or not b or a.address~=b.address or a.class~=b.class then return false end
    local ok,equal=pcall(function()return a.name==b.name end)
    return ok and equal
end
function M.new(world,pawn,camera)
    local self={world=M.identity(world),pawn=pawn,camera=camera}
    -- Exclusions are immutable scalar identities. Same-world material leases
    -- can outlive controller/pawn availability; cleanup must not query old
    -- player/camera wrappers merely to reject them as NPC equipment.
    local pawnAddress,cameraAddress=call(pawn,'GetAddress'),call(camera,'GetAddress')
    local function excluded(o)
        local id=call(o,'GetAddress')
        return id~=nil and (id==pawnAddress or id==cameraAddress)
    end
    function self:abandon()
        -- A departed player/world epoch grants no restoration authority,
        -- even while its pooled UObject wrappers still report IsValid().
        -- Retirement must not query any of those wrappers on the way out.
        self.retired=true;self.world=nil;self.pawn=nil;self.camera=nil;self.agentClass=nil
        pawn,camera=nil,nil
    end
    local function inWorld(o)return not self.retired and M.matches(self.world,call(o,'GetWorld'))end
    local function rootCurrent(root,restoring)
        if self.retired or not root or not M.matches(root.identity,root.actor)then return false end
        -- A seated NPC may attach its own root to world furniture. This exact
        -- component is the NPC boundary; every proof must retain its current
        -- binding, owner and identity before stopping at that boundary.
        local component=read(root.actor,'RootComponent')
        local componentWorld
        if root.component then
            -- Identity must precede native component getters. A protected Lua
            -- call cannot make dereferencing a recycled native wrapper safe.
            if not M.matches(root.component,component)then return false end
            local owner=call(component,'GetOwner')
            if restoring and (not M.matches(root.component,component)
                or not M.matches(root.identity,owner))then return false end
            componentWorld=call(component,'GetWorld')
            if not rawequal(owner,root.actor)and call(owner,'GetAddress')~=root.identity.address then return false end
        elseif valid(component)then return false end
        -- Component getters above can recycle or move the actor. The final
        -- actor/world identity proof must follow those native reads.
        if restoring and not M.matches(root.identity,root.actor)then return false end
        local currentWorld=call(root.actor,'GetWorld')
        if root.component and (not M.matches(root.component,component)
            or not M.matches(root.component,read(root.actor,'RootComponent')))then return false end
        if not M.matches(root.identity,root.actor)then return false end
        if not M.matches(self.world,currentWorld)or excluded(root.actor)then return false end
        if valid(componentWorld)and not M.matches(self.world,componentWorld)then return false end
        -- A cache row may be reassigned independently of its previous actor.
        -- It grants no new write authority. Cleanup still uses the original
        -- actor/component identities and their unchanged native attachment.
        if restoring then return true,currentWorld end
        -- The root actor was proved immediately above. A cache table holding
        -- that exact wrapper needs no second native identity walk.
        if not rawequal(root.actor,root.entry.actor)and not M.matches(root.identity,root.entry.actor)
            or root.entry.key~=nil and root.entry.key~=root.identity.address then return false end
        local ok,equal=pcall(function()return root.entry.name==nil or root.entry.name==root.identity.name end)
        return ok and equal,currentWorld
    end
    function self:root(entry)
        if self.retired then return end
        local actor=entry and entry.actor
        local identity=M.identity(actor)
        if not identity or not inWorld(actor)then return end
        if entry.key~=nil and entry.key~=identity.address then return end
        if entry.name~=nil then
            local ok,equal=pcall(function()return entry.name==identity.name end)
            if not ok or not equal then return end
        end
        local root={entry=entry,actor=actor,identity=identity}
        local component=read(actor,'RootComponent')
        if valid(component)then
            root.component=M.identity(component)
            if not root.component then return end
        end
        return rootCurrent(root)and root or nil
    end
    local function actorPath(root,actor,knownIdentity)
        local path,seen={},{}
        for _=1,16 do
            -- chain() just captured this owner's full native identity. Reuse
            -- that one proof only within this synchronous validation call.
            if knownIdentity and sameIdentity(root.identity,knownIdentity)
                or not knownIdentity and M.matches(root.identity,actor)then return path end
            -- Without the native Agent class, a different NPC cannot be
            -- distinguished from attached equipment. Never grant that path.
            if not valid(self.agentClass)then return end
            local identity=M.identity(actor)
            if not identity or not inWorld(actor)or seen[identity.address]
                or self.agentClass and call(actor,'IsA',self.agentClass)==true
                or excluded(actor)then return end
            seen[identity.address]=true;path[#path+1]=identity
            actor=call(actor,'GetAttachParentActor')
            knownIdentity=nil
        end
    end
    local function chain(root,mesh,restoring,captured)
        if not rootCurrent(root,restoring)then return end
        local path,seen={},{}
        for _=1,16 do
            if null(mesh)then break end
            local identity=M.identity(mesh)
            if not identity or seen[identity.address]
                or captured and captured[identity.address]and not sameIdentity(captured[identity.address],identity)then return end
            local owner=call(mesh,'GetOwner')
            local ownerIdentity=M.identity(owner)
            if not ownerIdentity or not inWorld(owner)
                or excluded(owner)then return end
            seen[identity.address]=true
            if restoring and not M.matches(identity,mesh)then return end
            local componentWorld=call(mesh,'GetWorld')
            -- UActorComponent::GetWorld need not be reflected. Its exact native
            -- owner supplies the world; an available component world must agree.
            if valid(componentWorld)and not M.matches(self.world,componentWorld)then return end
            local actors=actorPath(root,owner,ownerIdentity)
            if not actors then return end
            path[#path+1]={identity=identity,owner=ownerIdentity,actors=actors}
            if sameIdentity(root.component,identity)then
                return rootCurrent(root,restoring)and path or nil
            end
            if restoring and not M.matches(identity,mesh)then return end
            local ok,parent=pcall(invoke,mesh,'GetAttachParent')
            if not ok then return end
            mesh=parent
        end
        if not null(mesh)then return end
        return path
    end
    local function restorationRoot(saved)
        if not M.matches(saved.identity,saved.actor)then return end
        local component=read(saved.actor,'RootComponent')
        local identity=M.identity(component)
        -- A new native root may replace a departed component. A reused root
        -- address with another FName/class is a revoked lease, not a new LOD.
        if saved.component and call(component,'GetAddress')==saved.component.address
            and not sameIdentity(saved.component,identity)then return end
        if not identity and (saved.component or not null(component))then return end
        local root={actor=saved.actor,identity=saved.identity,component=identity,entry=saved.entry}
        return rootCurrent(root,true)and root or nil
    end
    local function restorationCurrent(record,root)
        local captured={}
        for _,saved in ipairs(record.path)do captured[saved.identity.address]=saved.identity end
        if record.root.component then captured[record.root.component.address]=record.root.component end
        local path=chain(root,record.identity.object,true,captured)
        if not path or #path==0 or root.component and not sameIdentity(root.component,path[#path].identity)then return false end
        -- Recheck the freshly read chain in separate passes. A later native
        -- getter may recycle, transfer or reparent an earlier component.
        for _,saved in ipairs(path)do
            local mesh=saved.identity.object
            if not M.matches(saved.identity,mesh)then return false end
            local owner=call(mesh,'GetOwner')
            if not M.matches(saved.owner,owner)then return false end
            local actor=owner
            for _,identity in ipairs(saved.actors)do
                if not M.matches(identity,actor)or not valid(self.agentClass)
                    or not inWorld(actor)or call(actor,'IsA',self.agentClass)==true or excluded(actor)then return false end
                if not M.matches(identity,actor)then return false end
                actor=call(actor,'GetAttachParentActor')
            end
            if not M.matches(root.identity,actor)then return false end
        end
        local worlds={}
        for _,saved in ipairs(path)do
            local mesh=saved.identity.object
            if not M.matches(saved.identity,mesh)or not M.matches(saved.owner,saved.owner.object)then return false end
            worlds[#worlds+1]={value=call(mesh,'GetWorld')}
            if not M.matches(saved.owner,saved.owner.object)then return false end
            local ownerWorld=call(saved.owner.object,'GetWorld')
            if not M.matches(self.world,ownerWorld)then return false end
            worlds[#worlds+1]={value=ownerWorld}
        end
        for index=#path,1,-1 do
            local saved=path[index]
            if not M.matches(saved.identity,saved.identity.object)then return false end
            if index<#path or not root.component then
                local ok,parent=pcall(invoke,saved.identity.object,'GetAttachParent')
                local nextPart=path[index+1]
                if not ok or nextPart and not M.matches(nextPart.identity,parent)
                    or not nextPart and not null(parent)then return false end
            end
        end
        if not rootCurrent(root,true)then return false end
        for _,sample in ipairs(worlds)do
            if valid(sample.value)and not M.matches(self.world,sample.value)then return false end
        end
        -- Parent/root getters above must not be able to authorize a setter on
        -- a leaf whose identity or native owner changed during this proof.
        for index=#path,1,-1 do
            local saved=path[index]
            if not M.matches(saved.identity,saved.identity.object)
                or not M.matches(saved.owner,call(saved.identity.object,'GetOwner'))then return false end
        end
        if not M.matches(record.identity,record.identity.object)
            or not M.matches(record.owner,call(record.identity.object,'GetOwner'))then return false end
        if not M.matches(record.identity,record.identity.object)then return false end
        local leafWorld=call(record.identity.object,'GetWorld')
        if valid(leafWorld)and not M.matches(self.world,leafWorld)then return false end
        if not M.matches(record.owner,record.owner.object)or not inWorld(record.owner.object)
            or not rootCurrent(root,true)then return false end
        if not M.matches(record.identity,record.identity.object)
            or not M.matches(record.owner,call(record.identity.object,'GetOwner'))then return false end
        for _,saved in ipairs(path)do
            if not M.matches(saved.identity,saved.identity.object)or not M.matches(saved.owner,saved.owner.object)then return false end
            for _,actor in ipairs(saved.actors)do if not M.matches(actor,actor.object)then return false end end
        end
        if not M.matches(root.identity,root.actor)then return false end
        local current=read(root.actor,'RootComponent')
        return root.component and M.matches(root.component,current)or not root.component and null(current)
    end
    function self:capture(root,mesh)
        local path=chain(root,mesh)
        if not path or #path==0 then return end
        return {root=root,path=path,identity=path[1].identity,owner=path[1].owner}
    end
    function self:rootCurrent(root)return rootCurrent(root)==true end
    function self:current(record,restoring)
        local function reject(reason)self.lastFailure=reason;return false end
        if self.retired or not record or not record.root then return reject('root')end
        if not restoring and (record.root.entry.expired or record.root.entry.suspended)then return reject('inactive')end
        if not restoring then
            if not M.matches(record.root.identity,record.root.actor)then return reject('root')end
            if record.root.component and not M.matches(record.root.component,read(record.root.actor,'RootComponent'))then
                return reject('root')
            end
            -- The usual body/head chain is owned directly by this one NPC.
            -- Read its native structure first; a GetOwner/GetWorld getter may
            -- invalidate the root while being read. Only the fresh root proof
            -- AFTER those reads can cover identical owner/world wrappers.
            local direct=#record.path>0
            for _,saved in ipairs(record.path)do
                if #saved.actors~=0 or not sameIdentity(saved.owner,record.root.identity)then direct=false;break end
            end
            if direct then
                local worlds={}
                for _,saved in ipairs(record.path)do
                    local mesh=saved.identity.object
                    if not M.matches(saved.identity,mesh)then return reject('component')end
                    local owner=call(mesh,'GetOwner')
                    if not rawequal(owner,record.root.actor)
                        and call(owner,'GetAddress')~=record.root.identity.address then direct=false;break end
                end
                if direct then
                    -- Separate passes also catch a later parent's getter
                    -- changing an earlier component's world/parent/identity.
                    for _,saved in ipairs(record.path)do
                        worlds[#worlds+1]={value=call(saved.identity.object,'GetWorld')}
                    end
                    for index,saved in ipairs(record.path)do
                        local nextPart=record.path[index+1]
                        if nextPart or not sameIdentity(record.root.component,saved.identity)then
                            local ok,parent=pcall(invoke,saved.identity.object,'GetAttachParent')
                            if not ok then return reject('parent-unavailable')end
                            if nextPart then
                                if not rawequal(parent,nextPart.identity.object)
                                    and call(parent,'GetAddress')~=nextPart.identity.address then return reject('parent-changed')end
                            elseif not null(parent)then return reject('parent-changed')end
                        end
                    end
                    for _,saved in ipairs(record.path)do
                        if not M.matches(saved.identity,saved.identity.object)then return reject('component')end
                    end
                    local ready,currentWorld=rootCurrent(record.root)
                    if not ready then return reject('root')end
                    for _,sample in ipairs(worlds)do
                        local componentWorld=sample.value
                        if not rawequal(componentWorld,currentWorld)and valid(componentWorld)
                            and not M.matches(self.world,componentWorld)then return reject('component-world')end
                    end
                    self.lastFailure=nil;return true
                end
            end
        end
        -- A native LOD reparent within this same proven NPC revokes ordinary
        -- writes, but must still restore the unchanged component's baseline.
        -- This fresh chain independently excludes foreign NPCs/owners/worlds;
        -- it never grants authority merely because two actors share a world.
        if restoring then
            local root=restorationRoot(record.root)
            if not root then return reject('root')end
            if not M.matches(record.identity,record.identity.object)
                or not M.matches(record.owner,call(record.identity.object,'GetOwner'))then return reject('identity-or-owner')end
            if not restorationCurrent(record,root)then return reject('attachment-or-world')end
            self.lastFailure=nil;return true
        end
        if not rootCurrent(record.root)then return reject('root')end
        -- Validate the already captured chain in place. Rebuilding a new
        -- chain and then validating every newly captured identity a second
        -- time doubled native work on each capture/write/audit phase.
        local mesh=record.identity.object
        local boundary=false
        for index,saved in ipairs(record.path)do
            if not M.matches(saved.identity,mesh)then return reject('component')end
            local owner=call(mesh,'GetOwner')
            if not M.matches(saved.owner,owner)or not inWorld(owner)or excluded(owner)then return reject('owner-or-world')end
            local componentWorld=call(mesh,'GetWorld')
            if valid(componentWorld)and not M.matches(self.world,componentWorld)then return reject('component-world')end
            local actor=owner
            for _,identity in ipairs(saved.actors)do
                if not valid(self.agentClass)or not M.matches(identity,actor)or not inWorld(actor)
                    or call(actor,'IsA',self.agentClass)==true or excluded(actor)then return reject('attached-actor')end
                actor=call(actor,'GetAttachParentActor')
            end
            if not (#saved.actors==0 and sameIdentity(saved.owner,record.root.identity))
                and not M.matches(record.root.identity,actor)then return reject('attachment-root')end
            if index==#record.path and sameIdentity(record.root.component,saved.identity)then
                boundary=true;mesh=nil
            else
                local ok,parent=pcall(invoke,mesh,'GetAttachParent')
                if not ok then return reject('parent-unavailable')end
                mesh=parent
            end
        end
        if not null(mesh)then return reject('parent-changed')end
        if boundary and not rootCurrent(record.root)then return reject('root')end
        self.lastFailure=nil;return true
    end
    return self
end
return M
