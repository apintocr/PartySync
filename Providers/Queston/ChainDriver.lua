local _, ns = ...

-- QuestonForever Chain DAG & PartyProgress Driver.
local ChainDriver = {
    _prereqCache = {},
    _starterCache = {},
    _titleCache = {},
    STARTER_TTL = 30,
}
local PartyProgressDriver = {}
ns.QuestonChainDriver = ChainDriver
ns.QuestonPartyProgressDriver = PartyProgressDriver

local B = ns.QuestonBridge

function ChainDriver:InvalidateCache()
    self._prereqCache = {}
    self._starterCache = {}
    self._titleCache = {}
end

local function Now()
    return (ns.Platform and ns.Platform.Time) and ns.Platform.Time:Now() or 0
end

local function ReadRawPrereqs(Q, questID)
    local allList, anyList = {}, {}
    local chains = Q and Q.Chains
    if chains then
        local res
        if type(chains.Prerequisites) == "function" then
            local ok, r = pcall(chains.Prerequisites, chains, questID)
            if ok and type(r) == "table" then res = r end
        elseif type(chains.FormalPrerequisites) == "function" then
            local ok, r = pcall(chains.FormalPrerequisites, chains, questID)
            if ok and type(r) == "table" then res = r end
        end
        if type(res) == "table" then
            if type(res.all) == "table" then allList = res.all end
            if type(res.any) == "table" then anyList = res.any end
        end
    end
    if #allList == 0 and #anyList == 0 and Q and Q.Data and type(Q.Data.Quest) == "function" then
        local okG, g = pcall(Q.Data.Quest, Q.Data, questID, "preQuestGroup")
        if okG and type(g) == "table" then allList = g end
        local okS, s = pcall(Q.Data.Quest, Q.Data, questID, "preQuestSingle")
        if okS and type(s) == "table" then anyList = s end
    end
    return allList, anyList
end

function ChainDriver:EnsureReady(onReady)
    local Q = B:Get()
    local chains = Q and Q.Chains
    if not chains then
        return false
    end
    if type(chains.IsReady) == "function" and chains:IsReady() == true then
        return true
    end
    if type(chains.Build) == "function" then
        pcall(chains.Build, chains, onReady, false)
    end
    return false
end

function ChainDriver:GetDirectPrerequisites(questID)
    local out = {}
    local Q = B:Get()
    if not Q or type(questID) ~= "number" or questID <= 0 then
        return out
    end
    local allList, anyList = ReadRawPrereqs(Q, questID)
    local seen = {}
    local function Add(pid, groupKind)
        local id = tonumber(pid)
        if id and id > 0 then
            id = math.floor(id)
            if not seen[id] then
                seen[id] = true
                local title = B:ResolveQuestTitle(id)
                out[#out + 1] = {
                    questID = id,
                    title = title ~= "" and title or ("Quest " .. tostring(id)),
                    group = groupKind,
                }
            end
        end
    end
    for _, pid in ipairs(allList) do Add(pid, "all") end
    for _, pid in ipairs(anyList) do Add(pid, "any") end
    return out
end

function ChainDriver:GetOrderedPrerequisites(questID)
    local Q = B:Get()
    if not Q or type(questID) ~= "number" or questID <= 0 then
        return nil
    end

    local cached = self._prereqCache[questID]
    if cached then
        return cached
    end

    local state = Q.QuestState
    local function Eligible(id)
        if state and type(state.ForPlayer) == "function" then
            local ok, yes = pcall(state.ForPlayer, state, id)
            if ok and yes == false then
                return false
            end
        end
        return true
    end

    local chains = Q.Chains
    local chainObj, chainIdx, chainTitle = nil, nil, nil
    local chainSet = {}
    if chains and type(chains.Of) == "function" then
        local okOf, ch, idx = pcall(chains.Of, chains, questID)
        if okOf and type(ch) == "table" then
            chainObj = ch
            chainIdx = tonumber(idx)
            if type(chains.Name) == "function" then
                local okN, cname = pcall(chains.Name, chains, ch)
                if okN and type(cname) == "string" and cname ~= "" then
                    chainTitle = cname
                end
            end
            for _, cq in ipairs(ch.quests or {}) do
                chainSet[cq] = true
            end
        end
    end

    local steps = {}
    local listed = {}
    local visited = {}
    local visits = 0

    local function AddStep(id)
        if id and id > 0 and id ~= questID and not listed[id] and Eligible(id) then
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

        local allList, anyList = ReadRawPrereqs(Q, qid)
        for _, pid in ipairs(allList) do
            local id = tonumber(pid)
            if id and id > 0 and Eligible(id) and not visited[id] then
                Walk(id, depth + 1)
                AddStep(id)
            end
        end

        local pickedAny = nil
        for _, pid in ipairs(anyList) do
            local id = tonumber(pid)
            if id and id > 0 and Eligible(id) then
                if chainSet[id] then
                    pickedAny = id
                    break
                elseif not pickedAny then
                    pickedAny = id
                end
            end
        end
        if pickedAny and not visited[pickedAny] then
            Walk(pickedAny, depth + 1)
            AddStep(pickedAny)
        end
    end

    Walk(questID, 0)

    if chainObj and type(chainObj.quests) == "table" and chainIdx and chainIdx > 1 then
        for i = 1, chainIdx - 1 do
            local cq = tonumber(chainObj.quests[i])
            if cq and cq > 0 then
                AddStep(cq)
            end
        end
    end

    if not chainTitle or chainTitle == "" then
        local t = self:ResolveQuestTitle(questID)
        chainTitle = t ~= "" and t or ("Quest " .. tostring(questID))
    end

    local result = {
        chainTitle = chainTitle,
        steps = steps,
        targetQuestID = questID,
    }
    local chainsReady = (not chains) or (type(chains.IsReady) ~= "function") or (chains:IsReady() == true)
    if chainsReady or #steps > 0 then
        self._prereqCache[questID] = result
    end
    return result
