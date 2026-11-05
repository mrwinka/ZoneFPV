-- Coarse, texture-independent surface temperatures for the existing NPC mesh
-- slots. These are visual tiers, not measured physical temperatures. Reusing
-- one flat material per tier keeps face/body textures from making hot flecks.
-- This module only accepts scalar metadata: it never queries or retains NPCs.
local M={
    TIER_NAMES={'metal','gear','clothing','skin'},
    HEAT={metal=.34,gear=.50,clothing=.68,skin=.84},
}

local function words(list)
    local set={}
    for word in list:gmatch('%S+')do set[word]=true end
    return set
end
local metal=words('metal metallic steel iron aluminum aluminium brass copper chrome titanium chain zipper')
local gear=words('accessory accessories equipment gear backpack rucksack pouch pouches bag pack helmet mask gasmask respirator armor armour vest plate chevron patch emblem buckle goggles goggle glass glasses lens lenses visor belt holster strap radio watch jewelry jewellery headset headgear handguard shield facemask faceshield bodyarmor bodyarmour')
local clothing=words('cloth clothing fabric textile leather outfit uniform suit coat jacket shirt tshirt trousers pants boot boots shoe shoes sock socks glove gloves hood hoodie cap hat scarf balaclava underwear sleeve sleeves cuff cuffs poncho sho leathergloves leathersuit')
local skin=words('skin flesh bare exposed naked nude face facial fac hand hands han head scalp ear ears neck teeth tooth gums gum tongue nail nails eye eyes eyeball faceskin handskin bodyskin exposedskin bareskin barebody exposedbody mastergumstongue teethgumsmaterials')

local function tokens(value)
    -- Split CamelCase before lowering; whole tokens keep "interface",
    -- "handguard", "headgear" and "skinny" from being exposed anatomy.
    -- Explicit joined-name aliases above also cover native names converted to
    -- all upper/lower case (including the game's MasterGumsTongue material).
    value=value:gsub('(%u)(%u%l)','%1_%2'):gsub('(%l)(%u)','%1_%2'):lower()
    local result={}
    for token in value:gmatch('[a-z0-9]+')do result[token]=true end
    return result
end
local function matches(value,set)
    for token in pairs(value)do if set[token]then return true end end
    return false
end
local function localName(value,material)
    if type(value)~='string'then return ''end
    value=value:gsub('\\','/'):gsub('[\'\"]',''):gsub('%s+$','')
    -- A full UObject name contains its owning actor/world path. Only this
    -- component's final name can identify its surface, never an NPC ancestor.
    local leaf=value:match('([^/]+)$')or value
    leaf=leaf:match('([^%.:]+)$')or leaf
    if material then
        -- The immediate material category is useful for native fac/han/sho
        -- assets. Character families and other higher directories are ignored.
        local category=value:match('/([^/]+)/[^/]+$')
        if category then leaf=category..'_'..leaf end
    end
    return leaf
end
local function tierFor(value)
    local set=tokens(value)
    -- Surface coverings win over embedded anatomy: "leather gloves" on a
    -- hands mesh and "FaceMask" on a face mesh stay cooler than exposed skin.
    if matches(set,metal)then return 'metal'end
    if matches(set,gear)then return 'gear'end
    if matches(set,clothing)then return 'clothing'end
    if matches(set,skin)then return 'skin'end
end

-- classify({material=originalPath,slot=slotName,component=localName,agentType=1})
-- or classify(originalPath,slotName,componentName,agentType) -> tier, heat.
-- Material/slot evidence describes the actual section, so it takes priority
-- over the component name. Generic human "body"/"ful" assets are clothed by
-- default; bare-body materials must identify skin explicitly. Unknown mutant
-- surfaces use the living-skin tier, with named coverings still respected.
function M.classify(info,slot,component,agentType)
    local material=info
    if type(info)=='table'then
        material,slot,component,agentType=info.material,info.slot,info.component,info.agentType
    end
    local tier=tierFor(localName(material,true))or tierFor(localName(slot,false))
        or tierFor(localName(component,false))
    local identified=tier~=nil
    tier=tier or (agentType==2 and 'skin'or 'clothing')
    return tier,M.HEAT[tier],identified
end

return M
