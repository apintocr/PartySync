local _, ns = ...

-- Topic-based message Router sitting atop Framer & Codec.
-- Stays asleep when solo (unregisters CHAT_MSG_ADDON); supports Loopback Test Mode.
local Router = {
    deps = { "Logger" },
    handlers = {},
    reassembler = nil,
    nextMsgId = 1,
    eventFrame = nil,
    prefixRegistered = false,
    stats = {
        sent = 0,
        received = 0,
        refused = 0,
        retried = 0,
        lastError = nil,
        lastRxType = nil,
        lastRxSender = nil,
        lastRxRawSender = nil,
        prefixResult = nil,
    },
}
ns.Router = Router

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
    self:EnsurePrefix()
end

function Router:OnWake()
    self:EnsurePrefix()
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

    local function SendOneFrame(frame, chunkIdx, allowRetry)
        self:EnsurePrefix()
        local ok, sendErr = ns.Platform.Chat:SendAddonMessage(ns.Framer.PREFIX, frame, channel, opts.target)
        if ok then
            self.stats.sent = (self.stats.sent or 0) + 1
            return true, nil, false
        end
        self.stats.refused = (self.stats.refused or 0) + 1
        self.stats.lastError = tostring(sendErr)
        if ns.Logger then
            ns.Logger:Warn(string.format("Send '%s' chunk %d failed (%s): %s", msgType, chunkIdx, channel, tostring(sendErr)))
        end
        local isThrottle = (sendErr == "addon_throttle" or sendErr == "channel_throttle")
        if allowRetry and isThrottle and ns.Platform and ns.Platform.Time then
            self.stats.retried = (self.stats.retried or 0) + 1
            ns.Platform.Time:After(1.1, function()
                SendOneFrame(frame, chunkIdx, false)
            end)
            return false, sendErr, true
        end
        return false, sendErr, false
    end

    for i = 1, #frames do
        local frame = frames[i]
        local delay = (i - 1) * ns.Framer.STAGGER_SECONDS
        if delay == 0 or not (ns.Platform and ns.Platform.Time) then
            local ok, sendErr, retrying = SendOneFrame(frame, i, true)
            if not ok and not retrying then
                return false, sendErr
            end
        else
            ns.Platform.Time:After(delay, function()
                SendOneFrame(frame, i, true)
            end)
        end
    end
    return true, #frames
end

ns.Kernel:Register("Router", Router)
