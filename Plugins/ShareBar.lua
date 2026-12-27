local _, ns = ...

-- Optional Plugin: Compact draggable Chat Share Bar (sized to sit neatly near chat).
local ShareBarPlugin = {
    deps = { "Store", "EventBus", "PartyChatAssistService" },
    frame = nil,
}
ns.ShareBarPlugin = ShareBarPlugin

local T = ns.Tokens
local K = ns.Kit

ShareBarPlugin.BUTTON_DEFS = {
    {
        key = "next",
        labelKey = "SHAREBAR_BTN_NEXT",
        tipKey = "SHAREBAR_TIP_NEXT",
        width = 42,
        variant = "primary",
        onClick = function()
            if ns.PartyChatAssistService then
                ns.PartyChatAssistService:ShareNextQuestAndDestination()
            end
        end,
    },
    {
        key = "quest",
        labelKey = "SHAREBAR_BTN_QUEST",
        tipKey = "SHAREBAR_TIP_QUEST",
        width = 44,
        onClick = function()
            if ns.PartyChatAssistService then
                ns.PartyChatAssistService:ShareNextQuest()
            end
        end,
    },
    {
        key = "dest",
        labelKey = "SHAREBAR_BTN_DEST",
        tipKey = "SHAREBAR_TIP_DEST",
        width = 38,
        onClick = function()
            if ns.PartyChatAssistService then
                ns.PartyChatAssistService:ShareNextDestination()
            end
        end,
    },
    {
        key = "way",
        labelKey = "SHAREBAR_BTN_WAY",
        tipKey = "SHAREBAR_TIP_WAY",
        width = 38,
        onClick = function()
            if ns.PartyChatAssistService then
                ns.PartyChatAssistService:ShareQuestieWay()
            end
        end,
    },
    {
        key = "here",
        labelKey = "SHAREBAR_BTN_HERE",
        tipKey = "SHAREBAR_TIP_HERE",
        width = 38,
        onClick = function()
            if ns.PartyChatAssistService then
                ns.PartyChatAssistService:ShareMyLocation()
            end
        end,
    },
    {
        key = "plan",
        labelKey = "SHAREBAR_BTN_PLAN",
        tipKey = "SHAREBAR_TIP_PLAN",
        width = 38,
        onClick = function()
            if ns.PartyChatAssistService then
                ns.PartyChatAssistService:SharePlanCheckToChat()
            end
        end,
    },
    {
        key = "push",
        labelKey = "SHAREBAR_BTN_PUSH",
        tipKey = "SHAREBAR_TIP_PUSH",
        width = 40,
        onClick = function()
            if ns.PartyChatAssistService then
                ns.PartyChatAssistService:SharePushableQuestsNative()
            end
        end,
    },
}

function ShareBarPlugin:IsVisible()
    local prefs = (ns.Store and ns.Store:Get("prefs")) or ns.db or {}
    if prefs.enabled == false or prefs.enableShareBar == false then
        return false
    end
    if prefs.hideUIWhenSolo == true and not (ns.Platform and ns.Platform.Group and ns.Platform.Group:IsInParty()) then
        return false
    end
    return true
end

function ShareBarPlugin:SavePosition(frame)
    if not frame then
        return
    end
    local left = frame:GetLeft()
    local bottom = frame:GetBottom()
    if type(left) ~= "number" or type(bottom) ~= "number" then
        return
    end
    local bounds = ns.Schema.DIMENSION_BOUNDS
    local bx = ns.Schema.SafeDimension(left, 32, bounds.shareBarX[1], bounds.shareBarX[2])
    local by = ns.Schema.SafeDimension(bottom, 185, bounds.shareBarY[1], bounds.shareBarY[2])
    if ns.db then
        ns.db.shareBarX = bx
        ns.db.shareBarY = by
    end
    frame:ClearAllPoints()
    frame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", bx, by)
end

