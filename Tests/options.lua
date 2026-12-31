local Options, Session, Util = PLR.Options, PLR.Session, PLR.Util
local Registry, Dialog = LibStub("AceConfigRegistry-3.0"), LibStub("AceConfigDialog-3.0")
local CLUB = "77"

---@param suffix string?
---@return table
local function GetOptions(suffix)
    return Registry:GetOptionsTable("PersoLootRoll" .. (suffix or ""), "dialog", "Sim-1.0")
end

---Call a function for every option of an options table.
---@param options table
---@param fn function
local function Walk(options, fn, ...)
    for key, option in pairs(options.args) do
        local info = { ... }
        tinsert(info, key)
        info.arg, info.option, info.type = option.arg, option, option.type
        fn(option, info)
        if option.args then Walk(option, fn, ...) end
    end
end

---Let the player be in a community with the given description.
---@param description string
---@param isGuild boolean?
---@param canWrite boolean?
---@return table info
local function SetClub(description, isGuild, canWrite)
    local info = { clubId = CLUB, name = "Raiders", clubType = isGuild and Enum.ClubType.Guild or Enum.ClubType.Character, description = description }
    Sim.Replace(C_Club, "GetClubInfo", function(id) if id == CLUB then return info end end)
    Sim.Return(C_Club, "GetClubPrivileges", { canSetDescription = canWrite or false })
    PLR.db.char.masterloot.clubId = CLUB
    return info
end

-------------------------------------------------------
--                       Tables                      --
-------------------------------------------------------

test("builds valid options tables", function()
    for _, suffix in ipairs({ "", " Messages", " Masterloot", " Profiles" }) do
        assertType("table", GetOptions(suffix).args)
        assertNotNil(Options.categories[suffix == "" and "General" or suffix:sub(2)])
    end
end)

test("saves and shows every toggle and range", function()
    Sim.Return(PLR, "CheckState", nil)
    local count = 0
    for _, suffix in ipairs({ "", " Messages", " Masterloot" }) do
        Walk(GetOptions(suffix), function(option, info)
            local val
            if option.type == "toggle" and info[1] ~= "enable" then
                val = not option.get(info)
            elseif option.type == "range" then
                val = option.get(info) == option.max and option.min or option.max
            end
            if val ~= nil then
                option.set(info, val)
                assertEquals(val, option.get(info))
                count = count + 1
            end
        end)
    end
    assertTrue(count > 30)
    LibStub("LibDBIcon-1.0"):Show("PersoLootRoll")
    PersoLootRollIconDB.hide = nil
end)

test("saves and shows every choice of the multiselects", function()
    Sim.Return(PLR, "CheckState", nil)
    SetClub("", false)
    for _, suffix in ipairs({ "", " Messages", " Masterloot" }) do
        Walk(GetOptions(suffix), function(option, info)
            if option.type == "multiselect" then
                local values = type(option.values) == "function" and option.values() or option.values
                for key in pairs(values) do
                    local val = not option.get(info, key)
                    option.set(info, key, val)
                    assertEquals(val, not not option.get(info, key))
                end
            end
        end)
    end
end)

test("turns the addon off and on", function()
    local option = GetOptions().args.enable
    option.set({}, false)
    assertFalse(PLR:IsEnabled())
    assertFalse(PLR.db.profile.enabled)
    option.set({}, true)
    assertTrue(PLR:IsEnabled())
end)

test("chat options turn their dependent options on and off", function()
    local args = GetOptions(" Messages").args.shouldChat.args
    local group, whisper = PLR.db.profile.messages.group, PLR.db.profile.messages.whisper
    for i in ipairs(Options.groupKeys) do args.groupGroupType.set({}, i, false) end
    assertFalse(group.announce)
    args.groupAnnounce.set({}, true)
    assertTrue(group.groupType.raid)

    whisper.ask = true
    for i in ipairs(Options.targetKeys) do args.whisperTarget.set({}, i, false) end
    assertFalse(not not whisper.ask)
    args.whisperAsk.set({}, true)
    assertTrue(whisper.ask and whisper.askPrompted and whisper.target.other)
end)

test("saves custom messages", function()
    local args = GetOptions(" Messages").args.customMessages.args.default.args
    local option, info = args.MSG_ROLL_START, { "customMessages", "default", "MSG_ROLL_START" }
    local default = option.get(info)
    assertTrue(option.validate(info, "%s for %d"))
    assertFalse(option.validate(info, "%s for %d and %s"))
    option.set(info, "Roll %s with %d")
    assertEquals("Roll %s with %d", option.get(info))
    -- The default text is not saved
    option.set(info, default)
    assertNil(PLR.db.profile.messages.lines[PLR.Locale.DEFAULT].MSG_ROLL_START)
    option.set(info, "")
    assertEquals(default, option.get(info))
end)

