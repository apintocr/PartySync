local _, ns = ...

-- Leader-to-member Plan & Waypoint sync engine with ACK tracking & Solo Loopback Test.
local SyncService = {
    deps = { "EventBus", "Store", "Scheduler", "Router", "ProviderRegistry", "SessionService" },
    seq = 0,
    lastSummary = nil,
}
ns.SyncService = SyncService

local function NextSeq()
    SyncService.seq = SyncService.seq + 1
    return SyncService.seq
end

local function Prefs()
    return ns.Store:Get("prefs") or {}
end

local function IsEffectiveLeader()
    if ns.SessionService and type(ns.SessionService.IsEffectiveSyncLeader) == "function" then
        return ns.SessionService:IsEffectiveSyncLeader()
    end
    return ns.Platform and ns.Platform.Group and ns.Platform.Group:IsLeader() or false
end

local function IsAuthorizedLeader(sender)
    if ns.SessionService and type(ns.SessionService.IsSenderSyncLeader) == "function" then
        return ns.SessionService:IsSenderSyncLeader(sender, false)
    end
    return ns.Platform and ns.Platform.Group and type(ns.Platform.Group.IsSenderLeader) == "function"
        and ns.Platform.Group:IsSenderLeader(sender, false) or false
end

function SyncService:PushPlan(loopback, quiet)
    local planCap, planProv = ns.ProviderRegistry:GetCapability("plan")
    if not planCap or type(planCap.Capture) ~= "function" then
        if not quiet then ns.Logger:Warn(ns.L.CHAT_NO_PLAN) end
        return false, "no_plan_provider"
    end
    local captured, capErr = planCap:Capture()
    if not captured or not captured.code then
        if not quiet then ns.Logger:Warn(ns.L.CHAT_NO_PLAN) end
        return false, capErr or "no_active_plan"
    end

    local seq = NextSeq()
    local ok, err = ns.Router:Send("SYNC_PLAN", {
        seq = seq,
        provider = (planProv and planProv.id) or captured.provider or "queston",
        format = captured.format or "qr1",
        fallbackTitle = captured.name or "Plan",
        code = captured.code,
    }, { loopback = loopback == true })

    if not ok then
        if not quiet then ns.Logger:Warn(tostring(err)) end
        return false, err
    end
    self.lastSummary = "Plan: " .. tostring(captured.name or "Plan")
    if not quiet and not loopback then
        ns.Logger:Info(string.format(ns.L.CHAT_SYNC_PUSHED, tostring(captured.name or "plan")), false)
    end
    if ns.SessionService then
        ns.SessionService:BroadcastPresence(false)
    end
    return true, captured.name
end

function SyncService:PushWaypoint(loopback, quiet, allowPlayerPos)
    local wpCap = ns.ProviderRegistry:GetCapability("waypoint")
    local wp, capErr
    if wpCap and type(wpCap.Capture) == "function" then
        wp, capErr = wpCap:Capture()
    end
    if (not wp or ((wp.mapID or 0) == 0 and (wp.questID or 0) == 0))
        and allowPlayerPos ~= false
        and ns.Platform and ns.Platform.Map and type(ns.Platform.Map.GetPlayerPosition) == "function" then
        local pos = ns.Platform.Map:GetPlayerPosition()
        if pos and (pos.mapID or 0) > 0 then
            local me = (ns.Platform.Group and ns.Platform.Group:PlayerName()) or ns.L.YOU
            pos.title = string.format(ns.L.WP_COME_TO, me, pos.title or "")
            wp = pos
        end
    end
    if not wp or ((wp.mapID or 0) == 0 and (wp.questID or 0) == 0) then
        if not quiet then ns.Logger:Warn(ns.L.CHAT_NO_WP) end
        return false, capErr or "no_active_waypoint"
    end
    return self:PushWaypointQueue({ wp }, wp.title or "", loopback, quiet)
end

function SyncService:PingHere(loopback)
    if not (ns.Platform and ns.Platform.Map and type(ns.Platform.Map.GetPlayerPosition) == "function") then
        ns.Logger:Warn(ns.L.CHAT_NO_WP)
        return false, "no_map_api"
    end
    local pos = ns.Platform.Map:GetPlayerPosition()
    if not pos or (pos.mapID or 0) <= 0 then
        ns.Logger:Warn(ns.L.CHAT_NO_WP)
        return false, "no_position"
    end
    local me = (ns.Platform.Group and ns.Platform.Group:PlayerName()) or ns.L.YOU
    pos.title = string.format(ns.L.WP_COME_TO, me, pos.title or "")
    return self:PushWaypointQueue({ pos }, pos.title, loopback, false)
end

