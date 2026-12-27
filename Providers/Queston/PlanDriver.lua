local _, ns = ...

-- QuestonForever Plan & Catch-Up Focus Driver.
-- Handles PlanRoutes (QR1), raw keys (K|), carry mode (C|carry), and PlanShelf focus layers (F|).
local PlanDriver = {}
local CatchUpDriver = {}
ns.QuestonPlanDriver = PlanDriver
ns.QuestonCatchUpDriver = CatchUpDriver

local B = ns.QuestonBridge

local function IsValidRawKey(key)
    if type(key) ~= "string" or key == "" then
        return false
    end
    if key == "turnins" or key == "log" or key == "bagplan" then
        return true
    end
    if key:match("^zone:%d+$")
        or key:match("^complete:%d+$")
        or key:match("^next:%d+$")
        or key:match("^elsewhere:%d+$")
        or key:match("^dungeon:%-?%d+$")
        or key:match("^chain:.+$")
        or key:match("^quest:%d+$")
        or key:match("^missed:%d+$")
        or key:match("^near:%d+:%d+:%d+$")
        or key:match("^bags:[%d%.]+$") then
        return true
    end
    return false
end

-- Requests that QuestonForever follow the newly chosen plan WITHOUT calling
-- planner:Follow() synchronously. In QuestonForever/Planner.lua, Planner:Follow()
-- reads self:Shown() (still the old plan until the new route finishes building
-- asynchronously) and overwrites charState.chosen back to the old plan ID.
local function RequestPlannerFollow(Q, preferMix, skipReplan)
    local planner = Q and Q.Planner
    if not planner then
        return
    end
    if type(planner.CharState) == "function" then
        local okState, state = pcall(planner.CharState, planner)
        if okState and type(state) == "table" then
            if preferMix and state.mix then
                state.chosen = "mix"
            end
            state.following = true
        end
    end

    if Q.GuideBroker and type(Q.GuideBroker.TakeOver) == "function" then
        pcall(Q.GuideBroker.TakeOver, Q.GuideBroker, "plan")
    end
    if not skipReplan then
        planner.chosen = nil
        planner.guidedKey = nil
        if type(planner.RequestPlan) == "function" then
            pcall(planner.RequestPlan, planner, "follow")
        end
        if Q.PlanShelf and type(Q.PlanShelf.Observe) == "function" then
            pcall(Q.PlanShelf.Observe, Q.PlanShelf)
        end
    end
    if type(Q.RequestRefresh) == "function" then
        pcall(Q.RequestRefresh, Q, "partysync-plan")
    end
end