test("reads lists of names and answers", function()
    local args = GetOptions(" Masterloot").args
    for _, option in ipairs({ args.approval.args.whitelist, args.council.args.whitelist, args.rules.args.disenchanter }) do
        option.set({}, "Thrynn, Jaina;Kazzara")
        assertEquals("Jaina, Kazzara, Thrynn", option.get({}))
        option.set({}, "Jaina")
        assertEquals("Jaina", option.get({}))
    end
    for key, name in pairs({ needAnswers = NEED, greedAnswers = GREED }) do
        local option = args.rules.args[key]
        option.set({}, "Best in slot,  Upgrade, ," .. name)
        assertEquals("Best in slot, Upgrade, " .. name, option.get({}))
        assertCount(3, PLR.db.profile.masterloot.rules[key])
        option.set({}, "1,2,3,4,5,6,7,8,9,10")
        assertCount(9, PLR.db.profile.masterloot.rules[key])
    end
end)

test("opens the options", function()
    local opened = Sim.Spy(Settings, "OpenToCategory")
    Options.Show()
    Options.Show("Masterloot")
    Options.Show("Unknown")
    assertTableEquals({ { Options.categories.General }, { Options.categories.Masterloot } }, opened)
end)

-------------------------------------------------------
--                   Custom options                  --
-------------------------------------------------------

test("adds and syncs options of plugins", function()
    local synced
    Options.CustomOptions:Add("sim", Options.CAT_GENERAL, "sim", function()
        return { type = "group", name = "Sim", args = {} }
    end, function(data, isImport) synced = { data, isImport } end)
    local general, masterloot = Options.RegisterGeneral(), Options.RegisterMasterloot()
    Options.SyncCustomOptions({ 1 }, true)
    Options.CustomOptions:Remove("sim")
    assertEquals("Sim", general.args.sim.name)
    assertNil(masterloot.args.sim)
    assertTableEquals({ { 1 }, true }, synced)
end)

-------------------------------------------------------
--             Community import/export               --
-------------------------------------------------------

test("converts rules to text and back", function()
    for _, case in ipairs({
        { "bidPublic", true, "true" },
        { "bidPublic", false, "false" },
        { "timeoutBase", 45, 45 },
        { "needAnswers", { "Main", "Off" }, "Main, Off" },
        { "councilRanks", { 1, "Officer" }, "1, Officer" },
        { "epgpAwardBefore", "BIDS", "BIDS" },
    }) do
        local name, val, text = unpack(case)
        assertEquals(text, Options.EncodeParam(name, val))
        local decoded = Options.DecodeParam(name, tostring(text))
        if type(val) == "table" then assertTableEquals(val, decoded) else assertEquals(val, decoded) end
    end
    assertTrue(Options.DecodeParam("bidPublic", "Yes"))
    assertNil(Options.DecodeParam("unknown", ""))
end)

test("knows where it can save rules", function()
    for _, case in ipairs({ { false, false, false, false }, { false, true, false, true }, { true, true, true, true } }) do
        SetClub("", case[1], case[2])
        local canWrite, hasPrivilege = Options.CanWriteToClub(CLUB)
        assertEquals(case[3], canWrite)
        assertEquals(case[4], hasPrivilege)
    end
    assertNil(Options.CanWriteToClub("1"))
end)

test("updates only its own lines in the description of a community", function()
    SetClub("Welcome!\n" .. Options.DIVIDER .. "\nPLR-timeout-base: 30\nPLR-bid-public: true\nBye", false, true)
    assertEquals(30, Options.ReadFromClub(CLUB, "timeoutBase"))
    assertTableEquals({ timeoutBase = 30, bidPublic = true }, Options.ReadFromClub(CLUB))

    local text, canWrite = Options.WriteToClub(CLUB, { timeoutBase = 60, startLimit = 2 })
    assertTrue(canWrite)
    assertEquals("Welcome!\n" .. Options.DIVIDER .. "\nPLR-START-LIMIT: 2\nPLR-timeout-base: 60\nBye", text)
    assertTrue(Options.WriteToClub(CLUB, { timeoutBase = 30, bidPublic = true }))
end)

test("saves rules in the guild info and loads them again", function()
    local info = SetClub("Welcome!", true, true)
    Sim.Replace("SetGuildInfoText", function(text) info.description = text end)
    Sim.Replace(Util, "GetClubRanks", function() return { "Master", "Officer", "Member" } end)
    local ml, realm = PLR.db.profile.masterloot, GetRealmName()
    ml.rules.timeoutBase, ml.rules.votePublic = 55, true
    ml.rules.needAnswers = { "Main", "Off" }
    ml.rules.disenchanter[realm] = { Jaina = true }
    ml.council.roles.raidleader = true
    ml.council.clubs[CLUB] = { ranks = { [2] = true } }
    ml.council.whitelists[realm] = { Thrynn = true }
    Options.ExportRules()
    assertStartsWith(info.description, "Welcome!")
    assertContains(info.description, "PLR-TIMEOUT-BASE: 55")
    assertNil(info.description:match("TIMEOUT%-PER%-ITEM"))

    ml.rules.timeoutBase, ml.rules.votePublic, ml.rules.startLimit = 20, false, 5
    ml.rules.needAnswers, ml.rules.disenchanter[realm] = {}, nil
    ml.council.roles, ml.council.clubs[CLUB], ml.council.whitelists[realm] = {}, nil, nil
    Options.ImportRules()
    assertEquals(55, ml.rules.timeoutBase)
    assertTrue(ml.rules.votePublic)
    assertEquals(0, ml.rules.startLimit)
    assertTableEquals({ "Main", "Off" }, ml.rules.needAnswers)
    assertTrue(ml.council.roles.raidleader)
    assertTrue(ml.council.clubs[CLUB].ranks[2])
    assertTrue(ml.council.whitelists[realm][PLR.Unit.FullName("Thrynn")])
    assertTrue(ml.rules.disenchanter[realm][PLR.Unit.FullName("Jaina")])
end)

