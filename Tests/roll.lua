local Comm, Item, Roll, Session, Unit, Util = PLR.Comm, PLR.Item, PLR.Roll, PLR.Session, PLR.Unit, PLR.Util

---Let the player or someone else be the masterlooter of the whole group.
local function SetMasterlooter(ml, rules)
    Sim.Replace(Session, "masterlooter", ml)
    Sim.Replace(Session, "rules", rules or {})
    Sim.Replace(Session, "masterlooting", { Thrynn = ml, Kazzara = ml, Sylvanas = ml, Jaina = ml })
end

---Count the events of rolls until the end of the test.
local function CountEvents()
    local events, SendMessage = {}, PLR.SendMessage
    Sim.Replace(PLR, "SendMessage", function(self, event, ...)
        events[event] = (events[event] or 0) + 1
        return SendMessage(self, event, ...)
    end)
    return events
end

---Start a roll for an item of the player that everyone can use.
local function StartOwnRoll(eligible)
    local roll = Sim.AddOwnRoll(Sim.CLOAK, eligible or { Uther = true, Thrynn = true, Kazzara = true })
    roll:Start()
    Sim.Tick(2)
    return roll
end

---@return table
local function GetUpdateData(info, item)
    return Mixin({
        owner = "Thrynn", ownerId = 7, itemOwnerId = 7, status = Roll.STATUS_PENDING, timeout = 60,
        item = Mixin({ link = Sim.GetLink(Sim.CLOAK), owner = "Thrynn", eligible = 1 }, item)
    }, info)
end

-------------------------------------------------------
--                        CRUD                       --
-------------------------------------------------------

test("gets rolls by their ID and their frame ID", function()
    local roll = Sim.AddOwnRoll()
    assertEquals(roll, Roll.Get(roll.id))
    assertEquals(roll, Roll.Get(roll:GetPlrId()))
    assertNil(Roll.Get(12345))
    assertNil(Roll.Get(nil))
    assertTrue(Roll.IsPlrId(roll:GetPlrId()))
    assertFalse(Roll.IsPlrId(roll.id))
end)

test("finds rolls", function()
    local link = Sim.GetLink
    local function New(id, ownerId, owner, itemOwnerId, itemOwner, item, status)
        return { id = id, ownerId = ownerId, owner = owner, itemOwnerId = itemOwnerId, status = status, item = { id = item, owner = itemOwner, link = link(item), infoLevel = 1 } }
    end
    local R, D, P = Roll.STATUS_RUNNING, Roll.STATUS_DONE, Roll.STATUS_PENDING
    local rolls = {
        New(1, 1, "Uther", 1, "Uther", Sim.HELM, R),
        New(2, 2, "Uther", 2, "Uther", Sim.HAMMER, D),
        New(3, 1, "Thrynn", 1, "Thrynn", Sim.CLOTH_HELM, R),
        nil,
        New(5, 3, "Kazzara", 3, "Kazzara", Sim.LEATHER_HELM, P),
        New(6, 4, "Kazzara", 4, "Kazzara", Sim.WARGLAIVE, D),
        New(7, 5, "Jaina", 7, "Uther", Sim.CLOAK, D),
        New(8, 6, "Jaina", 2, "Thrynn", Sim.RING, D),
    }
    Sim.Replace(PLR, "rolls", rolls)

    for _, case in ipairs({
        -- By ID and owner
        { 1, { 1, "player" } }, { 2, { 2, "player" } }, { 3, { 1, "Thrynn" } }, { 5, { 3, "Kazzara" } },
        { 6, { 4, "Kazzara" } }, { 7, { 5, "Jaina" } }, { 8, { 6, "Jaina" } }, { nil, { 4, "player" } }, { nil, { 2, "Thrynn" } },
        -- By owner and item
        { 1, { nil, "player", link(Sim.HELM) } }, { 3, { nil, "Thrynn", link(Sim.CLOTH_HELM) } }, { 6, { nil, "Kazzara", Sim.WARGLAIVE } },
        { 7, { nil, "Jaina", link(Sim.CLOAK) } }, { 8, { nil, "Jaina", { link = link(Sim.RING), infoLevel = 1 } } },
        { nil, { nil, "player", link(Sim.CLOAK) } }, { nil, { nil, "Thrynn", link(Sim.RING) } },
        -- By item owner and their ID
        { 1, { nil, nil, nil, 1, "player" } }, { 3, { nil, nil, nil, 1, "Thrynn" } }, { 5, { nil, nil, nil, 3, "Kazzara" } },
        { 7, { nil, nil, nil, 7, "player" } }, { 8, { nil, nil, nil, 2, "Thrynn" } },
        { nil, { nil, nil, nil, 3, "player" } }, { nil, { nil, nil, nil, 7, "Jaina" } },
        -- By status
        { 1, { 1, "player", nil, nil, nil, R } }, { 2, { 2, "player", nil, nil, nil, D } }, { nil, { 1, "player", nil, nil, nil, D } },
        { nil, { 1, "Thrynn", nil, nil, nil, P } },
    }) do
        assertEquals(case[1] and rolls[case[1]], Roll.Find(unpack(case[2], 1, 6)))
    end

    assertEquals(rolls[8], Roll.FindWhere("ownerId", 6, "owner", "Jaina"))
    assertEquals(rolls[3], Roll.FindWhere({ id = 3 }))
    assertNil(Roll.FindWhere({ id = 4 }))
    assertNil(Roll.FindWhere({ id = 1, owner = "Thrynn" }))
end)

