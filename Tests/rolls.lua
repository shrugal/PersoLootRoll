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

-------------------------------------------------------
--                    Rolls window                   --
-------------------------------------------------------

local Roll, Rolls, Session = PLR.Roll, PLR.GUI.Rolls, PLR.Session

---Start a roll for an item of the player that Uther, Thrynn and Kazzara can use.
local function StartOwnRoll(itemID)
    local roll = Sim.AddOwnRoll(itemID or Sim.CLOAK, { Uther = true, Thrynn = true, Kazzara = true })
    roll:Start()
    return roll
end

---Get the widgets of a roll in the rolls window, in the order of its columns.
---@param roll Roll
local function GetRow(roll)
    local children = Rolls.frames.scroll.children
    for i = 10, #children, 10 do
        if tonumber(children[i].label:GetText()) == roll.id then return { unpack(children, i, i + 9) } end
    end
end

---@return number[]
local function GetListedIds()
    local ids = {}
    for i, roll in ipairs(Rolls.GetRolls()) do ids[i] = roll.id end
    return ids
end

test("filters the rolls window", function()
    Sim.StartDungeon()
    PLR.db.profile.ui.showRollFrames = false
    local running, awarded, traded, hidden = StartOwnRoll(), StartOwnRoll(), StartOwnRoll(), StartOwnRoll()
    awarded:End("Thrynn")
    traded:End("Thrynn")
    traded:OnTraded("Thrynn")
    hidden:ToggleVisibility(false)
    local other = Sim.ReceiveRoll(Sim.WARGLAIVE, "Thrynn")
    other.item.eligible = {}

    Rolls.Show()
    assertTableEquals({ running.id, awarded.id }, GetListedIds())
    local boxes = Rolls.frames.filter.children
    local function Check(i, checked) boxes[i]:Fire("OnValueChanged", checked) end
    Check(5, true)
    assertTableEquals({ running.id, awarded.id, traded.id }, GetListedIds())
    Check(6, true)
    assertTableEquals({ running.id, awarded.id, traded.id, hidden.id }, GetListedIds())
    Check(2, true)
    assertCount(5, GetListedIds())
    Check(4, false)
    assertTableEquals({ running.id, hidden.id, other.id }, GetListedIds())
end)

test("shows the state of rolls in the rolls window", function()
    Sim.StartDungeon()
    PLR.db.profile.ui.showRollFrames = false
    local roll = StartOwnRoll()
    Rolls.Show()
    local row = GetRow(roll)
    assertEquals(roll.item.link, row[2].label:GetText())
    assertContains(row[4].label:GetText(), "Uther")
    assertEquals("-", row[5].label:GetText())
    local status = row[6].label:GetText()
    roll:Bid(Roll.BID_GREED)
    roll:End("Thrynn")
    Sim.Tick(5)
    row = GetRow(roll)
    assertNotEquals(status, row[6].label:GetText())
    assertEquals(roll:GetBidName(Roll.BID_GREED), row[7].label:GetText())
    assertContains(row[8].label:GetText(), "Thrynn")
    roll:Clear()
    Sim.Tick(5)
    assertNil(GetRow(roll))
    assertTrue(Rolls.frames.empty.frame:IsShown())
end)

test("bids with the buttons of the rolls window", function()
    Sim.StartDungeon()
    PLR.db.profile.ui.showRollFrames = false
    for i, bid in pairs({ [1] = Roll.BID_NEED, [2] = Roll.BID_GREED, [4] = Roll.BID_PASS }) do
        local roll = Sim.ReceiveRoll(Sim.CLOAK, "Thrynn")
        Rolls.Show()
        Rolls.Update()
        GetRow(roll)[9].children[i]:Fire("OnClick", "LeftButton")
        assertEquals(bid, roll.bid)
        roll:Clear()
    end
end)

test("awards items in the details of a roll after a confirmation", function()
    Sim.StartDungeon()
    PLR.db.profile.ui.showRollFrames = false
    local roll = StartOwnRoll()
    roll:Bid(Roll.BID_NEED, "Kazzara")
    Rolls.Show()
    local row = GetRow(roll)
    local details, buttons = row[10], row[9].children
    assertFalse(details.frame:IsShown())
    buttons[#buttons]:Fire("OnClick", "LeftButton")
    assertTrue(details.frame:IsShown())
    -- 7 header cells, then one row of 7 cells per player
    assertCount(7 + 3 * 7, details.children)
    assertContains(details.children[8].label:GetText(), "Kazzara")
    assertEquals(roll:GetBidName(Roll.BID_NEED), details.children[11].label:GetText())

    details.children[14]:Fire("OnClick", "LeftButton")
    assertNil(roll.winner)
    details.children[14]:Fire("OnClick", "LeftButton")
    assertEquals("Kazzara", roll.winner)
end)

test("shows a single roll after a click on its icon", function()
    Sim.StartDungeon()
    PLR.db.profile.ui.showRollFrames = false
    local first, second = StartOwnRoll(), StartOwnRoll(Sim.RING)
    Rolls.Show()
    local icons = Rolls.frames.items.children
    assertCount(3, icons)
    icons[3]:Fire("OnClick", "LeftButton")
    assertNil(GetRow(first))
    assertTrue(GetRow(second)[10].frame:IsShown())
    icons[1]:Fire("OnClick", "LeftButton")
    assertNotNil(GetRow(first))
end)

test("opens the rolls window for new rolls if the option is on", function()
    Sim.StartDungeon()
    PLR.db.profile.ui.showRollFrames = false
    StartOwnRoll()
    assertFalse(not not Rolls.IsShown())
    PLR.db.profile.ui.showRollsWindow = true
    StartOwnRoll(Sim.RING)
    assertTrue(Rolls.IsShown())
    Rolls.Toggle()
    assertFalse(not not Rolls.IsShown())
end)

test("shows the masterlooter in the rolls window", function()
    Sim.StartDungeon()
    Rolls.Show()
    local children = Rolls.frames.filter.children
    Session.SetMasterlooter("player")
    Sim.Tick(5)
    assertContains(children[8].label:GetText(), "Uther")
    children[8]:Fire("OnEnter")
    assertTrue(GameTooltip:IsShown())
    children[8]:Fire("OnLeave")
    children[7]:Fire("OnClick", "LeftButton")
    assertNil(Session.GetMasterlooter())
end)

test("lists the addon versions of the group", function()
    Sim.StartDungeon()
    PLR.versions.Thrynn = 25.05
    PLR:SetCompAddonUser("Kazzara", "PersonalLootHelper", "2.08")
    Rolls.Show()
    Rolls.buttons.version:Fire("OnEnter")
    local text = ""
    for i = 1, GameTooltip:NumLines() do text = text .. (_G["GameTooltipTextLeft" .. i]:GetText() or "") .. "\n" end
    Rolls.buttons.version:Fire("OnLeave")
    assertContains(text, "25.05")
    assertContains(text, "Kazzara")
end)
