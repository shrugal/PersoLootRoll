local Item, Unit, Util = PLR.Item, PLR.Unit, PLR.Util

local DATA = "|Hitem:211993::::::::80:70::3:2:3524:1472:::|h[Helm: Test]|h|r"
-- The client has used named colors since patch 11.1.5
local LINKS = { "|cnIQ4:" .. DATA, "|cffa335ee" .. DATA }

local OMNI_TOKEN, HEAD_TOKEN = 249367, 191002

---@param id number
---@param owner string?
---@param info table? Replaces loaded data
---@return Item
local function New(id, owner, info)
    local item = Item.FromLink(Sim.GetLink(id), owner, nil, nil, true):GetFullInfo()
    return info and Mixin(item, info) or item
end

---A made up item without any data from the client.
local function Fake(info)
    return Mixin(Item.FromLink("|cnIQ4:|Hitem:1::::::::80:70|h[Fake]|h|r"), {
        id = 1, infoLevel = Item.INFO_FULL, isEquippable = true, quality = 4, realLevel = 500, realMinLevel = 80, level = 500, maxLevel = 500
    }, info)
end

local function SetSpecs(...)
    wipe(PLR.db.char.specs)
    for i = 1, 4 do PLR.db.char.specs[i] = tContains({ ... }, i) end
end

---Fill the player's bags and equipment, everything else is empty.
local function SetItems(equipped, bags)
    Sim.Replace("GetInventoryItemLink", function(_, slot) return equipped[slot] and Sim.GetLink(equipped[slot]) end)
    Sim.Replace("GetInventoryItemID", function(_, slot) return equipped[slot] end)
    Sim.Replace(C_Container, "GetContainerNumSlots", function(bag) return bag == 0 and 4 or 0 end)
    Sim.Replace(C_Container, "GetContainerItemLink", function(bag, slot) return bag == 0 and bags[slot] and Sim.GetLink(bags[slot]) or nil end)
end

---Give items a level by their ID.
local function SetLevels(levels)
    local GetInfo = Item.GetInfo
    Sim.Replace(Item, "GetInfo", function(item, attr, ...)
        if tContains({ "level", "realLevel", "maxLevel" }, attr) then return levels[GetInfo(item, "id")] or 1 end
        return GetInfo(item, attr, ...)
    end)
end

-------------------------------------------------------
--                       Links                       --
-------------------------------------------------------

test("finds item links in text", function()
    for _, link in ipairs(LINKS) do
        assertEquals(link, Item.GetLink("Look: " .. link .. " nice"))
        assertEquals("Look:  nice", (("Look: " .. link .. " nice"):gsub(Item.PATTERN_LINK, "")))
        assertTrue(Item.IsLink(link))
        assertEquals(link, Item.GetLink({ link = link }))
    end
    assertFalse(Item.IsLink("text"))
    assertFalse(Item.IsLink(nil))
    assertNil(Item.GetLink(5))
end)

test("reads single values from item links", function()
    for _, link in ipairs(LINKS) do
        assertEquals(211993, Item.GetInfo(link, "id"))
        assertEquals(80, Item.GetInfo(link, "linkLevel"))
        assertEquals(4, Item.GetInfo(link, "quality"))
        assertEquals(link, Item.GetInfo(link, "link"))
    end
    assertEquals(5, Item.GetInfo(5, "id"))
    assertNil(Item.GetInfo("text", "id"))
    assertNil(Item.GetInfo(nil, "id"))
end)

test("reads all values from item links", function()
    for _, link in ipairs(LINKS) do
        local item = Item.FromLink(link):GetLinkInfo()
        assertEquals(211993, item.id)
        assertEquals("item", item.itemType)
        assertEquals(80, item.linkLevel)
        assertEquals(4, item.quality)
        assertEquals(2, item.numBonusIds)
    end
end)

test("changes the player level in item links", function()
    for _, link in ipairs(LINKS) do
        assertEquals((link:gsub(":80:", ":70:")), (Item.GetLinkForLevel(link, 70)))
    end
end)

