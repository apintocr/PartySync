local _, ns = ...

-- Pure-Lua Typed Message Codec for PartySync1.
-- Handles UTF-8-safe truncation, delimiter escaping, and strict schema validation.
local Codec = {
    MAX_TITLE_BYTES = 110,
}
ns.Codec = Codec

function Codec:TruncateUTF8(str, maxBytes)
    if type(str) ~= "string" then
        return ""
    end
    local limit = tonumber(maxBytes) or self.MAX_TITLE_BYTES
    if #str <= limit then
        return str
    end
    local s = str:sub(1, limit)
    while #s > 0 do
        local b = s:byte(#s)
        if b < 128 then
            break
        elseif b >= 192 then
            s = s:sub(1, #s - 1)
            break
        else
            s = s:sub(1, #s - 1)
        end
    end
    return s
end

function Codec:Sanitize(str, maxBytes)
    if type(str) ~= "string" then
        return ""
    end
    local s = str:gsub("[\r\n\t]", " ")
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    return self:TruncateUTF8(s, maxBytes or self.MAX_TITLE_BYTES)
end

function Codec:EscapeField(str, maxBytes)
    local s = self:Sanitize(tostring(str or ""), maxBytes)
    s = s:gsub("\\", "\\\\")
    s = s:gsub(";", "\\s")
    s = s:gsub(",", "\\c")
    s = s:gsub("|", "\\p")
    s = s:gsub("%^", "\\a")
    return s
end

function Codec:UnescapeField(str)
    if type(str) ~= "string" or str == "" then
        return ""
    end
    local out = str:gsub("\\(.)", function(ch)
        if ch == "s" then return ";" end
        if ch == "c" then return "," end
        if ch == "p" then return "|" end
        if ch == "a" then return "^" end
        if ch == "\\" then return "\\" end
        return ch
    end)
    return out
end

local function Split(str, delim)
    local out = {}
    if type(str) ~= "string" then
        return out
    end
    local pos = 1
    while true do
        local idx = str:find(delim, pos, true)
        if not idx then
            out[#out + 1] = str:sub(pos)
            break
        end
        out[#out + 1] = str:sub(pos, idx - 1)
        pos = idx + #delim
    end
    return out
end

local function EncodeIDs(ids)
    if type(ids) ~= "table" or #ids == 0 then
        return ""
    end
    local clean = {}
    for i = 1, #ids do
        local n = tonumber(ids[i])
        if n and n >= 1 then
            clean[#clean + 1] = tostring(math.floor(n))
        end
    end
    return table.concat(clean, ",")
end

local function DecodeIDs(body)
    local out = {}
    if type(body) ~= "string" or body == "" then
        return out
    end
    for idStr in body:gmatch("(%d+)") do
        local n = tonumber(idStr)
        if n and n >= 1 then
            out[#out + 1] = math.floor(n)
        end
    end
    return out
end

function Codec:Encode(msgType, data)
    local d = (type(data) == "table") and data or {}

    if msgType == "HELLO_REQ" or msgType == "QLOG_REQ" or msgType == "LEAD_RELEASE" then
        return "", nil
    end

    if msgType == "HELLO" then
        return table.concat({
            self:EscapeField(d.ver or "1.0.0", 24),
            self:EscapeField(d.caps or "", 64),
            self:EscapeField(d.planProvider or "native", 24),
            self:EscapeField(d.planSig or "", 72),
        }, ";"), nil
    end

    if msgType == "PLAN_STATE" then
        return table.concat({
            self:EscapeField(d.provider or "native", 24),
            self:EscapeField(d.sig or "none", 72),
            self:EscapeField(d.stop or "", 24),
            self:EscapeField(d.title or "", self.MAX_TITLE_BYTES),
            d.isCatchUp and "1" or "0",
        }, ";"), nil
    end

    if msgType == "MEMBER_WP" then
        local q = math.max(0, math.floor(tonumber(d.questID) or 0))
        local m = math.max(0, math.floor(tonumber(d.mapID) or 0))
        local x = tonumber(d.x) or 0
        local y = tonumber(d.y) or 0
        if m > 0 and (x < 0 or x > 1 or y < 0 or y > 1) then
            return nil, "coords_out_of_range"
        end
        return string.format("%d;%d;%.4f;%.4f;%s", q, m, x, y, self:EscapeField(d.title or "", self.MAX_TITLE_BYTES)), nil
    end

    if msgType == "SYNC_REQ" then
        return string.format("%s;%s", (d.wantPlan ~= false) and "1" or "0", (d.wantWP ~= false) and "1" or "0"), nil
    end

    if msgType == "SYNC_PLAN" then
        local seq = tonumber(d.seq)
        if not seq or seq < 1 then
            return nil, "invalid_seq"
        end
        if type(d.code) ~= "string" or d.code == "" then
            return nil, "empty_plan_code"
        end
        return table.concat({
            tostring(math.floor(seq)),
            self:EscapeField(d.provider or "queston", 24),
            self:EscapeField(d.format or "qr1", 16),
            self:EscapeField(d.fallbackTitle or "", 64),
            self:EscapeField(d.code, 20000),
        }, ";"), nil
    end

    if msgType == "SYNC_WP" then
        local seq = tonumber(d.seq)
        if not seq or seq < 1 then
            return nil, "invalid_seq"
        end
        local stops = d.stops
        if type(stops) ~= "table" or #stops == 0 then
            return nil, "empty_stops"
        end
        local encStops = {}
        local limit = math.min(#stops, 12)
        for i = 1, limit do
            local st = stops[i]
            local q = math.max(0, math.floor(tonumber(st.questID) or 0))
            local m = math.max(0, math.floor(tonumber(st.mapID) or 0))
            local x = tonumber(st.x) or 0
            local y = tonumber(st.y) or 0
            if m <= 0 or x < 0 or x > 1 or y < 0 or y > 1 then
                return nil, "invalid_stop"
            end
            encStops[#encStops + 1] = string.format("%d,%d,%.4f,%.4f,%s", q, m, x, y, self:EscapeField(st.title or "", 80))
        end
        return table.concat({
            tostring(math.floor(seq)),
            self:EscapeField(d.title or "", 64),
            table.concat(encStops, ";"),
        }, ";"), nil
    end

    if msgType == "SYNC_ACK" then
        local seq = tonumber(d.seq)
        if not seq or seq < 0 then
            return nil, "invalid_seq"
        end
        local status = tostring(d.status or "ok"):gsub("[^%w_%-]", "")
        if status == "" then status = "ok" end
        return table.concat({
            tostring(math.floor(seq)),
            status,
            self:EscapeField(d.detail or "", 80),
        }, ";"), nil
    end

    if msgType == "QLOG_DATA" or msgType == "CHAIN_QUERY" or msgType == "CHAIN_REPLY" then
        return EncodeIDs(d.ids), nil
    end

    if msgType == "SHARE_REQ" then
        local q = tonumber(d.questID)
        if not q or q < 1 then
            return nil, "invalid_quest_id"
        end
        return tostring(math.floor(q)), nil
    end

    if msgType == "LEAD_OFFER" then
        local seq = tonumber(d.seq)
        if not seq or seq < 1 then
            return nil, "invalid_seq"
        end
        return table.concat({
            tostring(math.floor(seq)),
            self:EscapeField(d.reason or "", 64),
        }, ";"), nil
    end

    if msgType == "LEAD_ACCEPT" then
        local leader = self:EscapeField(d.leader or "", 48)
        if leader == "" then
            return nil, "invalid_leader"
        end
        return leader .. ";" .. (d.accepted and "1" or "0"), nil
    end

    return nil, "unknown_msg_type"
end

function Codec:Decode(msgType, payload)
    local p = tostring(payload or "")

    if msgType == "HELLO_REQ" or msgType == "QLOG_REQ" or msgType == "LEAD_RELEASE" then
        return {}, nil
    end

    if msgType == "HELLO" then
        local parts = Split(p, ";")
        if #parts < 4 then
            return nil, "bad_hello"
        end
        return {
            ver = self:UnescapeField(parts[1]),
            caps = self:UnescapeField(parts[2]),
            planProvider = self:UnescapeField(parts[3]),
            planSig = self:UnescapeField(parts[4]),
        }, nil
    end

    if msgType == "PLAN_STATE" then
        local parts = Split(p, ";")
        if #parts < 5 then
            return nil, "bad_plan_state"
        end
        return {
            provider = self:UnescapeField(parts[1]),
            sig = self:UnescapeField(parts[2]),
            stop = self:UnescapeField(parts[3]),
            title = self:UnescapeField(parts[4]),
            isCatchUp = parts[5] == "1",
        }, nil
    end

    if msgType == "MEMBER_WP" then
        local parts = Split(p, ";")
        if #parts < 5 then
            return nil, "bad_member_wp"
        end
        local q, m = tonumber(parts[1]), tonumber(parts[2])
        local x, y = tonumber(parts[3]), tonumber(parts[4])
        if not q or not m or not x or not y or q < 0 or m < 0 then
            return nil, "bad_member_wp_nums"
        end
        if m > 0 and (x < 0 or x > 1 or y < 0 or y > 1) then
            return nil, "coords_out_of_range"
        end
        return {
            questID = math.floor(q),
            mapID = math.floor(m),
            x = x,
            y = y,
            title = self:UnescapeField(parts[5]),
        }, nil
    end

    if msgType == "SYNC_REQ" then
        local parts = Split(p, ";")
        return {
            wantPlan = (parts[1] ~= "0"),
            wantWP = (parts[2] ~= "0"),
        }, nil
    end

    if msgType == "SYNC_PLAN" then
        local parts = Split(p, ";")
        if #parts < 5 then
            return nil, "bad_sync_plan"
        end
        local seq = tonumber(parts[1])
        if not seq or seq < 1 then
            return nil, "bad_seq"
        end
        local code = self:UnescapeField(parts[5])
        if code == "" then
            return nil, "empty_plan_code"
        end
        return {
            seq = math.floor(seq),
            provider = self:UnescapeField(parts[2]),
            format = self:UnescapeField(parts[3]),
            fallbackTitle = self:UnescapeField(parts[4]),
            code = code,
        }, nil
    end

    if msgType == "SYNC_WP" then
        local parts = Split(p, ";")
        if #parts < 3 then
            return nil, "bad_sync_wp"
        end
        local seq = tonumber(parts[1])
        if not seq or seq < 1 then
            return nil, "bad_seq"
        end
        local stops = {}
        for i = 3, #parts do
            local cols = Split(parts[i], ",")
            if #cols >= 5 then
                local q, m = tonumber(cols[1]), tonumber(cols[2])
                local x, y = tonumber(cols[3]), tonumber(cols[4])
                if q and m and m > 0 and x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
                    stops[#stops + 1] = {
                        questID = math.floor(math.max(0, q)),
                        mapID = math.floor(m),
                        x = x,
                        y = y,
                        title = self:UnescapeField(cols[5]),
                    }
                end
            end
        end
        if #stops == 0 then
            return nil, "no_valid_stops"
        end
        return {
            seq = math.floor(seq),
            title = self:UnescapeField(parts[2]),
            stops = stops,
        }, nil
    end

    if msgType == "SYNC_ACK" then
        local parts = Split(p, ";")
        if #parts < 2 then
            return nil, "bad_sync_ack"
        end
        local seq = tonumber(parts[1])
        if not seq or seq < 0 then
            return nil, "bad_seq"
        end
        return {
            seq = math.floor(seq),
            status = parts[2],
            detail = self:UnescapeField(parts[3] or ""),
        }, nil
    end

    if msgType == "QLOG_DATA" or msgType == "CHAIN_QUERY" or msgType == "CHAIN_REPLY" then
        return { ids = DecodeIDs(p) }, nil
    end

    if msgType == "SHARE_REQ" then
        local q = tonumber(p)
        if not q or q < 1 then
            return nil, "bad_share_req"
        end
        return { questID = math.floor(q) }, nil
    end

    if msgType == "LEAD_OFFER" then
        local parts = Split(p, ";")
        local seq = tonumber(parts[1])
        if not seq or seq < 1 then
            return nil, "bad_lead_offer"
        end
        return {
            seq = math.floor(seq),
            reason = self:UnescapeField(parts[2] or ""),
        }, nil
    end

    if msgType == "LEAD_ACCEPT" then
        local parts = Split(p, ";")
        if #parts < 2 then
            return nil, "bad_lead_accept"
        end
        local leader = self:UnescapeField(parts[1])
        if leader == "" then
            return nil, "bad_lead_accept_leader"
        end
        return {
            leader = leader,
            accepted = (parts[2] == "1"),
        }, nil
    end

    return nil, "unknown_msg_type"
end
