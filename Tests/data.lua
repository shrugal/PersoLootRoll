local Item, Unit, Util = PLR.Item, PLR.Unit, PLR.Util

test("describes every spec of every class", function()
    for classId = 1, 13 do
        local class = Item.CLASSES[classId]
        assertNotNil(class)
        assertEquals(C_SpecializationInfo.GetNumSpecializationsForClassID(classId), #class.specs)
        assertTrue(#class.armor > 0 and #class.weapons > 0)
        for _, spec in ipairs(class.specs) do
            assertContains({ Item.ROLE_HEAL, Item.ROLE_TANK, Item.ROLE_MELEE, Item.ROLE_RANGED }, spec.role)
            assertContains(Item.ATTRIBUTES, spec.attribute)
        end
    end
end)

test("lists every spec once", function()
    assertCount(#Unit.SPECS, tInvert(Unit.SPECS))
    local n = 0
    for _, class in pairs(Item.CLASSES) do n = n + #class.specs end
    assertEquals(n, #Unit.SPECS)
end)

test("only lists trinkets with valid categories", function()
    local all = bit.bor(Item.MASK_ATTR, Item.MASK_ROLE)
    for id, cat in pairs(Item.TRINKETS) do
        assertTrue(type(id) == "number" and cat > 0 and bit.band(cat, all) == cat)
    end
end)

test("only lists gear tokens with known slots", function()
    for _, loc in pairs(Item.GEAR_TOKENS) do assertNotNil(Item.SLOTS[loc]) end
    for id, locs in pairs(Item.OMNI_TOKENS) do
        assertNil(Item.GEAR_TOKENS[id])
        for _, loc in ipairs(locs) do assertNotNil(Item.SLOTS[loc]) end
    end
end)

test("knows the expansion of instances", function()
    assertEquals(4, Util.INSTANCES[63])
    for _, tier in pairs(Util.INSTANCES) do assertTrue(tier >= 1 and tier <= EJ_GetNumTiers()) end
end)

test("exports the instance list", function()
    Sim.Return("EJ_GetNumTiers", 3)
    Sim.Spy("EJ_SelectTier")
    Sim.Replace("EJ_GetInstanceByIndex", function(i, isRaid)
        if i == 1 then return isRaid and 1200 or 63, isRaid and "Raid" or "Dungeon" end
    end)
    local windows = Sim.Spy(PLR.GUI, "ShowExportWindow")
    Util.ExportInstances()
    assertEquals("Self.INSTANCES = {\n    [0063] = 2,  -- Dungeon\n    [1200] = 2,  -- Raid\n}", windows[1][2])
end)

test("exports the trinket list", function()
    Sim.Replace(Item, "TRINKETS", { [212449] = 20, [11810] = 132 })
    Sim.Return(C_Item, "GetItemInfo", "Name")
    local windows = Sim.Spy(PLR.GUI, "ShowExportWindow")
    Item.ExportTrinkets(true)
    assertEquals("Self.TRINKETS = {\n    [011810] = 132, -- Name\n    [212449] = 20,  -- Name\n}", windows[1][2])
end)

test("categorizes trinkets by the specs that can loot them", function()
    Sim.Replace(Item, "TRINKETS", {})
    for _, key in ipairs({ "EJ_SelectTier", "EJ_SelectInstance", "EJ_SetDifficulty" }) do Sim.Spy(key) end
    Sim.Spy(C_EncounterJournal, "SetSlotFilter")

    -- 1 drops for everyone, 2 for strength users, 3 for casters and 4 for healers
    local class
    Sim.Replace("EJ_SetLootFilter", function(id, spec) class = id .. " " .. spec end)
    local loot = {
        [Unit.WARRIOR .. " 71"] = { 1, 2 }, [Unit.WARRIOR .. " 73"] = { 1, 2 }, [Unit.ROGUE .. " 259"] = { 1 },
        [Unit.HUNTER .. " 254"] = { 1 }, [Unit.MAGE .. " 62"] = { 1, 3 }, [Unit.PRIEST .. " 257"] = { 1, 3, 4 }
    }
    Sim.Replace("EJ_GetNumLoot", function() return #loot[class] end)
    Sim.Replace(C_EncounterJournal, "GetLootInfoByIndex", function(i) return { itemID = loot[class][i] } end)

    Item.UpdateInstanceTrinkets(1, 63, 1, 0.5)
    assertNil(next(Item.TRINKETS))
    Item.UpdateInstanceTrinkets(1, 63, 1, 1)
    assertNil(Item.TRINKETS[1])
    assertEquals(Item.TRINKET_STR + Item.TRINKET_TANK + Item.TRINKET_MELEE, Item.TRINKETS[2])
    assertEquals(Item.TRINKET_INT + Item.TRINKET_HEAL + Item.TRINKET_RANGED, Item.TRINKETS[3])
    assertEquals(Item.TRINKET_INT + Item.TRINKET_HEAL, Item.TRINKETS[4])
end)
