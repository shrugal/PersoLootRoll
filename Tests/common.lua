-- Shared setup for the tests and screenshots, loaded first because test files run in alphabetical order.
-- This only runs in wow-ui-sim. `A_Admin` is the simulator's API for faking game state.

-- The simulator does not have these functions yet, the real client does.
if not EJ_GetInstanceForMap then
    EJ_GetInstanceForMap = function() return 0 end
end
if not GetMaximumExpansionLevel then
    GetMaximumExpansionLevel = GetExpansionLevel
end

-- The real client accepts names of group members as unit IDs, the simulator only accepts tokens like "party1".
local UnitName, UnitExists = UnitName, UnitExists

local function GetToken(unit)
    if type(unit) ~= "string" or UnitExists(unit) then return unit end
    local name = unit:match("^[^-]+")
    for _, token in ipairs({ "player", "party1", "party2", "party3", "party4" }) do
        if UnitExists(token) and UnitName(token) == name then return token end
    end
    return unit
end

for _, key in ipairs({
    "CanInspect", "CheckInteractDistance", "UnitClass", "UnitExists", "UnitFullName", "UnitGUID", "UnitInParty", "UnitInRaid",
    "UnitIsConnected", "UnitIsGroupLeader", "UnitLevel", "UnitName", "UnitSex"
}) do
    local fn = _G[key]
    _G[key] = function(unit, ...) return fn(GetToken(unit), ...) end
end

-- The simulator makes up data for players it doesn't know, the real client returns nothing.
for _, key in ipairs({ "UnitClass", "UnitFullName", "UnitGUID", "UnitName", "UnitSex" }) do
    local fn = _G[key]
    _G[key] = function(unit, ...) if _G.UnitExists(unit) then return fn(unit, ...) end end
end

-- The simulator only knows the player's GUID here, the real client knows the whole group.
local GetPlayerInfoByGUID = GetPlayerInfoByGUID
_G.GetPlayerInfoByGUID = function(guid)
    for _, token in ipairs({ "party1", "party2", "party3", "party4" }) do
        if _G.UnitExists(token) and _G.UnitGUID(token) == guid then
            local class, classFile = _G.UnitClass(token)
            return class, classFile, "Human", "Human", _G.UnitSex(token), UnitName(token), ""
        end
    end
    local class, classFile, race, raceFile, sex, name, realm = GetPlayerInfoByGUID(guid)
    return class, classFile, race, raceFile, sex, name, name and (realm or "")
end

local UnitIsUnit = UnitIsUnit
_G.UnitIsUnit = function(a, b) return UnitIsUnit(GetToken(a), GetToken(b)) end

-- The simulator runs Lua slower than the game, so raise the addon CPU limit.
SetCVar("luaScriptBucketThrottleMaxMsBurstRestricted", "600000")
SetCVar("luaScriptBucketThrottleMaxMsPerSecondRestricted", "600000")

-- Time only moves when a test calls Sim.Tick.
A_Admin.SetManualClock(0)

Sim = {
    -- Plate items the player can use, a paladin called Uther
    HELM = 211993,
    HAMMER = 229181,
    -- Items for other classes
    CLOTH_HELM = 212074,
    LEATHER_HELM = 212056,
    WARGLAIVE = 229185,
    -- Items everyone can use
    CLOAK = 211988,
    RING = 212447,
    TRINKET = 212449,
    -- Not equippable
    HEARTHSTONE = 6948,
    -- Addon messages sent during the current test, as { event, target, msg }
    sent = {},
    -- Chat messages sent during the current test, as { msg, channel, target }
    chat = {},
    -- Lines printed to the player's chat window during the current test
    printed = {},
}

hooksecurefunc(PLR.Comm, "Send", function(event, msg, target) tinsert(Sim.sent, { event, target, msg }) end)
hooksecurefunc(PLR, "Print", function(_, line) tinsert(Sim.printed, line) end)
C_ChatInfo.SendChatMessage = function(msg, channel, _, target) tinsert(Sim.chat, { msg, channel, target }) end

-------------------------------------------------------
--                       Mocks                       --
-------------------------------------------------------

local NIL, replaced = {}, {}

