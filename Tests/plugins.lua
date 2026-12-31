local Comm, EPGP, GUI, Options, PLH, RCLC, Roll, Session, Unit, Util = PLR.Comm, PLR.EPGP, PLR.GUI, PLR.Options, PLR.PLH, PLR.RCLC, PLR.Roll, PLR.Session, PLR.Unit, PLR.Util

---Find a message sent to Personal Loot Helper users.
local function FindPLH(action)
    for _, msg in ipairs(Sim.sent) do
        if msg[1] == PLH.PREFIX and msg[3]:find("^" .. action .. "~") then return msg[3] end
    end
end

---Receive a message from a Personal Loot Helper user.
local function ReceivePLH(sender, ...)
    A_Admin.FireEvent("CHAT_MSG_ADDON", PLH.PREFIX, strjoin("~", ...), "PARTY", sender)
    Sim.Tick(5)
end

-------------------------------------------------------
--                Personal Loot Helper               --
-------------------------------------------------------

test("answers version checks of Personal Loot Helper", function()
    Sim.StartDungeon()
    ReceivePLH("Thrynn", PLH.ACTION_CHECK, " ", Unit.FullName("Thrynn"))
    assertEquals(("VERSION~ ~%s~%s"):format(Unit.FullName("player"), PLH.VERSION), FindPLH(PLH.ACTION_VERSION))
end)

test("tells Personal Loot Helper users about items the player keeps", function()
    Sim.StartDungeon()
    local roll = Sim.AddOwnRoll(Sim.CLOAK, { Uther = true, Thrynn = true })
    roll:Start()
    roll:Bid(Roll.BID_NEED)
    assertEquals(("KEEP~%d~%s"):format(Sim.CLOAK, Unit.FullName("player")), FindPLH(PLH.ACTION_KEEP))
end)

test("follows the decisions of Personal Loot Helper users", function()
    Sim.StartDungeon()
    PLR.db.profile.ui.showRollFrames = false
    local owner = Unit.FullName("Thrynn")
    for action, winner in pairs({ KEEP = "Thrynn", OFFER = "Kazzara" }) do
        ReceivePLH("Thrynn", PLH.ACTION_TRADE, Sim.CLOAK, owner, Sim.GetLink(Sim.CLOAK))
        local roll = Roll.Find(nil, "Thrynn", Sim.GetLink(Sim.CLOAK))
        ReceivePLH("Kazzara", action, Sim.CLOAK, owner, Unit.FullName("Kazzara"))
        assertNil(roll.winner)
        if action == "KEEP" then
            ReceivePLH("Thrynn", action, Sim.CLOAK, owner)
        else
            ReceivePLH("Thrynn", action, Sim.CLOAK, owner, Unit.FullName("Kazzara"))
        end
        assertEquals(winner, roll.winner)
        roll:Clear()
    end
end)

test("ignores Personal Loot Helper messages of players with this addon", function()
    Sim.StartDungeon()
    PLR.versions.Thrynn = 25
    ReceivePLH("Thrynn", PLH.ACTION_TRADE, Sim.CLOAK, Unit.FullName("Thrynn"), Sim.GetLink(Sim.CLOAK))
    assertCount(0, PLR.rolls)
end)

-------------------------------------------------------
--                    RCLootCouncil                  --
-------------------------------------------------------

test("leaves the RCLootCouncil plugin off", function()
    Sim.StartDungeon()
    assertFalse(RCLC:IsEnabled())
end)

-------------------------------------------------------
--                        EPGP                       --
-------------------------------------------------------

local standings, credits

---Set local variables of the plugin, which are filled when the addon loads.
local function SetLocal(name, val)
    for _, fn in pairs(EPGP) do
        for i = 1, type(fn) == "function" and 60 or 0 do
            local key = debug.getupvalue(fn, i)
            if not key then break end
            if key == name then debug.setupvalue(fn, i, val) end
        end
    end
end

---Run a test with a stand-in for the EPGP addon.
local function WithEPGP(fn)
    standings, credits = { Uther = { 100, 100 }, Thrynn = { 300, 100 }, Kazzara = { 50, 10 } }, {}
    SetLocal("EPGP", {
        db = { profile = { min_ep = 100 } },
        GetEPGP = function(_, name) return unpack(standings[Unit(name)] or {}) end,
        CanIncGPBy = function(_, _, gp) return gp ~= 0 end,
        IncGPBy = function(_, name, _, gp) tinsert(credits, { Unit(name), tonumber(gp) }) end,
        RegisterCallback = function() end,
        UnregisterCallback = function() end,
    })
    SetLocal("LGP", { GetValue = function() return 200 end })
    SetLocal("GS", { IsCurrentState = function() return true end })
    local IsAddOnLoaded = C_AddOns.IsAddOnLoaded
    Sim.Replace(C_AddOns, "IsAddOnLoaded", function(name) if name == "EPGP" then return true end return IsAddOnLoaded(name) end)
    -- Only for the plugin, because the game's own raid frames don't work in the simulator
    local ShouldBeEnabled = EPGP.ShouldBeEnabled
    Sim.Replace(EPGP, "ShouldBeEnabled", function(...)
        local IsInRaid = _G.IsInRaid
        _G.IsInRaid = function() return true end
        local shouldBeEnabled = ShouldBeEnabled(...)
        _G.IsInRaid = IsInRaid
        return shouldBeEnabled
    end)
    Sim.Return(Util, "IsGuildGroup", true)
    EPGP.db.profile = PLR.db.profile.plugins.EPGP
    EPGP.db.profile.enabled = true

    local success, err = pcall(fn)
    EPGP.db.profile.enabled = false
    EPGP:CheckState()
    if not success then error(err, 0) end
