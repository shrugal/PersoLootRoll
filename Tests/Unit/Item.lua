if not WoWUnit then return end

---@type string
local Name = ...
---@type Addon
local Addon = select(2, ...)
local Item = Addon.Item
local AssertEqual = WoWUnit.AreEqual

local Tests = WoWUnit(Name .. ".Unit.Item")

local DATA = "|Hitem:211993::::::::80:70::3:2:3524:1472:::|h[Helm: Test]|h|r"
-- The client has used named colors since patch 11.1.5
local LINKS = {"|cnIQ4:" .. DATA, "|cffa335ee" .. DATA}

function Tests:GetLinkTest()
    for _,link in ipairs(LINKS) do
        AssertEqual(link, Item.GetLink("Look: " .. link .. " nice"))
        AssertEqual("Look:  nice", (("Look: " .. link .. " nice"):gsub(Item.PATTERN_LINK, "")))
        AssertEqual(true, Item.IsLink(link))
    end
end

function Tests:GetInfoTest()
    for _,link in ipairs(LINKS) do
        AssertEqual(211993, Item.GetInfo(link, "id"))
        AssertEqual(80, Item.GetInfo(link, "linkLevel"))
        AssertEqual(4, Item.GetInfo(link, "quality"))
    end
end

function Tests:GetLinkInfoTest()
    for _,link in ipairs(LINKS) do
        local item = Item.FromLink(link):GetLinkInfo()
        AssertEqual(211993, item.id)
        AssertEqual("item", item.itemType)
        AssertEqual(80, item.linkLevel)
        AssertEqual(4, item.quality)
        AssertEqual(2, item.numBonusIds)
    end
end

function Tests:GetLinkForLevelTest()
    for _,link in ipairs(LINKS) do
        AssertEqual((link:gsub(":80:", ":70:")), (Item.GetLinkForLevel(link, 70)))
    end
end
