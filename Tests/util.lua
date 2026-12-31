local Util, Item = PLR.Util, PLR.Item

-------------------------------------------------------
--                       Counter                     --
-------------------------------------------------------

test("Counter: assigns increasing indices", function()
    local counter = Util.Counter.New()
    assertEquals(0, counter.count)
    assertEquals(1, counter.nextIndex)
    assertEquals(1, counter.Add("a"))
    assertEquals(2, counter.Add("b"))
    assertEquals("a", counter[1])
    assertEquals("b", counter[2])
    assertEquals(3, counter.nextIndex)
end)

test("Counter: does not reuse the index of a removed entry", function()
    local counter = Util.Counter.New()
    counter.Add("a")
    counter[1] = nil
    assertNil(counter[1])
    assertEquals(2, counter.Add("b"))
end)

test("Counter: continues after an index that was set directly", function()
    local counter = Util.Counter.New()
    counter[5] = "a"
    assertEquals(6, counter.Add("b"))
end)

-------------------------------------------------------
--                      Registrar                    --
-------------------------------------------------------

---@param registrar Registrar
---@return string
local function Keys(registrar)
    local keys = {}
    for _, entry in registrar:Iter() do tinsert(keys, entry.key) end
    return table.concat(keys, " ")
end

local function NewList()
    local list
    list = Util.Registrar.New("SIM_LIST", "key", function(_, value, before)
        return { value = value }, before and select(2, list:Get(before))
    end)
    list:Add("a", 1)
    list:Add("b", 2)
    list:Add("c", 3)
    return list
end

test("Registrar: keeps entries in a hash", function()
    local registrar = Util.Registrar.New("SIM_HASH")
    registrar:Set("a", 1)
    registrar:Set("b", 2)
    registrar:Set("a", 3)
    assertEquals(3, registrar:Get("a"))
    assertCount(2, registrar:Keys())
    registrar:Remove("a", "b")
    assertNil(registrar:Get("a"))
    assertNil(registrar:Get("b"))
end)

test("Registrar: keeps entries in a list", function()
    local list = NewList()
    assertEquals("a b c", Keys(list))
    assertEquals("a b c", table.concat(list:Keys(), " "))

    local entry, i = list:Get("b")
    assertEquals(2, entry.value)
    assertEquals(2, i)

    list:Add("d", 4, "b")
    assertEquals("a d b c", Keys(list))
    list:Remove("a", "b")
    assertEquals("d c", Keys(list))
end)

test("Registrar: replaces an entry in its place", function()
    local list = NewList()
    list:Add("b", 5)
    assertEquals("a b c", Keys(list))
    assertEquals(5, list:Get("b").value)
end)

test("Registrar: moves an entry without losing others", function()
    local list = NewList()
    list:Add("c", 3, "a")
    assertEquals("c a b", Keys(list))
    list:Add("c", 3, "b")
    assertEquals("a c b", Keys(list))
end)

test("Registrar: fires an event for every change", function()
    local events, listener = {}, LibStub("AceEvent-3.0"):Embed({})
    local list = NewList()
    listener:RegisterMessage(list.EVENT_CHANGE, function(_, event, key) tinsert(events, event .. " " .. key) end)

    list:Add("d", 4)
    list:Update("a", "value", 7)
    list:Remove("b")
    list:Remove("unknown")
    listener:UnregisterAllMessages()

    assertEquals(7, list:Get("a").value)
    assertTableEquals({ "PLR_SIM_LIST_SET d", "PLR_SIM_LIST_UPDATE a", "PLR_SIM_LIST_REMOVE b" }, events)
end)

test("Registrar: offers the table functions of LibUtil", function()
    assertEquals(1, NewList():CountWhere("value", 2))
end)

-------------------------------------------------------
--                        LibUtil                    --
-------------------------------------------------------

test("Str: only changes the case in languages that have one", function()
    assertEquals("TEST", Util.Str.UcLang("test", "enUS"))
    assertEquals("test", Util.Str.LcLang("TEST", "enUS"))
    for _, locale in ipairs({ "koKR", "zhCN", "zhTW" }) do
        assertEquals("test", Util.Str.UcLang("test", locale))
        assertEquals("TEST", Util.Str.LcLang("TEST", locale))
    end
end)

-------------------------------------------------------
--                       Groups                      --
-------------------------------------------------------

