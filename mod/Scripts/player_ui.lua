-- Session-local HUD/subtitle suppression; never write the game's saved preferences.
-- Cursor display and relative mouse capture belong to the native viewport/UI.
-- A saved bShowMouseCursor value is not an input-mode snapshot: restoring true
-- after FPV/PDA/focus changes can release capture and bound look to screen edges.
local here=debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])')
local contextIdentity=dofile(here..'owner_context.lua').identity
local M={MAX_RECOVERY_WIDGETS=128,MAX_FRESH_WIDGETS=128}
local observers={}
local liveUI
local function observe(g)
    liveUI=g
    if type(NotifyOnNewObject)~='function'then return end
    for _,name in ipairs({'SubtitleView','PlayerGameHUDView'})do
        if observers[name]==nil then
            observers[name]=pcall(NotifyOnNewObject,'/Script/Stalker2.'..name,function(widget)
                local live=liveUI
                if live and live.active and #live.pending<128 then
                    live.pending[#live.pending+1]={object=widget,tries=0,className=name}
                end
            end)
        end
    end
end
local function valid(o)
    local ok,value=pcall(function()return o:IsValid()end)
    return ok and value==true
end
local function call(o,key,...)
    local ok,value=pcall(function(...)return o[key](o,...)end,...)
    if ok then return value end
end
local function retry(g,entry,now)
    if entry.tries<10 and #g.pending<128 then
        entry.tries=entry.tries+1;entry.retryAt=now+.1
        g.pending[#g.pending+1]=entry
    end
end
local function same(a,b)
    if a==b then return true end
    local ok,value=pcall(function() return a:GetAddress()==b:GetAddress() end)
    return ok and value
end
local function restoreWidget(entry)
    pcall(function() if valid(entry.object) then entry.object:SetRenderOpacity(entry.opacity) end end)
    pcall(function() if valid(entry.object) then entry.object:SetVisibility(entry.visibility) end end)
end
local function attempt(g,key,fn)
    if g.unsupported[key] then return end
    local ok,err=pcall(fn)
    if not ok then
        g.unsupported[key]=true
        print('[ZoneFPV] Player UI unavailable: '..key..' / '..tostring(err)..'\n')
    end
end
function M.update(s,now,gameplay,menu)
    local g=s.playerUI
    if g and (not same(g.world,s.world) or not same(g.pc,s.pc)) then M.restore(s,g.gameplay);g=nil end
    if not g then
        g={world=s.world,worldId=s.world:GetAddress(),pc=s.pc,gameplay=gameplay,widgets={},unsupported={},nextScan=0,pending={},active=true,
            pcID=s.ownerContext and s.ownerContext.pcID or contextIdentity(s.pc),
            worldID=s.ownerContext and s.ownerContext.worldID or contextIdentity(s.world)};s.playerUI=g
        observe(g)
        attempt(g,'subtitle snapshot',function() g.subtitles=gameplay:AreSubtitlesEnabled() end)
    end
    if g.subtitles~=nil then
        attempt(g,'subtitles',function() if gameplay:AreSubtitlesEnabled() then gameplay:SetSubtitlesEnabled(false) end end)
    end
    if now>=g.nextScan or #g.pending>0 then
        g.nextScan=now+0.5
        attempt(g,'UI widgets',function()
            for id,entry in pairs(g.widgets) do
                local w=entry.object
                if not valid(w) then g.widgets[id]=nil
                elseif not same(w:GetWorld(),g.world) then restoreWidget(entry);g.widgets[id]=nil end
            end
            local candidates={}
            for _=1,math.min(8,#g.pending)do
                local entry=table.remove(g.pending,1)
                if entry.retryAt and now<entry.retryAt then g.pending[#g.pending+1]=entry
                else candidates[#candidates+1]=entry end
            end
            -- Hide the native HUD root, preserving every child's own settings.
            -- Global XHideAllWidget/XShowAllWidget commands are not inverses of
            -- the game's view-manager state and can leave the HUD hidden.
            if not g.initialScan or not (observers.SubtitleView and observers.PlayerGameHUDView)then
                for _,name in ipairs({'SubtitleView','PlayerGameHUDView'})do
                    for _,w in ipairs(FindAllOf(name) or {})do candidates[#candidates+1]={object=w,tries=0,className=name} end
                end
                g.initialScan=true
            end
            -- The two known view classes cover native UI without enumerating
            -- every UserWidget or converting names on live native objects.
            local seen={}
            for _,candidate in ipairs(candidates) do
                local w=candidate.object
                if valid(w) then
                    local ok,id=pcall(function()return w:GetAddress()end)
                    if ok and id~=nil and not seen[id] then
                        seen[id]=true
                        if not g.widgets[id] then
                            local ready,world=pcall(function()return w:GetWorld()end)
                            if not ready or not valid(world)then
                                -- Construction notifications can precede the
                                -- widget's world. Retry only on game-thread
                                -- updates, with fixed time and count budgets.
                                retry(g,candidate,now)
                            elseif same(world,g.world)then
                                attempt(g,'snapshot '..tostring(id),function()
                                    local owner=call(w,'GetOwningPlayer')
                                    local ownerID=valid(owner)and contextIdentity(owner)or nil
                                    -- A native view owned by another controller
                                    -- is outside this flight's UI authority.
                                    if valid(owner)and not (g.pcID and ownerID==g.pcID or not g.pcID and same(owner,g.pc))then return end
                                    local key='widget '..tostring(id);g.unsupported[key]=nil
                                    g.widgets[id]={object=w,key=key,opacity=w:GetRenderOpacity(),visibility=w:GetVisibility(),
                                        identity=contextIdentity(w),worldID=contextIdentity(world),ownerID=ownerID,className=candidate.className}
                                end)
                            end
                        end
                    elseif not ok or id==nil then retry(g,candidate,now)end
                else retry(g,candidate,now)end
            end
        end)
    end
    for id,entry in pairs(g.widgets) do
        if not valid(entry.object) then g.widgets[id]=nil
        else attempt(g,entry.key,function()
            if entry.object:GetRenderOpacity()~=0 then entry.object:SetRenderOpacity(0) end
            if entry.object:GetVisibility()~=1 then entry.object:SetVisibility(1) end
        end) end
    end
end
function M.restore(s,gameplay)
    local g=s.playerUI;if not g then return end
    g.active=false;if liveUI==g then liveUI=nil end
    if g.subtitles~=nil then pcall(function() gameplay:SetSubtitlesEnabled(g.subtitles) end) end
    for _,entry in pairs(g.widgets) do
        restoreWidget(entry)
    end
    s.playerUI=nil
end
function M.abandon(s)
    local g=s and s.playerUI;if not g then return end
    -- Epoch retirement must not ask a cached UObject even whether it is valid.
    -- Save only the scalar lease captured before suppression, then deactivate
    -- construction observers before dropping every native wrapper reference.
    g.active=false;if liveUI==g then liveUI=nil end
    local lease={pcID=g.pcID,worldID=g.worldID,subtitles=g.subtitles,widgets={}}
    if lease.pcID and lease.worldID then
        for _,entry in pairs(g.widgets)do
            if #lease.widgets>=M.MAX_RECOVERY_WIDGETS then break end
            if entry.identity and entry.worldID==lease.worldID and (not entry.ownerID or entry.ownerID==lease.pcID)then
                lease.widgets[#lease.widgets+1]={identity=entry.identity,worldID=entry.worldID,ownerID=entry.ownerID,
                    opacity=entry.opacity,visibility=entry.visibility,className=entry.className}
            end
        end
    end
    g.widgets={};g.pending={};g.world=nil;g.pc=nil;g.gameplay=nil;g.subtitles=nil
    s.playerUI=nil
    if lease.pcID and lease.worldID then return lease end
end
function M.restoreFresh(lease,current,gameplay)
    if not lease or lease.consumed or not current or not current.pcID or not current.worldID then return false end
    if lease.pcID~=current.pcID or lease.worldID~=current.worldID then
        lease.consumed=true;lease.widgets={};return false
    end
    -- These are freshly acquired context wrappers, never the abandoned PC or
    -- world. The scalar comparison above makes foreign epochs a Lua-only drop.
    if contextIdentity(current.pc)~=lease.pcID or contextIdentity(current.world)~=lease.worldID then return false end
    local wanted={}
    for index=1,math.min(#lease.widgets,M.MAX_RECOVERY_WIDGETS)do
        local row=lease.widgets[index];wanted[row.identity]=row
    end
    local seen={}
    for _,name in ipairs({'SubtitleView','PlayerGameHUDView'})do
        local ok,list=pcall(FindAllOf,name)
        if ok and type(list)=='table'then
            for index=1,M.MAX_FRESH_WIDGETS do
                local widget=list[index];if widget==nil then break end
                local id=contextIdentity(widget);local row=id and wanted[id]
                if row and not seen[id]and (not row.className or row.className==name)
                    and contextIdentity(call(widget,'GetWorld'))==row.worldID then
                    local owner=call(widget,'GetOwningPlayer')
                    local ownerID=valid(owner)and contextIdentity(owner)or nil
                    if (not row.ownerID or ownerID==row.ownerID)and (not valid(owner)or ownerID==lease.pcID)then
                        seen[id]=true
                        -- Restore each held field independently. A later game
                        -- write already superseded that field's suppression.
                        pcall(function()if widget:GetRenderOpacity()==0 then widget:SetRenderOpacity(row.opacity)end end)
                        pcall(function()if widget:GetVisibility()==1 then widget:SetVisibility(row.visibility)end end)
                    end
                end
            end
        end
    end
    if lease.subtitles==true then
        pcall(function()if gameplay:AreSubtitlesEnabled()==false then gameplay:SetSubtitlesEnabled(true)end end)
    end
    lease.consumed=true;lease.widgets={}
    return true
end
return M
