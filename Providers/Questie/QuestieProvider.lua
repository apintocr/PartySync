local _, ns = ...

-- Optional Questie Provider (priority 60: below QuestonForever 100, above NativeFallback 10).
-- Strictly guarded access to _G.Questie / _G.QuestieLoader so PartySync works seamlessly
-- with QuestieDB, QuestieComms (remote party quest logs), and Questie.API.SetFocusQuest.
local QuestieProvider = {
    id = "questie",
    displayName = "Questie",
    priority = 60,
    capabilities = {},
}
ns.QuestieProvider = QuestieProvider

local function GetQuestie()
    local q = rawget(_G, "Questie")
    return (type(q) == "table") and q or nil
end

local cachedLoader
local moduleCache = {}

local function ImportModule(name)
    local loader = rawget(_G, "QuestieLoader")
    if type(loader) ~= "table" or type(loader.ImportModule) ~= "function" then
        return nil
    end
    if loader ~= cachedLoader then
        cachedLoader = loader
        moduleCache = {}
    end
    local cached = moduleCache[name]
    if cached ~= nil then
        return cached or nil
    end
    local ok, mod = pcall(loader.ImportModule, loader, name)
    if ok and type(mod) == "table" then
        moduleCache[name] = mod
        return mod
    end
    moduleCache[name] = false
    return nil
end

function QuestieProvider:IsAvailable()
    local q = GetQuestie()
    local loader = rawget(_G, "QuestieLoader")
    return q ~= nil and type(loader) == "table" and type(loader.ImportModule) == "function"
end

----------------------------------------------------------------------------
-- partyProgress: reads QuestieComms.remoteQuestLogs
----------------------------------------------------------------------------

local PartyProgressCap = {}

function PartyProgressCap:GetKnownRemoteQuests()
    local out = {}
    local comms = ImportModule("QuestieComms")
    local logs = comms and comms.remoteQuestLogs or nil
    if type(logs) ~= "table" then
        return out
    end
    for questID, byPlayer in pairs(logs) do
        local qid = tonumber(questID)
        if qid and qid > 0 and type(byPlayer) == "table" then
            qid = math.floor(qid)
            for playerName in pairs(byPlayer) do
                local short = (ns.Platform and ns.Platform.Group and ns.Platform.Group:ShortName(playerName)) or playerName
                if type(short) == "string" and short ~= "" then
                    out[short] = out[short] or {}
                    out[short][qid] = true
                end
            end
        end
    end
    return out
end

----------------------------------------------------------------------------
-- chains: reads QuestieDB prerequisites & starter coordinates
----------------------------------------------------------------------------

local ChainsCap = {}
local prereqDBRef
local prereqCache = {}
local starterDBRef
local starterCache = {}

local function QueryQuest(db, questID, field)
    if not db or type(db.QueryQuestSingle) ~= "function" then
        return nil
    end
    local ok, val = pcall(db.QueryQuestSingle, questID, field)
    if ok then
        return val
    end
    return nil
end

function ChainsCap:EnsureReady(onReady)
    local ready = QuestieProvider:IsAvailable() and ImportModule("QuestieDB") ~= nil
    if ready and type(onReady) == "function" then
        onReady()
    end
    return ready
end

function ChainsCap:ResolveQuestTitle(questID)
    if type(questID) ~= "number" or questID <= 0 then
        return ""
    end
    local db = ImportModule("QuestieDB")
    local name = QueryQuest(db, questID, "name")
    if type(name) == "string" and name ~= "" then
        return name
    end
    if ns.Platform and ns.Platform.QuestLog then
        return ns.Platform.QuestLog:GetTitle(questID)
    end
    return ""
end

function ChainsCap:IsQuestCompleted(questID)
    if ns.Platform and ns.Platform.QuestLog then
        return ns.Platform.QuestLog:IsCompleted(questID)
    end
    return false
end

function ChainsCap:GetDirectPrerequisites(questID)
    local out = {}
    local db = ImportModule("QuestieDB")
    if not db or type(questID) ~= "number" or questID <= 0 then
        return out
    end
    local seen = {}
    local function Add(pid, groupKind)
        local id = tonumber(pid)
        if id and id > 0 then
            id = math.floor(id)
            if not seen[id] then
                seen[id] = true
                local t = self:ResolveQuestTitle(id)
                out[#out + 1] = {
                    questID = id,
                    title = (t ~= "") and t or ("Quest " .. tostring(id)),
                    group = groupKind,
                }
            end
        end
    end
    local group = QueryQuest(db, questID, "preQuestGroup")
    if type(group) == "table" then
        for _, pid in ipairs(group) do Add(pid, "all") end
    end
    local single = QueryQuest(db, questID, "preQuestSingle")
    if type(single) == "table" then
        for _, pid in ipairs(single) do Add(pid, "any") end
    end
    return out
