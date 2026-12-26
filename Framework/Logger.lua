local _, ns = ...

local Logger = {
    MAX_ENTRIES = 150,
    entries = {},
}
ns.Logger = Logger

local function Push(level, tag, message)
    local t = 0
    if ns.Platform and ns.Platform.Time then
        t = ns.Platform.Time:Now()
    end
    local entry = {
        at = t,
        level = level,
        tag = tostring(tag or "PS"),
        msg = tostring(message or ""),
    }
    Logger.entries[#Logger.entries + 1] = entry
    if #Logger.entries > Logger.MAX_ENTRIES then
        table.remove(Logger.entries, 1)
    end
    return entry
end

local function Prefs()
    if ns.Store then
        return ns.Store:Get("prefs") or {}
    end
    return ns.db or {}
end

local function PrintLine(prefix, message)
    if ns.Platform and ns.Platform.Chat then
        ns.Platform.Chat:Print(prefix .. tostring(message or ""))
    end
end

function Logger:Debug(tag, message)
    Push("DEBUG", tag, message)
    if Prefs().debug == true then
        PrintLine("|cff88b8ff[PartySync:" .. tostring(tag or "DBG") .. "]|r ", message)
    end
end

function Logger:Info(message, quiet)
    Push("INFO", "INFO", message)
    if not quiet and Prefs().showChatMessages ~= false then
        PrintLine("|cffe6b84c[PartySync]|r ", message)
    end
end

function Logger:Warn(message)
    Push("WARN", "WARN", message)
    PrintLine("|cffffa640[PartySync]|r ", message)
end

function Logger:Error(message)
    Push("ERROR", "ERR", message)
    PrintLine("|cffff5e57[PartySync Error]|r ", message)
end

function Logger:GetRecent(count)
    local n = math.min(tonumber(count) or 20, #self.entries)
    local out = {}
    local startIdx = math.max(1, #self.entries - n + 1)
    for i = startIdx, #self.entries do
        out[#out + 1] = self.entries[i]
    end
    return out
end

function Logger:Clear()
    self.entries = {}
end
