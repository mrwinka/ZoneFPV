local surface=dofile('mod/Scripts/thermal_surface.lua')
local function check(expected,info,slot,component,agentType)
    local tier,heat=surface.classify(info,slot,component,agentType)
    assert(tier==expected,string.format('expected %s, got %s for %s',expected,tostring(tier),tostring(type(info)=='table'and info.material or info)))
    assert(heat==surface.HEAT[expected],'classification must return its exact shared heat tier')
    return heat
end

local original='/Game/_STALKER2/SkeletalMeshes/characters/sta/sta_01/materials/ful/MI_ful_sta_01_d_chevron'
check('gear',original)
check('gear',"MaterialInstanceConstant '"..original..".MI_ful_sta_01_d_chevron'")
check('clothing','/Game/_STALKER2/SkeletalMeshes/characters/sel/sel_02/materials/sho/MI_sho_sel_02_e')
check('skin','/Game/_STALKER2/Material_Characters/TeethGumsMaterials/M_MasterGumsTongue')
check('skin',('/Game/_STALKER2/Material_Characters/TeethGumsMaterials/M_MasterGumsTongue'):upper())
check('skin',{component='SK_fac_40_01',agentType=1})
check('skin','/Game/Characters/Test/materials/fac/MI_fac_test_01')
check('skin','/Game/Characters/Test/materials/han/MI_han_test_01')
check('skin','MaterialInstanceConstant /Game/Materials/MI_FaceSkin.MI_FaceSkin')
check('skin',nil,'Hands',nil,1)
check('skin',nil,nil,'HandsMesh',1)
check('skin',nil,nil,'/Game/Characters/SK_fac_40_01.SK_fac_40_01',1)

-- A shared flat value must not depend on original face/teeth/body texture
-- brightness. Every exposed part uses the same tier, with cooler coverings.
local skinHeat=check('skin','MI_ExposedBody')
for _,part in ipairs({'Face','Hands','BareBody','Teeth','Gums','Tongue','Eyes'})do
    assert(check('skin','MI_'..part)==skinHeat,'exposed skin/eyes/teeth must not create hotter white patches')
end
local clothingHeat=check('clothing','MI_Leather_Gloves','Skin','SK_fac_40_01')
for _,part in ipairs({'Cloth','Outfit','Leather','Gloves','Boots','Body','Ful'})do
    assert(check('clothing','MI_'..part)==clothingHeat,'clothed or ambiguous body sections must share one warm tier')
end
local gearHeat=check('gear','MI_Goggles_Glass')
for _,part in ipairs({'Glass','Lens','Backpack','FaceMask','Helmet','BodyArmor','Belt','Pouch','Chevron'})do
    assert(check('gear','MI_'..part)==gearHeat,'real accessory geometry must be cooler than clothing')
end
local metalHeat=check('metal','MI_Metal_Buckle','Face','HandsMesh')
assert(0<metalHeat and metalHeat<gearHeat and gearHeat<clothingHeat and clothingHeat<skinHeat and skinHeat<1,
    'tiers must remain distinct, finite and below the palette clipping endpoint')

-- Anatomy words in unrelated names or NPC ancestry cannot heat a whole suit.
for _,part in ipairs({'Interface','Surface','Ahead','Skinny','Body','Fullbody'})do
    assert(check('clothing','MI_'..part)~=skinHeat,'embedded anatomy must not classify as exposed skin')
end
check('gear','MI_Handguard')
check('gear','MI_Headgear')
check('clothing','MI_Unknown',nil,'SkeletalMeshComponent /Game/Head/Face:PersistentLevel.BP_Hands_C_1.OutfitMesh')
check('clothing','/Game/Skin/Face/characters/MI_Unknown',nil,'Body')
check('skin','MI_Unknown','ExposedSkin','Body')
check('clothing','MI_Cloth','Skin','FaceMesh')
check('gear','MI_Mask','Face','FaceMesh')
check('clothing','MI_Unknown','LeatherGloves','HandsMesh')
check('skin','C:\\Game\\Characters\\materials\\fac\\MI_fac_40_01')

-- Both public call forms are deterministic and tolerate absent scalar data.
check('clothing',nil)
check('clothing',{})
check('clothing',{material=123,slot=false,component={},agentType=1})
check('skin',{agentType=2})
check('skin','MI_Dog_Body',nil,nil,2)
check('clothing','MI_Mutant_Cloth',nil,nil,2)
check('gear','MI_Mutant_Armor',nil,nil,2)
for _,part in ipairs({'MI_FACESKIN','mi_faceskin','MI_EXPOSEDBODY','mi_exposedbody'})do check('skin',part)end
for _,part in ipairs({'MI_FACEMASK','mi_facemask','MI_BODYARMOR','mi_bodyarmor'})do check('gear',part)end
local firstTier,firstHeat=surface.classify({material=original,agentType=1})
for _=1,1000 do
    local tier,heat=surface.classify(original,nil,nil,1)
    assert(tier==firstTier and heat==firstHeat,'classification must not depend on NPC order or prior calls')
end
assert(#surface.TIER_NAMES==4,'the shared material pool must have a fixed four-tier bound')
for index,name in ipairs(surface.TIER_NAMES)do
    assert(type(surface.HEAT[name])=='number'and surface.HEAT[name]==surface.HEAT[name])
    if index>1 then assert(surface.HEAT[surface.TIER_NAMES[index-1]]<surface.HEAT[name])end
end
print('PASS thermal surfaces: native paths, local anatomy, cooler clothing/gear, uniform skin and deterministic four-tier values')
