local _, ns = ...

-- /ps and /partysync CLI command dispatcher.
local SlashCommands = {
    deps = { "Store", "Logger" },
}
ns.SlashCommands = SlashCommands

local function PrintStatus()
    local L = ns.L
    local sum = ns.ProviderRegistry:GetSummary()
    ns.Platform.Chat:Print("|cffe6b84c" .. L.SLASH_STATUS_HDR .. "|r")
    ns.Platform.Chat:Print(string.format("Kernel: %s | Legacy Conflict: %s | Role: %s",
        ns.Kernel:IsActive() and "AWAKE" or "DORMANT",
        ns.Kernel.legacyConflict and "YES (disabled)" or "none",
        ns.Platform.Group:GetRoleKey()))
    ns.Platform.Chat:Print(string.format("Primary Provider: %s (%d/%d caps)",
        tostring(sum.primaryName), sum.capCount or 0, sum.totalCaps or 6))
    for _, cap in ipairs(ns.ProviderRegistry.ALL_CAPS) do
        ns.Platform.Chat:Print(string.format("  - %s: %s", cap, tostring(sum.byCap and sum.byCap[cap] or "none")))
    end
end

function SlashCommands:Handle(raw)
    local cmd = tostring(raw or ""):match("^%s*(%S*)") or ""
    cmd = cmd:lower()

    if cmd == "" or cmd == "hub" then
        if ns.HubView then ns.HubView:Toggle() end
    elseif cmd == "sync" then
        if ns.SyncService then ns.SyncService:ActionForRole() end
    elseif cmd == "plan" then
        if ns.SyncService then ns.SyncService:PushPlan(false) end
    elseif cmd == "wp" or cmd == "waypoint" then
        if ns.SyncService then ns.SyncService:PushWaypoint(false, false, true) end
    elseif cmd == "here" or cmd == "ping" then
        if ns.SyncService then ns.SyncService:PingHere(false) end
    elseif cmd == "sharebar" or cmd == "bar" then
        if ns.ShareBarPlugin then ns.ShareBarPlugin:Toggle(true) end
    elseif cmd == "chat" then
        if ns.PartyChatAssistService then ns.PartyChatAssistService:ShareNextQuestAndDestination() end
    elseif cmd == "sharequest" then
        if ns.PartyChatAssistService then ns.PartyChatAssistService:ShareNextQuest() end
    elseif cmd == "sharedest" then
        if ns.PartyChatAssistService then ns.PartyChatAssistService:ShareNextDestination() end
    elseif cmd == "way" then
        if ns.PartyChatAssistService then ns.PartyChatAssistService:ShareQuestieWay() end
    elseif cmd == "plancheck" then
        if ns.PartyChatAssistService then ns.PartyChatAssistService:SharePlanCheckToChat() end
    elseif cmd == "planonly" then
        local cur = (ns.Store:Get("prefs") or {}).scopeToActivePlan == true
        local nextVal = not cur
        if ns.db then ns.db.scopeToActivePlan = nextVal end
        ns.Store:Patch("prefs", { scopeToActivePlan = nextVal }, false, true)
        ns.Logger:Info(nextVal and ns.L.CHAT_SCOPE_PLAN_ON or ns.L.CHAT_SCOPE_PLAN_OFF, false)
    elseif cmd == "sharepos" then
        if ns.PartyChatAssistService then ns.PartyChatAssistService:ShareMyLocation() end
    elseif cmd == "map" then
        ns.Store:Patch("ui", { drawerOpen = true, drawerTab = "map" })
        if ns.HubView then ns.HubView:Show() end
    elseif cmd == "plans" then
        ns.Store:Patch("ui", { drawerOpen = true, drawerTab = "plans" })
        if ns.HubView then ns.HubView:Show() end
    elseif cmd == "quests" then
        ns.Store:Patch("ui", { drawerOpen = true, drawerTab = "quests" })
        if ns.HubView then ns.HubView:Show() end
    elseif cmd == "guided" then
        ns.Store:Patch("ui", { mode = "guided" })
        if ns.db then ns.db.mode = "guided" end
        if ns.HubView then ns.HubView:Show() end
    elseif cmd == "tactical" then
        ns.Store:Patch("ui", { mode = "tactical" })
        if ns.db then ns.db.mode = "tactical" end
        if ns.HubView then ns.HubView:Show() end
    elseif cmd == "hello" or cmd == "discover" then
        if ns.SessionService and ns.SessionService:PingParty() then
            ns.Logger:Info("Sent party discovery ping (HELLO_REQ + staggered presence).", false)
        else
            ns.Logger:Info(ns.L.CHAT_NOT_IN_PARTY, false)
        end
    elseif cmd == "lead" or cmd == "offer" then
        if ns.SessionService then ns.SessionService:OfferSyncLead() end
    elseif cmd == "accept" then
        if ns.SessionService then ns.SessionService:AcceptSyncLead() end
    elseif cmd == "decline" then
        if ns.SessionService then ns.SessionService:DeclineSyncLead() end
    elseif cmd == "release" or cmd == "unlead" then
        if ns.SessionService then ns.SessionService:ReleaseSyncLead() end
    elseif cmd == "test" then
        if ns.SyncService then ns.SyncService:RunLoopbackTest() end
    elseif cmd == "status" then
        PrintStatus()
    elseif cmd == "diag" then
        PrintStatus()
        local rStats = (ns.Router and ns.Router.stats) or {}
        ns.Platform.Chat:Print(string.format(
            "Router: prefixReg=%s (%s) | tx=%d rx=%d refused=%d retried=%d throttled=%d coalesced=%d dropped=%d | q=%d tok=%.1f pause=%.1fs | lastErr=%s | lastRx=%s from %s (raw: %s)",
            tostring(ns.Router and ns.Router.prefixRegistered),
            tostring(rStats.prefixResult),
            rStats.sent or 0,
            rStats.received or 0,
            rStats.refused or 0,
            rStats.retried or 0,
            rStats.throttled or 0,
            rStats.coalesced or 0,
            rStats.dropped or 0,
            ns.Router and ns.Router:GetQueueDepth() or 0,
            ns.Router and ns.Router:GetTokens() or 0,
            ns.Router and ns.Router:GetPauseRemaining() or 0,
            tostring(rStats.lastError or "none"),
            tostring(rStats.lastRxType or "-"),
            tostring(rStats.lastRxSender or "-"),
            tostring(rStats.lastRxRawSender or "-")
        ))
        local sess = ns.Store:Get("session") or {}
        local scoped = (ns.Store:Get("prefs") or {}).scopeToActivePlan == true
        ns.Platform.Chat:Print(string.format("Members: %d | Leader: %s | TempSyncLead: %s | AcceptedTemp: %s | PlanScope: %s | Channel: %s",
            #(sess.memberOrder or {}),
            tostring(sess.leaderKey or "?"),
            tostring(sess.tempSyncLeader or "none"),
            tostring(sess.acceptedTempLeader or "none"),
            scoped and "ON" or "OFF",
            tostring(sess.channel or "none")))
        for _, key in ipairs(sess.memberOrder or {}) do
            local m = sess.members and sess.members[key]
            if m then
                ns.Platform.Chat:Print(string.format("  [%s] %s | addon=%s ver=%s%s | prov=%s | status=%s | plan=%s",
                    m.isLeader and "L" or "M",
                    m.name,
                    m.hasAddon and "yes" or "NO",
                    tostring(m.version or "-"),
                    m.externalAddon and (" ext=" .. tostring(m.externalAddon)) or "",
                    tostring(m.provider),
                    tostring(m.syncStatus),
                    tostring(m.plan and m.plan.title or "none")))
            end
        end
        local ps = (ns.ChainService and ns.ChainService.perfStats) or {}
        ns.Platform.Chat:Print(string.format("Perf: chainRuns=%d last=%.2fms total=%.2fms",
            ps.runs or 0, ps.lastMs or 0, ps.totalMs or 0))
        ns.Platform.Chat:Print("Recent Logs:")
        for _, entry in ipairs(ns.Logger:GetRecent(10)) do
            ns.Platform.Chat:Print(string.format("  [%s:%s] %s", entry.level, entry.tag, entry.msg))
        end
    elseif cmd == "options" or cmd == "settings" then
        if ns.SettingsPanel then ns.SettingsPanel:Open() end
    elseif cmd == "log" then
        for _, entry in ipairs(ns.Logger:GetRecent(15)) do
            ns.Platform.Chat:Print(string.format("[%s:%s] %s", entry.level, entry.tag, entry.msg))
        end
    elseif cmd == "debug" then
        local cur = ns.db and ns.db.debug == true
        if ns.db then ns.db.debug = not cur end
        ns.Store:Patch("prefs", { debug = not cur })
        ns.Logger:Info("Debug logging: " .. ((not cur) and "ON" or "OFF"), false)
    else
        ns.Platform.Chat:Print(ns.L.SLASH_HELP)
    end
end

function SlashCommands:OnInit()
    SLASH_PARTYSYNC1 = "/ps"
    SLASH_PARTYSYNC2 = "/partysync"
    SlashCmdList.PARTYSYNC = function(msg)
        SlashCommands:Handle(msg)
    end
end

ns.Kernel:Register("SlashCommands", SlashCommands)
