local Comm, Item, Locale, Roll, Session, Unit, Util = PLR.Comm, PLR.Item, PLR.Locale, PLR.Roll, PLR.Session, PLR.Unit, PLR.Util

---Start a roll for an item of the player that Uther, Thrynn and Kazzara can use.
local function StartOwnRoll(itemID)
    local roll = Sim.AddOwnRoll(itemID or Sim.CLOAK, { Uther = true, Thrynn = true, Kazzara = true })
    roll:Start()
    return roll
end

local function Loot(itemID, unit)
    Sim.ReceiveChat("CHAT_MSG_LOOT", LOOT_ITEM:format(unit, Sim.GetLink(itemID)), unit)
end

---@param unit string
---@return string? msg The last whisper to the unit
local function GetWhisper(unit)
    for i = #Sim.chat, 1, -1 do
        if Sim.chat[i][3] == unit then return Sim.chat[i][1] end
    end
end

-------------------------------------------------------
--                        Rolls                      --
-------------------------------------------------------

test("counts random rolls in chat as bids", function()
    Sim.StartDungeon()
    local first, second = StartOwnRoll(), StartOwnRoll(Sim.HELM)
    first.posted, second.posted = 1, 2
    local function Random(unit, result, to) Sim.ReceiveChat("CHAT_MSG_SYSTEM", RANDOM_ROLL_RESULT:format(unit, result, 1, to)) end

    Random("Thrynn", 51, 102)
    assertEquals(Roll.BID_NEED, second.bids.Thrynn)
    assertEquals(50, second.rolls.Thrynn)
    assertNil(first.bids.Thrynn)
    Random("Kazzara", 26, 52)
    assertEquals(Roll.BID_GREED, second.bids.Kazzara)

    -- The last posted item, for normal rolls
    PLR.lastPostedRoll = first
    Random("Thrynn", 70, 100)
    assertEquals(70, first.rolls.Thrynn)
    Random("Kazzara", 5, 20)
    Random("Faraway", 5, 100)
    assertCount(1, first.bids)
end)

test("forgets players who leave the group", function()
    Sim.StartDungeon()
    PLR.db.profile.ui.showRollFrames = false
    local own, other = StartOwnRoll(), Sim.ReceiveRoll(Sim.HELM, "Kazzara")
    own:Bid(Roll.BID_PASS)
    own:Bid(Roll.BID_NEED, "Thrynn")
    PLR.versions.Kazzara = 25
    Sim.ReceiveChat("CHAT_MSG_SYSTEM", ERR_LEFT_GROUP_S:format("Kazzara"))
    assertNil(PLR.rolls[other.id])
    assertNil(PLR.versions.Kazzara)
    -- Everyone else has bid
    assertEquals("Thrynn", own.winner)
end)

-------------------------------------------------------
--                        Loot                       --
-------------------------------------------------------

test("adds rolls for loot of others", function()
    Sim.StartDungeon()
    Loot(Sim.CLOAK, "Thrynn")
    Loot(Sim.CLOAK, "Thrynn")
    Loot(Sim.HEARTHSTONE, "Thrynn")
    Loot(Sim.CLOAK, "Faraway")
    Sim.ReceiveChat("CHAT_MSG_LOOT", LOOT_ITEM_BONUS_ROLL:format("Thrynn", Sim.GetLink(Sim.HELM)), "Thrynn")
    Sim.ReceiveChat("CHAT_MSG_LOOT", CREATED_ITEM:format("Thrynn", Sim.GetLink(Sim.HELM)), "Thrynn")
    assertCount(1, PLR.rolls)
    local roll = Roll.Find(nil, "Thrynn", Sim.GetLink(Sim.CLOAK))
    assertNotNil(roll.timers.schedule)

    -- Other addon users tell us about their loot
    PLR.versions.Kazzara = 25
    Loot(Sim.CLOAK, "Kazzara")
    assertCount(1, PLR.rolls)
end)