end

function ChainsCap:GetOrderedPrerequisites(questID)
    local db = ImportModule("QuestieDB")
    if not db or type(questID) ~= "number" or questID <= 0 then
        return nil
    end
    if db ~= prereqDBRef then
        prereqDBRef = db
        prereqCache = {}
    end
    local cached = prereqCache[questID]
    if cached ~= nil then
        return cached or nil
    end
    local steps, listed, visited = {}, {}, {}
    local visits = 0

    local function AddStep(id)
        if id and id > 0 and id ~= questID and not listed[id] then
            listed[id] = true
            steps[#steps + 1] = id
        end
    end

    local function Walk(qid, depth)
        if visits >= 30 or depth > 12 or visited[qid] then
            return
        end
        visited[qid] = true
        visits = visits + 1
        local grp = QueryQuest(db, qid, "preQuestGroup")
        if type(grp) == "table" then
            for _, pid in ipairs(grp) do
                local id = tonumber(pid)
                if id and id > 0 and not visited[id] then
                    Walk(math.floor(id), depth + 1)
                    AddStep(math.floor(id))
                end
            end
        end
        local sgl = QueryQuest(db, qid, "preQuestSingle")
        if type(sgl) == "table" and tonumber(sgl[1]) and tonumber(sgl[1]) > 0 then
            local id = math.floor(tonumber(sgl[1]))
            if not visited[id] then
                Walk(id, depth + 1)
                AddStep(id)
            end
        end
    end

    Walk(questID, 0)
    if #steps == 0 then
        prereqCache[questID] = false
        return nil
    end
    local title = self:ResolveQuestTitle(questID)
    local result = {
        chainTitle = (title ~= "") and title or ("Quest " .. tostring(questID)),
        steps = steps,
        targetQuestID = questID,
    }
    prereqCache[questID] = result
    return result
end

local function FirstSpawnPoint(spawns, zoneDB)
    if type(spawns) ~= "table" or not zoneDB or type(zoneDB.GetUiMapIdByAreaId) ~= "function" then
        return nil
    end
    for areaId, coords in pairs(spawns) do
        if type(coords) == "table" and type(coords[1]) == "table" then
            local px = tonumber(coords[1][1])
            local py = tonumber(coords[1][2])
            if px and py and px >= 0 and px <= 100 and py >= 0 and py <= 100 then
                local okM, uiMapID = pcall(zoneDB.GetUiMapIdByAreaId, zoneDB, areaId)
                local mapID = (okM and tonumber(uiMapID)) and math.floor(tonumber(uiMapID)) or 0
                if mapID > 0 then
                    local zoneName = ""
                    if type(zoneDB.GetZoneName) == "function" then
                        local okZ, zn = pcall(zoneDB.GetZoneName, areaId)
                        if okZ and type(zn) == "string" then zoneName = zn end
                    end
                    if zoneName == "" and ns.Platform and ns.Platform.Map then
                        zoneName = ns.Platform.Map:GetMapName(mapID)
                    end
                    return mapID, px / 100, py / 100, zoneName
                end
            end
        end
    end
    return nil
end

function ChainsCap:GetStarterPoint(questID)
    local db = ImportModule("QuestieDB")
    local zoneDB = ImportModule("ZoneDB")
    if not db or not zoneDB or type(questID) ~= "number" or questID <= 0 then
        return nil
    end
    if db ~= starterDBRef then
        starterDBRef = db
        starterCache = {}
    end
    local cached = starterCache[questID]
    if cached ~= nil then
        return cached or nil
    end
    local startedBy = QueryQuest(db, questID, "startedBy")
    if type(startedBy) ~= "table" then
        starterCache[questID] = false
        return nil
    end
    local title = self:ResolveQuestTitle(questID)
    if title == "" then title = "Quest " .. tostring(questID) end

    -- Check NPC starters first, then Object starters
    if type(startedBy[1]) == "table" and type(db.GetNPC) == "function" then
        for _, npcId in ipairs(startedBy[1]) do
            local okN, npc = pcall(db.GetNPC, db, npcId)
            if okN and type(npc) == "table" and type(npc.spawns) == "table" then
                local mapID, x, y, zoneName = FirstSpawnPoint(npc.spawns, zoneDB)
                if mapID then
                    local res = {
                        questID = questID,
                        mapID = mapID,
                        x = x,
                        y = y,
                        giver = tostring(npc.name or ""),
                        zone = zoneName,
                        title = title,
                    }
                    starterCache[questID] = res
                    return res
                end
            end
        end
    end
    if type(startedBy[2]) == "table" and type(db.GetObject) == "function" then
        for _, objId in ipairs(startedBy[2]) do
            local okO, obj = pcall(db.GetObject, db, objId)
            if okO and type(obj) == "table" and type(obj.spawns) == "table" then
                local mapID, x, y, zoneName = FirstSpawnPoint(obj.spawns, zoneDB)
                if mapID then
                    local res = {
                        questID = questID,
                        mapID = mapID,
                        x = x,
                        y = y,
                        giver = tostring(obj.name or ""),
                        zone = zoneName,
                        title = title,
                    }
                    starterCache[questID] = res
                    return res
                end
            end
        end
    end
    starterCache[questID] = false
    return nil
end

----------------------------------------------------------------------------
-- waypoint: Questie.API.SetFocusQuest + native map pins
----------------------------------------------------------------------------

local WaypointCap = {}

function WaypointCap:Capture()
    local Q = GetQuestie()
    local focusId = Q and Q.db and Q.db.char and tonumber(Q.db.char.TrackerFocus) or nil
    if focusId and focusId > 0 then
        focusId = math.floor(focusId)
        local nativeWP = ns.Platform and ns.Platform.Map and ns.Platform.Map:GetUserWaypoint() or nil
        if nativeWP and (nativeWP.mapID or 0) > 0 then
            nativeWP.questID = focusId
            if not nativeWP.title or nativeWP.title == "" then
                nativeWP.title = ChainsCap:ResolveQuestTitle(focusId)
            end
            return nativeWP, nil
        end
        local st = ChainsCap:GetStarterPoint(focusId)
        if st then
            return { questID = focusId, mapID = st.mapID, x = st.x, y = st.y, title = st.title }, nil
        end
    end
    if ns.Platform and ns.Platform.Map then
        local wp = ns.Platform.Map:GetUserWaypoint()
        if wp then
            return wp, nil
        end
    end
    return nil, "no_active_waypoint"
end

function WaypointCap:Apply(wp)
    if type(wp) ~= "table" then
        return false, "invalid_waypoint"
    end
    local Q = GetQuestie()
    local questID = math.floor(tonumber(wp.questID) or 0)
    local mapID = math.floor(tonumber(wp.mapID) or 0)
    local focused = false
    if questID > 0 and Q and type(Q.API) == "table" and type(Q.API.SetFocusQuest) == "function"
        and ns.Platform and ns.Platform.QuestLog and ns.Platform.QuestLog:IsOnQuest(questID) then
        local okF, res = pcall(Q.API.SetFocusQuest, questID)
        focused = okF and res == true
    end
    local pinned = false
    if mapID > 0 and ns.Platform and ns.Platform.Map then
        pinned = ns.Platform.Map:SetUserWaypoint(mapID, wp.x, wp.y) == true
    end
    if not focused and not pinned then
        return false, "nothing_applied"
    end
    local label = tostring(wp.title or "")
    if label == "" and questID > 0 then
        label = ChainsCap:ResolveQuestTitle(questID)
    end
    return true, (label ~= "" and label or ("Map " .. tostring(mapID)))
end

function WaypointCap:ApplyQueue(stops)
    if type(stops) ~= "table" or #stops == 0 then
        return false, "empty_stops", 0
    end
    local ok, label = self:Apply(stops[1])
    return ok, label, #stops
end

function WaypointCap:FocusQuest(questID)
    if type(questID) ~= "number" or questID <= 0 then
        return false, "invalid"
    end
    local Q = GetQuestie()
    if Q and type(Q.API) == "table" and type(Q.API.SetFocusQuest) == "function"
        and ns.Platform and ns.Platform.QuestLog and ns.Platform.QuestLog:IsOnQuest(questID) then
        local okF, res = pcall(Q.API.SetFocusQuest, questID)
        if okF and res == true then
            return true, ChainsCap:ResolveQuestTitle(questID)
        end
    end
    local st = ChainsCap:GetStarterPoint(questID)
    if st then
        return self:Apply(st)
    end
    return false, "no_coords"
end

QuestieProvider.capabilities = {
    partyProgress = PartyProgressCap,
    chains = ChainsCap,
    waypoint = WaypointCap,
}

if ns.ProviderRegistry then
    ns.ProviderRegistry:Register(QuestieProvider)
end
