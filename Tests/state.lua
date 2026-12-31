local PLH = PLR.PLH

---Find a message sent to Personal Loot Helper users.
---@param action string
---@return string?
local function FindSent(action)
    for _, msg in ipairs(Sim.sent) do
        if msg[1] == PLH.PREFIX and msg[3]:find("^" .. action .. "~") then return msg[3] end
    end
end

---Receive a message from a Personal Loot Helper user.
---@param msg string
---@param sender string
local function ReceivePLH(msg, sender)
    A_Admin.FireEvent("CHAT_MSG_ADDON", PLH.PREFIX, msg, "PARTY", sender)
    Sim.Tick(5)
end

test("turns the Personal Loot Helper plugin on in a group and off outside of it", function()
    Sim.LeaveGroup()
    assertFalse(PLH:IsEnabled(), "The plugin is on without a group")

    -- The second round makes sure that the plugin still reacts after it was turned off
    for round = 1, 2 do
        wipe(Sim.sent)
        Sim.JoinGroup()
        assertTrue(PLH:IsEnabled(), "The plugin is off in group " .. round)
        assertNotNil(FindSent(PLH.ACTION_CHECK), "The version check was not sent in group " .. round)

        wipe(Sim.sent)
        Sim.LeaveGroup()
        assertFalse(PLH:IsEnabled(), "The plugin is still on after leaving group " .. round)
        assertNil(FindSent(PLH.ACTION_CHECK), "A version check was sent when leaving group " .. round)
    end
end)

test("sends bids to Personal Loot Helper users", function()
    Sim.LeaveGroup()
    Sim.StartDungeon()
    local owner, link = PLR.Unit.FullName("Thrynn"), Sim.GetLink(Sim.HAMMER)
    ReceivePLH(("VERSION~ ~%s~2.08"):format(owner), "Thrynn")
    assertEquals("2.08", PLR:GetCompAddonUser("Thrynn", PLH.NAME))

    ReceivePLH(("TRADE~%d~%s~%s"):format(Sim.HAMMER, owner, link), "Thrynn")
    local roll = PLR.Roll.Find(nil, "Thrynn", link)
    assertNotNil(roll, "The roll was not created")

    roll:Bid(PLR.Roll.BID_NEED)
    Sim.Tick(5)
    assertEquals(("REQUEST~%d~%s~MAIN SPEC"):format(Sim.HAMMER, owner), FindSent(PLH.ACTION_REQUEST))
end)

test("tells Personal Loot Helper users that they won an item", function()
    Sim.LeaveGroup()
    Sim.StartDungeon()
    local winner = PLR.Unit.FullName("Thrynn")
    ReceivePLH(("VERSION~ ~%s~2.08"):format(winner), "Thrynn")

    local roll = PLR.Roll.Add(PLR.Item.FromLink(Sim.GetLink(Sim.HAMMER), "player", nil, nil, true), "player")
    roll:Start()
    Sim.Tick(5)
    assertNotNil(FindSent(PLH.ACTION_TRADE), "The item was not offered")

    ReceivePLH(("REQUEST~%d~%s~MAIN SPEC"):format(Sim.HAMMER, PLR.Unit.FullName("player")), "Thrynn")
    assertEquals(PLR.Roll.BID_NEED, roll.bids.Thrynn)

    roll:End("Thrynn")
    Sim.Tick(5)
    local offer = FindSent(PLH.ACTION_OFFER)
    assertNotNil(offer, "The winner was not told")
    assertEquals(winner, offer:match("[^~]+$"))
end)

test("hides the frame of an ended roll when leaving the group", function()
    Sim.LeaveGroup()
    Sim.StartDungeon()
    local roll = Sim.ReceiveRoll(Sim.HAMMER, "Thrynn")
    roll:End("Thrynn")
    local frame = roll:GetRollFrame()
    assertTrue(frame ~= nil and frame:IsShown(), "The roll frame is not shown")

    Sim.LeaveGroup()
    assertFalse(frame:IsShown(), "The roll frame is still shown")
end)

test("clears the inspect queue and cache when leaving the group", function()
    local Inspect = PLR.Inspect
    Sim.LeaveGroup()
    Sim.StartDungeon()
    assertNotNil(Inspect.queue.Thrynn, "Thrynn is not queued")
    assertNotNil(Inspect.timer, "The inspect loop is not running")
    Inspect.Update("Thrynn")
    assertNotNil(Inspect.cache.Thrynn, "Thrynn is not cached")

    Sim.LeaveGroup()
    assertNil(next(Inspect.queue), "The queue is not empty")
    assertNil(next(Inspect.cache), "The cache is not empty")
    assertNil(Inspect.timer, "The inspect loop is still running")
    assertEquals(0, Inspect.lastQueued)
end)

test("rebuilds an open rolls window when a plugin adds or removes a player column", function()
    Sim.StartDungeon()
    local roll = Sim.ReceiveRoll(Sim.HAMMER, "Thrynn")
    roll:Bid(PLR.Roll.BID_NEED)
    PLR.GUI.Rolls.Show()
    PLR.GUI.Rolls.open[roll.id] = true
    PLR.GUI.Rolls.Update()

    local function HasColumn()
        local found = false
        local function Search(widget)
            found = found or widget.label and widget.label:GetText() == "SIMCOLUMN"
            for _, child in ipairs(widget.children or {}) do Search(child) end
        end
        Search(PLR.GUI.Rolls.frames.scroll)
        return found
    end

    PLR.GUI.PlayerColumns:Add("simColumn", function() return 1 end, "SIMCOLUMN")
    Sim.Tick(5)
    local added = HasColumn()
    PLR.GUI.PlayerColumns:Remove("simColumn")
    Sim.Tick(5)

    assertTrue(added, "The column is not shown")
    assertFalse(HasColumn(), "The column is still shown")
end)

test("keeps working after it was turned off and on", function()
    PLR:Disable()
    Sim.StartDungeon()
    assertNil(Sim.ReceiveRoll(Sim.CLOAK, "Thrynn"), "A roll was added while the addon is off")
    PLR:Enable()
    Sim.Tick(5)
    assertEquals(PLR.STATE_TRACKING, PLR.state)

    local changes = 0
    local listener = LibStub("AceEvent-3.0"):Embed({})
    listener:RegisterMessage(PLR.Roll.EVENT_CHANGE, function() changes = changes + 1 end)
    assertNotNil(Sim.ReceiveRoll(Sim.CLOAK, "Thrynn"), "Rolls of other players are not received")
    listener:UnregisterAllMessages()
    assertTrue(changes > 0, "The windows are not updated")
end)
