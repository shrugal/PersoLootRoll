local Locale = PLR.Locale

local LANGUAGES = { "deDE", "enUS", "esES", "esMX", "frFR", "itIT", "ptBR", "ruRU", "zhCN", "zhTW" }

-- The translations are only part of the finished build, see `run.py --build`.
test("can fill the chat messages of every language", function()
    local wrong = {}
    for _, lang in ipairs(LANGUAGES) do
        for key, default in pairs(Locale.enUS) do
            local args = {}
            for placeholder in default:gmatch("%%[sd]") do tinsert(args, placeholder == "%d" and 101 or "TEXT") end
            -- Messages about items of others also get "him" or "her", which not every language uses
            if key:find("_MASTERLOOT$") and (key:find("WINNER") or key:find("DISENCHANT")) then tinsert(args, "PRONOUN") end
            if key ~= "lang" and #args > 0 and not pcall(Locale.GetLine, key, lang, unpack(args)) then
                tinsert(wrong, ("%s %s: %s"):format(lang, key, Locale[lang][key]))
            end
        end
    end
    assertEquals("", table.concat(wrong, "\n"))
end)

test("falls back to English", function()
    assertEquals("deDE", Locale.GetLocale("deDE").lang)
    assertEquals("enUS", Locale.GetLocale("xxXX").lang)
    assertEquals("enUS", Locale.GetLocale(true).lang)

    local L = setmetatable({ lang = "test" }, Locale.MT)
    assertEquals(Locale.enUS.MSG_ROLL_START, L.MSG_ROLL_START)
    assertEquals("UNKNOWN_LINE", L.UNKNOWN_LINE)
end)

test("fills placeholders", function()
    assertEquals("Ok, ich hab dein Gebot für ITEM registriert.", Locale.GetLine("MSG_ROLL_ANSWER_BID", "deDE", "ITEM"))
    assertEquals(Locale.deDE.MSG_ROLL_ANSWER_BID, Locale.GetLine("MSG_ROLL_ANSWER_BID", "deDE"))
end)

test("knows the language of realms", function()
    Sim.Return(LibStub("LibRealmInfo"), "GetCurrentRegion", "EU")
    assertEquals("deDE", Locale.GetRealmLanguage("Blackhand"))
    assertEquals("enUS", Locale.GetRealmLanguage("Aggramar"))
    assertEquals(Locale.DEFAULT, Locale.GetRealmLanguage("Unknown"))
end)

test("names languages", function()
    assertEquals(LFG_LIST_LANGUAGE_ENUS, Locale.GetLanguageName("enUS"))
    assertEquals("xxXX", Locale.GetLanguageName("xxXX"))
end)

---Everyone but Jaina is from a German realm.
local function SetLanguages()
    Sim.JoinGroup()
    Sim.Return(Locale, "GetRealmLanguage", "deDE")
    Sim.Replace(Locale, "GetUnitLanguage", function(unit) return unit == "Jaina" and "frFR" or "deDE" end)
end

test("talks to players in the realm's language if they share it", function()
    SetLanguages()
    assertEquals("deDE", Locale.GetCommLanguage("Thrynn"))
    assertEquals(Locale.DEFAULT, Locale.GetCommLanguage("Jaina"))
    assertEquals("deDE", Locale.GetCommLocale("Thrynn").lang)
    assertEquals(Locale.deDE.MSG_ROLL, Locale.GetCommLine("MSG_ROLL", "Thrynn"))
end)

test("talks to the group in the realm's language if everyone shares it", function()
    SetLanguages()
    assertEquals(Locale.DEFAULT, Locale.GetCommLanguage())
    Sim.Return(Locale, "GetUnitLanguage", "deDE")
    assertEquals("deDE", Locale.GetCommLanguage())
end)

test("picks words by gender", function()
    Sim.JoinGroup()
    local L = Locale.enUS
    Sim.Return(Locale, "GetUnitLanguage", "enUS")
    Sim.Return("UnitSex", 2)
    assertEquals(L.MSG_HIM, Locale.Gender("Thrynn", "MSG_HER", "MSG_HIM"))
    Sim.Return("UnitSex", 3)
    assertEquals(L.MSG_HER, Locale.Gender("Thrynn", "MSG_HER", "MSG_HIM"))
    assertEquals("Her", Locale.Gender("Thrynn", "MSG_HER", "MSG_HIM", true))
    Sim.Return("UnitSex", 1)
    assertEquals(L.MSG_HER .. "/" .. L.MSG_HIM, Locale.Gender("Thrynn", "MSG_HER", "MSG_HIM"))
end)
