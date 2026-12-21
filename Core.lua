-- Core: namespace, saved variables, events, shared helpers, slash commands.
local addonName, ns = ...

MissingRecipes = ns   -- for /dump and macros
ns.name = addonName
ns.title = "Missing Recipes"
local log = ns.Logger("Core")

ns.MERCHANTS_FAVOR = 3402   -- currency ID of Merchant's Favor (WoW Forever recipe vendors)

local DB_DEFAULTS = {
    version = 1,
    settings = {
        point = { "CENTER", "CENTER", 0, 40 },
        sources = { trainer = true, vendor = true, drop = true, quest = true, other = true },
        learnableOnly = false,     -- list only recipes you could learn right now
        otherFaction = false,      -- list recipes only the other faction can get
        showIgnored = false,
        merchantAlert = true,      -- chat line when a vendor sells recipes you're missing
        tooltip = true,            -- "missing recipe" line on recipe item tooltips
    },
    -- What you saw at vendors: stock[recipeItemID][npcID] = { stock = n (-1 unlimited), price, costs, at, vendor }
    stock = {},
    -- When you last opened each vendor: visits[npcID] = { at, items (all items it listed), filtered (the vendor
    -- window's filter may have hidden some) }. A recipe the data says it sells but missing from that visit is "not on sale".
    visits = {},
}
local CHAR_DEFAULTS = {
    ignored = {},     -- [spellID] = true
    profession = nil, -- last profession shown
}

local function ApplyDefaults(target, defaults)
    for k, v in pairs(defaults) do
        if target[k] == nil then
            if type(v) == "table" then target[k] = {}; ApplyDefaults(target[k], v) else target[k] = v end
        elseif type(v) == "table" and type(target[k]) == "table" then
            ApplyDefaults(target[k], v)
        end
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
local handlers = {}

-- Register a handler. Events this client doesn't have are logged and skipped.
function ns.On(event, fn)
    if not handlers[event] then
        local ok, err = pcall(eventFrame.RegisterEvent, eventFrame, event)
        if not ok then
            log.warn("Event %s not available on this client, handler skipped: %s", event, tostring(err))
            return false
        end
        handlers[event] = {}
    end
    table.insert(handlers[event], fn)
    return true
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then return end
    for i = 1, #list do ns.SafeCall("Event:" .. event, list[i], event, ...) end
end)

-- Internal messages between modules
local listeners = {}
function ns.Listen(msg, fn) listeners[msg] = listeners[msg] or {}; table.insert(listeners[msg], fn) end
function ns.Fire(msg, ...)
    for _, fn in ipairs(listeners[msg] or {}) do ns.SafeCall("Msg:" .. msg, fn, ...) end
end

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
local function StripColors(text) return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
ns.StripColors = StripColors

function ns.Print(msg, ...)
    if select("#", ...) > 0 then msg = msg:format(...) end
    print("|cffe0b050Missing Recipes|r: " .. msg)
    log.info("Chat: %s", StripColors(msg))
end

function ns.After(delay, label, fn) C_Timer.After(delay, function() ns.SafeCall(label, fn) end) end

-- Calls fn at most once per `delay` seconds, at the end of a burst of calls.
function ns.Debounce(delay, label, fn)
    local pending = false
    return function()
        if pending then return end
        pending = true
        ns.After(delay, label, function() pending = false; fn() end)
    end
end

function ns.Color(hex, text) return "|cff" .. hex .. tostring(text) .. "|r" end
ns.GOOD, ns.BAD, ns.WARN, ns.DIM, ns.GOLD, ns.LINK = "40ff40", "ff5050", "ffb040", "909090", "ffd100", "66bbff"

function ns.Money(copper)
    copper = math.floor(copper or 0)
    local coins = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString
    if coins then return coins(copper) end
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. "g" end
    if s > 0 then parts[#parts + 1] = s .. "s" end
    if c > 0 or #parts == 0 then parts[#parts + 1] = c .. "c" end
    return table.concat(parts, " ")
end

-- In instances the client can hide unit names and GUIDs from addons: using such a value is an error.
function ns.IsSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end

-- "Creature-0-1-2-3-<npcID>-<spawn>" -> npcID
function ns.NpcIDFromGUID(guid)
    if ns.IsSecret(guid) or type(guid) ~= "string" then return nil end
    local kind, _, _, _, _, id = strsplit("-", guid)
    if kind == "Creature" or kind == "Vehicle" then return tonumber(id) end
end

function ns.Plural(n, one, many) return n == 1 and one or (many or one .. "s") end

---------------------------------------------------------------------------
-- Loading
---------------------------------------------------------------------------
ns.On("ADDON_LOADED", function(_, name)
    if name ~= addonName then return end
    ns.InitLog()
    MissingRecipesDB = MissingRecipesDB or {}
    ApplyDefaults(MissingRecipesDB, DB_DEFAULTS)
    MissingRecipesCharDB = MissingRecipesCharDB or {}
    ApplyDefaults(MissingRecipesCharDB, CHAR_DEFAULTS)
    ns.db, ns.char = MissingRecipesDB, MissingRecipesCharDB
    local count = 0
    for _, list in pairs(ns.Recipes) do count = count + #list end
    ns.recipeCount = count
    log.info("Loaded %s %s: %d recipes, client %s", addonName,
        tostring(C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(addonName, "Version") or "?"),
        count, tostring((select(1, GetBuildInfo()))))
    ns.Fire("LOADED")
end)

ns.On("PLAYER_LOGIN", function() ns.Fire("LOGIN") end)

---------------------------------------------------------------------------
-- Debug: which APIs this client has (WoW Forever's API isn't fully documented)
---------------------------------------------------------------------------
local API_CHECKS = {
    "C_SkillInfo.GetSkillLineInfoByID|GetSkillLineInfo|GetProfessionInfo",
    "C_SpellBook.IsSpellKnown|IsPlayerSpell|IsSpellKnown", "C_Spell.GetSpellInfo|GetSpellInfo",
    "C_Reputation.GetFactionDataByID|GetFactionInfoByID", "C_CurrencyInfo.GetCurrencyInfo",
    "C_QuestLog.IsQuestFlaggedCompleted|IsQuestFlaggedCompleted", "C_QuestLog.GetLogIndexForQuestID|GetQuestLogIndexByID",
    "C_Map.GetAreaInfo", "C_Map.GetBestMapForUnit", "C_Map.SetUserWaypoint", "C_SuperTrack.SetSuperTrackedUserWaypoint",
    "C_MerchantFrame.GetItemInfo|GetMerchantItemInfo", "GetMerchantItemID", "GetMerchantItemCostInfo",
    "C_Item.GetItemInfo|GetItemInfo", "C_Item.GetItemIconByID", "C_Item.RequestLoadItemDataByID",
    "TooltipDataProcessor.AddTooltipPostCall|GameTooltip.HookScript", "C_EncodingUtil.DeserializeCBOR",
}

local function Resolve(path)
    local value = _G
    for part in path:gmatch("[^%.]+") do
        if type(value) ~= "table" then return nil end
        value = value[part]
    end
    return value
end

function ns.PrintDebug()
    local version, build, _, interface = GetBuildInfo()
    ns.Print("Client %s (build %s), interface %s.", tostring(version), tostring(build), tostring(interface))
    local missing = {}
    for _, check in ipairs(API_CHECKS) do
        local found
        for option in check:gmatch("[^|]+") do
            if Resolve(option) then found = option break end
        end
        print(("  %s %s"):format(found and ns.Color(ns.GOOD, "ok") or ns.Color(ns.BAD, "missing"), found or check))
        if not found then missing[#missing + 1] = check end
    end
    print(("  QuestieDB: %s. TomTom: %s. Auctionator: %s."):format(
        ns.Questie.Available() and ns.Color(ns.GOOD, "yes") or ns.Color(ns.WARN, "no"),
        _G.TomTom and "yes" or "no", (_G.Auctionator and _G.Auctionator.API) and "yes" or "no"))
    log.info("API check: %d missing: %s", #missing, table.concat(missing, ", "))
end

---------------------------------------------------------------------------
-- Slash commands, key binding, addon compartment
---------------------------------------------------------------------------
local function Help()
    ns.Print("Lists the recipes your professions are missing and how to get each one.")
    for _, line in ipairs({
        "/mr - open or close the window",
        "/mr <profession> - open on a profession (e.g. /mr alchemy)",
        "/mr find <text> - open and search for a recipe",
        ("/mr alerts on|off - chat line when a vendor sells recipes you're missing (now %s)")
            :format(ns.db.settings.merchantAlert and "on" or "off"),
        ("/mr tooltip on|off - missing-recipe line on recipe tooltips (now %s)")
            :format(ns.db.settings.tooltip and "on" or "off"),
        "/mr stock - vendors you've seen selling recipes, with their stock",
        "/mr debug - client API check",
        "/mr log [n] | level <debug|info|warn|error> | echo | clear",
    }) do print("  " .. line) end
end

local function Toggle(setting, value, label)
    if value == "on" or value == "off" then ns.db.settings[setting] = value == "on"
    else ns.db.settings[setting] = not ns.db.settings[setting] end
    ns.Print("%s: %s.", label, ns.db.settings[setting] and "on" or "off")
end

SLASH_MISSINGRECIPES1, SLASH_MISSINGRECIPES2 = "/mr", "/missingrecipes"
SlashCmdList.MISSINGRECIPES = function(msg)
    ns.SafeCall("Slash", function()
        local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
        cmd = cmd:lower()
        log.info("Command: /mr %s", msg or "")
        if cmd == "" then
            ns.UI.Toggle()
        elseif cmd == "help" or cmd == "?" then
            Help()
        elseif cmd == "find" or cmd == "search" then
            ns.UI.Show(nil, rest)
        elseif cmd == "alerts" or cmd == "alert" then
            Toggle("merchantAlert", rest:lower(), "Vendor alerts")
        elseif cmd == "tooltip" or cmd == "tooltips" then
            Toggle("tooltip", rest:lower(), "Tooltip line")
        elseif cmd == "stock" then
            ns.Merchant.PrintStock()
        elseif cmd == "debug" then
            ns.PrintDebug()
        elseif cmd == "log" then
            ns.LogCommand(rest)
        else
            local prof = ns.Player.FindProfession(msg)
            if prof then ns.UI.Show(prof) else ns.Print("Unknown command or profession \"%s\". /mr help", msg) end
        end
    end)
end

BINDING_HEADER_MISSINGRECIPES = ns.title
BINDING_NAME_MISSINGRECIPES_TOGGLE = "Open or close Missing Recipes"
function MissingRecipes_Toggle() ns.SafeCall("Binding", ns.UI.Toggle) end

function MissingRecipes_OnCompartmentClick() ns.SafeCall("Compartment", ns.UI.Toggle) end
function MissingRecipes_OnCompartmentEnter(_, button)
    GameTooltip:SetOwner(button or UIParent, "ANCHOR_LEFT")
    GameTooltip:AddLine(ns.title)
    GameTooltip:AddLine("Recipes you're missing and how to get them.", 1, 1, 1, true)
    GameTooltip:AddLine("Click to open. /mr help for commands.", 0.6, 0.6, 0.6, true)
    GameTooltip:Show()
end
function MissingRecipes_OnCompartmentLeave() GameTooltip:Hide() end
