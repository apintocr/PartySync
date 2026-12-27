local _, ns = ...

-- Optional Plugin: Automatic debounced plan broadcast when the party leader switches plans (OFF by default).
local AutoSyncPlugin = {
    deps = { "EventBus", "Store", "Scheduler", "SyncService" },
    lastSig = nil,
}
ns.AutoSyncPlugin = AutoSyncPlugin

function AutoSyncPlugin:OnWake()
    ns.EventBus:Subscribe("PROVIDER_PLAN_CHANGED", self, function()
        local prefs = ns.Store:Get("prefs") or {}
        if prefs.enabled == false or prefs.enableAutoSync ~= true then
            return
        end
        local isEffLead = (ns.SessionService and ns.SessionService:IsEffectiveSyncLeader()) or ns.Platform.Group:IsLeader()
        if not (ns.Platform.Group:IsInParty() and isEffLead) then
            return
        end
        ns.Scheduler:Debounce("autosync_plan", 2.0, function()
            local st = ns.SessionService and ns.SessionService:BuildLocalPlanState() or nil
            if not st or st.sig == "none" or st.sig == AutoSyncPlugin.lastSig then
                return
            end
            AutoSyncPlugin.lastSig = st.sig
            ns.SyncService:PushPlan(false, true)
            ns.Logger:Info(ns.L.CHAT_AUTOSYNC_PUSH, false)
        end)
    end)
end

function AutoSyncPlugin:OnSleep()
    ns.EventBus:UnsubscribeOwner(self)
    ns.Scheduler:Cancel("autosync_plan")
    self.lastSig = nil
end

ns.Kernel:Register("AutoSyncPlugin", AutoSyncPlugin)
