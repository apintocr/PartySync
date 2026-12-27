local _, ns = ...

-- Native Blizzard Settings registration (WoW: Forever 16001 Settings API).
local SettingsPanel = {
    deps = { "Store", "EventBus" },
    category = nil,
}
ns.SettingsPanel = SettingsPanel

local function AddBool(cat, key, label, tooltip, onChanged)
    local varType = (Settings and Settings.VarType and Settings.VarType.Boolean) or "boolean"
    local defaultVal = ns.Schema.DEFAULTS[key]
    local setting = ns.Platform.Settings:RegisterSetting(
        cat,
        "PartySync_" .. key,
        key,
        ns.db,
        varType,
        label,
        defaultVal
    )
    if not setting then
        return
    end
    if type(setting.SetValueChangedCallback) == "function" then
        setting:SetValueChangedCallback(function(_, value)
            local function Apply()
                if ns.Store then
                    ns.Store:Patch("prefs", { [key] = value }, false, true)
                end
                if type(onChanged) == "function" then
                    onChanged(value)
                end
            end
            if ns.Platform and ns.Platform.Time and type(ns.Platform.Time.After) == "function" then
                ns.Platform.Time:After(0, Apply)
            else
                Apply()
            end
        end)
    end
    ns.Platform.Settings:CreateCheckbox(cat, setting, tooltip)
end

function SettingsPanel:OnInit()
    if self.category or not ns.Platform or not ns.Platform.Settings:IsAvailable() or not ns.db then
        return
    end
    local L = ns.L
    local cat = ns.Platform.Settings:RegisterVerticalCategory(L.ADDON_TITLE)
    if not cat then
        return
    end
    self.category = cat

    AddBool(cat, "enabled", L.OPT_ENABLED, L.OPT_ENABLED_TIP, function()
        if ns.Kernel then ns.Kernel:Evaluate("settings_enabled") end
    end)
    AddBool(cat, "guidedDefault", L.OPT_GUIDED_DEFAULT, L.OPT_GUIDED_DEFAULT_TIP, function(val)
        ns.db.mode = val and "guided" or "tactical"
        if ns.Store then ns.Store:Patch("ui", { mode = ns.db.mode }) end
    end)
    AddBool(cat, "syncPlan", L.OPT_SYNC_PLAN, L.OPT_SYNC_PLAN_TIP)
    AddBool(cat, "syncWaypoint", L.OPT_SYNC_WP, L.OPT_SYNC_WP_TIP)
    AddBool(cat, "scopeToActivePlan", L.OPT_SCOPE_PLAN, L.OPT_SCOPE_PLAN_TIP, function()
        if ns.QuestDiffService then ns.QuestDiffService:ComputeDiff() end
        if ns.ChainService then ns.ChainService:RefreshAnalysis() end
        if ns.TrackerBadgesPlugin then ns.TrackerBadgesPlugin:Refresh() end
    end)
    AddBool(cat, "showMinimapButton", L.OPT_MINIMAP, L.OPT_MINIMAP_TIP)
    AddBool(cat, "hideUIWhenSolo", L.OPT_HIDE_SOLO, L.OPT_HIDE_SOLO_TIP)
    AddBool(cat, "showChatMessages", L.OPT_CHAT, L.OPT_CHAT_TIP)
    AddBool(cat, "enableQuestonHook", L.OPT_HOOK, L.OPT_HOOK_TIP, function()
        if ns.QuestonHookPlugin then ns.QuestonHookPlugin:Refresh() end
    end)
    AddBool(cat, "enableAmbientDock", L.OPT_DOCK, L.OPT_DOCK_TIP, function()
        if ns.AmbientDockPlugin then ns.AmbientDockPlugin:Refresh() end
    end)
    AddBool(cat, "enableShareBar", L.OPT_SHARE_BAR, L.OPT_SHARE_BAR_TIP, function()
        if ns.ShareBarPlugin then ns.ShareBarPlugin:Refresh() end
    end)
    AddBool(cat, "enableTrackerBadges", L.OPT_BADGES, L.OPT_BADGES_TIP, function()
        if ns.TrackerBadgesPlugin then ns.TrackerBadgesPlugin:Refresh() end
    end)
    AddBool(cat, "enableHoldUp", L.OPT_HOLDUP, L.OPT_HOLDUP_TIP)
    AddBool(cat, "enableAutoSync", L.OPT_AUTOSYNC, L.OPT_AUTOSYNC_TIP)
    AddBool(cat, "debug", L.OPT_DEBUG, L.OPT_DEBUG_TIP)

    ns.Platform.Settings:RegisterCategory(cat)
end

function SettingsPanel:Open()
    if self.category then
        return ns.Platform.Settings:OpenCategory(self.category)
    end
    return false
end

ns.Kernel:Register("SettingsPanel", SettingsPanel)
