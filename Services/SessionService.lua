local _, ns = ...

-- Party roster, presence, active plan state, and per-member waypoint tracking.
-- Provider-agnostic: reads local state via ProviderRegistry capabilities only.
local SessionService = {
    deps = { "EventBus", "Store", "Scheduler", "Router", "ProviderRegistry" },
    remoteInfo = {},
    remotePlans = {},
    remoteWaypoints = {},
    remoteAcks = {},
    answeredAt = {},
    externalAddons = {},
    lastLeaderWP = nil,
    tempSyncLeader = nil,
    acceptedTempLeader = nil,
    acceptedBy = {},
    pendingOffer = nil,
    offerSeq = 0,
    lastSessionSig = nil,
    lastLocalSig = nil,
    lastSentPlanSig = nil,
    lastSentWPSig = nil,
}
ns.SessionService = SessionService

local function Now()
    return (ns.Platform and ns.Platform.Time) and ns.Platform.Time:Now() or 0
end

local function ShortName(sender)
    if ns.Platform and ns.Platform.Group then
        return ns.Platform.Group:ShortName(sender) or tostring(sender or "?")
    end
    local s = tostring(sender or "?")
    local trimmed = s:gsub("^%s+", "")
    return trimmed:match("^([^%-%s]+)") or trimmed
end

local function KeyOf(sender)
    local s = ShortName(sender)
    return s and s:lower() or "?"
end

function SessionService:BuildLocalPlanState()
    local planCap, planProv = ns.ProviderRegistry:GetCapability("plan")
    if not planCap or type(planCap.GetSummary) ~= "function" then
        return {
            provider = "native",
            sig = "none",
            stop = "",
            title = ns.L.TIP_NO_PLAN,
            isCatchUp = false,
        }
    end
    local sum = planCap:GetSummary() or {}
    return {
        provider = (planProv and planProv.id) or sum.provider or "native",
        sig = tostring(sum.sig or "none"),
        stop = tostring(sum.stopText or ""),
        title = tostring(sum.title or ns.L.TIP_NO_PLAN),
        isCatchUp = sum.isFocus == true,
    }
end

function SessionService:BuildLocalWaypoint()
    local wpCap = ns.ProviderRegistry:GetCapability("waypoint")
    if not wpCap or type(wpCap.Capture) ~= "function" then
        return nil
    end
    local wp = wpCap:Capture()
    if wp and (wp.mapID or 0) > 0 then
        return wp
    end
    return nil
end

function SessionService:ComputeSyncStatus(member, leaderPlan)
    if member.isTempLeader then
        return "synced", ns.L.STATUS_TEMP_LEADER
    end
    if member.isSyncLeader or member.isLeader then
        return "synced", ns.L.STATUS_LEADER_SYNCED
    end
    if not member.isSelf and not member.hasAddon then
        if member.externalAddon == "questie" then
            return "fallback", ns.L.STATUS_QUESTIE_ONLY
        elseif member.externalAddon == "queston" then
            return "fallback", ns.L.STATUS_QUESTON_ONLY
        end
        return "unknown", ns.L.STATUS_NO_ADDON
    end
    local planProv = member.plan and member.plan.provider or (member.provider or "native")
    if planProv == "native" then
        return "fallback", ns.L.STATUS_FALLBACK
    end
    if member.ackStatus == "ok" and leaderPlan and member.plan and member.plan.sig == leaderPlan.sig then
        return "synced", ns.L.STATUS_SYNCED_ACK
    end
    if leaderPlan and leaderPlan.sig ~= "none" and member.plan and member.plan.sig ~= "none" then
        if member.plan.sig == leaderPlan.sig then
            return "synced", ns.L.STATUS_SYNCED
        else
            return "diverged", ns.L.STATUS_DIVERGED
        end
    end
    return "unknown", ns.L.STATUS_UNKNOWN
end

function SessionService:HasAddonPeer()
    local G = ns.Platform and ns.Platform.Group
    if not G or not G:IsInParty() then
        return false
    end
    for _, u in ipairs(G:GetPartyUnits()) do
        local lk = KeyOf(u.name)
        if self.remoteInfo[lk] or self.remotePlans[lk] or self.remoteWaypoints[lk] then
            return true
        end
    end
    return false