test("reads the quality from the link color", function()
    assertEquals(3, Item.GetLinkQuality("|cnIQ3:|Hitem:1|h[a]|h|r"))
    assertEquals(4, Item.GetLinkQuality("|cffa335ee|Hitem:1|h[a]|h|r"))
    assertEquals(3, Item.GetLinkQuality("|cff0070dd|Hitem:1|h[a]|h|r"))
    assertEquals(1, Item.GetLinkQuality("a"))
end)

test("makes item links printable", function()
    assertEquals("||cnIQ4:||Hitem:1||h", (Item.GetPrintableLink("|cnIQ4:|Hitem:1|h")))
end)

-------------------------------------------------------
--                       Info                        --
-------------------------------------------------------

test("loads item data step by step", function()
    local item = Item.FromLink(Sim.GetLink(Sim.HELM), "player")
    assertEquals(Item.INFO_NONE, item.infoLevel)
    assertTrue(item.isOwner)
    assertEquals("Uther", item.owner)

    item:GetBasicInfo()
    assertEquals(Item.INFO_BASIC, item.infoLevel)
    assertEquals(Item.TYPE_HEAD, item.equipLoc)
    assertEquals(Enum.ItemClass.Armor, item.classId)
    assertTrue(item.isEquippable and item.isSoulbound)

    item:GetFullInfo()
    assertEquals(Item.INFO_FULL, item.infoLevel)
    assertEquals(571, item.realLevel)
    assertEquals(571, item.maxLevel)
end)

test("creates items from the player's equipment and bags", function()
    SetItems({ [INVSLOT_HEAD] = Sim.HELM }, { Sim.HEARTHSTONE, Sim.CLOAK })
    local helm = Item.FromSlot(INVSLOT_HEAD)
    assertEquals(Sim.GetLink(Sim.HELM), helm.link)
    assertTrue(helm.isEquipped and helm.isOwner)
    assertFalse(helm:GetFullInfo().isTradable)
    assertNil(Item.FromSlot(INVSLOT_NECK))

    local cloak = Item.FromBagSlot(0, 2)
    assertEquals(Sim.GetLink(Sim.CLOAK), cloak.link)
    assertFalse(cloak.isEquipped)
    assertTableEquals({ 0, 2 }, cloak.position)
    assertNil(Item.FromBagSlot(0, 3))
end)

test("reads item data from the tooltip", function()
    local lines = {
        { ITEM_CLASSES_ALLOWED:format("Paladin, Warrior"), "classes", { "Paladin", "Warrior" } },
        { ITEM_LEVEL:format(600), "realLevel", 600 },
        { ITEM_MIN_LEVEL:format(80), "realMinLevel", 80 },
        { ITEM_REQ_SPECIALIZATION:format("Holy"), "spec", "Holy" },
        { TRANSMOGRIFY_TOOLTIP_APPEARANCE_KNOWN, "isTransmogKnown", true },
        { TRANSMOGRIFY_TOOLTIP_APPEARANCE_UNKNOWN, "isTransmogKnown", false },
        { TRANSMOGRIFY_TOOLTIP_ITEM_UNKNOWN_APPEARANCE_KNOWN, "isTransmogKnown", true },
        { TRANSMOGRIFY_TOOLTIP_ITEM_UNKNOWN_APPEARANCE_KNOWN, "isTransmogSourceKnown", false },
        { ITEM_BIND_TO_BNETACCOUNT, "isAccountbound", true },
    }
    for _, case in ipairs(lines) do
        local line, attr, expected = unpack(case, 1, 3)
        Sim.Replace(Util, "ScanTooltip", function(fn, _, _, ...) return fn(2, line, 2, ...) end)
        local item = Item.FromLink(Sim.GetLink(Sim.HELM)):GetBasicInfo()
        item.isTradable = true
        local val = item:GetFullInfo()[attr]
        if type(expected) == "table" then assertTableEquals(expected, val) else assertEquals(expected, val or false) end
    end
end)

