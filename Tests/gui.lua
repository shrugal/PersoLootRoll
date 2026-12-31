local GUI, Item, Options, Roll, Session, Trade, Unit = PLR.GUI, PLR.Item, PLR.Options, PLR.Roll, PLR.Session, PLR.Trade, PLR.Unit
local AceGUI = LibStub("AceGUI-3.0")

---@return Roll
local function StartOwnRoll(itemID)
    local roll = Sim.AddOwnRoll(itemID or Sim.CLOAK, { Uther = true, Thrynn = true, Kazzara = true })
    roll:Start()
    return roll
end

---A stand-in for a widget with user data.
local function Widget(data)
    return { frame = UIParent, GetUserData = function(_, key) return data[key] end }
end

---@return string[]
local function GetDropdownTexts(dropdown)
    local texts = {}
    for i, item in ipairs(dropdown.items) do texts[i] = item:GetText() end
    return texts
end

local function Click(dropdown, i) dropdown.items[i]:Fire("OnClick") end

-------------------------------------------------------
--                       Helpers                     --
-------------------------------------------------------

test("builds widgets with chained calls", function()
    local parent = GUI("SimpleGroup").SetLayout("List")()
    local label = GUI("Label").setText("Test").AddTo(parent)()
    assertEquals("Test", label.label:GetText())
    assertEquals(label, parent.children[1])
    GUI(label).Toggle(false)
    assertFalse(label.frame:IsShown())
    GUI(label).Toggle(true)
    assertTrue(label.frame:IsShown())
    parent:Release()
end)

test("reverses anchors", function()
    for anchor, reversed in pairs({ TOPLEFT = "BOTTOMRIGHT", BOTTOM = "TOP", RIGHT = "LEFT", CENTER = "CENTER" }) do
        assertEquals(reversed, (GUI.ReverseAnchor(anchor)))
    end
end)

test("has a color for every bid", function()
    for _, bid in ipairs({ Roll.BID_NEED, 1.1, 1.9, Roll.BID_GREED, 2.9, Roll.BID_DISENCHANT, Roll.BID_PASS }) do
        local r, g, b = GUI.RollBidColor(bid)
        for _, val in ipairs({ r, g, b }) do assertTrue(val >= 0 and val <= 1) end
        assertNotNil(b)
    end
    assertEquals(1, (GUI.RollBidColor()))
end)

test("arranges cells in a table", function()
    local parent = GUI("SimpleGroup").SetLayout(nil).SetWidth(310).SetUserData("table", { columns = { 100, { weight = 1 }, 50 }, space = 5 })()
    parent.frame:SetPoint("TOPLEFT")
    parent:SetLayout("PLR_Table")
    parent:PauseLayout()
    local cells = {}
    for i = 1, 5 do
        cells[i] = GUI("SimpleGroup").SetLayout(nil).SetWidth(20).SetHeight(10).AddTo(parent)()
    end
    cells[4]:SetUserData("cell", { colspan = 2, alignH = "end" })
    parent:ResumeLayout()
    parent:DoLayout()

    local left, top = parent.content:GetLeft(), parent.content:GetTop()
    local function AssertPosition(i, x, y)
        assertAlmostEquals(x, cells[i].frame:GetLeft() - left, 0.5)
        assertAlmostEquals(y, top - cells[i].frame:GetTop(), 0.5)
    end
    AssertPosition(1, 0, 0)
    AssertPosition(2, 105, 0)
    AssertPosition(3, 260, 0)
    AssertPosition(4, 235, 15)
    AssertPosition(5, 260, 15)
    parent:Release()
end)

-------------------------------------------------------
--                    Player list                    --
-------------------------------------------------------

