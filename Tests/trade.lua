local Item, Roll, Trade, Util = PLR.Item, PLR.Roll, PLR.Trade, PLR.Util

---Set the distance to other players.
local function SetDistance(canTrade, canFollow)
    Sim.Replace("CheckInteractDistance", function(_, type)
        return type == Util.INTERACT_TRADE and canTrade or type == Util.INTERACT_FOLLOW and canFollow or false
    end)
end

---Add a roll the player's item was won in.
local function AddWonRoll(itemID, winner)
    local roll = Sim.AddOwnRoll(itemID, {})
    roll.status, roll.winner = Roll.STATUS_DONE, winner
    return roll
end

test("trades with players in range", function()
    Sim.JoinGroup()
    local trades, follows = Sim.Spy("InitiateTrade"), Sim.Spy("FollowUnit")
    SetDistance(true, true)
    Trade.Initiate("Thrynn")
    assertEquals("Thrynn", trades[1][1])
    assertEquals("player", follows[#follows][1])
    assertNil(Trade.timers.follow)
end)

test("follows players until they are in range", function()
    Sim.JoinGroup()
    local trades, follows = Sim.Spy("InitiateTrade"), Sim.Spy("FollowUnit")
    Sim.Return(PLR.Unit, "IsFollowing", true)
    SetDistance(false, true)
    Trade.Initiate("Thrynn")
    assertEquals("Thrynn", follows[#follows][1])
    Sim.Tick(15)
    assertCount(0, trades)
    SetDistance(true, true)
    Sim.Tick(30)
    assertCount(1, trades)
    assertNil(Trade.timers.follow)
end)

test("gives up when the player stops following", function()
    Sim.JoinGroup()
    local trades = Sim.Spy("InitiateTrade")
    Sim.Spy("FollowUnit")
    Sim.Return(PLR.Unit, "IsFollowing", false)
    SetDistance(false, true)
    Trade.Initiate("Thrynn")
    Sim.Tick(15)
    assertNil(Trade.timers.follow)
    assertCount(0, trades)
end)

test("puts won items into the trade window", function()
    Sim.JoinGroup()
    AddWonRoll(Sim.CLOAK, "Thrynn")
    AddWonRoll(Sim.HELM, "Kazzara")
    AddWonRoll(Sim.RING, "Thrynn").traded = "Thrynn"
    Sim.Return(Item, "GetPosition", 0, 3, true)
    Sim.Replace(PLR.Unit, "Name", function(unit) return unit == "NPC" and "Thrynn" or unit end)
    local pickups, clicks = Sim.Spy(C_Container, "PickupContainerItem"), Sim.Spy("ClickTradeButton")
    Trade:TRADE_SHOW()
    assertEquals("Thrynn", Trade.target)
    assertTableEquals({ { 0, 3 } }, pickups)
    assertTableEquals({ { 1 } }, clicks)
end)

test("does not use the slot for items that are not traded", function()
    Sim.JoinGroup()
    for _ = 1, 8 do AddWonRoll(Sim.CLOAK, "Thrynn") end
    Sim.Return(Item, "GetPosition", 0, 3, true)
    Sim.Replace(PLR.Unit, "Name", function(unit) return unit == "NPC" and "Thrynn" or unit end)
    Sim.Spy(C_Container, "PickupContainerItem")
    local clicks = Sim.Spy("ClickTradeButton")
    Trade:TRADE_SHOW()
    assertCount(6, clicks)

    -- The last slot only shows an item, for example to enchant it
    local roll = AddWonRoll(Sim.HELM, "Thrynn")
    Sim.Return("GetTradePlayerItemLink", roll.item.link)
    Trade:TRADE_PLAYER_ITEM_CHANGED(nil, 7)
    Trade.End()
    assertNil(roll.traded)
end)

test("marks items as traded after a successful trade", function()
    Sim.JoinGroup()
    local own, other = AddWonRoll(Sim.CLOAK, "Thrynn"), Roll.Add(Sim.GetLink(Sim.HELM), "Thrynn", 1, 1)
    other.status, other.winner, other.isWinner = Roll.STATUS_DONE, "Uther", true
    Trade.target = "Thrynn"
    Sim.Return("GetTradePlayerItemLink", own.item.link)
    Sim.Return("GetTradeTargetItemLink", other.item.link)
    A_Admin.FireEvent("TRADE_PLAYER_ITEM_CHANGED", 1)
    A_Admin.FireEvent("TRADE_TARGET_ITEM_CHANGED", 1)
    A_Admin.FireEvent("TRADE_CLOSED")
    A_Admin.FireEvent("TRADE_CLOSED")
    assertNil(own.traded)
    Sim.Tick(25)
    assertEquals("Thrynn", own.traded)
    assertEquals("Uther", other.traded)
    assertNil(Trade.target)
end)

test("does not mark items as traded after a canceled trade", function()
    Sim.JoinGroup()
    local roll = AddWonRoll(Sim.CLOAK, "Thrynn")
    Trade.target = "Thrynn"
    Trade.items.player[1] = roll.item.link
    A_Admin.FireEvent("TRADE_CLOSED")
    A_Admin.FireEvent("TRADE_REQUEST_CANCEL")
    Sim.Tick(25)
    assertNil(roll.traded)
end)

test("only offers trades with a reason", function()
    Sim.JoinGroup()
    Sim.Return("IsGuildMember", false)
    Sim.Return(PLR.Unit, "IsFriend", false)
    Sim.Return(PLR.Unit, "IsClubMember", false)
    local roll = Roll.Add(Sim.GetLink(Sim.CLOAK), "Thrynn")
    roll.item.eligible = { Thrynn = true, Kazzara = true }
    assertFalse(Trade.ShouldInitTrade(roll))
    roll.winner, roll.isWinner = "Uther", true
    assertFalse(Trade.ShouldInitTrade(roll))
    roll.posted = 1
    assertTrue(Trade.ShouldInitTrade(roll))
    roll.posted = nil
    Sim.Return(PLR.Unit, "IsFriend", true)
    assertTrue(Trade.ShouldInitTrade(roll))
end)
