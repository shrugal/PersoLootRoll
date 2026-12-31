local Comm, Item, Roll, Session, Unit, Util = PLR.Comm, PLR.Item, PLR.Roll, PLR.Session, PLR.Unit, PLR.Util

-------------------------------------------------------
--                       State                       --
-------------------------------------------------------

test("tracks loot depending on the kind of group", function()
    Sim.StartDungeon()
    Sim.Return(Util, "IsGuildGroup", false)
    Sim.Return(Util, "IsCommunityGroup", false)
    local groups = PLR.db.profile.activeGroups
    for _, key in ipairs({ "party", "guild", "community", "raid", "lfd", "lfr", "outdoor" }) do groups[key] = false end
    local function Check(key)
        assertEquals(PLR.STATE_ACTIVE, PLR:CheckState(true))
        groups[key] = true
        assertEquals(PLR.STATE_TRACKING, PLR:CheckState(true))
        groups[key] = false
    end
    Check("party")
    Sim.Replace("IsInRaid", function(category) return not category end)
    Check("raid")
    Sim.Return(Util, "IsCommunityGroup", "7")
    Check("community")
    Sim.Return(Util, "IsGuildGroup", "Us")
    Check("guild")
    Sim.Return("IsInGroup", true)
    Check("lfd")
    Sim.Return("IsInRaid", true)
    Check("lfr")
    Sim.Return("IsInInstance", false)
    Check("outdoor")
end)

test("does not track loot where it can't be traded", function()
    Sim.StartDungeon()
    assertTrue(PLR:IsTracking(true))
    Sim.Return(Util, "IsDelve", true)
    assertEquals(PLR.STATE_ENABLED, PLR:CheckState(true))
    Sim.Return(Util, "IsDelve", false)
    Sim.Return(Util, "GetLootMethod", Enum.LootMethod.Needbeforegreed)
    assertEquals(PLR.STATE_ENABLED, PLR:CheckState(true))
    Sim.Return(Session, "GetMasterlooter", "Thrynn")
    assertEquals(PLR.STATE_TRACKING, PLR:CheckState(true))
end)

test("can be limited to sessions with a masterlooter", function()
    Sim.StartDungeon()
    PLR.db.profile.onlyMasterloot = true
    assertEquals(PLR.STATE_ACTIVE, PLR:CheckState(true))
    Session.SetMasterlooter("Thrynn", {})
    assertEquals(PLR.STATE_TRACKING, PLR.state)
end)

