local _, ns = ...

-- Topic-based message Router sitting atop Framer & Codec.
-- Stays asleep when solo (unregisters CHAT_MSG_ADDON); supports Loopback Test Mode.
-- Includes a token-bucket priority TX queue with coalescing & exponential backoff
-- to stay politely below WoW Forever 1.60.1's addon message throttle.
local PRIORITY_MAP = {
    high = 1,
    normal = 2,
    low = 3,
}

local MSG_PRIORITY = {
    SYNC_WP = 1,
    SYNC_PLAN = 1,
    SYNC_REQ = 1,
    SYNC_ACK = 1,
    SHARE_REQ = 1,
    LEAD_OFFER = 1,
    LEAD_ACCEPT = 1,
    LEAD_RELEASE = 1,
    HELLO_REQ = 2,
    HELLO = 2,
    PLAN_STATE = 2,
    MEMBER_WP = 2,
    QLOG_REQ = 3,
    QLOG_DATA = 3,
    CHAIN_QUERY = 3,
    CHAIN_REPLY = 3,
}

local COALESCABLE = {
    HELLO_REQ = true,
    HELLO = true,
    PLAN_STATE = true,
    MEMBER_WP = true,
    QLOG_REQ = true,
    QLOG_DATA = true,
    CHAIN_QUERY = true,
}

local Router = {
    deps = { "Logger" },
    BUCKET_CAPACITY = 6,
    REFILL_RATE = 1.2,
    CHUNK_GAP = 0.06,
    THROTTLE_BACKOFFS = { 1.2, 2.0, 3.5, 5.0 },
    LOCKDOWN_BACKOFF = 5.0,
    MAX_RETRIES = 6,
    MAX_QUEUE_SIZE = 64,
    handlers = {},
    passiveHandlers = {},
    reassembler = nil,
    nextMsgId = 1,
    eventFrame = nil,
    prefixRegistered = false,
    txQueue = { {}, {}, {} },
    tokens = 6,
    tokensAt = nil,
    pausedUntil = 0,
    backoffStep = 0,
    pumpToken = nil,
    pumpTargetTime = nil,
    stats = {
        sent = 0,
        received = 0,
        refused = 0,
        retried = 0,
        throttled = 0,
        coalesced = 0,
        dropped = 0,
        lastError = nil,
        lastRxType = nil,
        lastRxSender = nil,
        lastRxRawSender = nil,
        prefixResult = nil,
    },
}
ns.Router = Router

local function Now()
    return (ns.Platform and ns.Platform.Time) and ns.Platform.Time:Now() or 0
end

function Router:Refill(now)
    local t = type(now) == "number" and now or Now()
    if self.tokensAt == nil then
        self.tokensAt = t
        return
    end
    if t > self.tokensAt then
        self.tokens = math.min(self.BUCKET_CAPACITY, (self.tokens or 0) + (t - self.tokensAt) * self.REFILL_RATE)
        self.tokensAt = t
    end
end

function Router:GetQueueDepth()
    local q = self.txQueue
    if not q then
        return 0
    end
    return #(q[1] or {}) + #(q[2] or {}) + #(q[3] or {})
end

function Router:GetTokens()
    self:Refill(Now())
    return self.tokens or 0
end

function Router:GetPauseRemaining()
    return math.max(0, (self.pausedUntil or 0) - Now())
end

function Router:ClearQueue()
    self.txQueue = { {}, {}, {} }
    self.pumpToken = nil
    self.pumpTargetTime = nil
    self.pausedUntil = 0
    self.backoffStep = 0
end

