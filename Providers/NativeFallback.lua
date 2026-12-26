local _, ns = ...

-- Zero-dependency Native Fallback Provider (priority 10).
-- Allows teammates without QuestonForever to still receive waypoints & share quests.
local NativeFallback = {
    id = "native",
    displayName = "Native Fallback",
    priority = 10,
    capabilities = {
        waypoint = {},
    },
}
ns.NativeFallback = NativeFallback

function NativeFallback:IsAvailable()
    return true
end

local WaypointCap = {}
NativeFallback.capabilities.waypoint = WaypointCap

function WaypointCap:Capture()
    if ns.Platform and ns.Platform.Map then
        local wp = ns.Platform.Map:GetUserWaypoint()
        if wp and wp.mapID > 0 then
            return wp, nil
        end
    end
    return nil, "no_active_waypoint"
end

function WaypointCap:Apply(wp)
    if type(wp) ~= "table" then
        return false, "invalid_waypoint"
    end
    local mapID = math.floor(tonumber(wp.mapID) or 0)
    local x = tonumber(wp.x) or 0
    local y = tonumber(wp.y) or 0
    if mapID <= 0 then
        return false, "no_coords"
    end
    local ok, err = ns.Platform.Map:SetUserWaypoint(mapID, x, y)
    if not ok then
        return false, err
    end
    local label = (type(wp.title) == "string" and wp.title ~= "") and wp.title or ns.Platform.Map:GetMapName(mapID)
    return true, label
end

function WaypointCap:ApplyQueue(stops)
    if type(stops) ~= "table" or #stops == 0 then
        return false, "empty_stops", 0
    end
    local ok, label = self:Apply(stops[1])
    return ok, label, ok and 1 or 0
end

function WaypointCap:FocusQuest(_questID)
    return false, "no_coords"
end

if ns.ProviderRegistry then
    ns.ProviderRegistry:Register(NativeFallback)
end
