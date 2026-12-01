-- Tooltip: on a recipe item (Auction House, vendor, loot, chat link), say whether this character needs it.
local addonName, ns = ...
local log = ns.Logger("Tooltip")
local P, M = ns.Player, ns.Model

local T = {}
ns.Tooltip = T

-- The line for a recipe item, or nil when it isn't for one of this character's professions.
function T.Line(itemID)
    local known = itemID and M.byTeach[itemID]
    if not known then return nil end
    local skill = P.Skill(known.profession)
    if not skill then return nil end
    local recipe = known.recipe
    if P.Knows(recipe.spell) then return nil end   -- the game already says "Already known"
    if not M.ForMyFaction(recipe) then return ns.Color(ns.DIM, "Missing Recipes: not for your faction") end
    if recipe.skill and skill.rank < recipe.skill then
        return ns.Color(ns.WARN, ("Missing recipe: needs %s %d (you have %d)"):format(skill.name, recipe.skill, skill.rank))
    end
    return ns.Color(ns.GOOD, ("Missing recipe: you can learn it (%s %d)"):format(skill.name, skill.rank))
end

local function ItemIDFromTooltip(tooltip, data)
    if data and data.id then return data.id end
    if tooltip.GetItem then
        local _, link = tooltip:GetItem()
        local id = link and link:match("item:(%d+)")
        return id and tonumber(id)
    end
end

local function OnItem(tooltip, data)
    if not ns.db or not ns.db.settings.tooltip then return end
    local line = T.Line(ItemIDFromTooltip(tooltip, data))
    if line then
        tooltip:AddLine(line)
        tooltip:AddLine(ns.Color(ns.DIM, "/mr to see where to get your missing recipes"))
    end
end

ns.Listen("LOADED", function()
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
            ns.SafeCall("Tooltip", OnItem, tooltip, data)
        end)
    elseif GameTooltip and GameTooltip.HookScript then
        for _, tip in ipairs({ GameTooltip, ItemRefTooltip }) do
            if tip then pcall(tip.HookScript, tip, "OnTooltipSetItem", function(t) ns.SafeCall("Tooltip", OnItem, t) end) end
        end
    else
        log.warn("No tooltip hook available on this client")
    end
end)
