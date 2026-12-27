local _, ns = ...

-- Composable Chronicle-styled UI Kit with object pooling, auto-reflow ScrollViewport,
-- layered circular chain beads, live class-ring portraits, and Forever gamepad helpers.
local Kit = {}
ns.Kit = Kit

local T = ns.Tokens

local BACKDROP_1PX = {
    bgFile = "Interface\\Buttons\\WHITE8x8",
    edgeFile = "Interface\\Buttons\\WHITE8x8",
    edgeSize = 1,
    insets = { left = 1, right = 1, top = 1, bottom = 1 },
}

----------------------------------------------------------------------------
-- Generic Frame / Widget Pool (zero allocations inside Refresh / Render)
----------------------------------------------------------------------------

function Kit:CreatePool(createFn, resetFn)
    local pool = { items = {}, active = 0 }

    function pool:Begin()
        self.active = 0
    end

    function pool:Acquire(parent)
        self.active = self.active + 1
        local idx = self.active
        local obj = self.items[idx]
        if not obj then
            obj = createFn(parent, idx)
            self.items[idx] = obj
        end
        if obj.ClearAllPoints then
            obj:ClearAllPoints()
        end
        if resetFn then
            resetFn(obj)
        end
        if obj.Show then
            obj:Show()
        end
        return obj, idx
    end

    function pool:End()
        for i = self.active + 1, #self.items do
            local obj = self.items[i]
            if obj and obj.Hide then
                obj:Hide()
            end
        end
    end

    function pool:GetActiveCount()
        return self.active
    end

    return pool
end

----------------------------------------------------------------------------
-- Chrome Surfaces (using Tokens exclusively)
----------------------------------------------------------------------------

function Kit:ApplySurface(frame, bgToken, edgeToken, accentToken)
    if not frame or type(frame.SetBackdrop) ~= "function" then
        return
    end
    frame:SetBackdrop(BACKDROP_1PX)
    frame:SetBackdropColor(T:RGBA(bgToken or "ground"))
    frame:SetBackdropBorderColor(T:RGBA(edgeToken or "brass"))

    if accentToken then
        if not frame._psAccent then
            local bar = frame:CreateTexture(nil, "OVERLAY")
            bar:SetWidth(3)
            bar:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
            bar:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 1, 1)
            frame._psAccent = bar
        end
        T:Fill(frame._psAccent, accentToken)
        frame._psAccent:Show()
    elseif frame._psAccent then
        frame._psAccent:Hide()
    end
end

function Kit:ApplyWindowChrome(frame)
    self:ApplySurface(frame, "ground", "brass")
end

function Kit:ApplyWell(frame)
    self:ApplySurface(frame, "well", "divider")
end

function Kit:ApplyCard(frame, active)
    if active then
        self:ApplySurface(frame, "cardActive", "brassBright", "goldSoft")
    else
        self:ApplySurface(frame, "card", "divider", nil)
    end
end

----------------------------------------------------------------------------
-- Buttons & Pills
----------------------------------------------------------------------------

function Kit:CreateButton(parent, opts)
    opts = opts or {}
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local btn = CreateFrame("Button", opts.name, parent, template)
    btn:SetHeight(opts.height or 24)
    btn:SetWidth(opts.width or 96)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    local variant = opts.variant or "secondary"
    if variant == "primary" then
        self:ApplySurface(btn, "btnPrimary", "brassBright")
    elseif variant == "pill" then
        self:ApplySurface(btn, "slateBg", "divider")
    else
        self:ApplySurface(btn, "btnSecondary", "brass")
    end

    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
    hl:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
    T:Fill(hl, "highlight")

    local label = btn:CreateFontString(nil, "ARTWORK", opts.font or "GameFontNormalSmall")
    label:SetPoint("CENTER", btn, "CENTER", 0, 0)
    label:SetText(opts.text or "")
    T:Text(label, (variant == "primary") and "btnPrimaryText" or "ivory")
    btn.label = label
    btn.variant = variant

    function btn:SetLabelText(text, tokenName)
        self.label:SetText(tostring(text or ""))
        if tokenName then
            T:Text(self.label, tokenName)
        end
    end

    function btn:SetActiveState(active)
        if active then
            Kit:ApplySurface(self, "cardActive", "brassBright")
            T:Text(self.label, "gold")
        elseif self.variant == "primary" then
            Kit:ApplySurface(self, "btnPrimary", "brassBright")
            T:Text(self.label, "btnPrimaryText")
        elseif self.variant == "pill" then
            Kit:ApplySurface(self, "slateBg", "divider")
            T:Text(self.label, "muted")
        else
            Kit:ApplySurface(self, "btnSecondary", "brass")
            T:Text(self.label, "ivory")
        end
    end

    function btn:SetFocusRing(on)
        if on then
            self:SetBackdropBorderColor(T:RGBA("padFocus"))
        else
            self:SetBackdropBorderColor(T:RGBA(self.variant == "primary" and "brassBright" or "brass"))
        end
    end

    return btn