function SyncService:CopyLeaderWaypoint()
    local wp = ns.SessionService and ns.SessionService:GetLeaderWaypoint() or nil
    if not wp or (wp.mapID or 0) <= 0 then
        return self:RequestSync(false)
    end
    local wpCap = ns.ProviderRegistry:GetCapability("waypoint")
    if not wpCap or type(wpCap.Apply) ~= "function" then
        return false, "no_wp_provider"
    end
    local ok, label = wpCap:Apply(wp)
    if ok then
        ns.Logger:Info(string.format(ns.L.CHAT_SYNC_APPLIED_WP, tostring(label or wp.title or "Waypoint")), false)
    else
        ns.Logger:Warn(string.format(ns.L.CHAT_SYNC_WP_FAILED, tostring(label or "unknown")))
    end
    return ok, label
end

function SyncService:PushWaypointQueue(stops, title, loopback, quiet)
    if type(stops) ~= "table" or #stops == 0 then
        if not quiet then ns.Logger:Warn(ns.L.CHAT_NO_WP) end
        return false, "empty_stops"
    end
    local seq = NextSeq()
    local ok, err = ns.Router:Send("SYNC_WP", {
        seq = seq,
        title = title or "",
        stops = stops,
    }, { loopback = loopback == true })
    if not ok then
        if not quiet then ns.Logger:Warn(tostring(err)) end
        return false, err
    end
    if ns.SessionService then
        ns.SessionService:SetLastLeaderWaypoint(stops[1])
    end
    self.lastSummary = "Waypoint: " .. tostring((stops[1] and stops[1].title) or "Target")
    if not quiet and not loopback then
        ns.Logger:Info(string.format(ns.L.CHAT_SYNC_PUSHED, self.lastSummary), false)
    end
    return true, #stops
end

