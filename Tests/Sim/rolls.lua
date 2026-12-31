test("tracks loot in a dungeon group, but not alone", function()
    Sim.StartDungeon()
    assertEquals(PLR.STATE_TRACKING, PLR.state)

    A_Admin.SetPartySize(0)
    A_Admin.FireEvent("GROUP_LEFT", LE_PARTY_CATEGORY_HOME, "Party-0-1")
    Sim.Tick(5)
    assertEquals(PLR.STATE_ENABLED, PLR.state)
end)

test("inspects the group when tracking starts", function()
    A_Admin.SetPartySize(0)
    A_Admin.FireEvent("GROUP_LEFT", LE_PARTY_CATEGORY_HOME, "Party-0-1")
    Sim.Tick(5)
    PLR.Inspect.Clear()

    Sim.StartDungeon()
    assertNotNil(PLR.Inspect.queue.Thrynn, "Thrynn is not queued")
end)

test("shows a roll frame for a test roll and records the bid", function()
    Sim.StartDungeon()
    PLR.Roll.Test()
    Sim.Tick(5)

    local roll = PLR.rolls[#PLR.rolls]
    local frame = roll:GetRollFrame()
    assertTrue(frame ~= nil and frame:IsShown(), "The roll frame is not shown")
    assertEquals(roll.item.name, frame.Name:GetText())

    PLR.GetLootButtons(frame).NeedButton:Click()
    Sim.Tick(5)
    assertEquals(PLR.Roll.BID_NEED, roll.bid)
    assertFalse(frame:IsShown(), "The roll frame is still shown after bidding")
end)

test("shows the roll of another player and sends the bid", function()
    Sim.StartDungeon()
    local roll = Sim.ReceiveRoll(Sim.HAMMER, "Thrynn")
    assertNotNil(roll, "The roll was not created")
    assertEquals("Thrynn", roll.owner)

    local frame = roll:GetRollFrame()
    assertTrue(frame ~= nil and frame:IsShown(), "The roll frame is not shown")

    wipe(Sim.sent)
    PLR.GetLootButtons(frame).NeedButton:Click()
    Sim.Tick(5)
    assertEquals(PLR.Roll.BID_NEED, roll.bid)
    assertTrue(ContainsIf(Sim.sent, function(msg) return msg[1] == PLR.Comm.EVENT_BID end), "The bid was not sent")
end)

test("lists rolls in the rolls window", function()
    Sim.StartDungeon()
    Sim.ReceiveRoll(Sim.HAMMER, "Thrynn")
    PLR:HandleChatCommand("rolls")
    Sim.Tick(5)

    local frames = PLR.GUI.Rolls.frames
    assertTrue(frames.window ~= nil and frames.window.frame:IsShown(), "The window is not shown")

    local name, found = C_Item.GetItemInfo(Sim.HAMMER), false
    local function Search(widget)
        found = found or widget.label and (widget.label:GetText() or ""):find(name, 1, true) ~= nil
        for _, child in ipairs(widget.children or {}) do Search(child) end
    end
    Search(frames.scroll)
    assertTrue(found, "The item is not listed")
end)

test("leaves the game's own loot rolls alone", function()
    Sim.StartDungeon()
    A_Admin.StartLootRoll(71, 60000, "Example item", 134400, 4, 0, Sim.GetLink(Sim.HELM), { count = 1, canNeed = true, canGreed = true })
    Sim.Tick(5)

    local frame = FindValueInTableIf({ GroupLootFrame1, GroupLootFrame2, GroupLootFrame3, GroupLootFrame4 }, function(f)
        return f:IsShown() and f.rollID == 71
    end)
    assertNotNil(frame, "The roll frame is not shown")
    assertEquals("Example item", frame.Name:GetText())
end)

test("handles loot roll frames with their buttons in a container, as in patch 12.1.7", function()
    Sim.StartDungeon()
    local roll = Sim.ReceiveRoll(Sim.HAMMER, "Thrynn")

    -- The game only uses the first 4 frames
    local frame = CreateFrame("Frame", "GroupLootFrame5", UIParent)
    frame.IconFrame = CreateFrame("Button", nil, frame)
    frame.LootButtonContainer = CreateFrame("Frame", nil, frame)
    for id, key in ipairs({ "NeedButton", "GreedButton" }) do
        local button = CreateFrame("Button", nil, frame.LootButtonContainer)
        button:SetID(id)
        button:SetScript("OnClick", function(self) RollOnLoot(self:GetParent():GetParent().rollID, self:GetID()) end)
        frame.LootButtonContainer[key] = button
    end
    PLR.EnableHooks()
    frame.rollID = roll:GetPlrId()

    -- A right-click opens the custom answers of the masterlooter
    local GetMasterlooter, ToggleAnswersDropdown, answers = PLR.Session.GetMasterlooter, PLR.GUI.ToggleAnswersDropdown, PLR.Session.rules.answers1
    local shownFor
    PLR.Session.GetMasterlooter = function() return "Thrynn" end
    PLR.GUI.ToggleAnswersDropdown = function(r) shownFor = r end
    PLR.Session.rules.answers1 = { "Test" }
    frame.LootButtonContainer.NeedButton:Click("RightButton")
    PLR.Session.GetMasterlooter, PLR.GUI.ToggleAnswersDropdown, PLR.Session.rules.answers1 = GetMasterlooter, ToggleAnswersDropdown, answers
    assertEquals(roll, shownFor)
    assertNil(roll.bid)

    frame.LootButtonContainer.NeedButton:Click("LeftButton")
    frame.rollID = nil
    assertEquals(PLR.Roll.BID_NEED, roll.bid)
end)