test("starts rolls for own loot others can use", function()
    Sim.StartDungeon()
    Sim.Replace(Item, "OnFullyLoaded", function(item, fn)
        item.isTradable = true
        fn()
    end)
    local eligible = true
    Sim.Replace(Item, "GetEligible", function(_, unit)
        if unit then return eligible end
        return { Thrynn = eligible }
    end)
    A_Admin.FireEvent("ITEM_PUSH", 0, 1)
    Loot(Sim.CLOAK, "Uther")
    local roll = Roll.Find(nil, "player", Sim.GetLink(Sim.CLOAK))
    assertEquals(Roll.STATUS_RUNNING, roll.status)
    assertNotNil(Sim.FindSent(Comm.EVENT_ROLL_STATUS))

    eligible = false
    Loot(Sim.HELM, "Uther")
    roll = Roll.Find(nil, "player", Sim.GetLink(Sim.HELM))
    assertEquals(Roll.STATUS_PENDING, roll.status)
    Sim.Tick(30)
    assertEquals(Roll.STATUS_CANCELED, roll.status)

    PLR.db.profile.dontShare = true
    Loot(Sim.RING, "Uther")
    assertEquals(Roll.STATUS_CANCELED, Roll.Find(nil, "player", Sim.GetLink(Sim.RING)).status)
end)

test("ignores loot when not tracking", function()
    Loot(Sim.CLOAK, "Uther")
    assertCount(0, PLR.rolls)
end)

-------------------------------------------------------
--                     Group chat                    --
-------------------------------------------------------

test("understands short answers in group chat", function()
    Sim.StartDungeon()
    PLR.db.profile.messages.group.concise = true
    for _, case in ipairs({ { "+", 1 }, { "NEED", 1 }, { "  need!! ", 1 }, { "-", 4 }, { "pass", 4 }, { "I need a break", nil }, { "", nil } }) do
        local roll = StartOwnRoll()
        roll.posted = 0
        Sim.ReceiveChat("CHAT_MSG_PARTY", case[1], "Thrynn")
        assertEquals(case[2], roll.bids.Thrynn)
        roll:Clear()
    end
end)

test("remembers the last item posted in group chat", function()
    Sim.StartDungeon()
    local roll = StartOwnRoll()
    Sim.ReceiveChat("CHAT_MSG_RAID", "Roll for " .. roll.item.link, "Uther")
    assertEquals(roll, PLR.lastPostedRoll)
    Sim.ReceiveChat("CHAT_MSG_RAID", Sim.GetLink(Sim.HELM), "Uther")
    assertNil(PLR.lastPostedRoll)
end)

-------------------------------------------------------
--                      Whispers                     --
-------------------------------------------------------

test("takes bids by whisper", function()
    Sim.StartDungeon()
    local roll = StartOwnRoll()
    roll:Bid(Roll.BID_PASS)
    Sim.ReceiveChat("CHAT_MSG_WHISPER", "Can I have it?", "Thrynn")
    assertEquals(Roll.BID_NEED, roll.bids.Thrynn)
    assertEquals(Comm.GetChatLine("MSG_ROLL_ANSWER_BID", "Thrynn", roll.item.link), GetWhisper("Thrynn"))
    -- The conversation goes on without the addon
    wipe(Sim.chat)
    Sim.ReceiveChat("CHAT_MSG_WHISPER", "Thanks", "Thrynn")
    assertNil(GetWhisper("Thrynn"))
end)

test("asks which item is meant", function()
    Sim.StartDungeon()
    local first, second = StartOwnRoll(), StartOwnRoll(Sim.RING)
    Sim.ReceiveChat("CHAT_MSG_WHISPER", "Can I have it?", "Thrynn")
    assertEquals(Comm.GetChatLine("MSG_ROLL_ANSWER_AMBIGUOUS", "Thrynn"), GetWhisper("Thrynn"))
    assertNil(first.bids.Thrynn)
    Sim.ReceiveChat("CHAT_MSG_WHISPER", second.item.link, "Thrynn")
    assertEquals(Roll.BID_NEED, second.bids.Thrynn)
end)

test("explains by whisper why a player can't have an item", function()
    Sim.StartDungeon()
    for line, change in pairs({
        MSG_ROLL_ANSWER_NO_SELF = function(roll) roll:Bid(Roll.BID_NEED) end,
        MSG_ROLL_ANSWER_NO_OTHER = function(roll) roll:End("Kazzara") end,
        MSG_ROLL_ANSWER_NOT_TRADABLE = function(roll) roll.item.isTradable, roll.traded = false, "Kazzara" end,
        MSG_ROLL_ANSWER_NOT_ELIGIBLE = function(roll) roll.item.eligible.Thrynn = nil end,
        MSG_ROLL_ANSWER_YES = function(roll) roll:End("Thrynn") end,
    }) do
        PLR.lastWhisperedRoll.Thrynn = nil
        local roll = StartOwnRoll()
        change(roll)
        wipe(Sim.chat)
        Sim.ReceiveChat("CHAT_MSG_WHISPER", roll.item.link, "Thrynn")
        assertEquals(Comm.GetChatLine(line, "Thrynn"), GetWhisper("Thrynn"))
        roll:Clear()
    end
end)

