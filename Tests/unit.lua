local Unit = PLR.Unit

local REALM = "Mal'Ganis"

---Put the player on a real realm, with a group member from the same and one from another realm.
local function SetRealms()
    local units = {
        player = { "Uther", nil }, Uther = { "Uther", nil },
        party1 = { "Thrynn", nil }, Thrynn = { "Thrynn", nil },
        party2 = { "Kazzara", "Blackhand" }, ["Kazzara-Blackhand"] = { "Kazzara", "Blackhand" },
    }
    Sim.Return("GetRealmName", REALM)
    local fn = function(unit) if units[unit] then return unpack(units[unit], 1, 2) end end
    Sim.Replace("UnitName", fn)
    Sim.Replace("UnitFullName", fn)
end

-------------------------------------------------------
--                   Realms and names                --
-------------------------------------------------------

test("removes the player's own realm from unit names", function()
    SetRealms()
    assertEquals("Thrynn", (Unit("Thrynn-" .. REALM)))
    assertEquals("Kazzara-Blackhand", (Unit("Kazzara-Blackhand")))
    assertEquals("", (Unit(nil)))
end)

test("handles realm names with dashes and spaces", function()
    SetRealms()
    for realm, normalized in pairs({ ["Azjol-Nerub"] = "AzjolNerub", ["Der Rat von Dalaran"] = "DerRatvonDalaran" }) do
        Sim.Return("GetRealmName", realm)
        assertEquals(normalized, Unit.RealmName())
        assertEquals("Thrynn", (Unit("Thrynn-" .. normalized)))
        assertEquals("Thrynn-" .. normalized, Unit.FullName("Thrynn"))
    end
end)

test("finds the realm of a unit", function()
    SetRealms()
    assertEquals(REALM, Unit.Realm("player"))
    assertEquals(REALM, Unit.Realm("Thrynn"))
    assertEquals("Blackhand", Unit.Realm("party2"))
    assertEquals("Blackhand", Unit.Realm("Unknown-Blackhand"))
    assertNil(Unit.Realm("Unknown"))
    assertNil(Unit.Realm(nil))
end)

test("identifies connected realms", function()
    Sim.Return(LibStub("LibRealmInfo"), "GetCurrentRegion", "EU")
    assertEquals("Aggramar-Hellscream", Unit.ConnectedRealm("Unit-Aggramar"))
    assertEquals(
        "Todeswache-Forscherliga-ZirkeldesCenarius-DerRatvonDalaran-DerMithrilorden-DieNachtwache",
        Unit.ConnectedRealm("Unit-ZirkeldesCenarius")
    )
    assertEquals("Archimonde", Unit.ConnectedRealm("Unit-Archimonde"))
    assertEquals("Abcdefg", Unit.ConnectedRealm("Unit-Abcdefg"))
end)

test("formats unit names", function()
    SetRealms()
    for _, case in ipairs({
        -- Unit, Name, ShortName, FullName, ShortenedName
        { "player", "Uther", "Uther", "Uther-" .. REALM, "Uther" },
        { "party2", "Kazzara-Blackhand", "Kazzara", "Kazzara-Blackhand", "Kazzara (*)" },
        { "Thrynn-" .. REALM, "Thrynn", "Thrynn", "Thrynn-" .. REALM, "Thrynn" },
        -- Players who left the group
        { "Gone", "Gone", "Gone", "Gone-" .. REALM, "Gone" },
        { "Gone-Blackhand", "Gone-Blackhand", "Gone", "Gone-Blackhand", "Gone (*)" },
        -- Tokens of units that don't exist
        { "party4", nil, nil, nil, nil },
        { nil, nil, nil, nil, nil },
    }) do
        assertEquals(case[2], (Unit.Name(case[1])))
        assertEquals(case[3], (Unit.ShortName(case[1])))
        assertEquals(case[4], (Unit.FullName(case[1])))
        assertEquals(case[5], (Unit.ShortenedName(case[1])))
    end
end)

