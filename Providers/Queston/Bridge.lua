local _, ns = ...

-- QuestonForever SDK Bridge: safe guarded accessors & native FireCallback subscription.
-- This folder (Providers/Queston/*) is the ONLY place in PartySync allowed to touch _G.QuestonForever.
local Bridge = {
    OWNER_KEY = "PartySync_Bridge",
    subscribed = {},
}
ns.QuestonBridge = Bridge

function Bridge:Get()
    local q = rawget(_G, "QuestonForever")
    if type(q) == "table" then
        return q
    end
    return nil
end

function Bridge:IsAvailable()
    return self:Get() ~= nil
end

function Bridge:SafeNumber(Q, val)
    if Q and type(Q.SafeNumber) == "function" then
        return Q:SafeNumber(val)
    end
    local n = tonumber(val)
    if type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge then
        return n
    end
    return nil
end

function Bridge:SafeString(Q, val, fallback)
    if Q and type(Q.SafeString) == "function" then
        return Q:SafeString(val, fallback or "")
    end
    if type(val) == "string" then
        return val
    end
    return fallback or ""
end

function Bridge:ValidPoint(Q, mapVal, xVal, yVal)
    local m = self:SafeNumber(Q, mapVal)
    local px = self:SafeNumber(Q, xVal)
    local py = self:SafeNumber(Q, yVal)
    if m and m > 0 and px and py and px >= 0 and px <= 1 and py >= 0 and py <= 1 then
        return math.floor(m), px, py
    end
    return nil
end

function Bridge:SplitCSV(csv)
    local out = {}
    if type(csv) ~= "string" or csv == "" then
        return out
    end
    for item in csv:gmatch("([^,]+)") do
        if item ~= "" then
            out[#out + 1] = item
        end
    end
    return out
end

function Bridge:ResolveQuestTitle(questID)
    if type(questID) ~= "number" or questID <= 0 then
        return ""
    end
    if ns.Platform and ns.Platform.QuestLog then
        local t = ns.Platform.QuestLog:GetTitle(questID)
        if t ~= "" then
            return t
        end
    end
    local Q = self:Get()
    if Q and Q.Data and type(Q.Data.QuestTitle) == "function" then
        local ok, title = pcall(Q.Data.QuestTitle, Q.Data, questID)
        if ok and type(title) == "string" and title ~= "" then
            return title
        end
    end
    return ""
end

function Bridge:IsQuestInLog(questID)
    if type(questID) ~= "number" or questID <= 0 then
        return false
    end
    local Q = self:Get()
    if Q and Q.QuestState and type(Q.QuestState.InLog) == "function" then
        local ok, inLog = pcall(Q.QuestState.InLog, Q.QuestState, questID)
        if ok and inLog then
            return true
        end
    end
    if ns.Platform and ns.Platform.QuestLog then
        return ns.Platform.QuestLog:IsOnQuest(questID)
    end
    return false
end

function Bridge:IsQuestCompleted(questID)
    if type(questID) ~= "number" or questID <= 0 then
        return false
    end
    local Q = self:Get()
    if Q and Q.QuestState and type(Q.QuestState.IsCompleted) == "function" then
        local ok, done = pcall(Q.QuestState.IsCompleted, Q.QuestState, questID)
        if ok and done == true then
            return true
        end
    end
    if ns.Platform and ns.Platform.QuestLog then
        return ns.Platform.QuestLog:IsCompleted(questID)
    end
    return false
end

local CALLBACK_MAP = {
    PLAN_CHANGED = "PROVIDER_PLAN_CHANGED",
    PLAN_SHELF_CHANGED = "PROVIDER_PLAN_CHANGED",
    GUIDE_OWNER_CHANGED = "PROVIDER_PLAN_CHANGED",
    FOCUS_CHANGED = "PROVIDER_WAYPOINT_CHANGED",
    WaypointQueuesUpdated = "PROVIDER_WAYPOINT_CHANGED",
    QUEST_STATE_CHANGED = "PROVIDER_QUEST_CHANGED",
    CHAINS_READY = "PROVIDER_CHAINS_READY",
    WINDOW_OPENED = "PROVIDER_WINDOW_OPENED",
}

function Bridge:Attach(ctx)
    local Q = self:Get()
    if not Q or type(Q.RegisterCallback) ~= "function" then
        return false
    end
    local bus = ctx and ctx.eventBus or ns.EventBus
    if not bus then
        return false
    end
    for qEvent, psTopic in pairs(CALLBACK_MAP) do
        if not self.subscribed[qEvent] then
            self.subscribed[qEvent] = true
            local topic = psTopic
            pcall(Q.RegisterCallback, Q, qEvent, self.OWNER_KEY, function()
                if topic == "PROVIDER_CHAINS_READY" and ns.QuestonChainDriver and type(ns.QuestonChainDriver.InvalidateCache) == "function" then
                    ns.QuestonChainDriver:InvalidateCache()
                end
                bus:EmitCoalesced(topic, { provider = "queston", event = qEvent })
            end)
        end
    end
    return true
end

function Bridge:Detach()
    local Q = self:Get()
    if Q and type(Q.callbacks) == "table" then
        for qEvent in pairs(self.subscribed) do
            local bucket = Q.callbacks[qEvent]
            if type(bucket) == "table" then
                bucket[self.OWNER_KEY] = nil
            end
        end
    end
    if ns.QuestonChainDriver and type(ns.QuestonChainDriver.InvalidateCache) == "function" then
        ns.QuestonChainDriver:InvalidateCache()
    end
    self.subscribed = {}
end
