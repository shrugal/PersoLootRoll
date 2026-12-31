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
    -- Addon messages sent since the last call to Sim.StartDungeon, as { event, target, msg }
    sent = {},
}

hooksecurefunc(PLR.Comm, "Send", function(event, msg, target) tinsert(Sim.sent, { event, target, msg }) end)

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

---Join a group with other players.
function Sim.JoinGroup()
    A_Admin.SetPartySize(4)
    A_Admin.SetPartyMember(1, "Thrynn", 2, 80)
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
    A_Admin.SetPartySize(4)
    A_Admin.SetPartyMember(1, "Thrynn", 2, 80)
    A_Admin.SetInstanceInfo("Ara-Kara, City of Echoes", "party", 23, 5)
    A_Admin.FireEvent("ZONE_CHANGED_NEW_AREA")
    for _, roll in pairs(CopyTable(PLR.rolls, true)) do
        if type(roll) == "table" and roll.item then roll:Clear() end
    end
    Sim.Tick(5)
    wipe(Sim.sent)
end

---Receive an addon message from a group member.
---@param event string
---@param data table
---@param sender string
function Sim.Receive(event, data, sender)
    A_Admin.FireEvent("CHAT_MSG_ADDON", PLR.Comm.GetPrefix(event), PLR:Serialize(data), "PARTY", sender)
    Sim.Tick(5)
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
