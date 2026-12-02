-- Model: the missing recipes of a profession, with whether each can be learned now.
local addonName, ns = ...
local log = ns.Logger("Model")
local P = ns.Player

local M = {}
ns.Model = M

M.SOON = 25   -- "within reach": needs at most this many more skill points

M.Category = { READY = 1, SOON = 2, LATER = 3, IGNORED = 4 }
M.CATEGORIES = {
    { label = "Ready to learn", color = "40ff40" },
    { label = "Within " .. M.SOON .. " skill points", color = "66bbff" },
    { label = "Later", color = "ff8060" },
    { label = "Ignored", color = "909090" },
}

-- Source kinds and how they're labelled. "other" groups the rare ones for the filter.
M.SOURCES = {
    trainer = { label = "Trainer", color = "ffd100", filter = "trainer" },
    vendor = { label = "Vendor", color = "40c0ff", filter = "vendor" },
    drop = { label = "Drop", color = "ff9040", filter = "drop" },
    quest = { label = "Quest", color = "ffff60", filter = "quest" },
    world_object = { label = "Object", color = "c080ff", filter = "other" },
    crafted = { label = "Crafted", color = "c0c0c0", filter = "other" },
}
M.FILTERS = { "trainer", "vendor", "drop", "quest", "other" }
M.FILTER_LABELS = { trainer = "Trainer", vendor = "Vendor", drop = "Drop", quest = "Quest", other = "Other" }

-- Recipe item -> { recipe, professionID } (for tooltips and vendor scans)
M.byTeach = {}
M.bySpell = {}
ns.Listen("LOADED", function()
    for profID, list in pairs(ns.Recipes) do
        for _, recipe in ipairs(list) do
            if recipe.teach then M.byTeach[recipe.teach] = { recipe = recipe, profession = profID } end
            M.bySpell[recipe.spell] = { recipe = recipe, profession = profID }
        end
    end
end)

---------------------------------------------------------------------------
-- Factions
---------------------------------------------------------------------------
local function LocationUsable(location)
    if location.faction then return location.faction == P.Faction() end
    if location.npc then
        local npc = ns.Questie.Npc(location.npc)
        return not npc or P.FriendlyTo(npc.faction)
    end
    return true
end