end

function SessionService:IsWowLeaderWithoutAddon()
    local G = ns.Platform and ns.Platform.Group
    if not G or not G:IsInParty() or G:IsLeader() then
        return false
    end
    for _, u in ipairs(G:GetPartyUnits()) do
        if u.isLeader then
            local lk = KeyOf(u.name)
            return not (self.remoteInfo[lk] or self.remotePlans[lk] or self.remoteWaypoints[lk])
        end
    end
    return false
end

function SessionService:IsTempSyncLeader()
    local G = ns.Platform and ns.Platform.Group
    if not G or not G:IsInParty() or G:IsLeader() then
        return false
    end
    return self.tempSyncLeader ~= nil and G:IsSelf(self.tempSyncLeader)
end

function SessionService:IsEffectiveSyncLeader()
    local G = ns.Platform and ns.Platform.Group
    if not G or not G:IsInParty() then
        return false
    end
    return G:IsLeader() or self:IsTempSyncLeader()
end

function SessionService:CanOfferSyncLead()
    local G = ns.Platform and ns.Platform.Group
    if not G or not G:IsInParty() or G:IsLeader() or self:IsTempSyncLeader() then
        return false
    end
    return self:HasAddonPeer()
end

function SessionService:IsSenderSyncLeader(sender, allowSelf)
    local G = ns.Platform and ns.Platform.Group
    if G and type(G.IsSenderLeader) == "function" and G:IsSenderLeader(sender, allowSelf) then
        return true
    end
    if self.acceptedTempLeader ~= nil and KeyOf(sender) == self.acceptedTempLeader then
        return true
    end
    return false
end

function SessionService:GetEffectiveLeaderKey(members, wowLeaderKey, myName)
    if self:IsTempSyncLeader() then
        return myName
    end
    if self.acceptedTempLeader and type(members) == "table" then
        for key in pairs(members) do
            if KeyOf(key) == self.acceptedTempLeader then
                return key
            end
        end
    end
    return wowLeaderKey or myName
end

function SessionService:OfferSyncLead()
    local G = ns.Platform and ns.Platform.Group
    if not G or not G:IsInParty() then
        ns.Logger:Warn(ns.L.CHAT_NOT_IN_PARTY)
        return false
    end
    if G:IsLeader() then
        return false
    end
    if not self:HasAddonPeer() then
        ns.Logger:Warn(ns.L.CHAT_LEAD_NO_PEERS)
        return false
    end
    self.offerSeq = (self.offerSeq or 0) + 1
    local ok = ns.Router:Send("LEAD_OFFER", { seq = self.offerSeq, reason = "temp_lead" })
    if ok then
        ns.Logger:Info(ns.L.CHAT_LEAD_OFFER_SENT, false)
    end
    return ok
end

function SessionService:AcceptSyncLead()
    if not self.pendingOffer then
        ns.Logger:Info(ns.L.CHAT_LEAD_NO_PENDING, false)
        return false
    end
    local offer = self.pendingOffer
    self.pendingOffer = nil
    self.acceptedTempLeader = offer.fromKey
    self.tempSyncLeader = offer.from
    ns.Router:Send("LEAD_ACCEPT", { leader = offer.from, accepted = true })
    ns.Logger:Info(string.format(ns.L.CHAT_LEAD_ACCEPTED_SELF, offer.from), false)
    self:RebuildSession()
    return true
end

function SessionService:DeclineSyncLead()
    if not self.pendingOffer then
        ns.Logger:Info(ns.L.CHAT_LEAD_NO_PENDING, false)
        return false
    end
    local offer = self.pendingOffer
    self.pendingOffer = nil
    ns.Router:Send("LEAD_ACCEPT", { leader = offer.from, accepted = false })
    ns.Logger:Info(string.format(ns.L.CHAT_LEAD_DECLINED_SELF, offer.from), false)
    self:RebuildSession()
    return true
end