test("colors unit names by class", function()
    Sim.JoinGroup()
    assertEquals("|c" .. RAID_CLASS_COLORS.PALADIN.colorStr .. "Thrynn|r", Unit.ColoredName("Thrynn"))
    assertEquals("|c" .. RAID_CLASS_COLORS.MAGE.colorStr .. "Test|r", Unit.ColoredName("Test", "Jaina"))
    assertEquals("|c" .. RAID_CLASS_COLORS.WARRIOR.colorStr .. "Kazzara|r", Unit.ColoredShortenedName("Kazzara"))
    assertEquals(RAID_CLASS_COLORS.PRIEST, Unit.Color("Unknown"))
end)

-------------------------------------------------------
--                       Social                      --
-------------------------------------------------------

---Uther is an officer of "Us", Thrynn an ordinary member. The guild of Kazzara has the same name on another realm.
local function SetGuilds()
    local guilds = { player = { "Us", "Officer", 1 }, Thrynn = { "Us", "Member", 4 }, Kazzara = { "Us", "Member", 3, "Blackhand" } }
    Sim.Replace("GetGuildInfo", function(unit) if guilds[unit] then return unpack(guilds[unit], 1, 4) end end)
end

test("knows guild members and their ranks", function()
    SetGuilds()
    assertEquals("Us", Unit.GuildName("player"))
    assertEquals("Us-Blackhand", Unit.GuildName("Kazzara"))
    assertNil(Unit.GuildName("Jaina"))
    assertNil(Unit.GuildName(nil))

    assertEquals(4, Unit.GuildRank("Thrynn"))
    assertNil(Unit.GuildRank("Kazzara"))
    assertNil(Unit.GuildRank("Jaina"))
    assertNil(Unit.GuildRank(nil))

    assertTrue(Unit.IsGuildMember("Thrynn"))
    assertFalse(Unit.IsGuildMember("Kazzara"))
    assertFalse(Unit.IsGuildMember("Jaina"))
    assertFalse(Unit.IsGuildMember(nil))
end)

test("does not treat players without a guild as guild members of each other", function()
    Sim.Return("GetGuildInfo", nil)
    assertFalse(Unit.IsGuildMember("Thrynn"))
    assertNil(Unit.GuildRank("Thrynn"))
end)

test("knows friends", function()
    Sim.JoinGroup()
    Sim.Replace(C_FriendList, "IsFriend", function(guid) return guid == UnitGUID("Thrynn") end)
    assertTrue(Unit.IsFriend("Thrynn"))
    assertFalse(Unit.IsFriend("Kazzara"))
    assertFalse(Unit.IsFriend(nil))
end)

test("knows friends outside of the group", function()
    Sim.Return(C_FriendList, "GetNumFriends", 1)
    Sim.Return(C_FriendList, "GetFriendInfoByIndex", { name = "Faraway", guid = "Player-1-1" })
    assertTrue(Unit.IsFriend("Faraway"))
    assertFalse(Unit.IsFriend("Stranger"))
end)

---Thrynn shares community 7 with the player.
local function SetClubs()
    Sim.JoinGroup()
    local members = { { guid = UnitGUID("player"), name = "Uther" }, { guid = UnitGUID("Thrynn"), name = "Thrynn" }, {} }
    Sim.Return(C_Club, "GetSubscribedClubs", {
        { clubId = "6", clubType = Enum.ClubType.Guild },
        { clubId = "7", clubType = Enum.ClubType.Character }
    })
    Sim.Return(C_Club, "GetClubMembers", { 1, 2, 3 })
    Sim.Replace(C_Club, "GetMemberInfo", function(_, id) return members[id] end)
end

test("knows members of the player's communities", function()
    SetClubs()
    assertTrue(Unit.IsClubMember("Thrynn"))
    assertFalse(Unit.IsClubMember("Kazzara"))
    assertFalse(Unit.IsClubMember(nil))
    assertTableEquals({ "7" }, Unit.CommonClubs("Thrynn"))
    assertTableEquals({}, Unit.CommonClubs("Kazzara"))
    assertEquals("Thrynn", Unit.ClubMemberInfo("Thrynn", "7").name)
    assertNil(Unit.ClubMemberInfo("Kazzara", "7"))
end)