test("knows gear tokens", function()
    local link = "|cnIQ4:|Hitem:%d::::::::80:70|h[Token]|h|r"
    local omni, head = link:format(OMNI_TOKEN), link:format(HEAD_TOKEN)
    assertTrue(Item.IsGearToken(omni) and Item.IsOmniToken(omni))
    assertFalse(Item.IsArmorToken(omni))
    assertTableEquals(Item.OMNI_TOKENS[OMNI_TOKEN], Item.GetGearTokenEquipLoc(omni))
    assertTrue(Item.IsGearToken(head) and Item.IsArmorToken(head))
    assertEquals(Item.TYPE_HEAD, Item.GetInfo(head, "equipLoc"))
    assertTrue(Item.GetInfo(head, "isEquippable"))
    assertFalse(Item.IsGearToken(Sim.GetLink(Sim.HELM)))
end)

test("knows special kinds of items", function()
    assertTrue(New(Sim.HAMMER):IsWeapon())
    assertFalse(New(Sim.HELM):IsWeapon())
    assertTrue(Fake({ equipLoc = Item.TYPE_RANGED }):IsRangedWeapon())
    assertTrue(Fake({ quality = 5, expacId = Item.EXPAC_LEGION }):IsLegendary())
    assertFalse(Fake({ quality = 5, expacId = 10 }):IsLegendary())
    assertTrue(Fake({ quality = 6, expacId = Item.EXPAC_LEGION }):IsArtifact())
    assertTrue(Fake({ expacId = Item.EXPAC_BFA, equipLoc = Item.TYPE_HEAD }):IsAzeriteGear())
    assertTrue(Fake({ subType = "Artifact Relic" }):IsRelic())
    assertTrue(Fake({ expacId = Item.EXPAC_SL, subType = "Context Token" }):IsWeaponToken())
    assertTrue(Fake({ classId = Enum.ItemClass.Miscellaneous, subClassId = Enum.ItemMiscellaneousSubclass.CompanionPet }):IsPet())
    assertTrue(Fake({ itemType = "battlepet" }):IsPet())
    assertFalse(New(Sim.HELM):IsPet())
end)

-------------------------------------------------------
--                     Locations                     --
-------------------------------------------------------

test("compares equipment locations", function()
    local I = Item
    for _, case in ipairs({
        { I.TYPE_HEAD, I.TYPE_HEAD, true },
        { I.TYPE_HEAD, I.TYPE_NECK, false },
        { I.TYPE_CHEST, I.TYPE_ROBE, true },
        { I.TYPE_WEAPON, I.TYPE_HEAD, false },
        { I.TYPE_WEAPON, I.TYPE_2HWEAPON, true },
        { I.TYPE_WEAPONMAINHAND, I.TYPE_WEAPONOFFHAND, false },
        { I.TYPE_HOLDABLE, I.TYPE_WEAPONMAINHAND, false },
        { I.TYPE_RANGED, I.TYPE_WEAPON, false },
        { "", "", true },
        { "", I.TYPE_HEAD, false },
    }) do
        assertEquals(case[3], not not I.IsSameLocation(case[1], case[2]))
        assertEquals(case[3], not not I.IsSameLocation(case[2], case[1]))
    end
    assertTrue(I.IsSameLocation(I.TYPE_WEAPONMAINHAND, I.TYPE_WEAPONOFFHAND, true))
    assertTrue(I.IsSameLocation({ I.TYPE_HEAD }, { I.TYPE_HEAD }))
    assertFalse(I.IsSameLocation({ I.TYPE_HEAD }, I.TYPE_HEAD))
    assertTrue(I.IsSameLocation(Sim.GetLink(Sim.HELM), I.TYPE_HEAD))
end)

test("finds the player's items for a location", function()
    SetItems({ [INVSLOT_HEAD] = Sim.HELM, [INVSLOT_FINGER1] = Sim.RING }, { Sim.CLOTH_HELM, Sim.HEARTHSTONE, Sim.CLOAK })
    assertTableEquals({ Sim.GetLink(Sim.HELM), Sim.GetLink(Sim.CLOTH_HELM) }, Item.GetOwnedForLocation(Item.TYPE_HEAD))
    assertTableEquals({ Sim.GetLink(Sim.RING) }, Item.GetOwnedForLocation(New(Sim.RING)))
    assertCount(0, Item.GetOwnedForLocation(Item.TYPE_NECK))

    local token = Fake({ id = OMNI_TOKEN, equipLoc = { Item.TYPE_HEAD, Item.TYPE_CHEST } })
    assertCount(2, Item.GetOwnedForLocation(token))
end)

