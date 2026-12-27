local _, ns = ...

-- Pure-Lua Universal Wire Framer.
-- Splits arbitrarily large typed payloads into <= 255 byte frames with TTL reassembly.
-- Uses '^' as the frame delimiter (NEVER '|', which is WoW's chat escape character
-- and causes sequences like '|H' in 'V1|1|1/1|HELLO|' to be dropped by the server).
-- Envelope format: V2^<msgId>^<idx>/<total>^<msgType>^<chunk>
local Framer = {
    PREFIX = "PartySync1",
    VERSION = "V2",
    DELIM = "^",
    MAX_BYTES = 255,
    DEFAULT_TTL = 45,
    STAGGER_SECONDS = 0.05,
}
ns.Framer = Framer

function Framer:Pack(msgId, msgType, payload)
    local id = tonumber(msgId)
    if not id or id < 1 then
        return nil, "invalid_msg_id"
    end
    id = math.floor(id)

    if type(msgType) ~= "string" or msgType == ""
        or msgType:find("^", 1, true)
        or msgType:find("|", 1, true) then
        return nil, "invalid_msg_type"
    end

    local body = tostring(payload or "")
    if body:find("|", 1, true) then
        return nil, "illegal_pipe_char"
    end

    local headerProbe = string.format("%s^%d^999/999^%s^", self.VERSION, id, msgType)
    local maxChunk = self.MAX_BYTES - #headerProbe
    if maxChunk < 16 then
        return nil, "header_too_large"
    end

    local total = math.max(1, math.ceil(#body / maxChunk))
    if total > 999 then
        return nil, "payload_too_large"
    end

    local frames = {}
    if #body == 0 then
        frames[1] = string.format("%s^%d^1/1^%s^", self.VERSION, id, msgType)
        return frames, nil
    end

    for idx = 1, total do
        local startPos = ((idx - 1) * maxChunk) + 1
        local slice = body:sub(startPos, startPos + maxChunk - 1)
        local frame = string.format("%s^%d^%d/%d^%s^%s", self.VERSION, id, idx, total, msgType, slice)
        if #frame > self.MAX_BYTES then
            return nil, "frame_overflow"
        end
        frames[idx] = frame
    end
    return frames, nil
end

function Framer:ParseHeader(raw)
    if type(raw) ~= "string" or raw == "" then
        return nil, "empty_frame"
    end
    local ver, idStr, idxStr, totalStr, msgType, chunk = raw:match("^(V%d+)%^(%d+)%^(%d+)/(%d+)%^([^%^]+)%^(.*)$")
    if not ver then
        return nil, "malformed_frame"
    end
    if ver ~= self.VERSION then
        return nil, "unsupported_version"
    end
    local id = tonumber(idStr)
    local idx = tonumber(idxStr)
    local total = tonumber(totalStr)
    if not id or not idx or not total or id < 1 or idx < 1 or total < 1 or idx > total then
        return nil, "bad_indices"
    end
    return {
        version = ver,
        msgId = math.floor(id),
        index = math.floor(idx),
        total = math.floor(total),
        msgType = msgType,
        chunk = chunk or "",
    }, nil
end

function Framer:NewReassembler(ttlSeconds)
    local ttl = tonumber(ttlSeconds) or self.DEFAULT_TTL
    local pending = {}

    local function Prune(now)
        if type(now) ~= "number" then
            return
        end
        for key, entry in pairs(pending) do
            if (now - entry.startedAt) > ttl then
                pending[key] = nil
            end
        end
    end

    local reassembler = {}

    function reassembler:Clear(senderKey)
        if senderKey then
            local prefix = tostring(senderKey) .. ":"
            for k in pairs(pending) do
                if k:sub(1, #prefix) == prefix then
                    pending[k] = nil
                end
            end
        else
            pending = {}
        end
    end

    function reassembler:PendingCount()
        local n = 0
        for _ in pairs(pending) do
            n = n + 1
        end
        return n
    end

    function reassembler:Push(senderKey, rawFrame, now)
        if type(senderKey) ~= "string" or senderKey == "" then
            return nil, nil, "invalid_sender"
        end
        local stamp = type(now) == "number" and now or 0
        Prune(stamp)

        local hdr, err = Framer:ParseHeader(rawFrame)
        if not hdr then
            return nil, nil, err
        end

        if hdr.total == 1 then
            return hdr.msgType, hdr.chunk, nil
        end

        local key = senderKey .. ":" .. tostring(hdr.msgId)
        local entry = pending[key]
        if not entry or entry.total ~= hdr.total or entry.msgType ~= hdr.msgType then
            entry = {
                msgType = hdr.msgType,
                total = hdr.total,
                received = 0,
                startedAt = stamp,
                parts = {},
            }
            pending[key] = entry
        end

        if entry.parts[hdr.index] == nil then
            entry.parts[hdr.index] = hdr.chunk
            entry.received = entry.received + 1
        end

        if entry.received < entry.total then
            return nil, nil, nil
        end

        local assembled = {}
        for i = 1, entry.total do
            if type(entry.parts[i]) ~= "string" then
                pending[key] = nil
                return nil, nil, "missing_chunk"
            end
            assembled[i] = entry.parts[i]
        end
        pending[key] = nil
        return entry.msgType, table.concat(assembled), nil
    end

    return reassembler
end
