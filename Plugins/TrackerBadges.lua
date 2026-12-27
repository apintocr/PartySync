local _, ns = ...

-- Optional Plugin: Registers Share / Chain-Gap / Wait badges on the active uiHost tracker rows.
local TrackerBadgesPlugin = {
    deps = { "ProviderRegistry", "Store", "QuestDiffService", "ChainService" },
    registered = false,
}
ns.TrackerBadgesPlugin = TrackerBadgesPlugin

local T = ns.Tokens

local function IsEnabled()
    local prefs = ns.Store:Get("prefs") or {}
    return prefs.enabled ~= false
        and prefs.enableTrackerBadges ~= false
        and ns.Kernel:IsActive()
        and ns.Platform.Group:IsInParty()
end

local function EvaluateQuest(questID)
    if not IsEnabled() or type(questID) ~= "number" or questID <= 0 then
        return nil
    end
    if ns.QuestDiffService and type(ns.QuestDiffService.IsQuestInPlanScope) == "function"
        and not ns.QuestDiffService:IsQuestInPlanScope(questID) then
        return nil
    end
    local ppCap = ns.ProviderRegistry:GetCapability("partyProgress")
    local group = (ppCap and type(ppCap.GetQuestGroup) == "function") and ppCap:GetQuestGroup(questID) or nil
    if not group or type(group.members) ~= "table" then
        return nil
    end
    local missing, waiting = {}, {}
    for _, m in ipairs(group.members) do
        if m.state == "none" then
            missing[#missing + 1] = m.name
        elseif m.state ~= "ready" then
            waiting[#waiting + 1] = m.name
        end
    end
    if #missing > 0 then
        local pushable = ns.Platform.QuestLog:IsPushable(questID)
        local ch = ns.ChainService:GetEntryForQuest(questID)
        if (not pushable) or ch then
            return { kind = "chain", missing = missing, pushable = pushable, chainTitle = ch and ch.chainTitle or nil }
        end
        return { kind = "share", missing = missing, pushable = true }
    end
    if ns.Platform.QuestLog:IsComplete(questID) and #waiting > 0 then
        return { kind = "wait", waiting = waiting }
    end
    return nil
end

local function EnsureSlotButton(slot)
    if slot._psBadgeBtn then
        return slot._psBadgeBtn
    end
    local btn = CreateFrame("Button", nil, slot)
    btn:SetAllPoints(slot)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    local tex = btn:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints(btn)
    btn.tex = tex

    btn:SetScript("OnClick", function(selfBtn)
        local data = selfBtn._psData
        local qid = selfBtn._psQuestID
        if not data or not qid then return end
        if data.kind == "share" and data.pushable then
            ns.QuestDiffService:ShareOne(qid)
        elseif ns.HubView then
            ns.Store:Patch("ui", { mode = "tactical" })
            ns.HubView:Show()
        end
    end)

    btn:SetScript("OnEnter", function(selfBtn)
        local data = selfBtn._psData
        if not data or not GameTooltip then return end
        local L = ns.L
        GameTooltip:SetOwner(selfBtn, "ANCHOR_RIGHT")
        if data.kind == "chain" then
            GameTooltip:AddLine(L.BADGE_CHAIN_TITLE, T:RGB("crimson"))
            if data.chainTitle then GameTooltip:AddLine(data.chainTitle, T:RGB("gold")) end
            GameTooltip:AddLine(string.format(L.BADGE_MISSING_FMT, table.concat(data.missing, ", ")), T:RGB("ivory"))
            GameTooltip:AddLine(L.BADGE_CLICK_CHAIN, T:RGB("emerald"))
        elseif data.kind == "share" then
            GameTooltip:AddLine(L.BADGE_SHARE_TITLE, T:RGB("amber"))
            GameTooltip:AddLine(string.format(L.BADGE_MISSING_FMT, table.concat(data.missing, ", ")), T:RGB("ivory"))
            GameTooltip:AddLine(L.BADGE_CLICK_SHARE, T:RGB("emerald"))
        else
            GameTooltip:AddLine(L.BADGE_WAIT_TITLE, T:RGB("azure"))
            GameTooltip:AddLine(table.concat(data.waiting, ", "), T:RGB("ivory"))
        end
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)

    slot._psBadgeBtn = btn
    return btn
end

function TrackerBadgesPlugin:Refresh()
    local uiHost = ns.ProviderRegistry:GetCapability("uiHost")
    if uiHost and type(uiHost.RequestTrackerRefresh) == "function" then
        uiHost:RequestTrackerRefresh()
    end
end

function TrackerBadgesPlugin:Register()
    if self.registered then
        return
    end
    local uiHost = ns.ProviderRegistry:GetCapability("uiHost")
    if not uiHost or type(uiHost.RegisterRowDecorator) ~= "function" then
        return
    end
    self.registered = uiHost:RegisterRowDecorator("PartySync", {
        width = 16,
        height = 16,
        OnAttach = function(slot, questID)
            local data = EvaluateQuest(questID)
            local btn = EnsureSlotButton(slot)
            if not data then
                btn._psData = nil
                btn._psQuestID = nil
                btn:Hide()
                return
            end
            btn._psData = data
            btn._psQuestID = questID
            if data.kind == "chain" then
                btn.tex:SetTexture(T.MEDIA.badgeChain)
            elseif data.kind == "share" then
                btn.tex:SetTexture(T.MEDIA.badgeShare)
            else
                btn.tex:SetTexture(T.MEDIA.badgeWait)
            end
            btn:Show()
        end,
        OnDetach = function(slot)
            if slot._psBadgeBtn then
                slot._psBadgeBtn._psData = nil
                slot._psBadgeBtn._psQuestID = nil
                slot._psBadgeBtn:Hide()
            end
        end,
    })
end

function TrackerBadgesPlugin:OnWake()
    self:Register()
    self:Refresh()
end

function TrackerBadgesPlugin:OnSleep()
    if self.registered then
        self:Refresh()
    end
end

ns.Kernel:Register("TrackerBadgesPlugin", TrackerBadgesPlugin)