---Replace a global or a table field until the end of the current test.
---@param obj table|string The table, or the name of a global
---@param key any
---@param val any
function Sim.Replace(obj, key, val)
    if type(obj) ~= "table" then
        obj, key, val = _G, obj, key
    end
    local prev = rawget(obj, key)
    tinsert(replaced, { obj, key, prev == nil and NIL or prev })
    rawset(obj, key, val)
end

---Replace a function until the end of the current test and record its calls.
---@param obj table|string The table, or the name of a global
---@param key any
---@param fn function? Runs in place of the original function
---@return table calls One list of arguments per call
function Sim.Spy(obj, key, fn)
    if type(obj) ~= "table" then
        obj, key, fn = _G, obj, key
    end
    local calls = {}
    Sim.Replace(obj, key, function(...)
        tinsert(calls, { ... })
        if fn then return fn(...) end
    end)
    return calls
end

---Replace a function with one that always returns the same values, until the end of the current test.
---@param obj table|string The table, or the name of a global
---@param key any
function Sim.Return(obj, key, ...)
    local isGlobal = type(obj) ~= "table"
    local vals = isGlobal and { key, ... } or { ... }
    local n = select("#", ...) + (isGlobal and 1 or 0)
    local fn = function() return unpack(vals, 1, n) end
    if isGlobal then Sim.Replace(obj, fn) else Sim.Replace(obj, key, fn) end
end

local function RestoreReplaced()
    for i = #replaced, 1, -1 do
        local obj, key, prev = unpack(replaced[i])
        rawset(obj, key, prev ~= NIL and prev or nil)
        replaced[i] = nil
    end
end

-------------------------------------------------------
--                       Reset                       --
-------------------------------------------------------

---Give a table its old content back, but keep the table and its sub-tables, because the addon holds references to them.
local function RestoreTable(tbl, copy)
    for key in pairs(tbl) do
        if copy[key] == nil then tbl[key] = nil end
    end
    for key, val in pairs(copy) do
        if type(val) == "table" and type(tbl[key]) == "table" then
            RestoreTable(tbl[key], val)
        else
            tbl[key] = type(val) == "table" and CopyTable(val) or val
        end
    end
end

local profile, char = CopyTable(PLR.db.profile), CopyTable(PLR.db.char)
local rollsFilter = CopyTable(PLR.GUI.Rolls.filter)

---Go back to a player who is alone in the open world, with default options and without any rolls.
function Sim.Reset()
    RestoreTable(PLR.db.profile, profile)
    RestoreTable(PLR.db.char, char)
    if not PLR:IsEnabled() then PLR:Enable() end

    A_Admin.SetInstanceInfo("", "none", 0, 5)
    -- Leaving a group clears all rolls. The smallest group is enough, because every change to the group is slow.
    if not IsInGroup() then
        A_Admin.SetPartySize(1)
        A_Admin.FireEvent("GROUP_JOINED", LE_PARTY_CATEGORY_HOME, "Party-0-1")
        Sim.Tick(5)
    end
    Sim.LeaveGroup()

    RestoreTable(PLR.GUI.Rolls.filter, rollsFilter)
    if PLR.GUI.Rolls.frames.window then PLR.GUI.Rolls.frames.window.frame:Hide() end
    PLR.GUI.Actions.Hide()
    PLR.Trade.Clear()
    for i = 1, 4 do _G["StaticPopup" .. i]:Hide() end

    wipe(PLR.Item.playerCache)
    wipe(PLR.Item.queue)
    wipe(PLR.lastLocked)
    PLR.lastLootedBag, PLR.versionNoticeShown, PLR.collectionFilterNoticeShown = nil, false, false
    PLR.Comm.lastWhispered, PLR.Roll.startedManually = nil, nil

    Sim.Tick(5)
    wipe(Sim.sent)
    wipe(Sim.chat)
    wipe(Sim.printed)
end

-- Every test starts from the same state, and its mocks are removed even if it fails.
local addTest = test
function test(name, fn)
    addTest(name, function()
        Sim.Reset()
        local success, err = pcall(fn)
        RestoreReplaced()
        if not success then error(err, 0) end
    end)
end

-------------------------------------------------------
--                       World                       --
-------------------------------------------------------

