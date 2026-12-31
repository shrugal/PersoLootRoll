local Comm, Roll, Session = PLR.Comm, PLR.Roll, PLR.Session

---@return Roll
local function StartOwnRoll()
    local roll = Sim.AddOwnRoll(Sim.CLOAK, { Uther = true, Thrynn = true })
    roll:Start()
    Sim.Tick(5)
    return roll
end

test("provides data for its roll frames", function()
    Sim.StartDungeon()
    local roll = StartOwnRoll()
    local id = roll:GetPlrId()
    local texture, name, count, quality, _, canNeed, canGreed, canDisenchant = GetLootRollItemInfo(id)
    assertEquals(roll.item.texture, texture)
    assertEquals(roll.item.name, name)
    assertEquals(1, count)
    assertEquals(roll.item.quality, quality)
    assertTrue(canNeed)
    assertTrue(canGreed)
    assertFalse(canDisenchant)
    assertEquals(roll.item.link, GetLootRollItemLink(id))
    assertEquals(roll:GetTimeLeft(), GetLootRollTimeLeft(id))
    -- Rolls that are gone
    assertNil(GetLootRollItemInfo(-999))
    assertNil(GetLootRollTimeLeft(-999))
end)

test("disenchanting needs an enchanter and the permission of the owner", function()
    Sim.StartDungeon()
    local roll = StartOwnRoll()
    local function CanDisenchant() return (select(8, GetLootRollItemInfo(roll:GetPlrId()))) end
    roll.disenchant = true
    Sim.Return(PLR.Unit, "IsEnchanter", false)
    assertFalse(CanDisenchant())
    Sim.Return(PLR.Unit, "IsEnchanter", true)
    assertTrue(CanDisenchant())
end)

test("shows the owner and the choices for own items", function()
    Sim.StartDungeon()
    local roll = StartOwnRoll()
    local frame = roll:GetRollFrame()
    local buttons = PLR.GetLootButtons(frame)
    assertTrue(frame:IsShown() and frame.Highlight:IsShown())
    assertEquals("Uther", frame.Player:GetText())
    assertNotEquals(NEED, buttons.NeedButton.tooltipText)
    assertNotEquals(PASS, buttons.PassButton.tooltipText)

    -- The game uses the same frame for its own rolls
    buttons.PassButton:Click()
    Sim.Tick(5)
    assertEquals(Roll.BID_PASS, roll.bid)
    assertFalse(frame:IsShown() or frame.Player:IsShown() or frame.Highlight:IsShown())
    assertEquals(NEED, buttons.NeedButton.tooltipText)
    assertEquals(PASS, buttons.PassButton.tooltipText)
end)

test("shows waiting rolls when a roll frame gets free", function()
    Sim.StartDungeon()
    local rolls = {}
    for i, id in ipairs({ Sim.CLOAK, Sim.RING, Sim.HELM, Sim.HAMMER, Sim.TRINKET }) do rolls[i] = Sim.ReceiveRoll(id, "Thrynn") end
    assertFalse(rolls[5].shown)
    rolls[1]:Bid(Roll.BID_PASS)
    Sim.Tick(5)
    assertTrue(rolls[5].shown)
    assertNotNil(rolls[5]:GetRollFrame())
end)

test("handles the links in its chat messages", function()
    Sim.StartDungeon()
    local trades = Sim.Spy(PLR.Trade, "Initiate")
    SetItemRef("plrtrade:Thrynn", "", "LeftButton", DEFAULT_CHAT_FRAME)
    assertTableEquals({ { "Thrynn" } }, trades)

    local roll = StartOwnRoll()
    SetItemRef(("plrbid:%d:Thrynn:2"):format(roll.id), "", "LeftButton", DEFAULT_CHAT_FRAME)
    assertEquals(Roll.BID_GREED, roll.bids.Thrynn)
    SetItemRef(("plrbid:%d:Jaina:2"):format(roll.id), "", "LeftButton", DEFAULT_CHAT_FRAME)
    assertNil(roll.bids.Jaina)
end)

test("shows tooltips for hidden messages", function()
    local link = Comm.GetTooltipLink("Some: text", "Title"):match("|H(.-)|h")
    ChatFrame1:GetScript("OnHyperlinkEnter")(ChatFrame1, link, "")
    assertTrue(GameTooltip:IsShown())
    assertEquals("Title", GameTooltipTextLeft1:GetText())
    assertEquals("Some: text", GameTooltipTextLeft2:GetText())
    ChatFrame1:GetScript("OnHyperlinkLeave")(ChatFrame1)
    assertFalse(GameTooltip:IsShown())
end)

test("removes its hooks when it is turned off", function()
    PLR.DisableHooks()
    assertFalse(PLR:IsHooked("GetLootRollItemInfo"))
    assertFalse(PLR:IsHooked("SetItemRef"))
    assertFalse(PLR:IsHooked(GroupLootFrame1, "OnShow"))
    PLR.EnableHooks()
    assertTrue(PLR:IsHooked("GetLootRollItemInfo"))
    assertTrue(PLR:IsHooked(GroupLootFrame1, "OnShow"))
end)