test("adds rolls for own items and items of others", function()
    Sim.StartDungeon()
    local events = CountEvents()
    local own = Roll.Add(Sim.GetLink(Sim.HELM), "player")
    assertTrue(own.isOwner and own.item.isOwner)
    assertEquals(own.id, own.ownerId)
    assertEquals(own.id, own.itemOwnerId)
    assertEquals(Roll.STATUS_PENDING, own.status)
    assertTableEquals({}, own.bids)

    local other = Roll.Add(Sim.GetLink(Sim.HELM), "Thrynn", 2, 3, 60, true)
    assertEquals(own.id + 1, other.id)
    assertFalse(other.isOwner)
    assertEquals(2, other.ownerId)
    assertEquals(3, other.itemOwnerId)
    assertEquals(60, other.timeout)
    assertTrue(other.disenchant)
    assertEquals(2, events[Roll.EVENT_ADD])
end)

test("clears old rolls", function()
    Sim.StartDungeon()
    local old, new = Sim.AddOwnRoll(), Sim.AddOwnRoll(Sim.HELM)
    old.created = time() - Roll.CLEAR - 1
    Roll.Clear()
    assertNil(PLR.rolls[old.id])
    assertEquals(Roll.STATUS_CANCELED, old.status)
    assertEquals(new, PLR.rolls[new.id])
end)

-------------------------------------------------------
--                   Status updates                  --
-------------------------------------------------------

test("creates a roll from a status update once", function()
    Sim.StartDungeon()
    local events = CountEvents()
    assertTrue(Roll.Update(GetUpdateData(), "Thrynn"))
    local roll = Roll.Find(7, "Thrynn")
    assertEquals(Roll.STATUS_PENDING, roll.status)
    assertEquals(60, roll.timeout)
    assertTrue(Roll.Update(GetUpdateData(), "Thrynn"))
    assertEquals(1, events[Roll.EVENT_ADD])
end)

test("only accepts new rolls from the item owner or the masterlooter", function()
    Sim.StartDungeon()
    assertFalse(Roll.Update(GetUpdateData(), "Kazzara"))
    assertNil(Roll.Find(7, "Thrynn"))

    PLR.db.profile.onlyMasterloot = true
    assertFalse(Roll.Update(GetUpdateData(), "Thrynn"))
    SetMasterlooter("Kazzara")
    assertTrue(Roll.Update(GetUpdateData({ owner = "Kazzara" }), "Kazzara"))
    local roll = Roll.Find(7, "Kazzara")
    assertEquals("Thrynn", roll.item.owner)
    assertTrue(roll:HasMasterlooter())
end)

