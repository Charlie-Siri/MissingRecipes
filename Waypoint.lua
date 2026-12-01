-- Waypoint: clicking coordinates sets a TomTom arrow if TomTom is installed, else the game's own map pin.
local addonName, ns = ...
local log = ns.Logger("Waypoint")

local W = {}
ns.Waypoint = W

-- x, y in 0-100. Returns how it was placed: "tomtom", "map" or nil (coordinates printed instead).
function W.Set(uiMap, x, y, label)
    local tomtom = _G.TomTom
    if tomtom and tomtom.AddWaypoint then
        local ok, err = pcall(tomtom.AddWaypoint, tomtom, uiMap, x / 100, y / 100,
            { title = label, from = ns.title, persistent = false, minimap = true, world = true, crazy = true })
        if ok then
            ns.Print("TomTom waypoint: %s (%.1f, %.1f).", label, x, y)
            return "tomtom"
        end
        log.warn("TomTom:AddWaypoint failed: %s", tostring(err))
    end
    if C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates then
        local ok, err = pcall(function()
            C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(uiMap, x / 100, y / 100))
            if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
        end)
        if ok then
            ns.Print("Map pin set: %s (%.1f, %.1f). Open the map to see it.", label, x, y)
            return "map"
        end
        log.warn("C_Map.SetUserWaypoint failed: %s", tostring(err))
    end
    ns.Print("%s is at %.1f, %.1f (map %d). Install TomTom for an arrow.", label, x, y, uiMap)
    return nil
end

-- "mrway:<uiMap>:<x>:<y>:<label>"
function W.FromLink(link)
    local uiMap, x, y, label = link:match("^mrway:(%d+):([%d%.]+):([%d%.]+):(.*)$")
    if not uiMap then return false end
    W.Set(tonumber(uiMap), tonumber(x), tonumber(y), label ~= "" and label or "Waypoint")
    return true
end
