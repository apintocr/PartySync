local _, ns = ...

-- QuestonForever Waypoint Driver.
-- 7-tier capture cascade + safe ApplyWaypoint + WaypointQueues integration.
local WaypointDriver = {}
ns.QuestonWaypointDriver = WaypointDriver

local B = ns.QuestonBridge

function WaypointDriver:Capture()
    local Q = B:Get()
    if not Q then
        return nil, "queston_missing"
    end

    local questID = 0
    if type(Q.GetFocusedQuestID) == "function" then
        local ok, qid = pcall(Q.GetFocusedQuestID, Q)
        if ok then
            questID = math.floor(B:SafeNumber(Q, qid) or 0)
        end
    end
    if questID <= 0 and Q.Integrations then
        questID = math.floor(B:SafeNumber(Q, Q.Integrations.followQuestID) or 0)
    end

    local currentStep = nil
    if Q.Planner and type(Q.Planner.CurrentStep) == "function" then
        local okStep, step = pcall(Q.Planner.CurrentStep, Q.Planner)
        if okStep and type(step) == "table" then
            currentStep = step
        end
    end

    if questID <= 0 and currentStep and Q.Planner and type(Q.Planner.Leads) == "function" and Q.Planner:Leads() then
        if type(Q.Planner.StepFocusQuest) == "function" then
            local okQ, qid = pcall(Q.Planner.StepFocusQuest, Q.Planner, currentStep)
            if okQ then
                questID = math.floor(B:SafeNumber(Q, qid) or 0)
            end
        end
        if questID <= 0 and type(currentStep.questIDs) == "table" then
            questID = math.floor(B:SafeNumber(Q, currentStep.questIDs[1]) or 0)
        end
    end
    if questID < 0 then questID = 0 end

    local mapID, x, y, title = 0, 0, 0, ""

    -- 1. ShortestPath active journey
    local sp = Q.ShortestPath
    if sp then
        local guiding = type(sp.IsGuiding) == "function" and sp:IsGuiding() == true
        if guiding and type(sp.active) == "table" then
            local m, px, py = B:ValidPoint(Q, sp.active.map, sp.active.x, sp.active.y)
            if m then
                mapID, x, y = m, px, py
                title = B:SafeString(Q, sp.active.title, "")
            end
        end
        -- 2. ShortestPath.asked
        if mapID == 0 and type(sp.asked) == "table" then
            local m, px, py = B:ValidPoint(Q, sp.asked.map, sp.asked.x, sp.asked.y)
            if m then
                mapID, x, y = m, px, py
                title = B:SafeString(Q, sp.asked.title, "")
            end
        end
    end

    -- 3. Active Chronicle plan step target
    if mapID == 0 and currentStep and Q.Planner and type(Q.Planner.StepTarget) == "function" then
        local okT, sm, sx, sy, st = pcall(Q.Planner.StepTarget, Q.Planner, currentStep)
        if okT then
            local m, px, py = B:ValidPoint(Q, sm, sx, sy)
            if m then
                mapID, x, y = m, px, py
                title = B:SafeString(Q, st or currentStep.title, "")
            end
        end
    end

    -- 4. Queston Integrations waypoint
    if mapID == 0 and Q.Integrations and type(Q.Integrations.waypoint) == "table" then
        local wp = Q.Integrations.waypoint
        local m, px, py = B:ValidPoint(Q, wp.mapID or wp.map, wp.x, wp.y)
        if m then
            mapID, x, y = m, px, py
            title = B:SafeString(Q, wp.title, "")
        end
    end

    -- 5. Persisted NavArrow destination
    if mapID == 0 and type(Q.charDB) == "table" and type(Q.charDB.navArrowAsked) == "table" then
        local kept = Q.charDB.navArrowAsked
        local m, px, py = B:ValidPoint(Q, kept.map, kept.x, kept.y)
        if m then
            mapID, x, y = m, px, py
            title = B:SafeString(Q, kept.title, "")
        end
    end

    -- 6. Native user waypoint
    if mapID == 0 and ns.Platform and ns.Platform.Map then
        local nativeWP = ns.Platform.Map:GetUserWaypoint()
        if nativeWP and nativeWP.mapID > 0 then
            mapID, x, y = nativeWP.mapID, nativeWP.x, nativeWP.y
            title = nativeWP.title or ""
        end
    end

    -- 7. Fallback via Queston Spawns
    if mapID == 0 and questID > 0 and Q.Spawns and type(Q.Spawns.BestTarget) == "function" then
        local okRec, record = pcall(Q.Spawns.BestTarget, Q.Spawns, questID)
        if okRec and type(record) == "table" then
            if Q.Integrations and type(Q.Integrations.Aimed) == "function" then
                local okAim, aimed = pcall(Q.Integrations.Aimed, questID, record)
                if okAim and type(aimed) == "table" then
                    record = aimed
                end
            end
            local m, px, py = B:ValidPoint(Q, record.uiMapID, record.x, record.y)
            if m then
                mapID, x, y = m, px, py
                if title == "" then
                    title = B:SafeString(Q, record.objectiveText ~= "" and record.objectiveText or record.label, "")
                end
            end
        end
    end

    if title == "" and questID > 0 then
        title = B:ResolveQuestTitle(questID)
    end

    if questID == 0 and mapID == 0 then
        return nil, "no_active_waypoint"
    end

    return {
        questID = questID,
        mapID = mapID,
        x = x,
        y = y,
        title = title,
    }, nil