-- Sources this character can use. A vendor or quest source counts only if one of its places is for this
-- faction. Returns usable sources, and whether every source was the other faction's.
function M.UsableSources(recipe)
    local usable, all = {}, recipe.source or {}
    for _, source in ipairs(all) do
        local places = (source == "vendor" and recipe.vendors) or (source == "quest" and recipe.quests) or nil
        local keep = not places or #places == 0
        for _, place in ipairs(places or {}) do
            if LocationUsable(place) then keep = true break end
        end
        if keep then usable[#usable + 1] = source end
    end
    return usable, #all > 0 and #usable == 0
end

-- The recipe exists for this character's faction at all.
function M.ForMyFaction(recipe)
    local only = recipe.faction or recipe.side
    return not only or only == P.Faction()
end

---------------------------------------------------------------------------
-- Requirements
---------------------------------------------------------------------------
-- Reputation: met (any alternative reached), and a list of { id, need, name, have }
function M.Reputation(recipe)
    if not recipe.reputation then return true, nil end
    local alternatives, met = {}, false
    for _, rep in ipairs(recipe.reputation) do
        local have, name = P.Reputation(rep[1])
        alternatives[#alternatives + 1] = { id = rep[1], need = rep[2], name = name or rep[3], have = have }
        if have and have >= rep[2] then met = true end
    end
    return met, alternatives
end

-- What still blocks learning it (ignores how you get it): { skill = n more, level = n, rep = true }
function M.Blockers(recipe, skill)
    local blockers = {}
    if recipe.skill and skill and skill.rank < recipe.skill then blockers.skill = recipe.skill - skill.rank end
    if recipe.level and recipe.level > 0 and P.Level() < recipe.level then blockers.level = recipe.level end
    if recipe.reputation and not M.Reputation(recipe) then blockers.rep = true end
    return blockers
end

function M.CategoryFor(recipe, skill)
    local b = M.Blockers(recipe, skill)
    if not b.skill and not b.level and not b.rep then return M.Category.READY end
    if b.skill and b.skill > M.SOON then return M.Category.LATER end
    if b.skill or b.level or b.rep then return M.Category.SOON end
end

---------------------------------------------------------------------------
-- Names
---------------------------------------------------------------------------
local RANK_NAMES = { Journeyman = "Journeyman", Expert = "Expert", Artisan = "Artisan" }

function M.Name(recipe)
    local name, icon = P.SpellInfo(recipe.spell)
    if recipe.rank then
        local rank = P.SpellSubtext(recipe.spell)
        if not rank or rank == "" then rank = RANK_NAMES[recipe.rank] or recipe.rank end
        name = ("%s (%s)"):format(name or "?", rank)
    end
    if not name and recipe.teach then
        name = ns.Questie.Get("Item", recipe.teach, "name")
        if name then name = name:gsub("^[^:]+: ", "") end
    end
    return name or ("Spell " .. recipe.spell), icon
end

function M.Icon(recipe, spellIcon)
    local icon = recipe.creates and C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(recipe.creates)
    return icon or spellIcon or "Interface\\Icons\\INV_Misc_QuestionMark"
end

---------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------
-- Highest profession rank (Journeyman, Expert, ...) the character knows: lower rank-ups aren't missing.
local function KnownRankSkill(list)
    local best = 0
    for _, recipe in ipairs(list) do
        if recipe.rank and recipe.skill > best and P.Knows(recipe.spell) then best = recipe.skill end
    end
    return best
end

-- Every recipe of `profID` this character doesn't know (for its faction), as rows:
-- { recipe, name, icon, sources, category, blockers, otherFaction, ignored, search }
function M.Missing(profID)
    local list, skill = ns.Recipes[profID] or {}, P.Skill(profID)
    local rows = {}
    if not skill then return rows end
    local rankSkill = KnownRankSkill(list)
    for _, recipe in ipairs(list) do
        if not recipe.autoLearned and M.ForMyFaction(recipe)
            and not (recipe.rank and recipe.skill <= rankSkill) and not P.Knows(recipe.spell) then
            local name, spellIcon = M.Name(recipe)
            local sources, otherFaction = M.UsableSources(recipe)
            local row = { recipe = recipe, name = name, icon = M.Icon(recipe, spellIcon), profession = profID,
                sources = otherFaction and (recipe.source or {}) or sources, otherFaction = otherFaction,
                blockers = M.Blockers(recipe, skill), ignored = ns.char.ignored[recipe.spell] == true }
            row.category = row.ignored and M.Category.IGNORED or M.CategoryFor(recipe, skill)
            -- Search also finds where it's sold: "tarren" lists everything sold in Tarren Mill.
            local where = {}
            for _, item in ipairs(M.Vendors(recipe)) do
                where[#where + 1] = P.NpcPlace(item.npc.id, item.npc.area or item.vendor.area) or ""
            end
            row.search = (name .. " " .. table.concat(where, " ")):lower()
            rows[#rows + 1] = row
        end
    end
    table.sort(rows, function(a, b)
        if a.recipe.skill ~= b.recipe.skill then return a.recipe.skill < b.recipe.skill end
        if a.name ~= b.name then return a.name < b.name end
        return a.recipe.spell < b.recipe.spell
    end)
    return rows
end

-- Does the row pass the window's filters? `query` must be lower case.
function M.Passes(row, query, settings)
    if row.ignored and not settings.showIgnored then return false end
    if row.otherFaction and not settings.otherFaction then return false end
    if settings.learnableOnly and row.category ~= M.Category.READY then return false end
    if query and query ~= "" and not row.search:find(query, 1, true) then return false end
    if #row.sources == 0 then return settings.sources.other end
    for _, source in ipairs(row.sources) do
        local def = M.SOURCES[source]
        if settings.sources[def and def.filter or "other"] then return true end
    end
    return false
end

-- The vendors of a recipe this character can buy from, best first: in your zone, then on your continent, then
-- standing still before roaming; then by name. Returns the list of { npc, vendor }.
function M.Vendors(recipe)
    local here, continent = P.MapID(), P.Continent()
    local list = {}
    for _, v in ipairs(recipe.vendors or {}) do
        local npc = ns.Questie.Npc(v.npc) or { id = v.npc, area = v.area }
        if (not v.faction or v.faction == P.Faction()) and P.FriendlyTo(npc.faction) then
            local map = ns.UiMapByArea[npc.area or v.area or 0]
            list[#list + 1] = { npc = npc, vendor = v, here = here ~= nil and map == here,
                near = continent ~= nil and map ~= nil and ((ns.ContinentOfMap or {})[map] or map) == continent }
        end
    end
    table.sort(list, function(a, b)
        if a.here ~= b.here then return a.here end
        if a.near ~= b.near then return a.near end
        local ar, br = a.vendor.areas ~= nil, b.vendor.areas ~= nil
        if ar ~= br then return br end
        return (a.npc.name or "") < (b.npc.name or "")
    end)
    return list
end

-- Where to buy it, for the list: "Tarren Mill, Hillsbrad Foothills" (+N other vendors), or nil.
function M.VendorPlace(recipe)
    local list = M.Vendors(recipe)
    local first = list[1]
    if not first then return nil end
    local npc, v = first.npc, first.vendor
    local place = v.areas and ("travels around " .. (P.AreaName(npc.area or v.area) or "?"))
        or P.NpcPlace(npc.id, npc.area or v.area) or "?"
    if #list > 1 then place = place .. ns.Color(ns.DIM, (" +%d"):format(#list - 1)) end
    return place
end

-- Short source text for a list row: "Vendor (Tarren Mill, Hillsbrad Foothills) · Drop"
function M.SourceText(row)
    if #row.sources == 0 then return ns.Color(ns.DIM, "Source unknown") end
    local parts = {}
    for _, source in ipairs(row.sources) do
        local def = M.SOURCES[source] or { label = source, color = "c0c0c0" }
        local text = ns.Color(def.color, def.label)
        if source == "vendor" and not row.otherFaction then
            local place = M.VendorPlace(row.recipe)
            if place then text = text .. ns.Color("dddddd", " (" .. place .. ns.Color("dddddd", ")")) end
        end
        parts[#parts + 1] = text
    end
    return table.concat(parts, ns.Color(ns.DIM, " · "))
end

-- Missing recipe counts per profession: { [profID] = n } (not counting ignored or other-faction ones)
function M.Counts()
    local counts = {}
    for _, profID in ipairs(P.Professions()) do
        local n = 0
        for _, row in ipairs(M.Missing(profID)) do
            if not row.ignored and not row.otherFaction then n = n + 1 end
        end
        counts[profID] = n
    end
    return counts
end