end

test("turns the EPGP plugin on and off", function()
    WithEPGP(function()
        Sim.StartDungeon()
        EPGP:CheckState()
        assertTrue(EPGP:IsEnabled())
        assertNotNil(GUI.PlayerColumns:Get("epgpPR"))
        assertNotNil(Roll.AwardMethods:Get("epgp"))
        EPGP.db.profile.enabled = false
        EPGP:CheckState()
        assertFalse(EPGP:IsEnabled())
        assertNil((GUI.PlayerColumns:Get("epgpPR")))
        assertNil((Roll.AwardMethods:Get("epgp")))
    end)
end)

test("awards items by EPGP priority", function()
    WithEPGP(function()
        assertEquals(300, EPGP.UnitEP("Thrynn"))
        assertEquals(100, EPGP.UnitGP("Thrynn"))
        assertEquals(3, EPGP.UnitPR("Thrynn"))
        -- Highest priority, but too few points
        assertFalse(EPGP.UnitHasMinEP("Kazzara"))
        local candidates = { Uther = true, Thrynn = true, Kazzara = true }
        EPGP.DetermineWinner(nil, candidates)
        assertEquals("Thrynn", next(candidates))
        assertNil(next(candidates, "Thrynn"))
    end)
end)

test("credits gear points and takes them back", function()
    WithEPGP(function()
        Sim.StartDungeon()
        Sim.Return(Unit, "IsGuildMember", true)
        EPGP:CheckState()
        Session.SetMasterlooter("player")
        EPGP.db.profile.bidWeights[Roll.BID_GREED] = 0.5
        local roll = Sim.AddOwnRoll(Sim.CLOAK, { Uther = true, Thrynn = true, Kazzara = true })
        roll:Start(true)
        roll:Bid(Roll.BID_GREED, "Thrynn")
        roll:End("Thrynn", true)
        assertTableEquals({ { "Thrynn", 100 } }, credits)
        roll:Restart()
        assertTableEquals({ "Thrynn", -100 }, credits[2])
        Session.SetMasterlooter(nil)
    end)
end)

test("retries crediting gear points", function()
    WithEPGP(function()
        Sim.StartDungeon()
        EPGP:CheckState()
        local isCurrent = false
        SetLocal("GS", { IsCurrentState = function() return isCurrent end })
        local roll = Sim.AddOwnRoll(Sim.CLOAK, {})
        EPGP.CreditGP(roll, "Thrynn", 20)
        Sim.Tick(15)
        assertCount(0, credits)
        isCurrent = true
        Sim.Tick(15)
        assertTableEquals({ { "Thrynn", 20 } }, credits)
    end)
end)

test("has options for EPGP", function()
    WithEPGP(function()
        EPGP.db.profile.enabled = false
        local args = Options.RegisterMasterloot().args.epgp.args
        local index = Util.Tbl.Find(Roll.AWARD_METHODS, Roll.AWARD_VOTES)
        args.awardBefore.set({}, index)
        assertEquals(index, args.awardBefore.get({}))
        assertNil((Roll.AwardMethods:Get("epgp")))

        local weight, info = args.bidWeightsNeed.args.weight1, { arg = 1 }
        weight.set(info, "0.25")
        assertEquals("0.25", weight.get(info))
        PLR.db.profile.masterloot.rules.needAnswers = { "Main" }

        -- Saved with the rules of the community
        local data = {}
        Options.SyncCustomOptions(data, false)
        assertEquals(Roll.AWARD_VOTES, data.epgpAwardBefore)
        weight.set(info, "")
        args.awardBefore.set({}, Util.Tbl.Find(Roll.AWARD_METHODS, Roll.AWARD_BIDS))
        Options.SyncCustomOptions(data, true)
        EPGP.db.profile = PLR.db.profile.plugins.EPGP
        assertEquals(Roll.AWARD_VOTES, EPGP.db.profile.awardBefore)
        assertEquals("0.25", weight.get(info))
    end)
end)
