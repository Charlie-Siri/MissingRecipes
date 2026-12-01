-- Dumps What's Training's WoW Forever recipe tables (MIT, by Sveng) as JSON for build_data.py.
-- Usage: luajit tools/dump_whatstraining.lua <WhatsTraining addon folder> > build/wt.json
local wtDir = assert(arg[1], "usage: dump_whatstraining.lua <WhatsTraining folder>")
local recipeDir = wtDir .. "/Crafting/Recipes/Camelot"

-- English names for ns.L.FACTION_<id>, ns.L.Journeyman, ... from the enUS block (the first one in the file).
local english = {}
do
    local f = assert(io.open(wtDir .. "/LocalizationFallbacks.lua"))
    local text = f:read("*a")
    f:close()
    local enUS = assert(text:match("enUS%s*=%s*(%b{})"), "enUS block not found")
    for key, value in enUS:gmatch("([%w_]+)%s*=%s*\"(.-)\"") do english[key] = english[key] or value end
end

local missing = {}
local ns = { L = setmetatable({}, { __index = function(_, k)
    if english[k] then return english[k] end
    missing[k] = true
    return k
end }) }

local PROFESSIONS = { "Alchemy", "Blacksmithing", "Cooking", "Enchanting", "Engineering", "FirstAid", "Fishing",
    "Herbalism", "Leatherworking", "Mining", "Skinning", "Tailoring" }
for _, name in ipairs(PROFESSIONS) do
    assert(loadfile(recipeDir .. "/" .. name .. ".lua"))("WhatsTraining", ns)
end

-- Minimal JSON writer: tables with only 1..n keys become arrays, others objects (keys sorted for stable output).
local function encode(v, out)
    local t = type(v)
    if t == "nil" then out[#out + 1] = "null"
    elseif t == "boolean" then out[#out + 1] = tostring(v)
    elseif t == "number" then out[#out + 1] = (v == math.floor(v)) and ("%d"):format(v) or ("%.17g"):format(v)
    elseif t == "string" then
        out[#out + 1] = '"' .. v:gsub('[%c"\\]', function(c) return ("\\u%04x"):format(c:byte()) end) .. '"'
    elseif t == "table" then
        local n = #v
        local isArray = true
        for k in pairs(v) do
            if type(k) ~= "number" or k < 1 or k > n or k % 1 ~= 0 then isArray = false break end
        end
        if isArray then
            out[#out + 1] = "["
            for i = 1, n do
                if i > 1 then out[#out + 1] = "," end
                encode(v[i], out)
            end
            out[#out + 1] = "]"
        else
            local keys = {}
            for k in pairs(v) do keys[#keys + 1] = tostring(k) end
            table.sort(keys)
            out[#out + 1] = "{"
            for i, k in ipairs(keys) do
                if i > 1 then out[#out + 1] = "," end
                encode(k, out)
                out[#out + 1] = ":"
                local value = v[k]
                if value == nil then value = v[tonumber(k)] end
                encode(value, out)
            end
            out[#out + 1] = "}"
        end
    else
        error("cannot encode " .. t)
    end
end

local out = {}
encode({ recipes = ns.Recipes }, out)
io.write(table.concat(out), "\n")
for k in pairs(missing) do io.stderr:write("warning: no English text for ns.L.", k, "\n") end
