local _, ns = ...

-- Reusable Read-Only C_Map Tile Preview Widget with pulsing waypoint pin & member mini-portraits.
-- Zero WorldMapFrame mutation; live position tick runs ONLY while the widget is shown.
local MapWidget = {}
ns.MapWidget = MapWidget

local T = ns.Tokens
local TICK_INTERVAL = 0.75
local FIT_MARGIN = 60

local function Clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function ComputeView(layer, viewW, viewH, wx, wy, px, py, zoom)
    local lw, lh = layer.layerWidth, layer.layerHeight
    local cover = math.max(viewW / lw, viewH / lh)
    local scale = math.max(cover, zoom or 0.72)
    local cx, cy = wx * lw, wy * lh
    if px and py then
        local needW = math.max(1, math.abs(px - wx) * lw + FIT_MARGIN * 2)
        local needH = math.max(1, math.abs(py - wy) * lh + FIT_MARGIN * 2)
        local fit = math.min(viewW / needW, viewH / needH)
        if fit >= cover then
            scale = math.min(scale, fit)
            cx, cy = ((wx + px) * 0.5) * lw, ((wy + py) * 0.5) * lh
        end
    end
    local vw, vh = viewW / scale, viewH / scale
    local left = math.max(0, Clamp(cx - vw * 0.5, 0, lw - vw))
    local top = math.max(0, Clamp(cy - vh * 0.5, 0, lh - vh))
    return { left = left, top = top, right = left + vw, bottom = top + vh, scale = scale }
end