function SessionService:ReleaseSyncLead()
    if self:IsTempSyncLeader() then
        self.tempSyncLeader = nil
        self.acceptedBy = {}
        ns.Router:Send("LEAD_RELEASE", {})
        ns.Logger:Info(ns.L.CHAT_LEAD_RELEASED, false)
        self:RebuildSession()
        return true
    end
    if self.acceptedTempLeader ~= nil then
        self.acceptedTempLeader = nil
        self.tempSyncLeader = nil
        ns.Logger:Info(ns.L.CHAT_LEAD_RELEASED, false)
        self:RebuildSession()
        return true
    end
    return false
end

function SessionService:RebuildSession()
    local G = ns.Platform and ns.Platform.Group
    local inParty = G and G:IsInParty() or false
    local isWowLeader = G and G:IsLeader() or false
    local channel = G and G:GetChannel() or nil
    local myName = (G and G:PlayerName()) or ns.L.YOU
    local myClass = G and G:GetUnitClass("player") or nil

    if not inParty or isWowLeader then
        self.tempSyncLeader = nil
        self.acceptedTempLeader = nil
        self.acceptedBy = {}
        self.pendingOffer = nil
    end

    local localPlan = self:BuildLocalPlanState()
    local localWP = self:BuildLocalWaypoint()
    local provSummary = ns.ProviderRegistry:GetSummary()

    local members = {}
    local order = {}
    local partyKeys = {}
    local wowLeaderKey = isWowLeader and myName or nil

    local meRecord = {
        key = myName,
        unit = "player",
        name = myName,
        classToken = myClass,
        isSelf = true,
        isLeader = isWowLeader or (not inParty),
        hasAddon = true,
        version = ns.Platform and ns.Platform.AddOns and ns.Platform.AddOns:GetVersion(ns.addonName or "PartySync") or "1.0.0",
        provider = (provSummary.byCap and provSummary.byCap.plan) or "native",
        providerName = provSummary.primaryName or "Native Fallback",
        plan = localPlan,
        waypoint = localWP,
        ackStatus = nil,
    }
    members[myName] = meRecord
    order[#order + 1] = myName

    if inParty and G then
        for _, u in ipairs(G:GetPartyUnits()) do
            local key = u.name
            local lk = KeyOf(u.name)
            partyKeys[lk] = true
            if u.isLeader then
                wowLeaderKey = key
            end
            local info = self.remoteInfo[lk]
            local rPlan = self.remotePlans[lk]
            local rWP = self.remoteWaypoints[lk]
            local hasAddon = info ~= nil or rPlan ~= nil or rWP ~= nil
            local extAddon = self.externalAddons[lk]
            local provId = (info and info.planProvider) or (rPlan and rPlan.provider) or extAddon or "native"
            local provName
            if not hasAddon and extAddon == "questie" then
                provName = "Questie (no PartySync)"
            elseif not hasAddon and extAddon == "queston" then
                provName = "Queston (no PartySync)"
            elseif provId == "queston" then
                provName = "Queston Forever"
            elseif provId == "questie" then
                provName = "Questie"
            elseif provId == "native" then
                provName = "Native Fallback"
            else
                provName = provId
            end

            members[key] = {
                key = key,
                unit = u.unit,
                name = u.name,
                classToken = u.classToken,
                className = u.className,
                isSelf = false,
                isLeader = u.isLeader,
                hasAddon = hasAddon,
                externalAddon = extAddon,
                version = info and info.ver or nil,
                caps = info and info.caps or "",
                provider = provId,
                providerName = provName,
                plan = rPlan or { provider = provId, sig = "none", stop = "", title = ns.L.TIP_NO_PLAN, isCatchUp = false },
                waypoint = rWP,
                ackStatus = self.remoteAcks[lk],
            }
            order[#order + 1] = key
        end
    end

    -- Clear stale temp leader / offer if that teammate left the party
    if self.tempSyncLeader and G and not G:IsSelf(self.tempSyncLeader) then
        if not partyKeys[KeyOf(self.tempSyncLeader)] then
            self.tempSyncLeader = nil
            self.acceptedTempLeader = nil
        end
    end
    if self.pendingOffer and not partyKeys[self.pendingOffer.fromKey] then
        self.pendingOffer = nil
    end

    local effectiveLeaderKey = self:GetEffectiveLeaderKey(members, wowLeaderKey, myName)
    local leaderRec = effectiveLeaderKey and members[effectiveLeaderKey] or meRecord
    local leaderPlan = leaderRec and leaderRec.plan or localPlan

    for i = 1, #order do
        local m = members[order[i]]
        m.isSyncLeader = (m.key == effectiveLeaderKey)
        m.isTempLeader = (self.tempSyncLeader ~= nil and KeyOf(m.key) == KeyOf(self.tempSyncLeader))
        local st, lbl = self:ComputeSyncStatus(m, leaderPlan)
        m.syncStatus = st
        m.statusLabel = lbl
    end

    local wpSigLocal = localWP
        and string.format("%d:%d:%.3f:%.3f:%s", localWP.questID or 0, localWP.mapID or 0, localWP.x or 0, localWP.y or 0, tostring(localWP.title or ""))
        or "none"
    local localSig = string.format("%s|%s|%s|%s|%s|%s",
        tostring(localPlan.provider),
        tostring(localPlan.sig),
        tostring(localPlan.stop),
        tostring(localPlan.title),
        localPlan.isCatchUp and "1" or "0",
        wpSigLocal)
    local localQuiet = (localSig == self.lastLocalSig)
    self.lastLocalSig = localSig

    ns.Store:Patch("localState", {
        plan = localPlan,
        waypoint = localWP,
    }, localQuiet)

    local mParts = {}
    for i = 1, #order do
        local m = members[order[i]]
        if m then
            local mwp = m.waypoint
            local mp = m.plan
            mParts[#mParts + 1] = string.format("%s:%s:%s:%s:%s:%s:%s:%d:%.3f:%.3f:%s:%s:%s",
                tostring(m.key),
                m.hasAddon and "1" or "0",
                tostring(m.externalAddon or ""),
                tostring(m.provider or ""),
                tostring(m.syncStatus or ""),
                tostring(mp and mp.sig or ""),
                tostring(mp and mp.stop or ""),
                mwp and (mwp.mapID or 0) or 0,
                mwp and (mwp.x or 0) or 0,
                mwp and (mwp.y or 0) or 0,
                tostring(m.ackStatus or ""),
                m.isSyncLeader and "1" or "0",
                m.isTempLeader and "1" or "0")
        end
    end
    local sessSig = string.format("%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s",
        inParty and "1" or "0",
        self:IsEffectiveSyncLeader() and "1" or "0",
        isWowLeader and "1" or "0",
        self:IsTempSyncLeader() and "1" or "0",
        tostring(self.tempSyncLeader or ""),
        tostring(self.acceptedTempLeader or ""),
        self:CanOfferSyncLead() and "1" or "0",
        self:IsWowLeaderWithoutAddon() and "1" or "0",
        self.pendingOffer and (tostring(self.pendingOffer.fromKey) .. ":" .. tostring(self.pendingOffer.seq)) or "",
        tostring(channel or ""),
        tostring(effectiveLeaderKey or ""),
        table.concat(mParts, ";"))
    local sessQuiet = (sessSig == self.lastSessionSig)
    self.lastSessionSig = sessSig

    ns.Store:Patch("session", {
        active = ns.Kernel:IsActive(),
        inParty = inParty,
        isLeader = self:IsEffectiveSyncLeader(),
        isWowLeader = isWowLeader,
        isTempLeader = self:IsTempSyncLeader(),
        tempSyncLeader = self.tempSyncLeader,
        acceptedTempLeader = self.acceptedTempLeader,
        canOfferLead = self:CanOfferSyncLead(),
        wowLeaderNoAddon = self:IsWowLeaderWithoutAddon(),
        pendingOffer = self.pendingOffer,
        channel = channel,
        leaderKey = effectiveLeaderKey,
        members = members,
        memberOrder = order,
    }, sessQuiet)
end

function SessionService:BroadcastHello()
    if not (ns.Platform and ns.Platform.Group and ns.Platform.Group:IsInParty()) then
        return
    end
    local plan = self:BuildLocalPlanState()
    local ver = ns.Platform.AddOns:GetVersion(ns.addonName or "PartySync")
    ns.Router:Send("HELLO", {
        ver = ver,
        caps = ns.ProviderRegistry:GetCapabilitiesMask(),
        planProvider = plan.provider,
        planSig = plan.sig,
    })
end

function SessionService:BroadcastPresence(includeWP, force)
    if not (ns.Platform and ns.Platform.Group and ns.Platform.Group:IsInParty()) then
        return
    end
    local plan = self:BuildLocalPlanState()
    local planSig = string.format("%s|%s|%s|%s|%s",
        tostring(plan.provider), tostring(plan.sig), tostring(plan.stop), tostring(plan.title), plan.isCatchUp and "1" or "0")
    if force or planSig ~= self.lastSentPlanSig then
        self.lastSentPlanSig = planSig
        ns.Router:Send("PLAN_STATE", plan)
    end
    if includeWP ~= false then
        local wp = self:BuildLocalWaypoint()
        local wpPayload = wp or { questID = 0, mapID = 0, x = 0, y = 0, title = "" }
        local wpSig = string.format("%d:%d:%.3f:%.3f:%s",
            wpPayload.questID or 0, wpPayload.mapID or 0, wpPayload.x or 0, wpPayload.y or 0, tostring(wpPayload.title or ""))
        if force or wpSig ~= self.lastSentWPSig then
            self.lastSentWPSig = wpSig
            ns.Router:Send("MEMBER_WP", wpPayload)
        end
    end
end

function SessionService:HasMissingPeers()
    local G = ns.Platform and ns.Platform.Group
    if not G or not G:IsInParty() then
        return false
    end
    for _, u in ipairs(G:GetPartyUnits()) do
        local lk = KeyOf(u.name)
        if not self.remoteInfo[lk] and not self.remotePlans[lk] and not self.remoteWaypoints[lk] then
            return true
        end
    end
    return false
end

function SessionService:SendStaggeredPresence(includeWP, baseDelay)
    if not (ns.Platform and ns.Platform.Group and ns.Platform.Group:IsInParty()) then
        return
    end
    local d0 = tonumber(baseDelay) or 0
    local function Later(delay, fn)
        if delay <= 0 or not (ns.Platform and ns.Platform.Time) then
            fn()
        else
            ns.Platform.Time:After(delay, fn)
        end
    end
    Later(d0, function()
        SessionService:BroadcastHello()
    end)
    Later(d0 + 0.15, function()
        if not (ns.Platform and ns.Platform.Group and ns.Platform.Group:IsInParty()) then return end
        local plan = SessionService:BuildLocalPlanState()
        ns.Router:Send("PLAN_STATE", plan)
    end)
    if includeWP ~= false then
        Later(d0 + 0.30, function()
            if not (ns.Platform and ns.Platform.Group and ns.Platform.Group:IsInParty()) then return end
            local wp = SessionService:BuildLocalWaypoint()
            ns.Router:Send("MEMBER_WP", wp or { questID = 0, mapID = 0, x = 0, y = 0, title = "" })
        end)
    end
end

function SessionService:PingParty()
    if not (ns.Platform and ns.Platform.Group and ns.Platform.Group:IsInParty()) then
        return false
    end
    self:RequestPartyHello()
    self:SendStaggeredPresence(true, 0.20)
    return true
end

function SessionService:ScheduleRetry()
    if not ns.Scheduler then
        return
    end
    ns.Scheduler:Debounce("session_hello_retry", 10.0, function()
        if not (ns.Kernel:IsActive() and ns.Platform and ns.Platform.Group and ns.Platform.Group:IsInParty()) then
            return
        end
        if not SessionService:HasMissingPeers() then
            return
        end
        SessionService:RequestPartyHello()
        if ns.Platform and ns.Platform.Time then
            ns.Platform.Time:After(0.20, function()
                SessionService:BroadcastHello()
            end)
        else
            SessionService:BroadcastHello()
        end
        SessionService:ScheduleRetry()
    end)
end

function SessionService:RequestPartyHello()
    if ns.Platform and ns.Platform.Group and ns.Platform.Group:IsInParty() then
        ns.Router:Send("HELLO_REQ", {})
    end
end

function SessionService:SetMemberAck(sender, status)
    local lk = KeyOf(sender)
    self.remoteAcks[lk] = status
    self:RebuildSession()
end

function SessionService:GetMemberWaypoint(memberKey)
    local sess = ns.Store:Get("session")
    local rec = sess and sess.members and sess.members[memberKey] or nil
    if rec and rec.waypoint and (rec.waypoint.mapID or 0) > 0 then
        return rec.waypoint, rec
    end
    return nil, rec
end

function SessionService:GetLeaderWaypoint()
    local sess = ns.Store:Get("session")
    local lKey = sess and sess.leaderKey
    if lKey then
        local wp, rec = self:GetMemberWaypoint(lKey)
        if wp then
            return wp, rec
        end
    end
    if self.lastLeaderWP and (self.lastLeaderWP.mapID or 0) > 0 then
        return self.lastLeaderWP, nil
    end
    return self:BuildLocalWaypoint(), nil
end

function SessionService:SetLastLeaderWaypoint(wp)
    self.lastLeaderWP = wp
end

function SessionService:OnInit()
    -- Handlers wired in OnWake so solo dormancy stays clean
end

function SessionService:OnWake()
    local bus = ns.EventBus
    local sched = ns.Scheduler

    local function MarkAndMaybeReply(sender, isReq)
        local lk = KeyOf(sender)
        local wasKnown = (SessionService.remoteInfo[lk] ~= nil
            or SessionService.remotePlans[lk] ~= nil
            or SessionService.remoteWaypoints[lk] ~= nil)
        local now = Now()
        local lastReply = SessionService.answeredAt[lk] or -999
        if isReq then
            if (now - lastReply) >= 4.0 then
                SessionService.answeredAt[lk] = now
                SessionService:SendStaggeredPresence(true, 0.20)
            end
        elseif not wasKnown and (now - lastReply) >= 4.0 then
            SessionService.answeredAt[lk] = now
            SessionService:SendStaggeredPresence(true, 0.25)
        end
    end

    ns.Router:RegisterHandler("HELLO_REQ", self, function(sender)
        if ns.Platform.Group:IsSelf(sender) then return end
        MarkAndMaybeReply(sender, true)
    end)

    ns.Router:RegisterHandler("HELLO", self, function(sender, data)
        if ns.Platform.Group:IsSelf(sender) then return end
        local lk = KeyOf(sender)
        MarkAndMaybeReply(sender, false)
        SessionService.remoteInfo[lk] = {
            ver = data.ver,
            caps = data.caps,
            planProvider = data.planProvider,
            planSig = data.planSig,
            seenAt = Now(),
        }
        SessionService:RebuildSession()
    end)

    ns.Router:RegisterHandler("PLAN_STATE", self, function(sender, data)
        if ns.Platform.Group:IsSelf(sender) then return end
        local lk = KeyOf(sender)
        MarkAndMaybeReply(sender, false)
        SessionService.remotePlans[lk] = data
        SessionService:RebuildSession()
    end)

    ns.Router:RegisterHandler("MEMBER_WP", self, function(sender, data)
        if ns.Platform.Group:IsSelf(sender) then return end
        local lk = KeyOf(sender)
        MarkAndMaybeReply(sender, false)
        if (data.mapID or 0) > 0 then
            SessionService.remoteWaypoints[lk] = data
        else
            SessionService.remoteWaypoints[lk] = nil
        end
        SessionService:RebuildSession()
    end)

    ns.Router:RegisterHandler("LEAD_OFFER", self, function(sender, data)
        if ns.Platform.Group:IsSelf(sender) then return end
        local from = ShortName(sender)
        local lk = KeyOf(sender)
        SessionService.pendingOffer = {
            from = from,
            fromKey = lk,
            seq = data.seq or 1,
            at = Now(),
        }
        ns.Logger:Info(string.format(ns.L.CHAT_LEAD_OFFER_RECV, from), false)
        SessionService:RebuildSession()
    end)

    ns.Router:RegisterHandler("LEAD_ACCEPT", self, function(sender, data)
        if ns.Platform.Group:IsSelf(sender) then return end
        if not ns.Platform.Group:IsSelf(data.leader) then return end
        local from = ShortName(sender)
        local lk = KeyOf(sender)
        if data.accepted then
            SessionService.tempSyncLeader = ns.Platform.Group:PlayerName()
            SessionService.acceptedBy[lk] = true
            ns.Logger:Info(string.format(ns.L.CHAT_LEAD_ACCEPTED_BY, from), false)
            SessionService:RebuildSession()
        else
            ns.Logger:Info(string.format(ns.L.CHAT_LEAD_DECLINED_BY, from), false)
        end
    end)

    ns.Router:RegisterHandler("LEAD_RELEASE", self, function(sender)
        if ns.Platform.Group:IsSelf(sender) then return end
        local lk = KeyOf(sender)
        local from = ShortName(sender)
        local changed = false
        if SessionService.acceptedTempLeader == lk then
            SessionService.acceptedTempLeader = nil
            SessionService.tempSyncLeader = nil
            changed = true
        end
        if SessionService.pendingOffer and SessionService.pendingOffer.fromKey == lk then
            SessionService.pendingOffer = nil
            changed = true
        end
        if changed then
            ns.Logger:Info(string.format(ns.L.CHAT_LEAD_RELEASED_BY, from), false)
            SessionService:RebuildSession()
        end
    end)

    -- Passive read-only detection of teammates running Questie or Queston without PartySync
    if type(ns.Router.RegisterPassivePrefix) == "function" then
        ns.Router:RegisterPassivePrefix("questie", self, function(sender)
            if ns.Platform.Group:IsSelf(sender) then return end
            local lk = KeyOf(sender)
            if SessionService.externalAddons[lk] ~= "questie" then
                SessionService.externalAddons[lk] = "questie"
                SessionService:RebuildSession()
            end
        end)
        ns.Router:RegisterPassivePrefix("QuestonPQ", self, function(sender)
            if ns.Platform.Group:IsSelf(sender) then return end
            local lk = KeyOf(sender)
            if SessionService.externalAddons[lk] ~= "queston" then
                SessionService.externalAddons[lk] = "queston"
                SessionService:RebuildSession()
            end
        end)
    end

    bus:Subscribe("GROUP_CHANGED", self, function()
        SessionService:RebuildSession()
        sched:Debounce("session_hello", 0.8, function()
            SessionService:PingParty()
            SessionService:ScheduleRetry()
        end)
    end)

    bus:Subscribe("PROVIDER_PLAN_CHANGED", self, function()
        sched:Debounce("session_plan_push", 1.0, function()
            SessionService:RebuildSession()
            SessionService:BroadcastPresence(false)
        end)
    end)

    bus:Subscribe("PROVIDER_WAYPOINT_CHANGED", self, function()
        sched:Debounce("session_wp_push", 1.5, function()
            SessionService:RebuildSession()
            SessionService:BroadcastPresence(true)
        end)
    end)

    self:RebuildSession()
    sched:Debounce("session_wake_hello", 0.5, function()
        SessionService:PingParty()
        SessionService:ScheduleRetry()
    end)
end

function SessionService:OnSleep()
    ns.Router:UnregisterOwner(self)
    if type(ns.Router.UnregisterPassiveOwner) == "function" then
        ns.Router:UnregisterPassiveOwner(self)
    end
    ns.EventBus:UnsubscribeOwner(self)
    ns.Scheduler:Cancel("session_hello")
    ns.Scheduler:Cancel("session_hello_retry")
    ns.Scheduler:Cancel("session_plan_push")
    ns.Scheduler:Cancel("session_wp_push")
    ns.Scheduler:Cancel("session_wake_hello")
    self.remoteInfo = {}
    self.remotePlans = {}
    self.remoteWaypoints = {}
    self.remoteAcks = {}
    self.answeredAt = {}
    self.externalAddons = {}
    self.lastLeaderWP = nil
    self.tempSyncLeader = nil
    self.acceptedTempLeader = nil
    self.acceptedBy = {}
    self.pendingOffer = nil
    self.lastSessionSig = nil
    self.lastLocalSig = nil
    self.lastSentPlanSig = nil
    self.lastSentWPSig = nil
end

ns.Kernel:Register("SessionService", SessionService)
