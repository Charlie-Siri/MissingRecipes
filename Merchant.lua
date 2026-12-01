-- Merchant: when you open a vendor, record the recipes it sells (stock, price, currency cost) and say which of
-- them you're missing. No database knows WoW Forever's live stock, so what you saw is what the guide shows.
local addonName, ns = ...
local log = ns.Logger("Merchant")
local P, M = ns.Player, ns.Model

local V = {}
ns.Merchant = V

local function ItemInfo(index)
    local name, price, numAvailable, extendedCost
    if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        local ok, info = pcall(C_MerchantFrame.GetItemInfo, index)
        if ok and type(info) == "table" then
            name, price, numAvailable, extendedCost = info.name, info.price, info.numAvailable, info.hasExtendedCost
        end
    end
    if not name and GetMerchantItemInfo then
        local _
        name, _, price, _, numAvailable, _, _, extendedCost = GetMerchantItemInfo(index)
    end
    return name, price, numAvailable, extendedCost
end

-- Currency/item costs of a merchant entry: { {name, amount} ... } or nil
local function Costs(index)
    if not (GetMerchantItemCostInfo and GetMerchantItemCostItem) then return nil end
    local count = GetMerchantItemCostInfo(index) or 0
    if count == 0 then return nil end
    local costs = {}
    for i = 1, count do
        local _, amount, link, currencyName = GetMerchantItemCostItem(index, i)
        local name = currencyName or (link and link:match("%[(.-)%]")) or "?"
        costs[#costs + 1] = { name = name, amount = amount }
    end
    return costs
end

-- Scan the open merchant. Returns the recipes found: { {recipe, profession, entry} ... }
function V.Scan()
    local npcID = ns.NpcIDFromGUID(UnitGUID and UnitGUID("npc"))
    if not npcID or not GetMerchantNumItems or not GetMerchantItemID then return {} end
    local found = {}
    local vendorName = UnitName("npc")
    for index = 1, GetMerchantNumItems() do
        local itemID = GetMerchantItemID(index)
        local known = itemID and M.byTeach[itemID]
        if known then
            local name, price, numAvailable, extendedCost = ItemInfo(index)
            local entry = { stock = numAvailable or -1, price = price, at = time(), vendor = vendorName }
            if extendedCost then entry.costs = Costs(index) end
            ns.db.stock[itemID] = ns.db.stock[itemID] or {}
            ns.db.stock[itemID][npcID] = entry
            found[#found + 1] = { recipe = known.recipe, profession = known.profession, entry = entry, itemID = itemID }
        end
    end
    log.info("Merchant %s (%d): %d recipe items recorded", tostring(vendorName), npcID, #found)
    return found
end

local function Alert(found)
    local missing = {}
    for _, f in ipairs(found) do
        if P.Skill(f.profession) and not P.Knows(f.recipe.spell) and M.ForMyFaction(f.recipe) then
            missing[#missing + 1] = f
        end
    end
    if #missing == 0 or not ns.db.settings.merchantAlert then return end
    ns.Print("This vendor sells %d %s you're missing:", #missing, ns.Plural(#missing, "recipe"))
    for _, f in ipairs(missing) do
        local skill = P.Skill(f.profession)
        local parts = {}
        if f.entry.stock >= 0 then parts[#parts + 1] = ns.Color(ns.WARN, ("limited, %d left"):format(f.entry.stock)) end
        if f.recipe.skill and skill.rank < f.recipe.skill then
            parts[#parts + 1] = ns.Color(ns.BAD, ("needs %s %d, you have %d"):format(skill.name, f.recipe.skill, skill.rank))
        else
            parts[#parts + 1] = ns.Color(ns.GOOD, "you can learn it")
        end
        print(("  %s %s"):format(ns.Detail.ItemLink(f.itemID), table.concat(parts, ", ")))
    end
end

ns.On("MERCHANT_SHOW", function()
    ns.After(0.3, "MerchantScan", function()   -- the item list fills in right after the window opens
        local found = V.Scan()
        Alert(found)
        if #found > 0 then ns.Fire("CHANGED") end
    end)
end)

-- Rescan after buying (stock changes), at most once a second.
local rescan = ns.Debounce(1, "MerchantRescan", function()
    if MerchantFrame and MerchantFrame:IsShown() then
        if #V.Scan() > 0 then ns.Fire("CHANGED") end
    end
end)
ns.On("MERCHANT_UPDATE", rescan)

function V.PrintStock()
    local rows = {}
    for itemID, vendors in pairs(ns.db.stock) do
        for npcID, entry in pairs(vendors) do
            rows[#rows + 1] = { itemID = itemID, npcID = npcID, entry = entry }
        end
    end
    if #rows == 0 then ns.Print("No vendor recorded yet: open a vendor that sells recipes.") return end
    table.sort(rows, function(a, b) return (a.entry.at or 0) > (b.entry.at or 0) end)
    ns.Print("%d recipe %s seen at vendors (newest first):", #rows, ns.Plural(#rows, "listing"))
    for i, r in ipairs(rows) do
        if i > 30 then print(("  ... and %d more"):format(#rows - 30)) break end
        local stock = r.entry.stock >= 0 and ns.Color(ns.WARN, "limited " .. r.entry.stock) or ns.Color(ns.GOOD, "unlimited")
        print(("  %s - %s, %s, %s"):format(ns.Detail.ItemLink(r.itemID), r.entry.vendor or ("NPC " .. r.npcID), stock,
            date("%Y-%m-%d", r.entry.at or 0)))
    end
end
