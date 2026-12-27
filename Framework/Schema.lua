local _, ns = ...

-- Pure-Lua SavedVariables schema validator & sanitizer.
-- Dimensions are ALWAYS clamped via SafeDimension (never angle-wrapped with % 360).
local Schema = {}
ns.Schema = Schema

Schema.DEFAULTS = {
    enabled = true,
    guidedDefault = false,
    syncPlan = true,
    syncWaypoint = true,
    scopeToActivePlan = false,
    showMinimapButton = true,
    hideUIWhenSolo = false,
    showChatMessages = true,
    enableQuestonHook = true,
    enableAmbientDock = true,
    enableTrackerBadges = true,
    enableHoldUp = true,
    enableAutoSync = false,
    debug = false,
    minimapAngle = 205,
    mode = "tactical",
    hubWidth = 760,
    hubHeight = 560,
    guidedWidth = 520,
    guidedHeight = 380,
    drawerWidth = 390,
    drawerHeight = 560,
    dockX = -220,
    dockY = -120,
}

Schema.DIMENSION_BOUNDS = {
    hubWidth = { 640, 1280 },
    hubHeight = { 440, 880 },
    guidedWidth = { 420, 760 },
    guidedHeight = { 340, 640 },
    drawerWidth = { 340, 640 },
    drawerHeight = { 440, 880 },
    dockX = { -2000, 2000 },
    dockY = { -2000, 2000 },
}

Schema.ENUMS = {
    mode = {
        guided = true,
        tactical = true,
    },
}

local function IsFiniteNumber(v)
    return type(v) == "number" and v == v and v > -math.huge and v < math.huge
end

function Schema.SafeBoolean(value, fallback)
    if type(value) == "boolean" then
        return value
    end
    return fallback
end

function Schema.SafeAngle(value, fallback)
    if IsFiniteNumber(value) then
        return value % 360
    end
    return fallback
end

function Schema.SafeDimension(value, fallback, minVal, maxVal)
    if IsFiniteNumber(value) then
        if value < minVal then return minVal end
        if value > maxVal then return maxVal end
        return math.floor(value + 0.5)
    end
    return fallback
end

function Schema.SafeEnum(value, allowed, fallback)
    if type(value) == "string" and allowed and allowed[value] then
        return value
    end
    return fallback
end

function Schema:SanitizeDB(raw)
    local db = (type(raw) == "table") and raw or {}
    for key, defaultVal in pairs(self.DEFAULTS) do
        local vtype = type(defaultVal)
        if vtype == "boolean" then
            db[key] = Schema.SafeBoolean(db[key], defaultVal)
        elseif vtype == "number" then
            local bounds = self.DIMENSION_BOUNDS[key]
            if bounds then
                db[key] = Schema.SafeDimension(db[key], defaultVal, bounds[1], bounds[2])
            elseif key == "minimapAngle" then
                db[key] = Schema.SafeAngle(db[key], defaultVal)
            elseif not IsFiniteNumber(db[key]) then
                db[key] = defaultVal
            end
        elseif vtype == "string" then
            local allowed = self.ENUMS[key]
            if allowed then
                db[key] = Schema.SafeEnum(db[key], allowed, defaultVal)
            elseif type(db[key]) ~= "string" then
                db[key] = defaultVal
            end
        end
    end
    return db
end
