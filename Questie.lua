-- Questie: optional details from QuestieDB (GPL-3.0, the Questie team) when it is installed:
-- which monsters drop a recipe, objects and containers that hold it, quest names, chains and starters,
-- and NPC names and coordinates for NPCs that aren't in Data/Npcs.lua.
-- Every read is protected: a missing or changed QuestieDB only means fewer details.
local addonName, ns = ...
local log = ns.Logger("Questie")

local Q = {}
ns.Questie = Q

local CONTRACT = 4      -- QuestieDB public API version this file was written against
local lib, checked = nil, false

local function Lib()
    if checked then return lib end
    checked = true
    local candidate = _G.LibQuestieDB
    if type(candidate) ~= "table" or not (candidate.Item and candidate.Npc and candidate.Quest) then
        log.info("QuestieDB not loaded: drop, quest-chain and extra NPC details are off")
        return nil
    end
    if candidate.RequireContract then
        local ok, supported, why = pcall(candidate.RequireContract, CONTRACT)
        if not ok or not supported then
            log.warn("QuestieDB doesn't support contract %d (%s): not using it", CONTRACT, tostring(why or supported))
            return nil
        end
    end
    lib = candidate
    log.info("Using QuestieDB %s", tostring(candidate.readMode and candidate.readMode.mode or candidate.readMode or "?"))
    return lib
end

function Q.Available() return Lib() ~= nil end

-- Read one field: Q.Get("Item", 250380, "npcDrops"). Errors are logged once per field name.
local reported = {}
function Q.Get(entity, id, field)
    local l = Lib()
    if not l or not id then return nil end
    local store = l[entity]
    local fn = store and store[field]
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, id)
    if not ok then
        if not reported[field] then
            reported[field] = true
            log.warn("QuestieDB %s.%s(%s) failed: %s", entity, field, tostring(id), tostring(value))
        end
        return nil
    end
    return value
end

-- First spawn of an NPC or object: areaID, x, y (Forever coordinates, 0-100). Prefers its main zone.
function Q.FirstSpawn(entity, id)
    local spawns = Q.Get(entity, id, "spawns")
    if type(spawns) ~= "table" then return nil end
    local zone = Q.Get(entity, id, "zoneID")
    local function first(area)
        for _, point in ipairs(spawns[area] or {}) do
            if type(point) == "table" and point[1] and point[1] >= 0 then return area, point[1], point[2] end
        end
    end
    if zone and spawns[zone] then
        local a, x, y = first(zone)
        if a then return a, x, y end
    end
    for area in pairs(spawns) do
        local a, x, y = first(area)
        if a then return a, x, y end
    end
    return zone
end

-- Spawn count per zone: { [areaID] = n }
function Q.SpawnZones(entity, id)
    local spawns = Q.Get(entity, id, "spawns")
    local zones = {}
    if type(spawns) ~= "table" then return zones end
    for area, points in pairs(spawns) do
        if type(points) == "table" and #points > 0 then zones[area] = #points end
    end
    return zones
end

-- NPC as { id, name, title, faction, area, x, y, minLevel, maxLevel, rank }, bundled data first.
local npcCache = {}
function Q.Npc(id)
    if npcCache[id] ~= nil then return npcCache[id] or nil end
    local npc = { id = id }
    local bundled = ns.Npcs[id]
    if bundled then
        npc.name, npc.title, npc.faction, npc.area, npc.x, npc.y = unpack(bundled, 1, 6)
    end
    if Q.Available() then
        npc.name = npc.name or Q.Get("Npc", id, "name")
        npc.title = npc.title or Q.Get("Npc", id, "subName")
        npc.faction = npc.faction or Q.Get("Npc", id, "friendlyToFaction")
        npc.minLevel, npc.maxLevel = Q.Get("Npc", id, "minLevel"), Q.Get("Npc", id, "maxLevel")
        npc.rank = Q.Get("Npc", id, "rank")
        if not npc.x then npc.area, npc.x, npc.y = Q.FirstSpawn("Npc", id) end
    end
    if not npc.name then npc = false end
    npcCache[id] = npc
    return npc or nil
end

---------------------------------------------------------------------------
-- Drops
---------------------------------------------------------------------------
Q.LIST_LIMIT = 10   -- up to this many monsters are listed one by one; more is a "world drop" summary