test("ignores status updates from others", function()
    Sim.StartDungeon()
    Roll.Update(GetUpdateData(), "Thrynn")
    assertFalse(Roll.Update(GetUpdateData({ status = Roll.STATUS_CANCELED }), "Kazzara"))
    assertEquals(Roll.STATUS_PENDING, Roll.Find(7, "Thrynn").status)
end)

test("follows a roll of someone else through its life", function()
    Sim.StartDungeon()
    PLR.db.profile.ui.showRollFrames = false
    local now = time()
    Roll.Update(GetUpdateData(), "Thrynn")
    local roll = Roll.Find(7, "Thrynn")
    Roll.Update(GetUpdateData({ status = Roll.STATUS_RUNNING, started = now, timeout = 80 }), "Thrynn")
    assertEquals(Roll.STATUS_RUNNING, roll.status)
    assertEquals(now, roll.started)
    assertEquals(80, roll.timeout)

    Roll.Update(GetUpdateData({
        status = Roll.STATUS_DONE, started = now, winner = "Kazzara", bids = { Kazzara = 1, Jaina = 2 }, rolls = { Kazzara = 50, Jaina = 60 }
    }), "Thrynn")
    assertEquals(Roll.STATUS_DONE, roll.status)
    assertEquals("Kazzara", roll.winner)
    assertTableEquals({ Kazzara = 1, Jaina = 2 }, roll.bids)
    assertTableEquals({ Kazzara = 50, Jaina = 60 }, roll.rolls)

    Roll.Update(GetUpdateData({ status = Roll.STATUS_DONE, started = now, winner = "Kazzara", traded = "Kazzara" }), "Thrynn")
    assertEquals("Kazzara", roll.traded)

    -- The owner starts it again
    Roll.Update(GetUpdateData({ status = Roll.STATUS_PENDING }), "Thrynn")
    assertEquals(Roll.STATUS_PENDING, roll.status)
    assertNil(roll.winner)
    assertNil(roll.traded)
    assertTableEquals({}, roll.bids)

    Roll.Update(GetUpdateData({ status = Roll.STATUS_CANCELED }), "Thrynn")
    assertEquals(Roll.STATUS_CANCELED, roll.status)
end)

test("only believes the winner and the item owner that an item was traded", function()
    Sim.StartDungeon()
    PLR.db.profile.ui.showRollFrames = false
    local function NewRoll()
        for _, roll in pairs(CopyTable(PLR.rolls, true)) do roll:Clear() end
        -- The masterlooter Thrynn gives away an item of Kazzara to Sylvanas
        SetMasterlooter("Thrynn")
        local data = GetUpdateData({ status = Roll.STATUS_DONE, started = time(), winner = "Sylvanas" }, { owner = "Kazzara" })
        Roll.Update(data, "Thrynn")
        data.traded = "Sylvanas"
        return Roll.Find(7, "Thrynn"), data
    end

    local roll, data = NewRoll()
    Roll.Update(data, "Sylvanas")
    assertEquals("Sylvanas", roll.traded)

    roll, data = NewRoll()
    Roll.Update(data, "Kazzara")
    assertEquals("Sylvanas", roll.traded)

    roll, data = NewRoll()
    data.traded = "Jaina"
    Roll.Update(data, "Jaina")
    assertNil(roll.traded)
end)

test("declares interest when the owner missed it", function()
    Sim.StartDungeon()
    PLR.db.profile.ui.showRollFrames = false
    Sim.Return(Item, "ShouldBeBidOn", true)
    Roll.Update(GetUpdateData(nil, { eligible = 0 }), "Thrynn")
    assertEquals(7, Sim.FindSent(Comm.EVENT_INTEREST, "Thrynn").ownerId)
end)

