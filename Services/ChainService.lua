local _, ns = ...

-- Provider-agnostic Chain Prerequisite DAG Analyzer & Catch-Up Sync Planner.
local ChainService = {
    deps = { "EventBus", "Store", "Scheduler", "Router", "ProviderRegistry", "QuestDiffService", "SyncService" },
    remoteCompleted = {},
    lastQueryAt = 0,
    chainByQuest = {},
    dirty = false,
    hydratedStarters = false,
    lastScopePref = nil,
    perfStats = { runs = 0, lastMs = 0, totalMs = 0 },
}
ns.ChainService = ChainService

local function Now()
    return (ns.Platform and ns.Platform.Time) and ns.Platform.Time:Now() or 0
end

local function ShortName(sender)
    if ns.Platform and ns.Platform.Group then
        return ns.Platform.Group:ShortName(sender) or tostring(sender or "?")
    end
    return tostring(sender or "?")
end

function ChainService:GetActors()
    local G = ns.Platform and ns.Platform.Group
    local myName = (G and G:PlayerName()) or ns.L.YOU
    local myClass = G and G:GetUnitClass("player") or nil
    local actors = { { key = myName, name = myName, unit = "player", classToken = myClass, isSelf = true } }
    if G and G:IsInParty() then
        for _, u in ipairs(G:GetPartyUnits()) do
            actors[#actors + 1] = {
                key = u.name,
                name = u.name,
                unit = u.unit,
                classToken = u.classToken,
                isSelf = false,
            }
        end
    end
    return actors
end