test("counts the slots for a location", function()
    assertEquals(1, New(Sim.HELM):GetSlotCountForLocation())
    assertEquals(2, New(Sim.RING):GetSlotCountForLocation())
    assertEquals(0, Item.FromLink(Sim.GetLink(Sim.HEARTHSTONE)):GetSlotCountForLocation())
    -- Paladins can't use two weapons, but rogues can
    local weapon = Fake({ equipLoc = Item.TYPE_WEAPON })
    assertEquals(1, weapon:GetSlotCountForLocation("player"))
    Sim.Return(Unit, "ClassId", Unit.ROGUE)
    assertEquals(2, weapon:GetSlotCountForLocation("player"))
end)

test("scales the item level threshold", function()
    local f = PLR.db.profile.filter
    f.ilvlThreshold, f.ilvlThresholdTrinkets, f.ilvlThresholdRings = 30, true, false
    Sim.Return(Util, "IsLegacyRun", false)
    Sim.Return("GetMaxPlayerLevel", 90)
    Sim.Return("UnitLevel", 90)
    local helm, ring, trinket = New(Sim.HELM), New(Sim.RING), New(Sim.TRINKET)
    assertEquals(30, helm:GetThresholdForLocation("player"))
    assertEquals(60, trinket:GetThresholdForLocation("player"))
    assertEquals(30, ring:GetThresholdForLocation("player"))
    f.ilvlThresholdRings = true
    assertEquals(60, ring:GetThresholdForLocation("player"))

    -- The options only apply to what the player wants
    assertEquals(Item.ILVL_THRESHOLD, helm:GetThresholdForLocation("player", true))
    assertEquals(Item.ILVL_THRESHOLD, helm:GetThresholdForLocation("Thrynn"))
    assertEquals(2 * Item.ILVL_THRESHOLD, trinket:GetThresholdForLocation("Thrynn"))

    Sim.Return("UnitLevel", 45)
    assertEquals(15, helm:GetThresholdForLocation("player"))
    Sim.Return(Util, "IsLegacyRun", true)
    assertEquals(-1, helm:GetThresholdForLocation("player"))
end)

test("compares against the lowest equipped item that would be replaced", function()
    SetItems({ [INVSLOT_HEAD] = Sim.HELM, [INVSLOT_FINGER1] = Sim.RING, [INVSLOT_FINGER2] = 221136 }, { Sim.CLOTH_HELM })
    SetLevels({ [Sim.HELM] = 500, [Sim.CLOTH_HELM] = 550, [Sim.RING] = 520, [221136] = 510 })
    assertEquals(550, New(Sim.HELM):GetLevelForLocation("player"))
    assertEquals(510, New(Sim.RING):GetLevelForLocation("player"))
    assertEquals(0, New(Sim.CLOAK):GetLevelForLocation("player"))
    -- Tokens can replace the worst piece
    local token = Fake({ id = OMNI_TOKEN, equipLoc = { Item.TYPE_HEAD, Item.TYPE_FINGER } })
    assertEquals(510, token:GetLevelForLocation("player"))
end)

test("compares against the inspected items of other players", function()
    Sim.JoinGroup()
    Sim.Replace(PLR.Inspect.cache, "Thrynn", { levels = { [Item.TYPE_HEAD] = 480 }, links = { [INVSLOT_HEAD] = "link" }, time = 0 })
    assertEquals(480, New(Sim.HELM):GetLevelForLocation("Thrynn"))
    assertEquals(0, New(Sim.CLOAK):GetLevelForLocation("Thrynn"))
    assertTableEquals({ "link" }, New(Sim.HELM):GetEquippedForLocation("Thrynn"))
end)

test("finds the equipped items for a location", function()
    SetItems({ [INVSLOT_FINGER1] = Sim.RING, [INVSLOT_FINGER2] = 221136 }, {})
    assertTableEquals({ Sim.GetLink(Sim.RING), Sim.GetLink(221136) }, New(Sim.RING):GetEquippedForLocation())
end)