test("sends the status with bids only to those who may see them", function()
    Sim.StartDungeon()
    local roll = StartOwnRoll()
    roll.bids, roll.rolls = { Thrynn = 1 }, { Thrynn = 70 }
    wipe(Sim.sent)
    roll:SendStatus(nil, "Thrynn", true)
    local data = Sim.FindSent(Comm.EVENT_ROLL_STATUS, "Thrynn")
    assertEquals(Unit.FullName("player"), data.owner)
    assertEquals(roll.id, data.ownerId)
    assertEquals(Roll.STATUS_RUNNING, data.status)
    assertEquals(roll.item.link, data.item.link)
    assertEquals(2, data.item.eligible)
    assertNil(data.bids)

    PLR.db.profile.bidPublic = true
    wipe(Sim.sent)
    roll:SendStatus(nil, "Thrynn", true)
    data = Sim.FindSent(Comm.EVENT_ROLL_STATUS, "Thrynn")
    assertTableEquals({ [Unit.FullName("Thrynn")] = 1 }, data.bids)
    assertTableEquals({ [Unit.FullName("Thrynn")] = 70 }, data.rolls)

    -- Test rolls stay private
    wipe(Sim.sent)
    roll.isTest = true
    roll:SendStatus()
    assertCount(0, Sim.sent)
end)

-------------------------------------------------------
--                      Rolling                      --
-------------------------------------------------------

test("runs a roll until everyone has bid", function()
    Sim.StartDungeon()
    local roll = StartOwnRoll()
    assertEquals(Roll.STATUS_RUNNING, roll.status)
    assertNotNil(roll.timers.bid)
    roll:Bid(Roll.BID_PASS)
    roll:Bid(Roll.BID_GREED, "Thrynn", 90)
    assertEquals(Roll.STATUS_RUNNING, roll.status)
    roll:Bid(Roll.BID_NEED, "Kazzara", 10)
    assertEquals(Roll.STATUS_DONE, roll.status)
    assertEquals("Kazzara", roll.winner)
    assertFalse(roll.isWinner)
end)

test("lets the owner keep the item", function()
    Sim.StartDungeon()
    local roll = StartOwnRoll()
    roll:Bid(Roll.BID_NEED)
    assertEquals("Uther", roll.winner)
    assertTrue(roll.isWinner)
    assertEquals("Uther", roll.traded)
end)

test("ends a roll when its time is up", function()
    Sim.StartDungeon()
    local roll = StartOwnRoll()
    roll:Bid(Roll.BID_PASS)
    roll:Bid(Roll.BID_NEED, "Thrynn")
    local fn, ends
    fn, ends = roll.timers.bid.func, roll.timers.bid
    assertNotNil(ends)
    Roll.End(roll, nil, true)
    assertEquals("Thrynn", roll.winner)
    assertNil(roll.timers.bid)
end)

test("does not start a roll outside of a group or for bound items", function()
    local roll = Sim.AddOwnRoll(Sim.CLOAK, { Uther = true })
    roll:Start()
    assertEquals(Roll.STATUS_PENDING, roll.status)
    Sim.StartDungeon()
    roll = Sim.AddOwnRoll(Sim.CLOAK, { Uther = true })
    roll.item.isTradable = false
    roll:Start()
    assertEquals(Roll.STATUS_PENDING, roll.status)
end)

test("schedules rolls and cancels them if nobody needs the item", function()
    Sim.StartDungeon()
    local wanted, unwanted = Sim.AddOwnRoll(Sim.CLOAK, { Thrynn = true }), Sim.AddOwnRoll(Sim.HELM, { Uther = true })
    wanted:Schedule()
    unwanted:Schedule()
    assertEquals(Roll.STATUS_PENDING, wanted.status)
    Sim.Tick(30)
    assertEquals(Roll.STATUS_RUNNING, wanted.status)
    assertEquals(Roll.STATUS_CANCELED, unwanted.status)
end)

test("restarts a roll from scratch", function()
    Sim.StartDungeon()
    local roll = StartOwnRoll()
    assertFalse(roll:CanBeRestarted())
    roll:Bid(Roll.BID_NEED)
    assertTrue(roll:CanBeRestarted())
    roll:Restart()
    assertEquals(Roll.STATUS_RUNNING, roll.status)
    assertNil(roll.bid)
    assertNil(roll.winner)
    assertNil(roll.traded)
    assertTableEquals({}, roll.bids)
end)

