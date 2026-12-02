-- Detail: everything needed to learn one recipe, as lines of chat-formatted text for the detail pane.
-- Lines can carry links: items and quests (tooltips), and |Hmrway:...|h coordinates (click = waypoint).
local addonName, ns = ...
local log = ns.Logger("Detail")
local P, M, Q = ns.Player, ns.Model, ns.Questie

local D = {}
ns.Detail = D

local OK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14:14|t"
local NO = "|TInterface\\RaidFrame\\ReadyCheck-NotReady:14:14|t"
local MAYBE = "|TInterface\\RaidFrame\\ReadyCheck-Waiting:14:14|t"
local BULLET = "  - "
local SUB = "      "
local C, GOOD, BAD, WARN, DIM, GOLD, LINK = ns.Color, ns.GOOD, ns.BAD, ns.WARN, ns.DIM, ns.GOLD, ns.LINK
D.MARKS = { OK = OK, NO = NO, MAYBE = MAYBE }

D.TRAINER_LIMIT = 6   -- trainers listed before "+N more"
local RANK_LABELS = { [1] = "Elite", [2] = "Rare Elite", [3] = "Boss", [4] = "Rare" }

---------------------------------------------------------------------------
-- Links
---------------------------------------------------------------------------
local function Coord(v) return ("%.1f"):format(v) end

-- "Zone [x, y]" where the coordinates are a waypoint link when the zone has a map.
function D.Place(area, x, y, label, npcID)
    local zone = area and (npcID and P.NpcPlace(npcID, area) or P.AreaName(area))
    local dungeon = area and ns.Dungeons[area]
    if dungeon then zone = ("%s (dungeon in %s)"):format(dungeon[1], P.AreaName(dungeon[2]) or "?") end
    if not zone then return C(DIM, "location unknown") end
    if not x then return zone end
    local uiMap = ns.UiMapByArea[area]
    if dungeon or not uiMap or uiMap == 0 then return ("%s %s"):format(zone, C(DIM, ("(%s, %s)"):format(Coord(x), Coord(y)))) end
    label = (label or zone):gsub("[|:]", " ")
    return ("%s |Hmrway:%d:%s:%s:%s|h%s|h"):format(zone, uiMap, Coord(x), Coord(y), label,
        C(LINK, ("[%s, %s]"):format(Coord(x), Coord(y))))
end

function D.ItemLink(id, fallbackName)
    if not id then return "?" end
    local name, link
    if C_Item and C_Item.GetItemInfo then name, link = C_Item.GetItemInfo(id)
    elseif GetItemInfo then name, link = GetItemInfo(id) end
    if link then return link end
    if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
    name = name or fallbackName or Q.Get("Item", id, "name") or ("item " .. id)
    return ("|cffffffff|Hitem:%d::::::::::::|h[%s]|h|r"):format(id, name)
end

function D.QuestLink(quest)
    return ("|cffffff00|Hquest:%d:%d|h[%s]|h|r"):format(quest.id, quest.level or 0, quest.name or ("quest " .. quest.id))
end

local function NpcText(npc)
    local text = npc.name or ("NPC " .. tostring(npc.id))
    if npc.title and npc.title ~= "" then text = text .. " " .. C(DIM, "<" .. npc.title .. ">") end
    return text
end

local function LevelText(lo, hi)
    if not lo or lo <= 0 then return nil end
    if hi and hi > lo then return ("level %d-%d"):format(lo, hi) end
    return "level " .. lo
end

local function DateText(at) return at and date("%Y-%m-%d", at) or "?" end

---------------------------------------------------------------------------
-- Requirements
---------------------------------------------------------------------------
local function Has(source, recipe)
    for _, s in ipairs(recipe.source or {}) do if s == source then return true end end
    return false
end