end

----------------------------------------------------------------------------
-- Layered Circular Chain Bead (BeadDot + BeadRing + BeadGlow)
----------------------------------------------------------------------------

function Kit:CreateBead(parent, size)
    local sz = size or 18
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(sz, sz)

    local glow = f:CreateTexture(nil, "BACKGROUND")
    glow:SetPoint("CENTER", f, "CENTER", 0, 0)
    glow:SetSize(sz * 1.55, sz * 1.55)
    glow:SetTexture(T.MEDIA.beadGlow)
    glow:SetBlendMode("ADD")
    glow:Hide()
    f.glow = glow

    local dot = f:CreateTexture(nil, "ARTWORK")
    dot:SetPoint("CENTER", f, "CENTER", 0, 0)
    dot:SetSize(sz, sz)
    dot:SetTexture(T.MEDIA.beadDot)
    f.dot = dot

    local ring = f:CreateTexture(nil, "OVERLAY")
    ring:SetPoint("CENTER", f, "CENTER", 0, 0)
    ring:SetSize(sz, sz)
    ring:SetTexture(T.MEDIA.beadRing)
    f.ring = ring

    local num = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    num:SetPoint("CENTER", f, "CENTER", 0, 0)
    f.num = num

    function f:SetState(state, selected, stepText)
        local tok = T:StatusToken(state)
        T:Tint(self.dot, tok, (state == "locked") and 0.45 or 0.95)
        T:Tint(self.ring, selected and "gold" or tok, selected and 1.0 or 0.9)
        if selected or state == "missing" or state == "log" then
            T:Tint(self.glow, selected and "gold" or tok, selected and 0.65 or 0.35)
            self.glow:Show()
        else
            self.glow:Hide()
        end
        if stepText then
            self.num:SetText(tostring(stepText))
            self.num:Show()
        else
            self.num:Hide()
        end
    end

    return f
end

----------------------------------------------------------------------------
-- Live Circular Portrait Badge (SetPortraitTexture via Platform)
----------------------------------------------------------------------------

function Kit:CreatePortraitBadge(parent, size)
    local sz = size or 32
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(sz, sz)

    local tex = f:CreateTexture(nil, "ARTWORK")
    tex:SetPoint("TOPLEFT", f, "TOPLEFT", 2, -2)
    tex:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, 2)
    tex:SetTexture(T.MEDIA.icon)
    f.portrait = tex

    local ring = f:CreateTexture(nil, "OVERLAY")
    ring:SetAllPoints(f)
    ring:SetTexture(T.MEDIA.beadRing)
    f.ring = ring

    local dot = f:CreateTexture(nil, "OVERLAY")
    dot:SetSize(math.max(7, math.floor(sz * 0.30)), math.max(7, math.floor(sz * 0.30)))
    dot:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 1, -1)
    dot:SetTexture(T.MEDIA.beadDot)
    f.statusDot = dot

    local star = f:CreateTexture(nil, "OVERLAY")
    star:SetSize(12, 12)
    star:SetPoint("TOPLEFT", f, "TOPLEFT", -2, 2)
    star:SetTexture("Interface\\GroupFrame\\UI-Group-LeaderIcon")
    star:Hide()
    f.star = star

    function f:SetMember(member)
        if not member then
            return
        end
        if ns.Platform and ns.Platform.Portrait then
            ns.Platform.Portrait:SetUnitPortrait(self.portrait, member.unit, T.MEDIA.icon)
        end
        if ns.Platform and ns.Platform.Group then
            local r, g, b = ns.Platform.Group:GetClassRGB(member.classToken)
            self.ring:SetVertexColor(r, g, b, 1)
        end
        local sTok = T:StatusToken(member.syncStatus)
        T:Tint(self.statusDot, sTok, 1)
        if member.isSyncLeader or member.isLeader then
            self.star:Show()
        else
            self.star:Hide()
        end
    end

    return f
end

----------------------------------------------------------------------------
-- Auto-Reflowing ScrollViewport (Vertical or Horizontal drag/wheel)
----------------------------------------------------------------------------

