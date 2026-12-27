local _, ns = ...

-- Draggable minimap button & MenuUtil quick menu.
local MinimapButton = {
    deps = { "Store", "EventBus" },
    button = nil,
}
ns.MinimapButton = MinimapButton

local T = ns.Tokens
local function ApplyAngle(btn, angleDeg)
    local rad = math.rad(angleDeg or 205)
    local rx = ((Minimap:GetWidth() or 140) / 2) + 4
    local ry = ((Minimap:GetHeight() or 140) / 2) + 4
    btn:ClearAllPoints()
    btn:SetPoint("CENTER", Minimap, "CENTER", math.cos(rad) * rx, math.sin(rad) * ry)
end

function MinimapButton:OpenMenu(owner)
    local L = ns.L
    local sess = ns.Store:Get("session") or {}
    local isLeader = sess.isLeader == true or ns.Platform.Group:IsLeader()
    local curMode = ns.Store:Get("ui").mode

    ns.Platform.UI:OpenContextMenu(owner or self.button or UIParent, function(_, root)
        root:CreateTitle(L.MENU_TITLE)
        root:CreateButton(L.MENU_OPEN_HUB, function()
            if ns.HubView then ns.HubView:Toggle() end
        end)
        root:CreateButton(isLeader and L.MENU_SYNC_LEADER or L.MENU_SYNC_MEMBER, function()
            if ns.SyncService then ns.SyncService:ActionForRole() end
        end)
        if isLeader then
            root:CreateButton(L.MENU_SYNC_WP, function()
                if ns.SyncService then ns.SyncService:PushWaypoint(false, false, true) end
            end)
            root:CreateButton(L.MENU_SYNC_PLAN, function()
                if ns.SyncService then ns.SyncService:PushPlan(false, false) end
            end)
        elseif ns.Platform.Group:IsInParty() then
            root:CreateButton(L.MENU_COPY_WP, function()
                if ns.SyncService then ns.SyncService:CopyLeaderWaypoint() end
            end)
        end
        if sess.isTempLeader or sess.acceptedTempLeader then
            root:CreateButton(L.MENU_RELEASE_LEAD, function()
                if ns.SessionService then ns.SessionService:ReleaseSyncLead() end
            end)
        elseif sess.canOfferLead then
            root:CreateButton(L.MENU_OFFER_LEAD, function()
                if ns.SessionService then ns.SessionService:OfferSyncLead() end
            end)
        end
        root:CreateButton((curMode == "guided") and L.MENU_MODE_TACTICAL or L.MENU_MODE_GUIDED, function()
            local nextMode = (curMode == "guided") and "tactical" or "guided"
            ns.Store:Patch("ui", { mode = nextMode })
            if ns.HubView then ns.HubView:Show() end
        end)
        local shareMenu = root:CreateButton(L.MENU_SHARE_CHAT)
        if shareMenu and type(shareMenu.CreateButton) == "function" then
            shareMenu:CreateButton(L.MENU_CHAT_NEXT_ALL, function()
                if ns.PartyChatAssistService then ns.PartyChatAssistService:ShareNextQuestAndDestination() end
            end)
            shareMenu:CreateButton(L.MENU_CHAT_NEXT_QUEST, function()
                if ns.PartyChatAssistService then ns.PartyChatAssistService:ShareNextQuest() end
            end)
            shareMenu:CreateButton(L.MENU_CHAT_NEXT_DEST, function()
                if ns.PartyChatAssistService then ns.PartyChatAssistService:ShareNextDestination() end
            end)
            shareMenu:CreateButton(L.MENU_CHAT_QUESTIE_WAY, function()
                if ns.PartyChatAssistService then ns.PartyChatAssistService:ShareQuestieWay() end
            end)
            shareMenu:CreateButton(L.MENU_CHAT_MY_POS, function()
                if ns.PartyChatAssistService then ns.PartyChatAssistService:ShareMyLocation() end
            end)
            if type(shareMenu.CreateDivider) == "function" then
                shareMenu:CreateDivider()
            end
            shareMenu:CreateButton(L.MENU_CHAT_SHARE_PUSHABLE, function()
                if ns.PartyChatAssistService then ns.PartyChatAssistService:SharePushableQuestsNative() end
            end)
            shareMenu:CreateButton(L.MENU_CHAT_MISSING_QUESTS, function()
                if ns.PartyChatAssistService then ns.PartyChatAssistService:ShareMissingQuestsToChat() end
            end)
            shareMenu:CreateButton(L.MENU_CHAT_PLAN_CHECK, function()
                if ns.PartyChatAssistService then ns.PartyChatAssistService:SharePlanCheckToChat() end
            end)
        end
        local prefs = ns.Store:Get("prefs") or {}
        local scoped = prefs.scopeToActivePlan == true
        root:CreateButton(scoped and L.MENU_SCOPE_PLAN_ON or L.MENU_SCOPE_PLAN_OFF, function()
            local nextVal = not scoped
            if ns.db then ns.db.scopeToActivePlan = nextVal end
            ns.Store:Patch("prefs", { scopeToActivePlan = nextVal }, false, true)
            ns.Logger:Info(nextVal and L.CHAT_SCOPE_PLAN_ON or L.CHAT_SCOPE_PLAN_OFF, false)
        end)
        root:CreateButton(L.MENU_TEST, function()
            if ns.SyncService then ns.SyncService:RunLoopbackTest() end
        end)
        root:CreateDivider()
        root:CreateButton(L.MENU_SETTINGS, function()
            if ns.Platform and ns.Platform.Time and type(ns.Platform.Time.After) == "function" then
                ns.Platform.Time:After(0, function()
                    if ns.SettingsPanel then ns.SettingsPanel:Open() end
                end)
            elseif ns.SettingsPanel then
                ns.SettingsPanel:Open()
            end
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
    if self.button.statusDot then
        if ns.Scheduler and ns.Scheduler:HasQueuedCombat() then
            T:Tint(self.button.statusDot, "amber", 1)
            self.button.statusDot:Show()
        elseif ns.Platform.Group:IsInParty() then
            T:Tint(self.button.statusDot, "emerald", 1)
            self.button.statusDot:Show()
        else
            self.button.statusDot:Hide()
        end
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
    if type(btn.CreateMaskTexture) == "function" then
        local mask = btn:CreateMaskTexture()
        mask:SetAllPoints(icon)
        mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        icon:AddMaskTexture(mask)
    end

    local border = btn:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    local dot = btn:CreateTexture(nil, "OVERLAY")
    dot:SetSize(9, 9)
    dot:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -3, 3)
    dot:SetTexture(T.MEDIA.beadDot)
    btn.statusDot = dot

    local prefs = ns.Store:Get("prefs") or {}
    ApplyAngle(btn, prefs.minimapAngle or 205)

    -- Attach OnUpdate ONLY while actively dragging (zero idle per-frame cost).
    btn:SetScript("OnDragStart", function(selfBtn)
        selfBtn:SetScript("OnUpdate", function(dragBtn)
            if type(GetCursorPosition) ~= "function" then
                return
            end
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale() or 1
            if not mx or not my or not cx or not cy then
                return
            end
            local angle = math.deg(math.atan2((cy / scale) - my, (cx / scale) - mx)) % 360
            if ns.db then
                ns.db.minimapAngle = angle
            end
            ApplyAngle(dragBtn, angle)
        end)
    end)
    btn:SetScript("OnDragStop", function(selfBtn)
        selfBtn:SetScript("OnUpdate", nil)
    end)
    btn:SetScript("OnHide", function(selfBtn)
        selfBtn:SetScript("OnUpdate", nil)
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