test("shows rules it can't save in a window", function()
    SetClub("Welcome!", false, false)
    PLR.db.profile.masterloot.rules.timeoutBase = 55
    local text
    local Create = LibStub("AceGUI-3.0").Create
    local window
    Sim.Replace(LibStub("AceGUI-3.0"), "Create", function(self, type, ...)
        local widget = Create(self, type, ...)
        if type == "Frame" then window = widget end
        if type == "MultiLineEditBox" then text = widget end
        return widget
    end)
    Options.ExportRules()
    assertContains(text:GetText(), "PLR-TIMEOUT-BASE: 55")
    window:Hide()
end)

test("does nothing without a community", function()
    PLR.db.char.masterloot.clubId = nil
    Options.ImportRules()
    Options.ExportRules()
end)

-------------------------------------------------------
--                     Migration                     --
-------------------------------------------------------

test("moves single options", function()
    local source, dest = { a = 1, b = { x = 1, y = { z = 2 } }, c = 3 }, { b = { old = true } }
    Options.MigrateOption("a", source, dest, nil, "renamed")
    Options.MigrateOption("b", source, dest, true)
    Options.MigrateOption("c", source, dest, nil, nil, nil, true)
    Options.MigrateOption("missing", source, dest)
    Options.MigrateOption("a", nil, dest)
    assertEquals(1, dest.renamed)
    assertEquals(1, dest.b.x)
    assertEquals(2, dest.b.y.z)
    assertTrue(dest.b.old)
    assertNil(source.a)
    assertEquals(3, source.c)
end)

---Migrate options that were saved by an older version.
---@return table profile
---@return table char
local function Migrate(profile, char, factionrealm)
    local db = CopyTable({ profile = PLR.db.profile, char = PLR.db.char, factionrealm = {} })
    MergeTable(db.profile, profile)
    MergeTable(db.char, char or {})
    MergeTable(db.factionrealm, factionrealm or {})
    db.defaults = PLR.db.defaults
    Sim.Replace(PLR, "db", db)
    Options.Migrate()
    return db.profile, db.char
end

test("keeps options of version 4", function()
    local messages = CopyTable(PLR.db.profile.messages)
    messages.enUS = { MSG_ROLL_START = "Hi" }
    Sim.Return(C_Club, "GetGuildClubId", CLUB)
    local profile, char = Migrate({
        version = 4, echo = 1, roll = false, answer = false, suppress = true, ilvlThreshold = 15, pawn = true,
        announce = { lfd = false }, whisper = { group = { raid = false }, target = { friend = true } },
        messages = messages,
        masterlooter = { timeoutBase = 50, answers1 = { "Main" }, council = { raidleader = true, guildmaster = true } }
    }, { version = 3, masterloot = { council = { guildRank = 3, clubId = CLUB } } }, { version = 3, masterlooter = { councilWhitelist = { Jaina = true } } })
    assertEquals(9, profile.version)
    assertEquals(1, profile.messages.echo)
    assertFalse(profile.messages.group.roll)
    assertFalse(profile.messages.group.groupType.lfd)
    assertFalse(profile.messages.whisper.answer)
    assertTrue(profile.messages.whisper.suppress)
    assertFalse(profile.messages.whisper.groupType.raid)
    assertTrue(profile.messages.whisper.target.friend)
    assertEquals("Hi", profile.messages.lines.enUS.MSG_ROLL_START)
    assertEquals(15, profile.filter.ilvlThreshold)
    assertTrue(profile.filter.pawn)
    assertEquals(50, profile.masterloot.rules.timeoutBase)
    assertTableEquals({ "Main" }, profile.masterloot.rules.needAnswers)
    assertTrue(profile.masterloot.council.roles.raidleader)
    assertTrue(profile.masterloot.council.clubs[CLUB].ranks[1])
    assertTrue(profile.masterloot.council.clubs[CLUB].ranks[3])
    assertTrue(profile.masterloot.council.whitelists[GetRealmName()].Jaina)
    assertEquals(5, char.version)
    assertEquals(CLUB, char.masterloot.clubId)
    assertNil(profile.masterlooter)
end)

test("does not change current options", function()
    local before = CopyTable(PLR.db.profile)
    before.version = 9
    assertTableEquals(before, (Migrate({ version = 9 }, { version = 5 }, { version = 4 })))
end)
