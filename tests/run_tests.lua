-- Pure Lua 5.1 Unit Test Suite for PartySync for Queston.
-- Run with: lua5.1 tests/run_tests.lua

local passed = 0
local failed = 0

local function Assert(cond, msg)
    if cond then
        passed = passed + 1
    else
        failed = failed + 1
        print("FAIL: " .. tostring(msg))
    end
end

local function AssertEq(actual, expected, msg)
    Assert(actual == expected, string.format("%s (expected %s, got %s)", tostring(msg), tostring(expected), tostring(actual)))
end

-- Minimal namespace loader
local ns = {}
local function LoadModule(path)
    local chunk, err = loadfile(path)
    if not chunk then
        error("Failed to load " .. path .. ": " .. tostring(err))
    end
    chunk("PartySync", ns)
end

-- Load pure-Lua modules & services
LoadModule("Locales/enUS.lua")
LoadModule("Framework/Logger.lua")
LoadModule("Framework/EventBus.lua")
LoadModule("Framework/Schema.lua")
LoadModule("Framework/Store.lua")
LoadModule("Framework/Scheduler.lua")
LoadModule("Framework/Kernel.lua")
LoadModule("Net/Framer.lua")
LoadModule("Net/Codec.lua")
LoadModule("Providers/Registry.lua")

-- Suite 1: Schema validation & SafeDimension
do
    local db = ns.Schema:SanitizeDB({
        enabled = false,
        minimapAngle = 410,
        hubWidth = 200,      -- below min 640
        hubHeight = 2500,    -- above max 880
        guidedWidth = 520,   -- must NOT be wrapped % 360 to 160!
        mode = "invalid",
    })
    AssertEq(db.enabled, false, "Schema preserves explicit false boolean")
    AssertEq(db.minimapAngle, 50, "Schema wraps minimapAngle mod 360")
    AssertEq(db.hubWidth, 640, "Schema clamps hubWidth to min")
    AssertEq(db.hubHeight, 880, "Schema clamps hubHeight to max")
    AssertEq(db.guidedWidth, 520, "Schema never angle-wraps dimensions")
    AssertEq(db.mode, "tactical", "Schema falls back on invalid enum")
end

