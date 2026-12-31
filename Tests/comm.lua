local Comm, Locale, Roll, Session, Unit, Util = PLR.Comm, PLR.Locale, PLR.Roll, PLR.Session, PLR.Unit, PLR.Util

---Let the addon use the names of its text lines instead of the lines.
local function UseLineNames()
    Sim.Replace(LibStub("AceLocale-3.0").apps, "PersoLootRoll", setmetatable({}, { __index = function(_, key) return key end }))
end

-------------------------------------------------------
--                     Destination                   --
-------------------------------------------------------

test("prefixes the events of the addon", function()
    assertEquals("PLRCHECK", Comm.GetPrefix("CHECK"))
    assertEquals("ABCDEFG", Comm.GetPrefix("ABCDEFG"))
end)

test("picks the channel for messages", function()
    assertNil((Comm.GetDestination()))
    Sim.JoinGroup()
    assertEquals("PARTY", (Comm.GetDestination()))
    assertEquals("PARTY", (Comm.GetDestination("GROUP")))
    Sim.Return("IsInRaid", true)
    assertEquals("RAID", (Comm.GetDestination()))
    Sim.Return("IsInGroup", true)
    assertEquals("INSTANCE_CHAT", (Comm.GetDestination()))

    for _, type in ipairs(Comm.TYPES) do
        if type ~= "GROUP" then assertEquals(type, (Comm.GetDestination(type))) end
    end
    local channel, unit = Comm.GetDestination("party1")
    assertEquals("WHISPER", channel)
    assertEquals("Thrynn", unit)
end)

-------------------------------------------------------
--                        Chat                       --
-------------------------------------------------------

test("only starts chatting if the options allow it", function()
    Sim.StartDungeon()
    UseLineNames()
    local c = PLR.db.profile.messages
    for _, types in ipairs({ c.whisper.groupType, c.whisper.target, c.group.groupType }) do
        for _, key in ipairs({ "lfr", "lfd", "guild", "community", "legacy", "outdoor", "raid", "party", "friend", "other" }) do types[key] = true end
    end
    c.whisper.ask, c.group.announce = true, true

    local infos = Sim.Spy(Comm, "ChatInfo")
    local function AssertAllowed(target)
        wipe(infos)
        assertTrue(Comm.ShouldInitChat(target, "ITEM"))
        assertCount(0, infos)
    end
    local function AssertDenied(target, line, group)
        wipe(infos)
        assertFalse(Comm.ShouldInitChat(target, "ITEM"))
        assertTableEquals({ { line, "ITEM", target, group } }, infos)
    end
    local function AssertGroupType(type, group)
        AssertAllowed("GROUP")
        AssertAllowed("Thrynn")
        c.group.groupType[type], c.whisper.groupType[type] = false, false
        AssertDenied("GROUP", "BID_NO_CHAT_GRP", group)
        AssertDenied("Thrynn", "BID_NO_CHAT_GRP", group)
        c.group.groupType[type], c.whisper.groupType[type] = true, true
    end
    local function AssertTargetType(type, line)
        AssertAllowed("Thrynn")
        c.whisper.target[type] = false
        AssertDenied("Thrynn", line)
        c.whisper.target[type] = true
    end

    -- From the last to the first check
    for _, key in ipairs({ "IsGuildGroup", "IsCommunityGroup", "IsLegacyRun" }) do Sim.Return(Util, key, false) end
    for _, key in ipairs({ "IsFriend", "IsClubMember", "IsGuildMember" }) do Sim.Return(Unit, key, false) end
    AssertGroupType("party", PARTY)
    Sim.Replace("IsInRaid", function(category) return not category end)
    AssertGroupType("raid", RAID)
    Sim.Return(Util, "IsCommunityGroup", "7")
    AssertGroupType("community", CLUB_FINDER_COMMUNITY_TYPE)
    Sim.Return(Util, "IsGuildGroup", "Us")
    AssertGroupType("guild", GUILD)
    Sim.Return("IsInGroup", true)
    AssertGroupType("lfd", LOOKING_FOR_DUNGEON_PVEFRAME)
    Sim.Return("IsInRaid", true)
    AssertGroupType("lfr", RAID_FINDER_PVEFRAME)
    Sim.Return(Util, "IsLegacyRun", true)
    AssertGroupType("legacy", LFG_LIST_LEGACY)
    Sim.Return("IsInInstance", false)
    AssertGroupType("outdoor", BUG_CATEGORY2)

    -- Everyone has the addon
    Sim.Return(PLR, "GetNumAddonUsers", 4)
    AssertDenied("GROUP", "BID_NO_CHAT_ADDONS")
    c.group.announce = false
    AssertDenied("GROUP", "BID_NO_CHAT_ANNOUNCE")

    AssertTargetType("other", "BID_NO_CHAT_OTHER")
    Sim.Return(Unit, "IsFriend", true)
    AssertTargetType("friend", "BID_NO_CHAT_FRIEND")
    Sim.Return(Unit, "IsClubMember", true)
    AssertTargetType("community", "BID_NO_CHAT_CLUB")
    Sim.Return(Unit, "IsGuildMember", true)
    AssertTargetType("guild", "BID_NO_CHAT_GUILD")
    Sim.Return(Unit, "IsSelf", true)
    Sim.Return(PLR, "UnitIsTracking", false)
    AssertDenied("Thrynn", "BID_NO_CHAT_SELF")
    Sim.Return(PLR, "UnitIsTracking", true)
    AssertDenied("Thrynn", "BID_NO_CHAT_TRACKING")
    Sim.Return("UnitIsDND", true)
    AssertDenied("Thrynn", "BID_NO_CHAT_DND")
    c.whisper.ask = false
    AssertDenied("Thrynn", "BID_NO_CHAT_ASK")
    Sim.Return("IsInGroup", false)
    wipe(infos)
    assertFalse(Comm.ShouldInitChat("GROUP", "ITEM"))
    assertEquals("BID_NO_CHAT", infos[1][1])
end)