test("cancels a roll", function()
    Sim.StartDungeon()
    local roll = StartOwnRoll()
    wipe(Sim.sent)
    roll:Cancel()
    assertEquals(Roll.STATUS_CANCELED, roll.status)
    assertNil(next(roll.timers))
    assertEquals(Roll.STATUS_CANCELED, Sim.FindSent(Comm.EVENT_ROLL_STATUS).status)
    roll:Bid(Roll.BID_NEED, "Thrynn")
    assertNil(roll.bids.Thrynn)
end)

test("adopts a roll", function()
    Sim.StartDungeon()
    local roll = Roll.Add(Sim.GetLink(Sim.CLOAK), "Thrynn")
    roll:Adopt()
    assertTrue(roll.isOwner)
    assertEquals("Uther", roll.owner)
    assertEquals(roll.id, roll.ownerId)
    assertEquals("Thrynn", roll.item.owner)
end)

test("offers the item again when the winner passes", function()
    Sim.StartDungeon()
    local roll = StartOwnRoll()
    roll:Bid(Roll.BID_PASS)
    roll:Bid(Roll.BID_NEED, "Thrynn", 90)
    roll:Bid(Roll.BID_NEED, "Kazzara", 10)
    assertEquals("Thrynn", roll.winner)
    roll:Bid(Roll.BID_PASS, "Thrynn")
    assertEquals("Kazzara", roll.winner)
end)

test("records when an item was traded", function()
    Sim.StartDungeon()
    local events = CountEvents()
    local roll = StartOwnRoll()
    roll:OnTraded("Jaina")
    roll:OnTraded("Jaina")
    assertEquals("Jaina", roll.traded)
    assertEquals(1, events[Roll.EVENT_TRADE])
    assertEquals(Roll.STATUS_CANCELED, roll.status)
end)

-------------------------------------------------------
--                       Awarding                    --
-------------------------------------------------------

test("picks the winner by votes, bids and rolls", function()
    Sim.StartDungeon()
    local roll = Sim.AddOwnRoll()
    for _, case in ipairs({
        { { Thrynn = 1, Kazzara = 2 }, { Thrynn = 5, Kazzara = 90 }, {}, "Thrynn" },
        { { Thrynn = 1, Kazzara = 1 }, { Thrynn = 5, Kazzara = 90 }, {}, "Kazzara" },
        { { Thrynn = 1, Kazzara = 1.1 }, { Thrynn = 5, Kazzara = 90 }, {}, "Thrynn" },
        { { Thrynn = 1, Kazzara = 2, Jaina = 1 }, {}, { Uther = "Kazzara", Jaina = "Kazzara", Thrynn = "Thrynn" }, "Kazzara" },
        { { Thrynn = 4, Kazzara = 3 }, { Thrynn = 99, Kazzara = 1 }, {}, "Kazzara" },
        { { Thrynn = 4 }, {}, {}, nil },
        { {}, {}, {}, nil },
    }) do
        roll.bids, roll.rolls, roll.votes = case[1], case[2], case[3]
        assertEquals(case[4], (roll:DetermineWinner()))
    end
end)

test("breaks ties randomly", function()
    local roll = Sim.AddOwnRoll()
    roll.bids, roll.rolls = { Thrynn = 1, Kazzara = 1, Jaina = 2 }, { Thrynn = 5, Kazzara = 5, Jaina = 5 }
    assertContains({ "Thrynn", "Kazzara" }, (roll:DetermineWinner()))
end)

test("gives items nobody wants to a disenchanter", function()
    Sim.StartDungeon()
    SetMasterlooter("Uther")
    PLR.db.profile.masterloot.rules.disenchanter[GetRealmName()] = { Jaina = true, Faraway = true }
    local roll = Sim.AddOwnRoll()
    roll.status = Roll.STATUS_DONE
    assertTrue(roll:CanBeAwardedRandomly())
    assertEquals("Jaina", (roll:DetermineWinner()))

    PLR.db.profile.masterloot.rules.disenchanter[GetRealmName()] = { Faraway = true }
    roll.bids = {}
    assertFalse(roll:CanBeAwardedRandomly())
end)