---Give the player and the first n - 1 other group members the guild "Us", everyone else is in "Them".
local function SetGuild(n)
    local units = { "Uther", "Thrynn", "Kazzara", "Sylvanas", "Jaina" }
    Sim.Replace("GetGuildInfo", function(unit)
        if unit == "player" then unit = "Uther" end
        return tIndexOf(units, unit) <= n and "Us" or "Them", "Member", 4
    end)
end

test("detects guild groups when more than half of the players share a guild", function()
    assertFalse(Util.IsGuildGroup("Us"))

    Sim.JoinGroup()
    SetGuild(3)
    assertEquals("Us", Util.IsGuildGroup("Us"))
    assertEquals("Us", Util.IsGuildGroup())
    assertFalse(Util.IsGuildGroup("Them"))
    assertFalse(Util.IsGuildGroup(""))

    SetGuild(2)
    assertFalse(Util.IsGuildGroup("Us"))
    assertEquals("Them", Util.IsGuildGroup())
end)

test("detects community groups when at least half of the players share a community", function()
    Sim.Return(C_Club, "GetSubscribedClubs", { { clubId = "7", clubType = Enum.ClubType.Character } })
    assertFalse(Util.IsCommunityGroup())

    Sim.JoinGroup()
    local members = { Uther = true, Thrynn = true, Kazzara = true }
    Sim.Replace(PLR.Unit, "CommonClubs", function(unit) return members[unit] and { "7" } or {} end)
    assertEquals("7", Util.IsCommunityGroup())
    assertEquals("7", Util.IsCommunityGroup("7"))
    assertFalse(Util.IsCommunityGroup("8"))

    members.Kazzara = nil
    assertFalse(Util.IsCommunityGroup())
end)

test("lists the ranks of guilds and communities", function()
    local ranks = { "Master", "Officer", "Member" }
    Sim.Replace("GuildControlGetRankName", function(i) return ranks[i] or "" end)
    Sim.Replace(C_Club, "GetClubInfo", function(id)
        return id ~= "0" and { clubType = id == "1" and Enum.ClubType.Guild or Enum.ClubType.Character } or nil
    end)
    assertTableEquals(ranks, Util.GetClubRanks("1"))
    assertEquals("Leader", Util.GetClubRanks("2")[Enum.ClubRoleIdentifier.Leader])
    assertNil(Util.GetClubRanks("0"))
    assertNil(Util.GetClubRanks())
end)

-------------------------------------------------------
--                      Instances                    --
-------------------------------------------------------

---@param type string
---@param difficulty integer
---@param maxPlayers integer?
local function SetInstance(type, difficulty, maxPlayers)
    Sim.Return("IsInInstance", type ~= "none", type)
    Sim.Return("GetInstanceInfo", "Test", type, difficulty, "", maxPlayers or 5)
end

test("reports need before greed in raids, where the game calls it personal loot", function()
    Sim.Return(C_PartyInfo, "GetLootMethod", Enum.LootMethod.Personal)
    SetInstance("party", DifficultyUtil.ID.DungeonHeroic)
    assertEquals(Enum.LootMethod.Personal, Util.GetLootMethod())
    SetInstance("raid", DifficultyUtil.ID.PrimaryRaidHeroic)
    assertEquals(Enum.LootMethod.Needbeforegreed, Util.GetLootMethod())
    Sim.Return(C_PartyInfo, "GetLootMethod", Enum.LootMethod.Group)
    assertEquals(Enum.LootMethod.Group, Util.GetLootMethod())
end)

test("recognizes the kind of dungeon by its difficulty", function()
    local ID = DifficultyUtil.ID
    for difficulty, expected in pairs({
        [ID.DungeonHeroic] = { false, false },
        [ID.DungeonChallenge] = { true, false },
        [ID.DungeonTimewalker] = { false, true },
        [ID.RaidTimewalker] = { false, true },
    }) do
        SetInstance("party", difficulty)
        assertEquals(expected[1], Util.IsMythicPlus())
        assertEquals(expected[2], Util.IsTimewalking())
    end
end)

test("finds the expansion of the current instance", function()
    assertEquals(0, Util.GetInstanceExpansion())

    SetInstance("party", DifficultyUtil.ID.DungeonHeroic)
    Sim.Return(C_Map, "GetBestMapForUnit", 1)
    Sim.Return("EJ_GetInstanceForMap", 63)
    assertEquals(4, Util.GetInstanceExpansion())
    Sim.Return("EJ_GetInstanceForMap", 0)
    assertEquals(0, Util.GetInstanceExpansion())
    Sim.Return(C_Map, "GetBestMapForUnit", nil)
    assertEquals(0, Util.GetInstanceExpansion())

    -- Old dungeons are current content in Mythic+
    SetInstance("party", DifficultyUtil.ID.DungeonChallenge)
    assertEquals(GetMaximumExpansionLevel(), Util.GetInstanceExpansion())
end)

