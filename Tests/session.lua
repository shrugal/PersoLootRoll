local Comm, Session, Unit, Util = PLR.Comm, PLR.Session, PLR.Unit, PLR.Util

---Let a group member offer to be the masterlooter.
local function ReceiveOffer(unit, rules, silent)
    Sim.Receive(Comm.EVENT_MASTERLOOT_OFFER, { session = rules or {}, silent = silent }, unit)
end

---Receive a masterloot message without data.
local function ReceiveText(event, msg, sender, channel)
    A_Admin.FireEvent("CHAT_MSG_ADDON", Comm.GetPrefix(event), msg or " ", channel or "PARTY", sender)
    Sim.Tick(5)
end

test("starts and stops a session as masterlooter", function()
    Sim.StartDungeon()
    Session.SetMasterlooter("player")
    assertTrue(Session.IsMasterlooter())
    assertEquals("Uther", Session.GetMasterlooter())
    assertEquals("Uther", PersoLootRollML)
    local rules = Sim.FindSent(Comm.EVENT_MASTERLOOT_OFFER).session
    assertEquals(Session.rules.timeoutBase, rules.timeoutBase)

    Session.SetMasterlooting("Thrynn", "player")
    assertEquals("Uther", Session.GetMasterlooter("Thrynn"))
    Session.SetMasterlooter(nil)
    assertNil(Session.GetMasterlooter())
    assertNil(Session.GetMasterlooter("Thrynn"))
    assertNil(next(Session.rules))
    assertTrue(Sim.FindSent(Comm.EVENT_MASTERLOOT_DEC) ~= nil)
end)

test("ends the session when leaving the group", function()
    Sim.StartDungeon()
    Session.SetMasterlooter("Thrynn", {})
    Session.SetMasterlooting("Kazzara", "Thrynn")
    Sim.LeaveGroup()
    assertNil(Session.GetMasterlooter())
    assertCount(0, Session.masterlooting)
end)

test("ends the session when the masterlooter leaves", function()
    Sim.StartDungeon()
    Session.SetMasterlooter("Thrynn", {})
    Sim.ReceiveChat("CHAT_MSG_SYSTEM", ERR_LEFT_GROUP_S:format("Kazzara"))
    assertEquals("Thrynn", Session.GetMasterlooter())
    Sim.ReceiveChat("CHAT_MSG_SYSTEM", ERR_LEFT_GROUP_S:format("Thrynn"))
    assertNil(Session.GetMasterlooter())
end)

test("restores the session after a reload", function()
    Sim.StartDungeon()
    Sim.Replace("PersoLootRollML", "Thrynn")
    Session.Restore()
    assertEquals("Thrynn", Session.GetMasterlooter())
    assertNotNil(Sim.FindSent(Comm.EVENT_MASTERLOOT_ASK, "Thrynn"))
    Session.SetMasterlooter(nil)
    PersoLootRollML = "Faraway"
    Session.Restore()
    assertNil(Session.GetMasterlooter())
end)

test("allows offers from the configured players", function()
    Sim.StartDungeon()
    local c = PLR.db.profile.masterloot
    for key in pairs(c.allow) do c.allow[key] = false end
    c.allowAll = false
    assertTrue(Session.UnitAllow("player"))
    assertFalse(Session.UnitAllow("Thrynn"))
    assertFalse(Session.UnitAllow("Faraway"))
    c.allowAll = true
    assertTrue(Session.UnitAllow("Thrynn"))
    assertFalse(Session.UnitAllow("Faraway"))
    c.allowAll = false

    c.whitelists[GetRealmName()] = { Thrynn = true }
    assertTrue(Session.UnitAllow("Thrynn"))
    assertFalse(Session.UnitAllow("Kazzara"))
    c.whitelists[GetRealmName()] = nil

    Sim.Replace(Unit, "IsFriend", function(unit) return unit == "Thrynn" end)
    Sim.Replace(Unit, "IsGuildMember", function(unit) return unit == "Kazzara" end)
    c.allow.friend = true
    assertTrue(Session.UnitAllow("Thrynn"))
    assertFalse(Session.UnitAllow("Kazzara"))
    c.allow.guild = true
    assertTrue(Session.UnitAllow("Kazzara"))

    local rank = 2
    Sim.Replace("GetRaidRosterInfo", function() return "Jaina", rank end)
    assertFalse(Session.UnitAllow("Jaina"))
    c.allow.raidleader = true
    assertTrue(Session.UnitAllow("Jaina"))
    rank = 1
    assertFalse(Session.UnitAllow("Jaina"))
    c.allow.raidassistant = true
    assertTrue(Session.UnitAllow("Jaina"))
end)