function ShareBarPlugin:EnsureFrame()
    if self.frame then
        return self.frame
    end
    if type(CreateFrame) ~= "function" then
        return nil
    end
    local L = ns.L
    local db = ns.db or ns.Schema.DEFAULTS
    local f = CreateFrame("Frame", "PartySyncShareBar", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetHeight(26)
    f:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", db.shareBarX or 32, db.shareBarY or 185)
    f:SetFrameStrata("MEDIUM")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    K:ApplyWindowChrome(f)

    local function StartDrag()
        if not (ns.Platform and ns.Platform.Combat and ns.Platform.Combat:InLockdown()) then
            f:StartMoving()
        end
    end
    local function StopDrag()
        f:StopMovingOrSizing()
        ShareBarPlugin:SavePosition(f)
    end

    f:SetScript("OnDragStart", StartDrag)
    f:SetScript("OnDragStop", StopDrag)

    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(18, 18)
    grip:SetPoint("LEFT", f, "LEFT", 5, 0)
    grip:RegisterForClicks("RightButtonUp")
    grip:RegisterForDrag("LeftButton")
    grip:SetScript("OnDragStart", StartDrag)
    grip:SetScript("OnDragStop", StopDrag)
    grip:SetScript("OnClick", function(selfBtn, mouseButton)
        if mouseButton == "RightButton" and ns.MinimapButton then
            ns.MinimapButton:OpenMenu(selfBtn)
        end
    end)
    grip:SetScript("OnEnter", function(selfBtn)
        if not GameTooltip then return end
        GameTooltip:SetOwner(selfBtn, "ANCHOR_TOP")
        GameTooltip:AddLine(L.ADDON_TITLE, T:RGB("gold"))
        GameTooltip:AddLine(L.SHAREBAR_TIP_DRAG, T:RGB("ivory"))
        GameTooltip:Show()
    end)
    grip:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
    local gripIcon = grip:CreateTexture(nil, "ARTWORK")
    gripIcon:SetAllPoints(grip)
    gripIcon:SetTexture(T.MEDIA.icon)
    f.grip = grip

    local xOffset = 5 + 18 + 4
    f.buttons = {}
    for _, def in ipairs(self.BUTTON_DEFS) do
        local btn = K:CreateButton(f, {
            text = L[def.labelKey],
            variant = def.variant or "secondary",
            width = def.width,
            height = 18,
        })
        btn:SetPoint("LEFT", f, "LEFT", xOffset, 0)
        local clickFn = def.onClick
        local tipTitle = L[def.labelKey]
        local tipBody = L[def.tipKey]
        btn:SetScript("OnClick", function()
            clickFn()
        end)
        btn:SetScript("OnEnter", function(selfBtn)
            if not GameTooltip then return end
            GameTooltip:SetOwner(selfBtn, "ANCHOR_TOP")
            GameTooltip:AddLine(tipTitle, T:RGB("gold"))
            GameTooltip:AddLine(tipBody, T:RGB("ivory"))
            GameTooltip:Show()
        end)
        btn:SetScript("OnLeave", function()
            if GameTooltip then GameTooltip:Hide() end
        end)
        f.buttons[def.key] = btn
        xOffset = xOffset + def.width + 3
    end

    local closeBtn = K:CreateButton(f, {
        text = L.BTN_CLOSE,
        width = 18,
        height = 18,
    })
    closeBtn:SetPoint("LEFT", f, "LEFT", xOffset, 0)
    closeBtn:SetScript("OnClick", function()
        ShareBarPlugin:SetVisible(false, true)
    end)
    closeBtn:SetScript("OnEnter", function(selfBtn)
        if not GameTooltip then return end
        GameTooltip:SetOwner(selfBtn, "ANCHOR_TOP")
        GameTooltip:AddLine(L.SHAREBAR_TIP_CLOSE, T:RGB("muted"))
        GameTooltip:Show()
    end)
    closeBtn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
    f.closeBtn = closeBtn

    f:SetWidth(xOffset + 18 + 6)
    self.frame = f
    return f
end

function ShareBarPlugin:SetVisible(flag, announce)
    local val = (flag == true)
    if ns.db then
        ns.db.enableShareBar = val
    end
    if ns.Store then
        ns.Store:Patch("prefs", { enableShareBar = val }, false, true)
    end
    self:Refresh()
    if announce and ns.Logger then
        ns.Logger:Info(val and ns.L.CHAT_SHAREBAR_SHOWN or ns.L.CHAT_SHAREBAR_HIDDEN, false)
    end
end

function ShareBarPlugin:Toggle(announce)
    local prefs = (ns.Store and ns.Store:Get("prefs")) or ns.db or {}
    local cur = (prefs.enableShareBar ~= false)
    self:SetVisible(not cur, announce)
end

function ShareBarPlugin:Refresh()
    if self:IsVisible() then
        local f = self:EnsureFrame()
        if f then f:Show() end
    elseif self.frame then
        self.frame:Hide()
    end
end

function ShareBarPlugin:OnInit()
    ns.Store:Subscribe("prefs", self, function() ShareBarPlugin:Refresh() end)
    ns.Store:Subscribe("session", self, function() ShareBarPlugin:Refresh() end)
    ns.EventBus:Subscribe("KERNEL_STATE", self, function() ShareBarPlugin:Refresh() end)
    self:Refresh()
end

function ShareBarPlugin:OnWake()
    self:Refresh()
end

function ShareBarPlugin:OnSleep()
    self:Refresh()
end

ns.Kernel:Register("ShareBarPlugin", ShareBarPlugin)