test("detects legacy runs of players who outlevel the instance", function()
    Sim.Return("GetExpansionLevel", 11)
    Sim.Return("GetMaximumExpansionLevel", 11)
    Sim.Return("GetMaxPlayerLevel", 90)
    Sim.Return("UnitLevel", 90)

    Sim.Return(Util, "GetInstanceExpansion", 4)
    assertTrue(Util.IsLegacyRun())
    Sim.Return(Util, "GetInstanceExpansion", 12)
    assertFalse(Util.IsLegacyRun())
    Sim.Return(Util, "GetInstanceExpansion", 0)
    assertFalse(Util.IsLegacyRun())

    Sim.Return(Util, "GetInstanceExpansion", 4)
    Sim.Return("UnitLevel", 80)
    assertFalse(Util.IsLegacyRun())
end)

test("estimates the number of dropped items", function()
    local ID = DifficultyUtil.ID
    Sim.Return(C_Loot, "IsLegacyLootModeEnabled", false)

    SetInstance("party", ID.DungeonHeroic)
    Sim.Return("GetNumGroupMembers", 5)
    assertEquals(1, Util.GetNumDroppedItems())

    SetInstance("raid", ID.PrimaryRaidNormal, 30)
    Sim.Return("GetNumGroupMembers", 23)
    assertEquals(5, Util.GetNumDroppedItems())

    SetInstance("raid", ID.PrimaryRaidMythic, 20)
    assertEquals(4, Util.GetNumDroppedItems())

    -- Legacy loot drops as if the raid was full, flexible raids count as 20 players or more
    Sim.Return(C_Loot, "IsLegacyLootModeEnabled", true)
    Sim.Return("GetNumGroupMembers", 1)
    SetInstance("raid", ID.PrimaryRaidNormal, 30)
    assertEquals(4, Util.GetNumDroppedItems())
    SetInstance("raid", ID.Raid25Normal, 25)
    assertEquals(5, Util.GetNumDroppedItems())
end)

test("estimates the number of dropped items in Mythic+", function()
    SetInstance("party", DifficultyUtil.ID.DungeonChallenge)
    for _, case in ipairs({ { false, 10, 2 }, { true, 10, 3 }, { true, 15, 3 }, { true, 17, 4 }, { false, 20, 4 } }) do
        Sim.Return(C_ChallengeMode, "GetChallengeCompletionInfo", { onTime = case[1], level = case[2] })
        assertEquals(case[3], Util.GetNumDroppedItems())
    end
end)

-------------------------------------------------------
--                        Items                      --
-------------------------------------------------------

test("finds the bag position of a slot number that is too high for the bag", function()
    Sim.Replace(C_Container, "GetContainerNumSlots", function(bag) return ({ [0] = 20, 30, 10 })[bag] or 0 end)
    local function AssertPosition(bag, slot, ...)
        local actualBag, actualSlot = Util.GetBagPosition(...)
        assertEquals(bag, actualBag)
        assertEquals(slot, actualSlot)
    end
    AssertPosition(0, 20, 0, 20)
    AssertPosition(1, 1, 0, 21)
    AssertPosition(2, 5, 0, 55)
    AssertPosition(nil, nil, 0, 61)
    AssertPosition(nil, nil, -1, 1)
    AssertPosition(nil, nil, NUM_BAG_SLOTS + 1, 1)
end)

test("scans the tooltip of an item below its name", function()
    local lines = {}
    assertNil(Util.ScanTooltip(function(_, line) tinsert(lines, line) end, Sim.GetLink(Sim.HELM)))
    assertContains(lines, "Item Level 571")
    assertFalse(tContains(lines, (C_Item.GetItemInfo(Sim.HELM))))

    -- The first result ends the scan
    local calls = 0
    local found = Util.ScanTooltip(function(_, line, _, text)
        calls = calls + 1
        return line == text or nil
    end, Sim.GetLink(Sim.HELM), nil, "Item Level 571")
    assertTrue(found)
    assertEquals(1, calls)
end)

test("only scans the tooltip of items", function()
    local calls = 0
    Util.ScanTooltip(function() calls = calls + 1 end, "|cff0070dd|Hbattlepet:868:1:3:158:10:12:0000000000000000|h[Pandaren Water Spirit]|h|r")
    assertEquals(0, calls)
end)