test("accepts offers from the configured players", function()
    Sim.StartDungeon()
    local c = PLR.db.profile.masterloot.accept
    c.friend, c.guildmaster, c.guildofficer = false, false, false
    Sim.Return(Unit, "IsFriend", true)
    Sim.Return(Unit, "IsGuildMember", true)
    local rank
    -- Ranks start with 0 for the guild master
    Sim.Replace("GetGuildInfo", function() return "Us", "Rank", rank end)
    for r = 0, 2 do
        rank, c.guildmaster, c.guildofficer = r, false, false
        assertFalse(Session.UnitAccept("Thrynn"))
        c.guildmaster = true
        assertEquals(r == 0, Session.UnitAccept("Thrynn"))
        c.guildmaster, c.guildofficer = false, true
        assertEquals(r == 1, Session.UnitAccept("Thrynn"))
    end
    c.friend = true
    assertTrue(Session.UnitAccept("Thrynn"))
end)

test("handles offers", function()
    Sim.StartDungeon()
    local dialogs = Sim.Spy(Session, "ShowOfferDialog")
    -- Not allowed
    Sim.Return(Session, "UnitAllow", false)
    ReceiveOffer("Thrynn")
    ReceiveOffer("Thrynn")
    assertCount(0, dialogs)
    assertTrue(Session.rejectShown.Thrynn)
    assertEquals("Thrynn", Session.GetMasterlooter("Thrynn"))

    -- Allowed, but the player has to confirm it
    Sim.Return(Session, "UnitAllow", true)
    Sim.Return(Session, "UnitAccept", false)
    ReceiveOffer("Thrynn", { bidPublic = true }, true)
    assertCount(0, dialogs)
    ReceiveOffer("Thrynn", { bidPublic = true })
    assertCount(1, dialogs)
    assertNil(Session.GetMasterlooter())
    dialogs[1][2]()
    assertEquals("Thrynn", Session.GetMasterlooter())
    assertTrue(Session.rules.bidPublic)
    assertNotNil(Sim.FindSent(Comm.EVENT_MASTERLOOT_ACK))

    -- New rules from the masterlooter
    ReceiveOffer("Thrynn", { votePublic = true })
    assertTrue(Session.rules.votePublic)
    assertNil(Session.rules.bidPublic)
end)

test("accepts offers without asking if allowed", function()
    Sim.StartDungeon()
    Sim.Return(Session, "UnitAllow", true)
    Sim.Return(Session, "UnitAccept", true)
    ReceiveOffer("Thrynn")
    assertEquals("Thrynn", Session.GetMasterlooter())
end)

test("answers requests", function()
    Sim.StartDungeon()
    ReceiveText(Comm.EVENT_MASTERLOOT_ASK, nil, "Thrynn", "WHISPER")
    assertNotNil(Sim.FindSent(Comm.EVENT_MASTERLOOT_DEC, "Thrynn"))
    Session.SetMasterlooter("Kazzara", {})
    wipe(Sim.sent)
    ReceiveText(Comm.EVENT_MASTERLOOT_ASK, nil, "Thrynn")
    assertNotNil(Sim.FindSent(Comm.EVENT_MASTERLOOT_ACK, "Thrynn"))
    Session.SetMasterlooter("player")
    wipe(Sim.sent)
    ReceiveText(Comm.EVENT_MASTERLOOT_ASK, nil, "Thrynn")
    assertNotNil(Sim.FindSent(Comm.EVENT_MASTERLOOT_OFFER, "Thrynn"))
end)