-- Suite 2: EventBus coalescing & Store subscriptions
do
    local deferQueue = {}
    ns.EventBus:SetDefer(function(fn) deferQueue[#deferQueue + 1] = fn end)
    local calls = 0
    local lastVal = nil
    ns.Store:Subscribe("ui", "test_owner", function(val)
        calls = calls + 1
        lastVal = val.mode
    end)
    ns.Store:Patch("ui", { mode = "guided" })
    ns.Store:Patch("ui", { mode = "tactical" })
    ns.Store:Patch("ui", { mode = "guided" })
    AssertEq(calls, 0, "Coalesced Store notifications do not fire synchronously")
    while #deferQueue > 0 do
        table.remove(deferQueue, 1)()
    end
    AssertEq(calls, 1, "Three rapid Store patches coalesce into 1 notification")
    AssertEq(lastVal, "guided", "Coalesced Store delivers latest value")
    ns.EventBus:UnsubscribeOwner("test_owner")
    ns.Store:Patch("ui", { mode = "tactical" })
    while #deferQueue > 0 do table.remove(deferQueue, 1)() end
    AssertEq(calls, 1, "UnsubscribeOwner prevents further callbacks")
end

-- Suite 3: Framer chunking, out-of-order reassembly & TTL pruning
do
    local big = string.rep("ABCDEFGHIJ0123456789", 35) -- 700 bytes
    local frames, err = ns.Framer:Pack(42, "SYNC_PLAN", big)
    Assert(frames ~= nil and err == nil, "Framer packs large payload")
    Assert(#frames >= 3, "Framer splits 700-byte payload into >= 3 chunks")
    for i, f in ipairs(frames) do
        Assert(#f <= 255, "Frame " .. i .. " respects <= 255 byte limit")
        Assert(not f:find("|", 1, true), "Frame " .. i .. " contains no raw '|' chat escape char")
    end

    local r = ns.Framer:NewReassembler(20)
    -- Push out of order: last, first, middle
    local t1, p1 = r:Push("Alice", frames[#frames], 100)
    Assert(t1 == nil and p1 == nil, "Reassembler waits for remaining chunks")
    for i = 1, #frames - 2 do
        r:Push("Alice", frames[i], 101)
    end
    local tFinal, pFinal, eFinal = r:Push("Alice", frames[#frames - 1], 102)
    AssertEq(eFinal, nil, "Reassembler finishes without error")
    AssertEq(tFinal, "SYNC_PLAN", "Reassembler preserves message type")
    AssertEq(pFinal, big, "Reassembler reconstructs exact payload out of order")

    -- TTL expiry test
    r:Push("Bob", frames[1], 10)
    AssertEq(r:PendingCount(), 1, "Bob pending chunk recorded")
    r:Push("Carol", "V2^99^1/1^HELLO_REQ^", 50) -- now=50 > 10+20
    AssertEq(r:PendingCount(), 0, "Stale chunk pruned after TTL")

    -- Malformed frame
    local mType, _, mErr = r:Push("Eve", "GARBAGE", 60)
    Assert(mType == nil and mErr ~= nil, "Malformed frame rejected")
end

-- Suite 4: Codec round-trips for all 13 message types + escaping + UTF-8 truncation
do
    local cases = {
        { "HELLO_REQ", {} },
        { "QLOG_REQ", {} },
        { "HELLO", { ver = "1.0.0", caps = "plan,waypoint", planProvider = "queston", planSig = "zone:1431" } },
        { "PLAN_STATE", { provider = "queston", sig = "zone:1431", stop = "4/11", title = "Duskwood; Chains, Pt|1", isCatchUp = true } },
        { "MEMBER_WP", { questID = 66, mapID = 1431, x = 0.2345, y = 0.3512, title = "Raven Hill" } },
        { "SYNC_REQ", { wantPlan = true, wantWP = false } },
        { "SYNC_PLAN", { seq = 7, provider = "queston", format = "qr1", fallbackTitle = "Stalvan", code = "R|1|zone:1431|QR1:abc;def" } },
        { "SYNC_WP", { seq = 8, title = "Catch-Up", stops = { { questID = 66, mapID = 1431, x = 0.23, y = 0.35, title = "Pick up, A; B" } } } },
        { "SYNC_ACK", { seq = 7, status = "ok", detail = "Duskwood Chains" } },
        { "QLOG_DATA", { ids = { 65, 66, 226 } } },
        { "CHAIN_QUERY", { ids = { 1, 2, 3 } } },
        { "CHAIN_REPLY", { ids = { 1, 2 } } },
        { "SHARE_REQ", { questID = 228 } },
    }
    for _, c in ipairs(cases) do
        local enc, eErr = ns.Codec:Encode(c[1], c[2])
        Assert(enc ~= nil and eErr == nil, "Codec Encode " .. c[1])
        Assert(not enc:find("|", 1, true), "Codec Encode " .. c[1] .. " emits zero raw '|' chars")
        local packed, pErr = ns.Framer:Pack(1, c[1], enc)
        Assert(packed ~= nil and pErr == nil, "Framer Pack " .. c[1])
        for fi, frm in ipairs(packed) do
            Assert(not frm:find("|", 1, true), "Wire frame " .. c[1] .. "#" .. fi .. " has zero raw '|' chars")
        end
        local dec, dErr = ns.Codec:Decode(c[1], enc)
        Assert(type(dec) == "table" and dErr == nil, "Codec Decode " .. c[1])
        if c[1] == "PLAN_STATE" then
            AssertEq(dec.title, "Duskwood; Chains, Pt|1", "Codec escapes/unescapes delimiters in title")
            AssertEq(dec.isCatchUp, true, "Codec preserves isCatchUp flag")
        elseif c[1] == "SYNC_PLAN" then
            AssertEq(dec.code, c[2].code, "Codec preserves plan code with semicolons")
        elseif c[1] == "QLOG_DATA" then
            AssertEq(#dec.ids, 3, "Codec decodes ID list")
        elseif c[1] == "SHARE_REQ" then
            AssertEq(dec.questID, 228, "Codec decodes SHARE_REQ questID")
        end
    end
    local utf8 = ns.Codec:TruncateUTF8("Café", 4) -- 'é' is 2 bytes (bytes 4-5)
    AssertEq(utf8, "Caf", "TruncateUTF8 does not split multi-byte sequence")
end

-- Suite 5: ProviderRegistry priority & capability fallback
do
    ns.ProviderRegistry:Reset()
    local attachCount, detachCount = 0, 0
    local highAvail = true
    ns.ProviderRegistry:Register({
        id = "native",
        displayName = "Native Fallback",
        priority = 10,
        IsAvailable = function() return true end,
        capabilities = { waypoint = { kind = "native_wp" } },
    })
    ns.ProviderRegistry:Register({
        id = "mock_q",
        displayName = "Mock Queston",
        priority = 100,
        IsAvailable = function() return highAvail end,
        OnAttach = function() attachCount = attachCount + 1 end,
        OnDetach = function() detachCount = detachCount + 1 end,
        capabilities = { plan = { kind = "q_plan" }, waypoint = { kind = "q_wp" } },
    })

    local wpCap, wpProv = ns.ProviderRegistry:GetCapability("waypoint")
    AssertEq(wpProv.id, "mock_q", "Registry picks higher-priority provider")
    AssertEq(wpCap.kind, "q_wp", "Registry returns winning capability driver")

    highAvail = false
    local fbCap, fbProv = ns.ProviderRegistry:GetCapability("waypoint")
    AssertEq(fbProv.id, "native", "Registry gracefully falls back when primary unavailable")
    AssertEq(fbCap.kind, "native_wp", "Fallback waypoint driver returned")
    AssertEq(ns.ProviderRegistry:GetCapability("plan"), nil, "Missing capability returns nil safely")

    ns.Kernel.active = true
    highAvail = true
    ns.ProviderRegistry:Refresh()
    AssertEq(attachCount, 1, "Registry calls OnAttach on wake/availability")
    highAvail = false
    ns.ProviderRegistry:Refresh()
    AssertEq(detachCount, 1, "Registry calls OnDetach when unavailable")
    ns.Kernel.active = false
end

-- Suite 6: QuestDiffService & ChainService DAG analysis
do
    -- Inject deterministic mock Platform & Provider
    ns.Platform = {
        Time = { Now = function() return 100 end, After = function(_, fn) fn() end },
        Combat = { InLockdown = function() return false end },
        Group = {
            IsInParty = function() return true end,
            IsLeader = function() return true end,
            PlayerName = function() return "Anteryus" end,
            ShortName = function(_, s) return s end,
            GetUnitClass = function() return "PALADIN" end,
            GetClassRGB = function() return 1, 0.5, 0.7 end,
            GetPartyUnits = function()
                return { { unit = "party1", name = "Lyra", classToken = "MAGE", isLeader = false } }
            end,
        },
        QuestLog = {
            GetMyQuests = function()
                return {
                    { questID = 66, title = "Stalvan Pt 3", complete = false, pushable = true },
                    { questID = 200, title = "Embalmer Pt 2", complete = false, pushable = false },
                }, {
                    [66] = { questID = 66, title = "Stalvan Pt 3", complete = false, pushable = true },
                    [200] = { questID = 200, title = "Embalmer Pt 2", complete = false, pushable = false },
                }
            end,
            GetTitle = function(_, qid)
                local names = { [64] = "Stalvan Pt 1", [65] = "Stalvan Pt 2", [66] = "Stalvan Pt 3", [199] = "Embalmer Pt 1", [200] = "Embalmer Pt 2" }
                return names[qid] or ""
            end,
            IsCompleted = function(_, qid) return qid == 64 or qid == 65 end,
            IsUnitOnQuest = function() return false end,
        },
    }
    ns.Router = { Send = function() return true end, RegisterHandler = function() end, UnregisterOwner = function() end }

    ns.ProviderRegistry:Reset()
    ns.ProviderRegistry:Register({
        id = "mock_chains",
        displayName = "Mock Queston",
        priority = 100,
        IsAvailable = function() return true end,
        capabilities = {
            chains = {
                GetOrderedPrerequisites = function(_, qid)
                    if qid == 66 then return { chainTitle = "Legend of Stalvan", steps = { 64, 65 } } end
                    if qid == 200 then return { chainTitle = "Embalmer", steps = { 199 } } end
                    return nil
                end,
                GetStarterPoint = function(_, qid)
                    return { questID = qid, mapID = 1431, x = 0.73, y = 0.46, giver = "Clerk", zone = "Duskwood", title = "Q" .. qid }
                end,
                IsQuestCompleted = function(_, qid) return qid == 64 or qid == 65 end,
            },
        },
    })

    LoadModule("Services/QuestDiffService.lua")
    LoadModule("Services/ChainService.lua")

    ns.QuestDiffService.remoteLogs = { Lyra = { [64] = true } }
    local diff = ns.QuestDiffService:ComputeDiff()
    AssertEq(#diff.missingFromParty, 2, "Diff detects 2 quests missing from Lyra")
    AssertEq(#diff.missingFromMe, 1, "Diff detects 1 quest Lyra has that I lack")

    -- Stalvan: Anteryus done 64+65, in log 66; Lyra only has 64 -> catchup (missing 65)
    -- Embalmer: nobody has/done 199 -> everyone missing
    local chains = ns.ChainService:Analyze(true)
    AssertEq(#chains, 2, "ChainService detects both chains")
    AssertEq(chains[1].mode, "catchup", "Catch-up chain ranked first")
    AssertEq(chains[1].chainTitle, "Legend of Stalvan", "Stalvan is catch-up")
    AssertEq(chains[2].mode, "everyone", "Everyone-missing chain ranked second")
end

-- Suite 7: Regression tests (v1.0.1) — Store prefs isolation & ProviderRegistry OnInit scan
do
    ns.EventBus:FlushCoalesced()
    local rawDB = { enabled = true, showMinimapButton = true }
    local fired = 0
    local deferQueue = {}
    ns.EventBus:SetDefer(function(fn) deferQueue[#deferQueue + 1] = fn end)
    ns.Store:Set("prefs", rawDB, true)
    ns.Store:Subscribe("prefs", "reg_test", function() fired = fired + 1 end)
    -- Simulate Blizzard Settings mutating rawDB directly before calling Patch
    rawDB.showMinimapButton = false
    ns.Store:Patch("prefs", { showMinimapButton = false })
    while #deferQueue > 0 do table.remove(deferQueue, 1)() end
    AssertEq(fired, 1, "Store shallow copy ensures external DB mutation still notifies subscribers")
    ns.EventBus:UnsubscribeOwner("reg_test")

    -- ProviderRegistry OnInit populates capability summary even while dormant
    ns.Kernel.active = false
    ns.ProviderRegistry:OnInit()
    local prov = ns.Store:Get("localState").providers
    Assert(type(prov) == "table" and prov.capCount >= 1, "ProviderRegistry OnInit populates cap summary while dormant")
end

-- Suite 8: Peer discovery (v1.0.3) — space-delimited names, secret values, symmetric reply & Router retry
do
    local secretSentinel = "__SECRET__"
    local prevIsSecret = rawget(_G, "issecretvalue")
    rawset(_G, "issecretvalue", function(v) return v == secretSentinel end)

    local prevCChatInfo = rawget(_G, "C_ChatInfo")
    local prevUnitFullName = rawget(_G, "UnitFullName")
    local prevIsInGroup = rawget(_G, "IsInGroup")
    local prevIsInRaid = rawget(_G, "IsInRaid")
    local prevUnitExists = rawget(_G, "UnitExists")
    local prevUnitIsGroupLeader = rawget(_G, "UnitIsGroupLeader")
    local prevUnitClass = rawget(_G, "UnitClass")
    local prevGetTime = rawget(_G, "GetTime")
    local prevCTimer = rawget(_G, "C_Timer")

    local fakeTime = 200
    local timers = {}
    local sendCalls = {}
    local sendMode = "ok"

    rawset(_G, "GetTime", function() return fakeTime end)
    rawset(_G, "C_Timer", { After = function(_, fn) timers[#timers + 1] = fn end })
    rawset(_G, "IsInGroup", function() return true end)
    rawset(_G, "IsInRaid", function() return false end)
    rawset(_G, "UnitExists", function(u) return u == "party1" or u == "player" end)
    rawset(_G, "UnitIsGroupLeader", function(u) return u == "player" end)
    rawset(_G, "UnitClass", function(u)
        if u == "player" then return "Paladin", "PALADIN" end
        return "Mage", "MAGE"
    end)
    rawset(_G, "UnitFullName", function(u)
        if u == "player" then return "Anteryus", "Moonlight" end
        if u == "party1" then return "Anterya", "Moonlight" end
        return nil
    end)
    rawset(_G, "C_ChatInfo", {
        IsAddonMessagePrefixRegistered = function() return false end,
        RegisterAddonMessagePrefix = function() return 0 end,
        SendAddonMessage = function(prefix, msg, chan)
            sendCalls[#sendCalls + 1] = { prefix = prefix, msg = msg, chan = chan }
            if sendMode == "throttle_once" then
                sendMode = "ok"
                return 3
            elseif sendMode == "refuse" then
                return 9
            end
            return 0
        end,
    })

    LoadModule("Platform/Forever16001.lua")
    AssertEq(ns.Platform.Group:ShortName("Anterya-Moonlight"), "Anterya", "ShortName strips hyphen realm")
    AssertEq(ns.Platform.Group:ShortName("Anterya Moonlight"), "Anterya", "ShortName strips space realm")
    AssertEq(ns.Platform.Group:ShortName("Anterya"), "Anterya", "ShortName preserves bare name")
    AssertEq(ns.Platform.Group:ShortName(secretSentinel), nil, "ShortName rejects secret value")
    AssertEq(ns.Platform.Group:IsSelf("Anteryus Moonlight"), true, "IsSelf matches space-delimited self")
    AssertEq(ns.Platform.Group:IsSelf("anteryus-moonlight"), true, "IsSelf matches case-insensitive hyphen self")
    AssertEq(ns.Platform.Group:IsSelf(secretSentinel), false, "IsSelf rejects secret value")

    -- Test Router stats & throttle retry
    LoadModule("Net/Router.lua")
    ns.Router:OnInit()
    ns.Router.stats = { sent = 0, received = 0, refused = 0, retried = 0 }
    sendCalls = {}
    timers = {}
    sendMode = "ok"
    local ok1 = ns.Router:Send("HELLO_REQ", {})
    Assert(ok1 == true, "Router:Send ok returns true")
    AssertEq(ns.Router.stats.sent, 1, "Router stats.sent incremented")

    sendMode = "refuse"
    local ok2, err2 = ns.Router:Send("HELLO_REQ", {})
    AssertEq(ok2, false, "Router:Send refused returns false")
    AssertEq(err2, "general_error", "Router:Send maps result 9")
    AssertEq(ns.Router.stats.refused, 1, "Router stats.refused incremented")

    sendMode = "throttle_once"
    timers = {}
    local ok3 = ns.Router:Send("HELLO_REQ", {})
    Assert(ok3 == true, "Router:Send throttle retry returns true")
    AssertEq(ns.Router.stats.retried, 1, "Router stats.retried incremented")
    AssertEq(#timers, 1, "Router queued one retry timer")
    timers[1]()
    AssertEq(ns.Router.stats.sent, 2, "Router retry succeeded and incremented stats.sent")

    -- Test SessionService peer discovery with space-delimited sender & single symmetric reply
    LoadModule("Services/SessionService.lua")
    ns.Kernel.active = true
    ns.SessionService:OnSleep()
    ns.SessionService:OnWake()
    -- Clear initial wake timers/sends
    timers = {}
    sendCalls = {}
    fakeTime = 210

    -- First HELLO from space-delimited "Anterya Moonlight"
    local helloFrame = ns.Framer:Pack(50, "HELLO", ns.Codec:Encode("HELLO", {
        ver = "1.0.3",
        caps = "plan,waypoint",
        planProvider = "native",
        planSig = "none",
    }))[1]
    ns.Router:OnAddonMessage(ns.Framer.PREFIX, helloFrame, "PARTY", "Anterya Moonlight", false)
    local sess = ns.Store:Get("session")
    Assert(sess.members.Anterya ~= nil, "Party member Anterya exists in session")
    AssertEq(sess.members.Anterya.hasAddon, true, "HELLO from 'Anterya Moonlight' marks Anterya hasAddon=true")
    AssertEq(sess.members.Anterya.version, "1.0.3", "Version recorded from HELLO")

    -- Drain the single symmetric staggered reply (HELLO + PLAN_STATE + MEMBER_WP)
    local replyTimerCount = #timers
    AssertEq(replyTimerCount, 3, "First HELLO triggers one staggered reply (HELLO + PLAN_STATE + MEMBER_WP)")
    while #timers > 0 do
        table.remove(timers, 1)()
    end
    local sendsAfterFirst = #sendCalls
    AssertEq(sendsAfterFirst, 3, "Staggered reply sent 3 messages")

    -- Second HELLO from same peer must NOT trigger another symmetric reply
    timers = {}
    fakeTime = 220
    ns.Router:OnAddonMessage(ns.Framer.PREFIX, helloFrame, "PARTY", "Anterya-Moonlight", false)
    AssertEq(#timers, 0, "Second HELLO does not trigger duplicate reply")

    -- Restore globals
    rawset(_G, "issecretvalue", prevIsSecret)
    rawset(_G, "C_ChatInfo", prevCChatInfo)
    rawset(_G, "UnitFullName", prevUnitFullName)
    rawset(_G, "IsInGroup", prevIsInGroup)
    rawset(_G, "IsInRaid", prevIsInRaid)
    rawset(_G, "UnitExists", prevUnitExists)
    rawset(_G, "UnitIsGroupLeader", prevUnitIsGroupLeader)
    rawset(_G, "UnitClass", prevUnitClass)
    rawset(_G, "GetTime", prevGetTime)
    rawset(_G, "C_Timer", prevCTimer)
end

-- Suite 9: PlanDriver async follow safety & gamepad Settings taint fix (v1.0.4)
do
    local prevQF = rawget(_G, "QuestonForever")
    local prevIsUsingGamepad = rawget(_G, "IsUsingGamepad")
    local prevSettings = rawget(_G, "Settings")
    local prevSettingsUtil = rawget(_G, "C_SettingsUtil")
    local prevInCombat = rawget(_G, "InCombatLockdown")

    local charState = { chosen = "zone:1424", following = false }
    local syncFollowCalls = 0
    local prepareDungeonArg
    local focusCalls = 0

    local mockPlanner = {
        CharState = function() return charState end,
        Shown = function() return { id = "zone:1424", title = "Arathi" } end, -- still old plan!
        SetMix = function(_, keys)
            charState.mix = (#keys >= 2) and keys or nil
        end,
        SetPartsOrdered = function(_, ord)
            charState.mixOrdered = ord and true or nil
        end,
        PrepareDungeon = function(_, id)
            prepareDungeonArg = id
            charState.chosen = "dungeon:" .. tostring(id)
        end,
        RequestPlan = function() end,
        Follow = function()
            syncFollowCalls = syncFollowCalls + 1
            charState.chosen = "zone:1424" -- mimics QuestonForever overwriting chosen with old Shown()
        end,
        PartTitle = function(_, k) return k end,
    }

    local mockQF = {
        Planner = mockPlanner,
        PlanRoutes = {
            Decode = function(_, code)
                if code == "QR1:mock" then
                    return { v = 1, name = "The Drowned City", order = "mine", parts = { { k = "dungeon", id = 16550 } } }
                end
                return nil, "bad"
            end,
            Follow = function()
                charState.chosen = "dungeon:16550"
                return true
            end,
        },
        PlanShelf = {
            Focus = function(_, keys, title)
                focusCalls = focusCalls + 1
                charState.mix = keys
                charState.chosen = "mix"
                return title ~= nil
            end,
            Focused = function() return nil end,
            EndFocus = function() end,
        },
        GuideBroker = { TakeOver = function() end },
        RequestRefresh = function() end,
    }

    rawset(_G, "QuestonForever", mockQF)
    rawset(_G, "InCombatLockdown", function() return false end)

    LoadModule("Providers/Queston/Bridge.lua")
    LoadModule("Providers/Queston/PlanDriver.lua")

    local doneOk = false
    ns.QuestonPlanDriver:Apply({ code = "R|1|dungeon:16550|QR1:mock", fallbackTitle = "The Drowned City" }, function(ok)
        doneOk = ok
    end)
    AssertEq(doneOk, true, "PlanDriver R| route apply succeeds")
    AssertEq(syncFollowCalls, 0, "PlanDriver R| does NOT call planner:Follow() synchronously")
    AssertEq(charState.chosen, "dungeon:16550", "PlanDriver R| preserves new chosen plan (not reverted to old Shown())")
    AssertEq(charState.following, true, "PlanDriver R| marks following=true")

    -- F| focus plan
    syncFollowCalls = 0
    local focusOk = false
    ns.QuestonPlanDriver:Apply({ code = "F|Catch-Up|quest:65", fallbackTitle = "Catch-Up" }, function(ok)
        focusOk = ok
    end)
    AssertEq(focusOk, true, "PlanDriver F| focus apply succeeds")
    AssertEq(focusCalls, 1, "PlanDriver F| calls PlanShelf:Focus")
    AssertEq(syncFollowCalls, 0, "PlanDriver F| does NOT call planner:Follow() synchronously")

    -- K| single dungeon raw key
    syncFollowCalls = 0
    prepareDungeonArg = nil
    charState.mix = nil
    local rawOk = false
    ns.QuestonPlanDriver:Apply({ code = "K|1|dungeon:16550", fallbackTitle = "The Drowned City" }, function(ok)
        rawOk = ok
    end)
    AssertEq(rawOk, true, "PlanDriver K| single dungeon apply succeeds")
    AssertEq(prepareDungeonArg, 16550, "PlanDriver K| calls PrepareDungeon(16550)")
    AssertEq(syncFollowCalls, 0, "PlanDriver K| does NOT call planner:Follow() synchronously")

    -- Gamepad Settings OpenCategory safety
    local openToCatCalls = 0
    local settingsUtilCalls = 0
    rawset(_G, "Settings", {
        OpenToCategory = function() openToCatCalls = openToCatCalls + 1 end,
    })
    rawset(_G, "C_SettingsUtil", {
        OpenSettingsPanel = function() settingsUtilCalls = settingsUtilCalls + 1 end,
    })
    local mockCat = { GetID = function() return 42 end }

    rawset(_G, "IsUsingGamepad", function() return true end)
    local gpOk, gpErr = ns.Platform.Settings:OpenCategory(mockCat)
    AssertEq(gpOk, false, "Settings:OpenCategory blocks opening on gamepad")
    AssertEq(gpErr, "gamepad", "Settings:OpenCategory returns gamepad reason")
    AssertEq(openToCatCalls, 0, "Settings.OpenToCategory never called on gamepad")
    AssertEq(settingsUtilCalls, 0, "C_SettingsUtil.OpenSettingsPanel never called on gamepad")

    rawset(_G, "IsUsingGamepad", function() return false end)
    local kbOk = ns.Platform.Settings:OpenCategory(mockCat)
    AssertEq(kbOk, true, "Settings:OpenCategory succeeds on keyboard/mouse")
    AssertEq(settingsUtilCalls, 1, "Settings:OpenCategory prefers C_SettingsUtil.OpenSettingsPanel on keyboard/mouse")
    AssertEq(openToCatCalls, 0, "Settings.OpenToCategory not used when C_SettingsUtil.OpenSettingsPanel exists")

    rawset(_G, "QuestonForever", prevQF)
    rawset(_G, "IsUsingGamepad", prevIsUsingGamepad)
    rawset(_G, "Settings", prevSettings)
    rawset(_G, "C_SettingsUtil", prevSettingsUtil)
    rawset(_G, "InCombatLockdown", prevInCombat)
end

-- Suite 10: Token-bucket priority throttle queue (v1.0.5)
do
    local prevCChatInfo = rawget(_G, "C_ChatInfo")
    local prevIsInGroup = rawget(_G, "IsInGroup")
    local prevIsInRaid = rawget(_G, "IsInRaid")
    local prevGetTime = rawget(_G, "GetTime")
    local prevCTimer = rawget(_G, "C_Timer")

    local fakeTime = 300
    local timers = {}
    local sentLog = {}
    local sendBehavior = "ok"
    local throttleCount = 0

    rawset(_G, "GetTime", function() return fakeTime end)
    rawset(_G, "C_Timer", { After = function(_, fn) timers[#timers + 1] = fn end })
    rawset(_G, "IsInGroup", function() return true end)
    rawset(_G, "IsInRaid", function() return false end)
    rawset(_G, "C_ChatInfo", {
        IsAddonMessagePrefixRegistered = function() return true end,
        RegisterAddonMessagePrefix = function() return 0 end,
        SendAddonMessage = function(_, msg)
            if sendBehavior == "throttle_twice" and throttleCount < 2 then
                throttleCount = throttleCount + 1
                return 3
            elseif sendBehavior == "lockdown_once" then
                sendBehavior = "ok"
                return 11
            elseif sendBehavior == "fatal" then
                return 9
            end
            sentLog[#sentLog + 1] = msg
            return 0
        end,
    })

    LoadModule("Platform/Forever16001.lua")
    LoadModule("Net/Router.lua")

    local function ResetRouter()
        ns.Router.stats = {
            sent = 0, received = 0, refused = 0, retried = 0,
            throttled = 0, coalesced = 0, dropped = 0,
        }
        ns.Router:OnInit()
        timers = {}
        sentLog = {}
        sendBehavior = "ok"
        throttleCount = 0
    end

    -- 1. Token-bucket burst cap (6 immediate, remaining queued & drained)
    ResetRouter()
    for i = 1, 8 do
        ns.Router:Send("SYNC_ACK", { seq = i, status = "ok", detail = "d" })
    end
    AssertEq(#sentLog, 6, "Token bucket sends at most 6 burst frames immediately")
    AssertEq(ns.Router:GetQueueDepth(), 2, "Remaining 2 frames queued for pacing")
    while #timers > 0 do
        table.remove(timers, 1)()
    end
    AssertEq(#sentLog, 8, "Paced pump drains all 8 frames cleanly")
    AssertEq(ns.Router:GetQueueDepth(), 0, "Queue empty after drain")

    -- 2. Priority preemption: SYNC_WP (high) beats QLOG_DATA (low)
    ResetRouter()
    ns.Router.tokens = 0
    ns.Router.tokensAt = fakeTime
    ns.Router:Send("QLOG_DATA", { ids = { 101 } })
    ns.Router:Send("SYNC_WP", { seq = 1, title = "Go", stops = { { questID = 1, mapID = 1431, x = 0.5, y = 0.5, title = "Spot" } } })
    AssertEq(#sentLog, 0, "Nothing sent while bucket empty")
    fakeTime = fakeTime + 2.0
    while #timers > 0 do
        table.remove(timers, 1)()
    end
    AssertEq(#sentLog, 2, "Both queued messages sent after refill")
    Assert(sentLog[1]:find("SYNC_WP", 1, true) ~= nil, "High-priority SYNC_WP preempts low-priority QLOG_DATA")
    Assert(sentLog[2]:find("QLOG_DATA", 1, true) ~= nil, "Low-priority QLOG_DATA sent second")

    -- 3. Coalescing: 3 queued PLAN_STATE collapse to 1 latest
    ResetRouter()
    ns.Router.tokens = 0
    ns.Router.tokensAt = fakeTime
    ns.Router:Send("PLAN_STATE", { provider = "queston", sig = "a", stop = "1/3", title = "First" })
    ns.Router:Send("PLAN_STATE", { provider = "queston", sig = "b", stop = "2/3", title = "Second" })
    ns.Router:Send("PLAN_STATE", { provider = "queston", sig = "c", stop = "3/3", title = "Third" })
    AssertEq(ns.Router:GetQueueDepth(), 1, "Three queued PLAN_STATE coalesce to 1")
    AssertEq(ns.Router.stats.coalesced, 2, "stats.coalesced counts 2 replaced snapshots")
    fakeTime = fakeTime + 1.0
    while #timers > 0 do
        table.remove(timers, 1)()
    end
    AssertEq(#sentLog, 1, "Only coalesced PLAN_STATE sent")
    Assert(sentLog[1]:find("Third", 1, true) ~= nil, "Coalesced PLAN_STATE keeps latest payload")

    -- 4. Exponential backoff on addon_throttle (3) & reset on success
    ResetRouter()
    sendBehavior = "throttle_twice"
    ns.Router:Send("SYNC_REQ", { wantPlan = true, wantWP = true })
    AssertEq(ns.Router.stats.throttled, 1, "First throttle counted")
    AssertEq(ns.Router.backoffStep, 1, "First throttle sets backoffStep=1")
    local firstPause = ns.Router.pausedUntil - fakeTime
    Assert(math.abs(firstPause - 1.2) < 0.01, "First throttle backoff is 1.2s")

    table.remove(timers, 1)()
    AssertEq(ns.Router.stats.throttled, 2, "Second throttle counted")
    AssertEq(ns.Router.backoffStep, 2, "Second throttle escalates backoffStep=2")

    table.remove(timers, 1)()
    AssertEq(ns.Router.stats.sent, 1, "Third attempt succeeds after backoff")
    AssertEq(ns.Router.backoffStep, 0, "Success resets backoffStep to 0")

    -- 5. Lockdown (11) backoff & OnSleep clears queue
    ResetRouter()
    sendBehavior = "lockdown_once"
    ns.Router:Send("SYNC_REQ", { wantPlan = true, wantWP = true })
    AssertEq(ns.Router.stats.retried, 1, "Lockdown queues retry")
    AssertEq(ns.Router:GetQueueDepth(), 1, "Lockdown keeps frame in queue")
    ns.Router:OnSleep()
    AssertEq(ns.Router:GetQueueDepth(), 0, "OnSleep clears pending TX queue")

    -- 6. Fatal error drops remaining chunks of multi-chunk message
    ResetRouter()
    local bigCode = string.rep("A1B2C3D4E5", 45) -- 450 bytes -> multi-chunk
    sendBehavior = "fatal"
    local fOk, fErr = ns.Router:Send("SYNC_PLAN", { seq = 9, provider = "queston", format = "qr1", fallbackTitle = "Big", code = bigCode })
    AssertEq(fOk, false, "Fatal error returns false")
    AssertEq(fErr, "general_error", "Fatal error returns mapped reason")
    AssertEq(ns.Router:GetQueueDepth(), 0, "Fatal error drops remaining queued chunks")
    Assert(ns.Router.stats.dropped >= 1, "Fatal error counts dropped chunks")

    rawset(_G, "C_ChatInfo", prevCChatInfo)
    rawset(_G, "IsInGroup", prevIsInGroup)
    rawset(_G, "IsInRaid", prevIsInRaid)
    rawset(_G, "GetTime", prevGetTime)
    rawset(_G, "C_Timer", prevCTimer)
end

-- Suite 11: Temporary Sync Leader delegation (v1.0.6)
do
    -- 1. Codec round-trips for LEAD_OFFER, LEAD_ACCEPT, LEAD_RELEASE
    local leadCases = {
        { "LEAD_OFFER", { seq = 3, reason = "temp_lead" } },
        { "LEAD_ACCEPT", { leader = "Anteryus", accepted = true } },
        { "LEAD_ACCEPT", { leader = "Anteryus", accepted = false } },
        { "LEAD_RELEASE", {} },
    }
    for _, c in ipairs(leadCases) do
        local enc, eErr = ns.Codec:Encode(c[1], c[2])
        Assert(enc ~= nil and eErr == nil, "Codec Encode " .. c[1])
        Assert(not enc:find("|", 1, true), "Codec Encode " .. c[1] .. " has no raw '|'")
        local dec, dErr = ns.Codec:Decode(c[1], enc)
        Assert(type(dec) == "table" and dErr == nil, "Codec Decode " .. c[1])
        if c[1] == "LEAD_OFFER" then
            AssertEq(dec.seq, 3, "LEAD_OFFER seq preserved")
            AssertEq(dec.reason, "temp_lead", "LEAD_OFFER reason preserved")
        elseif c[1] == "LEAD_ACCEPT" then
            AssertEq(dec.leader, "Anteryus", "LEAD_ACCEPT leader preserved")
            AssertEq(dec.accepted, c[2].accepted, "LEAD_ACCEPT accepted preserved")
        end
    end

    -- 2. Pug-leader scenario: PugLead (no addon) is WoW leader, Anteryus & Anterya have PartySync
    local prevCChatInfo = rawget(_G, "C_ChatInfo")
    local prevUnitFullName = rawget(_G, "UnitFullName")
    local prevIsInGroup = rawget(_G, "IsInGroup")
    local prevIsInRaid = rawget(_G, "IsInRaid")
    local prevUnitExists = rawget(_G, "UnitExists")
    local prevUnitIsGroupLeader = rawget(_G, "UnitIsGroupLeader")
    local prevUnitClass = rawget(_G, "UnitClass")
    local prevGetTime = rawget(_G, "GetTime")
    local prevCTimer = rawget(_G, "C_Timer")

    local fakeTime = 400
    local sentFrames = {}
    local timers = {}

    rawset(_G, "GetTime", function() return fakeTime end)
    rawset(_G, "C_Timer", { After = function(_, fn) timers[#timers + 1] = fn end })
    rawset(_G, "IsInGroup", function() return true end)
    rawset(_G, "IsInRaid", function() return false end)
    rawset(_G, "UnitExists", function(u) return u == "player" or u == "party1" or u == "party2" end)
    rawset(_G, "UnitIsGroupLeader", function(u) return u == "party1" end) -- PugLead is leader
    rawset(_G, "UnitClass", function() return "Paladin", "PALADIN" end)
    rawset(_G, "UnitFullName", function(u)
        if u == "player" then return "Anteryus", "Moonlight" end
        if u == "party1" then return "PugLead", "Moonlight" end
        if u == "party2" then return "Anterya", "Moonlight" end
        return nil
    end)
    rawset(_G, "C_ChatInfo", {
        IsAddonMessagePrefixRegistered = function() return true end,
        RegisterAddonMessagePrefix = function() return 0 end,
        SendAddonMessage = function(_, msg)
            sentFrames[#sentFrames + 1] = msg
            return 0
        end,
    })

    LoadModule("Platform/Forever16001.lua")
    LoadModule("Net/Router.lua")
    LoadModule("Services/SessionService.lua")
    ns.Router:OnInit()
    ns.Kernel.active = true
    ns.SessionService:OnSleep()
    ns.SessionService:OnWake()
    ns.SessionService.remoteInfo["anterya"] = { ver = "1.0.6", caps = "plan,waypoint", planProvider = "queston", seenAt = fakeTime }
    ns.SessionService:RebuildSession()

    AssertEq(ns.SessionService:IsWowLeaderWithoutAddon(), true, "Detects WoW leader without addon")
    AssertEq(ns.SessionService:HasAddonPeer(), true, "Detects PartySync peer Anterya")
    AssertEq(ns.SessionService:CanOfferSyncLead(), true, "Non-leader with addon peer can offer sync lead")
    AssertEq(ns.SessionService:IsEffectiveSyncLeader(), false, "Not effective leader before acceptance")

    -- Offer sync lead
    sentFrames = {}
    AssertEq(ns.SessionService:OfferSyncLead(), true, "OfferSyncLead succeeds")
    Assert(#sentFrames == 1 and sentFrames[1]:find("LEAD_OFFER", 1, true) ~= nil, "OfferSyncLead sends LEAD_OFFER")
    AssertEq(ns.SessionService:IsEffectiveSyncLeader(), false, "Still not effective leader before LEAD_ACCEPT")

    -- Receive LEAD_ACCEPT from Anterya
    local acceptFrame = ns.Framer:Pack(77, "LEAD_ACCEPT", ns.Codec:Encode("LEAD_ACCEPT", { leader = "Anteryus", accepted = true }))[1]
    ns.Router:OnAddonMessage(ns.Framer.PREFIX, acceptFrame, "PARTY", "Anterya Moonlight", false)
    AssertEq(ns.SessionService:IsTempSyncLeader(), true, "LEAD_ACCEPT promotes initiator to Temp Sync Leader")
    AssertEq(ns.SessionService:IsEffectiveSyncLeader(), true, "Temp Sync Leader is effective sync leader")

    -- Step down sends LEAD_RELEASE and revokes temp leadership
    sentFrames = {}
    AssertEq(ns.SessionService:ReleaseSyncLead(), true, "ReleaseSyncLead succeeds")
    Assert(#sentFrames == 1 and sentFrames[1]:find("LEAD_RELEASE", 1, true) ~= nil, "ReleaseSyncLead sends LEAD_RELEASE")
    AssertEq(ns.SessionService:IsTempSyncLeader(), false, "Temp Sync Leader cleared after step down")

    -- Receiver side: receive LEAD_OFFER -> Decline -> still unauthorized
    local offerFrame = ns.Framer:Pack(78, "LEAD_OFFER", ns.Codec:Encode("LEAD_OFFER", { seq = 1, reason = "temp_lead" }))[1]
    ns.Router:OnAddonMessage(ns.Framer.PREFIX, offerFrame, "PARTY", "Anterya Moonlight", false)
    Assert(ns.SessionService.pendingOffer ~= nil, "Incoming LEAD_OFFER sets pendingOffer")
    AssertEq(ns.SessionService:IsSenderSyncLeader("Anterya", false), false, "Sender unauthorized before accept")
    AssertEq(ns.SessionService:DeclineSyncLead(), true, "DeclineSyncLead succeeds")
    Assert(ns.SessionService.pendingOffer == nil, "DeclineSyncLead clears pendingOffer")
    AssertEq(ns.SessionService:IsSenderSyncLeader("Anterya", false), false, "Sender remains unauthorized after decline")

    -- Receiver side: receive LEAD_OFFER -> Accept -> authorized -> LEAD_RELEASE revokes
    ns.Router:OnAddonMessage(ns.Framer.PREFIX, offerFrame, "PARTY", "Anterya Moonlight", false)
    AssertEq(ns.SessionService:AcceptSyncLead(), true, "AcceptSyncLead succeeds")
    AssertEq(ns.SessionService:IsSenderSyncLeader("Anterya", false), true, "AcceptSyncLead authorizes temp leader")
    local relFrame = ns.Framer:Pack(79, "LEAD_RELEASE", "")[1]
    ns.Router:OnAddonMessage(ns.Framer.PREFIX, relFrame, "PARTY", "Anterya Moonlight", false)
    AssertEq(ns.SessionService:IsSenderSyncLeader("Anterya", false), false, "LEAD_RELEASE revokes temp leader authority")

    rawset(_G, "C_ChatInfo", prevCChatInfo)
    rawset(_G, "UnitFullName", prevUnitFullName)
    rawset(_G, "IsInGroup", prevIsInGroup)
    rawset(_G, "IsInRaid", prevIsInRaid)
    rawset(_G, "UnitExists", prevUnitExists)
    rawset(_G, "UnitIsGroupLeader", prevUnitIsGroupLeader)
    rawset(_G, "UnitClass", prevUnitClass)
    rawset(_G, "GetTime", prevGetTime)
    rawset(_G, "C_Timer", prevCTimer)
end

-- Suite 12: Manual no-addon PartyChatAssistService (v1.0.8)
do
    local prevCChatInfo = rawget(_G, "C_ChatInfo")
    local prevCMap = rawget(_G, "C_Map")
    local prevCSuperTrack = rawget(_G, "C_SuperTrack")
    local prevUiMapPoint = rawget(_G, "UiMapPoint")
    local prevGetQuestLink = rawget(_G, "GetQuestLink")
    local prevIsInGroup = rawget(_G, "IsInGroup")
    local prevIsInRaid = rawget(_G, "IsInRaid")
    local prevQuestLog = ns.Platform.QuestLog

    local chatSent = {}
    local pinsSet = {}
    local canPin = true
    local inPartyNow = true
    local questLinkReturn = "|cffffff00|Hquest:66:24|h[The Legend of Stalvan]|h|r"

    rawset(_G, "IsInGroup", function() return inPartyNow end)
    rawset(_G, "IsInRaid", function() return false end)
    rawset(_G, "GetQuestLink", function(qid)
        if qid == 66 then return questLinkReturn end
        return nil
    end)
    rawset(_G, "C_ChatInfo", {
        SendChatMessage = function(msg, chan)
            chatSent[#chatSent + 1] = { msg = msg, chan = chan }
        end,
    })
    rawset(_G, "UiMapPoint", {
        CreateFromCoordinates = function(m, x, y) return { uiMapID = m, x = x, y = y } end,
    })
    rawset(_G, "C_SuperTrack", { SetSuperTrackedUserWaypoint = function() end })
    rawset(_G, "C_Map", {
        CanSetUserWaypointOnMap = function() return canPin end,
        SetUserWaypoint = function(pt) pinsSet[#pinsSet + 1] = pt; return true end,
        GetUserWaypointHyperlink = function() return "|cffffff00|Hworldmap:1431:7300:4600|h[Map Pin]|h|r" end,
        GetMapInfo = function(m) return { name = (m == 1431) and "Duskwood" or ("Map " .. tostring(m)) } end,
        GetBestMapForUnit = function() return 1431 end,
        GetPlayerMapPosition = function() return { GetXY = function() return 0.50, 0.50 end } end,
    })

    LoadModule("Platform/Forever16001.lua")
    ns.ProviderRegistry:Reset()
    ns.ProviderRegistry:Register({
        id = "mock_chat_assist",
        displayName = "Mock",
        priority = 100,
        IsAvailable = function() return true end,
        capabilities = {
            waypoint = {
                Capture = function()
                    return { questID = 66, mapID = 1431, x = 0.73, y = 0.46, title = "Clerk Daltry" }
                end,
            },
            chains = {
                GetStarterPoint = function(_, qid)
                    return { questID = qid, mapID = 1431, x = 0.73, y = 0.46, giver = "Clerk", zone = "Duskwood", title = "Stalvan" }
                end,
            },
        },
    })

    ns.QuestDiffService.ResolveTitle = function(_, qid)
        return (qid == 66) and "The Legend of Stalvan" or ("Quest " .. tostring(qid))
    end
    local mockMissing = { { questID = 66, title = "The Legend of Stalvan", pushable = true } }
    ns.QuestDiffService.ComputeDiff = function()
        return { missingFromParty = mockMissing }
    end

    LoadModule("Services/PartyChatAssistService.lua")

    -- 1. ShareNextQuestAndDestination drops pin & posts ONE line with quest + pin links
    chatSent, pinsSet = {}, {}
    local ok1, chan1 = ns.PartyChatAssistService:ShareNextQuestAndDestination()
    AssertEq(ok1, true, "ShareNextQuestAndDestination sends successfully")
    AssertEq(chan1, "PARTY", "ShareNextQuestAndDestination uses PARTY channel")
    AssertEq(#pinsSet, 1, "Drops native user waypoint pin")
    AssertEq(#chatSent, 1, "Posts exactly one chat message")
    Assert(chatSent[1].msg:find("Hquest:66", 1, true) ~= nil, "Includes clickable quest link")
    Assert(chatSent[1].msg:find("Hworldmap:1431", 1, true) ~= nil, "Includes clickable map pin link")
    Assert(#chatSent[1].msg <= 255, "Chat message respects 255-byte limit")

    -- 2. ShareNextQuest falls back to [Title] when GetQuestLink returns nil
    chatSent, pinsSet = {}, {}
    questLinkReturn = nil
    local ok2 = ns.PartyChatAssistService:ShareNextQuest()
    AssertEq(ok2, true, "ShareNextQuest succeeds without quest link")
    Assert(chatSent[1].msg:find("[The Legend of Stalvan]", 1, true) ~= nil, "Falls back to [Title] safely")
    AssertEq(#pinsSet, 1, "ShareNextQuest still drops map pin")

    -- 3. ShareNextDestination drops pin and posts zone + coords
    chatSent, pinsSet = {}, {}
    local ok3 = ns.PartyChatAssistService:ShareNextDestination()
    AssertEq(ok3, true, "ShareNextDestination succeeds")
    Assert(chatSent[1].msg:find("Clerk Daltry", 1, true) ~= nil, "Includes destination title")
    Assert(chatSent[1].msg:find("73.0, 46.0", 1, true) ~= nil, "Includes formatted coordinates")

    -- 4. Non-pinnable dungeon map skips SetUserWaypoint cleanly
    chatSent, pinsSet = {}, {}
    canPin = false
    local ok4 = ns.PartyChatAssistService:ShareNextDestination()
    AssertEq(ok4, true, "Non-pinnable map still posts destination to chat")
    AssertEq(#pinsSet, 0, "Skips SetUserWaypoint when map is not pinnable")
    canPin = true

    -- 5. ShareMissingQuestsToChat posts when missing, stays silent when none missing
    chatSent = {}
    questLinkReturn = "|cffffff00|Hquest:66:24|h[The Legend of Stalvan]|h|r"
    local ok5 = ns.PartyChatAssistService:ShareMissingQuestsToChat()
    AssertEq(ok5, true, "Posts missing quests when some are missing")
    Assert(#chatSent == 1 and chatSent[1].msg:find("Missing quests:", 1, true) ~= nil, "Formats missing quests line")
    mockMissing = {}
    chatSent = {}
    local ok5b, err5b = ns.PartyChatAssistService:ShareMissingQuestsToChat()
    AssertEq(ok5b, false, "Does not post when nobody is missing quests")
    AssertEq(err5b, "none_missing", "Returns none_missing cleanly")
    AssertEq(#chatSent, 0, "Zero chat spam when everyone has quests")

    -- 6. Solo preview drops local pin without calling SendChatMessage
    inPartyNow = false
    chatSent, pinsSet = {}, {}
    local ok6, err6 = ns.PartyChatAssistService:ShareMyLocation()
    AssertEq(ok6, false, "Solo mode does not send party chat")
    AssertEq(err6, "not_in_party", "Solo mode returns not_in_party")
    AssertEq(#chatSent, 0, "Zero SendChatMessage calls when solo")
    AssertEq(#pinsSet, 1, "Still drops local map pin in solo preview")

    rawset(_G, "C_ChatInfo", prevCChatInfo)
    rawset(_G, "C_Map", prevCMap)
    rawset(_G, "C_SuperTrack", prevCSuperTrack)
    rawset(_G, "UiMapPoint", prevUiMapPoint)
    rawset(_G, "GetQuestLink", prevGetQuestLink)
    rawset(_G, "IsInGroup", prevIsInGroup)
    rawset(_G, "IsInRaid", prevIsInRaid)
    ns.Platform.QuestLog = prevQuestLog
end

-- Suite 13: Questie compatibility & QuestieProvider (v1.0.9)
do
    local prevCChatInfo = rawget(_G, "C_ChatInfo")
    local prevCMap = rawget(_G, "C_Map")
    local prevCSuperTrack = rawget(_G, "C_SuperTrack")
    local prevUiMapPoint = rawget(_G, "UiMapPoint")
    local prevGetQuestLink = rawget(_G, "GetQuestLink")
    local prevIsInGroup = rawget(_G, "IsInGroup")
    local prevIsInRaid = rawget(_G, "IsInRaid")
    local prevUnitExists = rawget(_G, "UnitExists")
    local prevUnitIsGroupLeader = rawget(_G, "UnitIsGroupLeader")
    local prevUnitFullName = rawget(_G, "UnitFullName")
    local prevUnitClass = rawget(_G, "UnitClass")
    local prevQuestie = rawget(_G, "Questie")
    local prevQuestieLoader = rawget(_G, "QuestieLoader")

    local chatSent = {}
    local pinsSet = {}
    local focusedQuest = nil

    rawset(_G, "IsInGroup", function() return true end)
    rawset(_G, "IsInRaid", function() return false end)
    rawset(_G, "UnitExists", function(u) return u == "player" or u == "party1" end)
    rawset(_G, "UnitIsGroupLeader", function(u) return u == "player" end)
    rawset(_G, "UnitClass", function() return "Mage", "MAGE" end)
    rawset(_G, "UnitFullName", function(u)
        if u == "player" then return "Anteryus", "Moonlight" end
        if u == "party1" then return "QBuddy", "Moonlight" end
        return nil
    end)
    rawset(_G, "GetQuestLink", function() return nil end) -- simulate quest NOT in log
    rawset(_G, "C_ChatInfo", {
        IsAddonMessagePrefixRegistered = function() return true end,
        RegisterAddonMessagePrefix = function() return 0 end,
        SendChatMessage = function(msg, chan)
            chatSent[#chatSent + 1] = { msg = msg, chan = chan }
        end,
        SendAddonMessage = function() return 0 end,
    })
    rawset(_G, "UiMapPoint", {
        CreateFromCoordinates = function(m, x, y) return { uiMapID = m, x = x, y = y } end,
    })
    rawset(_G, "C_SuperTrack", { SetSuperTrackedUserWaypoint = function() end })
    rawset(_G, "C_Map", {
        CanSetUserWaypointOnMap = function() return true end,
        SetUserWaypoint = function(pt) pinsSet[#pinsSet + 1] = pt; return true end,
        GetUserWaypoint = function() return nil end,
        GetUserWaypointHyperlink = function() return "|cffffff00|Hworldmap:1431:7300:4600|h[Map Pin]|h|r" end,
        GetMapInfo = function(m) return { name = (m == 1431) and "Duskwood" or ("Map " .. tostring(m)) } end,
    })

    LoadModule("Platform/Forever16001.lua")

    -- 1. Forever level-0 fallback quest link sanitizes illegal chars
    local lvl0 = ns.Platform.QuestLog:GetQuestLink(66, "The Legend [of] |Stalvan")
    AssertEq(lvl0, "|cffffff00|Hquest:66:0|h[The Legend of Stalvan]|h|r", "Fallback emits sanitized Forever level-0 quest link")

    -- 2. Mock Questie & QuestieLoader
    local mockModules = {
        QuestieComms = {
            remoteQuestLogs = {
                [66] = { ["QBuddy-Moonlight"] = { [1] = { finished = false } } },
            },
        },
        QuestieDB = {
            QueryQuestSingle = function(qid, field)
                if qid == 66 and field == "name" then return "The Legend of Stalvan" end
                if qid == 65 and field == "name" then return "Stalvan Pt 2" end
                if qid == 66 and field == "preQuestGroup" then return { 65 } end
                if qid == 66 and field == "startedBy" then return { { 267 } } end
                return nil
            end,
            GetNPC = function(_, id)
                if id == 267 then
                    return { name = "Clerk Daltry", spawns = { [10] = { { 73.0, 46.0 } } } }
                end
                return nil
            end,
        },
        ZoneDB = {
            GetUiMapIdByAreaId = function(_, areaId) return (areaId == 10) and 1431 or nil end,
            GetZoneName = function(areaId) return (areaId == 10) and "Duskwood" or "" end,
        },
    }
    rawset(_G, "Questie", {
        db = { char = { TrackerFocus = 66 } },
        API = {
            SetFocusQuest = function(qid)
                focusedQuest = qid
                return true
            end,
        },
    })
    rawset(_G, "QuestieLoader", {
        ImportModule = function(_, name) return mockModules[name] end,
    })

    ns.ProviderRegistry:Reset()
    LoadModule("Providers/Questie/QuestieProvider.lua")
    Assert(ns.QuestieProvider:IsAvailable() == true, "QuestieProvider available when Questie globals exist")

    -- partyProgress
    local ppCap = ns.ProviderRegistry:GetCapability("partyProgress")
    local remote = ppCap:GetKnownRemoteQuests()
    Assert(remote.QBuddy and remote.QBuddy[66] == true, "QuestieProvider reads QuestieComms.remoteQuestLogs")

    -- chains & starter conversion (0-100 -> 0-1)
    local chCap = ns.ProviderRegistry:GetCapability("chains")
    local ordered = chCap:GetOrderedPrerequisites(66)
    Assert(ordered ~= nil and ordered.steps[1] == 65, "QuestieProvider walks preQuestGroup")
    local starter = chCap:GetStarterPoint(66)
    Assert(starter ~= nil and starter.mapID == 1431, "QuestieProvider maps areaId to uiMapID")
    Assert(math.abs(starter.x - 0.73) < 0.001 and math.abs(starter.y - 0.46) < 0.001, "QuestieProvider converts 0-100 coords to 0-1")

    -- waypoint capture & focus
    local wpCap = ns.ProviderRegistry:GetCapability("waypoint")
    local captured = wpCap:Capture()
    Assert(captured ~= nil and captured.questID == 66 and captured.mapID == 1431, "QuestieProvider captures TrackerFocus waypoint")
    ns.Platform.QuestLog.IsOnQuest = function() return true end
    local okFocus = wpCap:FocusQuest(66)
    AssertEq(okFocus, true, "QuestieProvider FocusQuest succeeds")
    AssertEq(focusedQuest, 66, "QuestieProvider calls Questie.API.SetFocusQuest")

    -- 3. ShareQuestieWay posts /way + level-0 quest link + map pin link
    chatSent, pinsSet = {}, {}
    local okWay = ns.PartyChatAssistService:ShareQuestieWay()
    AssertEq(okWay, true, "ShareQuestieWay posts to PARTY")
    AssertEq(#pinsSet, 1, "ShareQuestieWay drops map pin")
    Assert(chatSent[1].msg:find("/way Duskwood 73.0 46.0", 1, true) ~= nil, "Includes Questie/TomTom /way command")
    Assert(chatSent[1].msg:find("Hquest:66:0", 1, true) ~= nil, "Includes Forever level-0 quest link")
    Assert(chatSent[1].msg:find("Hworldmap:1431", 1, true) ~= nil, "Includes clickable map pin link")

    -- 4. Passive "questie" prefix detection labels teammate without PartySync
    LoadModule("Net/Router.lua")
    LoadModule("Services/SessionService.lua")
    ns.Router:OnInit()
    ns.Kernel.active = true
    ns.SessionService:OnSleep()
    ns.SessionService:OnWake()
    ns.Router:OnAddonMessage("questie", "dummy", "PARTY", "QBuddy Moonlight", false)
    local sess = ns.Store:Get("session")
    Assert(sess.members.QBuddy ~= nil, "QBuddy exists in session")
    AssertEq(sess.members.QBuddy.externalAddon, "questie", "Passive questie msg marks externalAddon='questie'")
    AssertEq(sess.members.QBuddy.statusLabel, "Questie - Chat links", "QBuddy labeled Questie - Chat links")

    rawset(_G, "C_ChatInfo", prevCChatInfo)
    rawset(_G, "C_Map", prevCMap)
    rawset(_G, "C_SuperTrack", prevCSuperTrack)
    rawset(_G, "UiMapPoint", prevUiMapPoint)
    rawset(_G, "GetQuestLink", prevGetQuestLink)
    rawset(_G, "IsInGroup", prevIsInGroup)
    rawset(_G, "IsInRaid", prevIsInRaid)
    rawset(_G, "UnitExists", prevUnitExists)
    rawset(_G, "UnitIsGroupLeader", prevUnitIsGroupLeader)
    rawset(_G, "UnitFullName", prevUnitFullName)
    rawset(_G, "UnitClass", prevUnitClass)
    rawset(_G, "Questie", prevQuestie)
    rawset(_G, "QuestieLoader", prevQuestieLoader)
end

-- Suite 14: Active Plan Quests Only scoping across all 4 teammate modes (v1.0.10)
do
    local prevQF = rawget(_G, "QuestonForever")
    local prevCChatInfo = rawget(_G, "C_ChatInfo")
    local prevCMap = rawget(_G, "C_Map")
    local prevCSuperTrack = rawget(_G, "C_SuperTrack")
    local prevUiMapPoint = rawget(_G, "UiMapPoint")
    local prevGetQuestLink = rawget(_G, "GetQuestLink")
    local prevIsInGroup = rawget(_G, "IsInGroup")
    local prevIsInRaid = rawget(_G, "IsInRaid")

    local chatSent = {}
    local pinsSet = {}
    rawset(_G, "IsInGroup", function() return true end)
    rawset(_G, "IsInRaid", function() return false end)
    rawset(_G, "GetQuestLink", function() return nil end)
    rawset(_G, "C_ChatInfo", {
        SendChatMessage = function(msg, chan)
            chatSent[#chatSent + 1] = { msg = msg, chan = chan }
        end,
    })
    rawset(_G, "UiMapPoint", {
        CreateFromCoordinates = function(m, x, y) return { uiMapID = m, x = x, y = y } end,
    })
    rawset(_G, "C_SuperTrack", { SetSuperTrackedUserWaypoint = function() end })
    rawset(_G, "C_Map", {
        CanSetUserWaypointOnMap = function() return true end,
        SetUserWaypoint = function(pt) pinsSet[#pinsSet + 1] = pt; return true end,
        GetUserWaypointHyperlink = function() return "|cffffff00|Hworldmap:1431:7300:4600|h[Map Pin]|h|r" end,
        GetMapInfo = function() return { name = "Duskwood" } end,
    })

    -- 1. PlanDriver:GetTargetQuestIDs pulls pickups, questIDs, handins, nodes, AND PartQuests
    rawset(_G, "QuestonForever", {
        Planner = {
            Shown = function()
                return {
                    steps = {
                        {
                            pickups = { 64 },
                            questIDs = { 66 },
                            handins = { 65 },
                            nodes = { { questID = 67 } },
                        },
                    },
                }
            end,
            PlanParts = function() return { "zone:1431" } end,
            PartQuests = function(_, key)
                if key == "zone:1431" then return "Duskwood", { 66, 68 } end
                return nil
            end,
        },
    })
    LoadModule("Platform/Forever16001.lua")
    LoadModule("Providers/Queston/Bridge.lua")
    LoadModule("Providers/Queston/PlanDriver.lua")
    local extracted = ns.QuestonPlanDriver:GetTargetQuestIDs()
    local extSet = {}
    for _, id in ipairs(extracted) do extSet[id] = true end
    Assert(extSet[64] and extSet[65] and extSet[66] and extSet[67] and extSet[68],
        "GetTargetQuestIDs extracts pickups, handins, questIDs, nodes, and PartQuests")

    -- 2. Scoped diff & chain check with ALL 4 teammate types
    local planIDsNow = { 66 } -- ONLY Stalvan Pt 3 (prereqs 64, 65) — unrelated Embalmer 200 excluded!
    ns.Platform.Group = {
        IsInParty = function() return true end,
        IsLeader = function() return true end,
        GetChannel = function() return "PARTY" end,
        PlayerName = function() return "Anteryus" end,
        ShortName = function(_, s) return s end,
        GetUnitClass = function() return "PALADIN" end,
        GetClassRGB = function() return 1, 0.5, 0.7 end,
        GetPartyUnits = function()
            return {
                { unit = "party1", name = "PSBuddy", classToken = "MAGE", isLeader = false },
                { unit = "party2", name = "QonBuddy", classToken = "PRIEST", isLeader = false },
                { unit = "party3", name = "QieBuddy", classToken = "ROGUE", isLeader = false },
                { unit = "party4", name = "NoAddon", classToken = "WARRIOR", isLeader = false },
            }
        end,
    }
    ns.Platform.QuestLog.GetMyQuests = function()
        local list = {
            { questID = 66, title = "Stalvan Pt 3", complete = false, pushable = true },
            { questID = 200, title = "Embalmer Pt 2", complete = false, pushable = true },
        }
        return list, { [66] = list[1], [200] = list[2] }
    end
    ns.Platform.QuestLog.GetTitle = function(_, qid)
        local names = { [64] = "Stalvan Pt 1", [65] = "Stalvan Pt 2", [66] = "Stalvan Pt 3", [199] = "Embalmer Pt 1", [200] = "Embalmer Pt 2" }
        return names[qid] or ("Quest " .. tostring(qid))
    end
    ns.Platform.QuestLog.IsCompleted = function(_, qid) return qid == 64 or qid == 65 end
    ns.Platform.QuestLog.IsUnitOnQuest = function(_, unit, qid)
        -- NoAddon peer holds Stalvan Pt 3 natively
        return unit == "party4" and qid == 66
    end

    ns.ProviderRegistry:Reset()
    ns.ProviderRegistry:Register({
        id = "mock_scope",
        displayName = "Mock Queston",
        priority = 100,
        IsAvailable = function() return true end,
        capabilities = {
            plan = {
                GetTargetQuestIDs = function() return planIDsNow end,
                GetSummary = function() return { title = "Duskwood Plan", sig = "zone:1431" } end,
            },
            chains = {
                GetOrderedPrerequisites = function(_, qid)
                    if qid == 66 then return { chainTitle = "Legend of Stalvan", steps = { 64, 65 } } end
                    if qid == 200 then return { chainTitle = "Embalmer", steps = { 199 } } end
                    return nil
                end,
                GetStarterPoint = function(_, qid)
                    return { questID = qid, mapID = 1431, x = 0.73, y = 0.46, giver = "Clerk", zone = "Duskwood", title = "Q" .. qid }
                end,
                IsQuestCompleted = function(_, qid) return qid == 64 or qid == 65 end,
            },
            partyProgress = {
                GetKnownRemoteQuests = function()
                    return { QonBuddy = { [64] = true } }
                end,
            },
        },
    })
    ns.ProviderRegistry:Register({
        id = "mock_questie_pp",
        displayName = "Mock Questie",
        priority = 60,
        IsAvailable = function() return true end,
        capabilities = {
            partyProgress = {
                GetKnownRemoteQuests = function()
                    return { QieBuddy = { [65] = true } }
                end,
            },
        },
    })

    LoadModule("Services/QuestDiffService.lua")
    LoadModule("Services/ChainService.lua")
    LoadModule("Services/PartyChatAssistService.lua")

    ns.QuestDiffService.remoteLogs = { PSBuddy = { [66] = true, [200] = true } }
    ns.Store:Patch("prefs", { scopeToActivePlan = true }, true)

    local scopedDiff = ns.QuestDiffService:ComputeDiff()
    AssertEq(scopedDiff.planScopeActive, true, "Plan scope active when preference ON and plan has quests")
    AssertEq(#scopedDiff.missingFromParty, 1, "Scoped diff excludes unrelated quest 200")
    AssertEq(scopedDiff.missingFromParty[1].questID, 66, "Scoped diff keeps active plan quest 66")
    -- PSBuddy (66) and NoAddon (66 via IsUnitOnQuest) have it; QonBuddy & QieBuddy lack 66
    AssertEq(#scopedDiff.missingFromParty[1].missingBy, 2, "Diff tracks all 4 teammate modes accurately")

    local scopedChains = ns.ChainService:Analyze(true)
    AssertEq(#scopedChains, 1, "Scoped ChainService includes only active plan chain")
    AssertEq(scopedChains[1].chainTitle, "Legend of Stalvan", "Only Stalvan chain analyzed")

    -- 3. SharePlanCheckToChat drops starter pin and posts clickable links
    chatSent, pinsSet = {}, {}
    local okPC = ns.PartyChatAssistService:SharePlanCheckToChat()
    AssertEq(okPC, true, "SharePlanCheckToChat posts when plan has gaps")
    AssertEq(#pinsSet, 1, "SharePlanCheckToChat drops native starter pin")
    Assert(chatSent[1].msg:find("Plan check (Duskwood Plan):", 1, true) ~= nil, "Includes plan title header")
    Assert(chatSent[1].msg:find("Hquest:65:0", 1, true) ~= nil, "Includes missing pre-quest link")
    Assert(chatSent[1].msg:find("Hworldmap:1431", 1, true) ~= nil, "Includes clickable map pin link")

    -- 4. Empty plan gracefully falls back to checking all quests
    planIDsNow = {}
    local fallbackDiff = ns.QuestDiffService:ComputeDiff()
    AssertEq(fallbackDiff.planScopeActive, false, "Empty plan falls back to all quests")
    AssertEq(#fallbackDiff.missingFromParty, 2, "Fallback diff checks both quests 66 and 200")
    local okEmpty, errEmpty = ns.PartyChatAssistService:SharePlanCheckToChat()
    AssertEq(okEmpty, false, "SharePlanCheckToChat returns false with no active plan")
    AssertEq(errEmpty, "no_plan_quests", "SharePlanCheckToChat reports no_plan_quests")

    ns.Store:Patch("prefs", { scopeToActivePlan = false }, true)
    rawset(_G, "QuestonForever", prevQF)
    rawset(_G, "C_ChatInfo", prevCChatInfo)
    rawset(_G, "C_Map", prevCMap)
    rawset(_G, "C_SuperTrack", prevCSuperTrack)
    rawset(_G, "UiMapPoint", prevUiMapPoint)
    rawset(_G, "GetQuestLink", prevGetQuestLink)
    rawset(_G, "IsInGroup", prevIsInGroup)
    rawset(_G, "IsInRaid", prevIsInRaid)
end

-- Suite 15: Slow, pre-checked quest sharing (v1.0.11)
do
    local prevGroup = ns.Platform.Group
    local prevQuestLog = ns.Platform.QuestLog
    local prevTimeAfter = ns.Platform.Time.After
    local prevCombat = ns.Platform.Combat
    local prevChainService = ns.ChainService

    local pushed = {}
    local timers = {}
    local unitOnQuestMap = {}
    local connectedMap = { party1 = true, party2 = false } -- party2 offline

    ns.Platform.Combat = { InLockdown = function() return false end }
    ns.Platform.Time.After = function(_, delay, fn)
        timers[#timers + 1] = { delay = delay, fn = fn }
    end
    ns.Platform.Group = {
        IsInParty = function() return true end,
        IsLeader = function() return true end,
        PlayerName = function() return "Anteryus" end,
        ShortName = function(_, s) return s end,
        IsUnitConnected = function(_, unit)
            if connectedMap[unit] == nil then return true end
            return connectedMap[unit]
        end,
        GetPartyUnits = function()
            return {
                { unit = "party1", name = "Debora", classToken = "PRIEST", isLeader = false },
                { unit = "party2", name = "OfflineGuy", classToken = "MAGE", isLeader = false },
            }
        end,
    }
    ns.Platform.QuestLog = {
        GetMyQuests = function()
            local list = {
                { questID = 101, title = "Wolf Pelts", complete = false, pushable = true },
                { questID = 102, title = "Kobold Candles", complete = false, pushable = true },
                { questID = 103, title = "Gold Dust", complete = false, pushable = true },
            }
            return list, { [101] = list[1], [102] = list[2], [103] = list[3] }
        end,
        GetTitle = function(_, qid)
            local t = { [101] = "Wolf Pelts", [102] = "Kobold Candles", [103] = "Gold Dust" }
            return t[qid] or ("Quest " .. tostring(qid))
        end,
        IsOnQuest = function(_, qid) return qid == 101 or qid == 102 or qid == 103 end,
        IsPushable = function() return true end,
        IsUnitOnQuest = function(_, unit, qid)
            return unitOnQuestMap[unit] ~= nil and unitOnQuestMap[unit][qid] == true
        end,
        ShareQuest = function(_, qid)
            pushed[#pushed + 1] = qid
            return true, "Q" .. tostring(qid)
        end,
    }
    ns.ChainService = { remoteCompleted = { Debora = { [103] = true } } }

    ns.ProviderRegistry:Reset()
    LoadModule("Services/QuestDiffService.lua")
    ns.QuestDiffService.remoteLogs = {}

    -- 1. Offline teammate (party2) skipped; if Debora has 101 natively, ShareOne skips
    unitOnQuestMap = { party1 = { [101] = true } }
    pushed = {}
    local ok1, err1 = ns.QuestDiffService:ShareOne(101)
    AssertEq(ok1, false, "ShareOne skips when connected teammate already has quest natively")
    AssertEq(err1, "already_on_quest", "ShareOne returns already_on_quest")
    AssertEq(#pushed, 0, "ShareQuest not called when teammate already on quest")

    -- 2. Remote log check skips quest too
    unitOnQuestMap = {}
    ns.QuestDiffService.remoteLogs = { Debora = { [102] = true } }
    local ok2, err2 = ns.QuestDiffService:ShareOne(102)
    AssertEq(ok2, false, "ShareOne skips when teammate has quest in remoteLogs")
    AssertEq(err2, "already_on_quest", "ShareOne returns already_on_quest for remoteLogs")
    AssertEq(#pushed, 0, "ShareQuest not called when in remoteLogs")

    -- 3. Completed check skips quest
    ns.QuestDiffService.remoteLogs = {}
    local ok3, err3 = ns.QuestDiffService:ShareOne(103)
    AssertEq(ok3, false, "ShareOne skips when teammate already completed quest")
    AssertEq(err3, "already_on_quest", "ShareOne returns already_on_quest for completed")
    AssertEq(#pushed, 0, "ShareQuest not called when already completed")

    -- 4. ShareAllPushable pushes 1 immediately, paces next at SHARE_INTERVAL, and re-checks live
    unitOnQuestMap = {}
    ns.ChainService = { remoteCompleted = {} }
    pushed, timers = {}, {}
    local queued = ns.QuestDiffService:ShareAllPushable()
    AssertEq(queued, 3, "ShareAllPushable enqueues all 3 missing pushable quests")
    AssertEq(#pushed, 1, "Only 1 quest pushed immediately")
    AssertEq(#timers, 1, "Next share scheduled via Time:After")
    AssertEq(timers[1].delay, ns.QuestDiffService.SHARE_INTERVAL, "Share paced at SHARE_INTERVAL (2.5s)")

    -- Simulate Debora picking up quest 102 before timer fires -> live re-check skips it!
    local secondID = ns.QuestDiffService.shareQueue[1]
    unitOnQuestMap = { party1 = { [secondID] = true } }
    local nextTimer = table.remove(timers, 1)
    nextTimer.fn()
    AssertEq(#pushed, 1, "Live re-check skips quest teammate picked up before timer fired")
    AssertEq(#timers, 1, "Remaining quest still scheduled")

    -- 5. OnSleep cancels pending queue so stale timer does nothing
    ns.QuestDiffService:OnSleep()
    local cancelTimer = table.remove(timers, 1)
    cancelTimer.fn()
    AssertEq(#pushed, 1, "OnSleep cancels remaining queued shares cleanly")

    ns.Platform.Group = prevGroup
    ns.Platform.QuestLog = prevQuestLog
    ns.Platform.Time.After = prevTimeAfter
    ns.Platform.Combat = prevCombat
    ns.ChainService = prevChainService
end

-- Suite 16: Schema v2 migration, MinimapButton sync summary & ShareBarPlugin (v1.0.12)
do
    -- 1. Schema defaults & v1 -> v2 migration
    local fresh = ns.Schema:SanitizeDB(nil)
    AssertEq(fresh.schemaVersion, 2, "Fresh DB gets schemaVersion 2")
    AssertEq(fresh.enableAmbientDock, false, "Fresh DB disables AmbientDock by default")
    AssertEq(fresh.enableShareBar, true, "Fresh DB enables Chat Share Bar by default")
    AssertEq(fresh.shareBarX, 32, "Fresh DB sets default shareBarX")
    AssertEq(fresh.shareBarY, 185, "Fresh DB sets default shareBarY")

    local migrated = ns.Schema:SanitizeDB({ enableAmbientDock = true })
    AssertEq(migrated.schemaVersion, 2, "Legacy v1 DB migrates to schemaVersion 2")
    AssertEq(migrated.enableAmbientDock, false, "Legacy v1 DB disables AmbientDock once")

    local preserved = ns.Schema:SanitizeDB({ schemaVersion = 2, enableAmbientDock = true })
    AssertEq(preserved.enableAmbientDock, true, "Explicit v2 DB preserves enableAmbientDock=true")

    -- 2. MinimapButton:GetSyncStatusSummary dot colors
    local prevGroup = ns.Platform.Group
    local prevSched = ns.Scheduler
    local inPartyMock = false
    local combatQueuedMock = false
    ns.Platform.Group = {
        IsInParty = function() return inPartyMock end,
        IsLeader = function() return inPartyMock end,
    }
    ns.Scheduler = {
        HasQueuedCombat = function() return combatQueuedMock end,
    }
    LoadModule("UI/Tokens.lua")
    LoadModule("UI/Kit.lua")
    LoadModule("UI/MinimapButton.lua")

    ns.Store:Set("analysis", { guided = { syncedCount = 2, totalCount = 2, gapCount = 0, divergedCount = 0 } }, true)
    AssertEq(ns.MinimapButton:GetSyncStatusSummary().dotColor, nil, "Solo minimap dot is hidden")

    inPartyMock = true
    AssertEq(ns.MinimapButton:GetSyncStatusSummary().dotColor, "emerald", "Aligned party minimap dot is emerald")

    ns.Store:Set("analysis", { guided = { syncedCount = 1, totalCount = 2, gapCount = 1, divergedCount = 0 } }, true)
    AssertEq(ns.MinimapButton:GetSyncStatusSummary().dotColor, "amber", "Party with gap shows amber dot")

    ns.Store:Set("analysis", { guided = { syncedCount = 1, totalCount = 2, gapCount = 0, divergedCount = 1 } }, true)
    AssertEq(ns.MinimapButton:GetSyncStatusSummary().dotColor, "crimson", "Diverged party shows crimson dot")

    combatQueuedMock = true
    AssertEq(ns.MinimapButton:GetSyncStatusSummary().dotColor, "amber", "Queued combat overrides dot to amber")

    -- 3. ShareBarPlugin visibility, toggle & button dispatch
    local prevAssist = ns.PartyChatAssistService
    local calls = {}
    ns.PartyChatAssistService = {
        ShareNextQuestAndDestination = function() calls.next = (calls.next or 0) + 1 end,
        ShareNextQuest = function() calls.quest = (calls.quest or 0) + 1 end,
        ShareNextDestination = function() calls.dest = (calls.dest or 0) + 1 end,
        ShareQuestieWay = function() calls.way = (calls.way or 0) + 1 end,
        ShareMyLocation = function() calls.here = (calls.here or 0) + 1 end,
        SharePlanCheckToChat = function() calls.plan = (calls.plan or 0) + 1 end,
        SharePushableQuestsNative = function() calls.push = (calls.push or 0) + 1 end,
    }
    LoadModule("Plugins/ShareBar.lua")

    ns.Store:Patch("prefs", { enabled = true, enableShareBar = true, hideUIWhenSolo = false }, true)
    AssertEq(ns.ShareBarPlugin:IsVisible(), true, "ShareBar visible when enabled")

    ns.ShareBarPlugin:Toggle(false)
    AssertEq(ns.ShareBarPlugin:IsVisible(), false, "ShareBar Toggle hides bar")

    ns.ShareBarPlugin:SetVisible(true, false)
    AssertEq(ns.ShareBarPlugin:IsVisible(), true, "ShareBar SetVisible(true) shows bar")

    inPartyMock = false
    ns.Store:Patch("prefs", { hideUIWhenSolo = true }, true)
    AssertEq(ns.ShareBarPlugin:IsVisible(), false, "ShareBar respects hideUIWhenSolo")

    AssertEq(#ns.ShareBarPlugin.BUTTON_DEFS, 7, "ShareBar exposes 7 quick share buttons")
    for _, def in ipairs(ns.ShareBarPlugin.BUTTON_DEFS) do
        def.onClick()
        AssertEq(calls[def.key], 1, "ShareBar button '" .. def.key .. "' dispatches to PartyChatAssistService")
    end

    ns.Store:Patch("prefs", { enabled = true, enableShareBar = true, hideUIWhenSolo = false }, true)
    ns.PartyChatAssistService = prevAssist
    ns.Platform.Group = prevGroup
    ns.Scheduler = prevSched
end

-- Suite 17: Performance optimizations (v1.0.13)
do
    local prevGroup = ns.Platform.Group
    local prevQuestLog = ns.Platform.QuestLog
    local prevTimeNow = ns.Platform.Time.Now
    local prevRouter = ns.Router

    local clock = 100
    ns.Platform.Time.Now = function() return clock end

    local sent = {}
    ns.Router = {
        Send = function(_, msgType, data)
            sent[#sent + 1] = { type = msgType, data = data }
            return true
        end,
        RegisterHandler = function() end,
        UnregisterOwner = function() end,
        RegisterPassivePrefix = function() end,
        UnregisterPassiveOwner = function() end,
    }

    local myList = { { questID = 50, title = "Chain Target", complete = false, pushable = true } }
    local planIDs = { 50 }
    local starterCalls = 0
    local prereqCalls = 0

    ns.Platform.Group = {
        IsInParty = function() return true end,
        IsLeader = function() return true end,
        GetChannel = function() return "PARTY" end,
        PlayerName = function() return "Anteryus" end,
        ShortName = function(_, s) return s end,
        GetUnitClass = function() return "PALADIN" end,
        GetClassRGB = function() return 1, 0.5, 0.7 end,
        GetPartyUnits = function()
            return { { unit = "party1", name = "Debora", classToken = "PRIEST", isLeader = false } }
        end,
        IsUnitConnected = function() return true end,
    }
    ns.Platform.QuestLog = {
        GetMyQuests = function()
            local set = {}
            for _, q in ipairs(myList) do set[q.questID] = q end
            return myList, set
        end,
        GetTitle = function(_, qid) return "Q" .. tostring(qid) end,
        IsCompleted = function() return false end,
        IsUnitOnQuest = function() return false end,
        IsOnQuest = function() return true end,
        IsPushable = function() return true end,
    }

    ns.ProviderRegistry:Reset()
    ns.ProviderRegistry:Register({
        id = "mock_perf",
        displayName = "Mock Perf",
        priority = 100,
        IsAvailable = function() return true end,
        capabilities = {
            plan = {
                GetTargetQuestIDs = function() return planIDs end,
                GetSummary = function() return { title = "Perf Plan", sig = "zone:1" } end,
            },
            chains = {
                GetOrderedPrerequisites = function(_, qid)
                    prereqCalls = prereqCalls + 1
                    if qid == 50 then return { chainTitle = "Perf Chain", steps = { 49 } } end
                    return nil
                end,
                GetStarterPoint = function(_, qid)
                    starterCalls = starterCalls + 1
                    return { questID = qid, mapID = 1431, x = 0.5, y = 0.5, giver = "NPC", zone = "Duskwood", title = "Q" .. qid }
                end,
                IsQuestCompleted = function() return false end,
            },
        },
    })

    LoadModule("Services/QuestDiffService.lua")
    LoadModule("Services/ChainService.lua")
    LoadModule("Services/SessionService.lua")

    -- 1. QuestDiffService:BroadcastMyLog deduplicates unchanged quest IDs
    sent = {}
    AssertEq(ns.QuestDiffService:BroadcastMyLog(), true, "First BroadcastMyLog sends QLOG_DATA")
    AssertEq(#sent, 1, "Sent 1 QLOG_DATA")
    AssertEq(ns.QuestDiffService:BroadcastMyLog(), false, "Duplicate BroadcastMyLog skipped")
    AssertEq(#sent, 1, "Still only 1 QLOG_DATA sent")
    AssertEq(ns.QuestDiffService:BroadcastMyLog(true), true, "Forced BroadcastMyLog sends anyway")
    AssertEq(#sent, 2, "Forced QLOG_DATA sent")
    myList = {
        { questID = 50, title = "Chain Target", complete = false, pushable = true },
        { questID = 51, title = "New Quest", complete = false, pushable = true },
    }
    AssertEq(ns.QuestDiffService:BroadcastMyLog(), true, "Changed quest list sends QLOG_DATA")
    AssertEq(#sent, 3, "3rd QLOG_DATA sent after quest change")

    -- 2. GetPlanScopeSet TTL cache & invalidation
    ns.Store:Patch("prefs", { scopeToActivePlan = true }, true)
    ns.QuestDiffService:InvalidatePlanScopeCache()
    prereqCalls = 0
    ns.QuestDiffService:GetPlanScopeSet(false)
    local callsAfterFirst = prereqCalls
    ns.QuestDiffService:GetPlanScopeSet(false)
    AssertEq(prereqCalls, callsAfterFirst, "GetPlanScopeSet reuses cached result within TTL")
    ns.QuestDiffService:InvalidatePlanScopeCache()
    ns.QuestDiffService:GetPlanScopeSet(false)
    Assert(prereqCalls > callsAfterFirst, "InvalidatePlanScopeCache forces fresh lookup")

    -- 3. ChainService:RefreshAnalysis runs Analyze ONCE & skips starters when Hub closed
    ns.Store:Patch("ui", { hubOpen = false }, true)
    local analyzeCount = 0
    local origAnalyze = ns.ChainService.Analyze
    ns.ChainService.Analyze = function(self, inc, opts)
        analyzeCount = analyzeCount + 1
        return origAnalyze(self, inc, opts)
    end
    starterCalls = 0
    ns.ChainService:RefreshAnalysis()
    AssertEq(analyzeCount, 1, "RefreshAnalysis executes Analyze exactly ONCE")
    AssertEq(starterCalls, 0, "RefreshAnalysis skips starter lookups when Hub closed")
    local entry = ns.ChainService:GetEntryForQuest(50)
    Assert(entry ~= nil and entry.chainTitle == "Perf Chain", "O(1) chainByQuest returns chain entry")
    AssertEq(analyzeCount, 1, "GetEntryForQuest never triggers Analyze()")

    -- 4. SessionService:RebuildSession suppresses duplicate STORE:session emissions
    local sessNotifies = 0
    local deferQ = {}
    ns.EventBus:FlushCoalesced()
    ns.EventBus:SetDefer(function(fn) deferQ[#deferQ + 1] = fn end)
    ns.Store:Subscribe("session", "perf_test", function() sessNotifies = sessNotifies + 1 end)
    ns.SessionService.lastSessionSig = nil
    ns.SessionService:RebuildSession()
    while #deferQ > 0 do table.remove(deferQ, 1)() end
    AssertEq(sessNotifies, 1, "First RebuildSession emits STORE:session")
    ns.SessionService:RebuildSession()
    while #deferQ > 0 do table.remove(deferQ, 1)() end
    AssertEq(sessNotifies, 1, "Identical RebuildSession stays silent")
    ns.SessionService.remoteAcks.debora = "ok"
    ns.SessionService:RebuildSession()
    while #deferQ > 0 do table.remove(deferQ, 1)() end
    AssertEq(sessNotifies, 2, "Changed member state emits STORE:session")
    ns.EventBus:UnsubscribeOwner("perf_test")
    ns.EventBus:SetDefer(nil)

    ns.Store:Patch("prefs", { scopeToActivePlan = false }, true)
    ns.Platform.Group = prevGroup
    ns.Platform.QuestLog = prevQuestLog
    ns.Platform.Time.Now = prevTimeNow
    ns.Router = prevRouter
end

print(string.format("PartySync tests: %d passed, %d failed.", passed, failed))
if failed > 0 then
    os.exit(1)
end
