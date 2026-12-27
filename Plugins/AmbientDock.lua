local _, ns = ...

-- Optional Plugin: Compact floating Ambient Co-op Dock (only visible in party when Hub is closed).
local AmbientDockPlugin = {
    deps = { "Store", "EventBus", "SyncService", "ChainService" },
    frame = nil,
}
ns.AmbientDockPlugin = AmbientDockPlugin

local T = ns.Tokens
local K = ns.Kit

function AmbientDockPlugin:EnsureFrame()
    if self.frame then
        return self.frame
    end
    local db = ns.db or ns.Schema.DEFAULTS
    local f = CreateFrame("Frame", "PartySyncAmbientDock", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(210, 32)
    f:SetPoint("TOP", UIParent, "TOP", db.dockX or -220, db.dockY or -120)
    f:SetFrameStrata("MEDIUM")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    K:ApplyWindowChrome(f)

    f:SetScript("OnDragStart", function()
        if not ns.Platform.Combat:InLockdown() then f:StartMoving() end
    end)
    f:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        local _, _, _, x, y = f:GetPoint(1)
        if ns.db then
            ns.db.dockX = ns.Schema.SafeDimension(x or -220, -220, -2000, 2000)
            ns.db.dockY = ns.Schema.SafeDimension(y or -120, -120, -2000, 2000)
        end
    end)

    local dot = f:CreateTexture(nil, "OVERLAY")
    dot:SetSize(10, 10)
    dot:SetPoint("LEFT", f, "LEFT", 9, 0)
    dot:SetTexture(T.MEDIA.beadDot)
    f.dot = dot

    local text = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    text:SetPoint("LEFT", dot, "RIGHT", 6, 0)
    text:SetText(ns.L.DOCK_TITLE)
    T:Text(text, "ivory")
    f.text = text

    local syncBtn = K:CreateButton(f, { text = "Sync", variant = "primary", width = 46, height = 20 })
    syncBtn:SetPoint("RIGHT", f, "RIGHT", -6, 0)
    syncBtn:SetScript("OnClick", function()
        if ns.SyncService then ns.SyncService:ActionForRole() end
    end)
    f.syncBtn = syncBtn

    local openBtn = CreateFrame("Button", nil, f)
    openBtn:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    openBtn:SetPoint("BOTTOMRIGHT", syncBtn, "BOTTOMLEFT", -2, 0)
    openBtn:RegisterForDrag("LeftButton")
    openBtn:SetScript("OnDragStart", function()
        if not ns.Platform.Combat:InLockdown() then f:StartMoving() end
    end)
    openBtn:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        local _, _, _, x, y = f:GetPoint(1)
        if ns.db then
            ns.db.dockX = ns.Schema.SafeDimension(x or -220, -220, -2000, 2000)
            ns.db.dockY = ns.Schema.SafeDimension(y or -120, -120, -2000, 2000)
        end
    end)
    openBtn:SetScript("OnClick", function()
        if ns.HubView then ns.HubView:Toggle() end
    end)

    self.frame = f
    return f
end

function AmbientDockPlugin:Refresh()
    local prefs = ns.Store:Get("prefs") or {}
    local ui = ns.Store:Get("ui") or {}
    local show = prefs.enabled ~= false
        and prefs.enableAmbientDock ~= false
        and ns.Platform.Group:IsInParty()
        and not ui.hubOpen

    if not show then
        if self.frame then self.frame:Hide() end
        return
    end

    local f = self:EnsureFrame()
    local g = ns.Store:Get("analysis").guided
    local aligned = g and g.syncedCount or 1
    local total = g and g.totalCount or 1
    local gapCount = g and g.gapCount or 0
    f.text:SetText(string.format("%d/%d synced%s", aligned, total, gapCount > 0 and (" · " .. gapCount .. " gap") or ""))
    T:Tint(f.dot, (gapCount > 0) and "amber" or "emerald", 1)
    local sess = ns.Store:Get("session") or {}
    local isEffLead = sess.isLeader == true
    local label = isEffLead and "Sync" or ((sess.wowLeaderNoAddon and sess.canOfferLead) and "Lead" or "Ask")
    f.syncBtn:SetLabelText(label)
    f:Show()
end

function AmbientDockPlugin:OnInit()
    ns.Store:Subscribe("session", self, function() AmbientDockPlugin:Refresh() end)
    ns.Store:Subscribe("analysis", self, function() AmbientDockPlugin:Refresh() end)
    ns.Store:Subscribe("ui", self, function() AmbientDockPlugin:Refresh() end)
    ns.Store:Subscribe("prefs", self, function() AmbientDockPlugin:Refresh() end)
end

function AmbientDockPlugin:OnWake()
    self:Refresh()
end

function AmbientDockPlugin:OnSleep()
    if self.frame then self.frame:Hide() end
end

ns.Kernel:Register("AmbientDockPlugin", AmbientDockPlugin)
