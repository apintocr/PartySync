local _, ns = ...

-- Attached, resizable, auto-flipping Inspector Drawer (Live Map, Member Quests, Party Plans).
-- Matches the approved Phase 1 mock-up; uses Kit pools and Tokens exclusively.
local InspectorDrawer = {
    deps = { "EventBus", "Store", "SessionService", "QuestDiffService", "SyncService" },
    frame = nil,
    anchorHub = nil,
    isFlippedLeft = false,
}
ns.InspectorDrawer = InspectorDrawer

local T = ns.Tokens
local K = ns.Kit
local TABS = {
    { key = "map", label = "DRAWER_TAB_MAP" },
    { key = "quests", label = "DRAWER_TAB_QUESTS" },
    { key = "plans", label = "DRAWER_TAB_PLANS" },
}

function InspectorDrawer:CycleTab(delta)
    local ui = ns.Store:Get("ui")
    local idx = 1
    for i = 1, #TABS do
        if TABS[i].key == ui.drawerTab then
            idx = i
            break
        end
    end
    idx = ((idx - 1 + delta) % #TABS) + 1
    ns.Store:Patch("ui", { drawerTab = TABS[idx].key })
end

function InspectorDrawer:UpdateAnchor()
    if not self.frame or not self.anchorHub then
        return
    end
    local hub = self.anchorHub
    local uiW = (UIParent and UIParent.GetWidth and UIParent:GetWidth()) or 1280
    local hubRight = (hub.GetRight and hub:GetRight()) or (uiW * 0.5 + 380)
    local drawerW = self.frame:GetWidth() or 390
    local flipLeft = (hubRight + drawerW + 16) > uiW

    self.isFlippedLeft = flipLeft
    self.frame:ClearAllPoints()
    if flipLeft then
        self.frame:SetPoint("TOPRIGHT", hub, "TOPLEFT", -8, 0)
        self.frame.sideBadge:SetText(ns.L.DRAWER_SIDE_LEFT)
        if self.frame.grip then self.frame.grip:SetCorner("BOTTOMLEFT") end
    else
        self.frame:SetPoint("TOPLEFT", hub, "TOPRIGHT", 8, 0)
        self.frame.sideBadge:SetText(ns.L.DRAWER_SIDE_RIGHT)
        if self.frame.grip then self.frame.grip:SetCorner("BOTTOMRIGHT") end
    end
    self.frame:SetHeight(hub:GetHeight() or 560)
end

function InspectorDrawer:EnsureFrame(hubFrame)
    if self.frame then
        self.anchorHub = hubFrame
        return self.frame
    end
    self.anchorHub = hubFrame
    local L = ns.L
    local db = ns.db or ns.Schema.DEFAULTS
    local f = CreateFrame("Frame", "PartySyncInspectorDrawer", hubFrame, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(db.drawerWidth or 390, hubFrame:GetHeight() or 560)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    K:ApplyWindowChrome(f)
    ns.Platform.UI:MakeResizable(f, 340, 440, 640, 880)

    -- Header
    local hdr = CreateFrame("Frame", nil, f)
    hdr:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    hdr:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    hdr:SetHeight(56)
    local hdrBg = hdr:CreateTexture(nil, "BACKGROUND")
    hdrBg:SetAllPoints(hdr)
    T:Fill(hdrBg, "header")

    local title = hdr:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    title:SetPoint("TOPLEFT", hdr, "TOPLEFT", 12, -10)
    title:SetText(L.DRAWER_TITLE)
    T:Text(title, "gold")

    local sideBadge = hdr:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    sideBadge:SetPoint("LEFT", title, "RIGHT", 8, 0)
    sideBadge:SetText(L.DRAWER_SIDE_RIGHT)
    T:Text(sideBadge, "dim")
    f.sideBadge = sideBadge

    local hideBtn = K:CreateButton(hdr, { text = L.BTN_HIDE, width = 46, height = 20 })
    hideBtn:SetPoint("TOPRIGHT", hdr, "TOPRIGHT", -10, -8)
    hideBtn:SetScript("OnClick", function()
        ns.Store:Patch("ui", { drawerOpen = false })
    end)

    local refBtn = K:CreateButton(hdr, { text = L.BTN_REFRESH, width = 56, height = 20 })
    refBtn:SetPoint("RIGHT", hideBtn, "LEFT", -6, 0)
    refBtn:SetScript("OnClick", function()
        if ns.SessionService then
            ns.SessionService:RequestPartyHello()
            ns.SessionService:BroadcastPresence(true)
        end
        if ns.QuestDiffService then ns.QuestDiffService:RequestPartyLogs(false) end
        if ns.ChainService then
            ns.ChainService:RequestChainStatus(true)
            ns.ChainService:RefreshAnalysis()
        end
    end)

    -- Tabs
    f.tabBtns = {}
    local tabX = 12
    for _, tab in ipairs(TABS) do
        local tb = CreateFrame("Button", nil, hdr)
        tb:SetHeight(24)
        tb:SetWidth(96)
        tb:SetPoint("BOTTOMLEFT", hdr, "BOTTOMLEFT", tabX, 0)
        local lbl = tb:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
        lbl:SetPoint("CENTER", tb, "CENTER", 0, 2)
        lbl:SetText(L[tab.label])
        tb.label = lbl
        local ul = tb:CreateTexture(nil, "OVERLAY")
        ul:SetHeight(2)
        ul:SetPoint("BOTTOMLEFT", tb, "BOTTOMLEFT", 0, 0)
        ul:SetPoint("BOTTOMRIGHT", tb, "BOTTOMRIGHT", 0, 0)
        T:Fill(ul, "goldSoft")
        tb.underline = ul
        tb._tabKey = tab.key
        tb:SetScript("OnClick", function(selfBtn)
            ns.Store:Patch("ui", { drawerTab = selfBtn._tabKey })
        end)
        f.tabBtns[tab.key] = tb
        tabX = tabX + 104
    end

    local hdrLine = hdr:CreateTexture(nil, "OVERLAY")
    hdrLine:SetHeight(1)
    hdrLine:SetPoint("BOTTOMLEFT", hdr, "BOTTOMLEFT", 0, 0)
    hdrLine:SetPoint("BOTTOMRIGHT", hdr, "BOTTOMRIGHT", 0, 0)
    T:Fill(hdrLine, "divider")

    -- Footer
    local ftr = CreateFrame("Frame", nil, f)
    ftr:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 1, 1)
    ftr:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    ftr:SetHeight(24)
    local ftrBg = ftr:CreateTexture(nil, "BACKGROUND")
    ftrBg:SetAllPoints(ftr)
    T:Fill(ftrBg, "header")
    local ctxLabel = ftr:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    ctxLabel:SetPoint("LEFT", ftr, "LEFT", 10, 0)
    ctxLabel:SetPoint("RIGHT", ftr, "RIGHT", -24, 0)
    ctxLabel:SetJustifyH("LEFT")
    T:Text(ctxLabel, "muted")
    f.ctxLabel = ctxLabel

    -- Body Container
    local body = CreateFrame("Frame", nil, f)
    body:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 10, -10)
    body:SetPoint("BOTTOMRIGHT", ftr, "TOPRIGHT", -10, 8)
    f.body = body

    -- Tab 1: Live Map
    local mapPane = CreateFrame("Frame", nil, body)
    mapPane:SetAllPoints(body)
    f.mapPane = mapPane

    local mapFilterBar = CreateFrame("Frame", nil, mapPane)
    mapFilterBar:SetPoint("TOPLEFT", mapPane, "TOPLEFT", 0, 0)
    mapFilterBar:SetPoint("TOPRIGHT", mapPane, "TOPRIGHT", 0, 0)
    mapFilterBar:SetHeight(24)
    f.mapFilterBar = mapFilterBar

    local mapWidget = ns.MapWidget:Create(mapPane)
    mapWidget:SetPoint("TOPLEFT", mapFilterBar, "BOTTOMLEFT", 0, -6)
    mapWidget:SetPoint("TOPRIGHT", mapFilterBar, "BOTTOMRIGHT", 0, -6)
    mapWidget:SetHeight(200)
    f.mapWidget = mapWidget

    local mapCard = CreateFrame("Frame", nil, mapPane, BackdropTemplateMixin and "BackdropTemplate" or nil)
    mapCard:SetPoint("TOPLEFT", mapWidget, "BOTTOMLEFT", 0, -8)
    mapCard:SetPoint("TOPRIGHT", mapWidget, "BOTTOMRIGHT", 0, -8)
    mapCard:SetHeight(86)
    K:ApplyCard(mapCard, false)
    local mcTitle = mapCard:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    mcTitle:SetPoint("TOPLEFT", mapCard, "TOPLEFT", 10, -8)
    T:Text(mcTitle, "gold")
    f.mcTitle = mcTitle
    local mcDesc = mapCard:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    mcDesc:SetPoint("TOPLEFT", mcTitle, "BOTTOMLEFT", 0, -4)
    mcDesc:SetPoint("RIGHT", mapCard, "RIGHT", -10, 0)
    mcDesc:SetJustifyH("LEFT")
    T:Text(mcDesc, "ivory")
    f.mcDesc = mcDesc
    local btnMapSet = K:CreateButton(mapCard, { text = L.BTN_MAP_SET, variant = "primary", width = 112, height = 22 })
    btnMapSet:SetPoint("BOTTOMLEFT", mapCard, "BOTTOMLEFT", 10, 8)
    btnMapSet:SetScript("OnClick", function()
        local wp = f.mapWidget.currentWP
        local wpCap = ns.ProviderRegistry:GetCapability("waypoint")
        if wp and wpCap then
            local ok, lbl = wpCap:Apply(wp)
            if ok then ns.Logger:Info(string.format(L.CHAT_SYNC_APPLIED_WP, tostring(lbl)), false) end
        end
    end)
    local btnMapBC = K:CreateButton(mapCard, { text = L.BTN_MAP_BROADCAST, width = 104, height = 22 })
    btnMapBC:SetPoint("LEFT", btnMapSet, "RIGHT", 8, 0)
    btnMapBC:SetScript("OnClick", function()
        if ns.SyncService then ns.SyncService:PushWaypoint(false) end
    end)

    -- Tab 2: Member Quests
    local questsPane = CreateFrame("Frame", nil, body)
    questsPane:SetAllPoints(body)
    f.questsPane = questsPane

    local qMemberBar = CreateFrame("Frame", nil, questsPane)
    qMemberBar:SetPoint("TOPLEFT", questsPane, "TOPLEFT", 0, 0)
    qMemberBar:SetPoint("TOPRIGHT", questsPane, "TOPRIGHT", 0, 0)
    qMemberBar:SetHeight(24)
    f.qMemberBar = qMemberBar

    local qFilterBar = CreateFrame("Frame", nil, questsPane)
    qFilterBar:SetPoint("TOPLEFT", qMemberBar, "BOTTOMLEFT", 0, -4)
    qFilterBar:SetPoint("TOPRIGHT", qMemberBar, "BOTTOMRIGHT", 0, -4)
    qFilterBar:SetHeight(22)
    f.qFilterBar = qFilterBar

    local qScroll, qContent = K:CreateScrollViewport(questsPane, { contentWidth = 360, contentHeight = 200 })
    qScroll:SetPoint("TOPLEFT", qFilterBar, "BOTTOMLEFT", 0, -6)
    qScroll:SetPoint("BOTTOMRIGHT", questsPane, "BOTTOMRIGHT", 0, 0)
    f.qScroll = qScroll
    f.qContent = qContent

    local emptyQuests = questsPane:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    emptyQuests:SetPoint("CENTER", qScroll, "CENTER", 0, 0)
    emptyQuests:SetWidth(260)
    emptyQuests:SetJustifyH("CENTER")
    T:Text(emptyQuests, "muted")
    emptyQuests:Hide()
    f.emptyQuests = emptyQuests

    -- Tab 3: Party Plans
    local plansPane = CreateFrame("Frame", nil, body)
    plansPane:SetAllPoints(body)
    f.plansPane = plansPane

    local pScroll, pContent = K:CreateScrollViewport(plansPane, { contentWidth = 360, contentHeight = 200 })
    pScroll:SetAllPoints(plansPane)
    f.pScroll = pScroll
    f.pContent = pContent

    -- Pools
    f.mapPillPool = K:CreatePool(function(parent)
        return K:CreateButton(parent, { variant = "pill", width = 66, height = 20 })
    end)
    f.qMemberPool = K:CreatePool(function(parent)
        return K:CreateButton(parent, { variant = "pill", width = 66, height = 20 })
    end)
    f.qFilterPool = K:CreatePool(function(parent)
        return K:CreateButton(parent, { variant = "pill", width = 88, height = 20 })
    end)
    f.questRowPool = K:CreatePool(function(parent)
        local row = CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
        row:SetHeight(46)
        K:ApplyCard(row, false)
        local rTitle = row:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
        rTitle:SetPoint("TOPLEFT", row, "TOPLEFT", 8, -7)
        rTitle:SetPoint("RIGHT", row, "RIGHT", -68, 0)
        rTitle:SetJustifyH("LEFT")
        rTitle:SetWordWrap(false)
        T:Text(rTitle, "ivory")
        row.title = rTitle

        local rSub = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        rSub:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 8, 7)
        rSub:SetPoint("RIGHT", row, "RIGHT", -68, 0)
        rSub:SetJustifyH("LEFT")
        rSub:SetWordWrap(false)
        T:Text(rSub, "muted")
        row.sub = rSub

        local actBtn = K:CreateButton(row, { width = 56, height = 22 })
        actBtn:SetPoint("RIGHT", row, "RIGHT", -8, 0)
        row.actBtn = actBtn
        return row
    end)
    f.planCardPool = K:CreatePool(function(parent)
        local card = CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
        card:SetHeight(72)
        K:ApplyCard(card, false)
        local name = card:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
        name:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -8)
        card.name = name

        local prov = card:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        prov:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -8)
        card.prov = prov

        local plan = card:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        plan:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -6)
        plan:SetPoint("RIGHT", card, "RIGHT", -10, 0)
        plan:SetJustifyH("LEFT")
        plan:SetWordWrap(false)
        T:Text(plan, "gold")
        card.plan = plan

        local wp = card:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        wp:SetPoint("TOPLEFT", plan, "BOTTOMLEFT", 0, -5)
        wp:SetPoint("RIGHT", card, "RIGHT", -10, 0)
        wp:SetJustifyH("LEFT")
        wp:SetWordWrap(false)
        T:Text(wp, "muted")
        card.wp = wp
        return card
    end)

    f.grip = K:CreateResizeGrip(f, "BOTTOMRIGHT", function(w, _h)
        if ns.db then
            ns.db.drawerWidth = ns.Schema.SafeDimension(w, 390, 340, 640)
        end
        InspectorDrawer:Render()
    end)

    f:SetScript("OnSizeChanged", function()
        if f.qScroll then f.qScroll:SyncContentWidth() end
        if f.pScroll then f.pScroll:SyncContentWidth() end
    end)

    self.frame = f
    self:UpdateAnchor()
    return f