test("tracks who follows which masterlooter", function()
    Sim.StartDungeon()
    Session.SetMasterlooter("player")
    ReceiveText(Comm.EVENT_MASTERLOOT_ACK, Unit.FullName("player"), "Thrynn")
    assertEquals("Uther", Session.GetMasterlooter("Thrynn"))
    ReceiveText(Comm.EVENT_MASTERLOOT_DEC, Unit.FullName("Thrynn"), "Thrynn")
    assertNil(Session.GetMasterlooter("Thrynn"))

    ReceiveText(Comm.EVENT_MASTERLOOT_ACK, Unit.FullName("Kazzara"), "Jaina")
    assertEquals("Kazzara", Session.GetMasterlooter("Jaina"))
    ReceiveText(Comm.EVENT_MASTERLOOT_DEC, nil, "Kazzara")
    assertNil(Session.GetMasterlooter("Jaina"))

    -- Someone thinks that the player is still the masterlooter
    Session.SetMasterlooter(nil)
    wipe(Sim.sent)
    ReceiveText(Comm.EVENT_MASTERLOOT_ACK, Unit.FullName("player"), "Thrynn")
    assertNotNil(Sim.FindSent(Comm.EVENT_MASTERLOOT_DEC))
end)

test("stops the session when the masterlooter cancels it", function()
    Sim.StartDungeon()
    Session.SetMasterlooter("Thrynn", {})
    ReceiveText(Comm.EVENT_MASTERLOOT_DEC, Unit.FullName("Jaina"), "Thrynn")
    assertEquals("Thrynn", Session.GetMasterlooter())
    ReceiveText(Comm.EVENT_MASTERLOOT_DEC, Unit.FullName("player"), "Thrynn")
    assertNil(Session.GetMasterlooter())
end)

test("picks the council", function()
    Sim.StartDungeon()
    local c = PLR.db.profile.masterloot.council
    c.roles.raidleader, c.roles.raidassistant = false, false
    Session.SetMasterlooter("player")
    for _, unit in ipairs({ "Thrynn", "Kazzara", "Jaina" }) do Session.SetMasterlooting(unit, "player") end
    assertNil(Session.rules.council)
    assertTrue(Session.IsOnCouncil("player"))
    assertFalse(Session.IsOnCouncil("Thrynn"))

    c.whitelists[GetRealmName()] = { Thrynn = true, Sylvanas = true }
    Session.SetRules()
    assertTableEquals({ [Unit.FullName("Thrynn")] = true }, Session.rules.council)
    assertTrue(Session.IsOnCouncil("Thrynn"))

    c.whitelists[GetRealmName()], c.roles.raidassistant = nil, true
    Sim.Replace(Unit, "GroupRank", function(unit) return unit == "Kazzara" and Unit.GROUP_RANK_ASSISTANT or 0 end)
    assertTrue(Session.IsOnCouncil("Kazzara", true))
    assertFalse(Session.IsOnCouncil("Thrynn", true))
    c.roles.raidassistant = false

    PLR.db.char.masterloot.clubId = "7"
    c.clubs["7"] = { ranks = { [2] = true } }
    Sim.Replace(Unit, "ClubMemberInfo", function(unit) return { guildRankOrder = unit == "Jaina" and 2 or 3 } end)
    assertTrue(Session.IsOnCouncil("Jaina", true))
    assertFalse(Session.IsOnCouncil("Thrynn", true))
end)

test("sends the options of the masterlooter as rules", function()
    Sim.StartDungeon()
    local c = PLR.db.profile.masterloot
    Mixin(c.rules, { timeoutBase = 7, timeoutPerItem = 3, bidPublic = true, votePublic = true, allowKeep = true, needAnswers = { "Main" }, greedAnswers = { "Off" } })
    Session.SetMasterlooter("player")
    assertTableContains(Session.rules, { timeoutBase = 7, timeoutPerItem = 3, bidPublic = true, allowKeep = true, votePublic = true })
    assertTableEquals({ "Main" }, Session.rules.answers1)
    assertTableEquals({ "Off" }, Session.rules.answers2)
    c.rules.timeoutBase = 9
    Session.RefreshRules()
    Sim.Tick(5)
    assertEquals(9, Session.rules.timeoutBase)
end)
