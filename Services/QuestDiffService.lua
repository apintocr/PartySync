local _, ns = ...

-- Provider-agnostic Party Quest Log exchange, diffing & sharing service.
local QuestDiffService = {
    deps = { "EventBus", "Store", "Scheduler", "Router", "ProviderRegistry" },
    remoteLogs = {},
    lastRequestAt = 0,
    lastBroadcastSig = nil,
    _planScopeCache = nil,
    SHARE_INTERVAL = 2.5,
    shareQueue = {},
    shareToken = nil,
}
ns.QuestDiffService = QuestDiffService

local function Now()
    return (ns.Platform and ns.Platform.Time) and ns.Platform.Time:Now() or 0
end

local function ShortName(sender)
    if ns.Platform and ns.Platform.Group then
        return ns.Platform.Group:ShortName(sender) or tostring(sender or "?")
    end
    return tostring(sender or "?")
end

function QuestDiffService:GetMyQuests()
    if ns.Platform and ns.Platform.QuestLog then
        return ns.Platform.QuestLog:GetMyQuests()
    end
    return {}, {}
end

function QuestDiffService:GetKnownRemoteLogs()
    local merged = {}
    for name, set in pairs(self.remoteLogs) do
        merged[name] = {}
        for qid, val in pairs(set) do
            merged[name][qid] = val
        end
    end

    if ns.ProviderRegistry and type(ns.ProviderRegistry.GetAllCapabilities) == "function" then
        for _, entry in ipairs(ns.ProviderRegistry:GetAllCapabilities("partyProgress")) do
            local ppCap = entry.cap
            if ppCap and type(ppCap.GetKnownRemoteQuests) == "function" then
                local known = ppCap:GetKnownRemoteQuests() or {}
                for name, qset in pairs(known) do
                    merged[name] = merged[name] or {}
                    for qid, val in pairs(qset) do
                        if merged[name][qid] == nil then
                            merged[name][qid] = val
                        end
                    end
                end
            end
        end
    elseif ns.ProviderRegistry then
        local ppCap = ns.ProviderRegistry:GetCapability("partyProgress")
        if ppCap and type(ppCap.GetKnownRemoteQuests) == "function" then
            local known = ppCap:GetKnownRemoteQuests() or {}
            for name, qset in pairs(known) do
                merged[name] = merged[name] or {}
                for qid, val in pairs(qset) do
                    if merged[name][qid] == nil then
                        merged[name][qid] = val
                    end
                end
            end
        end
    end
    return merged
end

function QuestDiffService:ResolveTitle(questID)
    if ns.Platform and ns.Platform.QuestLog then
        local t = ns.Platform.QuestLog:GetTitle(questID)
        if t ~= "" then return t end
    end
    local chainCap = ns.ProviderRegistry and ns.ProviderRegistry:GetCapability("chains") or nil
    if chainCap and type(chainCap.ResolveQuestTitle) == "function" then
        local t = chainCap:ResolveQuestTitle(questID)
        if t ~= "" then return t end
    end
    return "Quest " .. tostring(questID)
end

function QuestDiffService:InvalidatePlanScopeCache()
    self._planScopeCache = nil
end

