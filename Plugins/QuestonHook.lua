local _, ns = ...

-- Optional Plugin: Adds a Chronicle-styled Sync/Request button to the active uiHost's plan bar.
local QuestonHookPlugin = {
    deps = { "ProviderRegistry", "Store", "SyncService", "EventBus" },
    button = nil,
}
ns.QuestonHookPlugin = QuestonHookPlugin

local T = ns.Tokens
local K = ns.Kit

local function IsEnabled()
    local prefs = ns.Store:Get("prefs") or {}
    return prefs.enabled ~= false and prefs.enableQuestonHook ~= false
end

function QuestonHookPlugin:EnsureButton(host)
    if not self.button then
        local btn = K:CreateButton(host, {
            name = "PartySyncPlanBarButton",
            text = ns.L.QHOOK_SYNC,
            width = 96,
            height = 22,
        })
        btn:SetFrameStrata("HIGH")
        btn:SetScript("OnClick", function(selfBtn, mouseButton)
            if mouseButton == "RightButton" then
                if ns.MinimapButton then ns.MinimapButton:OpenMenu(selfBtn) end
                return
            end
            if type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then
                if ns.HubView then ns.HubView:Toggle() end
                return
            end
            if ns.SyncService then ns.SyncService:ActionForRole() end
        end)
        btn:SetScript("OnEnter", function(selfBtn)
            if not GameTooltip then return end
            GameTooltip:SetOwner(selfBtn, "ANCHOR_BOTTOMRIGHT")
            GameTooltip:AddLine(ns.L.ADDON_TITLE, T:RGB("gold"))
            GameTooltip:AddLine(ns.L.TIP_SHIFT_HUB, T:RGB("azure"))
            GameTooltip:AddLine(ns.L.TIP_RIGHT_CLICK, T:RGB("muted"))
            GameTooltip:Show()
        end)
        btn:SetScript("OnLeave", function()
            if GameTooltip then GameTooltip:Hide() end
        end)
        self.button = btn
    end
    if self.button:GetParent() ~= host then
        self.button:SetParent(host)
    end
    return self.button
end

local function FindRightmostTabEdge(bandContent, selfBtn)
    local maxRight = 0
    if not bandContent or type(bandContent.GetChildren) ~= "function" then
        return maxRight
    end
    local bandLeft = type(bandContent.GetLeft) == "function" and tonumber(bandContent:GetLeft()) or nil
    if not bandLeft then
        return maxRight
    end
    for _, child in ipairs({ bandContent:GetChildren() }) do
        if child ~= selfBtn and type(child.IsShown) == "function" and child:IsShown() then
            local cLeft = type(child.GetLeft) == "function" and tonumber(child:GetLeft()) or nil
            local cRight = type(child.GetRight) == "function" and tonumber(child:GetRight()) or nil
            if cLeft and cRight then
                local relLeft = cLeft - bandLeft
                local relRight = cRight - bandLeft
                if relLeft >= -4 and relLeft < 260 and relRight > maxRight then
                    maxRight = relRight
                end
            end
        end
    end
    return maxRight
end

function QuestonHookPlugin:Refresh()
    local prefs = ns.Store:Get("prefs") or {}
    local soloHidden = prefs.hideUIWhenSolo == true and not ns.Platform.Group:IsInParty()
    if not IsEnabled() or soloHidden then
        if self.button then self.button:Hide() end
        return
    end
    local uiHost = ns.ProviderRegistry:GetCapability("uiHost")
    if not uiHost or type(uiHost.GetPlanBarHost) ~= "function" then
        if self.button then self.button:Hide() end
        return
    end
    local host, useBand = uiHost:GetPlanBarHost()
    if not host then
        if self.button then self.button:Hide() end
        return
    end
    local btn = self:EnsureButton(host)
    local sess = ns.Store:Get("session") or {}
    if not ns.Platform.Group:IsInParty() then
        btn:SetLabelText(ns.L.QHOOK_SOLO, "muted")
    elseif sess.isLeader then
        btn:SetLabelText(ns.L.QHOOK_SYNC, "emerald")
    elseif sess.wowLeaderNoAddon and sess.canOfferLead then
        btn:SetLabelText(ns.L.QHOOK_OFFER_LEAD, "gold")
    else
        btn:SetLabelText(ns.L.QHOOK_REQUEST, "azure")
    end
    local btnWidth = btn:GetWidth() or 96
    btn:ClearAllPoints()
    if useBand then
        local tabEdge = FindRightmostTabEdge(host, btn)
        local x = math.max(150, math.ceil(tabEdge + 16))
        local hostWidth = type(host.GetWidth) == "function" and tonumber(host:GetWidth()) or 600
        if x + btnWidth > hostWidth - 180 then
            x = math.max(150, hostWidth - 180 - btnWidth)
        end
        btn:SetPoint("TOPLEFT", host, "TOPLEFT", x, -3)
    else
        btn:SetPoint("TOPRIGHT", host, "TOPRIGHT", -8, -1)
    end
    btn:SetFrameLevel((host:GetFrameLevel() or 1) + 5)
    btn:Show()
end

function QuestonHookPlugin:AttachHook()
    local uiHost = ns.ProviderRegistry:GetCapability("uiHost")
    if uiHost and type(uiHost.HookPlanBar) == "function" then
        uiHost:HookPlanBar(self, function()
            QuestonHookPlugin:Refresh()
        end, function()
            if QuestonHookPlugin.button then QuestonHookPlugin.button:Hide() end
        end)
    end
end

function QuestonHookPlugin:OnInit()
    self:AttachHook()
    ns.EventBus:Subscribe("GROUP_CHANGED", self, function() QuestonHookPlugin:Refresh() end)
    ns.EventBus:Subscribe("KERNEL_STATE", self, function() QuestonHookPlugin:Refresh() end)
    ns.EventBus:Subscribe("STORE:prefs", self, function() QuestonHookPlugin:Refresh() end)
    ns.EventBus:Subscribe("STORE:session", self, function() QuestonHookPlugin:Refresh() end)
end

function QuestonHookPlugin:OnWake()
    self:AttachHook()
    self:Refresh()
end

function QuestonHookPlugin:OnSleep()
    self:Refresh()
end

ns.Kernel:Register("QuestonHookPlugin", QuestonHookPlugin)