test("explains why it does not chat", function()
    Sim.JoinGroup()
    UseLineNames()
    local infos = Sim.Spy(PLR, "Info")
    local player, trade = Comm.GetPlayerLink("Thrynn"), Comm.GetTradeLink("Thrynn")
    Comm.ChatInfo("LINE")
    assertCount(0, infos)
    for _, case in ipairs({
        { { "LINE", "ITEM" }, { "LINE", "ITEM" } },
        { { "LINE", "ITEM", "GROUP" }, { "LINE", "ITEM" } },
        { { "LINE", "ITEM", "GROUP", "TYPE" }, { "LINE", "ITEM", "TYPE" } },
        { { "LINE", "ITEM", "Thrynn" }, { "LINE", player, "ITEM", trade } },
        { { "LINE", "ITEM", "Thrynn", "TYPE" }, { "LINE_ASK", player, "ITEM", "TYPE", trade } },
    }) do
        wipe(infos)
        Comm.ChatInfo(unpack(case[1], 1, 4))
        tremove(infos[1], 1)
        assertTableEquals(case[2], infos[1])
    end
end)

test("marks chat messages to the group", function()
    Comm.Chat("Hi")
    assertCount(0, Sim.chat)
    Sim.JoinGroup()
    Comm.Chat("Hi")
    Comm.Chat("Hi", nil, true)
    Comm.Chat("Hey", "Thrynn")
    Comm.Chat("")
    assertTableEquals({ { "[PLR] Hi", "PARTY" }, { "Hi", "PARTY" }, { "Hey", "WHISPER", "Thrynn" } }, Sim.chat)
    assertEquals("Hey", Comm.lastWhispered)
end)

test("uses the player's custom messages", function()
    Sim.JoinGroup()
    local lang = Locale.GetCommLanguage("Thrynn")
    PLR.db.profile.messages.lines[lang] = { MSG_ROLL_ANSWER_BID = "Got it: %s" }
    assertEquals("Got it: ITEM", Comm.GetChatLine("MSG_ROLL_ANSWER_BID", "Thrynn", "ITEM"))
    PLR.db.profile.messages.lines[lang] = nil
    assertEquals(Locale[lang].MSG_ROLL_ANSWER_BID:format("ITEM"), Comm.GetChatLine("MSG_ROLL_ANSWER_BID", "Thrynn", "ITEM"))
end)