function Router:CoalesceQueued(prio, msgType, channel, target)
    local lane = self.txQueue[prio]
    if not lane or #lane == 0 then
        return 0
    end
    local dropIds = {}
    local droppedMsgs = 0
    for i = 1, #lane do
        local item = lane[i]
        if not item.started
            and item.msgType == msgType
            and item.channel == channel
            and item.target == target
            and not dropIds[item.msgId] then
            dropIds[item.msgId] = true
            droppedMsgs = droppedMsgs + 1
        end
    end
    if droppedMsgs == 0 then
        return 0
    end
    local kept = {}
    for i = 1, #lane do
        local item = lane[i]
        if not dropIds[item.msgId] then
            kept[#kept + 1] = item
        end
    end
    self.txQueue[prio] = kept
    self.stats.coalesced = (self.stats.coalesced or 0) + droppedMsgs
    return droppedMsgs
end

function Router:DropRemainingOfMessage(prio, msgId)
    local lane = self.txQueue[prio]
    if not lane or #lane == 0 then
        return 0
    end
    local kept = {}
    local removed = 0
    for i = 1, #lane do
        local item = lane[i]
        if item.msgId == msgId then
            removed = removed + 1
        else
            kept[#kept + 1] = item
        end
    end
    self.txQueue[prio] = kept
    if removed > 0 then
        self.stats.dropped = (self.stats.dropped or 0) + removed
    end
    return removed
end

function Router:EnforceQueueCap(incomingCount)
    local need = tonumber(incomingCount) or 0
    while (self:GetQueueDepth() + need) > self.MAX_QUEUE_SIZE do
        local removed = false
        for prio = 3, 2, -1 do
            local lane = self.txQueue[prio]
            if lane and #lane > 0 then
                for i = 1, #lane do
                    if not lane[i].started then
                        self:DropRemainingOfMessage(prio, lane[i].msgId)
                        removed = true
                        break
                    end
                end
            end
            if removed then
                break
            end
        end
        if not removed then
            break
        end
    end
end

function Router:PopNextFrame()
    for prio = 1, 3 do
        local lane = self.txQueue[prio]
        if lane and #lane > 0 then
            return table.remove(lane, 1), prio
        end
    end
    return nil, nil
end

function Router:SchedulePump(delay, now)
    if self.pumpToken ~= nil then
        return
    end
    if not (ns.Platform and ns.Platform.Time) then
        return
    end
    local wait = math.max(0.05, tonumber(delay) or 0.05)
    local token = {}
    self.pumpToken = token
    self.pumpTargetTime = (now or Now()) + wait
    ns.Platform.Time:After(wait, function()
        if Router.pumpToken ~= token then
            return
        end
        local targetNow = Router.pumpTargetTime
        Router.pumpToken = nil
        Router.pumpTargetTime = nil
        Router:PumpQueue(math.max(Now(), targetNow or 0))
    end)
end

function Router:PumpQueue(nowOverride)
    local now = type(nowOverride) == "number" and nowOverride or Now()
    self:Refill(now)

    if self:GetQueueDepth() == 0 then
        return nil, nil
    end

    if now < (self.pausedUntil or 0) then
        self:SchedulePump(math.max(0.05, self.pausedUntil - now), now)
        return nil, "paused"
    end

    if (self.tokens or 0) < 1 then
        local wait = math.max(0.05, (1 - (self.tokens or 0)) / self.REFILL_RATE)
        self:SchedulePump(wait, now)
        return nil, "pacing"
    end

    local item, prio
    while self:GetQueueDepth() > 0 do
        item, prio = self:PopNextFrame()
        if not item then
            return nil, nil
        end
        local ttl = (ns.Framer and ns.Framer.DEFAULT_TTL) or 45
        if item.enqueuedAt and (item.attempts or 0) > 0 and (now - item.enqueuedAt) > ttl then
            self.stats.dropped = (self.stats.dropped or 0) + 1
            self:DropRemainingOfMessage(prio, item.msgId)
            item = nil
        else
            break
        end
    end
    if not item then
        return nil, nil
    end

    -- Mark remaining chunks of this message as started so coalescing never splits it
    local lane = self.txQueue[prio]
    if lane then
        for i = 1, #lane do
            if lane[i].msgId == item.msgId then
                lane[i].started = true
            end
        end
    end

    self:EnsurePrefix()
    local ok, sendErr = ns.Platform.Chat:SendAddonMessage(ns.Framer.PREFIX, item.frame, item.channel, item.target)
    if ok then
        self.tokens = math.max(0, (self.tokens or 0) - 1)
        self.backoffStep = 0
        self.stats.sent = (self.stats.sent or 0) + 1
        if self:GetQueueDepth() > 0 then
            if self.tokens >= 1 then
                self:SchedulePump(self.CHUNK_GAP, now)
            else
                self:SchedulePump(math.max(0.05, (1 - self.tokens) / self.REFILL_RATE), now)
            end
        end
        return true, nil
    end

    self.stats.refused = (self.stats.refused or 0) + 1
    self.stats.lastError = tostring(sendErr)
    local isThrottle = (sendErr == "addon_throttle" or sendErr == "channel_throttle")
    local isLockdown = (sendErr == "lockdown")

    if (isThrottle or isLockdown) and (item.attempts or 0) < self.MAX_RETRIES and ns.Platform and ns.Platform.Time then
        item.attempts = (item.attempts or 0) + 1
        item.started = true
        self.stats.retried = (self.stats.retried or 0) + 1
        local wait
        if isThrottle then
            self.stats.throttled = (self.stats.throttled or 0) + 1
            self.tokens = 0
            self.backoffStep = math.min(#self.THROTTLE_BACKOFFS, (self.backoffStep or 0) + 1)
            wait = self.THROTTLE_BACKOFFS[self.backoffStep]
            self.pausedUntil = now + wait
            if ns.Logger then
                ns.Logger:Debug("THROTTLE", string.format("'%s' chunk %d/%d backed off %.1fs (attempt %d)",
                    item.msgType, item.chunkIdx, item.totalChunks, wait, item.attempts))
            end
        else
            wait = self.LOCKDOWN_BACKOFF
            self.pausedUntil = now + wait
        end
        table.insert(self.txQueue[prio], 1, item)
        self:SchedulePump(wait, now)
        return true, "retrying"
    end

    if ns.Logger then
        ns.Logger:Warn(string.format("Send '%s' chunk %d/%d failed (%s): %s",
            item.msgType, item.chunkIdx, item.totalChunks, tostring(item.channel), tostring(sendErr)))
    end
    self:DropRemainingOfMessage(prio, item.msgId)
    if self:GetQueueDepth() > 0 then
        self:SchedulePump(self.CHUNK_GAP, now)
    end
    return false, sendErr
end

function Router:EnsurePrefix()
    local chat = ns.Platform and ns.Platform.Chat
    if not chat then
        return false
    end
    if type(chat.IsPrefixRegistered) == "function" then
        local already = chat:IsPrefixRegistered(ns.Framer.PREFIX)
        if already == true then
            self.prefixRegistered = true
            return true
        end
    end
    if not self.prefixRegistered then
        local ok, res = chat:RegisterPrefix(ns.Framer.PREFIX)
        self.prefixRegistered = (ok == true)
        self.stats.prefixResult = res
        return self.prefixRegistered
    end
    return true
end

function Router:OnInit()
    self.reassembler = ns.Framer:NewReassembler(ns.Framer.DEFAULT_TTL)
    self:ClearQueue()
    self.tokens = self.BUCKET_CAPACITY
    self.tokensAt = Now()
    self:EnsurePrefix()
end

function Router:RegisterPassivePrefix(prefix, owner, fn)
    if type(prefix) ~= "string" or prefix == "" or owner == nil or type(fn) ~= "function" then
        return false
    end
    self.passiveHandlers[prefix] = self.passiveHandlers[prefix] or {}
    self.passiveHandlers[prefix][owner] = fn
    if ns.Platform and ns.Platform.Chat and type(ns.Platform.Chat.RegisterPrefix) == "function" then
        ns.Platform.Chat:RegisterPrefix(prefix)
    end
    return true
end

function Router:UnregisterPassiveOwner(owner)
    for _, bucket in pairs(self.passiveHandlers) do
        bucket[owner] = nil
    end
end

function Router:OnWake()
    self:EnsurePrefix()
    if ns.Platform and ns.Platform.Chat and type(ns.Platform.Chat.RegisterPrefix) == "function" then
        for prefix in pairs(self.passiveHandlers) do
            ns.Platform.Chat:RegisterPrefix(prefix)
        end
    end
    if not self.eventFrame and type(CreateFrame) == "function" then
        local f = CreateFrame("Frame")
        self.eventFrame = f
        f:SetScript("OnEvent", function(_, event, prefix, message, channel, sender)
            if event == "CHAT_MSG_ADDON" then
                Router:OnAddonMessage(prefix, message, channel, sender)
            end
        end)
    end
    if self.eventFrame then
        self.eventFrame:RegisterEvent("CHAT_MSG_ADDON")
    end
end

function Router:OnSleep()
    if self.eventFrame then
        self.eventFrame:UnregisterEvent("CHAT_MSG_ADDON")
    end
    if self.reassembler then
        self.reassembler:Clear()
    end
    self:ClearQueue()
end

function Router:RegisterHandler(msgType, owner, fn)
    if type(msgType) ~= "string" or owner == nil or type(fn) ~= "function" then
        return
    end
    self.handlers[msgType] = self.handlers[msgType] or {}
    self.handlers[msgType][owner] = fn
end

function Router:UnregisterOwner(owner)
    for _, bucket in pairs(self.handlers) do
        bucket[owner] = nil
    end
end

function Router:Dispatch(msgType, sender, data, channel, isLoopback)
    local bucket = self.handlers[msgType]
    if not bucket then
        return 0
    end
    local count = 0
    for owner, fn in pairs(bucket) do
        count = count + 1
        local ok, err = pcall(fn, sender, data, {
            channel = channel,
            isLoopback = isLoopback == true,
        })
        if not ok and ns.Logger then
            ns.Logger:Error(string.format("Router '%s' (%s): %s", msgType, tostring(owner), tostring(err)))
        end
    end
    return count
end

function Router:OnAddonMessage(prefix, rawFrame, channel, sender, isLoopback)
    local isSec = ns.Platform and ns.Platform.IsSecret
    if type(isSec) == "function" then
        if isSec(prefix) or isSec(rawFrame) or isSec(channel) or isSec(sender) then
            return
        end
    end
    if prefix ~= ns.Framer.PREFIX then
        local passive = self.passiveHandlers[prefix]
        if passive then
            for owner, fn in pairs(passive) do
                local ok, pErr = pcall(fn, sender, channel, rawFrame)
                if not ok and ns.Logger then
                    ns.Logger:Debug("PASSIVE-ERR", string.format("%s (%s): %s", tostring(prefix), tostring(owner), tostring(pErr)))
                end
            end
        end
        return
    end
    local senderKey = tostring(sender or "unknown")
    local now = (ns.Platform and ns.Platform.Time) and ns.Platform.Time:Now() or 0
    local msgType, fullPayload, err = self.reassembler:Push(senderKey, rawFrame, now)
    if err then
        if ns.Logger then
            ns.Logger:Debug("RX-ERR", string.format("%s from %s: %s", tostring(err), senderKey, tostring(rawFrame)))
        end
        return
    end
    if not msgType then
        return -- waiting for remaining chunks
    end
    local data, decErr = ns.Codec:Decode(msgType, fullPayload)
    if not data then
        if ns.Logger then
            ns.Logger:Debug("DEC-ERR", string.format("%s (%s): %s", msgType, senderKey, tostring(decErr)))
        end
        return
    end
    self.stats.received = (self.stats.received or 0) + 1
    self.stats.lastRxType = msgType
    self.stats.lastRxRawSender = senderKey
    self.stats.lastRxSender = (ns.Platform and ns.Platform.Group and ns.Platform.Group:ShortName(senderKey)) or senderKey
    if ns.Logger then
        ns.Logger:Debug("RX", string.format("%s from %s (%s)", msgType, senderKey, tostring(channel or "?")))
    end
    self:Dispatch(msgType, senderKey, data, channel, isLoopback)
end

function Router:Send(msgType, data, opts)
    opts = opts or {}
    local encoded, encErr = ns.Codec:Encode(msgType, data)
    if not encoded then
        return false, encErr
    end

    local msgId = self.nextMsgId
    self.nextMsgId = msgId + 1

    local frames, packErr = ns.Framer:Pack(msgId, msgType, encoded)
    if not frames then
        return false, packErr
    end

    if opts.loopback then
        local me = (ns.Platform and ns.Platform.Group and ns.Platform.Group:FullPlayerName()) or "Loopback"
        for i = 1, #frames do
            local frame = frames[i]
            local delay = (i - 1) * ns.Framer.STAGGER_SECONDS
            local deliver = function()
                Router:OnAddonMessage(ns.Framer.PREFIX, frame, "LOOPBACK", me, true)
            end
            if ns.Platform and ns.Platform.Time then
                ns.Platform.Time:After(delay, deliver)
            else
                deliver()
            end
        end
        return true, #frames
    end

    local channel = opts.channel or (ns.Platform and ns.Platform.Group and ns.Platform.Group:GetChannel())
    if not channel then
        return false, "not_in_party"
    end

    if ns.Logger then
        ns.Logger:Debug("TX", string.format("%s (%d frame(s)) -> %s", msgType, #frames, channel))
    end

    local prio = (type(opts.priority) == "string" and PRIORITY_MAP[opts.priority])
        or (type(opts.priority) == "number" and math.max(1, math.min(3, math.floor(opts.priority))))
        or MSG_PRIORITY[msgType]
        or 2

    if COALESCABLE[msgType] then
        self:CoalesceQueued(prio, msgType, channel, opts.target)
    end
    self:EnforceQueueCap(#frames)

    local enqueuedAt = Now()
    local lane = self.txQueue[prio]
    for i = 1, #frames do
        lane[#lane + 1] = {
            msgId = msgId,
            msgType = msgType,
            frame = frames[i],
            chunkIdx = i,
            totalChunks = #frames,
            channel = channel,
            target = opts.target,
            attempts = 0,
            enqueuedAt = enqueuedAt,
            started = false,
        }
    end

    local pumpOk, pumpErr = self:PumpQueue(enqueuedAt)
    if pumpOk == false then
        return false, pumpErr
    end
    return true, #frames
end

ns.Kernel:Register("Router", Router)