test("sorts players by bid, votes, roll and item level", function()
    Sim.StartDungeon()
    local roll = StartOwnRoll()
    roll.item.eligible.Jaina = true
    Sim.Replace(roll.item, "GetLevelForLocation", function(_, unit) return unit == "Uther" and 100 or 200 end)
    roll.bids = { Kazzara = Roll.BID_GREED, Jaina = Roll.BID_GREED }
    roll.votes = { Uther = "Jaina" }
    local function GetNames()
        local names = {}
        for i, player in ipairs(GUI.GetPlayerList(roll)) do names[i] = player.unit end
        return table.concat(names, " ")
    end
    assertEquals("Jaina Kazzara Uther Thrynn", GetNames())

    -- A column that is more important than bids
    GUI.PlayerColumns:Add("sim", function(unit) return unit == "Thrynn" and 5 or nil end, nil, nil, nil, "bid", 0, true)
    local names = GetNames()
    GUI.PlayerColumns:Remove("sim")
    assertEquals("Thrynn Jaina Kazzara Uther", names)
end)

-------------------------------------------------------
--                       Clicks                      --
-------------------------------------------------------

test("asks once whether to whisper players without the addon", function()
    Sim.StartDungeon()
    PLR.db.profile.ui.showRollFrames = false
    for _, button in ipairs({ 1, 2 }) do
        PLR.db.profile.messages.whisper.askPrompted = false
        local roll = Roll.Add(Sim.GetLink(Sim.CLOAK), "Thrynn")
        roll:Start()
        GUI.RollBid(roll, Roll.BID_NEED)
        assertNil(roll.bid)
        local _, dialog = StaticPopup_Visible(GUI.DIALOG_ROLL_WHISPER_ASK)
        local info = StaticPopupDialogs[GUI.DIALOG_ROLL_WHISPER_ASK]
        assertNotNil(dialog)
        if button == 1 then info.OnAccept(dialog, dialog.data) else info.OnCancel(dialog, dialog.data, "clicked") end
        assertEquals(button == 1, PLR.db.profile.messages.whisper.ask)
        assertTrue(PLR.db.profile.messages.whisper.askPrompted)
        assertEquals(Roll.BID_NEED, roll.bid)
        StaticPopup_Hide(GUI.DIALOG_ROLL_WHISPER_ASK)
        roll:Clear()
    end
end)

test("cancels and restarts rolls after confirmation", function()
    Sim.StartDungeon()
    local roll = StartOwnRoll()
    StaticPopupDialogs[GUI.DIALOG_ROLL_CANCEL].OnAccept(nil, roll)
    assertEquals(Roll.STATUS_CANCELED, roll.status)
    StaticPopupDialogs[GUI.DIALOG_ROLL_RESTART].OnAccept(nil, roll)
    assertEquals(Roll.STATUS_RUNNING, roll.status)
end)

test("awards or votes with a click on a player", function()
    Sim.StartDungeon()
    local roll = StartOwnRoll()
    GUI.UnitAwardOrVote(Widget({ roll = roll, unit = "Thrynn" }))
    assertEquals("Thrynn", roll.winner)

    roll = Sim.ReceiveRoll(Sim.HELM, "Kazzara")
    Sim.Replace(roll, "UnitCanVote", function() return true end)
    GUI.UnitAwardOrVote(Widget({ roll = roll, unit = "Thrynn" }))
    assertEquals("Thrynn", roll.vote)
    GUI.UnitAwardOrVote(Widget({ roll = roll, unit = "Thrynn" }))
    assertNil(roll.vote)
end)

test("whispers players and opens the message options", function()
    local tells, opened = Sim.Spy("ChatFrame_SendTell"), Sim.Spy(Options, "Show")
    GUI.UnitClick(Widget({ unit = "Thrynn" }), "OnClick", "LeftButton")
    GUI.UnitClick(Widget({}), "OnClick", "LeftButton")
    assertTableEquals({ { "Thrynn" } }, tells)
    GUI.ChatClick(Widget({ unit = "Thrynn" }), "OnClick", "RightButton")
    assertTableEquals({ { "Messages" } }, opened)
end)

test("puts items in the chat and the dressing room", function()
    local modifier
    Sim.Replace("IsModifiedClick", function(action) return action == modifier end)
    local dressed, inserted = Sim.Spy("DressUpItemLink", function() return true end), Sim.Spy("ChatEdit_InsertLink", function() return true end)
    local label = Widget({ link = Sim.GetLink(Sim.CLOAK) })
    assertNil(GUI.ItemClick(label))
    modifier = "DRESSUP"
    assertTrue(GUI.ItemClick(label))
    modifier = "CHATLINK"
    assertTrue(GUI.ItemClick(label))
    assertCount(1, dressed)
    assertCount(1, inserted)
end)