test("does not answer addon users and running conversations", function()
    Sim.StartDungeon()
    local roll = StartOwnRoll()
    PLR.versions.Thrynn = 25
    Sim.ReceiveChat("CHAT_MSG_WHISPER", "Hi", "Thrynn")
    Sim.ReceiveChat("CHAT_MSG_WHISPER_INFORM", "Hello", "Kazzara")
    Sim.ReceiveChat("CHAT_MSG_WHISPER", "Hi", "Kazzara")
    assertNil(GetWhisper("Thrynn"))
    assertNil(GetWhisper("Kazzara"))
    assertNil(next(roll.bids))
end)

test("hides whispers it has handled", function()
    Sim.StartDungeon()
    PLR.db.profile.messages.whisper.suppress = true
    local roll = StartOwnRoll()
    Sim.ReceiveChat("CHAT_MSG_WHISPER", "Can I have it?", "Thrynn", 100)
    assertEquals(Roll.BID_NEED, roll.bids.Thrynn)
    assertTrue(Sim.HasPrinted("Thrynn"))
    local function IsHidden(lineId) return PLR.CHAT_MSG_WHISPER_FILTER(nil, nil, "", "", "", "", "", "", 0, 0, "", 0, lineId) end
    assertTrue(IsHidden(100))
    -- The answer
    assertTrue(IsHidden(101))
    assertFalse(IsHidden(102))
end)

test("starts rolls when the masterlooter is asked by whisper", function()
    Sim.StartDungeon()
    PLR.db.profile.masterloot.rules.startWhisper = true
    Session.SetMasterlooter("player")
    local link = Sim.GetLink(Sim.CLOAK)
    Sim.ReceiveChat("CHAT_MSG_WHISPER", "roll " .. link, "Thrynn")
    local roll = Roll.Find(nil, nil, link, nil, "Thrynn")
    assertNotNil(roll.timers.schedule)
    assertEquals(Comm.GetChatLine("MSG_ROLL_ANSWER_STARTED", "Thrynn"), GetWhisper("Thrynn"))
end)

test("keeps whispers about a won item", function()
    Sim.StartDungeon()
    local roll = StartOwnRoll()
    roll:End("Thrynn")
    PLR.versions.Thrynn = 25
    Sim.ReceiveChat("CHAT_MSG_WHISPER", "Where are you?", "Thrynn")
    Sim.ReceiveChat("CHAT_MSG_WHISPER_INFORM", "Here", "Thrynn")
    assertCount(2, roll.chat)
    assertContains(roll.chat[1], "Where are you?")
end)

-------------------------------------------------------
--                        Items                      --
-------------------------------------------------------

test("follows items that are moved in the bags", function()
    local first, second = Sim.AddOwnRoll(), Sim.AddOwnRoll(Sim.HELM)
    first.item:SetPosition(0, 1)
    second.item:SetPosition(1, 5)
    A_Admin.FireEvent("ITEM_LOCKED", 0, 1)
    A_Admin.FireEvent("ITEM_UNLOCKED", 0, 3)
    assertTableEquals({ 0, 3 }, first.item.position)

    A_Admin.FireEvent("ITEM_LOCKED", 0, 3)
    A_Admin.FireEvent("ITEM_LOCKED", 1, 5)
    A_Admin.FireEvent("ITEM_UNLOCKED", 0, 3)
    A_Admin.FireEvent("ITEM_UNLOCKED", 1, 5)
    assertTableEquals({ 1, 5 }, first.item.position)
    assertTableEquals({ 0, 3 }, second.item.position)
end)

test("handles waiting items when the bags are updated", function()
    local called
    tinsert(Item.queue, { fn = function(...) called = { ... } end, args = { 1, 2 } })
    A_Admin.FireEvent("BAG_UPDATE_DELAYED")
    assertTableEquals({ 1, 2 }, called)
    assertCount(0, Item.queue)
end)