function QuestDiffService:BroadcastMyLog(force)
    if not (ns.Platform and ns.Platform.Group and ns.Platform.Group:IsInParty()) then
        return false
    end
    local list = self:GetMyQuests()
    local ids = {}
    for i = 1, #list do
        ids[#ids + 1] = list[i].questID
    end
    table.sort(ids)
    local sig = table.concat(ids, ",")
    if not force and sig == self.lastBroadcastSig then
        return false
    end
    self.lastBroadcastSig = sig
    return ns.Router:Send("QLOG_DATA", { ids = ids })
end

function QuestDiffService:RequestPartyLogs(quiet)
    if not (ns.Platform and ns.Platform.Group and ns.Platform.Group:IsInParty()) then
        return false
    end
    local now = Now()
    if (now - self.lastRequestAt) < 2.0 then
        return false
    end
    self.lastRequestAt = now
    self:BroadcastMyLog(true)
    ns.Router:Send("QLOG_REQ", {})
    if not quiet then
        ns.Logger:Info(ns.L.CHAT_LOGS_REFRESHED, false)
    end
    return true
end

function QuestDiffService:GetPlanScopeSet(forcePlanOnly, bypassCache)
    local prefs = (ns.Store and ns.Store:Get("prefs")) or ns.db or {}
    local prefOn = (prefs.scopeToActivePlan == true)
    local now = Now()
    if not forcePlanOnly and not bypassCache and self._planScopeCache and now > 0 then
        local c = self._planScopeCache
        if (now - c.at) < 2.0 and c.prefOn == prefOn then
            return c.set, c.active, c.ids
        end
    end
    if not forcePlanOnly and not prefOn then
        if now > 0 then
            self._planScopeCache = { at = now, prefOn = false, set = nil, active = false, ids = {} }
        end
        return nil, false, {}
    end
    local planCap = ns.ProviderRegistry and ns.ProviderRegistry:GetCapability("plan") or nil
    if not planCap or type(planCap.GetTargetQuestIDs) ~= "function" then
        return nil, false, {}
    end
    local ids = planCap:GetTargetQuestIDs() or {}
    if #ids == 0 then
        if not forcePlanOnly and now > 0 then
            self._planScopeCache = { at = now, prefOn = prefOn, set = nil, active = false, ids = {} }
        end
        return nil, false, {}
    end
    local planSet = {}
    local chainCap = ns.ProviderRegistry and ns.ProviderRegistry:GetCapability("chains") or nil
    for _, qid in ipairs(ids) do
        local n = tonumber(qid)
        if n and n > 0 then
            n = math.floor(n)
            planSet[n] = true
            if chainCap and type(chainCap.GetOrderedPrerequisites) == "function" then
                local info = chainCap:GetOrderedPrerequisites(n)
                if info and type(info.steps) == "table" then
                    for _, pq in ipairs(info.steps) do
                        local pn = tonumber(pq)
                        if pn and pn > 0 then
                            planSet[math.floor(pn)] = true
                        end
                    end
                end
            end
        end
    end
    if not forcePlanOnly and now > 0 then
        self._planScopeCache = { at = now, prefOn = prefOn, set = planSet, active = true, ids = ids }
    end
    return planSet, true, ids
end

function QuestDiffService:IsQuestInPlanScope(questID)
    local set, active = self:GetPlanScopeSet(false)
    if not active then
        return true
    end
    return set[questID] == true
end

function QuestDiffService:ComputeDiff(opts)
    local myList, mySet = self:GetMyQuests()
    local remote = self:GetKnownRemoteLogs()
    local partyUnits = (ns.Platform and ns.Platform.Group) and ns.Platform.Group:GetPartyUnits() or {}
    local planSet, scoped, planIDs = self:GetPlanScopeSet(opts and opts.forcePlanOnly == true, true)

    local missingFromParty = {}
    local missingFromMe = {}
    local seenMissingMe = {}

    for i = 1, #myList do
        local q = myList[i]
        if not scoped or planSet[q.questID] == true then
            local missingNames = {}
            for _, pm in ipairs(partyUnits) do
                local rSet = remote[pm.name]
                local has = (rSet and rSet[q.questID] ~= nil)
                    or (ns.Platform.QuestLog and ns.Platform.QuestLog:IsUnitOnQuest(pm.unit, q.questID))
                if not has then
                    missingNames[#missingNames + 1] = pm.name
                end
            end
            if #missingNames > 0 then
                missingFromParty[#missingFromParty + 1] = {
                    questID = q.questID,
                    title = q.title,
                    complete = q.complete,
                    pushable = q.pushable,
                    missingBy = missingNames,
                }
            end
        end
    end

    for _, pm in ipairs(partyUnits) do
        local rSet = remote[pm.name]
        if rSet then
            for qid in pairs(rSet) do
                if (not scoped or planSet[qid] == true) and not mySet[qid] and not seenMissingMe[qid] then
                    seenMissingMe[qid] = true
                    missingFromMe[#missingFromMe + 1] = {
                        questID = qid,
                        title = self:ResolveTitle(qid),
                        holder = pm.name,
                    }
                end
            end
        end
    end

    table.sort(missingFromParty, function(a, b) return a.title < b.title end)
    table.sort(missingFromMe, function(a, b) return a.title < b.title end)

    local result = {
        myQuests = myList,
        missingFromParty = missingFromParty,
        missingFromMe = missingFromMe,
        remote = remote,
        planScopeActive = scoped,
        planQuestCount = #planIDs,
    }
    if ns.Store and not (opts and opts.dryRun) then
        ns.Store:Patch("analysis", { diff = result })
    end
    return result
end

function QuestDiffService:GetMemberQuests(memberKey, filter)
    local myList, mySet = self:GetMyQuests()
    local myName = (ns.Platform and ns.Platform.Group and ns.Platform.Group:PlayerName()) or ns.L.YOU
    local partyUnits = (ns.Platform and ns.Platform.Group) and ns.Platform.Group:GetPartyUnits() or {}
    local remote = self:GetKnownRemoteLogs()
    local planSet, scoped = self:GetPlanScopeSet(false)
    local isSelf = (memberKey == nil or memberKey == myName or memberKey == "player")
    local wantFilter = filter or "all"

    local out = {}
    if isSelf then
        for i = 1, #myList do
            local q = myList[i]
            if not scoped or planSet[q.questID] == true then
                local missingFor = {}
                for _, pm in ipairs(partyUnits) do
                    local rSet = remote[pm.name]
                    local has = (rSet and rSet[q.questID] ~= nil)
                        or (ns.Platform.QuestLog and ns.Platform.QuestLog:IsUnitOnQuest(pm.unit, q.questID))
                    if not has then
                        missingFor[#missingFor + 1] = pm.name
                    end
                end
                if wantFilter == "all" or (wantFilter == "missing_party" and #missingFor > 0) then
                    out[#out + 1] = {
                        questID = q.questID,
                        title = q.title,
                        complete = q.complete,
                        pushable = q.pushable,
                        missingFor = missingFor,
                        isMine = true,
                    }
                end
            end
        end
    else
        local rSet = remote[memberKey] or {}
        for qid in pairs(rSet) do
            if not scoped or planSet[qid] == true then
                local iHave = mySet[qid] ~= nil
                local missingFor = {}
                if not iHave then
                    missingFor[#missingFor + 1] = myName
                end
                for _, pm in ipairs(partyUnits) do
                    if pm.name ~= memberKey then
                        local oSet = remote[pm.name]
                        if not (oSet and oSet[qid] ~= nil) then
                            missingFor[#missingFor + 1] = pm.name
                        end
                    end
                end
                local include = (wantFilter == "all")
                    or (wantFilter == "missing_me" and not iHave)
                    or (wantFilter == "missing_party" and #missingFor > 0)
                if include then
                    out[#out + 1] = {
                        questID = qid,
                        title = self:ResolveTitle(qid),
                        complete = false,
                        pushable = iHave and mySet[qid].pushable or true,
                        missingFor = missingFor,
                        isMine = iHave,
                    }
                end
            end
        end
    end

    table.sort(out, function(a, b) return a.title < b.title end)
    return out
end

function QuestDiffService:GetMembersMissingQuest(questID)
    local missing = {}
    if not (ns.Platform and ns.Platform.Group and ns.Platform.Group:IsInParty()) then
        return missing, 0
    end
    local partyUnits = ns.Platform.Group:GetPartyUnits() or {}
    local remote = self:GetKnownRemoteLogs()
    local remoteCompleted = (ns.ChainService and ns.ChainService.remoteCompleted) or {}
    local connectedCount = 0

    for _, pm in ipairs(partyUnits) do
        local isConnected = true
        if type(ns.Platform.Group.IsUnitConnected) == "function" then
            isConnected = ns.Platform.Group:IsUnitConnected(pm.unit) ~= false
        end
        if isConnected then
            connectedCount = connectedCount + 1
            local rSet = remote[pm.name]
            local cSet = remoteCompleted[pm.name]
            local onQuest = (rSet and rSet[questID] ~= nil)
                or (ns.Platform.QuestLog and ns.Platform.QuestLog:IsUnitOnQuest(pm.unit, questID))
            local completed = (cSet and cSet[questID] == true)
            if not onQuest and not completed then
                missing[#missing + 1] = pm.name
            end
        end
    end
    return missing, connectedCount
end

function QuestDiffService:CancelShareQueue()
    self.shareToken = nil
    self.shareQueue = {}
end

function QuestDiffService:ShareOne(questID, opts)
    if ns.Platform.Combat:InLockdown() then
        local title = self:ResolveTitle(questID)
        ns.Scheduler:RunOutOfCombat("share_" .. tostring(questID), title, function()
            QuestDiffService:ShareOne(questID, opts)
        end)
        return false, "combat"
    end
    if not (ns.Platform and ns.Platform.Group and ns.Platform.Group:IsInParty()) then
        return false, "not_in_party"
    end
    local missing = self:GetMembersMissingQuest(questID)
    if #missing == 0 then
        local title = self:ResolveTitle(questID)
        if not (opts and opts.quiet) then
            ns.Logger:Info(string.format(ns.L.CHAT_SHARE_ALREADY, title), false)
        end
        return false, "already_on_quest"
    end
    local ok, labelOrErr = ns.Platform.QuestLog:ShareQuest(questID)
    if ok then
        ns.Logger:Info(string.format(ns.L.CHAT_SHARED_ONE, tostring(labelOrErr)), false)
    else
        ns.Logger:Warn(string.format(ns.L.CHAT_SHARE_FAILED, tostring(labelOrErr)))
    end
    return ok, labelOrErr
end

function QuestDiffService:PumpShareQueue(token)
    if not token or token ~= self.shareToken then
        return
    end
    if not self.shareQueue or #self.shareQueue == 0 then
        self.shareToken = nil
        return
    end
    if not (ns.Platform and ns.Platform.Group and ns.Platform.Group:IsInParty()) then
        self:CancelShareQueue()
        return
    end
    if ns.Platform.Combat:InLockdown() then
        ns.Scheduler:RunOutOfCombat("share_queue_pump", "Party quest share queue", function()
            QuestDiffService:PumpShareQueue(token)
        end)
        return
    end

    local qid = table.remove(self.shareQueue, 1)
    local ql = ns.Platform and ns.Platform.QuestLog
    local stillOn = ql and ql:IsOnQuest(qid)
    local stillPushable = stillOn and (ql:IsPushable(qid) ~= false)
    local missing = stillPushable and self:GetMembersMissingQuest(qid) or {}

    if stillPushable and #missing > 0 then
        local ok, labelOrErr = ql:ShareQuest(qid)
        if ok then
            ns.Logger:Info(string.format(ns.L.CHAT_SHARED_ONE, tostring(labelOrErr)), false)
        else
            ns.Logger:Warn(string.format(ns.L.CHAT_SHARE_FAILED, tostring(labelOrErr)))
        end
    end

    if #self.shareQueue > 0 then
        local interval = self.SHARE_INTERVAL or 2.5
        if ns.Platform and ns.Platform.Time and type(ns.Platform.Time.After) == "function" then
            ns.Platform.Time:After(interval, function()
                QuestDiffService:PumpShareQueue(token)
            end)
        else
            self:PumpShareQueue(token)
        end
    else
        self.shareToken = nil
    end
end

function QuestDiffService:ShareAllPushable()
    if not (ns.Platform and ns.Platform.Group and ns.Platform.Group:IsInParty()) then
        return 0
    end
    local diff = self:ComputeDiff()
    local queue = {}
    for i = 1, #(diff.missingFromParty or {}) do
        local item = diff.missingFromParty[i]
        if item.pushable then
            local missing = self:GetMembersMissingQuest(item.questID)
            if #missing > 0 then
                queue[#queue + 1] = item.questID
            end
        end
    end
    if #queue == 0 then
        return 0
    end
    self:CancelShareQueue()
    local token = {}
    self.shareToken = token
    self.shareQueue = queue
    local total = #queue
    if total > 1 then
        ns.Logger:Info(string.format(ns.L.CHAT_SHARED_QUEUED, total, self.SHARE_INTERVAL or 2.5), false)
    end
    self:PumpShareQueue(token)
    return total
end

function QuestDiffService:AskToShare(questID)
    local ok = ns.Router:Send("SHARE_REQ", { questID = questID })
    if ok then
        ns.Logger:Info(string.format(ns.L.CHAT_SHARE_ASK_SENT, questID), false)
    end
    return ok
end

function QuestDiffService:OnInit()
    -- Wired in OnWake
end

function QuestDiffService:OnWake()
    ns.Router:RegisterHandler("QLOG_REQ", self, function(sender)
        if ns.Platform.Group:IsSelf(sender) then return end
        QuestDiffService:BroadcastMyLog(true)
    end)

    ns.Router:RegisterHandler("QLOG_DATA", self, function(sender, data)
        if ns.Platform.Group:IsSelf(sender) then return end
        local key = ShortName(sender)
        local set = {}
        for _, qid in ipairs(data.ids or {}) do
            set[qid] = true
        end
        QuestDiffService.remoteLogs[key] = set
        if Now() > 0 and ns.Scheduler then
            ns.Scheduler:Debounce("qdiff_remote", 0.25, function()
                QuestDiffService:ComputeDiff()
            end)
        else
            QuestDiffService:ComputeDiff()
        end
    end)

    ns.Router:RegisterHandler("SHARE_REQ", self, function(sender, data)
        if ns.Platform.Group:IsSelf(sender) then return end
        local qid = data.questID
        if ns.Platform.QuestLog:IsOnQuest(qid) then
            local who = ShortName(sender)
            local title = QuestDiffService:ResolveTitle(qid)
            ns.Logger:Info(string.format(ns.L.CHAT_SHARE_ASK_RECV, who, title), false)
        end
    end)

    ns.EventBus:Subscribe("PROVIDER_QUEST_CHANGED", self, function()
        ns.Scheduler:Debounce("qdiff_broadcast", 1.0, function()
            QuestDiffService:BroadcastMyLog()
            QuestDiffService:ComputeDiff()
        end)
    end)

    ns.EventBus:Subscribe("PROVIDER_PLAN_CHANGED", self, function()
        QuestDiffService:InvalidatePlanScopeCache()
    end)

    ns.EventBus:Subscribe("PROVIDER_CHAINS_READY", self, function()
        QuestDiffService:InvalidatePlanScopeCache()
    end)

    ns.EventBus:Subscribe("STORE:prefs", self, function()
        QuestDiffService:InvalidatePlanScopeCache()
        ns.Scheduler:Debounce("qdiff_scope", 0.15, function()
            QuestDiffService:ComputeDiff()
        end)
    end)

    -- Native QUEST_LOG_UPDATE listener so quest diffs also update without QuestonForever
    if not self.eventFrame and type(CreateFrame) == "function" then
        local f = CreateFrame("Frame")
        self.eventFrame = f
        f:SetScript("OnEvent", function()
            ns.Scheduler:Debounce("qdiff_broadcast", 1.0, function()
                QuestDiffService:BroadcastMyLog()
                QuestDiffService:ComputeDiff()
            end)
        end)
    end
    if self.eventFrame then
        self.eventFrame:RegisterEvent("QUEST_LOG_UPDATE")
    end

    self:ComputeDiff()
    ns.Scheduler:Debounce("qdiff_wake", 1.0, function()
        QuestDiffService:RequestPartyLogs(true)
    end)
end

function QuestDiffService:OnSleep()
    if self.eventFrame then
        self.eventFrame:UnregisterEvent("QUEST_LOG_UPDATE")
    end
    self:CancelShareQueue()
    ns.Router:UnregisterOwner(self)
    ns.EventBus:UnsubscribeOwner(self)
    ns.Scheduler:Cancel("qdiff_broadcast")
    ns.Scheduler:Cancel("qdiff_remote")
    ns.Scheduler:Cancel("qdiff_scope")
    ns.Scheduler:Cancel("qdiff_wake")
    self.remoteLogs = {}
    self.lastBroadcastSig = nil
    self._planScopeCache = nil
end

ns.Kernel:Register("QuestDiffService", QuestDiffService)
