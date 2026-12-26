local _, ns = ...

-- Pure-Lua Owner-Scoped Pub/Sub EventBus with frame coalescing.
local EventBus = {
    topics = {},
    coalescedQueue = {},
    coalescedOrder = {},
    flushScheduled = false,
    deferFn = nil,
}
ns.EventBus = EventBus

local function DefaultDefer(fn)
    if ns.Platform and ns.Platform.Time and type(ns.Platform.Time.After) == "function" then
        ns.Platform.Time:After(0, fn)
    else
        fn()
    end
end

function EventBus:SetDefer(fn)
    self.deferFn = fn
end

function EventBus:Subscribe(topic, owner, fn)
    if type(topic) ~= "string" or owner == nil or type(fn) ~= "function" then
        return false
    end
    local bucket = self.topics[topic]
    if not bucket then
        bucket = {}
        self.topics[topic] = bucket
    end
    bucket[owner] = fn
    return true
end

function EventBus:Unsubscribe(topic, owner)
    local bucket = self.topics[topic]
    if bucket then
        bucket[owner] = nil
        if next(bucket) == nil then
            self.topics[topic] = nil
        end
    end
end

function EventBus:UnsubscribeOwner(owner)
    if owner == nil then
        return
    end
    for topic, bucket in pairs(self.topics) do
        bucket[owner] = nil
        if next(bucket) == nil then
            self.topics[topic] = nil
        end
    end
end

function EventBus:Emit(topic, payload)
    local bucket = self.topics[topic]
    if not bucket then
        return 0
    end
    local snapshot = {}
    for owner, fn in pairs(bucket) do
        snapshot[#snapshot + 1] = { owner = owner, fn = fn }
    end
    local count = 0
    for i = 1, #snapshot do
        local entry = snapshot[i]
        local ok, err = pcall(entry.fn, payload, topic)
        count = count + 1
        if not ok and ns.Logger then
            ns.Logger:Error(string.format("EventBus '%s' (%s): %s", tostring(topic), tostring(entry.owner), tostring(err)))
        end
    end
    return count
end

function EventBus:FlushCoalesced()
    self.flushScheduled = false
    if #self.coalescedOrder == 0 then
        return 0
    end
    local order = self.coalescedOrder
    local queue = self.coalescedQueue
    self.coalescedOrder = {}
    self.coalescedQueue = {}
    local emitted = 0
    for i = 1, #order do
        local topic = order[i]
        self:Emit(topic, queue[topic])
        emitted = emitted + 1
    end
    return emitted
end

function EventBus:EmitCoalesced(topic, payload)
    if type(topic) ~= "string" then
        return
    end
    if self.coalescedQueue[topic] == nil then
        self.coalescedOrder[#self.coalescedOrder + 1] = topic
    end
    self.coalescedQueue[topic] = (payload == nil) and true or payload
    if self.flushScheduled then
        return
    end
    self.flushScheduled = true
    local defer = self.deferFn or DefaultDefer
    defer(function()
        EventBus:FlushCoalesced()
    end)
end

function EventBus:Reset()
    self.topics = {}
    self.coalescedQueue = {}
    self.coalescedOrder = {}
    self.flushScheduled = false
end
