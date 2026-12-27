local _, ns = ...

-- Flagship PartySync for Queston Hub Window.
-- Implements the approved Phase 1 mock-up: Header, Combat Banner, Party Roster Strip,
-- Guided Co-op Mode, Tactical Chain Board (horizontal drag/wheel bead timeline + progress matrix),
-- adaptive Keyboard/Gamepad footer, and resizable geometry.
local HubView = {
    deps = { "EventBus", "Store", "SessionService", "SyncService", "QuestDiffService", "ChainService", "InspectorDrawer" },
    frame = nil,
}
ns.HubView = HubView

local T = ns.Tokens
local K = ns.Kit

local function ShowPortraitTooltip(owner, member)
    if not GameTooltip or not member then return end
    local L = ns.L
    GameTooltip:SetOwner(owner, "ANCHOR_BOTTOMRIGHT")
    local r, g, b = ns.Platform.Group:GetClassRGB(member.classToken)
    local mr, mg, mb = T:RGB("muted")
    local ir, ig, ib = T:RGB("ivory")
    local gr, gg, gb = T:RGB("gold")
    GameTooltip:AddLine(member.name .. (member.isTempLeader and " (Temp Lead)" or (member.isLeader and " (Lead)" or "")), r, g, b)
    GameTooltip:AddDoubleLine(L.TIP_PROVIDER, tostring(member.providerName or "Native"), mr, mg, mb, ir, ig, ib)
    local planTxt = (member.plan and member.plan.title) or L.TIP_NO_PLAN
    if member.plan and member.plan.stop and member.plan.stop ~= "" then
        planTxt = planTxt .. " (" .. member.plan.stop .. ")"
    end
    GameTooltip:AddDoubleLine(L.TIP_PLAN, planTxt, mr, mg, mb, gr, gg, gb)
    local wpTxt = (member.waypoint and (member.waypoint.mapID or 0) > 0)
        and string.format("%s (%.1f, %.1f)", tostring(member.waypoint.title or ""), (member.waypoint.x or 0) * 100, (member.waypoint.y or 0) * 100)
        or L.TIP_NO_WP
    GameTooltip:AddDoubleLine(L.TIP_WAYPOINT, wpTxt, mr, mg, mb, ir, ig, ib)
    GameTooltip:AddDoubleLine(L.TIP_STATUS, tostring(member.statusLabel or ""), mr, mg, mb, ir, ig, ib)
    GameTooltip:Show()
end