end

function InspectorDrawer:RenderMapTab(f, sess, ui)
    local L = ns.L
    local members = sess.members or {}
    local order = sess.memberOrder or {}
    local focusKey = ui.mapFocusMember or "all"

    f.mapPillPool:Begin()
    local barW = math.max(240, f.mapFilterBar:GetWidth() or 360)
    local totalPills = math.min(#order, 5) + 1
    local pillW = math.max(46, math.min(68, math.floor((barW - (totalPills - 1) * 4) / math.max(1, totalPills))))
    local x = 0
    local allBtn = f.mapPillPool:Acquire(f.mapFilterBar)
    allBtn:SetPoint("TOPLEFT", f.mapFilterBar, "TOPLEFT", x, 0)
    allBtn:SetWidth(pillW)
    allBtn:SetLabelText(L.DRAWER_ALL_PARTY)
    allBtn:SetActiveState(focusKey == "all")
    allBtn:SetScript("OnClick", function()
        ns.Store:Patch("ui", { mapFocusMember = "all" })
    end)
    x = x + pillW + 4
    for i = 1, math.min(#order, 5) do
        local m = members[order[i]]
        if m then
            local b = f.mapPillPool:Acquire(f.mapFilterBar)
            b:SetPoint("TOPLEFT", f.mapFilterBar, "TOPLEFT", x, 0)
            b:SetWidth(pillW)
            b:SetLabelText(m.name)
            b:SetActiveState(focusKey == m.key)
            local mKey = m.key
            b:SetScript("OnClick", function()
                ns.Store:Patch("ui", { mapFocusMember = mKey })
            end)
            x = x + pillW + 4
        end
    end
    f.mapPillPool:End()

    local wp, rec
    if focusKey == "all" then
        wp = ns.SessionService:GetLeaderWaypoint()
        f.mcTitle:SetText(L.MAP_TARGET_LEADER)
    else
        wp, rec = ns.SessionService:GetMemberWaypoint(focusKey)
        f.mcTitle:SetText(string.format(L.MAP_TARGET_MEMBER, (rec and rec.name) or focusKey))
    end

    if wp and (wp.mapID or 0) > 0 then
        local zName = ns.Platform.Map:GetMapName(wp.mapID)
        f.mcDesc:SetText(string.format("%s (%s %.1f, %.1f)", tostring(wp.title ~= "" and wp.title or zName), zName, (wp.x or 0) * 100, (wp.y or 0) * 100))
        f.ctxLabel:SetText(string.format(L.DRAWER_CTX_MAP, zName))
    else
        f.mcDesc:SetText(L.TIP_NO_WP)
        f.ctxLabel:SetText(string.format(L.DRAWER_CTX_MAP, "—"))
    end
    f.mapWidget:SetWaypoint(wp)
end

function InspectorDrawer:RenderQuestsTab(f, sess, ui)
    local L = ns.L
    local members = sess.members or {}
    local order = sess.memberOrder or {}
    local activeKey = ui.inspectedMember or order[1]
    if activeKey and not members[activeKey] then
        activeKey = order[1]
    end
    local activeMember = activeKey and members[activeKey] or nil

    f.qMemberPool:Begin()
    local qBarW = math.max(240, f.qMemberBar:GetWidth() or 360)
    local qCount = math.max(1, math.min(#order, 5))
    local qPillW = math.max(50, math.min(72, math.floor((qBarW - (qCount - 1) * 4) / qCount)))
    local x = 0
    for i = 1, math.min(#order, 5) do
        local m = members[order[i]]
        if m then
            local b = f.qMemberPool:Acquire(f.qMemberBar)
            b:SetPoint("TOPLEFT", f.qMemberBar, "TOPLEFT", x, 0)
            b:SetWidth(qPillW)
            b:SetLabelText(m.name)
            b:SetActiveState(activeKey == m.key)
            local mKey = m.key
            b:SetScript("OnClick", function()
                ns.Store:Patch("ui", { inspectedMember = mKey })
            end)
            x = x + qPillW + 4
        end
    end
    f.qMemberPool:End()

    local filters = {
        { k = "missing_party", lbl = L.QFILTER_MISSING_PARTY },
        { k = "missing_me", lbl = L.QFILTER_MISSING_ME },
        { k = "all", lbl = L.QFILTER_ALL },
    }
    f.qFilterPool:Begin()
    local fx = 0
    for _, fl in ipairs(filters) do
        local b = f.qFilterPool:Acquire(f.qFilterBar)
        b:SetPoint("TOPLEFT", f.qFilterBar, "TOPLEFT", fx, 0)
        b:SetWidth(86)
        b:SetLabelText(fl.lbl)
        b:SetActiveState((ui.questFilter or "missing_party") == fl.k)
        local fk = fl.k
        b:SetScript("OnClick", function()
            ns.Store:Patch("ui", { questFilter = fk })
        end)
        fx = fx + 90
    end
    f.qFilterPool:End()

    local qList = ns.QuestDiffService:GetMemberQuests(activeKey, ui.questFilter or "missing_party")
    local rowW = math.max(240, (f.qScroll:GetWidth() or 360) - 4)
    f.qContent:SetWidth(rowW)

    f.questRowPool:Begin()
    local y = 0
    for _, q in ipairs(qList) do
        local row = f.questRowPool:Acquire(f.qContent)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", f.qContent, "TOPLEFT", 0, -y)
        row:SetWidth(rowW)
        row.title:SetText(q.title)
        local stText = q.complete and L.QSTATUS_COMPLETE or L.QSTATUS_PROGRESS
        local missText = (#(q.missingFor or {}) > 0) and string.format(L.QMISSING_FMT, table.concat(q.missingFor, ", ")) or L.QEVERYONE_HAS
        row.sub:SetText(stText .. " · " .. missText)

        local qid = q.questID
        if q.isMine then
            if q.pushable then
                row.actBtn:SetLabelText(L.BTN_SHARE, "gold")
                row.actBtn:SetScript("OnClick", function() ns.QuestDiffService:ShareOne(qid) end)
            else
                row.actBtn:SetLabelText(L.BTN_LOCKED, "dim")
                row.actBtn:SetScript("OnClick", nil)
            end
        else
            row.actBtn:SetLabelText(L.BTN_ASK, "azure")
            row.actBtn:SetScript("OnClick", function() ns.QuestDiffService:AskToShare(qid) end)
        end
        y = y + 52
    end
    f.questRowPool:End()
    f.qContent:SetHeight(math.max(40, y))

    if #qList == 0 then
        f.emptyQuests:SetText(string.format(L.QEMPTY_FILTER, (activeMember and activeMember.name) or tostring(activeKey or "")))
        f.emptyQuests:Show()
    else
        f.emptyQuests:Hide()
    end

    if activeMember then
        f.ctxLabel:SetText(string.format(L.DRAWER_CTX_QUESTS, activeMember.name, tostring(activeMember.providerName or "Native")))
    end
end

function InspectorDrawer:RenderPlansTab(f, sess)
    local L = ns.L
    local members = sess.members or {}
    local order = sess.memberOrder or {}
    local cardW = math.max(240, (f.pScroll:GetWidth() or 360) - 4)
    f.pContent:SetWidth(cardW)

    f.planCardPool:Begin()
    local y = 0
    for i = 1, #order do
        local m = members[order[i]]
        if m then
            local card = f.planCardPool:Acquire(f.pContent)
            card:ClearAllPoints()
            card:SetPoint("TOPLEFT", f.pContent, "TOPLEFT", 0, -y)
            card:SetWidth(cardW)
            local r, g, b = ns.Platform.Group:GetClassRGB(m.classToken)
            card.name:SetText(m.name .. (m.isTempLeader and " (Temp Lead)" or (m.isLeader and " (Lead)" or "")))
            card.name:SetTextColor(r, g, b, 1)
            card.prov:SetText(tostring(m.providerName or "Native"))
            T:Text(card.prov, (m.provider == "queston") and "emerald" or "slate")

            local stopStr = (m.plan and m.plan.stop and m.plan.stop ~= "") and (" (" .. m.plan.stop .. ")") or ""
            card.plan:SetText(tostring((m.plan and m.plan.title) or L.TIP_NO_PLAN) .. stopStr)

            if m.waypoint and (m.waypoint.mapID or 0) > 0 then
                card.wp:SetText(string.format("WP: %s (%.1f, %.1f)", tostring(m.waypoint.title or ""), (m.waypoint.x or 0) * 100, (m.waypoint.y or 0) * 100))
            else
                card.wp:SetText("WP: " .. L.TIP_NO_WP)
            end
            y = y + 78
        end
    end
    f.planCardPool:End()
    f.pContent:SetHeight(math.max(40, y))
    f.ctxLabel:SetText(string.format(L.DRAWER_CTX_PLANS, #order))
end

function InspectorDrawer:Render()
    if not self.frame or not self.anchorHub then
        return
    end
    local ui = ns.Store:Get("ui")
    if not ui.drawerOpen or not ui.hubOpen then
        self.frame:Hide()
        return
    end
    local sess = ns.Store:Get("session")
    local f = self.frame
    self:UpdateAnchor()
    f:Show()

    local activeTab = ui.drawerTab or "map"
    for key, btn in pairs(f.tabBtns) do
        local isAct = (key == activeTab)
        T:Text(btn.label, isAct and "gold" or "muted")
        if isAct then btn.underline:Show() else btn.underline:Hide() end
    end

    f.mapPane:Hide()
    f.questsPane:Hide()
    f.plansPane:Hide()
    if activeTab == "map" then
        f.mapPane:Show()
        self:RenderMapTab(f, sess, ui)
    elseif activeTab == "quests" then
        f.questsPane:Show()
        self:RenderQuestsTab(f, sess, ui)
    else
        f.plansPane:Show()
        self:RenderPlansTab(f, sess)
    end
end

function InspectorDrawer:OnInit()
    -- Rendered by HubView:Render() as a single coordinated pass (no duplicate subscriptions).
end

ns.Kernel:Register("InspectorDrawer", InspectorDrawer)