function MapWidget:Create(parent)
    local w = CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    w:SetHeight(190)
    ns.Kit:ApplyWell(w)
    w.elapsed = 0
    w.zoom = 0.72
    w.currentWP = nil
    w.currentView = nil

    local canvas = CreateFrame("Frame", nil, w)
    canvas:SetPoint("TOPLEFT", w, "TOPLEFT", 2, -2)
    canvas:SetPoint("BOTTOMRIGHT", w, "BOTTOMRIGHT", -2, 2)
    canvas:SetClipsChildren(true)
    w.canvas = canvas

    local emptyText = canvas:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    emptyText:SetPoint("CENTER", canvas, "CENTER", 0, 0)
    emptyText:SetText(ns.L.MAP_NO_WAYPOINT)
    T:Text(emptyText, "muted")
    w.emptyText = emptyText

    local pinHalo = canvas:CreateTexture(nil, "OVERLAY")
    pinHalo:SetSize(28, 28)
    pinHalo:SetTexture(T.MEDIA.beadGlow)
    pinHalo:SetBlendMode("ADD")
    T:Tint(pinHalo, "gold", 0.75)
    pinHalo:Hide()
    w.pinHalo = pinHalo

    local pin = canvas:CreateTexture(nil, "OVERLAY")
    pin:SetSize(12, 12)
    pin:SetTexture(T.MEDIA.beadDot)
    T:Tint(pin, "gold", 1.0)
    pin:Hide()
    w.pin = pin

    w.tilePool = ns.Kit:CreatePool(function(p)
        return p:CreateTexture(nil, "BACKGROUND")
    end)

    w.dotPool = ns.Kit:CreatePool(function(p)
        local b = CreateFrame("Button", nil, p)
        b:SetSize(18, 18)
        b:SetFrameLevel((p:GetFrameLevel() or 1) + 5)

        local portrait = b:CreateTexture(nil, "ARTWORK")
        portrait:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
        portrait:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
        portrait:SetTexture(T.MEDIA.icon)
        b.portrait = portrait

        local ring = b:CreateTexture(nil, "OVERLAY")
        ring:SetAllPoints(b)
        ring:SetTexture(T.MEDIA.beadRing)
        b.ring = ring

        b:SetScript("OnEnter", function(selfBtn)
            if not GameTooltip or not selfBtn._tipName then return end
            GameTooltip:SetOwner(selfBtn, "ANCHOR_RIGHT")
            GameTooltip:AddLine(selfBtn._tipName, selfBtn._r or 1, selfBtn._g or 1, selfBtn._b or 1)
            if selfBtn._tipSub then
                GameTooltip:AddLine(selfBtn._tipSub, T:RGB("muted"))
            end
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function()
            if GameTooltip then GameTooltip:Hide() end
        end)
        return b
    end)

    function w:UpdateMemberDots()
        local wp = self.currentWP
        local view = self.currentView
        local layer = self.currentLayer
        self.dotPool:Begin()
        if wp and view and layer and ns.Platform and ns.Platform.Map then
            local units = { { unit = "player", name = ns.L.YOU, classToken = ns.Platform.Group:GetUnitClass("player") } }
            for _, pm in ipairs(ns.Platform.Group:GetPartyUnits()) do
                units[#units + 1] = pm
            end
            local lw, lh = layer.layerWidth, layer.layerHeight
            for _, u in ipairs(units) do
                local ux, uy = ns.Platform.Map:GetUnitPosition(wp.mapID, u.unit)
                if ux and uy then
                    local sx = (ux * lw - view.left) * view.scale
                    local sy = (uy * lh - view.top) * view.scale
                    local cw, ch = self.canvas:GetWidth() or 0, self.canvas:GetHeight() or 0
                    if sx >= 0 and sx <= cw and sy >= 0 and sy <= ch then
                        local dot = self.dotPool:Acquire(self.canvas)
                        dot:ClearAllPoints()
                        dot:SetPoint("CENTER", self.canvas, "TOPLEFT", sx, -sy)
                        ns.Platform.Portrait:SetUnitPortrait(dot.portrait, u.unit, T.MEDIA.icon)
                        local r, g, b = ns.Platform.Group:GetClassRGB(u.classToken)
                        dot.ring:SetVertexColor(r, g, b, 1)
                        dot._tipName = u.name
                        dot._tipSub = string.format("%.1f, %.1f", ux * 100, uy * 100)
                        dot._r, dot._g, dot._b = r, g, b
                    end
                end
            end
        end
        self.dotPool:End()
    end

    function w:SetWaypoint(wp)
        self.currentWP = wp
        local viewW = self.canvas:GetWidth() or 320
        local viewH = self.canvas:GetHeight() or 180
        if viewW < 10 then viewW = 320 end
        if viewH < 10 then viewH = 180 end

        self.tilePool:Begin()
        if not wp or (wp.mapID or 0) <= 0 then
            self.tilePool:End()
            self.dotPool:Begin()
            self.dotPool:End()
            self.pin:Hide()
            self.pinHalo:Hide()
            self.emptyText:SetText(ns.L.MAP_NO_WAYPOINT)
            self.emptyText:Show()
            self.currentView = nil
            self.currentLayer = nil
            self:SyncTick()
            return
        end

        local layer, textures = ns.Platform.Map:GetArt(wp.mapID)
        if not layer or not textures then
            self.tilePool:End()
            self.dotPool:Begin()
            self.dotPool:End()
            self.pin:Hide()
            self.pinHalo:Hide()
            self.emptyText:SetText(ns.L.MAP_NO_TILES)
            self.emptyText:Show()
            self.currentView = nil
            self.currentLayer = nil
            self:SyncTick()
            return
        end

        self.emptyText:Hide()
        local px, py = ns.Platform.Map:GetUnitPosition(wp.mapID, "player")
        local view = ComputeView(layer, viewW, viewH, wp.x or 0.5, wp.y or 0.5, px, py, self.zoom)
        self.currentView = view
        self.currentLayer = layer

        local tw, th = layer.tileWidth, layer.tileHeight
        local cols = math.ceil(layer.layerWidth / tw)
        local rows = math.ceil(layer.layerHeight / th)
        for row = 1, rows do
            for col = 1, cols do
                local texID = textures[(row - 1) * cols + col]
                if texID then
                    local tx0, ty0 = (col - 1) * tw, (row - 1) * th
                    local tx1, ty1 = math.min(col * tw, layer.layerWidth), math.min(row * th, layer.layerHeight)
                    if tx1 > view.left and tx0 < view.right and ty1 > view.top and ty0 < view.bottom then
                        local tex = self.tilePool:Acquire(self.canvas)
                        tex:SetTexture(texID)
                        tex:ClearAllPoints()
                        tex:SetPoint("TOPLEFT", self.canvas, "TOPLEFT", (tx0 - view.left) * view.scale, -(ty0 - view.top) * view.scale)
                        tex:SetSize((tx1 - tx0) * view.scale, (ty1 - ty0) * view.scale)
                    end
                end
            end
        end
        self.tilePool:End()

        local sx = ((wp.x or 0.5) * layer.layerWidth - view.left) * view.scale
        local sy = ((wp.y or 0.5) * layer.layerHeight - view.top) * view.scale
        self.pin:ClearAllPoints()
        self.pin:SetPoint("CENTER", self.canvas, "TOPLEFT", sx, -sy)
        self.pin:Show()
        self.pinHalo:ClearAllPoints()
        self.pinHalo:SetPoint("CENTER", self.canvas, "TOPLEFT", sx, -sy)
        self.pinHalo:Show()

        self:UpdateMemberDots()
        self:SyncTick()
    end

    local function OnMapUpdate(selfW, dt)
        selfW.elapsed = (selfW.elapsed or 0) + (dt or 0)
        if selfW.elapsed >= TICK_INTERVAL then
            selfW.elapsed = 0
            selfW:UpdateMemberDots()
        end
    end

    function w:SyncTick()
        if self.currentWP ~= nil and (type(self.IsShown) ~= "function" or self:IsShown()) then
            self:SetScript("OnUpdate", OnMapUpdate)
        else
            self:SetScript("OnUpdate", nil)
        end
    end

    w:SetScript("OnShow", function(selfW)
        selfW:SyncTick()
    end)
    w:SetScript("OnHide", function(selfW)
        selfW:SetScript("OnUpdate", nil)
    end)

    w:SetScript("OnSizeChanged", function(selfW)
        if selfW.currentWP then
            selfW:SetWaypoint(selfW.currentWP)
        end
    end)

    return w
end
