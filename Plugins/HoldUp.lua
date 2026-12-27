local _, ns = ...

-- Optional Plugin: Gentle turn-in hold-up reminders when you complete a quest teammates still need.
local HoldUpPlugin = {
    deps = { "EventBus", "Store", "ProviderRegistry", "QuestDiffService" },
    announced = {},
}
ns.HoldUpPlugin = HoldUpPlugin

function HoldUpPlugin:Check()
    local prefs = ns.Store:Get("prefs") or {}
    if prefs.enabled == false or prefs.enableHoldUp == false then
        return
    end
    if not ns.Platform.Group:IsInParty() then
        return
    end
    local ppCap = ns.ProviderRegistry:GetCapability("partyProgress")
    if not ppCap or type(ppCap.GetQuestGroup) ~= "function" then
        return
    end
    local planSet, scoped
    if ns.QuestDiffService and type(ns.QuestDiffService.GetPlanScopeSet) == "function" then
        planSet, scoped = ns.QuestDiffService:GetPlanScopeSet(false)
    end
    local myList = ns.QuestDiffService:GetMyQuests()
    for i = 1, #myList do
        local q = myList[i]
        local inScope = (not scoped) or (planSet and planSet[q.questID] == true)
        if inScope and q.complete and not self.announced[q.questID] then
            local group = ppCap:GetQuestGroup(q.questID)
            if group and type(group.members) == "table" then
                local waiting = {}
                for _, m in ipairs(group.members) do
                    if m.state ~= "ready" and m.state ~= "none" then
                        waiting[#waiting + 1] = m.name
                    end
                end
                if #waiting > 0 then
                    self.announced[q.questID] = true
                    ns.Logger:Info(string.format(ns.L.CHAT_HOLDUP_SELF, q.title, table.concat(waiting, ", ")), false)
                end
            end
        end
    end
end

function HoldUpPlugin:OnWake()
    ns.EventBus:Subscribe("PROVIDER_QUEST_CHANGED", self, function()
        ns.Scheduler:Debounce("holdup_check", 1.5, function()
            HoldUpPlugin:Check()
        end)
    end)
end

function HoldUpPlugin:OnSleep()
    ns.EventBus:UnsubscribeOwner(self)
    ns.Scheduler:Cancel("holdup_check")
    self.announced = {}
end

ns.Kernel:Register("HoldUpPlugin", HoldUpPlugin)