local function Percentile(sorted, p)
    if #sorted == 0 then return nil end
    return sorted[math.max(1, math.min(#sorted, math.floor(#sorted * p + 0.5)))]
end

-- Where the recipe item drops: { npcs = {npc...}, total, objects = {...}, containers = {...},
-- world = { levelLow, levelHigh, zones = {{area, count}...} } (only when more than LIST_LIMIT monsters) }
local dropCache = {}
function Q.Drops(itemID)
    if not itemID or not Q.Available() then return nil end
    if dropCache[itemID] then return dropCache[itemID] end
    local result = { npcs = {}, objects = {}, containers = {}, total = 0 }
    local npcIDs = Q.Get("Item", itemID, "npcDrops") or {}
    result.total = #npcIDs
    if #npcIDs > Q.LIST_LIMIT then
        local levels, zoneCount = {}, {}
        for _, id in ipairs(npcIDs) do
            local lo, hi = Q.Get("Npc", id, "minLevel"), Q.Get("Npc", id, "maxLevel")
            if lo and lo > 0 then levels[#levels + 1] = math.floor(((lo + (hi or lo)) / 2) + 0.5) end
            local zone = Q.Get("Npc", id, "zoneID")
            if zone and zone > 0 then zoneCount[zone] = (zoneCount[zone] or 0) + 1 end
        end
        table.sort(levels)
        local zones = {}
        for area, n in pairs(zoneCount) do zones[#zones + 1] = { area, n } end
        table.sort(zones, function(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return a[1] < b[1] end)
        result.world = { levelLow = Percentile(levels, 0.1), levelHigh = Percentile(levels, 0.9), zones = zones,
            npcIDs = npcIDs }
    else
        for _, id in ipairs(npcIDs) do
            local npc = Q.Npc(id)
            if npc then result.npcs[#result.npcs + 1] = npc end
        end
        table.sort(result.npcs, function(a, b) return (a.minLevel or 0) < (b.minLevel or 0) end)
    end
    for _, id in ipairs(Q.Get("Item", itemID, "objectDrops") or {}) do
        local area, x, y = Q.FirstSpawn("Object", id)
        result.objects[#result.objects + 1] = { id = id, name = Q.Get("Object", id, "name") or ("object " .. id),
            area = area, x = x, y = y }
    end
    for _, id in ipairs(Q.Get("Item", itemID, "itemDrops") or {}) do
        result.containers[#result.containers + 1] = { id = id, name = Q.Get("Item", id, "name") }
    end
    dropCache[itemID] = result
    return result
end

-- World-drop monsters that live in a zone (for "in your zone" hints), at most `limit`.
function Q.DroppersIn(drops, uiMapID, limit)
    local found = {}
    if not (drops and drops.world and uiMapID) then return found end
    for _, id in ipairs(drops.world.npcIDs) do
        local zone = Q.Get("Npc", id, "zoneID")
        if zone and ns.UiMapByArea[zone] == uiMapID then
            local npc = Q.Npc(id)
            if npc then found[#found + 1] = npc end
            if #found >= limit then break end
        end
    end
    return found
end

---------------------------------------------------------------------------
-- Quests
---------------------------------------------------------------------------
-- { id, name, level, requiredLevel, starters = {npc...}, skill = {id, value}, rep = {id, value},
--   pre = {questIDs}, preAll = true when every listed quest is needed }
local questCache = {}
function Q.Quest(id)
    if questCache[id] ~= nil then return questCache[id] or nil end
    if not Q.Available() or not Q.Get("Quest", id, "name") then questCache[id] = false return nil end
    local quest = { id = id, name = Q.Get("Quest", id, "name"), level = Q.Get("Quest", id, "questLevel"),
        requiredLevel = Q.Get("Quest", id, "requiredLevel"), starters = {}, objects = {},
        skill = Q.Get("Quest", id, "requiredSkill"), rep = Q.Get("Quest", id, "requiredMinRep") }
    local group, single = Q.Get("Quest", id, "preQuestGroup"), Q.Get("Quest", id, "preQuestSingle")
    if group and #group > 0 then quest.pre, quest.preAll = group, true
    elseif single and #single > 0 then quest.pre, quest.preAll = single, false end
    local startedBy = Q.Get("Quest", id, "startedBy") or {}
    for _, npcID in ipairs(startedBy[1] or {}) do
        local npc = Q.Npc(npcID)
        if npc then quest.starters[#quest.starters + 1] = npc end
    end
    for _, objectID in ipairs(startedBy[2] or {}) do
        local area, x, y = Q.FirstSpawn("Object", objectID)
        quest.objects[#quest.objects + 1] = { id = objectID, name = Q.Get("Object", objectID, "name"), area = area, x = x, y = y }
    end
    quest.items = startedBy[3]
    questCache[id] = quest
    return quest
end

-- Can this character's race take the quest? Race masks go past 32 bits on WoW Forever (its new races),
-- so bits are tested with arithmetic, not the 32-bit `bit` library. Unknown means yes.
local raceMask
function Q.ForMyRace(questID)
    local required = Q.Get("Quest", questID, "requiredRaces")
    if not required or required == 0 then return true end
    if raceMask == nil then
        local _, _, raceID = UnitRace and UnitRace("player")
        local masks = Lib() and lib.Enum and lib.Enum.raceMaskById
        raceMask = (raceID and masks and masks[raceID]) or false
    end
    if not raceMask then return true end
    return math.floor(required / raceMask) % 2 == 1
end

-- Prerequisites, earliest first: { {quest, depth, any, parent}... }. `any`: one of the quests sharing that
-- parent is enough. Alternatives for another race are dropped. Stops at `maxDepth` and at loops.
function Q.QuestChain(id, maxDepth)
    local out, seen = {}, { [id] = true }
    local function walk(qid, depth)
        local quest = Q.Quest(qid)
        if not quest or not quest.pre or depth > (maxDepth or 6) then return end
        local pres = quest.pre
        if not quest.preAll then
            pres = {}
            for _, pre in ipairs(quest.pre) do if Q.ForMyRace(pre) then pres[#pres + 1] = pre end end
        end
        for _, pre in ipairs(pres) do
            if not seen[pre] then
                seen[pre] = true
                walk(pre, depth + 1)
                local preQuest = Q.Quest(pre)
                if preQuest then
                    out[#out + 1] = { quest = preQuest, depth = depth, any = not quest.preAll and #pres > 1, parent = qid }
                end
            end
        end
    end
    walk(id, 1)
    return out
end