local function ApplyRawKeys(Q, rawKeys, ordered)
    local planner = Q and Q.Planner
    if not planner
        or type(planner.CharState) ~= "function"
        or type(planner.SetMix) ~= "function"
        or type(planner.SetPartsOrdered) ~= "function"
        or type(planner.RequestPlan) ~= "function" then
        return false, "noplanner"
    end

    local validKeys = {}
    for _, key in ipairs(rawKeys or {}) do
        if IsValidRawKey(key) then
            validKeys[#validKeys + 1] = key
        end
    end
    if not validKeys[1] then
        return false, "no_valid_keys"
    end

    pcall(planner.SetMix, planner, validKeys)
    pcall(planner.SetPartsOrdered, planner, ordered == true)

    local okState, state = pcall(planner.CharState, planner)
    if not okState or type(state) ~= "table" then
        return false, "no_char_state"
    end

    if state.mix then
        state.chosen = "mix"
    else
        local one = validKeys[1]
        local dungeon = one:match("^dungeon:(.+)$")
        local zone = one:match("^zone:(%d+)$")
        if dungeon and type(planner.PrepareDungeon) == "function" then
            pcall(planner.PrepareDungeon, planner, tonumber(dungeon) or dungeon)
        elseif zone and type(planner.ChooseZone) == "function" then
            pcall(planner.ChooseZone, planner, tonumber(zone))
        elseif type(planner.Choose) == "function" then
            pcall(planner.Choose, planner, one)
        else
            state.chosen = one
        end
    end

    RequestPlannerFollow(Q, #validKeys > 1, false)

    local titles = {}
    if type(planner.PartTitle) == "function" then
        for _, key in ipairs(validKeys) do
            local okT, title = pcall(planner.PartTitle, planner, key)
            titles[#titles + 1] = (okT and type(title) == "string" and title ~= "") and title or key
        end
    else
        titles = validKeys
    end
    return true, table.concat(titles, ", ")
end

local function ApplyCarryPlan(Q)
    local planner = Q and Q.Planner
    if not planner or type(planner.CharState) ~= "function" or type(planner.RequestPlan) ~= "function" then
        return false, "noplanner"
    end
    local okState, state = pcall(planner.CharState, planner)
    if not okState or type(state) ~= "table" then
        return false, "no_char_state"
    end
    state.mix = nil
    state.chosen = "carry"
    RequestPlannerFollow(Q, false, false)
    return true, "Your quests"
end

function PlanDriver:Capture()
    local Q = B:Get()
    if not Q then
        return nil, "queston_missing"
    end

    local shelf = Q.PlanShelf
    if shelf and type(shelf.Focused) == "function" then
        local okF, focus = pcall(shelf.Focused, shelf)
        if okF and type(focus) == "table" and type(focus.keys) == "table" and #focus.keys > 0 then
            local cleanTitle = ns.Codec and ns.Codec:Sanitize(tostring(focus.title or "Party Pre-Quests"), 48):gsub("|", " ")
                or tostring(focus.title or "Party Pre-Quests"):gsub("|", " ")
            return {
                provider = "queston",
                format = "focus",
                code = string.format("F|%s|%s", cleanTitle, table.concat(focus.keys, ",")),
                name = cleanTitle,
                parts = #focus.keys,
                isFocus = true,
            }, nil
        end
    end

    local planner = Q.Planner
    local rawKeys = {}
    if planner and type(planner.PlanParts) == "function" then
        local okParts, parts = pcall(planner.PlanParts, planner)
        if okParts and type(parts) == "table" then
            rawKeys = parts
        end
    end

    local charState = {}
    if planner and type(planner.CharState) == "function" then
        local okState, st = pcall(planner.CharState, planner)
        if okState and type(st) == "table" then
            charState = st
        end
    end
    local ordered = charState.mixOrdered == true

    local route, code, encReason
    local routes = Q.PlanRoutes
    if routes and type(routes.FromPlan) == "function" and type(routes.Encode) == "function" then
        local okFrom, r = pcall(routes.FromPlan, routes)
        if okFrom and type(r) == "table" then
            route = r
            local okEnc, c, er = pcall(routes.Encode, routes, r)
            if okEnc and type(c) == "string" and c ~= "" then
                code = c
            else
                encReason = okEnc and er or c
            end
        end
    end

    local keysCSV = table.concat(rawKeys, ",")
    local wireCode
    if type(code) == "string" and code ~= "" then
        wireCode = string.format("R|%s|%s|%s", ordered and "1" or "0", keysCSV, code)
    elseif #rawKeys > 0 then
        wireCode = string.format("K|%s|%s", ordered and "1" or "0", keysCSV)
    elseif charState.chosen == "carry" then
        wireCode = "C|carry"
    else
        return nil, tostring(encReason or "no_active_plan")
    end

    local planName = route and route.name or nil
    if (not planName or planName == "") and planner and type(planner.Shown) == "function" then
        local okShown, shown = pcall(planner.Shown, planner)
        if okShown and type(shown) == "table" and type(shown.title) == "string" and shown.title ~= "" then
            planName = shown.title
        end
    end
    if not planName or planName == "" then
        planName = (#rawKeys > 0 and keysCSV) or "Your quests"
    end

    return {
        provider = "queston",
        format = "qr1",
        code = wireCode,
        name = tostring(planName or "Plan"),
        parts = #rawKeys,
        isFocus = false,
    }, nil
end

function PlanDriver:Apply(planPacket, onDone, attempt)
    local Q = B:Get()
    if not Q then
        if onDone then onDone(false, "", "queston_missing") end
        return false, "queston_missing"
    end
    if ns.Platform and ns.Platform.Combat:InLockdown() then
        if onDone then onDone(false, "", "combat") end
        return false, "combat"
    end

    local wireCode = (type(planPacket) == "table") and planPacket.code or planPacket
    if type(wireCode) ~= "string" or wireCode == "" then
        if onDone then onDone(false, "", "empty_plan") end
        return false, "empty_plan"
    end

    local kind = wireCode:sub(1, 2)
    if kind == "F|" then
        local fTitle, keysCSV = wireCode:match("^F|([^|]*)|(.*)$")
        if not fTitle then
            if onDone then onDone(false, "", "bad_focus_plan") end
            return false, "bad_focus_plan"
        end
        local validKeys = {}
        for _, k in ipairs(B:SplitCSV(keysCSV)) do
            if IsValidRawKey(k) then
                validKeys[#validKeys + 1] = k
            end
        end
        if not validKeys[1] then
            if onDone then onDone(false, "", "no_valid_focus_keys") end
            return false, "no_valid_focus_keys"
        end
        local label = (fTitle ~= "") and fTitle or "Party Pre-Quests"
        local shelf = Q.PlanShelf
        if shelf and type(shelf.Focus) == "function" then
            local okF, res = pcall(shelf.Focus, shelf, validKeys, label)
            if okF and res ~= false then
                RequestPlannerFollow(Q, true, true)
                if onDone then onDone(true, label, nil) end
                return true, nil
            end
        end
        local okRaw, nameOrErr = ApplyRawKeys(Q, validKeys, true)
        if onDone then onDone(okRaw, okRaw and label or "", okRaw and nil or nameOrErr) end
        return okRaw, okRaw and nil or nameOrErr
    end

    if Q.PlanShelf and type(Q.PlanShelf.Focused) == "function" and type(Q.PlanShelf.EndFocus) == "function" then
        local okHasF, hasF = pcall(Q.PlanShelf.Focused, Q.PlanShelf)
        if okHasF and type(hasF) == "table" then
            pcall(Q.PlanShelf.EndFocus, Q.PlanShelf)
        end
    end

    if kind == "C|" then
        local okCarry, nameOrErr = ApplyCarryPlan(Q)
        if onDone then onDone(okCarry, okCarry and nameOrErr or "", okCarry and nil or nameOrErr) end
        return okCarry, okCarry and nil or nameOrErr
    end

    if kind == "K|" then
        local ordFlag, keysCSV = wireCode:match("^K|([01])|(.*)$")
        if not ordFlag then
            if onDone then onDone(false, "", "bad_key_plan") end
            return false, "bad_key_plan"
        end
        local okRaw, nameOrErr = ApplyRawKeys(Q, B:SplitCSV(keysCSV), ordFlag == "1")
        if onDone then onDone(okRaw, okRaw and nameOrErr or "", okRaw and nil or nameOrErr) end
        return okRaw, okRaw and nil or nameOrErr
    end

    local ordered = false
    local rawKeys = {}
    local qrCode = wireCode
    if kind == "R|" then
        local ordFlag, keysCSV, inner = wireCode:match("^R|([01])|([^|]*)|(.+)$")
        if not ordFlag then
            if onDone then onDone(false, "", "bad_route_envelope") end
            return false, "bad_route_envelope"
        end
        ordered = (ordFlag == "1")
        rawKeys = B:SplitCSV(keysCSV)
        qrCode = inner
    end

    local routes = Q.PlanRoutes
    if routes and type(routes.Decode) == "function" and type(routes.Follow) == "function" then
        local okDec, route, decReason = pcall(routes.Decode, routes, qrCode)
        if okDec and type(route) == "table" then
            local okFollow, applied, followWhy = pcall(routes.Follow, routes, route)
            if okFollow and applied == true then
                RequestPlannerFollow(Q, false, true)
                if onDone then onDone(true, tostring(route.name or ""), nil) end
                return true, nil
            end

            local tryNum = attempt or 1
            if okFollow and followWhy == "reading" and tryNum < 4 then
                if ns.Logger then
                    ns.Logger:Info(ns.L.CHAT_SYNC_RETRYING, true)
                end
                ns.Platform.Time:After(1.0, function()
                    PlanDriver:Apply(planPacket, onDone, tryNum + 1)
                end)
                return true, "retrying"
            end

            if rawKeys[1] then
                local okRaw, nameOrErr = ApplyRawKeys(Q, rawKeys, ordered)
                if okRaw then
                    local label = (route.name and route.name ~= "") and route.name or nameOrErr
                    if onDone then onDone(true, tostring(label), nil) end
                    return true, nil
                end
                if onDone then onDone(false, route.name or "", nameOrErr) end
                return false, nameOrErr
            end

            local err = tostring(okFollow and (followWhy or "follow_failed") or applied)
            if onDone then onDone(false, route.name or "", err) end
            return false, err
        elseif rawKeys[1] then
            local okRaw, nameOrErr = ApplyRawKeys(Q, rawKeys, ordered)
            if onDone then onDone(okRaw, okRaw and nameOrErr or "", okRaw and nil or nameOrErr) end
            return okRaw, okRaw and nil or nameOrErr
        else
            local err = tostring(okDec and (decReason or "decode_failed") or route)
            if onDone then onDone(false, "", err) end
            return false, err
        end
    end

    if rawKeys[1] then
        local okRaw, nameOrErr = ApplyRawKeys(Q, rawKeys, ordered)
        if onDone then onDone(okRaw, okRaw and nameOrErr or "", okRaw and nil or nameOrErr) end
        return okRaw, okRaw and nil or nameOrErr
    end

    if onDone then onDone(false, "", "planroutes_unsupported") end
    return false, "planroutes_unsupported"
end

function PlanDriver:GetSummary()
    local Q = B:Get()
    if not Q then
        return { provider = "queston", title = ns.L.TIP_NO_PLAN, sig = "none", stopText = "", isFocus = false, keys = {} }
    end

    local planner = Q.Planner
    local stopText = ""
    local shownTitle = nil
    if planner and type(planner.Shown) == "function" then
        local okJ, j = pcall(planner.Shown, planner)
        if okJ and type(j) == "table" then
            if type(j.title) == "string" and j.title ~= "" then
                shownTitle = j.title
            end
            if type(j.steps) == "table" and #j.steps > 0 and type(planner.CurrentIndex) == "function" then
                local okI, idx = pcall(planner.CurrentIndex, planner, j)
                if okI and type(idx) == "number" then
                    stopText = string.format("%d/%d", math.floor(idx), #j.steps)
                end
            end
        end
    end

    local shelf = Q.PlanShelf
    if shelf and type(shelf.Focused) == "function" then
        local okF, focus = pcall(shelf.Focused, shelf)
        if okF and type(focus) == "table" and type(focus.keys) == "table" and #focus.keys > 0 then
            local fTitle = (type(focus.title) == "string" and focus.title ~= "") and focus.title or "Party Pre-Quests"
            return {
                provider = "queston",
                title = "Catch-Up: " .. fTitle,
                sig = "focus:" .. table.concat(focus.keys, ","),
                stopText = stopText,
                isFocus = true,
                keys = focus.keys,
            }
        end
    end

    local parts = {}
    if planner and type(planner.PlanParts) == "function" then
        local okP, p = pcall(planner.PlanParts, planner)
        if okP and type(p) == "table" then
            parts = p
        end
    end

    local charState = nil
    if planner and type(planner.CharState) == "function" then
        local okS, st = pcall(planner.CharState, planner)
        if okS and type(st) == "table" then
            charState = st
        end
    end

    local sig
    if #parts > 0 then
        sig = table.concat(parts, ",")
    elseif charState and charState.chosen == "carry" then
        sig = "carry"
    else
        sig = "none"
    end

    local title = shownTitle
    if (not title or title == "") and #parts > 0 and planner and type(planner.PartTitle) == "function" then
        local names = {}
        for _, key in ipairs(parts) do
            local okT, pt = pcall(planner.PartTitle, planner, key)
            names[#names + 1] = (okT and type(pt) == "string" and pt ~= "") and pt or key
        end
        title = table.concat(names, ", ")
    end
    if not title or title == "" then
        title = (sig == "carry" and "Your quests") or (sig ~= "none" and sig) or ns.L.TIP_NO_PLAN
    end

    return {
        provider = "queston",
        title = tostring(title),
        sig = sig,
        stopText = stopText,
        isFocus = false,
        keys = parts,
    }
end

function PlanDriver:GetTargetQuestIDs()
    local Q = B:Get()
    local planner = Q and Q.Planner
    if not planner then
        return {}
    end

    local state = Q.QuestState
    local function Eligible(id)
        if state and type(state.ForPlayer) == "function" then
            local ok, yes = pcall(state.ForPlayer, state, id)
            if ok and yes == false then
                return false
            end
        end
        return true
    end

    local out, seen = {}, {}
    local function Add(id)
        local n = tonumber(id)
        if n and n > 0 and #out < 120 then
            n = math.floor(n)
            if not seen[n] and Eligible(n) then
                seen[n] = true
                out[#out + 1] = n
            end
        end
    end

    if type(planner.Shown) == "function" then
        local okS, shown = pcall(planner.Shown, planner)
        if okS and type(shown) == "table" and type(shown.steps) == "table" then
            for _, step in ipairs(shown.steps) do
                for _, qid in ipairs(step.pickups or {}) do Add(qid) end
                for _, qid in ipairs(step.questIDs or {}) do Add(qid) end
                for _, qid in ipairs(step.handins or {}) do Add(qid) end
                for _, node in ipairs(step.nodes or {}) do
                    if type(node) == "table" then
                        Add(node.questID)
                    end
                end
            end
        end
    end

    local function AddPartKey(key)
        local k = tostring(key)
        local qid = k:match("^quest:(%d+)$")
        if qid then
            Add(tonumber(qid))
        elseif k:match("^chain:") and Q.Chains and type(Q.Chains.Get) == "function" then
            local cid = k:match("^chain:(.+)$")
            local okC, ch = pcall(Q.Chains.Get, Q.Chains, cid)
            if (not okC or not ch) and tonumber(cid) then
                okC, ch = pcall(Q.Chains.Get, Q.Chains, tonumber(cid))
            end
            if okC and type(ch) == "table" then
                for _, cq in ipairs(ch.quests or {}) do Add(cq) end
            end
        end
        if type(planner.PartQuests) == "function" then
            local okPQ, _, pqList = pcall(planner.PartQuests, planner, key)
            if okPQ and type(pqList) == "table" then
                for _, pq in ipairs(pqList) do Add(pq) end
            end
        end
    end

    local shelf = Q.PlanShelf
    if shelf and type(shelf.Focused) == "function" then
        local okF, focus = pcall(shelf.Focused, shelf)
        if okF and type(focus) == "table" and type(focus.keys) == "table" then
            for _, key in ipairs(focus.keys) do AddPartKey(key) end
        end
    end

    if type(planner.PlanParts) == "function" then
        local okP, parts = pcall(planner.PlanParts, planner)
        if okP and type(parts) == "table" then
            for _, key in ipairs(parts) do AddPartKey(key) end
        end
    end

    return out
end

function CatchUpDriver:ApplyFocus(questIDs, title)
    local Q = B:Get()
    if not Q then
        return false, "queston_missing"
    end
    if ns.Platform and ns.Platform.Combat:InLockdown() then
        return false, "combat"
    end

    local keys, seen = {}, {}
    for _, qid in ipairs(questIDs or {}) do
        local n = tonumber(qid)
        if n and n > 0 then
            n = math.floor(n)
            local k = "quest:" .. tostring(n)
            if not seen[k] then
                seen[k] = true
                keys[#keys + 1] = k
            end
        end
    end
    if not keys[1] then
        return false, "empty_quests"
    end

    local shelf = Q.PlanShelf
    if shelf and type(shelf.Focus) == "function" then
        local okF, res = pcall(shelf.Focus, shelf, keys, title or "Party Catch-Up")
        if okF and res ~= false then
            RequestPlannerFollow(Q, true, true)
            return true, keys
        end
    end

    local planner = Q.Planner
    if planner and type(planner.PlanParts) == "function" then
        local existing = planner:PlanParts() or {}
        local combined = {}
        for _, k in ipairs(keys) do combined[#combined + 1] = k end
        for _, k in ipairs(existing) do
            if not seen[k] then
                seen[k] = true
                combined[#combined + 1] = k
            end
        end
        return ApplyRawKeys(Q, combined, true)
    end

    return false, "no_shelf_or_planner"
end

function CatchUpDriver:GetFocus()
    local Q = B:Get()
    local shelf = Q and Q.PlanShelf
    if shelf and type(shelf.Focused) == "function" then
        local ok, focus = pcall(shelf.Focused, shelf)
        if ok and type(focus) == "table" then
            return {
                title = (type(focus.title) == "string" and focus.title ~= "") and focus.title or "Party Pre-Quests",
                keys = focus.keys or {},
            }
        end
    end
    return nil
end

function CatchUpDriver:EndFocus()
    local Q = B:Get()
    local shelf = Q and Q.PlanShelf
    if shelf and type(shelf.EndFocus) == "function" then
        local ok, res = pcall(shelf.EndFocus, shelf)
        if ok and res ~= false then
            if type(Q.RequestRefresh) == "function" then
                pcall(Q.RequestRefresh, Q, "partysync-end-catchup")
            end
            return true
        end
    end
    return false
end
