-- Player: what the character has (professions and skill, known recipes, level, reputation, Merchant's Favor,
-- money, quests, zone). Every client API is optional: WoW Forever mixes Classic and modern APIs.
local addonName, ns = ...
local log = ns.Logger("Player")

local P = {}
ns.Player = P

-- Professions in display order. `spell` is a spell named like the profession (to match skill lines by name).
P.PROFESSIONS = {
    { id = 171, spell = 2259, key = "alchemy" },
    { id = 164, spell = 2018, key = "blacksmithing" },
    { id = 333, spell = 7411, key = "enchanting" },
    { id = 202, spell = 4036, key = "engineering" },
    { id = 182, spell = 9134, key = "herbalism" },
    { id = 165, spell = 2108, key = "leatherworking" },
    { id = 186, spell = 2575, key = "mining" },
    { id = 393, spell = 8613, key = "skinning" },
    { id = 197, spell = 3908, key = "tailoring" },
    { id = 185, spell = 2550, key = "cooking", secondary = true },
    { id = 129, spell = 3273, key = "first aid", secondary = true },
    { id = 356, spell = 7620, key = "fishing", secondary = true },
}
P.byID = {}
for _, p in ipairs(P.PROFESSIONS) do P.byID[p.id] = p end

-- English fallbacks, used only when the client can't name a skill line.
local ENGLISH = { [171] = "Alchemy", [164] = "Blacksmithing", [333] = "Enchanting", [202] = "Engineering",
    [182] = "Herbalism", [165] = "Leatherworking", [186] = "Mining", [393] = "Skinning", [197] = "Tailoring",
    [185] = "Cooking", [129] = "First Aid", [356] = "Fishing" }

---------------------------------------------------------------------------
-- Spells
---------------------------------------------------------------------------
function P.SpellInfo(spell)
    if C_Spell and C_Spell.GetSpellInfo then
        local info = C_Spell.GetSpellInfo(spell)
        if info then return info.name, info.iconID end
        if C_Spell.RequestLoadSpellData then C_Spell.RequestLoadSpellData(spell) end
        return nil
    end
    if GetSpellInfo then
        local name, _, icon = GetSpellInfo(spell)
        return name, icon
    end
end

function P.SpellSubtext(spell)
    if C_Spell and C_Spell.GetSpellSubtext then return C_Spell.GetSpellSubtext(spell) end
    if GetSpellSubtext then return GetSpellSubtext(spell) end
end

function P.Knows(spell)
    if C_SpellBook and C_SpellBook.IsSpellKnown and Enum and Enum.SpellBookSpellBank then
        if C_SpellBook.IsSpellKnown(spell, Enum.SpellBookSpellBank.Player) then return true end
    end
    if IsPlayerSpell and IsPlayerSpell(spell) then return true end
    if IsSpellKnown and IsSpellKnown(spell) then return true end
    return false
end

---------------------------------------------------------------------------
-- Professions: skills[id] = { id, name, rank, maxRank }
---------------------------------------------------------------------------
local skills, scanned = {}, false

local function NameOf(id)
    local name = P.SpellInfo(P.byID[id].spell)
    return name or ENGLISH[id]
end