test("compares off-hands against the best off-hand", function()
    -- A one-handed weapon of level 500 and an off-hand of level 600
    Sim.Replace(Item, "GetOwnedForLocation", function()
        return { Fake({ equipLoc = Item.TYPE_WEAPON, maxLevel = 500 }), Fake({ equipLoc = Item.TYPE_HOLDABLE, maxLevel = 600 }) }
    end)
    Sim.Return(Item, "HasSufficientCharacterLevel", true)
    Sim.Return(Item, "IsUseful", true)
    Item.UpdatePlayerCacheWeapons()
    assertEquals(600, Item.GetPlayerCache(Item.TYPE_HOLDABLE, 1).ilvl)
    assertEquals(600, Item.GetPlayerCache(Item.TYPE_WEAPONOFFHAND, 1).ilvl)
    assertEquals(500, Item.GetPlayerCache(Item.TYPE_WEAPONMAINHAND, 1).ilvl)
    assertEquals(500, Item.GetPlayerCache(Item.TYPE_2HWEAPON, 3).ilvl)
end)

test("refreshes the cached levels of the player after a while", function()
    Item.SetPlayerCache(Item.TYPE_RANGEDRIGHT, 2, { ilvl = 5, time = GetTime() })
    local cache = Item.GetPlayerCache(Item.TYPE_RANGED, 2)
    assertEquals(5, cache.ilvl)
    assertTrue(Item.IsPlayerCacheValid(cache))
    cache.time = GetTime() - PLR.Inspect.REFRESH
    assertFalse(Item.IsPlayerCacheValid(cache))
    assertFalse(Item.IsPlayerCacheValid({}))
end)

-------------------------------------------------------
--                    Who can use it                 --
-------------------------------------------------------

test("knows who can equip an item", function()
    Sim.JoinGroup()
    for _, case in ipairs({
        -- Item, Paladin, Warrior, Hunter, Mage
        { Sim.HELM, true, true, false, false },
        { Sim.CLOTH_HELM, false, false, false, true },
        { Sim.LEATHER_HELM, false, false, false, false },
        { Sim.CLOAK, true, true, true, true },
        { Sim.RING, true, true, true, true },
        { Sim.WARGLAIVE, false, false, false, false },
    }) do
        for i, unit in ipairs({ "player", "Kazzara", "Sylvanas", "Jaina" }) do
            assertEquals(case[i + 1], New(case[1]):CanBeEquipped(unit))
        end
    end
    assertFalse(Item.FromLink(Sim.GetLink(Sim.HEARTHSTONE)):CanBeEquipped())
end)

test("respects class and spec restrictions", function()
    assertFalse(New(Sim.CLOAK, nil, { classes = { "Mage" } }):CanBeEquipped())
    assertTrue(New(Sim.CLOAK, nil, { classes = { (UnitClass("player")), "Mage" } }):CanBeEquipped())
    local item = New(Sim.CLOAK, nil, { spec = "Protection" })
    Sim.Replace(C_SpecializationInfo, "GetSpecializationInfo", function(i) return i, ({ "Holy", "Protection", "Retribution" })[i] end)
    assertFalse(item:CanBeEquipped("player", 1))
    assertTrue(item:CanBeEquipped("player", 2))
    assertTrue(item:CanBeEquipped("player", { 1, 2 }))
end)

test("respects primary attributes", function()
    Sim.JoinGroup()
    local int, agi = { [LE_UNIT_STAT_INTELLECT] = 5 }, { [LE_UNIT_STAT_AGILITY] = 5 }
    assertTrue(New(Sim.CLOAK):HasMatchingAttributes())
    assertTrue(New(Sim.CLOAK, nil, { attributes = int }):HasMatchingAttributes("player", 1))
    assertFalse(New(Sim.CLOAK, nil, { attributes = int }):HasMatchingAttributes("player", 2))
    assertTrue(New(Sim.CLOAK, nil, { attributes = int }):HasMatchingAttributes("Jaina"))
    assertFalse(New(Sim.CLOAK, nil, { attributes = agi }):HasMatchingAttributes("Jaina"))
end)