function D.Requirements(row, lines)
    local recipe = row.recipe
    local skill = P.Skill(row.profession)
    local profName = P.ProfessionName(row.profession)
    if recipe.skill then
        local rank = skill and skill.rank or 0
        if rank >= recipe.skill then
            lines[#lines + 1] = ("%s %s skill %d %s"):format(OK, profName, recipe.skill, C(DIM, "(you have " .. rank .. ")"))
        else
            lines[#lines + 1] = ("%s %s skill %d %s"):format(NO, profName, recipe.skill,
                C(BAD, ("(you have %d: %d more)"):format(rank, recipe.skill - rank)))
            if skill and skill.maxRank > 0 and recipe.skill > skill.maxRank then
                lines[#lines + 1] = SUB .. C(WARN, ("Your skill is capped at %d: train the next rank first."):format(skill.maxRank))
            end
        end
    end
    local level = recipe.level and recipe.level > 0 and recipe.level or nil
    local itemLevel = recipe.teach and Q.Get("Item", recipe.teach, "requiredLevel")
    if itemLevel and itemLevel > 1 and (not level or itemLevel > level) then level = itemLevel end
    if level then
        local mine = P.Level()
        lines[#lines + 1] = ("%s Character level %d %s"):format(mine >= level and OK or NO, level,
            mine >= level and C(DIM, "(you are " .. mine .. ")") or C(BAD, "(you are " .. mine .. ")"))
    end
    if recipe.reputation then
        local met, alternatives = M.Reputation(recipe)
        for i, rep in ipairs(alternatives) do
            local have = rep.have and P.StandingName(rep.have) or "not met yet"
            local reached = rep.have and rep.have >= rep.need
            lines[#lines + 1] = ("%s %s%s with %s %s"):format(reached and OK or (met and MAYBE or NO),
                i > 1 and "or " or "", P.StandingName(rep.need), C(GOLD, rep.name or ("faction " .. rep.id)),
                C(reached and DIM or BAD, "(you are " .. have .. ")"))
        end
    end
    if recipe.rank then
        lines[#lines + 1] = MAYBE .. " Rank-up: a trainer may ask for more (level, quest). Check the trainer window."
    end
    if recipe.cost and Has("trainer", recipe) then
        local money = P.Money()
        lines[#lines + 1] = ("%s Training cost %s %s"):format(money >= recipe.cost and OK or NO, ns.Money(recipe.cost),
            C(money >= recipe.cost and DIM or BAD, "(you have " .. ns.Money(money) .. ")"))
    end
    if recipe.merchantFavor then
        local have, name = P.Currency(ns.MERCHANTS_FAVOR)
        name = name or "Merchant's Favor"
        if have then
            lines[#lines + 1] = ("%s %d %s at the vendor %s"):format(have >= recipe.merchantFavor and OK or NO,
                recipe.merchantFavor, C(GOLD, name), C(have >= recipe.merchantFavor and DIM or BAD, "(you have " .. have .. ")"))
        else
            lines[#lines + 1] = ("%s %d %s at the vendor"):format(MAYBE, recipe.merchantFavor, C(GOLD, name))
        end
    end
    if recipe.teach then
        local item = D.ItemLink(recipe.teach)
        if recipe.bound == true then
            lines[#lines + 1] = ("%s Recipe item %s is %s: you must get it yourself."):format(MAYBE, item, C(WARN, "bind on pickup"))
        elseif recipe.bound == false then
            lines[#lines + 1] = ("%s Recipe item %s is %s: other players can sell it to you."):format(OK, item, C(GOOD, "tradeable"))
        else
            lines[#lines + 1] = ("%s Recipe item %s"):format(MAYBE, item)
        end
    end
end

-- One line on whether the character could learn it once it has the recipe.
function D.Verdict(row)
    local b = row.blockers
    local parts = {}
    if b.skill then parts[#parts + 1] = b.skill .. " more skill" end
    if b.level then parts[#parts + 1] = "level " .. b.level end
    if b.rep then parts[#parts + 1] = "reputation" end
    if #parts == 0 then return C(GOOD, "You meet the requirements: get it from one of the sources below.") end
    return C(WARN, "Not learnable yet, you need: " .. table.concat(parts, ", ") .. ".")
end

---------------------------------------------------------------------------
-- Sources
---------------------------------------------------------------------------
local SPECIALIZATION = { "goblin", "gnomish", "dragonscale", "elemental leather", "tribal", "shadoweave", "mooncloth",
    "spellfire", "weaponsmith", "armorsmith", "hammersmith", "axesmith", "swordsmith" }

-- The highest skill a trainer teaches, from the title ("Expert Alchemist" -> 225); nil when the title doesn't say.
function D.TrainerCap(title)
    title = (title or ""):lower()
    if title:find("grand master") or title:find("master") then return 375 end
    if title:find("artisan") then return 300 end
    if title:find("expert") then return 225 end
    if title:find("journeyman") then return 150 end
    if title:find("apprentice") or title:find("junior") then return 75 end
    return nil
end

local function IsSpecialist(title)
    title = (title or ""):lower()
    for _, word in ipairs(SPECIALIZATION) do if title:find(word, 1, true) then return true end end
    return false
end

local function SortByHere(list)
    local here = P.MapID()
    table.sort(list, function(a, b)
        local ah, bh = here and ns.UiMapByArea[a.area or 0] == here, here and ns.UiMapByArea[b.area or 0] == here
        if ah ~= bh then return ah end
        local az, bz = P.AreaName(a.area) or "~", P.AreaName(b.area) or "~"
        if az ~= bz then return az < bz end
        return (a.name or "") < (b.name or "")
    end)
    return here
end

local function HereTag(npc, here)
    return (here and ns.UiMapByArea[npc.area or 0] == here) and (" " .. C(GOOD, "(your zone)")) or ""
end

function D.Trainers(row, lines)
    local recipe = row.recipe
    local need = recipe.skill or 0
    local found = {}
    for _, id in ipairs(ns.Trainers[row.profession] or {}) do
        local npc = Q.Npc(id)
        if npc and P.FriendlyTo(npc.faction) and not IsSpecialist(npc.title) then
            local cap = D.TrainerCap(npc.title)
            if not cap or cap >= need then npc.cap = cap; found[#found + 1] = npc end
        end
    end
    local cost = recipe.cost and (" for " .. ns.Money(recipe.cost)) or ""
    lines[#lines + 1] = ("Taught by %s trainers%s. Trainers whose title shows a rank teach up to it "
        .. "(Journeyman 150, Expert 225, Artisan 300)."):format(P.ProfessionName(row.profession), cost)
    if #found == 0 then
        lines[#lines + 1] = BULLET .. C(DIM, "No trainer for your faction found in the data.")
        return
    end
    local here = SortByHere(found)
    for i, npc in ipairs(found) do
        if i > D.TRAINER_LIMIT then
            local zones, seen = {}, {}
            for j = i, #found do
                local zone = P.AreaName(found[j].area)
                if zone and not seen[zone] then seen[zone] = true; zones[#zones + 1] = zone end
            end
            lines[#lines + 1] = BULLET .. C(DIM, ("+%d more in %s"):format(#found - i + 1, table.concat(zones, ", ")))
            break
        end
        lines[#lines + 1] = ("%s%s - %s%s"):format(BULLET, NpcText(npc), D.Place(npc.area, npc.x, npc.y, npc.name, npc.id), HereTag(npc, here))
    end
end

-- What you saw at vendors for this recipe item: list of { npc, entry }
function D.Seen(recipe)
    local seen = {}
    for npcID, entry in pairs(recipe.teach and ns.db.stock[recipe.teach] or {}) do
        seen[#seen + 1] = { npc = npcID, entry = entry }
    end
    table.sort(seen, function(a, b) return (a.entry.at or 0) > (b.entry.at or 0) end)
    return seen
end

function D.StockText(entry)
    if not entry then
        return C(DIM, "Stock: not checked yet (open this vendor once and it's recorded).")
    end
    local when = DateText(entry.at)
    if entry.stock and entry.stock >= 0 then
        return C(WARN, ("Stock: limited, %d when you looked on %s."):format(entry.stock, when))
            .. (entry.stock == 0 and C(BAD, " Sold out then: it restocks after a while.") or "")
    end
    return C(GOOD, "Stock: unlimited") .. C(DIM, " (you looked on " .. when .. ").")
end

function D.PriceText(entry, recipe)
    local parts = {}
    if entry and entry.price and entry.price > 0 then parts[#parts + 1] = ns.Money(entry.price) end
    if entry and entry.costs then
        for _, cost in ipairs(entry.costs) do parts[#parts + 1] = ("%d %s"):format(cost.amount or 0, cost.name or "?") end
    elseif recipe.merchantFavor then
        parts[#parts + 1] = recipe.merchantFavor .. " Merchant's Favor"
    end
    if #parts == 0 then return nil end
    return "Price: " .. table.concat(parts, " + ") .. (entry and "" or C(DIM, " (from the data)"))
end

-- "Not on sale" note for one vendor (nil when it was on sale or never checked).
local function NotOnSaleText(recipe, npcID)
    local onSale, seenBefore = ns.Merchant.OnSaleAtLastVisit(recipe, npcID)
    if onSale ~= false then return nil end
    local visit = ns.Merchant.LastVisit(npcID)
    local when = date("%a %d %b %H:%M", visit.at)
    if seenBefore then
        return C(BAD, ("Not on sale when you visited (%s)."):format(when)) .. C(DIM, " You saw it here before: probably sold out (limited stock restocks after a while).")
    end
    return C(BAD, ("Not on sale when you visited (%s)."):format(when)) .. C(DIM, " The vendor didn't list it: it may not be available yet (Blizzard keeps some recipes off sale).")
end

-- Every vendor of the recipe you could buy from was checked and none had it: a warning for the top of the detail.
function D.Availability(row)
    local recipe = row.recipe
    if row.otherFaction or not recipe.vendors then return nil end
    local checked, absent, unchecked, names = 0, 0, 0, {}
    for _, item in ipairs(M.Vendors(recipe)) do
        local onSale = ns.Merchant.OnSaleAtLastVisit(recipe, item.npc.id)
        if onSale == nil then unchecked = unchecked + 1
        else
            checked = checked + 1
            if onSale == false then
                absent = absent + 1
                names[#names + 1] = ("%s (%s)"):format(item.npc.name or "?", date("%d %b", ns.Merchant.LastVisit(item.npc.id).at))
            end
        end
    end
    if absent == 0 or absent < checked then return nil end
    local others = #(recipe.source or {}) > 1 and " Its other sources (below) may still work." or ""
    if unchecked == 0 then
        return C(BAD, "Probably not available right now: ") .. ("no vendor had it on sale when you visited: %s."):format(table.concat(names, ", "))
            .. C(DIM, " Blizzard may be keeping it off sale for now, or it was sold out." .. others)
    end
    return C(WARN, "Possibly not available right now: ") .. ("%s didn't have it on sale when you visited; %d other %s not checked yet."):format(
        table.concat(names, ", "), unchecked, ns.Plural(unchecked, "vendor")) .. C(DIM, others)
end

function D.Vendors(row, lines)
    local recipe = row.recipe
    local seen = {}
    for _, s in ipairs(D.Seen(recipe)) do seen[s.npc] = s.entry end
    local mine, theirs, listed = {}, 0, {}
    for _, v in ipairs(recipe.vendors or {}) do
        local npc = Q.Npc(v.npc) or { id = v.npc, area = v.area }
        local usable = (not v.faction or v.faction == P.Faction()) and P.FriendlyTo(npc.faction)
        if usable then
            mine[#mine + 1] = { npc = npc, vendor = v }
        else
            theirs = theirs + 1
        end
        listed[v.npc] = true
    end
    if #mine == 0 and theirs > 0 then
        lines[#lines + 1] = BULLET .. C(BAD, ("Only sold by %d %s of the other faction."):format(theirs, ns.Plural(theirs, "vendor")))
    end
    local here = P.MapID()
    table.sort(mine, function(a, b)
        local ah, bh = here and ns.UiMapByArea[a.npc.area or 0] == here, here and ns.UiMapByArea[b.npc.area or 0] == here
        if ah ~= bh then return ah end
        return (a.npc.name or "") < (b.npc.name or "")
    end)
    for _, item in ipairs(mine) do
        local npc, v = item.npc, item.vendor
        lines[#lines + 1] = ("%s%s - %s%s"):format(BULLET, NpcText(npc), D.Place(npc.area or v.area, npc.x, npc.y, npc.name, npc.id), HereTag(npc, here))
        if v.areas then
            local zones = {}
            for _, area in ipairs(v.areas) do if area > 0 then zones[#zones + 1] = P.AreaName(area) end end
            lines[#lines + 1] = SUB .. C(WARN, "Travels between: " .. table.concat(zones, ", ")
                .. (v.areas[#v.areas] == -1 and " and more" or "") .. ".")
        end
        local absent = NotOnSaleText(recipe, v.npc)
        lines[#lines + 1] = SUB .. (absent or D.StockText(seen[v.npc]))
        local price = D.PriceText(not absent and seen[v.npc] or nil, recipe)
        if price then lines[#lines + 1] = SUB .. price end
    end
    if theirs > 0 and #mine > 0 then
        lines[#lines + 1] = BULLET .. C(DIM, ("+%d %s for the other faction"):format(theirs, ns.Plural(theirs, "vendor")))
    end
    for npcID, entry in pairs(seen) do
        if not listed[npcID] then
            lines[#lines + 1] = ("%s%s %s"):format(BULLET, entry.vendor or ("NPC " .. npcID), C(GOOD, "(you saw it sold here)"))
            lines[#lines + 1] = SUB .. D.StockText(entry)
            local price = D.PriceText(entry, recipe)
            if price then lines[#lines + 1] = SUB .. price end
        end
    end
end

function D.DropsSection(row, lines)
    local recipe = row.recipe
    if not Q.Available() then
        lines[#lines + 1] = BULLET .. "Dropped by monsters. " .. C(DIM, "Install QuestieDB to see which ones and where.")
        return
    end
    local drops = Q.Drops(recipe.teach)
    if not drops or (drops.total == 0 and #drops.objects == 0 and #drops.containers == 0) then
        lines[#lines + 1] = BULLET .. "World drop: QuestieDB doesn't know which monsters drop it."
        local ilvl = recipe.teach and Q.Get("Item", recipe.teach, "itemLevel")
        if ilvl and ilvl > 1 then
            lines[#lines + 1] = SUB .. C(DIM, ("Recipe item level %d: world drops usually come from monsters around that level."):format(ilvl))
        end
        return
    end
    if drops.world then
        local w = drops.world
        local levels = w.levelLow and (w.levelLow == w.levelHigh and (" around level " .. w.levelLow)
            or (", mostly level %d-%d"):format(w.levelLow, w.levelHigh)) or ""
        -- Many monsters in one zone is a zone drop ("Barrens mobs"), not a world drop.
        local top = w.zones[1]
        if top and top[2] >= drops.total * 0.5 then
            lines[#lines + 1] = ("%s%d kinds of monsters drop it%s, %d of them in %s."):format(BULLET, drops.total, levels,
                top[2], C(GOLD, P.AreaName(top[1])))
        else
            lines[#lines + 1] = ("%s%s: %d kinds of monsters drop it%s."):format(BULLET, C(GOLD, "World drop"), drops.total, levels)
        end
        local zones = {}
        for i = 1, math.min(5, #w.zones) do zones[#zones + 1] = ("%s (%d)"):format(P.AreaName(w.zones[i][1]), w.zones[i][2]) end
        if #zones > 1 then lines[#lines + 1] = SUB .. "Most of them in: " .. table.concat(zones, ", ") end
        local nearby = Q.DroppersIn(drops, P.MapID(), 4)
        if #nearby > 0 then
            local names = {}
            for _, npc in ipairs(nearby) do
                local lvl = LevelText(npc.minLevel, npc.maxLevel)
                names[#names + 1] = npc.name .. (lvl and C(DIM, " (" .. lvl .. ")") or "")
            end
            lines[#lines + 1] = SUB .. C(GOOD, "In your zone: ") .. table.concat(names, ", ")
        end
    end
    for _, npc in ipairs(drops.npcs) do
        local info = {}
        local lvl = LevelText(npc.minLevel, npc.maxLevel)
        if lvl then info[#info + 1] = lvl end
        if RANK_LABELS[npc.rank] then info[#info + 1] = RANK_LABELS[npc.rank] end
        lines[#lines + 1] = ("%s%s%s - %s"):format(BULLET, npc.name, #info > 0 and C(DIM, " (" .. table.concat(info, ", ") .. ")") or "",
            D.Place(npc.area, npc.x, npc.y, npc.name))
    end
    for _, object in ipairs(drops.objects) do
        lines[#lines + 1] = ("%sIn %s - %s"):format(BULLET, C(GOLD, object.name), D.Place(object.area, object.x, object.y, object.name))
    end
    for _, container in ipairs(drops.containers) do
        lines[#lines + 1] = ("%sInside %s"):format(BULLET, D.ItemLink(container.id, container.name))
    end
end

-- Status of a quest, or of a group of same-named copies (any copy done counts).
local function QuestStatus(ids)
    for _, id in ipairs(ids) do if P.QuestDone(id) then return OK, C(GOOD, "done") end end
    for _, id in ipairs(ids) do if P.QuestInLog(id) then return MAYBE, C(WARN, "in your quest log") end end
    return NO, C(DIM, "not done")
end

-- Prerequisites, earliest first. Alternatives (any one is enough) share a line; same-named copies show once.
local function ChainLines(questID)
    local chain, out, i = Q.QuestChain(questID), {}, 1
    while i <= #chain do
        local step, j = chain[i], i + 1
        if step.any then
            while j <= #chain and chain[j].any and chain[j].parent == step.parent do j = j + 1 end
        end
        local byName, names = {}, {}
        for k = i, j - 1 do
            local quest = chain[k].quest
            if not byName[quest.name] then byName[quest.name] = { quest = quest, ids = {} }; names[#names + 1] = quest.name end
            table.insert(byName[quest.name].ids, quest.id)
        end
        local parts = {}
        for _, name in ipairs(names) do
            local mark, status = QuestStatus(byName[name].ids)
            parts[#parts + 1] = mark .. " " .. D.QuestLink(byName[name].quest) .. " - " .. status
        end
        out[#out + 1] = (#parts > 1 and C(DIM, "one of: ") or "") .. table.concat(parts, C(DIM, ", "))
        i = j
    end
    return out
end

local function AddUnique(list, seen, item, key)
    if not seen[key] then seen[key] = true; list[#list + 1] = item end
end

-- Quests for this character (faction and race), with same-named copies (WoW Forever has one per starting
-- zone) merged into one entry: { key, quest, ids, q, starters, objects, items }
local function QuestGroups(recipe)
    local groups, order = {}, {}
    for _, q in ipairs(recipe.quests or {}) do
        if (not q.faction or q.faction == P.Faction()) and Q.ForMyRace(q.id) then
            local quest = Q.Quest(q.id)
            local key = quest and quest.name or ("#" .. q.id)
            local g = groups[key]
            if not g then
                g = { key = key, quest = quest, ids = {}, q = q, starters = {}, objects = {}, items = {}, seen = {} }
                groups[key] = g
                order[#order + 1] = g
            end
            g.ids[#g.ids + 1] = q.id
            if quest then
                for _, npc in ipairs(quest.starters) do AddUnique(g.starters, g.seen, npc, "n" .. npc.id) end
                for _, object in ipairs(quest.objects) do AddUnique(g.objects, g.seen, object, "o" .. object.id) end
                for _, itemID in ipairs(quest.items or {}) do AddUnique(g.items, g.seen, itemID, "i" .. itemID) end
            end
        end
    end
    return order
end

function D.Quests(row, lines)
    local groups = QuestGroups(row.recipe)
    if #groups == 0 and #(row.recipe.quests or {}) > 0 then
        lines[#lines + 1] = BULLET .. C(BAD, "Only for another faction or race.")
    end
    for _, g in ipairs(groups) do
        local quest, mark, status = g.quest, QuestStatus(g.ids)
        if not quest then
            local q = g.q
            lines[#lines + 1] = ("%s%s Quest %d in %s%s - %s"):format(BULLET, mark, q.id, P.AreaName(q.area) or "?",
                q.level and (" (level " .. q.level .. ")") or "", status)
            if not Q.Available() then lines[#lines + 1] = SUB .. C(DIM, "Install QuestieDB for its name, starter and chain.") end
        else
            local needs = quest.requiredLevel or g.q.level
            lines[#lines + 1] = ("%s%s %s%s - %s"):format(BULLET, mark, D.QuestLink(quest),
                needs and needs > 0 and C(P.Level() >= needs and DIM or BAD, " (needs level " .. needs .. ")") or "", status)
            local here = SortByHere(g.starters)
            if #g.starters == 1 then
                local npc = g.starters[1]
                lines[#lines + 1] = SUB .. "Starts at " .. NpcText(npc) .. " - " .. D.Place(npc.area, npc.x, npc.y, npc.name) .. HereTag(npc, here)
            elseif #g.starters > 1 then
                lines[#lines + 1] = SUB .. "Starts at any of:"
                for _, npc in ipairs(g.starters) do
                    lines[#lines + 1] = SUB .. "  " .. NpcText(npc) .. " - " .. D.Place(npc.area, npc.x, npc.y, npc.name) .. HereTag(npc, here)
                end
            end
            for _, object in ipairs(g.objects) do
                lines[#lines + 1] = SUB .. "Starts at " .. C(GOLD, object.name or "an object") .. " - " .. D.Place(object.area, object.x, object.y, object.name)
            end
            for _, itemID in ipairs(g.items) do
                lines[#lines + 1] = SUB .. "Starts from the item " .. D.ItemLink(itemID)
            end
            if type(quest.skill) == "table" and quest.skill[1] and (quest.skill[2] or 0) > 1 then
                local s = P.Skill(quest.skill[1])
                local have = s and s.rank or 0
                lines[#lines + 1] = SUB .. ("%s Needs %s %d %s"):format(have >= quest.skill[2] and OK or NO,
                    P.ProfessionName(quest.skill[1]) or "skill", quest.skill[2], C(DIM, "(you have " .. have .. ")"))
            end
            if type(quest.rep) == "table" and quest.rep[1] then
                local have, name = P.Reputation(quest.rep[1])
                lines[#lines + 1] = SUB .. ("Needs %d reputation with %s %s"):format(quest.rep[2] or 0, C(GOLD, name or ("faction " .. quest.rep[1])),
                    C(DIM, "(you are " .. (have and P.StandingName(have) or "not met yet") .. ")"))
            end
            local chain = ChainLines(g.ids[1])
            if #chain > 0 then
                lines[#lines + 1] = SUB .. "Do these first:"
                for _, line in ipairs(chain) do lines[#lines + 1] = SUB .. "  " .. line end
            end
        end
    end
end

function D.WorldObject(row, lines)
    local drops = Q.Available() and Q.Drops(row.recipe.teach)
    if drops and #drops.objects > 0 then
        for _, object in ipairs(drops.objects) do
            lines[#lines + 1] = ("%sFrom %s - %s"):format(BULLET, C(GOLD, object.name), D.Place(object.area, object.x, object.y, object.name))
        end
    else
        lines[#lines + 1] = BULLET .. "Learned from an object in the world (a book, a scroll, a chest)."
            .. (Q.Available() and C(DIM, " QuestieDB doesn't say where.") or C(DIM, " Install QuestieDB to see where."))
    end
end

function D.AuctionHouse(row, lines)
    local recipe = row.recipe
    if not recipe.teach or recipe.bound ~= false then return false end
    lines[#lines + 1] = BULLET .. "Tradeable: look for " .. D.ItemLink(recipe.teach) .. " on the Auction House or ask in trade chat."
    lines[#lines + 1] = SUB .. C(DIM, "Shift-click the recipe item into the Auction House search box.")
    local api = _G.Auctionator and _G.Auctionator.API and _G.Auctionator.API.v1
    if api and api.GetAuctionPriceByItemID then
        local ok, price = pcall(api.GetAuctionPriceByItemID, addonName, recipe.teach)
        if ok and price then
            local age = api.GetAuctionAgeByItemID and select(2, pcall(api.GetAuctionAgeByItemID, addonName, recipe.teach))
            lines[#lines + 1] = SUB .. "Auctionator's last price: " .. ns.Money(price)
                .. (type(age) == "number" and C(DIM, (" (%d %s ago)"):format(age, ns.Plural(age, "day"))) or "")
        elseif ok then
            lines[#lines + 1] = SUB .. C(DIM, "Auctionator hasn't seen it on the Auction House.")
        end
    end
    return true
end

---------------------------------------------------------------------------
-- Everything for one row: list of lines (section headings are gold)
---------------------------------------------------------------------------
local SECTION_TITLES = { trainer = "Trainer", vendor = "Vendor", drop = "Drop", quest = "Quest",
    world_object = "Object in the world", crafted = "Crafted" }

function D.Build(row)
    local lines = {}
    local function Heading(text)
        if #lines > 0 then lines[#lines + 1] = " " end
        lines[#lines + 1] = C(GOLD, text)
    end
    local recipe = row.recipe
    lines[#lines + 1] = D.Verdict(row)
    local availability = D.Availability(row)
    if availability then lines[#lines + 1] = availability end
    if row.otherFaction then lines[#lines + 1] = C(BAD, "Only the other faction can get this recipe.") end
    Heading("Requirements")
    D.Requirements(row, lines)

    local sources = recipe.source or {}
    if #sources == 0 then
        Heading("How to get it")
        lines[#lines + 1] = BULLET .. C(DIM, "Nobody has recorded where this recipe comes from yet.")
    end
    for _, source in ipairs(sources) do
        Heading(SECTION_TITLES[source] or source)
        if source == "trainer" then D.Trainers(row, lines)
        elseif source == "vendor" then D.Vendors(row, lines)
        elseif source == "drop" then D.DropsSection(row, lines)
        elseif source == "quest" then D.Quests(row, lines)
        elseif source == "world_object" then D.WorldObject(row, lines)
        elseif source == "crafted" then lines[#lines + 1] = BULLET .. "Made with another profession: buy it from a crafter."
        else lines[#lines + 1] = BULLET .. tostring(source) end
    end
    local ahLines = {}
    if D.AuctionHouse(row, ahLines) then
        Heading("Auction House")
        for _, line in ipairs(ahLines) do lines[#lines + 1] = line end
    end
    return lines
end