function Kit:CreateScrollViewport(parent, opts)
    opts = opts or {}
    local horizontal = opts.horizontal == true
    local scroll = CreateFrame("ScrollFrame", opts.name, parent)
    scroll:EnableMouseWheel(true)

    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(opts.contentWidth or 400, opts.contentHeight or 200)
    scroll:SetScrollChild(content)
    scroll.content = content
    scroll.horizontal = horizontal

    local scrollBarTrack, scrollBarThumb
    if horizontal and opts.showScrollBar then
        scrollBarTrack = CreateFrame("Frame", nil, scroll)
        scrollBarTrack:SetHeight(5)
        scrollBarTrack:SetPoint("BOTTOMLEFT", scroll, "BOTTOMLEFT", 2, 1)
        scrollBarTrack:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", -2, 1)
        local trBg = scrollBarTrack:CreateTexture(nil, "BACKGROUND")
        trBg:SetAllPoints(scrollBarTrack)
        T:Fill(trBg, "black")
        scrollBarThumb = scrollBarTrack:CreateTexture(nil, "ARTWORK")
        scrollBarThumb:SetHeight(5)
        scrollBarThumb:SetPoint("LEFT", scrollBarTrack, "LEFT", 0, 0)
        T:Fill(scrollBarThumb, "brass")
        scrollBarTrack:Hide()
    end

    local function UpdateScrollBar()
        if not scrollBarTrack or not scrollBarThumb then
            return
        end
        local viewW = scroll:GetWidth() or 0
        local contW = content:GetWidth() or 0
        local maxS = contW - viewW
        if maxS <= 2 or viewW <= 8 then
            scrollBarTrack:Hide()
            return
        end
        scrollBarTrack:Show()
        local trackW = math.max(20, (scrollBarTrack:GetWidth() or (viewW - 4)))
        local ratio = math.max(0.12, math.min(1, viewW / contW))
        local thumbW = math.max(20, math.floor(trackW * ratio))
        local cur = math.max(0, math.min(maxS, scroll:GetHorizontalScroll() or 0))
        local offset = math.floor((cur / maxS) * (trackW - thumbW))
        scrollBarThumb:SetWidth(thumbW)
        scrollBarThumb:ClearAllPoints()
        scrollBarThumb:SetPoint("LEFT", scrollBarTrack, "LEFT", offset, 0)
    end

    local function ClampScroll()
        if horizontal then
            local maxS = math.max(0, (content:GetWidth() or 0) - (scroll:GetWidth() or 0))
            local cur = math.max(0, math.min(maxS, scroll:GetHorizontalScroll() or 0))
            scroll:SetHorizontalScroll(cur)
            UpdateScrollBar()
        else
            local maxS = math.max(0, (content:GetHeight() or 0) - (scroll:GetHeight() or 0))
            local cur = math.max(0, math.min(maxS, scroll:GetVerticalScroll() or 0))
            scroll:SetVerticalScroll(cur)
        end
    end

    function scroll:ScrollBy(delta)
        if horizontal then
            local maxS = math.max(0, (content:GetWidth() or 0) - (self:GetWidth() or 0))
            local nextPos = math.max(0, math.min(maxS, (self:GetHorizontalScroll() or 0) + delta))
            self:SetHorizontalScroll(nextPos)
            UpdateScrollBar()
        else
            local maxS = math.max(0, (content:GetHeight() or 0) - (self:GetHeight() or 0))
            local nextPos = math.max(0, math.min(maxS, (self:GetVerticalScroll() or 0) + delta))
            self:SetVerticalScroll(nextPos)
        end
    end

    function scroll:RefreshScrollBar()
        ClampScroll()
    end

    function scroll:SyncContentWidth()
        if not horizontal then
            local w = self:GetWidth() or 0
            if w > 4 then
                content:SetWidth(w)
            end
        end
        ClampScroll()
    end

    scroll:SetScript("OnMouseWheel", function(selfScroll, delta)
        selfScroll:ScrollBy(-(delta * (opts.wheelStep or 38)))
    end)

    scroll:SetScript("OnSizeChanged", function(selfScroll)
        selfScroll:SyncContentWidth()
    end)

    if horizontal and opts.draggable ~= false then
        scroll:EnableMouse(true)
        local dragging = false
        local startX, startScroll = 0, 0
        local function DragUpdate(selfScroll)
            if not dragging then
                selfScroll:SetScript("OnUpdate", nil)
                return
            end
            if type(IsMouseButtonDown) == "function" and not IsMouseButtonDown("LeftButton") then
                dragging = false
                selfScroll:SetScript("OnUpdate", nil)
                return
            end
            if type(GetCursorPosition) == "function" then
                local curX = GetCursorPosition()
                local scale = selfScroll:GetEffectiveScale() or 1
                local dx = (curX - startX) / math.max(0.01, scale)
                local maxS = math.max(0, (content:GetWidth() or 0) - (selfScroll:GetWidth() or 0))
                local nextPos = math.max(0, math.min(maxS, startScroll - dx))
                selfScroll:SetHorizontalScroll(nextPos)
                UpdateScrollBar()
            end
        end
        function scroll:StartDrag()
            if type(GetCursorPosition) == "function" then
                dragging = true
                startX = GetCursorPosition()
                startScroll = self:GetHorizontalScroll() or 0
                self:SetScript("OnUpdate", DragUpdate)
            end
        end
        function scroll:StopDrag()
            dragging = false
            self:SetScript("OnUpdate", nil)
        end
        scroll:SetScript("OnMouseDown", function(selfScroll, button)
            if button == "LeftButton" then
                selfScroll:StartDrag()
            end
        end)
        scroll:SetScript("OnMouseUp", function(selfScroll)
            selfScroll:StopDrag()
        end)
        scroll:SetScript("OnHide", function(selfScroll)
            selfScroll:StopDrag()
        end)
    end

    return scroll, content