end

function ChainDriver:GetStarterPoint(questID)
    local Q = B:Get()
    if not Q or not Q.Spawns or type(questID) ~= "number" or questID <= 0 then
        return nil
    end

    local now = Now()
    if now > 0 then
        local cached = self._starterCache[questID]
        if cached and (now - cached.at) < self.STARTER_TTL then
            return cached.val or nil
        end
    end

    local records
    if type(Q.Spawns.Starters) == "function" then
        local ok, recs = pcall(Q.Spawns.Starters, Q.Spawns, questID)
        if ok and type(recs) == "table" and recs[1] then
            records = recs
        end
    end
    if not records and type(Q.Spawns.BestTarget) == "function" then
        local ok, rec = pcall(Q.Spawns.BestTarget, Q.Spawns, questID)
        if ok and type(rec) == "table" then
            records = { rec }
        end
    end
    if not records then
        if now > 0 then
            self._starterCache[questID] = { at = now, val = false }
        end
        return nil
    end

    local best = nil
    local bestDist = math.huge
    local px, py, pInst
    if type(Q.Spawns.PlayerPosition) == "function" and type(Q.Spawns.DistanceTo) == "function" then
        local okPos, x, y, inst = pcall(Q.Spawns.PlayerPosition, Q.Spawns)
        if okPos then
            px, py, pInst = x, y, inst
        end
    end

    for _, rec in ipairs(records) do
        local m, rx, ry = B:ValidPoint(Q, rec.uiMapID, rec.x, rec.y)
        if m then
            local dist = math.huge
            if px and py and type(Q.Spawns.DistanceTo) == "function" then
                local okD, d = pcall(Q.Spawns.DistanceTo, Q.Spawns, rec, px, py, pInst)
                if okD and type(d) == "number" then
                    dist = d
                end
            end
            if not best or dist < bestDist then
                best = { rec = rec, mapID = m, x = rx, y = ry }
                bestDist = dist
            end
        end
    end
    if not best then
        if now > 0 then
            self._starterCache[questID] = { at = now, val = false }
        end
        return nil
    end

    local zoneName = ""
    if Q.Planner and type(Q.Planner.MapName) == "function" then
        local okZ, zn = pcall(Q.Planner.MapName, Q.Planner, best.mapID)
        if okZ and type(zn) == "string" then zoneName = zn end
    elseif ns.Platform and ns.Platform.Map then
        zoneName = ns.Platform.Map:GetMapName(best.mapID)
    end

    local qTitle = self:ResolveQuestTitle(questID)
    if qTitle == "" then qTitle = "Quest " .. tostring(questID) end

    local result = {
        questID = questID,
        mapID = best.mapID,
        x = best.x,
        y = best.y,
        giver = B:SafeString(Q, best.rec.label, ""),
        zone = zoneName,
        title = qTitle,
    }
    if now > 0 then
        self._starterCache[questID] = { at = now, val = result }
    end
    return result
end

function ChainDriver:IsQuestCompleted(questID)
    return B:IsQuestCompleted(questID)
end

function ChainDriver:ResolveQuestTitle(questID)
    if type(questID) ~= "number" or questID <= 0 then
        return ""
    end
    local cached = self._titleCache[questID]
    if cached then
        return cached
    end
    local t = B:ResolveQuestTitle(questID)
    if t ~= "" then
        self._titleCache[questID] = t
    end
    return t
end

function PartyProgressDriver:GetQuestGroup(questID)
    local Q = B:Get()
    if Q and Q.PartyProgress and type(Q.PartyProgress.Group) == "function" then
        local ok, group = pcall(Q.PartyProgress.Group, Q.PartyProgress, questID)
        if ok and type(group) == "table" then
            return group
        end
    end
    return nil
end

function PartyProgressDriver:GetKnownRemoteQuests()
    local out = {}
    local Q = B:Get()
    local pp = Q and Q.PartyProgress
    if pp and type(pp.members) == "table" then
        for memberName, quests in pairs(pp.members) do
            local short = (ns.Platform and ns.Platform.Group and ns.Platform.Group:ShortName(memberName)) or memberName
            if short and type(quests) == "table" then
                out[short] = out[short] or {}
                for qid, st in pairs(quests) do
                    local id = tonumber(qid)
                    if id and id > 0 then
                        out[short][id] = st
                    end
                end
            end
        end
    end
    return out
end