---Advance the game by n frames of 50 ms.
---@param n number
function Sim.Tick(n)
    for _ = 1, n do A_Admin.AdvanceTime(0.05) end
end

---@param id number
---@return string
function Sim.GetLink(id)
    return (select(2, C_Item.GetItemInfo(id)))
end

---Join a party with a paladin, a warrior, a hunter and a mage.
function Sim.JoinGroup()
    A_Admin.SetPartySize(4)
    A_Admin.SetPartyMember(1, "Thrynn", 2, 80)
    A_Admin.SetPartyMember(2, "Kazzara", 1, 80)
    A_Admin.SetPartyMember(3, "Sylvanas", 3, 80)
    A_Admin.SetPartyMember(4, "Jaina", 8, 80)
    A_Admin.FireEvent("GROUP_JOINED", LE_PARTY_CATEGORY_HOME, "Party-0-1")
    Sim.Tick(5)
end

---Leave the group.
function Sim.LeaveGroup()
    A_Admin.SetPartySize(0)
    A_Admin.FireEvent("GROUP_LEFT", LE_PARTY_CATEGORY_HOME, "Party-0-1")
    Sim.Tick(5)
end

---Enter a dungeon in a full group, without any rolls.
function Sim.StartDungeon()
    Sim.JoinGroup()
    A_Admin.SetInstanceInfo("Ara-Kara, City of Echoes", "party", 23, 5)
    A_Admin.FireEvent("ZONE_CHANGED_NEW_AREA")
    for _, roll in pairs(CopyTable(PLR.rolls, true)) do
        if type(roll) == "table" and roll.item then roll:Clear() end
    end
    Sim.Tick(5)
    wipe(Sim.sent)
    wipe(Sim.chat)
    wipe(Sim.printed)
end

-------------------------------------------------------
--                   Rolls and messages              --
-------------------------------------------------------

---Find an addon message that was sent during the current test.
---@param event string
---@param target string? Only messages to this target
---@return any data The message, unpacked if it contains data
function Sim.FindSent(event, target)
    for _, msg in ipairs(Sim.sent) do
        if msg[1] == event and (not target or msg[2] == target) then
            local success, data = PLR:Deserialize(msg[3] or "")
            return success and data or msg[3] or true
        end
    end
end

---Check if a line that contains the text was printed to the player during the current test.
---@param text string
---@return boolean
function Sim.HasPrinted(text)
    return ContainsIf(Sim.printed, function(line) return line:find(text, 1, true) ~= nil end)
end

---Add a roll for an item of the player, without starting it.
---@param itemID number?
---@param eligible table<string, boolean>? Who can use the item
---@return Roll
function Sim.AddOwnRoll(itemID, eligible)
    local roll = PLR.Roll.Add(PLR.Item.FromLink(Sim.GetLink(itemID or Sim.HAMMER), "player", nil, nil, true), "player")
    roll.item.eligible = eligible
    return roll
end

---Receive an addon message from a group member.
---@param event string
---@param data table
---@param sender string
function Sim.Receive(event, data, sender)
    A_Admin.FireEvent("CHAT_MSG_ADDON", PLR.Comm.GetPrefix(event), PLR:Serialize(data), "PARTY", sender)
    Sim.Tick(5)
end

---Receive a chat message. Only the addon gets it, because the chat window needs functions the simulator doesn't have.
---@param event string
---@param msg string
---@param sender string?
---@param lineId number?
function Sim.ReceiveChat(event, msg, sender, lineId)
    sender = sender or ""
    local frame = LibStub("AceEvent-3.0").frame
    frame:GetScript("OnEvent")(frame, event, msg, sender, "", "", sender, "", 0, 0, "", 0, lineId or 1)
end

---Let a group member start a roll for an item they looted.
---@param itemID number
---@param owner string
---@return table? roll
function Sim.ReceiveRoll(itemID, owner)
    local link = Sim.GetLink(itemID)
    Sim.Receive(PLR.Comm.EVENT_ROLL_STATUS, {
        owner = owner, ownerId = itemID, itemOwnerId = itemID,
        status = PLR.Roll.STATUS_RUNNING, started = time(), timeout = 60,
        item = { link = link, owner = owner, eligible = 1 },
    }, owner)
    return PLR.Roll.Find(itemID, owner)
end
