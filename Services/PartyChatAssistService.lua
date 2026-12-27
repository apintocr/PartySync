local _, ns = ...

-- Manual Party Chat Assist for teammates without PartySync (or any quest addon).
-- Zero automatic spam, zero timers, zero event hooks, zero new UI frames:
-- every action runs ONLY when manually triggered from the Minimap menu or slash commands.
local PartyChatAssistService = {
    deps = { "ProviderRegistry", "QuestDiffService", "Logger" },
}
ns.PartyChatAssistService = PartyChatAssistService

local MAX_CHAT_BYTES = 250

local function TrimText(text, maxLen)
    local s = tostring(text or ""):gsub("[\r\n]", " "):gsub("^%s+", ""):gsub("%s+$", "")
    if maxLen and #s > maxLen then
        return s:sub(1, maxLen)
    end
    return s
end

local function AssembleSafeChatLine(prefix, parts, suffixLinks)
    local links = {}
    for _, lnk in ipairs(suffixLinks or {}) do
        if type(lnk) == "string" and lnk ~= "" then
            links[#links + 1] = lnk
        end
    end
    local tail = (#links > 0) and (" " .. table.concat(links, " ")) or ""
    local bodyParts = {}
    for _, p in ipairs(parts or {}) do
        if type(p) == "string" and p ~= "" then
            bodyParts[#bodyParts + 1] = p
        end
    end

    local line = prefix .. table.concat(bodyParts, " ") .. tail
    if #line <= MAX_CHAT_BYTES then
        return line
    end

    -- Never truncate inside a |H...|h|r hyperlink: drop trailing plain-text parts first
    while #bodyParts > 1 and #(prefix .. table.concat(bodyParts, " ") .. tail) > MAX_CHAT_BYTES do
        table.remove(bodyParts)
    end
    line = prefix .. table.concat(bodyParts, " ") .. tail
    if #line <= MAX_CHAT_BYTES then
        return line
    end

    -- If still too long, trim only the final segment when it contains no hyperlink
    if #bodyParts > 0 and not bodyParts[#bodyParts]:find("|H", 1, true) then
        local avail = MAX_CHAT_BYTES - #prefix - #tail - 3
        if avail > 8 then
            bodyParts[#bodyParts] = bodyParts[#bodyParts]:sub(1, avail) .. "..."
            line = prefix .. table.concat(bodyParts, " ") .. tail
            if #line <= MAX_CHAT_BYTES then
                return line
            end
        end
    end

    -- Last resort: prefix + hyperlinks only (never slices inside any link)
    local bare = (prefix .. tail):gsub("%s+$", "")
    return bare:sub(1, 255)
end

function PartyChatAssistService:ResolveDestination(allowPlayerFallback)
    local wpCap = ns.ProviderRegistry and ns.ProviderRegistry:GetCapability("waypoint") or nil
    local wp = nil
    if wpCap and type(wpCap.Capture) == "function" then
        wp = wpCap:Capture()
    end
    if (not wp or (tonumber(wp.mapID) or 0) <= 0)
        and allowPlayerFallback ~= false
        and ns.Platform and ns.Platform.Map and type(ns.Platform.Map.GetPlayerPosition) == "function" then
        local pos = ns.Platform.Map:GetPlayerPosition()
        if pos and (tonumber(pos.mapID) or 0) > 0 then
            wp = {
                questID = (wp and wp.questID) or 0,
                mapID = pos.mapID,
                x = pos.x,
                y = pos.y,
                title = (wp and wp.title and wp.title ~= "") and wp.title or (pos.title or ""),
            }
        end
    end
    if not wp then
        return nil
    end
    local mapID = math.floor(tonumber(wp.mapID) or 0)
    local zoneName = (mapID > 0 and ns.Platform and ns.Platform.Map) and ns.Platform.Map:GetMapName(mapID) or ""
    return {
        questID = math.floor(tonumber(wp.questID) or 0),
        mapID = mapID,
        x = tonumber(wp.x) or 0,
        y = tonumber(wp.y) or 0,
        title = TrimText(wp.title or "", 80),
        zoneName = TrimText(zoneName, 48),
    }
end

function PartyChatAssistService:ResolveNextQuest(dest)
    local questID = (dest and (dest.questID or 0) > 0) and dest.questID or 0
    if questID <= 0 then
        local planCap = ns.ProviderRegistry and ns.ProviderRegistry:GetCapability("plan") or nil
        if planCap and type(planCap.GetTargetQuestIDs) == "function" then
            local ids = planCap:GetTargetQuestIDs()
            if type(ids) == "table" and tonumber(ids[1]) and tonumber(ids[1]) > 0 then
                questID = math.floor(tonumber(ids[1]))
            end
        end
    end
    if questID <= 0 and ns.Platform and ns.Platform.QuestLog and type(ns.Platform.QuestLog.GetMyQuests) == "function" then
        local list = ns.Platform.QuestLog:GetMyQuests()
        if type(list) == "table" and list[1] and tonumber(list[1].questID) then
            questID = math.floor(tonumber(list[1].questID))
        end
    end
    if questID <= 0 then
        return nil
    end

    local title = ""
    if ns.QuestDiffService and type(ns.QuestDiffService.ResolveTitle) == "function" then
        title = ns.QuestDiffService:ResolveTitle(questID)
    elseif ns.Platform and ns.Platform.QuestLog then
        title = ns.Platform.QuestLog:GetTitle(questID)
    end
    if title == "" then
        title = "Quest " .. tostring(questID)
    end

    local link = (ns.Platform and ns.Platform.QuestLog and type(ns.Platform.QuestLog.GetQuestLink) == "function")
        and ns.Platform.QuestLog:GetQuestLink(questID, title)
        or nil

    return {
        questID = questID,
        title = title,
        display = link or ("[" .. TrimText(title, 60) .. "]"),
        hasLink = (link ~= nil),
    }
end

function PartyChatAssistService:DropPinAndGetLink(dest)
    if not dest or (dest.mapID or 0) <= 0 then
        return nil, nil, nil, false
    end
    local mapID = dest.mapID
    local x, y = dest.x or 0, dest.y or 0
    if x < 0 or x > 1 or y < 0 or y > 1 then
        return nil, nil, nil, false
    end
    local pinned = false
    local pinLink = nil
    if ns.Platform and ns.Platform.Map then
        pinned = ns.Platform.Map:SetUserWaypoint(mapID, x, y) == true
        if pinned then
            pinLink = ns.Platform.Map:GetUserWaypointHyperlink()
        end
    end
    local zone = (dest.zoneName and dest.zoneName ~= "") and dest.zoneName
        or ((ns.Platform and ns.Platform.Map) and ns.Platform.Map:GetMapName(mapID) or ("Map " .. tostring(mapID)))
    local coords = string.format("(%.1f, %.1f)", x * 100, y * 100)
    return pinLink, zone, coords, pinned
end

function PartyChatAssistService:DeliverPartyChat(msg)
    if not (ns.Platform and ns.Platform.Group and ns.Platform.Group:IsInParty()) then
        if ns.Logger then
            ns.Logger:Info(string.format(ns.L.CHAT_ASSIST_SOLO_PREVIEW, msg), false)
        end
        return false, "not_in_party", msg
    end
    local ok, res = ns.Platform.Chat:SendPartyChat(msg)
    if not ok then
        if ns.Logger then
            ns.Logger:Warn("Party chat share failed: " .. tostring(res))
        end
        return false, res, msg
    end
    return true, res, msg
end

function PartyChatAssistService:ShareNextQuestAndDestination()
    local dest = self:ResolveDestination(true)
    local quest = self:ResolveNextQuest(dest)
    if (not dest or (dest.mapID or 0) <= 0) and quest then
        local chainCap = ns.ProviderRegistry and ns.ProviderRegistry:GetCapability("chains") or nil
        if chainCap and type(chainCap.GetStarterPoint) == "function" then
            local st = chainCap:GetStarterPoint(quest.questID)
            if st and (tonumber(st.mapID) or 0) > 0 then
                dest = {
                    questID = quest.questID,
                    mapID = math.floor(tonumber(st.mapID)),
                    x = tonumber(st.x) or 0,
                    y = tonumber(st.y) or 0,
                    title = TrimText(st.giver ~= "" and st.giver or quest.title, 60),
                    zoneName = TrimText(st.zone or "", 48),
                }
            end
        end
    end

    if not quest and (not dest or (dest.mapID or 0) <= 0) then
        if ns.Logger then ns.Logger:Warn(ns.L.CHAT_ASSIST_NOTHING) end
        return false, "nothing_to_share"
    end

    local pinLink, zone, coords = self:DropPinAndGetLink(dest)
    local parts = {}
    if quest then
        parts[#parts + 1] = quest.display
    end
    if dest and dest.title ~= "" and (not quest or dest.title:lower() ~= quest.title:lower()) then
        parts[#parts + 1] = "-> " .. dest.title
    end
    if zone and coords then
        parts[#parts + 1] = string.format("(%s %s)", zone, coords)
    end
    local msg = AssembleSafeChatLine("Next: ", parts, pinLink and { pinLink } or nil)
    return self:DeliverPartyChat(msg)
end

function PartyChatAssistService:ShareNextQuest()
    local dest = self:ResolveDestination(true)
    local quest = self:ResolveNextQuest(dest)
    if not quest then
        if ns.Logger then ns.Logger:Warn(ns.L.CHAT_ASSIST_NO_QUEST) end
        return false, "no_quest"
    end

    if not dest or (dest.mapID or 0) <= 0 then
        local chainCap = ns.ProviderRegistry and ns.ProviderRegistry:GetCapability("chains") or nil
        if chainCap and type(chainCap.GetStarterPoint) == "function" then
            local st = chainCap:GetStarterPoint(quest.questID)
            if st and (tonumber(st.mapID) or 0) > 0 then
                dest = {
                    questID = quest.questID,
                    mapID = math.floor(tonumber(st.mapID)),
                    x = tonumber(st.x) or 0,
                    y = tonumber(st.y) or 0,
                    title = quest.title,
                    zoneName = TrimText(st.zone or "", 48),
                }
            end
        end
    end

    local pinLink, zone, coords = self:DropPinAndGetLink(dest)
    local parts = { quest.display }
    if zone and coords then
        parts[#parts + 1] = string.format("- %s %s", zone, coords)
    end
    local msg = AssembleSafeChatLine("Next quest: ", parts, pinLink and { pinLink } or nil)
    return self:DeliverPartyChat(msg)
end

function PartyChatAssistService:ShareNextDestination()
    local dest = self:ResolveDestination(true)
    if not dest or (dest.mapID or 0) <= 0 then
        if ns.Logger then ns.Logger:Warn(ns.L.CHAT_NO_WP) end
        return false, "no_destination"
    end
    local pinLink, zone, coords = self:DropPinAndGetLink(dest)
    local label = (dest.title ~= "" and dest.title ~= zone) and (dest.title .. " ") or ""
    local msg = AssembleSafeChatLine(
        "Next destination: ",
        { string.format("%s(%s %s)", label, zone or "", coords or "") },
        pinLink and { pinLink } or nil
    )
    return self:DeliverPartyChat(msg)
end

function PartyChatAssistService:ShareMyLocation()
    if not (ns.Platform and ns.Platform.Map and type(ns.Platform.Map.GetPlayerPosition) == "function") then
        if ns.Logger then ns.Logger:Warn(ns.L.CHAT_NO_WP) end
        return false, "no_map_api"
    end
    local pos = ns.Platform.Map:GetPlayerPosition()
    if not pos or (tonumber(pos.mapID) or 0) <= 0 then
        if ns.Logger then ns.Logger:Warn(ns.L.CHAT_NO_WP) end
        return false, "no_position"
    end
    local dest = {
        questID = 0,
        mapID = math.floor(tonumber(pos.mapID)),
        x = tonumber(pos.x) or 0,
        y = tonumber(pos.y) or 0,
        title = pos.title or "",
        zoneName = pos.title or "",
    }
    local pinLink, zone, coords = self:DropPinAndGetLink(dest)
    local msg = AssembleSafeChatLine(
        "Meet here: ",
        { string.format("%s %s", zone or "", coords or "") },
        pinLink and { pinLink } or nil
    )
    return self:DeliverPartyChat(msg)
end

function PartyChatAssistService:ShareQuestieWay()
    local dest = self:ResolveDestination(true)
    local quest = self:ResolveNextQuest(dest)
    if (not dest or (dest.mapID or 0) <= 0) and quest then
        local chainCap = ns.ProviderRegistry and ns.ProviderRegistry:GetCapability("chains") or nil
        if chainCap and type(chainCap.GetStarterPoint) == "function" then
            local st = chainCap:GetStarterPoint(quest.questID)
            if st and (tonumber(st.mapID) or 0) > 0 then
                dest = {
                    questID = quest.questID,
                    mapID = math.floor(tonumber(st.mapID)),
                    x = tonumber(st.x) or 0,
                    y = tonumber(st.y) or 0,
                    title = TrimText(st.giver ~= "" and st.giver or quest.title, 60),
                    zoneName = TrimText(st.zone or "", 48),
                }
            end
        end
    end
    if not dest or (dest.mapID or 0) <= 0 then
        if ns.Logger then ns.Logger:Warn(ns.L.CHAT_NO_WP) end
        return false, "no_destination"
    end

    local pinLink, zone = self:DropPinAndGetLink(dest)
    local coordsPlain = string.format("%.1f %.1f", (dest.x or 0) * 100, (dest.y or 0) * 100)
    local label = (dest.title ~= "" and zone and dest.title:lower() ~= zone:lower()) and (" " .. dest.title) or ""
    local wayCmd = string.format("/way %s %s%s", tostring(zone or ""), coordsPlain, label)
    local prefix = quest and (quest.display .. " -> ") or ""
    local msg = AssembleSafeChatLine(prefix, { wayCmd }, pinLink and { pinLink } or nil)
    return self:DeliverPartyChat(msg)
end

function PartyChatAssistService:ShareMissingQuestsToChat()
    if not (ns.QuestDiffService and type(ns.QuestDiffService.ComputeDiff) == "function") then
        return false, "no_diff_service"
    end
    local diff = ns.QuestDiffService:ComputeDiff()
    local missing = (diff and diff.missingFromParty) or {}
    if #missing == 0 then
        if ns.Logger then ns.Logger:Info(ns.L.CHAT_ASSIST_ALL_HAVE_QUESTS, false) end
        return false, "none_missing"
    end

    local prefix = "Missing quests: "
    local chosen = {}
    local running = #prefix
    for i = 1, #missing do
        local item = missing[i]
        local qTitle = item.title or ("Quest " .. tostring(item.questID))
        local link = (ns.Platform and ns.Platform.QuestLog and type(ns.Platform.QuestLog.GetQuestLink) == "function")
            and ns.Platform.QuestLog:GetQuestLink(item.questID, qTitle)
            or nil
        local tok = link or ("[" .. TrimText(qTitle, 48) .. "]")
        local sep = (#chosen > 0) and 2 or 0
        if (running + sep + #tok) <= (MAX_CHAT_BYTES - 12) then
            chosen[#chosen + 1] = tok
            running = running + sep + #tok
        else
            break
        end
    end
    local extra = #missing - #chosen
    local msg = prefix .. table.concat(chosen, ", ")
    if extra > 0 then
        msg = msg .. string.format(" (+%d more)", extra)
    end
    return self:DeliverPartyChat(msg)
end

function PartyChatAssistService:SharePlanCheckToChat()
    if not (ns.QuestDiffService and type(ns.QuestDiffService.GetPlanScopeSet) == "function") then
        return false, "no_diff_service"
    end
    local _, hasPlan, planIDs = ns.QuestDiffService:GetPlanScopeSet(true)
    if not hasPlan or #planIDs == 0 then
        if ns.Logger then ns.Logger:Warn(ns.L.CHAT_ASSIST_NO_PLAN_QUESTS) end
        return false, "no_plan_quests"
    end

    local diff = ns.QuestDiffService:ComputeDiff({ forcePlanOnly = true, dryRun = true })
    local gaps = (ns.ChainService and type(ns.ChainService.Analyze) == "function")
        and ns.ChainService:Analyze(false, { forcePlanOnly = true })
        or {}

    local items, seen = {}, {}
    local function AddItem(qid, title)
        local n = tonumber(qid)
        if not n or n <= 0 then return end
        n = math.floor(n)
        if seen[n] then return end
        seen[n] = true
        local t = (type(title) == "string" and title ~= "") and title or ns.QuestDiffService:ResolveTitle(n)
        local link = (ns.Platform and ns.Platform.QuestLog and type(ns.Platform.QuestLog.GetQuestLink) == "function")
            and ns.Platform.QuestLog:GetQuestLink(n, t)
            or nil
        items[#items + 1] = link or ("[" .. TrimText(t, 44) .. "]")
    end

    local pinDest = nil
    for _, ch in ipairs(gaps) do
        for _, ms in ipairs(ch.missingSteps or {}) do
            AddItem(ms.questID, ms.title)
            if not pinDest and ms.starter and (tonumber(ms.starter.mapID) or 0) > 0 then
                pinDest = {
                    questID = ms.questID,
                    mapID = math.floor(tonumber(ms.starter.mapID)),
                    x = tonumber(ms.starter.x) or 0,
                    y = tonumber(ms.starter.y) or 0,
                    title = TrimText(ms.starter.giver ~= "" and ms.starter.giver or ms.title, 48),
                    zoneName = TrimText(ms.starter.zone or "", 40),
                }
            end
        end
    end
    for _, item in ipairs((diff and diff.missingFromParty) or {}) do
        AddItem(item.questID, item.title)
    end
    for _, item in ipairs((diff and diff.missingFromMe) or {}) do
        AddItem(item.questID, item.title)
    end

    if #items == 0 then
        if ns.Logger then ns.Logger:Info(ns.L.CHAT_ASSIST_PLAN_ALL_GOOD, false) end
        return false, "all_aligned"
    end

    if not pinDest then
        pinDest = self:ResolveDestination(true)
    end
    local pinLink = self:DropPinAndGetLink(pinDest)

    local planCap = ns.ProviderRegistry and ns.ProviderRegistry:GetCapability("plan") or nil
    local sum = (planCap and type(planCap.GetSummary) == "function") and planCap:GetSummary() or nil
    local planName = (sum and type(sum.title) == "string" and sum.title ~= "") and TrimText(sum.title, 32) or "Plan"
    local prefix = "Plan check (" .. planName .. "): "
    local tail = pinLink and (" " .. pinLink) or ""

    local chosen = {}
    local running = #prefix + #tail
    for i = 1, #items do
        local tok = items[i]
        local sep = (#chosen > 0) and 2 or 0
        if (running + sep + #tok) <= (MAX_CHAT_BYTES - 12) then
            chosen[#chosen + 1] = tok
            running = running + sep + #tok
        else
            break
        end
    end
    local extra = #items - #chosen
    local body = table.concat(chosen, ", ")
    if extra > 0 then
        body = body .. string.format(" (+%d more)", extra)
    end
    local msg = AssembleSafeChatLine(prefix, { body }, pinLink and { pinLink } or nil)
    return self:DeliverPartyChat(msg)
end

function PartyChatAssistService:SharePushableQuestsNative()
    if not (ns.QuestDiffService and type(ns.QuestDiffService.ShareAllPushable) == "function") then
        return 0
    end
    local count = ns.QuestDiffService:ShareAllPushable()
    if count == 0 and ns.Logger then
        ns.Logger:Info(ns.L.CHAT_ASSIST_NONE_PUSHABLE, false)
    end
    return count
end

ns.Kernel:Register("PartyChatAssistService", PartyChatAssistService)