end

----------------------------------------------------------------------------
-- Combat-Guarded Resize Grip (supports BOTTOMRIGHT and BOTTOMLEFT)
----------------------------------------------------------------------------

function Kit:CreateResizeGrip(frame, corner, onStop)
    local pt = corner or "BOTTOMRIGHT"
    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint(pt, frame, pt, 0, 0)
    grip:SetFrameLevel((frame:GetFrameLevel() or 1) + 12)

    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")

    local function ApplyCornerTexCoord(btn, cornerKey)
        local left, right = (cornerKey == "BOTTOMLEFT") and 1 or 0, (cornerKey == "BOTTOMLEFT") and 0 or 1
        local nTex = btn:GetNormalTexture()
        local hTex = btn:GetHighlightTexture()
        local pTex = btn:GetPushedTexture()
        if nTex then nTex:SetTexCoord(left, right, 0, 1) end
        if hTex then hTex:SetTexCoord(left, right, 0, 1) end
        if pTex then pTex:SetTexCoord(left, right, 0, 1) end
    end
    ApplyCornerTexCoord(grip, pt)

    grip:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" and ns.Platform and ns.Platform.UI then
            ns.Platform.UI:StartSizingSafe(frame, pt)
        end
    end)

    grip:SetScript("OnMouseUp", function()
        if type(frame.StopMovingOrSizing) == "function" then
            frame:StopMovingOrSizing()
        end
        if type(onStop) == "function" then
            onStop(frame:GetWidth(), frame:GetHeight())
        end
    end)

    function grip:SetCorner(newCorner)
        pt = newCorner or "BOTTOMRIGHT"
        self:ClearAllPoints()
        self:SetPoint(pt, frame, pt, 0, 0)
        ApplyCornerTexCoord(self, pt)
    end

    return grip
end

----------------------------------------------------------------------------
-- Keyboard + Forever Gamepad Input Helper
----------------------------------------------------------------------------

function Kit:BindNavigationKeys(frame, handlers)
    if not frame or type(handlers) ~= "table" then
        return
    end
    -- Do NOT call EnableKeyboard(true): UISpecialFrames handles Escape natively without
    -- combat taint or blocking WASD movement keys in combat.
    if type(frame.EnableGamePadButton) == "function" then
        frame:EnableGamePadButton(true)
    end

    local function HandlePad(selfFrame, key)
        local consumed = false
        if key == "PAD2" then
            if type(handlers.onBack) == "function" then
                consumed = handlers.onBack() == true
            end
        elseif key == "PADLSHOULDER" then
            if type(handlers.onPrevTab) == "function" then
                consumed = handlers.onPrevTab() == true
            end
        elseif key == "PADRSHOULDER" then
            if type(handlers.onNextTab) == "function" then
                consumed = handlers.onNextTab() == true
            end
        elseif key == "PAD3" then
            if type(handlers.onToggleDrawer) == "function" then
                consumed = handlers.onToggleDrawer() == true
            end
        elseif key == "PAD1" then
            if type(handlers.onConfirm) == "function" then
                consumed = handlers.onConfirm() == true
            end
        end
        if type(selfFrame.SetPropagateKeyboardInput) == "function"
            and not (ns.Platform and ns.Platform.Combat and ns.Platform.Combat:InLockdown()) then
            pcall(selfFrame.SetPropagateKeyboardInput, selfFrame, not consumed)
        end
    end

    frame:SetScript("OnGamePadButtonDown", HandlePad)
end