function SyncService:PushAll(loopback)
    local prefs = Prefs()
    local parts = {}
    local sentPlan = false
    if prefs.syncPlan ~= false then
        local okP, name = self:PushPlan(loopback, true)
        if okP then
            sentPlan = true
            parts[#parts + 1] = "Plan (" .. tostring(name) .. ")"
        end
    end
    if prefs.syncWaypoint ~= false then
        if sentPlan and ns.Platform and ns.Platform.Time then
            -- Stagger waypoint slightly after plan so receiver's planner doesn't overwrite it
            ns.Platform.Time:After(0.45, function()
                SyncService:PushWaypoint(loopback, true)
            end)
            parts[#parts + 1] = "Waypoint"
        else
            local okW = self:PushWaypoint(loopback, true)
            if okW then parts[#parts + 1] = "Waypoint" end
        end
    end
    if #parts == 0 then
        if not loopback then ns.Logger:Warn(ns.L.CHAT_NO_PLAN) end
        return false, "nothing_to_push"
    end
    local label = table.concat(parts, " + ")
    self.lastSummary = label
    if not loopback then
        ns.Logger:Info(string.format(ns.L.CHAT_SYNC_PUSHED, label), false)
    end
    return true, label
end

function SyncService:RequestSync(quiet)
    if not (ns.Platform and ns.Platform.Group and ns.Platform.Group:IsInParty()) then
        if not quiet then ns.Logger:Warn(ns.L.CHAT_NOT_IN_PARTY) end
        return false, "not_in_party"
    end
    local prefs = Prefs()
    local ok, err = ns.Router:Send("SYNC_REQ", {
        wantPlan = prefs.syncPlan ~= false,
        wantWP = prefs.syncWaypoint ~= false,
    })
    if ok and not quiet then
        ns.Logger:Info(ns.L.CHAT_SYNC_SENT_REQ, false)
    end
    return ok, err
end

function SyncService:ActionForRole()
    if not (ns.Platform and ns.Platform.Group and ns.Platform.Group:IsInParty()) then
        ns.Logger:Info(ns.L.CHAT_NOT_IN_PARTY, false)
        return false, "not_in_party"
    end
    if IsEffectiveLeader() then
        return self:PushAll(false)
    end
    if ns.SessionService and ns.SessionService:IsWowLeaderWithoutAddon() and ns.SessionService:CanOfferSyncLead() then
        return ns.SessionService:OfferSyncLead()
    end
    return self:RequestSync(false)
end

function SyncService:RunLoopbackTest()
    ns.Logger:Info(ns.L.CHAT_LOOPBACK_START, false)
    ns.Kernel:SetTestHold(true)
    local ok, summary = self:PushAll(true)
    if ns.Scheduler then
        ns.Scheduler:Debounce("loopback_release", 4.0, function()
            ns.Kernel:SetTestHold(false)
        end)
    else
        ns.Platform.Time:After(4.0, function()
            ns.Kernel:SetTestHold(false)
        end)
    end
    if ok then
        ns.Logger:Info(string.format(ns.L.CHAT_LOOPBACK_DONE, tostring(summary)), false)
    end
    return ok, summary
end

function SyncService:HandleIncomingPlan(sender, data, meta)
    local isLoop = meta and meta.isLoopback
    if not isLoop and ns.Platform.Group:IsSelf(sender) then
        return
    end
    if not isLoop and not IsAuthorizedLeader(sender) then
        ns.Logger:Debug("AUTH", "Ignored SYNC_PLAN from non-leader: " .. tostring(sender))
        return
    end
    if not isLoop and Prefs().syncPlan == false then
        return
    end

    local provider = ns.ProviderRegistry:GetProviderById(data.provider)
    if not provider or not (provider.capabilities and provider.capabilities.plan) then
        ns.Logger:Warn(string.format(ns.L.CHAT_SYNC_PLAN_FALLBACK, tostring(data.provider or "unknown")))
        if not isLoop then
            ns.Router:Send("SYNC_ACK", { seq = data.seq, status = "fallback", detail = data.provider })
        end
        return
    end

    if ns.Platform.Combat:InLockdown() then
        if not isLoop then
            ns.Router:Send("SYNC_ACK", { seq = data.seq, status = "queued_combat", detail = "" })
        end
        ns.Scheduler:RunOutOfCombat("sync_plan", data.fallbackTitle or "Leader Plan", function()
            SyncService:HandleIncomingPlan(sender, data, meta)
        end)
        return
    end

    provider.capabilities.plan:Apply(data, function(ok, label, err)
        if ok then
            ns.Logger:Info(string.format(ns.L.CHAT_SYNC_APPLIED_PLAN, tostring(label ~= "" and label or data.fallbackTitle)), false)
            if not isLoop then
                ns.Router:Send("SYNC_ACK", { seq = data.seq, status = "ok", detail = label })
            end
        else
            ns.Logger:Warn(string.format(ns.L.CHAT_SYNC_PLAN_FAILED, tostring(err or "unknown")))
            if not isLoop then
                ns.Router:Send("SYNC_ACK", { seq = data.seq, status = "error", detail = tostring(err or "") })
            end
        end
        if ns.SessionService then
            ns.SessionService:RebuildSession()
        end
    end)
end

function SyncService:HandleIncomingWaypoint(sender, data, meta)
    local isLoop = meta and meta.isLoopback
    if not isLoop and ns.Platform.Group:IsSelf(sender) then
        return
    end
    if not isLoop and not IsAuthorizedLeader(sender) then
        ns.Logger:Debug("AUTH", "Ignored SYNC_WP from non-leader: " .. tostring(sender))
        return
    end
    if not isLoop and Prefs().syncWaypoint == false then
        return
    end

    local wpCap = ns.ProviderRegistry:GetCapability("waypoint")
    if not wpCap then
        return
    end
    local stops = data.stops or {}
    if #stops == 0 then
        return
    end

    if ns.SessionService then
        ns.SessionService:SetLastLeaderWaypoint(stops[1])
    end

    local ok, label
    if #stops > 1 and type(wpCap.ApplyQueue) == "function" then
        ok, label = wpCap:ApplyQueue(stops, data.title)
    else
        ok, label = wpCap:Apply(stops[1])
    end

    if ok then
        ns.Logger:Info(string.format(ns.L.CHAT_SYNC_APPLIED_WP, tostring(label or "Waypoint")), false)
        if not isLoop then
            ns.Router:Send("SYNC_ACK", { seq = data.seq, status = "ok", detail = tostring(label or "") })
        end
    else
        ns.Logger:Warn(string.format(ns.L.CHAT_SYNC_WP_FAILED, tostring(label or "unknown")))
    end
    if ns.SessionService then
        ns.SessionService:RebuildSession()
    end
end

function SyncService:OnInit()
    -- Wired in OnWake
end

function SyncService:OnWake()
    ns.Router:RegisterHandler("SYNC_PLAN", self, function(sender, data, meta)
        SyncService:HandleIncomingPlan(sender, data, meta)
    end)
    ns.Router:RegisterHandler("SYNC_WP", self, function(sender, data, meta)
        SyncService:HandleIncomingWaypoint(sender, data, meta)
    end)
    ns.Router:RegisterHandler("SYNC_REQ", self, function(sender, data)
        if ns.Platform.Group:IsSelf(sender) then return end
        if not IsEffectiveLeader() then return end
        if data.wantPlan ~= false then
            SyncService:PushPlan(false, true)
        end
        if data.wantWP ~= false then
            SyncService:PushWaypoint(false, true)
        end
    end)
    ns.Router:RegisterHandler("SYNC_ACK", self, function(sender, data)
        if ns.Platform.Group:IsSelf(sender) then return end
        if ns.SessionService then
            ns.SessionService:SetMemberAck(sender, data.status)
        end
    end)
end

function SyncService:OnSleep()
    ns.Router:UnregisterOwner(self)
end

ns.Kernel:Register("SyncService", SyncService)
