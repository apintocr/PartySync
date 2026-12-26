local _, ns = ...

-- Party roster, presence, active plan state, and per-member waypoint tracking.
-- Provider-agnostic: reads local state via ProviderRegistry capabilities only.
local SessionService = {
    deps = { "EventBus", "Store", "Scheduler", "Router", "ProviderRegistry" },
    remoteInfo = {},
    remotePlans = {},
    remoteWaypoints = {},
    remoteAcks = {},
    lastLeaderWP = nil,
}
ns.SessionService = SessionService

local function Now()
    return (ns.Platform and ns.Platform.Time) and ns.Platform.Time:Now() or 0
end

local function ShortName(sender)
    if ns.Platform and ns.Platform.Group then
        return ns.Platform.Group:ShortName(sender) or tostring(sender or "?")
    end
    return tostring(sender or "?"):match("^([^%-]+)") or tostring(sender or "?")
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
    if member.isLeader then
        return "synced", ns.L.STATUS_LEADER_SYNCED
    end
    if not member.isSelf and not member.hasAddon then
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

function SessionService:RebuildSession()
    local G = ns.Platform and ns.Platform.Group
    local inParty = G and G:IsInParty() or false
    local isLeader = G and G:IsLeader() or false
    local channel = G and G:GetChannel() or nil
    local myName = (G and G:PlayerName()) or ns.L.YOU
    local myClass = G and G:GetUnitClass("player") or nil

    local localPlan = self:BuildLocalPlanState()
    local localWP = self:BuildLocalWaypoint()
    local provSummary = ns.ProviderRegistry:GetSummary()

    local members = {}
    local order = {}
    local leaderKey = isLeader and myName or nil

    local meRecord = {
        key = myName,
        unit = "player",
        name = myName,
        classToken = myClass,
        isSelf = true,
        isLeader = isLeader or (not inParty),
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
            if u.isLeader then
                leaderKey = key
            end
            local info = self.remoteInfo[key]
            local rPlan = self.remotePlans[key]
            local rWP = self.remoteWaypoints[key]
            local provId = (info and info.planProvider) or (rPlan and rPlan.provider) or "native"
            local provName = (provId == "queston") and "Queston Forever" or ((provId == "native") and "Native Fallback" or provId)

            members[key] = {
                key = key,
                unit = u.unit,
                name = u.name,
                classToken = u.classToken,
                className = u.className,
                isSelf = false,
                isLeader = u.isLeader,
                hasAddon = info ~= nil or rPlan ~= nil or rWP ~= nil,
                version = info and info.ver or nil,
                caps = info and info.caps or "",
                provider = provId,
                providerName = provName,
                plan = rPlan or { provider = provId, sig = "none", stop = "", title = ns.L.TIP_NO_PLAN, isCatchUp = false },
                waypoint = rWP,
                ackStatus = self.remoteAcks[key],
            }
            order[#order + 1] = key
        end
    end

    local leaderRec = leaderKey and members[leaderKey] or meRecord
    local leaderPlan = leaderRec and leaderRec.plan or localPlan

    for i = 1, #order do
        local m = members[order[i]]
        local st, lbl = self:ComputeSyncStatus(m, leaderPlan)
        m.syncStatus = st
        m.statusLabel = lbl
    end

    ns.Store:Patch("localState", {
        plan = localPlan,
        waypoint = localWP,
    })

    ns.Store:Patch("session", {
        active = ns.Kernel:IsActive(),
        inParty = inParty,
        isLeader = isLeader,
        channel = channel,
        leaderKey = leaderKey or myName,
        members = members,
        memberOrder = order,
    })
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

function SessionService:BroadcastPresence(includeWP)
    if not (ns.Platform and ns.Platform.Group and ns.Platform.Group:IsInParty()) then
        return
    end
    local plan = self:BuildLocalPlanState()
    ns.Router:Send("PLAN_STATE", plan)
    if includeWP ~= false then
        local wp = self:BuildLocalWaypoint()
        ns.Router:Send("MEMBER_WP", wp or { questID = 0, mapID = 0, x = 0, y = 0, title = "" })
    end
end

function SessionService:RequestPartyHello()
    if ns.Platform and ns.Platform.Group and ns.Platform.Group:IsInParty() then
        ns.Router:Send("HELLO_REQ", {})
    end
end

function SessionService:SetMemberAck(sender, status)
    local key = ShortName(sender)
    self.remoteAcks[key] = status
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

    ns.Router:RegisterHandler("HELLO_REQ", self, function(sender)
        if ns.Platform.Group:IsSelf(sender) then return end
        SessionService:BroadcastHello()
        SessionService:BroadcastPresence(true)
    end)

    ns.Router:RegisterHandler("HELLO", self, function(sender, data)
        if ns.Platform.Group:IsSelf(sender) then return end
        local key = ShortName(sender)
        SessionService.remoteInfo[key] = {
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
        local key = ShortName(sender)
        SessionService.remotePlans[key] = data
        SessionService:RebuildSession()
    end)

    ns.Router:RegisterHandler("MEMBER_WP", self, function(sender, data)
        if ns.Platform.Group:IsSelf(sender) then return end
        local key = ShortName(sender)
        if (data.mapID or 0) > 0 then
            SessionService.remoteWaypoints[key] = data
        else
            SessionService.remoteWaypoints[key] = nil
        end
        SessionService:RebuildSession()
    end)

    bus:Subscribe("GROUP_CHANGED", self, function()
        SessionService:RebuildSession()
        sched:Debounce("session_hello", 0.8, function()
            SessionService:BroadcastHello()
            SessionService:BroadcastPresence(true)
        end)
    end)

    bus:Subscribe("PROVIDER_PLAN_CHANGED", self, function()
        sched:Debounce("session_plan_push", 0.5, function()
            SessionService:RebuildSession()
            SessionService:BroadcastPresence(false)
        end)
    end)

    bus:Subscribe("PROVIDER_WAYPOINT_CHANGED", self, function()
        sched:Debounce("session_wp_push", 0.5, function()
            SessionService:RebuildSession()
            SessionService:BroadcastPresence(true)
        end)
    end)

    self:RebuildSession()
    sched:Debounce("session_wake_hello", 0.5, function()
        SessionService:RequestPartyHello()
        SessionService:BroadcastHello()
        SessionService:BroadcastPresence(true)
    end)
end

function SessionService:OnSleep()
    ns.Router:UnregisterOwner(self)
    ns.EventBus:UnsubscribeOwner(self)
    ns.Scheduler:Cancel("session_hello")
    ns.Scheduler:Cancel("session_plan_push")
    ns.Scheduler:Cancel("session_wp_push")
    ns.Scheduler:Cancel("session_wake_hello")
    self.remoteInfo = {}
    self.remotePlans = {}
    self.remoteWaypoints = {}
    self.remoteAcks = {}
    self.lastLeaderWP = nil
end

ns.Kernel:Register("SessionService", SessionService)
