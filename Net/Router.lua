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
}
ns.Router = Router

function Router:OnInit()
    self.reassembler = ns.Framer:NewReassembler(ns.Framer.DEFAULT_TTL)
    if not self.prefixRegistered and ns.Platform and ns.Platform.Chat then
        local ok = ns.Platform.Chat:RegisterPrefix(ns.Framer.PREFIX)
        self.prefixRegistered = (ok == true)
    end
end

function Router:OnWake()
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

    for i = 1, #frames do
        local frame = frames[i]
        local delay = (i - 1) * ns.Framer.STAGGER_SECONDS
        if delay == 0 or not (ns.Platform and ns.Platform.Time) then
            local ok, sendErr = ns.Platform.Chat:SendAddonMessage(ns.Framer.PREFIX, frame, channel, opts.target)
            if not ok then
                if ns.Logger then
                    ns.Logger:Warn(string.format("Send '%s' failed (%s): %s", msgType, channel, tostring(sendErr)))
                end
                return false, sendErr
            end
        else
            ns.Platform.Time:After(delay, function()
                local ok, sendErr = ns.Platform.Chat:SendAddonMessage(ns.Framer.PREFIX, frame, channel, opts.target)
                if not ok and ns.Logger then
                    ns.Logger:Warn(string.format("Send '%s' chunk %d failed (%s): %s", msgType, i, channel, tostring(sendErr)))
                end
            end)
        end
    end
    return true, #frames
end

ns.Kernel:Register("Router", Router)