test("only recommends trinkets for matching specs", function()
    Sim.JoinGroup()
    local trinket = New(Sim.TRINKET)
    local function SetCategory(cat) Sim.Replace(Item.TRINKETS, Sim.TRINKET, cat) end
    SetCategory(nil)
    assertTrue(trinket:IsUseful())
    SetCategory(Item.TRINKET_HEAL + Item.TRINKET_INT)
    assertTrue(trinket:IsUseful("player", 1))
    assertFalse(trinket:IsUseful("player", 2))
    assertFalse(trinket:IsUseful("Jaina"))
    SetCategory(Item.TRINKET_TANK)
    assertTrue(trinket:IsUseful("player", { 2, 3 }))
    assertTrue(trinket:IsUseful("Kazzara"))
    assertFalse(trinket:IsUseful("Sylvanas"))
end)

test("only recommends weapons that fit the spec", function()
    local weapon = New(Sim.HAMMER, nil, { equipLoc = Item.TYPE_2HWEAPON })
    assertFalse(weapon:IsUseful("player", 2))
    assertTrue(weapon:IsUseful("player", 3))
    assertTrue(weapon:IsUseful("player"))
end)

test("checks the item quality", function()
    local f = PLR.db.profile.filter
    Sim.Return(Util, "IsLegacyRun", false)
    local function Check(quality, isLootEvent) return not not Item.HasSufficientQuality(Fake({ link = Sim.GetLink(Sim.HELM), quality = quality }), isLootEvent) end

    f.transmog = false
    assertTrue(Check(3))
    assertFalse(Check(2))
    assertTrue(Check(1, true))
    assertFalse(Check(0, true))
    assertFalse(Check(5))
    f.transmog = true
    assertTrue(Check(1))
    f.transmog = false
    Sim.Return("IsInRaid", true)
    assertFalse(Check(3))
    assertTrue(Check(4))
    Sim.Return(Util, "IsLegacyRun", true)
    assertTrue(Check(1))
end)

test("checks the item and character level", function()
    Sim.Return(Util, "IsLegacyRun", false)
    Sim.Return("GetMaxPlayerLevel", 90)
    Sim.Return("UnitLevel", 90)
    PLR.db.profile.filter.ilvlThreshold = 10
    Sim.Return(Item, "GetLevelForLocation", 500)
    assertTrue(Fake({ equipLoc = Item.TYPE_HEAD, realLevel = 490 }):HasSufficientLevel())
    assertFalse(Fake({ equipLoc = Item.TYPE_HEAD, realLevel = 489 }):HasSufficientLevel())

    -- One matching slot is enough for tokens
    Sim.Replace(Item, "GetLevelForLocation", function(_, _, loc) return loc == Item.TYPE_HEAD and 400 or 500 end)
    local token = Fake({ equipLoc = { Item.TYPE_CHEST, Item.TYPE_HEAD }, realLevel = 400 })
    assertTrue(token:HasSufficientLevel())
    token.realLevel = 300
    assertFalse(token:HasSufficientLevel())

    PLR.db.profile.filter.lvlThreshold = 5
    Sim.Return("UnitLevel", 75)
    assertTrue(Fake({ realMinLevel = 80 }):HasSufficientCharacterLevel())
    assertFalse(Fake({ realMinLevel = 81 }):HasSufficientCharacterLevel())
    assertTrue(Fake({ realMinLevel = 85 }):HasSufficientCharacterLevel("player", true))
    PLR.db.profile.filter.lvlThreshold = -1
    assertTrue(Fake({ realMinLevel = 90 }):HasSufficientCharacterLevel())
end)

test("asks Pawn about upgrades", function()
    local item = New(Sim.CLOAK)
    assertNil(item:IsPawnUpgrade("player"))

    Sim.Return(C_AddOns, "IsAddOnLoaded", true)
    Sim.Return("PawnGetItemData", {})
    Sim.Return("PawnIsItemAnUpgrade", { { ScaleName = "Tank" } })
    Sim.Replace("PawnCommon", { Scales = { Tank = { specID = 2 } } })
    assertTrue(item:IsPawnUpgrade("player"))
    assertTrue(item:IsPawnUpgrade("player", { 2 }))
    assertFalse(item:IsPawnUpgrade("player", { 1 }))
    Sim.Return("PawnIsItemAnUpgrade", nil)
    assertFalse(item:IsPawnUpgrade("player"))
    assertNil(item:IsPawnUpgrade("Thrynn"))
end)

