-- Offline tests: loads the addon in LuaJIT/Lua 5.1 with a stand-in WoW API and real QuestieDB rows
-- (build/fixture_questiedb.lua, from tests/make_fixture.py). Run with tests/run.sh.
-- The window itself is tested in the addon sandbox; this checks the model, details, vendor scan and tooltips.
local ROOT = arg[1] or "."
local VERBOSE = arg[2] == "-v"
local fixture = dofile(ROOT .. "/build/fixture_questiedb.lua")

local failures, checks = 0, 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; io.write("FAIL  ", msg, "\n") elseif VERBOSE then io.write("ok    ", msg, "\n") end
end
local function plain(s)
    return (s:gsub("|T.-|t", function(t)
        return t:find("NotReady") and "[x]" or t:find("Ready") and "[v]" or "[?]"
    end):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"))
end

---------------------------------------------------------------------------
-- Stand-in WoW API
---------------------------------------------------------------------------
local world   -- the fake character, reset by Boot()
local timers, chat, events = {}, {}, {}

local function Stub()
    local obj = {}
    return setmetatable(obj, { __index = function() return function() return nil end end })
end

local function InstallAPI(opts)
    timers, chat, events = {}, {}, {}
    world = {
        faction = "Horde", level = 20, money = 5000,
        skills = { [171] = { name = "Alchemy", rank = 60, maxRank = 75 } },
        known = { [7183] = true, [2329] = true, [3170] = true, [2331] = true, [2330] = true },
        reps = { [93] = { name = "Magram Clan Centaur", reaction = 4 }, [92] = { name = "Gelkis Clan Centaur", reaction = 2 } },
        favor = 30, questsDone = {}, questsInLog = {}, mapID = 1413,
        merchant = nil,
    }
    _G.CreateFrame = function()
        local f = Stub()
        rawset(f, "RegisterEvent", function(_, e) events[e] = events[e] or {} end)
        rawset(f, "SetScript", function(self, _, fn) rawset(self, "onEvent", fn); _G.__eventFrames = _G.__eventFrames or {}; table.insert(_G.__eventFrames, self) end)
        return f
    end
    _G.C_Timer = { After = function(_, fn) table.insert(timers, fn) end }
    _G.GetTime = os.clock
    _G.time = os.time
    _G.date = os.date
    _G.GetBuildInfo = function() return "1.60.1", "70862", "", 16001 end
    _G.strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
    _G.strsplit = function(sep, s)
        local out = {}
        for part in (s .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = part end
        return unpack(out)
    end
    _G.print = function(...) local t = {} for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end chat[#chat + 1] = table.concat(t, " ") end
    _G.SlashCmdList, _G.UISpecialFrames = {}, {}
    _G.UnitLevel = function() return world.level end
    _G.UnitFactionGroup = function() return world.faction end
    _G.UnitRace = function() return "Orc", "Orc", 2 end
    _G.UnitName = function(u) return u == "npc" and (world.merchant and world.merchant.name) or "Tester" end
    _G.UnitGUID = function(u) return u == "npc" and world.merchant and ("Creature-0-1-2-3-%d-0000"):format(world.merchant.npc) or nil end
    _G.GetMoney = function() return world.money end
    _G.Enum = { SpellBookSpellBank = { Player = 0 }, TooltipDataType = { Item = 0 } }
    _G.C_Spell = { GetSpellInfo = function(id) return { name = "Spell " .. id, iconID = 134400 } end,
        GetSpellSubtext = function() return nil end, RequestLoadSpellData = function() end }
    _G.C_SpellBook = { IsSpellKnown = function(id) return world.known[id] == true end }
    _G.C_SkillInfo = { GetSkillLineInfoByID = function(id) return world.skills[id] end }
    _G.C_Reputation = { GetFactionDataByID = function(id) return world.reps[id] end }
    _G.C_CurrencyInfo = { GetCurrencyInfo = function(id) if id == 3402 then return { quantity = world.favor, name = "Merchant's Favor" } end end,
        GetCoinTextureString = function(c) return ("%dc"):format(c) end }
    _G.C_QuestLog = { IsQuestFlaggedCompleted = function(id) return world.questsDone[id] == true end,
        GetLogIndexForQuestID = function(id) return world.questsInLog[id] and 1 or nil end }
    _G.C_Map = { GetAreaInfo = function(id) return "Area" .. id end, GetBestMapForUnit = function() return world.mapID end }
    _G.C_Item = { GetItemInfo = function() return nil end, GetItemIconByID = function() return nil end, RequestLoadItemDataByID = function() end }
    _G.TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) _G.__tooltipHook = fn end }
    _G.GetMerchantNumItems = function() return world.merchant and #world.merchant.items or 0 end
    _G.GetMerchantItemID = function(i) return world.merchant.items[i].id end
    _G.C_MerchantFrame = { GetItemInfo = function(i)
        local it = world.merchant.items[i]
        return { name = it.name, price = it.price, numAvailable = it.stock, hasExtendedCost = it.costs ~= nil }
    end }
    _G.GetMerchantItemCostInfo = function(i) return world.merchant.items[i].costs and #world.merchant.items[i].costs or 0 end
    _G.GetMerchantItemCostItem = function(i, j) local c = world.merchant.items[i].costs[j] return nil, c[2], nil, c[1] end
    _G.MerchantFrame = { IsShown = function() return world.merchant ~= nil end }

    if opts.questie then
        local function store(entity)
            return setmetatable({}, { __index = function(_, field)
                return function(id) local row = fixture[entity][id] return row and row[field] end
            end })
        end
        _G.LibQuestieDB = { Item = store("Item"), Npc = store("Npc"), Quest = store("Quest"), Object = store("Object"),
            RequireContract = function() return true end, readMode = "baked",
            Enum = { raceMaskById = { [1] = 1, [2] = 2, [3] = 4, [4] = 8, [5] = 16, [6] = 32, [7] = 64, [8] = 128 } } }
    else
        _G.LibQuestieDB = nil
    end
end

local function Fire(event, ...)
    for _, f in ipairs(_G.__eventFrames or {}) do
        if rawget(f, "onEvent") then rawget(f, "onEvent")(f, event, ...) end
    end
end

local function RunTimers()
    for _ = 1, 5 do
        local list = timers
        timers = {}
        for _, fn in ipairs(list) do fn() end
        if #timers == 0 then break end
    end
end

local FILES = { "Log.lua", "Core.lua", "Data/Recipes.lua", "Data/Npcs.lua", "Data/Zones.lua", "Data/Subzones.lua", "Player.lua", "Questie.lua",
    "Model.lua", "Detail.lua", "Waypoint.lua", "Merchant.lua", "Tooltip.lua", "UI.lua" }

local function Boot(opts)
    InstallAPI(opts)
    _G.__eventFrames = {}
    _G.MissingRecipesDB, _G.MissingRecipesCharDB, _G.MissingRecipesLog = opts.db, nil, nil
    local ns = {}
    for _, file in ipairs(FILES) do assert(loadfile(ROOT .. "/" .. file))("MissingRecipes", ns) end
    Fire("ADDON_LOADED", "MissingRecipes")
    Fire("PLAYER_LOGIN")
    return ns
end

local function RowFor(ns, spell)
    for _, row in ipairs(ns.Model.Missing(171)) do if row.recipe.spell == spell then return row end end
end

local function DetailText(ns, spell)
    local row = RowFor(ns, spell)
    if not row then return nil end
    return plain(table.concat(ns.Detail.Build(row), "\n"))
end

local function has(text, needle) return text ~= nil and text:find(needle, 1, true) ~= nil end

---------------------------------------------------------------------------
-- With QuestieDB
---------------------------------------------------------------------------
local ns = Boot({ questie = true })
check(ns.recipeCount == 2195, "all 2195 recipes loaded (got " .. tostring(ns.recipeCount) .. ")")
check(ns.Questie.Available(), "QuestieDB detected")

local rows = ns.Model.Missing(171)
local bySpell = {}
for _, row in ipairs(rows) do bySpell[row.recipe.spell] = row end
check(not bySpell[2329] and not bySpell[3170], "known recipes are not listed")
check(not bySpell[7183], "auto-learned recipes are not listed")
check(bySpell[2332] and bySpell[2332].category == ns.Model.Category.READY, "skill 40 trainer recipe is ready at skill 60")
check(bySpell[1250794] and bySpell[1250794].category == ns.Model.Category.SOON, "skill 65 recipe is within reach")
check(bySpell[8240] and bySpell[8240].category == ns.Model.Category.LATER, "skill 90 recipe is later")
check(bySpell[3101] and bySpell[3101].category == ns.Model.Category.READY, "Journeyman rank-up listed and ready at level 20")
local allianceOnly
for _, r in ipairs(ns.Recipes[171]) do if (r.faction or r.side) == "Alliance" then allianceOnly = r.spell end end
check(allianceOnly == nil or not bySpell[allianceOnly], "Alliance-only recipes hidden for a Horde character")
local sorted = true
for i = 2, #rows do if rows[i].recipe.skill < rows[i - 1].recipe.skill then sorted = false end end
check(sorted, "rows sorted by required skill")

-- Drop with a short monster list
local text = DetailText(ns, 1250793)
check(has(text, "Gnarlpine Gardener") and has(text, "Kul Tiras Sailor"), "drop lists the monsters that drop it")
check(has(text, "tradeable") and has(text, "Auction House"), "tradeable recipe offers the Auction House")

-- World drop
text = DetailText(ns, 8240)
check(has(text, "113 kinds of monsters drop it, mostly level") and has(text, "111 of them in Area17"), "many droppers in one zone: zone drop with a level range")
check(not has(text, "World drop"), "a one-zone drop isn't called a world drop")
check(has(text, "In your zone:"), "droppers in your zone are named")
check(has(text, "15 more skill") or has(text, "30 more"), "verdict says how much skill is missing")

-- Vendor with Merchant's Favor, bind on pickup, before visiting
text = DetailText(ns, 1250794)
check(has(text, "Apothecary Durelle <Alchemist>"), "vendor name and title")
check(has(text, "Stock: not checked yet"), "stock unknown before a visit")
check(has(text, "45 Merchant's Favor at the vendor (you have 30)") and has(text, "[x] 45 Merchant's Favor"), "Merchant's Favor checked against what you have")
-- Where to buy it, in the list and the detail: the town from the map overlays (The Crossroads = area 380)
local durelle = RowFor(ns, 1250794)
local src = plain(ns.Model.SourceText(durelle))
check(has(src, "Vendor (Area380, Area17)"), "list says where the vendor is: " .. src)
check(has(text, "Apothecary Durelle <Alchemist> - Area380, Area17"), "detail names the town before the zone")
check(has(durelle.search, "area380"), "search finds recipes by the town they're sold in")
ns.Subzones[248196] = { 380, "The Crossroads", true }
check(has(plain(ns.Model.SourceText(durelle)), "near Area380, Area17"), "just outside a town: near it")
ns.Subzones[248196] = { 380, "The Crossroads" }

-- Not on sale: you opened the vendor and the recipe wasn't listed
local teach = durelle.recipe.teach
local now = os.time()
ns.db.stock[teach] = nil
ns.db.visits[248196] = { at = now, items = 30 }
text = DetailText(ns, 1250794)
check(has(text, "Not on sale when you visited"), "vendor line says it wasn't on sale at your last visit")
check(has(text, "may not be available yet"), "never seen there: may not be available yet")
check(has(text, "Probably not available right now"), "every vendor checked and none had it: warning at the top")
check(not has(text, "Stock: not checked yet"), "no 'not checked yet' for a vendor you visited")
ns.db.stock[teach] = { [248196] = { stock = 1, at = now - 86400, vendor = "Apothecary Durelle" } }
text = DetailText(ns, 1250794)
check(has(text, "probably sold out"), "seen on an earlier visit but not the last: probably sold out")
ns.db.visits[248196].filtered = true
text = DetailText(ns, 1250794)
check(not has(text, "Not on sale") and not has(text, "not available right now"), "vendor window filter on: no claim")
ns.db.visits[248196] = { at = now, items = 30 }
ns.db.stock[teach] = { [248196] = { stock = -1, at = now, vendor = "Apothecary Durelle" } }
text = DetailText(ns, 1250794)
check(not has(text, "Not on sale") and not has(text, "not available right now") and has(text, "Stock: unlimited"), "on sale at the last visit: no warning")
ns.db.stock[teach] = nil
ns.db.visits = {}

-- Visits from before they were saved come from the newest recipe seen at that vendor
ns = Boot({ questie = true, db = { stock = {
    [250996] = { [248196] = { stock = -1, at = 1000, vendor = "Apothecary Durelle" } },
    [250995] = { [248196] = { stock = -1, at = 2000, vendor = "Apothecary Durelle" } } } } })
check(ns.db.visits[248196] and ns.db.visits[248196].at == 2000 and ns.db.visits[248196].derived, "old saves: the last visit is the newest recipe seen there")
check(ns.Merchant.OnSaleAtLastVisit({ teach = 250996 }, 248196) == false, "a recipe last seen before that visit wasn't on sale then")
check(ns.Merchant.OnSaleAtLastVisit({ teach = 250995 }, 248196) == true, "the newest one was")
check(has(text, "bind on pickup"), "bind-on-pickup recipe item")
check(has(text, "+1 vendor for the other faction"), "Alliance vendor hidden and counted for Horde")
check(not has(text, "Auction House"), "no Auction House section for bind-on-pickup")
check(has(text, "[65 more]") == false and has(text, "5 more"), "skill 65 vs 60: 5 more")

-- Visit the vendor: limited stock recorded, alert printed
world.merchant = { npc = 248196, name = "Apothecary Durelle", items = {
    { id = 250381, name = "Recipe: X", price = 0, stock = 1, costs = { { "Merchant's Favor", 45 } } },
    { id = 159, name = "Refreshing Spring Water", price = 25, stock = -1 },
} }
chat = {}
Fire("MERCHANT_SHOW")
RunTimers()
local entry = ns.db.stock[250381] and ns.db.stock[250381][248196]
check(entry and entry.stock == 1 and entry.costs and entry.costs[1].amount == 45, "vendor scan records stock and currency cost")
check(ns.db.stock[159] == nil, "non-recipe items are not recorded")
local alert = plain(table.concat(chat, "\n"))
check(has(alert, "This vendor sells 1 recipe you're missing") and has(alert, "limited, 1 left") and has(alert, "needs Alchemy 65, you have 60"), "vendor alert lists the missing recipe")
text = DetailText(ns, 1250794)
check(has(text, "Stock: limited, 1 when you looked on " .. os.date("%Y-%m-%d")), "detail shows the stock you saw")
check(has(text, "Price: 45 Merchant's Favor"), "detail shows the price you saw")

-- In an instance (a repair bot in a raid) the vendor's GUID and name are secret: no scan, no error
local realSplit, visitsBefore = _G.strsplit, ns.db.visits[248196].at
_G.issecretvalue = function(v) return v == world.secret or v == "Secret Bot" end
_G.strsplit = function(sep, s) if _G.issecretvalue(s) then error("string conversion on a secret string value") end return realSplit(sep, s) end
world.secret = _G.UnitGUID("npc")
ns.db.visits[248196].at = 1
chat = {}
Fire("MERCHANT_SHOW")
Fire("MERCHANT_UPDATE")
RunTimers()
check(ns.db.visits[248196].at == 1, "hidden vendor: nothing recorded")
local errors = 0
for _, line in ipairs(_G.MissingRecipesLog.lines or {}) do if line:find("ERROR", 1, true) then errors = errors + 1 end end
check(errors == 0 and #chat == 0, "hidden vendor: no errors or chat (" .. errors .. " errors, " .. #chat .. " lines)")
world.secret, world.merchant.name = nil, "Secret Bot"
Fire("MERCHANT_SHOW")
RunTimers()
check(ns.db.visits[248196].at > 1 and ns.db.visits[248196].vendor == nil, "only the name hidden: recorded without a name")
_G.issecretvalue, _G.strsplit = nil, realSplit
ns.db.visits[248196].at = visitsBefore
world.merchant = nil

-- Quest + trainer (Camping 101), Horde quests only
text = DetailText(ns, 1230564)
check(has(text, "Camping 101: Alchemy"), "quest name from QuestieDB")
local copies, outdoors = 0, 0
for _ in text:gmatch("%[Camping 101: Alchemy%]") do copies = copies + 1 end
for _ in text:gmatch("%[The Great Outdoors%]") do outdoors = outdoors + 1 end
check(copies == 1, "same-named quest copies merged into one entry (" .. copies .. ")")
check(has(text, "Starts at any of:") and has(text, "Brakk") and has(text, "Kaga Wildhoof"), "every Horde starter of the merged quest listed")
check(not has(text, "Alliance"), "no Alliance quest copies")
check(outdoors == 1, "race-specific prerequisite copies filtered to one (" .. outdoors .. ")")
check(has(text, "Taught by Alchemy trainers for 100c"), "trainer source with cost")

-- Reputation + quest chain + vendor
text = DetailText(ns, 1251732)
check(has(text, "Honored with Magram Clan Centaur (you are Neutral)"), "reputation shows needed and current standing")
check(has(text, "or Exalted with Gelkis Clan Centaur (you are Hostile)"), "alternative reputation shown")
check(has(text, "Do these first:"), "quest prerequisites listed")
check(has(text, "[Broken Tears]") and has(text, "[Magram Alliance]"), "the whole prerequisite chain is listed")
check(not has(text, "one of:"), "single prerequisites aren't shown as alternatives")
local pos1, pos2 = text:find("Magram Alliance", 1, true), text:find("Broken Tears", 1, true)
check(pos1 and pos2 and pos1 < pos2, "prerequisites listed earliest first")
if VERBOSE then io.write("\n---- 1251732 ----\n", text, "\n") end
if VERBOSE then io.write("\n---- 1230564 ----\n", DetailText(ns, 1230564), "\n\n---- 2332 ----\n", DetailText(ns, 2332), "\n") end

-- Trainers: faction and rank filtered
text = DetailText(ns, 2332)
check(has(text, "Taught by Alchemy trainers for 150c"), "trainer cost")
local trainerLines = 0
for line in text:gmatch("[^\n]+") do if line:find("^  %- ") then trainerLines = trainerLines + 1 end end
check(trainerLines >= 2 and trainerLines <= ns.Detail.TRAINER_LIMIT + 1, "trainer list is capped (" .. trainerLines .. " lines)")
check(not has(text, "Ainethil"), "Alliance trainer not listed for Horde")

-- Rank-up
text = DetailText(ns, 3101)
check(has(text, "[v] Character level 10 (you are 20)"), "rank-up level requirement met")
check(has(text, "Rank-up"), "rank-up note")

-- Training cost not affordable
world.money = 50
text = DetailText(ns, 2332)
check(has(text, "[x] Training cost 150c (you have 50c)"), "training cost checked against your money")
world.money = 5000

-- Every missing alchemy recipe builds without errors
local ok, err = pcall(function() for _, row in ipairs(rows) do ns.Detail.Build(row) end end)
check(ok, "every Alchemy recipe detail builds: " .. tostring(err))

-- Filters
local s = ns.db.settings
local passing = 0
s.sources.drop = false
for _, row in ipairs(rows) do if ns.Model.Passes(row, "", s) then passing = passing + 1 end end
local dropOnly = 0
for _, row in ipairs(rows) do if #row.sources == 1 and row.sources[1] == "drop" then dropOnly = dropOnly + 1 end end
check(passing == #rows - dropOnly - (function() local n = 0 for _, r in ipairs(rows) do if r.otherFaction then n = n + 1 end end return n end)(),
    "unticking Drop hides drop-only recipes")
s.sources.drop = true
s.learnableOnly = true
local allReady = true
for _, row in ipairs(rows) do if ns.Model.Passes(row, "", s) and row.category ~= ns.Model.Category.READY then allReady = false end end
check(allReady, "learnable-only filter")
s.learnableOnly = false
check(ns.Model.Passes(bySpell[2332], "spell 2332", s) and not ns.Model.Passes(bySpell[2332], "nope", s), "search matches names")

-- Tooltip line
check(has(plain(ns.Tooltip.Line(250381) or ""), "Missing recipe: needs Alchemy 65 (you have 60)"), "tooltip on a missing recipe item")
world.skills[171].rank = 70
ns.Player.Scan()
check(has(plain(ns.Tooltip.Line(250381) or ""), "you can learn it"), "tooltip when you can learn it")
world.known[1250794] = true
check(ns.Tooltip.Line(250381) == nil, "no tooltip line once known")
check(ns.Tooltip.Line(159) == nil, "no tooltip line on other items")

-- Waypoint link without TomTom or map pins: prints the coordinates
chat = {}
check(ns.Waypoint.FromLink("mrway:1413:49.9:29.6:Apothecary Durelle"), "waypoint link parsed")
check(has(table.concat(chat, "\n"), "Apothecary Durelle is at 49.9, 29.6"), "waypoint falls back to printing coordinates")
local tom
_G.TomTom = { AddWaypoint = function(_, m, x, y, o) tom = { m, x, y, o.title } end }
ns.Waypoint.FromLink("mrway:1413:49.9:29.6:Apothecary Durelle")
check(tom and tom[1] == 1413 and math.abs(tom[2] - 0.499) < 1e-6 and tom[4] == "Apothecary Durelle", "TomTom waypoint used when installed")
_G.TomTom = nil

-- Places: dungeon and map links
local place = ns.Detail.Place(17, 49.93, 29.56, "Durelle")
check(place:find("|Hmrway:", 1, true) ~= nil, "zone with a map gets a waypoint link")
local dungeonArea
for area in pairs(ns.Dungeons) do dungeonArea = area break end
check(not ns.Detail.Place(dungeonArea, 50, 50, "x"):find("|Hmrway:", 1, true), "dungeon coordinates are not a waypoint")

-- Slash commands don't error
chat = {}
SlashCmdList.MISSINGRECIPES("help")
SlashCmdList.MISSINGRECIPES("stock")
SlashCmdList.MISSINGRECIPES("debug")
SlashCmdList.MISSINGRECIPES("alerts off")
check(ns.db.settings.merchantAlert == false, "/mr alerts off")
check(ns.Player.FindProfession("alch") == 171, "/mr alch finds Alchemy")
local errors = 0
for _, line in ipairs(MissingRecipesLog and MissingRecipesLog.lines or {}) do if line:find("ERROR") then errors = errors + 1; io.write("  log: ", line, "\n") end end
check(errors == 0, "no errors in the addon log")

if VERBOSE then
    for _, spell in ipairs({ 1250794, 1251732, 8240 }) do
        print = io.write
        io.write("\n---- ", spell, " ----\n", DetailText(ns, spell) or "(not missing)", "\n")
    end
end

---------------------------------------------------------------------------
-- Without QuestieDB
---------------------------------------------------------------------------
ns = Boot({ questie = false })
check(not ns.Questie.Available(), "works without QuestieDB")
text = DetailText(ns, 1250793)
check(has(text, "Install QuestieDB to see which ones"), "drop asks for QuestieDB")
text = DetailText(ns, 1250794)
check(has(text, "Apothecary Durelle <Alchemist>"), "bundled vendor names work without QuestieDB")
text = DetailText(ns, 1230564)
check(has(text, "Quest 97899") or has(text, "Quest 97"), "quest falls back to its ID")
ok, err = pcall(function() for _, row in ipairs(ns.Model.Missing(171)) do ns.Detail.Build(row) end end)
check(ok, "every Alchemy recipe detail builds without QuestieDB: " .. tostring(err))

-- A skill line the client reports with rank 0 isn't a learned profession
ns = Boot({ questie = true })
world.skills[202] = { name = "Engineering", rank = 0, maxRank = 0 }
ns.Player.Scan()
local profs = ns.Player.Professions()
check(#profs == 1 and profs[1] == 171, "rank 0 skill lines aren't professions")

-- No professions
ns = Boot({ questie = true })
world.skills = {}
ns.Player.Scan()
check(#ns.Player.Professions() == 0 and #ns.Model.Missing(171) == 0, "a character without professions has nothing missing")

io.write(("\n%d checks, %d failed\n"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