test("lets the player award their items", function()
    Sim.StartDungeon()
    PLR.db.profile.awardSelf = true
    local roll = StartOwnRoll()
    roll:Bid(Roll.BID_PASS)
    roll:Bid(Roll.BID_NEED, "Thrynn", 1)
    roll:Bid(Roll.BID_NEED, "Kazzara", 2)
    assertEquals(Roll.STATUS_DONE, roll.status)
    assertNil(roll.winner)
    assertEquals(Roll.ACTION_AWARD, roll:GetActionRequired())
    roll:End("Thrynn")
    assertEquals("Thrynn", roll.winner)
    assertEquals(Roll.ACTION_TRADE, roll:GetActionRequired())
    assertEquals("Thrynn", roll:GetActionTarget())
end)

-------------------------------------------------------
--                    Bids and votes                 --
-------------------------------------------------------

test("knows who can bid", function()
    Sim.StartDungeon()
    local roll = StartOwnRoll({ Uther = true, Thrynn = true, Kazzara = false })
    assertTrue(roll:UnitCanBid("player"))
    assertTrue(roll:UnitCanBid("Thrynn", Roll.BID_NEED))
    assertTrue(roll:UnitCanBid("Kazzara", Roll.BID_NEED))
    assertFalse(roll:UnitCanBid("Kazzara", Roll.BID_NEED, true))
    assertFalse(roll:UnitCanBid("Jaina", Roll.BID_NEED))
    assertFalse(roll:UnitCanBid("Faraway", Roll.BID_NEED))
    assertFalse(roll:UnitCanBid("Thrynn", Roll.BID_DISENCHANT))
    roll.disenchant = true
    assertTrue(roll:UnitCanBid("Thrynn", Roll.BID_DISENCHANT))

    -- Nobody can bid twice, except to pass later
    roll.bids.Thrynn = Roll.BID_NEED
    assertFalse(roll:UnitCanBid("Thrynn", Roll.BID_GREED))
    assertTrue(roll:UnitCanBid("Thrynn", Roll.BID_PASS))
    roll.traded = "Jaina"
    assertFalse(roll:UnitCanBid("Thrynn", Roll.BID_PASS))
    roll.traded, PLR.db.profile.dontShare = nil, true
    assertFalse(roll:UnitCanBid("player"))
end)

test("allows late bids only if everyone else passed", function()
    Sim.StartDungeon()
    local roll = Sim.AddOwnRoll(Sim.CLOAK, { Uther = true, Thrynn = true, Kazzara = true })
    roll.status = Roll.STATUS_DONE
    roll.bids = { Kazzara = Roll.BID_PASS }
    assertTrue(roll:UnitCanBid("Thrynn", Roll.BID_NEED))
    assertFalse(roll:UnitCanBid("Thrynn", Roll.BID_PASS))
    -- A result of 4 is not a pass
    for _, result in ipairs({ 4, 50 }) do
        roll.bids, roll.rolls = { Kazzara = Roll.BID_NEED }, { Kazzara = result }
        assertFalse(roll:UnitCanBid("Thrynn", Roll.BID_NEED))
    end
end)

test("only allows need and pass on items of players without the addon", function()
    Sim.StartDungeon()
    local roll = Roll.Add(Item.FromLink(Sim.GetLink(Sim.CLOAK), "Thrynn", nil, nil, true), "Thrynn")
    roll.item.eligible = { Uther = true }
    assertFalse(roll:UnitCanBid("player", Roll.BID_GREED))
    assertTrue(roll:UnitCanBid("player", Roll.BID_NEED))
    assertTrue(roll:UnitCanBid("player", Roll.BID_PASS))
end)

test("rejects unknown bids", function()
    Sim.StartDungeon()
    local roll = StartOwnRoll()
    roll:Bid(7, "Thrynn")
    assertNil(roll.bids.Thrynn)
end)