-------------------------------------------------------
--                   Addon messages                  --
-------------------------------------------------------

test("sends and receives addon messages", function()
    local msgs = Sim.Spy(PLR, "SendCommMessage")
    Comm.Send(Comm.EVENT_CHECK)
    assertCount(0, msgs)
    Sim.JoinGroup()
    wipe(msgs)
    Comm.Send(Comm.EVENT_CHECK, "")
    Comm.Send(Comm.EVENT_BID, "x", "Thrynn")
    assertTableContains(msgs[1], { [2] = "PLRCHECK", [3] = " ", [4] = "PARTY" })
    assertTableContains(msgs[2], { [2] = "PLRBID", [3] = "x", [4] = "WHISPER", [5] = "Thrynn" })
end)

test("sends whispers to other realms through the group", function()
    Sim.JoinGroup()
    Sim.Replace(Unit, "ConnectedRealm", function(unit) return unit == "player" and "Here" or "There" end)
    local msgs = Sim.Spy(PLR, "SendCommMessage")
    Comm.Send(Comm.EVENT_BID, "x", "Thrynn")
    assertTableContains(msgs[1], { [2] = "PLRXREALM", [3] = "Thrynn/BID/x", [4] = "PARTY" })
end)

test("receives whispers from other realms through the group", function()
    Sim.StartDungeon()
    local roll = Sim.AddOwnRoll(Sim.CLOAK, { Uther = true, Thrynn = true })
    roll:Start()
    local data = PLR:Serialize({ ownerId = roll.id, bid = Roll.BID_NEED })
    A_Admin.FireEvent("CHAT_MSG_ADDON", "PLRXREALM", "Kazzara-SimRealm/BID/" .. data, "PARTY", "Thrynn")
    assertNil(roll.bids.Thrynn)
    A_Admin.FireEvent("CHAT_MSG_ADDON", "PLRXREALM", "Uther-SimRealm/BID/" .. data, "PARTY", "Thrynn")
    assertEquals(Roll.BID_NEED, roll.bids.Thrynn)
end)

test("ignores messages from outside of the group and broken data", function()
    Sim.StartDungeon()
    local calls, prefix = {}, Comm.GetPrefix("SIMTEST")
    Comm.ListenData("SIMTEST", function(_, data, _, _, unit) tinsert(calls, { data, unit }) end)
    A_Admin.FireEvent("CHAT_MSG_ADDON", prefix, PLR:Serialize(1), "WHISPER", "Faraway")
    A_Admin.FireEvent("CHAT_MSG_ADDON", prefix, PLR:Serialize(1), "PARTY", "Uther")
    A_Admin.FireEvent("CHAT_MSG_ADDON", prefix, "broken", "PARTY", "Thrynn")
    A_Admin.FireEvent("CHAT_MSG_ADDON", prefix, PLR:Serialize(2), "PARTY", "Thrynn")
    assertTableEquals({ { 2, "Thrynn" } }, calls)
end)

-------------------------------------------------------
--                     Roll messages                 --
-------------------------------------------------------

---Add a roll for an item of Thrynn, who doesn't have the addon.
local function AddOtherRoll()
    Sim.StartDungeon()
    PLR.db.profile.ui.showRollFrames = false
    local roll = Roll.Add(PLR.Item.FromLink(Sim.GetLink(Sim.CLOAK), "Thrynn", nil, nil, true), "Thrynn")
    roll.item.eligible = { Uther = true, Thrynn = true }
    return roll
end

test("whispers owners without the addon, but not too often", function()
    local roll = AddOtherRoll()
    PLR.db.profile.messages.whisper.ask, PLR.db.profile.messages.whisper.groupType.guild = true, true
    Sim.Return(Unit, "IsGuildMember", false)
    roll:Start()
    roll:Bid(Roll.BID_NEED)
    assertCount(1, Sim.chat)
    assertTableContains(Sim.chat[1], { [2] = "WHISPER", [3] = "Thrynn" })
    assertContains(Sim.chat[1][1], roll.item.link)
    assertEquals(1, roll.whispers)
    assertEquals(roll.item.link, Sim.FindSent(Comm.EVENT_BID_WHISPER).link)

    roll.whispers = Comm.MAX_WHISPERS
    Comm.RollBid(roll, Roll.BID_NEED, "player")
    assertCount(1, Sim.chat)
end)

