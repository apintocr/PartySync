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
        if ns.SyncService then ns.SyncService:PushWaypoint(false) end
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
    elseif cmd == "test" then
        if ns.SyncService then ns.SyncService:RunLoopbackTest() end
    elseif cmd == "status" then
        PrintStatus()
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