test("handles all custom answers of the masterlooter", function()
    Sim.StartDungeon()
    local answers = { "A", "B", "C", "D", "E", "F", "G", "H", Roll.ANSWER_NEED }
    SetMasterlooter("Uther", { answers1 = answers })
    for i, answer in ipairs(answers) do
        local roll = StartOwnRoll()
        roll:Bid(Roll.BID_NEED + i / 10, "Thrynn")
        assertEquals(Roll.BID_NEED + i / 10, roll.bids.Thrynn)
        assertEquals(answer == Roll.ANSWER_NEED and PLR.L and PLR.L["ROLL_BID_1"] or answer == Roll.ANSWER_NEED and roll:GetBidName(1) or answer, roll:GetBidName("Thrynn"))
        roll:Clear()
    end
    -- A normal need bid counts as the answer "Need"
    local roll = StartOwnRoll()
    roll:Bid(Roll.BID_NEED, "Thrynn")
    assertEquals(1.9, roll.bids.Thrynn)
    assertEquals("-", roll:GetBidName("Kazzara"))
end)

test("lets the council vote", function()
    Sim.StartDungeon()
    SetMasterlooter("Uther", { council = { [Unit.FullName("Thrynn")] = true } })
    local roll = StartOwnRoll()
    roll:Vote("Kazzara", "Thrynn")
    roll:Vote("Kazzara", "player")
    roll:Vote("Kazzara", "Jaina")
    assertTableEquals({ Thrynn = "Kazzara", Uther = "Kazzara" }, roll.votes)
    assertEquals("Kazzara", roll.vote)
    assertTrue(roll:UnitIsInvolved("Thrynn"))
    roll.winner = "Kazzara"
    assertFalse(roll:UnitCanVote("Thrynn"))
end)

-------------------------------------------------------
--                     Masterloot                    --
-------------------------------------------------------

test("waits for the masterlooter to start rolls manually", function()
    Sim.StartDungeon()
    SetMasterlooter("Uther")
    local rules = PLR.db.profile.masterloot.rules
    rules.startManually = true
    local roll = Sim.AddOwnRoll(Sim.CLOAK, { Thrynn = true })
    roll:Start()
    assertEquals(Roll.STATUS_PENDING, roll.status)
    roll:Start(true)
    assertEquals(Roll.STATUS_RUNNING, roll.status)

    -- Only start as many rolls at the same time as allowed
    rules.startManually, rules.startLimit = false, 1
    local second = Sim.AddOwnRoll(Sim.HELM, { Thrynn = true })
    assertFalse(second:CanBeRun())
    roll:Cancel()
    Sim.Tick(5)
    assertEquals(Roll.STATUS_RUNNING, second.status)
end)

test("knows rolls of a masterlooter", function()
    Sim.StartDungeon()
    local roll = Sim.AddOwnRoll()
    assertFalse(roll:HasMasterlooter())
    SetMasterlooter("Uther")
    assertTrue(roll:HasMasterlooter() and roll:IsMasterlooter())
    SetMasterlooter("Thrynn")
    assertFalse(roll:HasMasterlooter())
    assertTrue(Roll.Add(Sim.GetLink(Sim.CLOAK), "Thrynn"):HasMasterlooter())
end)

-------------------------------------------------------
--                       Chat                        --
-------------------------------------------------------

test("decides when to use concise messages", function()
    local g = PLR.db.profile.messages.group
    local eligible, hasMasterlooter = 2, false
    local roll = {
        HasMasterlooter = function() return hasMasterlooter end,
        item = { GetNumEligible = function() return eligible end }
    }
    local function Check() return Roll.ShouldBeConcise(roll) end
    Sim.Return(Util, "GetNumDroppedItems", 1)
    Sim.Return(Util, "IsLegacyRun", false)

    g.concise = false
    assertFalse(Check())
    g.concise = true
    assertTrue(Check())
    hasMasterlooter = true
    assertFalse(Check())
    hasMasterlooter = false

    Sim.Return(Util, "GetNumDroppedItems", 2)
    assertFalse(Check())
    eligible = 1
    assertTrue(Check())
    eligible = 2

    Sim.Return(Util, "IsLegacyRun", true)
    for i = 1, 40 do
        Sim.Return("GetNumGroupMembers", i)
        assertEquals(i <= Roll.CONCISE_LEGACY_SIZE, Check())
    end
end)

