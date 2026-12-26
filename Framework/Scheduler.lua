local _, ns = ...

-- Debounce, throttle, and combat-safe deferred action queue.
local Scheduler = {
    timers = {},
    throttles = {},
    combatQueue = {},
    combatOrder = {},
    eventFrame = nil,
}
ns.Scheduler = Scheduler

local function Now()
    if ns.Platform and ns.Platform.Time then
        return ns.Platform.Time:Now()
    end
    return 0
end

local function After(seconds, fn)
    if ns.Platform and ns.Platform.Time then
        ns.Platform.Time:After(seconds, fn)
    else
        fn()
    end
end

local function UpdateCombatStore()
    local inCombat = ns.Platform and ns.Platform.Combat and ns.Platform.Combat:InLockdown() or false
    local count = #Scheduler.combatOrder
    if ns.Store then
        ns.Store:Patch("combat", {
            inCombat = inCombat,
            queuedCount = count,
            summary = Scheduler:GetQueuedSummary(),
        })
    end
end

function Scheduler:Debounce(key, delay, fn)
    if type(key) ~= "string" or type(fn) ~= "function" then
        return
    end
    local token = {}
    self.timers[key] = token
    After(delay or 0, function()
        if self.timers[key] ~= token then
            return
        end
        self.timers[key] = nil
        local ok, err = pcall(fn)
        if not ok and ns.Logger then
            ns.Logger:Error("Debounce '" .. key .. "': " .. tostring(err))
        end
    end)
end

function Scheduler:Cancel(key)
    if type(key) == "string" then
        self.timers[key] = nil
    end
end

function Scheduler:Throttle(key, interval, fn)
    if type(key) ~= "string" or type(fn) ~= "function" then
        return false
    end
    local now = Now()
    local last = self.throttles[key] or -1e9
    if (now - last) < (interval or 0) then
        return false
    end
    self.throttles[key] = now
    local ok, err = pcall(fn)
    if not ok and ns.Logger then
        ns.Logger:Error("Throttle '" .. key .. "': " .. tostring(err))
    end
    return true
end

function Scheduler:RunOutOfCombat(key, label, fn)
    if type(fn) ~= "function" then
        return false
    end
    local inCombat = ns.Platform and ns.Platform.Combat and ns.Platform.Combat:InLockdown() or false
    if not inCombat then
        fn()
        return true
    end
    local qKey = tostring(key or label or "action")
    if not self.combatQueue[qKey] then
        self.combatOrder[#self.combatOrder + 1] = qKey
    end
    self.combatQueue[qKey] = { label = tostring(label or qKey), fn = fn }
    UpdateCombatStore()
    if ns.Logger then
        ns.Logger:Warn(string.format(ns.L.COMBAT_ENQUEUED, tostring(label or qKey)))
    end
    return false
end

function Scheduler:HasQueuedCombat()
    return #self.combatOrder > 0
end

function Scheduler:GetQueuedSummary()
    local labels = {}
    for i = 1, #self.combatOrder do
        local item = self.combatQueue[self.combatOrder[i]]
        if item and item.label then
            labels[#labels + 1] = item.label
        end
    end
    return table.concat(labels, ", ")
end

function Scheduler:FlushCombatQueue()
    if #self.combatOrder == 0 then
        UpdateCombatStore()
        return 0
    end
    local order = self.combatOrder
    local queue = self.combatQueue
    self.combatOrder = {}
    self.combatQueue = {}
    local count = #order
    if ns.Logger then
        ns.Logger:Info(string.format(ns.L.COMBAT_FLUSHED, count), false)
    end
    for i = 1, count do
        local item = queue[order[i]]
        if item and type(item.fn) == "function" then
            local ok, err = pcall(item.fn)
            if not ok and ns.Logger then
                ns.Logger:Error("CombatQueue '" .. tostring(item.label) .. "': " .. tostring(err))
            end
        end
    end
    UpdateCombatStore()
    return count
end

function Scheduler:Initialize()
    if self.eventFrame or type(CreateFrame) ~= "function" then
        return
    end
    local f = CreateFrame("Frame")
    self.eventFrame = f
    f:RegisterEvent("PLAYER_REGEN_DISABLED")
    f:RegisterEvent("PLAYER_REGEN_ENABLED")
    f:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_ENABLED" then
            Scheduler:FlushCombatQueue()
        else
            UpdateCombatStore()
        end
    end)
    UpdateCombatStore()
end