function HubView:EnsureFrame()
    if self.frame then
        return self.frame
    end
    local L = ns.L
    local db = ns.db or ns.Schema.DEFAULTS
    local f = CreateFrame("Frame", "PartySyncHubFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    local isGuided = (ns.Store:Get("ui").mode == "guided")
    f:SetSize(isGuided and (db.guidedWidth or 520) or (db.hubWidth or 760), isGuided and (db.guidedHeight or 380) or (db.hubHeight or 560))
    f:SetPoint("CENTER", UIParent, "CENTER", -120, 40)
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    K:ApplyWindowChrome(f)
    ns.Platform.UI:MakeResizable(f, 420, 340, 1280, 880)

    -- Header Bar (draggable)
    local hdr = CreateFrame("Frame", nil, f)
    hdr:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    hdr:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    hdr:SetHeight(T.HEADER_H)
    hdr:EnableMouse(true)
    hdr:RegisterForDrag("LeftButton")
    hdr:SetScript("OnDragStart", function()
        if not ns.Platform.Combat:InLockdown() then f:StartMoving() end
    end)
    hdr:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        ns.InspectorDrawer:UpdateAnchor()
    end)
    local hdrBg = hdr:CreateTexture(nil, "BACKGROUND")
    hdrBg:SetAllPoints(hdr)
    T:Fill(hdrBg, "header")

    local icon = hdr:CreateTexture(nil, "ARTWORK")
    icon:SetSize(28, 28)
    icon:SetPoint("LEFT", hdr, "LEFT", 10, 0)
    icon:SetTexture(T.MEDIA.icon)

    local title = hdr:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 8, -1)
    title:SetText(L.ADDON_TITLE)
    T:Text(title, "gold")

    local subtitle = hdr:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
    T:Text(subtitle, "muted")
    f.subtitle = subtitle

    local capPill = hdr:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    capPill:SetPoint("LEFT", subtitle, "RIGHT", 6, 0)
    T:Text(capPill, "emerald")
    f.capPill = capPill

    local closeBtn = K:CreateButton(hdr, { text = L.BTN_CLOSE, width = 24, height = 22 })
    closeBtn:SetPoint("RIGHT", hdr, "RIGHT", -8, 0)
    closeBtn:SetScript("OnClick", function() HubView:Hide() end)

    local drawerBtn = K:CreateButton(hdr, { text = L.BTN_INSPECTOR_OPEN, width = 84, height = 22 })
    drawerBtn:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)
    drawerBtn:SetScript("OnClick", function()
        local cur = ns.Store:Get("ui").drawerOpen
        ns.Store:Patch("ui", { drawerOpen = not cur })
    end)
    f.drawerBtn = drawerBtn

    local tacBtn = K:CreateButton(hdr, { text = L.MODE_TACTICAL, width = 64, height = 22 })
    tacBtn:SetPoint("RIGHT", drawerBtn, "LEFT", -6, 0)
    tacBtn:SetScript("OnClick", function()
        ns.Store:Patch("ui", { mode = "tactical" })
        if ns.db then ns.db.mode = "tactical" end
    end)
    f.tacBtn = tacBtn

    local guideBtn = K:CreateButton(hdr, { text = L.MODE_GUIDED, width = 60, height = 22 })
    guideBtn:SetPoint("RIGHT", tacBtn, "LEFT", -2, 0)
    guideBtn:SetScript("OnClick", function()
        ns.Store:Patch("ui", { mode = "guided" })
        if ns.db then ns.db.mode = "guided" end
    end)
    f.guideBtn = guideBtn

    local hdrDiv = hdr:CreateTexture(nil, "OVERLAY")
    hdrDiv:SetHeight(1)
    hdrDiv:SetPoint("BOTTOMLEFT", hdr, "BOTTOMLEFT", 0, 0)
    hdrDiv:SetPoint("BOTTOMRIGHT", hdr, "BOTTOMRIGHT", 0, 0)
    T:Fill(hdrDiv, "divider")

    -- Combat Banner
    local combatBar = CreateFrame("Frame", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
    combatBar:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 10, -6)
    combatBar:SetPoint("TOPRIGHT", hdr, "BOTTOMRIGHT", -10, -6)
    combatBar:SetHeight(24)
    K:ApplySurface(combatBar, "azureBg", "azure")
    local cbText = combatBar:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    cbText:SetPoint("LEFT", combatBar, "LEFT", 8, 0)
    cbText:SetText(L.COMBAT_BANNER)
    T:Text(cbText, "azure")
    local cbCount = combatBar:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    cbCount:SetPoint("RIGHT", combatBar, "RIGHT", -8, 0)
    T:Text(cbCount, "gold")
    combatBar.count = cbCount
    combatBar:Hide()
    f.combatBar = combatBar

    -- Always-Visible Party Roster Strip
    local roster = CreateFrame("Frame", nil, f)
    roster:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 10, -8)
    roster:SetPoint("TOPRIGHT", hdr, "BOTTOMRIGHT", -10, -8)
    roster:SetHeight(64)
    f.roster = roster

    local rTitle = roster:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    rTitle:SetPoint("TOPLEFT", roster, "TOPLEFT", 0, 0)
    rTitle:SetText(L.ROSTER_TITLE)
    T:Text(rTitle, "muted")

    local rHint = roster:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    rHint:SetPoint("TOPRIGHT", roster, "TOPRIGHT", 0, 0)
    rHint:SetText(L.ROSTER_HINT)
    T:Text(rHint, "dim")

    local rCards = CreateFrame("Frame", nil, roster)
    rCards:SetPoint("TOPLEFT", roster, "TOPLEFT", 0, -16)
    rCards:SetPoint("BOTTOMRIGHT", roster, "BOTTOMRIGHT", 0, 0)
    f.rosterCards = rCards

    -- Footer Bar
    local ftr = CreateFrame("Frame", nil, f)
    ftr:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 1, 1)
    ftr:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    ftr:SetHeight(T.FOOTER_H)
    local ftrBg = ftr:CreateTexture(nil, "BACKGROUND")
    ftrBg:SetAllPoints(ftr)
    T:Fill(ftrBg, "header")
    local ftrText = ftr:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    ftrText:SetPoint("LEFT", ftr, "LEFT", 12, 0)
    ftrText:SetPoint("RIGHT", ftr, "RIGHT", -24, 0)
    ftrText:SetJustifyH("LEFT")
    T:Text(ftrText, "muted")
    f.footerText = ftrText

    -- Quick Sync Bar (always visible in both Guided and Tactical modes)
    local quickBar = CreateFrame("Frame", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
    quickBar:SetPoint("TOPLEFT", roster, "BOTTOMLEFT", 0, -6)
    quickBar:SetPoint("TOPRIGHT", roster, "BOTTOMRIGHT", 0, -6)
    quickBar:SetHeight(32)
    K:ApplyCard(quickBar, false)
    f.quickBar = quickBar

    local qSyncWP = K:CreateButton(quickBar, { text = L.BTN_SYNC_WP, variant = "primary", width = 116, height = 22 })
    qSyncWP:SetPoint("LEFT", quickBar, "LEFT", 8, 0)
    f.qSyncWP = qSyncWP

    local qSyncPlan = K:CreateButton(quickBar, { text = L.BTN_SYNC_PLAN, width = 90, height = 22 })
    qSyncPlan:SetPoint("LEFT", qSyncWP, "RIGHT", 6, 0)
    f.qSyncPlan = qSyncPlan

    local qSyncAll = K:CreateButton(quickBar, { text = L.BTN_SYNC_ALL, width = 82, height = 22 })
    qSyncAll:SetPoint("LEFT", qSyncPlan, "RIGHT", 6, 0)
    f.qSyncAll = qSyncAll

    local qStepDown = K:CreateButton(quickBar, { text = L.BTN_RELEASE_LEAD, width = 76, height = 22 })
    qStepDown:SetPoint("LEFT", qSyncAll, "RIGHT", 6, 0)
    qStepDown:SetScript("OnClick", function()
        if ns.SessionService then ns.SessionService:ReleaseSyncLead() end
    end)
    qStepDown:Hide()
    f.qStepDown = qStepDown

    local qHint = quickBar:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    qHint:SetPoint("LEFT", qSyncAll, "RIGHT", 10, 0)
    qHint:SetPoint("RIGHT", quickBar, "RIGHT", -8, 0)
    qHint:SetJustifyH("RIGHT")
    qHint:SetWordWrap(false)
    T:Text(qHint, "muted")
    f.qHint = qHint

    -- Main Body Container
    local body = CreateFrame("Frame", nil, f)
    body:SetPoint("TOPLEFT", quickBar, "BOTTOMLEFT", 0, -8)
    body:SetPoint("BOTTOMRIGHT", ftr, "TOPRIGHT", -10, 8)
    f.body = body

    ------------------------------------------------------------------------
    -- Guided Mode Pane
    ------------------------------------------------------------------------
    local guided = CreateFrame("Frame", nil, body)
    guided:SetAllPoints(body)
    f.guidedPane = guided

    local gBanner = CreateFrame("Frame", nil, guided, BackdropTemplateMixin and "BackdropTemplate" or nil)
    gBanner:SetPoint("TOPLEFT", guided, "TOPLEFT", 0, 0)
    gBanner:SetPoint("TOPRIGHT", guided, "TOPRIGHT", 0, 0)
    gBanner:SetHeight(72)
    K:ApplyWell(gBanner)

    local gAlignTitle = gBanner:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    gAlignTitle:SetPoint("TOPLEFT", gBanner, "TOPLEFT", 12, -10)
    T:Text(gAlignTitle, "gold")
    f.gAlignTitle = gAlignTitle

    local gAlignSub = gBanner:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    gAlignSub:SetPoint("TOPLEFT", gAlignTitle, "BOTTOMLEFT", 0, -4)
    gAlignSub:SetPoint("RIGHT", gBanner, "RIGHT", -12, 0)
    gAlignSub:SetJustifyH("LEFT")
    T:Text(gAlignSub, "muted")
    f.gAlignSub = gAlignSub

    local gBarBg = CreateFrame("Frame", nil, gBanner)
    gBarBg:SetPoint("BOTTOMLEFT", gBanner, "BOTTOMLEFT", 12, 10)
    gBarBg:SetPoint("BOTTOMRIGHT", gBanner, "BOTTOMRIGHT", -12, 10)
    gBarBg:SetHeight(8)
    local gbTex = gBarBg:CreateTexture(nil, "BACKGROUND")
    gbTex:SetAllPoints(gBarBg)
    T:Fill(gbTex, "black")
    local gFill = gBarBg:CreateTexture(nil, "ARTWORK")
    gFill:SetPoint("TOPLEFT", gBarBg, "TOPLEFT", 0, 0)
    gFill:SetPoint("BOTTOMLEFT", gBarBg, "BOTTOMLEFT", 0, 0)
    gFill:SetWidth(10)
    T:Fill(gFill, "emerald")
    f.gBarBg = gBarBg
    f.gBarFill = gFill

    local gPlanCard = CreateFrame("Frame", nil, guided, BackdropTemplateMixin and "BackdropTemplate" or nil)
    gPlanCard:SetPoint("TOPLEFT", gBanner, "BOTTOMLEFT", 0, -10)
    gPlanCard:SetPoint("BOTTOMRIGHT", guided, "BOTTOMRIGHT", 0, 44)
    K:ApplyCard(gPlanCard, false)

    local gpHdr = gPlanCard:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    gpHdr:SetPoint("TOPLEFT", gPlanCard, "TOPLEFT", 12, -10)
    gpHdr:SetText(L.GUIDED_PLAN_TITLE)
    T:Text(gpHdr, "goldSoft")

    local gpLines = gPlanCard:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    gpLines:SetPoint("TOPLEFT", gpHdr, "BOTTOMLEFT", 0, -8)
    gpLines:SetPoint("BOTTOMRIGHT", gPlanCard, "BOTTOMRIGHT", -12, 10)
    gpLines:SetJustifyH("LEFT")
    gpLines:SetJustifyV("TOP")
    gpLines:SetWordWrap(true)
    T:Text(gpLines, "ivory")
    f.gPlanLines = gpLines

    local gOpenTac = K:CreateButton(guided, { text = L.GUIDED_OPEN_TACTICAL, width = 148, height = 34 })
    gOpenTac:SetPoint("BOTTOMRIGHT", guided, "BOTTOMRIGHT", 0, 0)
    gOpenTac:SetScript("OnClick", function()
        ns.Store:Patch("ui", { mode = "tactical" })
        if ns.db then ns.db.mode = "tactical" end
    end)

    local gCTA = K:CreateButton(guided, { text = L.GUIDED_CTA_LEADER, variant = "primary", height = 34 })
    gCTA:SetPoint("BOTTOMLEFT", guided, "BOTTOMLEFT", 0, 0)
    gCTA:SetPoint("RIGHT", gOpenTac, "LEFT", -8, 0)
    gCTA:SetScript("OnClick", function()
        if ns.ChainService then ns.ChainService:ExecuteGuidedSync() end
    end)
    f.gCTA = gCTA

    ------------------------------------------------------------------------
    -- Tactical Mode Pane (Left Chain Rail + Right Bead Timeline & Matrix)
    ------------------------------------------------------------------------
    local tactical = CreateFrame("Frame", nil, body)
    tactical:SetAllPoints(body)
    f.tacticalPane = tactical

    local leftRail = CreateFrame("Frame", nil, tactical, BackdropTemplateMixin and "BackdropTemplate" or nil)
    leftRail:SetPoint("TOPLEFT", tactical, "TOPLEFT", 0, 0)
    leftRail:SetPoint("BOTTOMLEFT", tactical, "BOTTOMLEFT", 0, 0)
    leftRail:SetWidth(224)
    K:ApplyWell(leftRail)
    f.leftRail = leftRail

    local filterBar = CreateFrame("Frame", nil, leftRail)
    filterBar:SetPoint("TOPLEFT", leftRail, "TOPLEFT", 6, -6)
    filterBar:SetPoint("TOPRIGHT", leftRail, "TOPRIGHT", -6, -6)
    filterBar:SetHeight(22)
    f.chainFilterBar = filterBar

    local clScroll, clContent = K:CreateScrollViewport(leftRail, { contentWidth = 196, contentHeight = 200 })
    clScroll:SetPoint("TOPLEFT", filterBar, "BOTTOMLEFT", 0, -6)
    clScroll:SetPoint("BOTTOMRIGHT", leftRail, "BOTTOMRIGHT", -6, 6)
    f.chainListScroll = clScroll
    f.chainListContent = clContent

    -- Right Canvas
    local rightCanvas = CreateFrame("Frame", nil, tactical)
    rightCanvas:SetPoint("TOPLEFT", leftRail, "TOPRIGHT", 10, 0)
    rightCanvas:SetPoint("BOTTOMRIGHT", tactical, "BOTTOMRIGHT", 0, 0)
    f.rightCanvas = rightCanvas

    local chHeader = rightCanvas:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    chHeader:SetPoint("TOPLEFT", rightCanvas, "TOPLEFT", 0, -2)
    chHeader:SetPoint("RIGHT", rightCanvas, "RIGHT", -136, 0)
    chHeader:SetJustifyH("LEFT")
    T:Text(chHeader, "gold")
    f.chHeader = chHeader

    local chSub = rightCanvas:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    chSub:SetPoint("TOPLEFT", chHeader, "BOTTOMLEFT", 0, -2)
    T:Text(chSub, "muted")
    f.chSub = chSub

    local tlRight = K:CreateButton(rightCanvas, { text = ">", width = 22, height = 20 })
    tlRight:SetPoint("TOPRIGHT", rightCanvas, "TOPRIGHT", 0, -2)
    local tlLeft = K:CreateButton(rightCanvas, { text = "<", width = 22, height = 20 })
    tlLeft:SetPoint("RIGHT", tlRight, "LEFT", -3, 0)

    local scopeBtn = K:CreateButton(rightCanvas, { variant = "pill", text = L.BTN_PLAN_SCOPE_OFF, width = 76, height = 20 })
    scopeBtn:SetPoint("RIGHT", tlLeft, "LEFT", -6, 0)
    scopeBtn:SetScript("OnClick", function()
        local cur = (ns.Store:Get("prefs") or {}).scopeToActivePlan == true
        local nextVal = not cur
        if ns.db then ns.db.scopeToActivePlan = nextVal end
        ns.Store:Patch("prefs", { scopeToActivePlan = nextVal }, false, true)
        ns.Logger:Info(nextVal and L.CHAT_SCOPE_PLAN_ON or L.CHAT_SCOPE_PLAN_OFF, false)
    end)
    f.scopeBtn = scopeBtn

    local tlBox = CreateFrame("Frame", nil, rightCanvas, BackdropTemplateMixin and "BackdropTemplate" or nil)
    tlBox:SetPoint("TOPLEFT", rightCanvas, "TOPLEFT", 0, -38)
    tlBox:SetPoint("TOPRIGHT", rightCanvas, "TOPRIGHT", 0, -38)
    tlBox:SetHeight(86)
    K:ApplyWell(tlBox)

    local tlScroll, tlContent = K:CreateScrollViewport(tlBox, { horizontal = true, draggable = true, showScrollBar = true, contentWidth = 500, contentHeight = 72 })
    tlScroll:SetPoint("TOPLEFT", tlBox, "TOPLEFT", 4, -4)
    tlScroll:SetPoint("BOTTOMRIGHT", tlBox, "BOTTOMRIGHT", -4, 4)
    f.tlScroll = tlScroll
    f.tlContent = tlContent

    tlLeft:SetScript("OnClick", function() tlScroll:ScrollBy(-120) end)
    tlRight:SetScript("OnClick", function() tlScroll:ScrollBy(120) end)

    local stepBar = CreateFrame("Frame", nil, rightCanvas, BackdropTemplateMixin and "BackdropTemplate" or nil)
    stepBar:SetPoint("TOPLEFT", tlBox, "BOTTOMLEFT", 0, -6)
    stepBar:SetPoint("TOPRIGHT", tlBox, "BOTTOMRIGHT", 0, -6)
    stepBar:SetHeight(34)
    K:ApplyCard(stepBar, false)
    local stepText = stepBar:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    stepText:SetPoint("LEFT", stepBar, "LEFT", 8, 0)
    stepText:SetPoint("RIGHT", stepBar, "RIGHT", -96, 0)
    stepText:SetJustifyH("LEFT")
    stepText:SetWordWrap(false)
    T:Text(stepText, "ivory")
    f.stepText = stepText

    local stepWPBtn = K:CreateButton(stepBar, { text = L.BTN_SET_WP, width = 84, height = 22 })
    stepWPBtn:SetPoint("RIGHT", stepBar, "RIGHT", -6, 0)
    f.stepWPBtn = stepWPBtn

    -- Action Bar at bottom of rightCanvas
    local actBar = CreateFrame("Frame", nil, rightCanvas)
    actBar:SetPoint("BOTTOMLEFT", rightCanvas, "BOTTOMLEFT", 0, 0)
    actBar:SetPoint("BOTTOMRIGHT", rightCanvas, "BOTTOMRIGHT", 0, 0)
    actBar:SetHeight(26)

    local btnSyncChain = K:CreateButton(actBar, { text = L.BTN_SYNC_CATCHUP, variant = "primary", width = 136, height = 24 })
    btnSyncChain:SetPoint("LEFT", actBar, "LEFT", 0, 0)
    f.btnSyncChain = btnSyncChain

    local btnQueueWPs = K:CreateButton(actBar, { text = L.BTN_QUEUE_WPS, width = 134, height = 24 })
    btnQueueWPs:SetPoint("LEFT", btnSyncChain, "RIGHT", 6, 0)
    f.btnQueueWPs = btnQueueWPs

    local btnShareMiss = K:CreateButton(actBar, { text = string.format(L.BTN_SHARE_MISSING, 0), width = 108, height = 24 })
    btnShareMiss:SetPoint("LEFT", btnQueueWPs, "RIGHT", 6, 0)
    btnShareMiss:SetScript("OnClick", function()
        if ns.QuestDiffService then ns.QuestDiffService:ShareAllPushable() end
    end)
    f.btnShareMiss = btnShareMiss

    local btnRefresh = K:CreateButton(actBar, { text = L.BTN_REFRESH, width = 62, height = 24 })
    btnRefresh:SetPoint("RIGHT", actBar, "RIGHT", 0, 0)
    btnRefresh:SetScript("OnClick", function()
        if ns.SessionService then
            ns.SessionService:PingParty()
        end
        if ns.QuestDiffService then
            ns.QuestDiffService:RequestPartyLogs(true)
        end
        if ns.ChainService then
            ns.ChainService:RequestChainStatus(false)
            ns.ChainService:RefreshAnalysis()
        end
    end)

    -- Process & Progress Matrix Box (fills middle)
    local matBox = CreateFrame("Frame", nil, rightCanvas, BackdropTemplateMixin and "BackdropTemplate" or nil)
    matBox:SetPoint("TOPLEFT", stepBar, "BOTTOMLEFT", 0, -6)
    matBox:SetPoint("BOTTOMRIGHT", actBar, "TOPRIGHT", 0, 6)
    K:ApplyWell(matBox)

    local matScroll, matContent = K:CreateScrollViewport(matBox, { contentWidth = 480, contentHeight = 200 })
    matScroll:SetPoint("TOPLEFT", matBox, "TOPLEFT", 8, -8)
    matScroll:SetPoint("BOTTOMRIGHT", matBox, "BOTTOMRIGHT", -8, 8)
    f.matScroll = matScroll
    f.matContent = matContent

    local procText = matContent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    procText:SetJustifyH("LEFT")
    procText:SetJustifyV("TOP")
    procText:SetWordWrap(true)
    T:Text(procText, "ivory")
    f.procText = procText

    local emptyChainMsg = rightCanvas:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    emptyChainMsg:SetPoint("CENTER", matBox, "CENTER", 0, 0)
    emptyChainMsg:SetJustifyH("CENTER")
    emptyChainMsg:SetText(L.CHAIN_NO_MATCH)
    T:Text(emptyChainMsg, "muted")
    emptyChainMsg:Hide()
    f.emptyChainMsg = emptyChainMsg

    ------------------------------------------------------------------------
    -- Pools (zero per-refresh allocation)
    ------------------------------------------------------------------------
    f.rosterPool = K:CreatePool(function(parent)
        local b = CreateFrame("Button", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
        b:SetHeight(44)
        K:ApplyCard(b, false)
        local badge = K:CreatePortraitBadge(b, 30)
        badge:SetPoint("LEFT", b, "LEFT", 7, 0)
        b.badge = badge
        local nm = b:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
        nm:SetPoint("TOPLEFT", badge, "TOPRIGHT", 7, -2)
        nm:SetPoint("RIGHT", b, "RIGHT", -6, 0)
        nm:SetJustifyH("LEFT")
        nm:SetWordWrap(false)
        b.name = nm
        local st = b:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        st:SetPoint("TOPLEFT", nm, "BOTTOMLEFT", 0, -2)
        st:SetPoint("RIGHT", b, "RIGHT", -6, 0)
        st:SetJustifyH("LEFT")
        st:SetWordWrap(false)
        T:Text(st, "muted")
        b.status = st
        b:SetScript("OnEnter", function(selfBtn) ShowPortraitTooltip(selfBtn, selfBtn._member) end)
        b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        return b
    end)

    f.filterPool = K:CreatePool(function(parent)
        return K:CreateButton(parent, { variant = "pill", width = 46, height = 20 })
    end)

    f.chainItemPool = K:CreatePool(function(parent)
        local b = CreateFrame("Button", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
        b:SetHeight(44)
        K:ApplyCard(b, false)
        local nm = b:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
        nm:SetPoint("TOPLEFT", b, "TOPLEFT", 8, -7)
        nm:SetPoint("RIGHT", b, "RIGHT", -8, 0)
        nm:SetJustifyH("LEFT")
        nm:SetWordWrap(false)
        T:Text(nm, "ivory")
        b.title = nm
        local badge = b:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        badge:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 8, 6)
        b.badge = badge
        return b
    end)

    f.beadPool = K:CreatePool(function(parent)
        local b = CreateFrame("Button", nil, parent)
        b:SetSize(96, 68)
        b:RegisterForDrag("LeftButton")
        b:SetScript("OnDragStart", function()
            if f.tlScroll and f.tlScroll.StartDrag then f.tlScroll:StartDrag() end
        end)
        b:SetScript("OnDragStop", function()
            if f.tlScroll and f.tlScroll.StopDrag then f.tlScroll:StopDrag() end
        end)
        local bead = K:CreateBead(b, 26)
        bead:SetPoint("TOP", b, "TOP", 0, -2)
        b.bead = bead
        local line = b:CreateTexture(nil, "BACKGROUND")
        line:SetHeight(2)
        line:SetWidth(72)
        line:SetPoint("LEFT", bead, "RIGHT", 2, 0)
        T:Fill(line, "brass")
        b.line = line
        local lbl = b:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        lbl:SetPoint("TOP", bead, "BOTTOM", 0, -4)
        lbl:SetWidth(90)
        lbl:SetJustifyH("CENTER")
        lbl:SetWordWrap(true)
        b.label = lbl
        return b
    end)

    f.matrixRowPool = K:CreatePool(function(parent)
        local row = CreateFrame("Frame", nil, parent)
        row:SetHeight(20)
        local nm = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        nm:SetPoint("LEFT", row, "LEFT", 0, 0)
        nm:SetWidth(92)
        nm:SetJustifyH("LEFT")
        nm:SetWordWrap(false)
        row.name = nm
        row.dots = {}
        return row
    end)

    f.grip = K:CreateResizeGrip(f, "BOTTOMRIGHT", function(w, h)
        if ns.db then
            local mode = ns.Store:Get("ui").mode
            if mode == "guided" then
                ns.db.guidedWidth = ns.Schema.SafeDimension(w, 520, 420, 760)
                ns.db.guidedHeight = ns.Schema.SafeDimension(h, 380, 340, 640)
            else
                ns.db.hubWidth = ns.Schema.SafeDimension(w, 760, 640, 1280)
                ns.db.hubHeight = ns.Schema.SafeDimension(h, 560, 440, 880)
            end
        end
        ns.InspectorDrawer:UpdateAnchor()
        HubView:Render()
    end)

    f:SetScript("OnSizeChanged", function()
        if f.chainListScroll then f.chainListScroll:SyncContentWidth() end
        if f.matScroll then f.matScroll:SyncContentWidth() end
        ns.InspectorDrawer:UpdateAnchor()
    end)

    K:BindNavigationKeys(f, {
        onBack = function()
            local ui = ns.Store:Get("ui")
            if ui.drawerOpen then
                ns.Store:Patch("ui", { drawerOpen = false })
                return true
            end
            HubView:Hide()
            return true
        end,
        onPrevTab = function()
            ns.InspectorDrawer:CycleTab(-1)
            return true
        end,
        onNextTab = function()
            ns.InspectorDrawer:CycleTab(1)
            return true
        end,
        onToggleDrawer = function()
            local cur = ns.Store:Get("ui").drawerOpen
            ns.Store:Patch("ui", { drawerOpen = not cur })
            return true
        end,
        onConfirm = function()
            if ns.ChainService then ns.ChainService:ExecuteGuidedSync() end
            return true
        end,
    })

    if type(UISpecialFrames) == "table" then
        table.insert(UISpecialFrames, "PartySyncHubFrame")
    end
    f:HookScript("OnHide", function()
        ns.Store:Patch("ui", { hubOpen = false })
        ns.Kernel:SetHubOpen(false)
    end)

    self.frame = f
    ns.InspectorDrawer:EnsureFrame(f)
    return f
end

function HubView:RenderRoster(f, sess, ui)
    local members = sess.members or {}
    local order = sess.memberOrder or {}
    local count = math.max(1, #order)
    local totalW = f.rosterCards:GetWidth() or 720
    local gap = 6
    local cardW = math.max(100, math.floor((totalW - gap * (count - 1)) / math.min(count, 5)))

    f.rosterPool:Begin()
    for i = 1, math.min(#order, 5) do
        local m = members[order[i]]
        if m then
            local card = f.rosterPool:Acquire(f.rosterCards)
            card:SetWidth(cardW)
            card:ClearAllPoints()
            card:SetPoint("TOPLEFT", f.rosterCards, "TOPLEFT", (i - 1) * (cardW + gap), 0)
            card._member = m
            local selected = ui.drawerOpen and ui.inspectedMember == m.key
            K:ApplyCard(card, selected)
            card.badge:SetMember(m)
            local r, g, b = ns.Platform.Group:GetClassRGB(m.classToken)
            card.name:SetText(m.name)
            card.name:SetTextColor(r, g, b, 1)
            card.status:SetText(tostring(m.statusLabel or ""))
            local mKey = m.key
            card:SetScript("OnClick", function()
                ns.Store:Patch("ui", { inspectedMember = mKey, drawerOpen = true, drawerTab = "quests" })
            end)
        end
    end
    f.rosterPool:End()
end

function HubView:RenderGuided(f, analysis)
    local L = ns.L
    local g = analysis.guided or (ns.ChainService and ns.ChainService:GetGuidedSummary()) or {
        syncedCount = 1, totalCount = 1, gapCount = 0, shareableCount = 0, divergedCount = 0, ctaLabel = L.GUIDED_CTA_SOLO, lines = {},
    }
    local pct = math.min(1, math.max(0.05, g.syncedCount / math.max(1, g.totalCount)))
    f.gAlignTitle:SetText(string.format(L.GUIDED_ALIGN_FMT, g.syncedCount, g.totalCount))
    if g.gapCount == 0 and g.shareableCount == 0 and g.divergedCount == 0 then
        f.gAlignSub:SetText(L.GUIDED_ALL_ALIGNED)
    else
        f.gAlignSub:SetText(string.format(L.GUIDED_GAP_SUMMARY, g.gapCount, g.shareableCount, g.divergedCount))
    end
    f.gBarFill:SetWidth(math.max(8, (f.gBarBg:GetWidth() or 400) * pct))
    T:Fill(f.gBarFill, (pct >= 0.99) and "emerald" or "amber")

    local numbered = {}
    for i, line in ipairs(g.lines or {}) do
        numbered[#numbered + 1] = string.format("%d. %s", i, line)
    end
    f.gPlanLines:SetText(table.concat(numbered, "\n\n"))
    f.gCTA:SetLabelText(g.ctaLabel)
end

function HubView:RenderTactical(f, analysis, ui)
    local L = ns.L
    local allChains = analysis.allChains or {}
    local curFilter = ui.chainFilter or "all"
    if f.scopeBtn then
        local scoped = (ns.Store:Get("prefs") or {}).scopeToActivePlan == true
        f.scopeBtn:SetLabelText(scoped and L.BTN_PLAN_SCOPE_ON or L.BTN_PLAN_SCOPE_OFF)
        f.scopeBtn:SetActiveState(scoped)
    end

    local filters = {
        { k = "all", lbl = L.FILTER_ALL, w = 32 },
        { k = "catchup", lbl = L.FILTER_CATCHUP, w = 58 },
        { k = "everyone", lbl = "Missing", w = 56 },
        { k = "aligned", lbl = L.FILTER_ALIGNED, w = 52 },
    }
    f.filterPool:Begin()
    local fx = 0
    for _, fl in ipairs(filters) do
        local b = f.filterPool:Acquire(f.chainFilterBar)
        b:SetPoint("TOPLEFT", f.chainFilterBar, "TOPLEFT", fx, 0)
        b:SetWidth(fl.w)
        b:SetLabelText(fl.lbl)
        b:SetActiveState(curFilter == fl.k)
        local fk = fl.k
        b:SetScript("OnClick", function()
            ns.Store:Patch("ui", { chainFilter = fk })
        end)
        fx = fx + fl.w + 3
    end
    f.filterPool:End()

    local filtered = {}
    for _, ch in ipairs(allChains) do
        if curFilter == "all" or ch.mode == curFilter then
            filtered[#filtered + 1] = ch
        end
    end

    local selected = nil
    for _, ch in ipairs(filtered) do
        if ch.chainKey == ui.selectedChainKey then
            selected = ch
            break
        end
    end
    if not selected then
        selected = filtered[1]
    end

    local clW = math.max(170, (f.chainListScroll:GetWidth() or 196) - 2)
    f.chainListContent:SetWidth(clW)
    f.chainItemPool:Begin()
    local cy = 0
    for _, ch in ipairs(filtered) do
        local item = f.chainItemPool:Acquire(f.chainListContent)
        item:SetWidth(clW)
        item:ClearAllPoints()
        item:SetPoint("TOPLEFT", f.chainListContent, "TOPLEFT", 0, -cy)
        K:ApplyCard(item, selected and selected.chainKey == ch.chainKey)
        item.title:SetText(ch.chainTitle)
        local lbl = (ch.mode == "catchup" and L.FILTER_CATCHUP) or (ch.mode == "everyone" and L.FILTER_EVERYONE) or L.FILTER_ALIGNED
        item.badge:SetText(lbl)
        T:Text(item.badge, T:StatusToken(ch.mode))
        local cKey = ch.chainKey
        item:SetScript("OnClick", function()
            ns.Store:Patch("ui", { selectedChainKey = cKey, selectedStepIdx = 1 })
        end)
        cy = cy + 48
    end
    f.chainItemPool:End()
    f.chainListContent:SetHeight(math.max(40, cy))

    local shareCount = 0
    if analysis.diff and analysis.diff.missingFromParty then
        for _, item in ipairs(analysis.diff.missingFromParty) do
            if item.pushable then shareCount = shareCount + 1 end
        end
    end
    f.btnShareMiss:SetLabelText(string.format(L.BTN_SHARE_MISSING, shareCount))

    if not selected then
        f.chHeader:SetText("")
        f.chSub:SetText("")
        f.stepText:SetText("")
        f.procText:SetText("")
        f.stepWPBtn:SetScript("OnClick", nil)
        f.stepWPBtn:SetLabelText(L.BTN_SET_WP, "dim")
        f.btnSyncChain:SetLabelText(ns.Platform.Group:IsLeader() and L.BTN_SYNC_CATCHUP or L.BTN_REQUEST_PLAN)
        f.btnSyncChain:SetScript("OnClick", function()
            if ns.SyncService then ns.SyncService:ActionForRole() end
        end)
        f.btnQueueWPs:SetScript("OnClick", nil)
        f.beadPool:Begin()
        f.beadPool:End()
        if f.tlScroll and f.tlScroll.RefreshScrollBar then f.tlScroll:RefreshScrollBar() end
        f.matrixRowPool:Begin()
        f.matrixRowPool:End()
        f.emptyChainMsg:Show()
        return
    end
    f.emptyChainMsg:Hide()
    f.stepWPBtn:SetLabelText(L.BTN_SET_WP, "ivory")

    f.chHeader:SetText(selected.chainTitle)
    local zTxt = (selected.zone and selected.zone ~= "") and (selected.zone .. " · ") or ""
    f.chSub:SetText(zTxt .. string.format(L.CHAIN_STEPS_FMT, #(selected.allSteps or {})))

    local steps = selected.allSteps or {}
    local stepIdx = math.max(1, math.min(ui.selectedStepIdx or 1, #steps))
    f.tlContent:SetWidth(math.max(420, #steps * 102))

    f.beadPool:Begin()
    for i, st in ipairs(steps) do
        local b = f.beadPool:Acquire(f.tlContent)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", f.tlContent, "TOPLEFT", (i - 1) * 100, 0)
        local overall = "done"
        if st.everyoneMissing then
            overall = "missing"
        elseif #(st.neededBy or {}) > 0 then
            overall = "missing"
        else
            for _, ms in pairs(st.memberStates or {}) do
                if ms == "log" then overall = "log" break end
            end
        end
        b.bead:SetState(overall, i == stepIdx, tostring(i))
        b.label:SetText(st.title)
        T:Text(b.label, (i == stepIdx) and "gold" or "ivory")
        if i < #steps then b.line:Show() else b.line:Hide() end
        local idx = i
        b:SetScript("OnClick", function()
            ns.Store:Patch("ui", { selectedStepIdx = idx })
        end)
    end
    f.beadPool:End()
    if f.tlScroll and f.tlScroll.RefreshScrollBar then
        f.tlScroll:RefreshScrollBar()
    end

    local activeStep = steps[stepIdx]
    if activeStep then
        local stInfo = activeStep.starter
            and string.format(L.CHAIN_STARTER_FMT, (activeStep.starter.giver ~= "" and activeStep.starter.giver) or "Starter", activeStep.starter.x * 100, activeStep.starter.y * 100)
            or L.CHAIN_STARTER_NONE
        f.stepText:SetText(string.format(L.CHAIN_STEP_HEADER, stepIdx, activeStep.title) .. " — " .. stInfo)
        f.stepWPBtn:SetScript("OnClick", function()
            if activeStep.starter then
                local wpCap = ns.ProviderRegistry:GetCapability("waypoint")
                if wpCap then wpCap:Apply(activeStep.starter) end
            end
        end)
    end

    -- Party Progress Matrix
    local mW = math.max(300, (f.matScroll:GetWidth() or 460) - 4)
    f.matContent:SetWidth(mW)
    f.matrixRowPool:Begin()
    local my = 0
    for _, actor in ipairs(selected.actors or {}) do
        local row = f.matrixRowPool:Acquire(f.matContent)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", f.matContent, "TOPLEFT", 0, -my)
        row:SetWidth(mW)
        row.name:SetText(actor.name)
        local r, g, b = ns.Platform.Group:GetClassRGB(actor.classToken)
        row.name:SetTextColor(r, g, b, 1)

        for i = 1, math.min(#steps, 14) do
            local dot = row.dots[i]
            if not dot then
                dot = K:CreateBead(row, 13)
                dot:SetPoint("LEFT", row, "LEFT", 96 + (i - 1) * 20, 0)
                row.dots[i] = dot
            end
            local stState = steps[i].memberStates and steps[i].memberStates[actor.key] or "locked"
            dot:SetState(stState, false, nil)
            dot:Show()
        end
        for i = #steps + 1, #row.dots do
            row.dots[i]:Hide()
        end
        my = my + 22
    end
    f.matrixRowPool:End()

    -- Process checklist below matrix
    f.procText:ClearAllPoints()
    f.procText:SetPoint("TOPLEFT", f.matContent, "TOPLEFT", 0, -(my + 8))
    f.procText:SetWidth(mW)
    local pLines = { "|cffe6b84c" .. L.CHAIN_PROCESS_TITLE .. "|r" }
    for _, pl in ipairs(selected.processSteps or {}) do
        pLines[#pLines + 1] = pl
    end
    f.procText:SetText(table.concat(pLines, "\n"))
    local pH = f.procText:GetStringHeight() or 40
    f.matContent:SetHeight(my + pH + 24)

    -- Action buttons
    local sessNow = ns.Store:Get("session") or {}
    local isLeader = sessNow.isLeader == true or ns.Platform.Group:IsLeader()
    local catchCap = ns.ProviderRegistry:GetCapability("catchup")
    local hasCatchUp = catchCap and type(catchCap.GetFocus) == "function" and catchCap:GetFocus() ~= nil
    if hasCatchUp and isLeader then
        f.btnSyncChain:SetLabelText(L.BTN_END_CATCHUP)
        f.btnSyncChain:SetScript("OnClick", function()
            ns.ChainService:EndCatchUpAndSync()
        end)
    else
        f.btnSyncChain:SetLabelText(isLeader and L.BTN_SYNC_CATCHUP or L.BTN_REQUEST_PLAN)
        f.btnSyncChain:SetScript("OnClick", function()
            if isLeader then
                ns.ChainService:SyncCatchUpPlan(selected)
            else
                ns.SyncService:RequestSync(false)
            end
        end)
    end
    f.btnQueueWPs:SetScript("OnClick", function()
        ns.ChainService:SyncPreQuestWaypoints(selected)
    end)
end

function HubView:EnsureOfferToast()
    if self.offerToast or type(CreateFrame) ~= "function" then
        return self.offerToast
    end
    local L = ns.L
    local t = CreateFrame("Frame", "PartySyncLeadOfferToast", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    t:SetSize(360, 74)
    t:SetPoint("TOP", UIParent, "TOP", 0, -90)
    t:SetFrameStrata("DIALOG")
    t:SetClampedToScreen(true)
    K:ApplyWindowChrome(t)

    local msg = t:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    msg:SetPoint("TOPLEFT", t, "TOPLEFT", 12, -10)
    msg:SetPoint("TOPRIGHT", t, "TOPRIGHT", -12, -10)
    msg:SetJustifyH("CENTER")
    msg:SetWordWrap(true)
    T:Text(msg, "ivory")
    t.msg = msg

    local acceptBtn = K:CreateButton(t, { text = L.BTN_ACCEPT, variant = "primary", width = 84, height = 22 })
    acceptBtn:SetPoint("BOTTOMLEFT", t, "BOTTOMLEFT", 14, 10)
    acceptBtn:SetScript("OnClick", function()
        if ns.SessionService then ns.SessionService:AcceptSyncLead() end
    end)

    local declineBtn = K:CreateButton(t, { text = L.BTN_DECLINE, width = 84, height = 22 })
    declineBtn:SetPoint("LEFT", acceptBtn, "RIGHT", 8, 0)
    declineBtn:SetScript("OnClick", function()
        if ns.SessionService then ns.SessionService:DeclineSyncLead() end
    end)

    local hint = t:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    hint:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", -12, 14)
    hint:SetText(L.TOAST_LEAD_HINT)
    T:Text(hint, "muted")

    t:Hide()
    self.offerToast = t
    return t
end

function HubView:RenderOfferToast(sess)
    local offer = sess and sess.pendingOffer or nil
    if not offer then
        if self.offerToast then self.offerToast:Hide() end
        return
    end
    local t = self:EnsureOfferToast()
    if not t then return end
    t.msg:SetText(string.format(ns.L.TOAST_LEAD_OFFER, tostring(offer.from or "?")))
    t:Show()
end

function HubView:Render()
    local sess = ns.Store:Get("session") or {}
    self:RenderOfferToast(sess)
    if not self.frame then return end
    local ui = ns.Store:Get("ui")
    if not ui.hubOpen then
        self.frame:Hide()
        ns.InspectorDrawer:Render()
        return
    end

    local f = self.frame
    local L = ns.L
    local localState = ns.Store:Get("localState") or {}
    local analysis = ns.Store:Get("analysis") or {}
    local combat = ns.Store:Get("combat") or {}
    local prov = localState.providers or { primaryName = "Native Fallback", capCount = 0, totalCaps = 6 }

    f.capPill:SetText(string.format(L.CAP_BADGE_FMT, prov.primaryName, prov.capCount or 0, prov.totalCaps or 6))
    T:Text(f.capPill, (prov.capCount or 0) >= 5 and "emerald" or "slate")

    local count = #(sess.memberOrder or {})
    f.subtitle:SetText(string.format(L.ADDON_SUBTITLE, ns.Kernel:IsActive() and "Active" or "Dormant", count, (count == 1) and L.MEMBER_SINGULAR or L.MEMBER_PLURAL))

    local isGuided = (ui.mode == "guided")
    if self.lastMode ~= ui.mode and not ns.Platform.Combat:InLockdown() then
        self.lastMode = ui.mode
        local db = ns.db or ns.Schema.DEFAULTS
        if isGuided then
            ns.Platform.UI:MakeResizable(f, 440, 340, 760, 640)
            f:SetSize(db.guidedWidth or 520, db.guidedHeight or 380)
        else
            ns.Platform.UI:MakeResizable(f, 740, 460, 1280, 880)
            f:SetSize(db.hubWidth or 760, db.hubHeight or 560)
        end
        ns.InspectorDrawer:UpdateAnchor()
    end

    f.guideBtn:SetActiveState(isGuided)
    f.tacBtn:SetActiveState(not isGuided)
    f.drawerBtn:SetLabelText(ui.drawerOpen and L.BTN_INSPECTOR_OPEN or L.BTN_INSPECTOR_CLOSED)

    -- Combat Banner positioning
    if combat.inCombat or (combat.queuedCount or 0) > 0 then
        f.combatBar.count:SetText(string.format(L.COMBAT_QUEUED_FMT, combat.queuedCount or 0))
        f.combatBar:Show()
        f.roster:ClearAllPoints()
        f.roster:SetPoint("TOPLEFT", f.combatBar, "BOTTOMLEFT", 0, -8)
        f.roster:SetPoint("TOPRIGHT", f.combatBar, "BOTTOMRIGHT", 0, -8)
    else
        f.combatBar:Hide()
        f.roster:ClearAllPoints()
        f.roster:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -(T.HEADER_H + 8))
        f.roster:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -(T.HEADER_H + 8))
    end

    -- Adaptive Footer Hints
    if ns.Platform.Gamepad:IsUsingGamepad() then
        f.footerText:SetText(table.concat({ L.HINT_PAD_SYNC, L.HINT_PAD_CLOSE, L.HINT_PAD_TABS, L.HINT_PAD_DRAWER }, "  ·  "))
    else
        f.footerText:SetText(table.concat({ L.HINT_KB_CLOSE, L.HINT_KB_TIMELINE, L.HINT_KB_INSPECT }, "  ·  "))
    end

    f:Show()
    self:RenderRoster(f, sess, ui)

    -- Update always-visible Quick Sync Bar
    local inParty = sess.inParty == true
    local isLeader = sess.isLeader == true
    local showStepDown = inParty and (sess.isTempLeader == true or sess.acceptedTempLeader ~= nil)
    if not inParty then
        f.qSyncWP:SetLabelText(L.BTN_TEST_LOOPBACK)
        f.qSyncWP:SetScript("OnClick", function() ns.SyncService:RunLoopbackTest() end)
        f.qSyncPlan:SetLabelText(L.BTN_PING_HERE)
        f.qSyncPlan:SetScript("OnClick", function() ns.SyncService:PingHere(true) end)
        f.qSyncPlan:Show()
        f.qSyncAll:Hide()
        f.qStepDown:Hide()
        f.qHint:ClearAllPoints()
        f.qHint:SetPoint("LEFT", f.qSyncPlan, "RIGHT", 10, 0)
        f.qHint:SetPoint("RIGHT", f.quickBar, "RIGHT", -8, 0)
        f.qHint:SetText("Solo — test mode")
    elseif isLeader then
        f.qSyncWP:SetLabelText(L.BTN_SYNC_WP)
        f.qSyncWP:SetScript("OnClick", function() ns.SyncService:PushWaypoint(false, false, true) end)
        f.qSyncPlan:SetLabelText(L.BTN_SYNC_PLAN)
        f.qSyncPlan:SetScript("OnClick", function() ns.SyncService:PushPlan(false, false) end)
        f.qSyncPlan:Show()
        f.qSyncAll:SetLabelText(L.BTN_SYNC_ALL)
        f.qSyncAll:SetScript("OnClick", function() ns.SyncService:PushAll(false) end)
        f.qSyncAll:Show()
        if showStepDown then
            f.qStepDown:Show()
            f.qHint:ClearAllPoints()
            f.qHint:SetPoint("LEFT", f.qStepDown, "RIGHT", 10, 0)
            f.qHint:SetPoint("RIGHT", f.quickBar, "RIGHT", -8, 0)
        else
            f.qStepDown:Hide()
            f.qHint:ClearAllPoints()
            f.qHint:SetPoint("LEFT", f.qSyncAll, "RIGHT", 10, 0)
            f.qHint:SetPoint("RIGHT", f.quickBar, "RIGHT", -8, 0)
        end
        local localWP = localState.waypoint
        local prefix = sess.isTempLeader and "Temp Lead · " or ""
        f.qHint:SetText(prefix .. (localWP and localWP.title or L.TIP_NO_WP))
    elseif sess.wowLeaderNoAddon and sess.canOfferLead then
        f.qSyncWP:SetLabelText(L.BTN_OFFER_LEAD)
        f.qSyncWP:SetScript("OnClick", function() ns.SessionService:OfferSyncLead() end)
        f.qSyncPlan:SetLabelText(L.BTN_COPY_LEADER_WP)
        f.qSyncPlan:SetScript("OnClick", function() ns.SyncService:CopyLeaderWaypoint() end)
        f.qSyncPlan:Show()
        f.qSyncAll:Hide()
        f.qStepDown:Hide()
        f.qHint:ClearAllPoints()
        f.qHint:SetPoint("LEFT", f.qSyncPlan, "RIGHT", 10, 0)
        f.qHint:SetPoint("RIGHT", f.quickBar, "RIGHT", -8, 0)
        f.qHint:SetText("WoW leader has no addon")
    else
        f.qSyncWP:SetLabelText(L.BTN_REQUEST_SYNC)
        f.qSyncWP:SetScript("OnClick", function() ns.SyncService:RequestSync(false) end)
        f.qSyncPlan:SetLabelText(L.BTN_COPY_LEADER_WP)
        f.qSyncPlan:SetScript("OnClick", function() ns.SyncService:CopyLeaderWaypoint() end)
        f.qSyncPlan:Show()
        if sess.canOfferLead then
            f.qSyncAll:SetLabelText(L.BTN_OFFER_LEAD)
            f.qSyncAll:SetScript("OnClick", function() ns.SessionService:OfferSyncLead() end)
            f.qSyncAll:Show()
        else
            f.qSyncAll:Hide()
        end
        if showStepDown then
            f.qStepDown:Show()
            f.qHint:ClearAllPoints()
            f.qHint:SetPoint("LEFT", f.qStepDown, "RIGHT", 10, 0)
            f.qHint:SetPoint("RIGHT", f.quickBar, "RIGHT", -8, 0)
        else
            f.qStepDown:Hide()
            f.qHint:ClearAllPoints()
            f.qHint:SetPoint("LEFT", sess.canOfferLead and f.qSyncAll or f.qSyncPlan, "RIGHT", 10, 0)
            f.qHint:SetPoint("RIGHT", f.quickBar, "RIGHT", -8, 0)
        end
        f.qHint:SetText(sess.acceptedTempLeader and ("Temp Lead: " .. tostring(sess.tempSyncLeader or "")) or "Member — sync from leader")
    end
    if isGuided then
        f.guidedPane:Show()
        f.tacticalPane:Hide()
        self:RenderGuided(f, analysis)
    else
        f.guidedPane:Hide()
        f.tacticalPane:Show()
        self:RenderTactical(f, analysis, ui)
    end
    ns.InspectorDrawer:Render()
end

function HubView:Show()
    ns.Store:Patch("ui", { hubOpen = true }, true)
    self:EnsureFrame()
    ns.Kernel:SetHubOpen(true)
    if ns.SessionService then
        ns.SessionService:RebuildSession()
        if ns.SessionService:HasMissingPeers() and ns.Scheduler then
            ns.Scheduler:Throttle("hub_open_hello", 3.0, function()
                ns.SessionService:PingParty()
            end)
        end
    end
    if ns.ChainService then ns.ChainService:RefreshAnalysis({ includeStarters = true }) end
    self:Render()
end

function HubView:Hide()
    if self.frame then self.frame:Hide() end
    ns.Store:Patch("ui", { hubOpen = false })
    ns.Kernel:SetHubOpen(false)
end

function HubView:Toggle()
    if self.frame and self.frame:IsShown() then
        self:Hide()
    else
        self:Show()
    end
end

function HubView:OnInit()
    ns.Store:Subscribe("session", self, function() HubView:Render() end)
    local function RenderIfOpen()
        local ui = ns.Store:Get("ui")
        if ui and ui.hubOpen then
            HubView:Render()
        end
    end
    ns.Store:Subscribe("localState", self, RenderIfOpen)
    ns.Store:Subscribe("analysis", self, RenderIfOpen)
    ns.Store:Subscribe("ui", self, function() HubView:Render() end)
    ns.Store:Subscribe("combat", self, RenderIfOpen)
    ns.Store:Subscribe("prefs", self, RenderIfOpen)
end

ns.Kernel:Register("HubView", HubView)