test("starts a trade with a click on the loot alert", function()
    Sim.StartDungeon()
    local roll = Sim.ReceiveRoll(Sim.CLOAK, "Thrynn")
    Sim.Return("AlertFrame_OnClick", false)
    local trades = Sim.Spy(Trade, "Initiate")
    PLR_LootWonAlertFrame_OnClick({ rollId = roll.id })
    roll.traded = "Uther"
    PLR_LootWonAlertFrame_OnClick({ rollId = roll.id })
    PLR_LootWonAlertFrame_OnClick({ rollId = 999 })
    assertTableEquals({ { "Thrynn" } }, trades)
end)

-------------------------------------------------------
--                      Tooltips                     --
-------------------------------------------------------

test("shows tooltips", function()
    local function GetText() return GameTooltip:IsShown() and GameTooltipTextLeft1:GetText() end
    GUI.TooltipText(Widget({ text = "Hello" }))
    assertEquals("Hello", GetText())
    GUI.TooltipHide()
    assertFalse(GetText())
    GUI.TooltipText(Widget({}))
    assertFalse(GetText())
    GUI.TooltipItemLink(Widget({ link = Sim.GetLink(Sim.CLOAK) }))
    assertTrue(GameTooltip:IsShown())
    GUI.TooltipHide()
    GUI.TooltipChat(Widget({ roll = { chat = { "One", "Two" } } }))
    assertStartsWith(GetText(), WHISPER)
    assertEquals("Two", GameTooltipTextLeft3:GetText())
    GUI.TooltipHide()
end)

-------------------------------------------------------
--                      Dropdowns                    --
-------------------------------------------------------

test("starts and searches for a masterlooter from the dropdown", function()
    Sim.StartDungeon()
    local requests, opened = Sim.Spy(Session, "SendRequest"), Sim.Spy(Options, "Show")
    GUI.ToggleMasterlootDropdown("TOPLEFT", UIParent, "CENTER")
    local dropdown = GUI.dropdownMasterloot
    assertTrue(dropdown:IsShown())
    Click(dropdown, 1)
    assertCount(1, requests)
    Click(dropdown, 2)
    assertTrue(Session.IsMasterlooter())
    Click(dropdown, 3)
    assertTableEquals({ { "Masterloot" } }, opened)
    dropdown:Close()
    assertFalse(dropdown:IsShown())
    Session.SetMasterlooter(nil)
end)

test("offers the custom answers of the masterlooter", function()
    Sim.StartDungeon()
    PLR.db.profile.ui.showRollFrames = false
    local roll = Sim.ReceiveRoll(Sim.CLOAK, "Thrynn")
    GUI.ToggleAnswersDropdown(roll, Roll.BID_NEED, { Roll.ANSWER_NEED, "Main" }, "TOPLEFT", UIParent, "CENTER")
    local dropdown = GUI.dropdownAnswers
    assertTableEquals({ PLR.L and "Need" or NEED, "Main" }, GetDropdownTexts(dropdown))
    Click(dropdown, 2)
    assertAlmostEquals(1.2, roll.bid, 0.001)
    dropdown:Close()
end)

test("awards items from dropdowns", function()
    Sim.StartDungeon()
    local first, second = StartOwnRoll(), StartOwnRoll(Sim.RING)
    first:Bid(Roll.BID_NEED, "Kazzara")
    GUI.ToggleAwardOrVoteDropdown(first, "TOPLEFT", UIParent, "CENTER")
    local dropdown = GUI.dropdownAwardOrVote
    assertCount(4, dropdown.items)
    assertContains(dropdown.items[1]:GetText(), "Kazzara")
    Click(dropdown, 1)
    assertEquals("Kazzara", first.winner)
    dropdown:Close()

    GUI.ToggleAwardUnitDropdown("Thrynn", "TOPLEFT", UIParent, "CENTER")
    dropdown = GUI.dropdownAwardUnit
    local index = FindInTableIf(dropdown.items, function(item) return item:GetText() == second.item.link end)
    Click(dropdown, index)
    assertEquals("Thrynn", second.winner)
    dropdown:Close()
end)