test("does not mistake unknown players for community members", function()
    SetClubs()
    -- The third member has no GUID, and neither do players the client doesn't know
    assertNil(UnitGUID("Faraway"))
    assertFalse(Unit.IsClubMember("Faraway"))
    assertTableEquals({}, Unit.CommonClubs("Faraway"))
end)

-------------------------------------------------------
--                       Group                       --
-------------------------------------------------------

test("knows who is in the group", function()
    assertTrue(Unit.InGroup("player"))
    assertFalse(Unit.InGroup("Thrynn"))
    Sim.JoinGroup()
    assertTrue(Unit.InGroup("Thrynn"))
    assertTrue(Unit.InGroup("Uther"))
    assertFalse(Unit.InGroup("player", true))
    assertFalse(Unit.InGroup("Faraway"))
end)

test("knows the ranks in the group", function()
    Sim.JoinGroup()
    local ranks = { 0, 2, 1 }
    Sim.Replace("GetRaidRosterInfo", function(i) return ({ "Uther", "Thrynn", "Kazzara" })[i], ranks[i] end)
    assertEquals("Thrynn", Unit.GroupLeader())
    assertEquals(Unit.GROUP_RANK_LEADER, Unit.GroupRank("Thrynn"))
    assertEquals(Unit.GROUP_RANK_ASSISTANT, Unit.GroupRank("Kazzara"))
    assertEquals(0, Unit.GroupRank("Uther"))
    assertNil(Unit.GroupRank("Faraway"))
end)

-------------------------------------------------------
--                       Other                       --
-------------------------------------------------------

test("compares units", function()
    Sim.JoinGroup()
    assertTrue(Unit.IsUnit("Thrynn", "party1"))
    assertFalse(Unit.IsUnit("Thrynn", "Kazzara"))
    assertFalse(Unit.IsUnit("Thrynn", nil))
    assertTrue(Unit.IsUnit(nil, nil))
    assertTrue(Unit.IsSelf("Uther"))
    assertFalse(Unit.IsSelf("Thrynn"))
    assertFalse(Unit.IsSelf(nil))
end)

test("knows classes and specs", function()
    Sim.JoinGroup()
    assertEquals(Unit.PALADIN, Unit.ClassId("player"))
    assertEquals(Unit.MAGE, Unit.ClassId("Jaina"))
    assertNil(Unit.ClassId(nil))
    assertTableEquals({ "Holy", "Protection", "Retribution" }, Unit.Specs("player"))
    assertContains(Unit.Specs(), "Retribution")
    assertContains(Unit.Specs(), "Frost")
end)

test("knows whom the player is following", function()
    Sim.Return(AutoFollowStatus, "IsShown", true)
    Sim.Return(AutoFollowStatusText, "GetText", AUTOFOLLOWSTART:format("Thrynn"))
    assertTrue(Unit.IsFollowing())
    assertTrue(Unit.IsFollowing("Thrynn"))
    assertFalse(Unit.IsFollowing("Kazzara"))
    Sim.Return(AutoFollowStatus, "IsShown", false)
    assertFalse(Unit.IsFollowing("Thrynn"))
end)

test("knows enchanters", function()
    Sim.Replace("GetProfessionInfo", function(i) return "", 0, 1, 1, 0, 0, i == 2 and 333 or 164 end)
    Sim.Return("GetProfessions", 1, 2)
    assertTrue(Unit.IsEnchanter())
    -- The first profession can be missing
    Sim.Return("GetProfessions", nil, 2)
    assertTrue(Unit.IsEnchanter())
    Sim.Return("GetProfessions", 1, nil)
    assertFalse(Unit.IsEnchanter())
    Sim.Return("GetProfessions", nil, nil)
    assertFalse(Unit.IsEnchanter())
end)