test("rolls in chat for items posted there", function()
    local roll = AddOtherRoll()
    local rolls = Sim.Spy("RandomRoll")
    Sim.ReceiveChat("CHAT_MSG_PARTY", roll.item.link, "Thrynn")
    assertEquals(roll, PLR.lastPostedRoll)
    roll:Start()
    roll:Bid(Roll.BID_NEED)
    assertTableEquals({ { "1", "100" } }, rolls)
    assertCount(0, Sim.chat)
end)

test("only tells others about bids if they are public", function()
    Sim.StartDungeon()
    local roll = Sim.AddOwnRoll(Sim.CLOAK, { Uther = true, Thrynn = true, Kazzara = true })
    roll:Start()
    roll:Bid(Roll.BID_GREED, "Thrynn")
    assertNil(Sim.FindSent(Comm.EVENT_BID))
    PLR.db.profile.bidPublic = true
    roll:Bid(Roll.BID_GREED, "Kazzara")
    assertTableContains(Sim.FindSent(Comm.EVENT_BID), { ownerId = roll.id, bid = Roll.BID_GREED, fromUnit = Unit.FullName("Kazzara") })
end)

test("tells the council about bids and votes", function()
    Sim.StartDungeon()
    local thrynn = Unit.FullName("Thrynn")
    Sim.Replace(Session, "masterlooter", "Uther")
    Sim.Replace(Session, "rules", { council = { [thrynn] = true } })
    local roll = Sim.AddOwnRoll(Sim.CLOAK, { Uther = true, Thrynn = true, Kazzara = true })
    roll:Start()
    roll:Bid(Roll.BID_NEED, "Kazzara")
    roll:Vote("Kazzara", "player")
    assertNotNil(Sim.FindSent(Comm.EVENT_BID, thrynn))
    assertNil(Sim.FindSent(Comm.EVENT_BID, Unit.FullName("Kazzara")))
    assertEquals(Unit.FullName("Kazzara"), Sim.FindSent(Comm.EVENT_VOTE, thrynn).vote)
end)

test("tells the winner", function()
    Sim.StartDungeon()
    PLR.db.profile.messages.whisper.groupType.guild = true
    PLR.db.profile.messages.group.concise = false
    local roll = Sim.AddOwnRoll(Sim.CLOAK, { Uther = true, Thrynn = true, Kazzara = true })
    roll:Start()
    roll:Bid(Roll.BID_PASS)
    roll:End("Thrynn")
    local whisper = FindValueInTableIf(Sim.chat, function(msg) return msg[2] == "WHISPER" end)
    assertEquals("Thrynn", whisper[3])

    wipe(Sim.chat)
    PLR.versions.Kazzara = 25
    roll:Restart()
    wipe(Sim.chat)
    roll:End("Kazzara")
    assertNil(FindValueInTableIf(Sim.chat, function(msg) return msg[2] == "WHISPER" end))
end)

-------------------------------------------------------
--                       Links                       --
-------------------------------------------------------

test("escapes text for links", function()
    local text = "a: |cffff0000|Hitem:1:2|h[Item]|h|r"
    assertEquals("a: [Item]", (Comm.EscapeString(text)))
    local escaped = Comm.EscapeString("a:b|c", true)
    assertFalse(escaped:find("[:|]") ~= nil)
    assertEquals("a:b|c", (Comm.UnescapeString(escaped)))
    assertContains(Comm.GetTooltipLink("Some text", "Title", "Abbr"), "[Abbr]")
    assertContains(Comm.GetPlayerLink("Uther"), "|Hplayer:Uther|h<Uther>|h")
    assertContains(Comm.GetTradeLink("Thrynn"), "|Hplrtrade:Thrynn|h")
end)