test("only counts selected specs when looking for upgrades", function()
    Sim.Return(Item, "HasSufficientLevel", true)
    Sim.Return(Item, "HasSufficientCharacterLevel", true)
    Sim.Replace(Item.TRINKETS, Sim.TRINKET, Item.TRINKET_HEAL)
    local trinket = New(Sim.TRINKET)
    SetSpecs(1)
    assertTrue(trinket:IsUpgrade("player"))
    SetSpecs(2)
    assertFalse(trinket:IsUpgrade("player"))
    PLR.db.profile.filter.enabled = false
    assertTrue(trinket:IsUpgrade("player"))
    Sim.Return(Item, "HasSufficientLevel", false)
    assertFalse(trinket:IsUpgrade("player"))
end)

test("looks for missing collectibles", function()
    local f = PLR.db.profile.filter
    Sim.Return(Item, "IsTransmogable", true)
    f.enabled, f.transmog, f.transmogItem = true, true, false
    assertTrue(Fake({ isTransmogKnown = false }):IsCollectibleMissing("player"))
    assertFalse(Fake({ isTransmogKnown = true, isTransmogSourceKnown = false }):IsCollectibleMissing("player"))
    f.transmogItem = true
    assertTrue(Fake({ isTransmogKnown = true, isTransmogSourceKnown = false }):IsCollectibleMissing("player"))
    f.transmog = false
    assertFalse(Fake({ isTransmogKnown = false }):IsCollectibleMissing("player"))

    f.pets = true
    assertTrue(Fake({ itemType = "battlepet", isPetKnown = false }):IsCollectibleMissing("player"))
    assertFalse(Fake({ itemType = "battlepet", isPetKnown = true }):IsCollectibleMissing("player"))
    f.pets = false
    assertFalse(Fake({ itemType = "battlepet", isPetKnown = false }):IsCollectibleMissing("player"))
end)

test("lists who could use an item", function()
    Sim.JoinGroup()
    Sim.Return(Item, "IsCollectibleMissing", false)
    Sim.Replace(Item, "IsUpgrade", function(_, unit) return unit ~= "Thrynn" end)
    local item = New(Sim.HELM, "player", { isSoulbound = true })
    assertTrue(item:GetEligible("Kazzara"))
    assertFalse(item:GetEligible("Thrynn"))
    assertNotNil(item:GetEligible("Thrynn"))
    assertNil(item:GetEligible("Jaina"))
    assertNil(item.eligible)

    assertTableEquals({ Uther = true, Thrynn = false, Kazzara = true }, item:GetEligible())
    assertEquals(3, item:GetNumEligible())
    assertEquals(2, item:GetNumEligible(true))
    assertEquals(1, item:GetNumEligible(true, true))

    item:SetEligible("Jaina")
    assertTrue(item:GetEligible("Jaina"))
    item:SetEligible("Jaina", false)
    assertFalse(item:GetEligible("Jaina"))
end)

-------------------------------------------------------
--                     Decisions                     --
-------------------------------------------------------

test("decides whether to look at a looted item", function()
    local helm = Sim.GetLink(Sim.HELM)
    assertTrue(Item.ShouldBeChecked(helm, "Thrynn"))
    assertFalse(Item.ShouldBeChecked(nil, "Thrynn"))
    assertFalse(Item.ShouldBeChecked(helm, nil))
    assertFalse(Item.ShouldBeChecked("|cnIQ0:|Hitem:1|h[a]|h|r", "Thrynn"))
    PLR.db.profile.dontShare = true
    assertFalse(Item.ShouldBeChecked(helm, "Thrynn"))
    assertTrue(Item.ShouldBeChecked(helm, "player"))
end)

