local _, ns = ...

-- Draggable minimap button & MenuUtil quick menu.
local MinimapButton = {
    deps = { "Store", "EventBus" },
    button = nil,
}
ns.MinimapButton = MinimapButton

local T = ns.Tokens
local RADIUS = 80

local function ApplyAngle(btn, angleDeg)
    local rad = math.rad(angleDeg or 205)
    btn:ClearAllPoints()
    btn:SetPoint("CENTER", Minimap, "CENTER", math.cos(rad) * RADIUS, math.sin(rad) * RADIUS)
end

function MinimapButton:OpenMenu(owner)
    local L = ns.L
    local isLeader = ns.Platform.Group:IsLeader()
    local curMode = ns.Store:Get("ui").mode

    ns.Platform.UI:OpenContextMenu(owner or self.button or UIParent, function(_, root)
        root:CreateTitle(L.MENU_TITLE)
        root:CreateButton(L.MENU_OPEN_HUB, function()
            if ns.HubView then ns.HubView:Toggle() end
        end)
        root:CreateButton(isLeader and L.MENU_SYNC_LEADER or L.MENU_SYNC_MEMBER, function()
            if ns.SyncService then ns.SyncService:ActionForRole() end
        end)
        root:CreateButton((curMode == "guided") and L.MENU_MODE_TACTICAL or L.MENU_MODE_GUIDED, function()
            local nextMode = (curMode == "guided") and "tactical" or "guided"
            ns.Store:Patch("ui", { mode = nextMode })
            if ns.HubView then ns.HubView:Show() end
        end)
        root:CreateButton(L.MENU_TEST, function()
            if ns.SyncService then ns.SyncService:RunLoopbackTest() end
        end)
        root:CreateDivider()
        root:CreateButton(L.MENU_SETTINGS, function()
            if ns.SettingsPanel then ns.SettingsPanel:Open() end
        end)
    end)
end

function MinimapButton:UpdateVisibility()
    if not self.button then
        return
    end
    local prefs = ns.Store:Get("prefs") or {}
    local show = prefs.showMinimapButton ~= false
    if show and prefs.hideUIWhenSolo == true and not ns.Platform.Group:IsInParty() then
        show = false
    end
    if show then
        self.button:Show()
    else
        self.button:Hide()
    end
end

function MinimapButton:OnInit()
    if self.button or not Minimap then
        return
    end
    local btn = CreateFrame("Button", "PartySyncMinimapButton", Minimap)
    btn:SetSize(31, 31)
    btn:SetFrameStrata("MEDIUM")
    btn:SetFrameLevel(8)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")
    btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local icon = btn:CreateTexture(nil, "BACKGROUND")
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER", btn, "CENTER", 0, 0)
    icon:SetTexture(T.MEDIA.icon)

    local border = btn:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    local prefs = ns.Store:Get("prefs") or {}
    ApplyAngle(btn, prefs.minimapAngle or 205)

    local dragging = false
    btn:SetScript("OnDragStart", function()
        dragging = true
    end)
    btn:SetScript("OnDragStop", function()
        dragging = false
    end)
    btn:SetScript("OnUpdate", function(selfBtn)
        if not dragging or type(GetCursorPosition) ~= "function" then
            return
        end
        local mx, my = Minimap:GetCenter()
        local cx, cy = GetCursorPosition()
        local scale = Minimap:GetEffectiveScale() or 1
        local angle = math.deg(math.atan2((cy / scale) - my, (cx / scale) - mx)) % 360
        if ns.db then
            ns.db.minimapAngle = angle
        end
        ApplyAngle(selfBtn, angle)
    end)

    btn:SetScript("OnClick", function(selfBtn, mouseButton)
        if mouseButton == "RightButton" then
            MinimapButton:OpenMenu(selfBtn)
            return
        end
        if type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then
            if ns.SyncService then ns.SyncService:ActionForRole() end
            return
        end
        if ns.HubView then
            ns.HubView:Toggle()
        end
    end)

    btn:SetScript("OnEnter", function(selfBtn)
        if not GameTooltip then return end
        GameTooltip:SetOwner(selfBtn, "ANCHOR_LEFT")
        GameTooltip:AddLine(ns.L.ADDON_TITLE, T:RGB("gold"))
        GameTooltip:AddLine(ns.L.TIP_LEFT_HUB, T:RGB("ivory"))
        GameTooltip:AddLine(ns.L.TIP_SHIFT_HUB, T:RGB("azure"))
        GameTooltip:AddLine(ns.L.TIP_RIGHT_CLICK, T:RGB("muted"))
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)

    self.button = btn
    ns.EventBus:Subscribe("STORE:prefs", self, function()
        MinimapButton:UpdateVisibility()
    end)
    ns.EventBus:Subscribe("KERNEL_STATE", self, function()
        MinimapButton:UpdateVisibility()
    end)
    self:UpdateVisibility()
end

ns.Kernel:Register("MinimapButton", MinimapButton)