test("remembers the bag of new items", function()
    A_Admin.FireEvent("ITEM_PUSH", 0, 1)
    assertEquals(0, PLR.lastLootedBag)
    A_Admin.FireEvent("ITEM_PUSH", CharacterBag0Slot:GetID() + 1, 1)
    assertEquals(2, PLR.lastLootedBag)
end)

-------------------------------------------------------
--                   Addon messages                  --
-------------------------------------------------------

test("answers version checks", function()
    Sim.StartDungeon()
    PLR.lastVersionCheck = nil
    Sim.Receive(Comm.EVENT_CHECK, nil, "Thrynn")
    assertEquals(PLR.VERSION, Sim.FindSent(Comm.EVENT_VERSION))
    wipe(Sim.sent)
    Sim.Receive(Comm.EVENT_CHECK, nil, "Kazzara")
    assertNil(Sim.FindSent(Comm.EVENT_VERSION))

    Sim.Receive(Comm.EVENT_VERSION, 25.05, "Thrynn")
    assertEquals(25.05, PLR.versions.Thrynn)
    A_Admin.FireEvent("CHAT_MSG_ADDON", "PLRDISABLE", " ", "PARTY", "Thrynn")
    assertFalse(PLR:UnitIsTracking("Thrynn"))
    A_Admin.FireEvent("CHAT_MSG_ADDON", "PLRENABLE", " ", "PARTY", "Thrynn")
    assertTrue(PLR:UnitIsTracking("Thrynn"))
end)

test("receives bids, votes and interest", function()
    Sim.StartDungeon()
    Sim.Replace(Session, "masterlooter", "Uther")
    Sim.Replace(Session, "rules", { council = { [Unit.FullName("Thrynn")] = true } })
    local roll = StartOwnRoll()
    Sim.Receive(Comm.EVENT_BID, { ownerId = roll.id, bid = Roll.BID_GREED }, "Thrynn")
    assertEquals(Roll.BID_GREED, roll.bids.Thrynn)
    Sim.Receive(Comm.EVENT_VOTE, { ownerId = roll.id, vote = Unit.FullName("Kazzara") }, "Thrynn")
    assertEquals("Kazzara", roll.votes.Thrynn)
    Sim.Receive(Comm.EVENT_INTEREST, { ownerId = roll.id }, "Jaina")
    assertTrue(roll.item.eligible.Jaina)
    Sim.Receive(Comm.EVENT_BID, { ownerId = 999, bid = Roll.BID_GREED }, "Thrynn")
end)

test("receives bids of others from the owner", function()
    Sim.StartDungeon()
    PLR.db.profile.ui.showRollFrames = false
    local roll = Sim.ReceiveRoll(Sim.CLOAK, "Thrynn")
    Sim.Receive(Comm.EVENT_BID, { ownerId = Sim.CLOAK, bid = Roll.BID_NEED, roll = 33, fromUnit = Unit.FullName("Jaina") }, "Thrynn")
    assertEquals(Roll.BID_NEED, roll.bids.Jaina)
    assertEquals(33, roll.rolls.Jaina)
    Sim.Receive(Comm.EVENT_BID_WHISPER, { owner = Unit.FullName("Thrynn"), link = roll.item.link }, "Jaina")
    assertEquals(1, roll.whispers)
end)

test("sends rolls to players who reloaded", function()
    Sim.StartDungeon()
    PLR.db.profile.ui.showRollFrames = false
    local own, other = StartOwnRoll(), Sim.ReceiveRoll(Sim.HELM, "Thrynn")
    other:Bid(Roll.BID_NEED)
    wipe(Sim.sent)
    A_Admin.FireEvent("CHAT_MSG_ADDON", "PLRSYNC", " ", "PARTY", "Thrynn")
    assertEquals(own.id, Sim.FindSent(Comm.EVENT_ROLL_STATUS, "Thrynn").ownerId)
    -- They don't know their own roll anymore
    assertNil(other.ownerId)
    assertNil(other.itemOwnerId)
    assertNil(other.bid)
end)

test("reminds of disabled collection filters in legacy runs", function()
    Sim.StartDungeon()
    Sim.Return(Util, "IsLegacyRun", true)
    local infos = Sim.Spy(PLR, "Info")
    PLR.ZONE_CHANGED()
    PLR.ZONE_CHANGED()
    assertCount(1, infos)
    PLR.collectionFilterNoticeShown, PLR.db.profile.filter.transmog = false, true
    PLR.ZONE_CHANGED()
    assertCount(1, infos)
end)