local function GetSeedQuestIDs(forcePlanOnly)
    if ns.QuestDiffService and type(ns.QuestDiffService.GetPlanScopeSet) == "function" then
        local _, scoped, planIDs = ns.QuestDiffService:GetPlanScopeSet(forcePlanOnly)
        if scoped and type(planIDs) == "table" and #planIDs > 0 then
            return planIDs, true
        end
    end

    local seeds, seedSeen = {}, {}
    local function AddSeed(id)
        local n = tonumber(id)
        if n and n > 0 and not seedSeen[n] then
            n = math.floor(n)
            seedSeen[n] = true
            seeds[#seeds + 1] = n
        end
    end

    local myList = ns.QuestDiffService:GetMyQuests()
    for _, q in ipairs(myList) do AddSeed(q.questID) end

    local remote = ns.QuestDiffService:GetKnownRemoteLogs()
    for _, rSet in pairs(remote) do
        for qid in pairs(rSet) do AddSeed(qid) end
    end

    local planCap = ns.ProviderRegistry:GetCapability("plan")
    if planCap and type(planCap.GetTargetQuestIDs) == "function" then
        for _, qid in ipairs(planCap:GetTargetQuestIDs() or {}) do AddSeed(qid) end
    end
    return seeds, false
end

function ChainService:GatherCandidates()
    local chainCap = ns.ProviderRegistry:GetCapability("chains")
    if not chainCap or type(chainCap.GetOrderedPrerequisites) ~= "function" then
        return {}
    end
    local out, seen = {}, {}
    local function Add(id)
        local n = tonumber(id)
        if n and n > 0 and #out < 60 then
            n = math.floor(n)
            if not seen[n] then
                seen[n] = true
                out[#out + 1] = n
            end
        end
    end

    local seeds = GetSeedQuestIDs(false)
    for _, seedID in ipairs(seeds) do
        local info = chainCap:GetOrderedPrerequisites(seedID)
        if info and info.steps and #info.steps > 0 then
            for _, pq in ipairs(info.steps) do Add(pq) end
            Add(seedID)
        end
    end
    return out
end

function ChainService:RequestChainStatus(quiet)
    if not (ns.Platform and ns.Platform.Group and ns.Platform.Group:IsInParty()) then
        return false
    end
    local now = Now()
    if (now - self.lastQueryAt) < 2.0 then
        return false
    end
    self.lastQueryAt = now

    local candidates = self:GatherCandidates()
    if #candidates == 0 then
        return false
    end
    local ok = ns.Router:Send("CHAIN_QUERY", { ids = candidates })
    if ok and not quiet then
        ns.Logger:Info(ns.L.CHAT_LOGS_REFRESHED, false)
    end
    return ok
end

function ChainService:MemberHasOrDone(actor, questID, ordered, stepPos, mySet, remoteLogs, chainCap)
    if actor.isSelf then
        local inLog = mySet[questID] ~= nil
        local done = (chainCap and type(chainCap.IsQuestCompleted) == "function")
            and chainCap:IsQuestCompleted(questID)
            or (ns.Platform and ns.Platform.QuestLog and ns.Platform.QuestLog:IsCompleted(questID))
        return inLog, done
    end

    local rLog = remoteLogs[actor.key]
    local inLog = (rLog and rLog[questID] ~= nil)
        or (actor.unit and ns.Platform and ns.Platform.QuestLog and ns.Platform.QuestLog:IsUnitOnQuest(actor.unit, questID))

    local rDone = self.remoteCompleted[actor.key]
    local done = (rDone and rDone[questID] == true) or false

    -- Chain-order deduction: holding or finishing a later step implies earlier steps are complete
    if not done and ordered and stepPos then
        for laterPos = stepPos + 1, #ordered do
            local laterQ = ordered[laterPos]
            local laterInLog = (rLog and rLog[laterQ] ~= nil)
                or (actor.unit and ns.Platform and ns.Platform.QuestLog and ns.Platform.QuestLog:IsUnitOnQuest(actor.unit, laterQ))
            local laterDone = rDone and rDone[laterQ] == true
            if laterInLog or laterDone then
                done = true
                break
            end
        end
    end
    return inLog == true, done == true
end

function ChainService:Analyze(includeAligned, opts)
    local chainCap = ns.ProviderRegistry and ns.ProviderRegistry:GetCapability("chains") or nil
    if not chainCap or type(chainCap.GetOrderedPrerequisites) ~= "function" then
        return {}
    end

    local o = opts or {}
    local wantStarters = (o.includeStarters ~= false)
    local missingStartersOnly = (o.missingStartersOnly == true)

    local _, mySet = ns.QuestDiffService:GetMyQuests()
    local remoteLogs = ns.QuestDiffService:GetKnownRemoteLogs()
    local actors = self:GetActors()

    local targets = GetSeedQuestIDs(o.forcePlanOnly == true)

    local byChain = {}
    for _, targetQ in ipairs(targets) do
        local info = chainCap:GetOrderedPrerequisites(targetQ)
        if info and info.steps and #info.steps > 0 then
            local ordered = {}
            for _, pq in ipairs(info.steps) do ordered[#ordered + 1] = pq end
            ordered[#ordered + 1] = targetQ

            local rootKey = tostring(ordered[1]) .. ":" .. tostring(info.chainTitle)
            if not byChain[rootKey] or #ordered > #byChain[rootKey].orderedQuests then
                local tTitle = ns.QuestDiffService:ResolveTitle(targetQ)
                byChain[rootKey] = {
                    chainKey = rootKey,
                    chainTitle = info.chainTitle,
                    targetQuestID = targetQ,
                    targetTitle = tTitle,
                    orderedQuests = ordered,
                }
            end
        end
    end

    local entries = {}
    for _, ch in pairs(byChain) do
        local ordered = ch.orderedQuests
        local missingSteps = {}
        local allSteps = {}
        local missingEarlier = {}
        local anyAhead = false

        for pos = 1, #ordered do
            local qid = ordered[pos]
            local neededBy = {}
            local hasOrDone = 0
            local memberStates = {}

            for _, actor in ipairs(actors) do
                local inLog, done = self:MemberHasOrDone(actor, qid, ordered, pos, mySet, remoteLogs, chainCap)
                local st
                if done then
                    st = "done"
                    hasOrDone = hasOrDone + 1
                    if pos < #ordered then anyAhead = true end
                elseif inLog then
                    st = "log"
                    hasOrDone = hasOrDone + 1
                    if pos < #ordered then anyAhead = true end
                elseif missingEarlier[actor.key] then
                    st = "locked"
                    neededBy[#neededBy + 1] = actor.name
                else
                    st = "missing"
                    neededBy[#neededBy + 1] = actor.name
                    missingEarlier[actor.key] = true
                end
                memberStates[actor.key] = st
            end

            local needStarter = wantStarters and (not missingStartersOnly or (pos < #ordered and #neededBy > 0))
            local starter = (needStarter and type(chainCap.GetStarterPoint) == "function") and chainCap:GetStarterPoint(qid) or nil
            local stepObj = {
                index = pos,
                questID = qid,
                title = ns.QuestDiffService:ResolveTitle(qid),
                isTarget = (pos == #ordered),
                neededBy = neededBy,
                everyoneMissing = (hasOrDone == 0),
                starter = starter,
                memberStates = memberStates,
            }
            allSteps[pos] = stepObj
            if pos < #ordered and #neededBy > 0 then
                missingSteps[#missingSteps + 1] = stepObj
            end
        end

        local isGap = #missingSteps > 0
        if isGap or includeAligned then
            local mode
            if not isGap then
                mode = "aligned"
            elseif not anyAhead and missingSteps[1].everyoneMissing then
                mode = "everyone"
            else
                mode = "catchup"
            end

            local processSteps = {}
            if mode == "aligned" then
                processSteps[1] = ns.L.CHAIN_ALIGNED_MSG
            else
                for pIdx, ms in ipairs(missingSteps) do
                    local who = ms.everyoneMissing and "Everyone" or table.concat(ms.neededBy, ", ")
                    if ms.starter then
                        processSteps[#processSteps + 1] = string.format(
                            ns.L.CHAIN_PROCESS_PICKUP,
                            pIdx,
                            ms.title,
                            (ms.starter.giver ~= "" and ms.starter.giver) or "Starter",
                            (ms.starter.zone ~= "" and ms.starter.zone) or ("Map " .. tostring(ms.starter.mapID)),
                            ms.starter.x * 100,
                            ms.starter.y * 100,
                            who
                        )
                    else
                        processSteps[#processSteps + 1] = string.format(ns.L.CHAIN_PROCESS_PICKUP_NOCOORDS, pIdx, ms.title, who)
                    end
                end
                processSteps[#processSteps + 1] = string.format(ns.L.CHAIN_PROCESS_GOAL, #missingSteps + 1, ch.targetTitle)
            end

            entries[#entries + 1] = {
                chainKey = ch.chainKey,
                chainTitle = ch.chainTitle,
                targetQuestID = ch.targetQuestID,
                targetTitle = ch.targetTitle,
                orderedQuests = ordered,
                missingSteps = missingSteps,
                allSteps = allSteps,
                actors = actors,
                processSteps = processSteps,
                mode = mode,
                zone = (allSteps[1] and allSteps[1].starter and allSteps[1].starter.zone) or "",
            }
        end
    end

    local rank = { catchup = 1, everyone = 2, aligned = 3 }
    table.sort(entries, function(a, b)
        local ra, rb = rank[a.mode] or 9, rank[b.mode] or 9
        if ra ~= rb then return ra < rb end
        return a.chainTitle < b.chainTitle
    end)

    return entries
end

function ChainService:GetEntryForQuest(questID)
    if type(questID) ~= "number" or questID <= 0 then
        return nil
    end
    if self.chainByQuest and self.chainByQuest[questID] then
        return self.chainByQuest[questID]
    end
    local analysis = ns.Store and ns.Store:Get("analysis")
    local list = (analysis and analysis.chains) or {}
    for _, ch in ipairs(list) do
        if ch.targetQuestID == questID then
            return ch
        end
        for _, qid in ipairs(ch.orderedQuests or {}) do
            if qid == questID then
                return ch
            end
        end
    end
    return nil
end

function ChainService:GetGuidedSummary(preGapChains, preDiff)
    local L = ns.L
    local sess = ns.Store:Get("session") or {}
    local inParty = sess.inParty == true
    local isLeader = sess.isLeader == true
    local members = sess.members or {}
    local order = sess.memberOrder or {}

    local syncedCount, divergedCount = 0, 0
    for i = 1, #order do
        local m = members[order[i]]
        if m then
            if m.syncStatus == "synced" then syncedCount = syncedCount + 1 end
            if m.syncStatus == "diverged" then divergedCount = divergedCount + 1 end
        end
    end

    local catchCap = ns.ProviderRegistry:GetCapability("catchup")
    local focus = (catchCap and type(catchCap.GetFocus) == "function") and catchCap:GetFocus() or nil
    local hasCatchUp = focus ~= nil

    local gapChains = preGapChains or self:Analyze(false)
    local diff = preDiff or ns.QuestDiffService:ComputeDiff()
    local shareableCount = 0
    for _, item in ipairs(diff.missingFromParty or {}) do
        if item.pushable then shareableCount = shareableCount + 1 end
    end

    local localState = ns.Store:Get("localState") or {}
    local planTitle = (localState.plan and localState.plan.title) or L.TIP_NO_PLAN
    local wpTitle = (localState.waypoint and localState.waypoint.title) or L.TIP_NO_WP

    local lines = {}
    local ctaLabel = L.GUIDED_CTA_LEADER
    if not inParty then
        ctaLabel = L.GUIDED_CTA_SOLO
        lines[#lines + 1] = L.CHAT_NOT_IN_PARTY
    elseif hasCatchUp and isLeader then
        ctaLabel = L.GUIDED_CTA_END_CATCHUP
        lines[#lines + 1] = string.format(L.GUIDED_STEP_END, tostring(focus.title or "Catch-Up"))
        lines[#lines + 1] = string.format(L.GUIDED_STEP_PLAN, planTitle)
    elseif not isLeader then
        ctaLabel = L.GUIDED_CTA_MEMBER
        local leaderRec = sess.leaderKey and members[sess.leaderKey] or nil
        lines[#lines + 1] = string.format(L.GUIDED_STEP_MEMBER, leaderRec and leaderRec.name or "Leader")
    else
        if shareableCount > 0 then
            lines[#lines + 1] = string.format(L.GUIDED_STEP_SHARE, shareableCount)
        end
        if #gapChains > 0 then
            local totalMissing = 0
            for _, ch in ipairs(gapChains) do totalMissing = totalMissing + #(ch.missingSteps or {}) end
            lines[#lines + 1] = string.format(L.GUIDED_STEP_CATCHUP, #gapChains, totalMissing)
        end
        if planTitle ~= L.TIP_NO_PLAN then
            lines[#lines + 1] = string.format(L.GUIDED_STEP_PLAN, planTitle)
        end
        if wpTitle ~= L.TIP_NO_WP then
            lines[#lines + 1] = string.format(L.GUIDED_STEP_WP, wpTitle)
        end
        if #lines == 0 then
            lines[#lines + 1] = L.GUIDED_NOTHING
        end
    end

    return {
        syncedCount = syncedCount,
        totalCount = math.max(1, #order),
        gapCount = #gapChains,
        shareableCount = shareableCount,
        divergedCount = divergedCount,
        hasCatchUp = hasCatchUp,
        planScopeActive = diff and diff.planScopeActive == true or false,
        ctaLabel = ctaLabel,
        lines = lines,
        gapChains = gapChains,
    }
end

local function CollectPlanAndStops(entries)
    local qIDs, qSeen = {}, {}
    local stops, sSeen = {}, {}
    local function AddQ(id)
        if id and id > 0 and not qSeen[id] then
            qSeen[id] = true
            qIDs[#qIDs + 1] = id
        end
    end
    local function AddStop(st, stepTitle)
        if not st or #stops >= 8 then return end
        if not sSeen[st.questID] then
            sSeen[st.questID] = true
            local label = "Pick up: " .. tostring(stepTitle or st.title or ("Quest " .. tostring(st.questID)))
            if st.giver and st.giver ~= "" then
                label = label .. " (" .. st.giver .. ")"
            end
            stops[#stops + 1] = {
                questID = st.questID,
                mapID = st.mapID,
                x = st.x,
                y = st.y,
                title = label,
            }
        end
    end
    for _, ch in ipairs(entries) do
        for _, ms in ipairs(ch.missingSteps or {}) do
            AddQ(ms.questID)
            AddStop(ms.starter, ms.title)
        end
        AddQ(ch.targetQuestID)
    end
    return qIDs, stops
end

function ChainService:SyncCatchUpPlan(entryOrNil)
    local list = entryOrNil and { entryOrNil } or self:Analyze(false)
    if #list == 0 then
        ns.Logger:Warn(ns.L.CHAT_CHAIN_NONE)
        return false
    end

    local qIDs, stops = CollectPlanAndStops(list)
    local title = entryOrNil and entryOrNil.chainTitle or "Party Pre-Quests"
    local catchCap = ns.ProviderRegistry:GetCapability("catchup")
    if catchCap and type(catchCap.ApplyFocus) == "function" then
        local ok, err = catchCap:ApplyFocus(qIDs, title)
        if not ok then
            if err == "combat" then
                ns.Scheduler:RunOutOfCombat("catchup", title, function()
                    ChainService:SyncCatchUpPlan(entryOrNil)
                end)
                return false
            end
            ns.Logger:Warn(string.format(ns.L.CHAT_SYNC_PLAN_FAILED, tostring(err)))
            return false
        end
    end

    local wpCap = ns.ProviderRegistry:GetCapability("waypoint")
    if #stops > 0 and wpCap and type(wpCap.ApplyQueue) == "function" then
        wpCap:ApplyQueue(stops, title)
    end

    if ns.Platform.Group:IsInParty() and (ns.SessionService and ns.SessionService:IsEffectiveSyncLeader() or ns.Platform.Group:IsLeader()) then
        ns.SyncService:PushPlan(false, true)
        if #stops > 0 then
            ns.SyncService:PushWaypointQueue(stops, title, false, true)
        end
        ns.Logger:Info(string.format(ns.L.CHAT_CHAIN_SENT, title, #stops), false)
    else
        ns.Logger:Info(string.format(ns.L.CHAT_CHAIN_LOCAL, title, #stops), false)
    end
    self:RefreshAnalysis()
    return true
end

function ChainService:SyncPreQuestWaypoints(entryOrNil)
    local list = entryOrNil and { entryOrNil } or self:Analyze(false)
    if #list == 0 then
        ns.Logger:Warn(ns.L.CHAT_CHAIN_NONE)
        return false
    end
    local _, stops = CollectPlanAndStops(list)
    if #stops == 0 then
        ns.Logger:Warn(ns.L.CHAT_CHAIN_NO_WP)
        return false
    end
    local title = entryOrNil and entryOrNil.chainTitle or "Party Pre-Quests"
    local wpCap = ns.ProviderRegistry:GetCapability("waypoint")
    if wpCap and type(wpCap.ApplyQueue) == "function" then
        wpCap:ApplyQueue(stops, title)
    end
    if ns.Platform.Group:IsInParty() and (ns.SessionService and ns.SessionService:IsEffectiveSyncLeader() or ns.Platform.Group:IsLeader()) then
        ns.SyncService:PushWaypointQueue(stops, title, false, true)
    end
    ns.Logger:Info(string.format(ns.L.CHAT_CHAIN_WP_SENT, #stops, title), false)
    return true
end

function ChainService:EndCatchUpAndSync()
    local catchCap = ns.ProviderRegistry:GetCapability("catchup")
    if not catchCap or type(catchCap.EndFocus) ~= "function" then
        return false
    end
    local ok = catchCap:EndFocus()
    if not ok then
        return false
    end
    ns.Logger:Info(ns.L.CHAT_CHAIN_ENDED, false)
    if ns.Platform.Group:IsInParty() and (ns.SessionService and ns.SessionService:IsEffectiveSyncLeader() or ns.Platform.Group:IsLeader()) then
        ns.Platform.Time:After(0.3, function()
            ns.SyncService:PushAll(false)
        end)
    end
    self:RefreshAnalysis()
    return true
end

function ChainService:ExecuteGuidedSync()
    local sum = self:GetGuidedSummary()
    local isEffLead = (ns.SessionService and ns.SessionService:IsEffectiveSyncLeader()) or ns.Platform.Group:IsLeader()
    if not (ns.Platform.Group:IsInParty()) then
        return ns.SyncService:RunLoopbackTest()
    end
    if sum.hasCatchUp and isEffLead then
        return self:EndCatchUpAndSync()
    end
    if not isEffLead then
        if ns.SessionService and ns.SessionService:IsWowLeaderWithoutAddon() and ns.SessionService:CanOfferSyncLead() then
            return ns.SessionService:OfferSyncLead()
        end
        return ns.SyncService:RequestSync(false)
    end
    if sum.shareableCount > 0 then
        ns.QuestDiffService:ShareAllPushable()
    end
    if #sum.gapChains > 0 then
        self:SyncCatchUpPlan(nil)
    else
        ns.SyncService:PushAll(false)
    end
    self:RefreshAnalysis()
    return true
end

function ChainService:RefreshAnalysis(opts)
    local pstop = rawget(_G, "debugprofilestop")
    local t0 = (type(pstop) == "function") and pstop() or nil

    local ui = ns.Store and ns.Store:Get("ui") or nil
    local hubOpen = (ui and ui.hubOpen == true) or false
    local includeStarters = (opts and opts.includeStarters ~= nil) and opts.includeStarters or hubOpen

    local allChains = self:Analyze(true, {
        includeStarters = includeStarters,
        missingStartersOnly = not hubOpen,
    })
    local gapChains = {}
    local byQuest = {}
    for i = 1, #allChains do
        local ch = allChains[i]
        local isGap = (ch.mode ~= "aligned")
        if isGap then
            gapChains[#gapChains + 1] = ch
        end
        if ch.targetQuestID and (isGap or not byQuest[ch.targetQuestID]) then
            byQuest[ch.targetQuestID] = ch
        end
        for _, qid in ipairs(ch.orderedQuests or {}) do
            if isGap or not byQuest[qid] then
                byQuest[qid] = ch
            end
        end
    end
    self.chainByQuest = byQuest
    self.dirty = false
    self.hydratedStarters = includeStarters

    local diff = ns.QuestDiffService:ComputeDiff()
    ns.Store:Patch("analysis", {
        allChains = allChains,
        chains = gapChains,
        guided = self:GetGuidedSummary(gapChains, diff),
        analyzedAt = Now(),
    })

    if t0 then
        local elapsed = pstop() - t0
        local ps = self.perfStats
        ps.runs = (ps.runs or 0) + 1
        ps.lastMs = elapsed
        ps.totalMs = (ps.totalMs or 0) + elapsed
    end
end

function ChainService:ScheduleRefresh(delay)
    local ui = ns.Store and ns.Store:Get("ui") or nil
    local hubOpen = (ui and ui.hubOpen == true) or false
    if not hubOpen then
        self.dirty = true
    end
    local wait = hubOpen and (delay or 0.5) or math.max(delay or 0.5, 2.0)
    if ns.Scheduler then
        ns.Scheduler:Debounce("chain_analyze", wait, function()
            ChainService:RefreshAnalysis()
        end)
    else
        self:RefreshAnalysis()
    end
end

function ChainService:OnInit()
    -- Wired in OnWake
end

function ChainService:OnWake()
    local prefs = ns.Store and ns.Store:Get("prefs") or {}
    self.lastScopePref = (prefs.scopeToActivePlan == true)

    ns.Router:RegisterHandler("CHAIN_QUERY", self, function(sender, data)
        if ns.Platform.Group:IsSelf(sender) then return end
        local completed = {}
        local chainCap = ns.ProviderRegistry:GetCapability("chains")
        for _, qid in ipairs(data.ids or {}) do
            local done = (chainCap and type(chainCap.IsQuestCompleted) == "function")
                and chainCap:IsQuestCompleted(qid)
                or ns.Platform.QuestLog:IsCompleted(qid)
            if done then
                completed[#completed + 1] = qid
            end
        end
        ns.Router:Send("CHAIN_REPLY", { ids = completed })
    end)

    ns.Router:RegisterHandler("CHAIN_REPLY", self, function(sender, data)
        if ns.Platform.Group:IsSelf(sender) then return end
        local key = ShortName(sender)
        local set = ChainService.remoteCompleted[key] or {}
        for _, qid in ipairs(data.ids or {}) do
            set[qid] = true
        end
        ChainService.remoteCompleted[key] = set
        ChainService:ScheduleRefresh(0.5)
    end)

    ns.EventBus:Subscribe("PROVIDER_CHAINS_READY", self, function()
        ChainService:ScheduleRefresh(0.5)
    end)

    ns.EventBus:Subscribe("PROVIDER_QUEST_CHANGED", self, function()
        ChainService:ScheduleRefresh(0.8)
    end)

    ns.EventBus:Subscribe("STORE:session", self, function()
        local ui = ns.Store and ns.Store:Get("ui") or nil
        local analysis = ns.Store and ns.Store:Get("analysis") or nil
        if (ui and ui.hubOpen) or not (analysis and analysis.guided) then
            ChainService:ScheduleRefresh(0.35)
        else
            ChainService.dirty = true
        end
    end)

    ns.EventBus:Subscribe("STORE:prefs", self, function()
        local p = ns.Store and ns.Store:Get("prefs") or {}
        local curScope = (p.scopeToActivePlan == true)
        if curScope ~= ChainService.lastScopePref then
            ChainService.lastScopePref = curScope
            if ns.QuestDiffService and type(ns.QuestDiffService.InvalidatePlanScopeCache) == "function" then
                ns.QuestDiffService:InvalidatePlanScopeCache()
            end
            ChainService:ScheduleRefresh(0.25)
        end
    end)

    local chainCap = ns.ProviderRegistry:GetCapability("chains")
    if chainCap and type(chainCap.EnsureReady) == "function" then
        chainCap:EnsureReady(function()
            ChainService:ScheduleRefresh(0.5)
        end)
    end
    self:RefreshAnalysis()
    ns.Scheduler:Debounce("chain_wake", 1.2, function()
        ChainService:RequestChainStatus(true)
    end)
end

function ChainService:OnSleep()
    ns.Router:UnregisterOwner(self)
    ns.EventBus:UnsubscribeOwner(self)
    ns.Scheduler:Cancel("chain_analyze")
    ns.Scheduler:Cancel("chain_scope")
    ns.Scheduler:Cancel("chain_wake")
    self.remoteCompleted = {}
    self.chainByQuest = {}
    self.dirty = false
    self.hydratedStarters = false
end

ns.Kernel:Register("ChainService", ChainService)