test("fires an event for every state in between", function()
    local events, listener = {}, LibStub("AceEvent-3.0"):Embed({})
    for _, event in ipairs({ "EVENT_ENABLED_CHANGE", "EVENT_ACTIVE_CHANGE", "EVENT_TRACKING_CHANGE" }) do
        listener:RegisterMessage(PLR[event], function(_, val) tinsert(events, event .. " " .. tostring(val)) end)
    end
    Sim.StartDungeon()
    Sim.LeaveGroup()
    listener:UnregisterAllMessages()
    assertContains(events, "EVENT_ACTIVE_CHANGE true")
    assertContains(events, "EVENT_TRACKING_CHANGE true")
    assertEquals("EVENT_TRACKING_CHANGE false", events[#events - 1])
    assertEquals("EVENT_ACTIVE_CHANGE false", events[#events])
end)

test("tells the group when tracking starts", function()
    Sim.StartDungeon()
    PLR.db.profile.activeGroups.party, PLR.db.profile.activeGroups.guild = false, false
    PLR:CheckState(true)
    Sim.Tick(5)
    assertNotNil(Sim.FindSent(Comm.EVENT_DISABLE))
    PLR.db.profile.activeGroups.party, PLR.db.profile.activeGroups.guild = true, true
    PLR:CheckState(true)
    Sim.Tick(5)
    assertNotNil(Sim.FindSent(Comm.EVENT_ENABLE))
    assertNotNil(Sim.FindSent(Comm.EVENT_SYNC))
end)

test("forgets everything about the group when leaving it", function()
    Sim.StartDungeon()
    Sim.AddOwnRoll()
    PLR.versions.Thrynn, PLR.lastWhispered.Thrynn = 25, 1
    Sim.LeaveGroup()
    assertCount(0, PLR.rolls)
    assertCount(0, PLR.versions)
    assertCount(0, PLR.lastWhispered)
end)

-------------------------------------------------------
--                     Versioning                    --
-------------------------------------------------------

test("reads and compares versions", function()
    local function AssertVersion(version, ...)
        assertTableEquals({ ... }, { PLR:GetVersion(version) })
    end
    AssertVersion(25.05, 25, "stable", 5, 0)
    AssertVersion("25.03-beta2", 25.03, "beta", 2, 0)
    AssertVersion("0-dev0", 0, "dev", 0, 0)
    AssertVersion("26.00-alpha1-3", 26, "alpha", 1, 3)

    for _, case in ipairs({
        { 25.05, 25.04, 1 }, { 25.05, 25.05, 0 }, { 25.04, 25.05, -1 }, { 26, 25.99, 1 }, { 25.10, 25.09, 1 },
        { "26.00-beta1", "26.00-alpha5", 1 }, { "26.00-beta1", "26.00-beta2", -1 }, { 25.05, "0-dev0", 0 },
    }) do
        Sim.Replace(PLR, "VERSION", case[2])
        assertEquals(case[3], PLR:CompareVersion(case[1]))
    end
end)

test("tells the player once about a new version", function()
    Sim.StartDungeon()
    Sim.Replace(PLR, "VERSION", 25.05)
    local infos = Sim.Spy(PLR, "Info")
    PLR:SetVersion("Thrynn", 25.05)
    assertCount(0, infos)
    PLR:SetVersion("Thrynn", 25.06)
    PLR:SetVersion("Kazzara", 25.06)
    assertCount(1, infos)
end)

test("counts addon users", function()
    Sim.StartDungeon()
    PLR:SetCompAddonUser("Thrynn", "Other", "1.0")
    PLR:SetCompAddonUser("Jaina", "Other", "1.0")
    assertTrue(PLR:UnitIsTracking("Thrynn", true))
    assertFalse(PLR:UnitIsTracking("Thrynn"))
    PLR:SetVersion("Thrynn", 25)
    PLR:SetVersion("Kazzara", 25)
    assertNil(PLR:GetCompAddonUser("Thrynn", "Other"))
    assertEquals("1.0", PLR:GetCompAddonUser("Jaina", "Other"))
    assertTrue(PLR:UnitIsTracking("Thrynn"))
    assertTrue(PLR:UnitIsTracking("player"))
    assertEquals(2, PLR:GetNumAddonUsers())
    assertEquals(3, PLR:GetNumAddonUsers(true))
    PLR.disabled.Kazzara = true
    assertFalse(PLR:UnitIsTracking("Kazzara"))
    assertEquals(1, PLR:GetNumAddonUsers())
end)

-------------------------------------------------------
--                    Chat commands                  --
-------------------------------------------------------

test("starts rolls from the chat", function()
    Sim.StartDungeon()
    local link = Sim.GetLink(Sim.CLOAK)
    Sim.Return(Item, "IsTradable", true, false, false)
    PLR:HandleChatCommand("roll " .. link .. " 45")
    local roll = Roll.Find(nil, "player", link)
    assertNotNil(roll)
    assertTrue(roll.timeout >= 45)

    -- Only the masterlooter can start rolls for others
    PLR:HandleChatCommand("roll " .. link .. " Thrynn")
    assertNil(Roll.Find(nil, nil, link, nil, "Thrynn"))
    PLR:HandleChatCommand("roll " .. link .. " Faraway")
    PLR:HandleChatCommand("roll")
    assertCount(1, PLR.rolls)
    Session.SetMasterlooter("player")
    PLR:HandleChatCommand("roll " .. link .. " Thrynn")
    assertTrue(Roll.Find(nil, nil, link, nil, "Thrynn").isOwner)
end)

test("bids from the chat", function()
    Sim.StartDungeon()
    PLR.db.profile.ui.showRollFrames = false
    local roll = Sim.ReceiveRoll(Sim.CLOAK, "Thrynn")
    PLR:HandleChatCommand("bid " .. roll.item.link .. " Thrynn greed")
    assertEquals(Roll.BID_GREED, roll.bid)
    PLR:HandleChatCommand("bid " .. roll.item.link .. " Faraway")
    PLR:HandleChatCommand("bid text Thrynn")
    assertCount(1, PLR.rolls)
end)

test("bids custom answers from the chat", function()
    Sim.StartDungeon()
    PLR.db.profile.ui.showRollFrames = false
    Session.SetMasterlooter("Thrynn", { answers1 = { "Main", "Upgrade" } })
    local roll = Sim.ReceiveRoll(Sim.CLOAK, "Thrynn")
    PLR:HandleChatCommand("bid " .. roll.item.link .. " Thrynn Upgrade")
    assertEquals(1.2, roll.bid)
end)

test("runs the other chat commands", function()
    local trades, exports = Sim.Spy(PLR.Trade, "Initiate"), Sim.Spy(Util, "ExportInstances")
    local options, updates, cancels = Sim.Spy(PLR.Options, "Show"), Sim.Spy(Item, "UpdateTrinkets"), Sim.Spy(Item, "CancelUpdateTrinkets")
    PLR:HandleChatCommand("trade Thrynn")
    PLR:HandleChatCommand("trade")
    assertTableEquals({ { "Thrynn" }, { "target" } }, trades)
    PLR:HandleChatCommand("instances")
    assertCount(1, exports)
    PLR:HandleChatCommand("options")
    assertCount(1, options)
    PLR:HandleChatCommand("trinkets")
    PLR:HandleChatCommand("trinkets 5")
    assertTableEquals({ { EJ_GetNumTiers() - 1 }, { 5 } }, updates)
    PLR:HandleChatCommand("trinkets cancel")
    assertCount(1, cancels)

    PLR:HandleChatCommand("")
    assertTrue(PLR.GUI.Rolls.frames.window.frame:IsShown())
    wipe(Sim.printed)
    PLR:HandleChatCommand("help")
    PLR:HandleChatCommand("nonsense")
    assertCount(2, Sim.printed)
    assertContains(Sim.printed[2], "nonsense")
end)

test("toggles the debug mode", function()
    local debug = PLR.DEBUG
    PLR:HandleChatCommand("debug")
    assertEquals(not debug, PLR.DEBUG)
    assertEquals(PLR.DEBUG, PersoLootRollDebug)
    PLR:HandleChatCommand("debug")
    assertEquals(debug, PLR.DEBUG)
end)

test("changes options from the chat", function()
    PLR:HandleChatCommand("config dontShare on")
    assertTrue(PLR.db.profile.dontShare)
    PLR:HandleChatCommand("config masterloot rules allowKeep on")
    assertTrue(PLR.db.profile.masterloot.rules.allowKeep)
    PLR:HandleChatCommand("config")
end)

-------------------------------------------------------
--                      Logging                      --
-------------------------------------------------------

test("prints messages up to the chosen level and logs all of them", function()
    Sim.Replace(PLR, "log", {})
    PLR.db.profile.messages.echo = PLR.ECHO_INFO
    PLR:Error("a %s", 1)
    PLR:Info("b")
    PLR:Verbose("c")
    PLR:Debug("d", { 1 }, "e")
    assertTableEquals({ "a 1", "b" }, Sim.printed)
    assertCount(4, PLR.log)
    assertContains(PLR.log[3], "VERBOSE: c")

    for i = 1, PLR.LOG_MAX_ENTRIES + 5 do PLR:Log(nil, i) end
    assertCount(PLR.LOG_MAX_ENTRIES, PLR.log)
    assertContains(PLR.log[#PLR.log], tostring(PLR.LOG_MAX_ENTRIES + 5))
end)

test("exports the log", function()
    Sim.Replace(PLR, "log", { "first", "second" })
    local windows = Sim.Spy(PLR.GUI, "ShowExportWindow")
    PLR:HandleChatCommand("log")
    Sim.Tick(5)
    assertContains(windows[1][2], "first\nsecond")
    assertContains(windows[1][2], tostring(PLR.VERSION))
end)

test("logs errors of the addon, but not of others", function()
    Sim.Replace(PLR, "log", {})
    for key, val in pairs({ errors = 0, errorRate = 0, errorPrev = 0 }) do Sim.Replace(PLR, key, val) end
    local function Throw(file) PLR:HandleError("Interface/AddOns/" .. file .. ":1: test", "[Interface/AddOns/" .. file .. "]:1: in function 'x'", "") end
    Throw("Other/Core.lua")
    Throw("PersoLootRoll/Libs/AceGUI-3.0/AceGUI-3.0.lua")
    assertCount(0, PLR.log)
    Throw("PersoLootRoll/Core/Hooks.lua")
    Throw("PersoLootRoll/Libs/LibUtil/Tbl.lua")
    assertCount(2, PLR.log)
    assertContains(PLR.log[1], "PersoLootRoll/Core/Hooks.lua:1: test")
    -- Only the first one is printed
    assertCount(1, Sim.printed)

    -- Old clients used backslashes
    PLR:HandleError("Interface\\AddOns\\PersoLootRoll\\Core\\Hooks.lua:1: test", "Interface\\AddOns\\PersoLootRoll\\Core\\Hooks.lua:1", "")
    assertCount(3, PLR.log)

    for _ = 1, 20 do
        Sim.Tick(5)
        Throw("PersoLootRoll/Core/Hooks.lua")
    end
    -- The log also contains other messages
    local count = 0
    for _, line in ipairs(PLR.log) do count = count + (line:find(":1: test", 1, true) and 1 or 0) end
    assertEquals(PLR.LOG_MAX_ERRORS, count)
end)

-------------------------------------------------------
--                       Timers                      --
-------------------------------------------------------

test("extends timers", function()
    local args
    local timer = PLR:ScheduleTimer(function(...) args = { ... } end, 0.2, 1, 2)
    assertTrue(PLR:TimerIsRunning(timer))
    local extended
    timer, extended = PLR:ExtendTimerTo(timer, 0.1)
    assertFalse(extended)
    timer, extended = PLR:ExtendTimerBy(timer, 0.5)
    assertTrue(extended)
    Sim.Tick(6)
    assertNil(args)
    Sim.Tick(15)
    assertTableEquals({ 1, 2 }, args)
    assertFalse(PLR:TimerIsRunning(timer))
    assertFalse(PLR:TimerIsRunning(nil))
end)