-- Classic: walk the skill list (expanding collapsed headers, then collapsing them back).
local function ScanSkillLines(found)
    if not (GetNumSkillLines and GetSkillLineInfo) then return false end
    local idByName = {}
    for _, p in ipairs(P.PROFESSIONS) do
        idByName[NameOf(p.id)] = p.id
        idByName[ENGLISH[p.id]] = idByName[ENGLISH[p.id]] or p.id
    end
    local collapsed = {}
    for i = 1, GetNumSkillLines() do
        local name, isHeader, isExpanded = GetSkillLineInfo(i)
        if isHeader and not isExpanded then collapsed[name] = true end
    end
    if next(collapsed) and ExpandSkillHeader then ExpandSkillHeader(0) end
    local toCollapse = {}
    for i = 1, GetNumSkillLines() do
        local name, isHeader, _, rank, _, _, maxRank = GetSkillLineInfo(i)
        if isHeader then
            if collapsed[name] then toCollapse[#toCollapse + 1] = i end
        elseif idByName[name] then
            local id = idByName[name]
            found[id] = { id = id, name = name, rank = rank or 0, maxRank = maxRank or 0 }
        end
    end
    if CollapseSkillHeader then
        for j = #toCollapse, 1, -1 do CollapseSkillHeader(toCollapse[j]) end
    end
    return true
end

-- Retail-style API (also what the addon sandbox offers).
local function ScanProfessions(found)
    if not (GetProfessions and GetProfessionInfo) then return false end
    local list = { GetProfessions() }
    for i = 1, 5 do
        local index = list[i]
        if index then
            local name, _, rank, maxRank, _, _, skillLine = GetProfessionInfo(index)
            if skillLine and P.byID[skillLine] then
                found[skillLine] = { id = skillLine, name = name, rank = rank or 0, maxRank = maxRank or 0 }
            end
        end
    end
    return true
end

local scanning = false
function P.Scan()
    if scanning then return end
    scanning = true
    local found, how = {}, nil
    if C_SkillInfo and C_SkillInfo.GetSkillLineInfoByID then   -- WoW Forever has this natively
        how = "C_SkillInfo"
        for _, p in ipairs(P.PROFESSIONS) do
            local info = C_SkillInfo.GetSkillLineInfoByID(p.id)
            -- rank 0 / cap 0 would be a profession the character never learned
            if info and ((info.rank or info.skillLineRank or 0) > 0 or (info.maxRank or info.skillLineMaxRank or 0) > 0) then
                found[p.id] = { id = p.id, name = info.name or info.skillLineDisplayName or NameOf(p.id),
                    rank = info.rank or info.skillLineRank or 0,
                    maxRank = info.maxRank or info.skillLineMaxRank or 0 }
            end
        end
    end
    if not next(found) and ScanSkillLines(found) then how = "GetSkillLineInfo" end
    if not next(found) and ScanProfessions(found) then how = "GetProfessions" end
    skills, scanned, scanning = found, true, false
    local parts = {}
    for id, s in pairs(found) do parts[#parts + 1] = ("%s %d/%d"):format(s.name, s.rank, s.maxRank) end
    log.debug("Professions (%s): %s", tostring(how), table.concat(parts, ", "))
end

function P.Skill(id)
    if not scanned then P.Scan() end
    return skills[id]
end

-- Professions the character has, in display order.
function P.Professions()
    if not scanned then P.Scan() end
    local list = {}
    for _, p in ipairs(P.PROFESSIONS) do
        if skills[p.id] then list[#list + 1] = p.id end
    end
    return list
end

function P.ProfessionName(id)
    local s = P.Skill(id)
    return s and s.name or NameOf(id)
end

-- "/mr alch" -> 171 (a profession the character has first, then any)
function P.FindProfession(text)
    text = strtrim(text or ""):lower()
    if text == "" then return nil end
    if not scanned then P.Scan() end
    local fallback
    for _, p in ipairs(P.PROFESSIONS) do
        local names = { p.key, ENGLISH[p.id]:lower(), (NameOf(p.id) or ""):lower() }
        for _, n in ipairs(names) do
            if n:sub(1, #text) == text then
                if skills[p.id] then return p.id end
                fallback = fallback or p.id
            end
        end
    end
    return fallback
end

ns.On("SKILL_LINES_CHANGED", function() if not scanning then P.Scan(); ns.Fire("CHANGED") end end)

---------------------------------------------------------------------------
-- Character
---------------------------------------------------------------------------
function P.Level() return UnitLevel("player") or 1 end
function P.Money() return GetMoney and GetMoney() or 0 end

-- "Alliance" | "Horde"
function P.Faction() return (UnitFactionGroup("player")) end

-- QuestieDB style "A"/"H"/"AH" -> can this character use it? nil means unknown, so yes.
function P.FriendlyTo(code)
    if not code or code == "" then return true end
    local mine = P.Faction() == "Horde" and "H" or "A"
    return code:find(mine, 1, true) ~= nil
end

-- Reputation: standing 1 (Hated) .. 8 (Exalted), or nil when the character hasn't met the faction.
function P.Reputation(factionID)
    if C_Reputation and C_Reputation.GetFactionDataByID then
        local data = C_Reputation.GetFactionDataByID(factionID)
        if data and data.name then return data.reaction, data.name end
    end
    if GetFactionInfoByID then
        local name, _, standing = GetFactionInfoByID(factionID)
        if name then return standing, name end
    end
    return nil
end

function P.StandingName(standing)
    return _G["FACTION_STANDING_LABEL" .. tostring(standing)]
        or ({ "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" })[standing]
        or ("standing " .. tostring(standing))
end

-- Currency amount and name, or nil when the client has no currency API.
function P.Currency(id)
    if not (C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo) then return nil end
    local info = C_CurrencyInfo.GetCurrencyInfo(id)
    if not info then return nil end
    return info.quantity or 0, info.name
end

function P.QuestDone(id)
    if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then return C_QuestLog.IsQuestFlaggedCompleted(id) == true end
    if IsQuestFlaggedCompleted then return IsQuestFlaggedCompleted(id) == true end
    return false
end

function P.QuestInLog(id)
    if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
        local index = C_QuestLog.GetLogIndexForQuestID(id)
        return index ~= nil and index > 0
    end
    if GetQuestLogIndexByID then return (GetQuestLogIndexByID(id) or 0) > 0 end
    return false
end

-- Zone names come from the client (C_Map.GetAreaInfo); QuestieDB's dungeon list fills in instances.
local areaNames = {}
function P.AreaName(areaID)
    if not areaID or areaID <= 0 then return nil end
    if areaNames[areaID] == nil then
        local name = C_Map and C_Map.GetAreaInfo and C_Map.GetAreaInfo(areaID)
        if not name and ns.Dungeons[areaID] then name = ns.Dungeons[areaID][1] end
        if not name and ns.AreaNames then name = ns.AreaNames[areaID] end
        areaNames[areaID] = name or false
    end
    return areaNames[areaID] or ("zone " .. areaID)
end

-- The uiMapID the player is on (for "in your zone" sorting), or nil.
-- "Tarren Mill, Hillsbrad Foothills", "near Lakeshire, Redridge Mountains", or just the zone ("Orgrimmar") for an NPC
-- (bundled data: the map overlay its position falls in, see tools/build_subzones.py). Names in the client's language
-- when it knows the area, the bundled English name otherwise.
function P.NpcPlace(npcID, area)
    local zone = area and P.AreaName(area)
    local sub = npcID and ns.Subzones and ns.Subzones[npcID]
    if not sub then return zone end
    local name = (C_Map and C_Map.GetAreaInfo and C_Map.GetAreaInfo(sub[1])) or sub[2]
    if not zone or name == zone then return name end
    return ("%s%s, %s"):format(sub[3] and "near " or "", name, zone)
end

-- Continent uiMap of the player (nil if unknown).
function P.Continent()
    local map = P.MapID()
    return map and ((ns.ContinentOfMap or {})[map] or map) or nil
end

function P.MapID()
    return C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player") or nil
end
