local Actions, Roll, Trade = PLR.GUI.Actions, PLR.Roll, PLR.Trade

---Get the visible texts of the window, one string per roll.
---@return string[]
local function GetRows()
    local rows, children = {}, Actions.frames.window.children
    for i = 1, #children, 5 do
        rows[#rows + 1] = strjoin(" ", children[i + 1].label:GetText(), children[i + 2].label:GetText(), children[i + 3].label:GetText())
    end
    return rows
end

---@return Roll
local function WinRoll(itemID)
    local roll = Sim.ReceiveRoll(itemID or Sim.CLOAK, "Thrynn")
    roll:End("Uther")
    Sim.Tick(5)
    return roll
end

test("lists items that have to be traded", function()
    Sim.StartDungeon()
    PLR.db.profile.ui.showRollFrames = false
    local won = WinRoll()
    local given = Sim.AddOwnRoll(Sim.RING, { Uther = true, Kazzara = true })
    given:Start()
    given:End("Kazzara")
    Sim.Tick(5)
    assertTrue(Actions.IsShown())
    local rows = GetRows()
    assertCount(2, rows)
    assertContains(rows[1], won.item.link)
    assertContains(rows[1], "Thrynn")
    assertContains(rows[2], "Kazzara")

    won:OnTraded("Uther")
    assertCount(1, GetRows())
    given:OnTraded("Kazzara")
    assertFalse(Actions.IsShown())
end)

test("only opens on its own when the option is on", function()
    Sim.StartDungeon()
    PLR.db.profile.ui.showRollFrames, PLR.db.profile.ui.showActionsWindow = false, false
    WinRoll()
    assertFalse(not not Actions.IsShown())
    Actions.Toggle()
    assertTrue(Actions.IsShown())
    Actions.Toggle()
    assertFalse(Actions.IsShown())
end)

test("trades and hides items with its buttons", function()
    Sim.StartDungeon()
    PLR.db.profile.ui.showRollFrames = false
    local first, second = WinRoll(), WinRoll(Sim.RING)
    Sim.Return(Trade, "ShouldInitTrade", true)
    Actions.Update()
    local trades = Sim.Spy(first, "Trade")
    local buttons = Actions.frames.window.children[5].children
    buttons[2]:Fire("OnClick", "LeftButton")
    assertCount(1, trades)
    buttons[5]:Fire("OnClick", "LeftButton")
    assertTrue(first.hidden)
    assertCount(1, GetRows())
    Actions.frames.hideAllBtn:Fire("OnClick", "LeftButton")
    assertTrue(second.hidden)
    assertFalse(Actions.IsShown())
end)

test("can be moved", function()
    Actions.Show(true)
    local status = PLR.db.profile.gui.actions
    assertTrue(Actions.IsShown() and Actions.moving)
    assertTrue(Actions.anchors.TOPLEFT.frame:IsShown())
    Actions.anchors.TOPLEFT:Fire("OnClick", "LeftButton")
    assertEquals("TOPLEFT", status.anchor)
    local frame = Actions.frames.window.frame
    assertAlmostEquals(frame:GetLeft(), status.h, 1)
    assertAlmostEquals(frame:GetTop() - GetScreenHeight(), status.v, 1)
    Actions.anchors.BOTTOMRIGHT:Fire("OnClick", "LeftButton")
    assertAlmostEquals(frame:GetRight() - GetScreenWidth(), status.h, 1)

    Actions.frames.lockBtn:Fire("OnClick", "LeftButton")
    assertNil(Actions.moving)
    assertFalse(Actions.anchors.TOPLEFT.frame:IsShown())
    -- There is nothing to do
    assertFalse(Actions.IsShown())
end)

test("releases its widgets", function()
    Sim.StartDungeon()
    PLR.db.profile.ui.showRollFrames = false
    WinRoll()
    local button = Actions.frames.closeBtn
    Actions.frames.window:Release()
    assertNil(Actions.frames.window)
    -- Other addons use the same widgets
    assertNil(button.OnRelease)
    WinRoll(Sim.RING)
    assertCount(2, GetRows())
end)