test("decides whether to bid on or roll for an item", function()
    local item = New(Sim.HELM, "player")
    item.eligible = { Uther = true }
    assertTrue(item:ShouldBeBidOn())
    assertFalse(item:ShouldBeRolledFor())
    item.eligible = { Uther = false, Thrynn = true }
    assertFalse(item:ShouldBeBidOn())
    assertTrue(item:ShouldBeRolledFor())
    PLR.db.profile.filter.enabled = false
    assertTrue(item:ShouldBeBidOn())
    item.eligible = { Thrynn = true }
    assertFalse(item:ShouldBeBidOn())

    PLR.db.profile.dontShare = true
    item.eligible = { Uther = true, Thrynn = true }
    assertFalse(item:ShouldBeBidOn())
    assertFalse(item:ShouldBeRolledFor())
    PLR.db.profile.dontShare = false
    item.isTradable = false
    assertFalse(item:ShouldBeRolledFor())
end)

-------------------------------------------------------
--                 Loading and position              --
-------------------------------------------------------

test("waits until item data is loaded", function()
    local item, args = Item.FromLink(Sim.GetLink(Sim.HELM))
    local loaded = false
    Sim.Replace(Item, "IsLoaded", function() return loaded end)
    item:OnLoaded(function(...) args = { ... } end, 1, 2)
    Sim.Tick(5)
    assertNil(args)
    loaded = true
    Sim.Tick(5)
    assertTableEquals({ 1, 2 }, args)
end)

test("waits until the player's item is in the bags", function()
    local bags, called = {}, 0
    SetItems({}, bags)
    Sim.Return(Item, "IsTradable", true)
    local item = Item.FromLink(Sim.GetLink(Sim.HELM), "player")
    item:OnFullyLoaded(function() called = called + 1 end)
    Sim.Tick(5)
    assertEquals(0, called)
    assertCount(1, Item.queue)
    bags[2] = Sim.HELM
    Sim.Tick(5)
    assertEquals(1, called)
    assertCount(0, Item.queue)
end)

test("finds the position of an item", function()
    SetItems({ [INVSLOT_HEAD] = Sim.HELM }, { Sim.CLOAK, Sim.CLOAK, Sim.RING })
    -- The second cloak can be traded
    Sim.Replace(Item, "IsTradable", function(_, slot) return slot == 2 end)
    local bag, slot, isTradable = Item.FromLink(Sim.GetLink(Sim.CLOAK), "player"):GetPosition()
    assertEquals(0, bag)
    assertEquals(2, slot)
    assertTrue(isTradable)
    bag, slot, isTradable = Item.FromLink(Sim.GetLink(Sim.RING), "player"):GetPosition()
    assertEquals(3, slot)
    assertFalse(isTradable)
    bag, slot = Item.FromLink(Sim.GetLink(Sim.HELM), "player"):GetPosition()
    assertEquals(INVSLOT_HEAD, bag)
    assertNil(slot)
    assertNil(Item.FromLink(Sim.GetLink(Sim.HAMMER), "player"):GetPosition())
    assertNil(Item.FromLink(Sim.GetLink(Sim.CLOAK), "Thrynn"):GetPosition())
end)

test("reads from the tooltip whether a bag item can be traded", function()
    local lines
    Sim.Replace(Util, "ScanTooltip", function(fn) for i, line in ipairs(lines) do fn(i, line, #lines) end end)
    for _, case in ipairs({
        { {}, true, false, false },
        { { ITEM_SOULBOUND }, false, true, false },
        { { ITEM_SOULBOUND, BIND_TRADE_TIME_REMAINING:format("2 hours") }, true, true, true },
    }) do
        lines = case[1]
        local isTradable, isSoulbound, bindTimeout = Item.IsTradable(0, 1)
        assertEquals(case[2], not not isTradable)
        assertEquals(case[3], not not isSoulbound)
        assertEquals(case[4], not not bindTimeout)
    end
    assertNil(Item.IsTradable(0, 0))
end)

test("estimates whether other players can trade an item", function()
    Sim.JoinGroup()
    Sim.Return(Item, "GetThresholdForLocation", 15)
    local item = Fake({ owner = "Thrynn", isOwner = false, isTradable = nil, level = 500 })
    item.isTradable = nil
    for level, expected in pairs({ [0] = true, [484] = false, [485] = true, [600] = true }) do
        Sim.Return(Item, "GetLevelForLocation", level)
        assertEquals(expected, (item:IsTradable()))
    end
    assertFalse((Fake({ isTradable = false }):IsTradable()))
end)