test("announces rolls with increasing numbers", function()
    Sim.StartDungeon()
    PLR.db.profile.messages.group.concise = false
    local first, second = StartOwnRoll(), StartOwnRoll()
    assertTrue(first:Advertise(true))
    assertTrue(second:Advertise(true))
    assertEquals(1, first.posted)
    assertEquals(2, second.posted)
    assertFalse(first:Advertise(true))
    assertCount(2, Sim.chat)
    assertEquals("PARTY", Sim.chat[1][2])
    assertContains(Sim.chat[1][1], first.item.link)
    assertContains(Sim.chat[2][1], "102")
end)

test("keeps chat messages of a roll", function()
    local roll = Sim.AddOwnRoll()
    roll:AddChat("Hello", "player")
    assertCount(1, roll.chat)
    assertContains(roll.chat[1], "Hello")
end)

-------------------------------------------------------
--                       Timing                      --
-------------------------------------------------------

test("calculates how long a roll takes", function()
    Sim.StartDungeon()
    Sim.Return(Util, "GetNumDroppedItems", 3)
    local base = Roll.TIMEOUT + 3 * Roll.TIMEOUT_PER_ITEM
    assertEquals(base, Roll.CalculateTimeout("player", true))

    PLR.db.profile.chillMode = true
    Sim.Return(PLR, "UnitIsTracking", true)
    assertEquals(base * Roll.TIMEOUT_CHILL_MODE, Roll.CalculateTimeout("Thrynn", true))
    Sim.Return(PLR, "UnitIsTracking", false)
    assertEquals(0, Roll.CalculateTimeout("Thrynn", true))
    PLR.db.profile.awardSelf = true
    assertEquals(0, Roll.CalculateTimeout("player", true))

    SetMasterlooter("Thrynn", { timeoutBase = 10, timeoutPerItem = 2 })
    assertEquals(16, Roll.CalculateTimeout("player", true))
end)

test("extends the time of a roll", function()
    Sim.StartDungeon()
    local roll = StartOwnRoll()
    local timeout = roll.timeout
    roll:ExtendTimeout(timeout - 5)
    assertEquals(timeout, roll.timeout)
    roll:ExtendTimeout(timeout + 5)
    assertEquals(timeout + 5, roll.timeout)
    assertAlmostEquals(timeout + 5, roll:GetTimeLeft(true), 1)

    roll.started = time() - timeout
    roll:ExtendTimeLeft(20)
    assertAlmostEquals(20, roll:GetTimeLeft(true), 1)
    roll:Cancel()
    assertEquals(0, roll:GetTimeLeft(true))
end)

test("knows recent and active rolls", function()
    Sim.StartDungeon()
    local roll = StartOwnRoll()
    assertTrue(roll:IsActive() and roll:IsRecent())
    roll:Bid(Roll.BID_NEED)
    assertFalse(roll:IsActive())
    assertTrue(roll:IsRecent())
    assertFalse(roll:IsRecent(false))
    roll.ended = time() - Roll.TIMEOUT_RECENT - 1
    assertFalse(roll:IsRecent())
end)

-------------------------------------------------------
--                       Actions                     --
-------------------------------------------------------

test("knows what the player has to do", function()
    Sim.StartDungeon()
    local roll = Roll.Add(Item.FromLink(Sim.GetLink(Sim.CLOAK), "Thrynn", nil, nil, true), "Thrynn")
    assertNil(roll:GetActionRequired())
    assertNil(roll:GetActionTarget())
    roll.bids.Uther, roll.bid = Roll.BID_NEED, Roll.BID_NEED
    assertEquals(Roll.ACTION_ASK, roll:GetActionRequired())
    roll.ownerId = 5
    assertEquals(Roll.ACTION_WAIT, roll:GetActionRequired())
    assertEquals("Thrynn", roll:GetActionTarget())
    roll.winner, roll.isWinner = "Uther", true
    assertEquals(Roll.ACTION_TRADE, roll:GetActionRequired())
    assertEquals("Thrynn", roll:GetActionTarget())
    roll.traded = "Uther"
    assertNil(roll:GetActionRequired())
end)
