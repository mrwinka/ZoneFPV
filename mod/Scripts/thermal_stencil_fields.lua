-- Reflected component setters for UE4SS builds outside the native writer's
-- supported profiles. A lease records only fields this flight changes.
local M={}
local tags={skin=241,clothing=242,gear=243,metal=244}
local fields={
    {name='CustomDepthStencilWriteMask',setter='SetCustomDepthStencilWriteMask',value=0},
    {name='CustomDepthStencilValue',setter='SetCustomDepthStencilValue'},
    {name='bRenderCustomDepth',setter='SetRenderCustomDepth',value=true},
}

local function read(mesh,name)
    local value=mesh[name]
    if name=='bRenderCustomDepth' then assert(type(value)=='boolean','custom depth flag unavailable')
    else assert(type(value)=='number' and value%1==0 and value>=0 and value<=255,'stencil field unavailable') end
    return value
end

local function write(mesh,field,value)
    mesh[field.setter](mesh,value)
    return read(mesh,field.name)==value
end

function M.release(record,current)
    local lease=record.reflectedFields
    if not lease then return true end
    local clean=true
    for index=#fields,1,-1 do
        local change=lease[index]
        if change and change.owned then
            local field=fields[index]
            local ok,done=pcall(function()
                if not current(true) then return false end
                if read(record.mesh,field.name)~=change.held then return true end
                return current(true) and write(record.mesh,field,change.original)
            end)
            if ok and done then change.owned=false else clean=false end
        end
    end
    if clean then record.reflectedFields=nil end
    return clean
end

function M.apply(record,current,tier)
    local tag=tags[tier]
    if not tag or not current(false) then return false,'component lease unavailable' end
    local mesh=record.mesh
    local lease=record.reflectedFields
    local ok,reason=pcall(function()
        local depth=read(mesh,fields[3].name)
        local stencil=read(mesh,fields[2].name)
        if depth and stencil~=0 and not (lease and lease[2].held==stencil) then
            error('custom depth already in use',0)
        end
        if not lease then
            lease={}
            for index,field in ipairs(fields) do
                lease[index]={original=read(mesh,field.name),held=field.value==nil and tag or field.value}
            end
            record.reflectedFields=lease
        end
        for index,field in ipairs(fields) do
            local change=lease[index]
            local wanted=field.value==nil and tag or field.value
            local present=read(mesh,field.name)
            assert(present==change.original or change.owned and present==change.held,'stencil field changed')
            if present~=wanted then
                assert(current(false),'component lease changed')
                change.held=wanted
                change.owned=true
                assert(write(mesh,field,wanted),'stencil write unacknowledged')
            end
        end
    end)
    if not ok then M.release(record,current) end
    return ok,reason
end

return M