end

function WaypointDriver:Apply(wp)
    local Q = B:Get()
    if not Q then
        return false, "queston_missing"
    end
    if type(wp) ~= "table" then
        return false, "invalid_waypoint"
    end

    local questID = math.floor(tonumber(wp.questID) or 0)
    local mapID = math.floor(tonumber(wp.mapID) or 0)
    local x = tonumber(wp.x) or 0
    local y = tonumber(wp.y) or 0
    local title = tostring(wp.title or "")

    local planLeads = Q.Planner and type(Q.Planner.Leads) == "function" and Q.Planner:Leads() == true
    local alignedStop = false
    if planLeads and questID > 0 and type(Q.Planner.FollowPick) == "function" then
        local okPick, picked = pcall(Q.Planner.FollowPick, Q.Planner, questID)
        if okPick and picked == true then
            alignedStop = true
        end
    end

    local focused = false
    if questID > 0 and B:IsQuestInLog(questID) and type(Q.SetFocusedQuestID) == "function" then
        local okFocus = pcall(Q.SetFocusedQuestID, Q, questID, "explicit")
        if okFocus then
            focused = true
        end
    end

    local setDest = false
    if mapID > 0 and Q.Integrations and type(Q.Integrations.SetWaypoint) == "function" then
        local displayTitle = title ~= "" and title or B:ResolveQuestTitle(questID)
        if displayTitle == "" then
            displayTitle = questID > 0 and ("Quest " .. tostring(questID)) or ("Map " .. tostring(mapID))
        end
        local item = {
            kind = questID > 0 and "quest" or "point",
            id = questID > 0 and questID or nil,
            title = displayTitle,
            explicitPoint = true,
            waypoint = { mapID = mapID, x = x, y = y },
        }
        local source = planLeads and "chronicle" or "player"
        local okSet, res = pcall(Q.Integrations.SetWaypoint, Q.Integrations, item, { quiet = true, source = source })
        if okSet and res ~= false then
            setDest = true
        end
    end

    if mapID > 0 and not setDest and ns.Platform and ns.Platform.Map then
        local okNative = ns.Platform.Map:SetUserWaypoint(mapID, x, y)
        if okNative then
            setDest = true
        end
    end

    if not setDest and not focused and not alignedStop then
        return false, "nothing_applied"
    end

    local label = title ~= "" and title or B:ResolveQuestTitle(questID)
    if label == "" then
        label = questID > 0 and ("Quest " .. tostring(questID)) or ("Map " .. tostring(mapID))
    end
    return true, label
end

function WaypointDriver:ApplyQueue(stops, routeTitle)
    if type(stops) ~= "table" or #stops == 0 then
        return false, "empty_stops", 0
    end
    local okFirst, firstLabel = self:Apply(stops[1])

    local Q = B:Get()
    if #stops >= 2 and Q and Q.WaypointQueues and type(Q.WaypointQueues.CreateQuestonRoute) == "function" and rawget(_G, "TomTom") then
        pcall(Q.WaypointQueues.CreateQuestonRoute, Q.WaypointQueues, routeTitle or "Party Pre-Quests", stops)
    end
    return okFirst, firstLabel, #stops
end

function WaypointDriver:FocusQuest(questID)
    local Q = B:Get()
    if not Q or type(questID) ~= "number" or questID <= 0 then
        return false, "invalid"
    end
    if B:IsQuestInLog(questID) and type(Q.SetFocusedQuestID) == "function" then
        pcall(Q.SetFocusedQuestID, Q, questID, "explicit")
        return true, B:ResolveQuestTitle(questID)
    end
    if Q.Spawns and type(Q.Spawns.BestTarget) == "function" then
        local okRec, record = pcall(Q.Spawns.BestTarget, Q.Spawns, questID)
        if okRec and type(record) == "table" then
            local m, px, py = B:ValidPoint(Q, record.uiMapID, record.x, record.y)
            if m then
                local title = B:ResolveQuestTitle(questID)
                if title == "" then title = "Quest " .. tostring(questID) end
                return self:Apply({ questID = questID, mapID = m, x = px, y = py, title = title })
            end
        end
    end
    return false, "no_coords"
end
