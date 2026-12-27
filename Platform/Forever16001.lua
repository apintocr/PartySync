local _, ns = ...

-- Platform Abstraction Layer for World of Warcraft: Forever (Interface 16001).
-- Pinned source build: 1.60.1.71139 (d9c22e32cb240afb82bb2ecefbb78ef935333f59).
-- Isolates all WoW client APIs so domain logic remains portable & unit-testable.
local Platform = {
    Target = "forever",
    Interface = 16001,
    Time = {},
    Combat = {},
    Chat = {},
    Group = {},
    QuestLog = {},
    Map = {},
    Portrait = {},
    UI = {},
    Gamepad = {},
    Settings = {},
    AddOns = {},
}
ns.Platform = Platform

local function IsSecret(v)
    local fn = rawget(_G, "issecretvalue")
    if type(fn) ~= "function" then
        return false
    end
    local ok, r = pcall(fn, v)
    return ok and r == true
end
Platform.IsSecret = IsSecret

local SEND_ERRORS = {
    [0] = "ok",
    [1] = "invalid_prefix",
    [2] = "invalid_message",
    [3] = "addon_throttle",
    [4] = "invalid_chat_type",
    [5] = "not_in_group",
    [6] = "target_required",
    [7] = "invalid_channel",
    [8] = "channel_throttle",
    [9] = "general_error",
    [10] = "not_in_guild",
    [11] = "lockdown",
    [12] = "target_offline",
}

----------------------------------------------------------------------------
-- Time
----------------------------------------------------------------------------

function Platform.Time:Now()
    if type(GetTime) == "function" then
        return GetTime()
    end
    return 0
end

function Platform.Time:Epoch()
    if type(time) == "function" then
        return time()
    end
    return 0
end

function Platform.Time:After(seconds, fn)
    if type(fn) ~= "function" then
        return
    end
    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(seconds or 0, fn)
    else
        fn()
    end
end

----------------------------------------------------------------------------
-- Combat
----------------------------------------------------------------------------

function Platform.Combat:InLockdown()
    if type(InCombatLockdown) == "function" then
        return InCombatLockdown() == true
    end
    return false
end

----------------------------------------------------------------------------
-- Chat & Addon Messaging
----------------------------------------------------------------------------

function Platform.Chat:IsPrefixRegistered(prefix)
    if not (C_ChatInfo and type(C_ChatInfo.IsAddonMessagePrefixRegistered) == "function") then
        return nil
    end
    local ok, res = pcall(C_ChatInfo.IsAddonMessagePrefixRegistered, prefix)
    if not ok then
        return nil
    end
    return res == true
end

function Platform.Chat:RegisterPrefix(prefix)
    if not (C_ChatInfo and type(C_ChatInfo.RegisterAddonMessagePrefix) == "function") then
        return false, "no_chat_info"
    end
    local ok, res = pcall(C_ChatInfo.RegisterAddonMessagePrefix, prefix)
    if not ok then
        return false, tostring(res)
    end
    if res == nil or res == true or res == 0 or res == 1 then
        return true, res
    end
    return false, res
end

function Platform.Chat:SendAddonMessage(prefix, message, channel, target)
    if not (C_ChatInfo and type(C_ChatInfo.SendAddonMessage) == "function") then
        return false, "no_chat_info"
    end
    if type(message) ~= "string" or message == "" or #message > 255 then
        return false, "invalid_message_length"
    end
    if type(channel) ~= "string" or channel == "" then
        return false, "invalid_channel"
    end
    local ok, res = pcall(C_ChatInfo.SendAddonMessage, prefix, message, channel, target)
    if not ok then
        return false, tostring(res)
    end
    if res == nil or res == 0 or res == true then
        return true, 0
    end
    return false, SEND_ERRORS[res] or ("err_" .. tostring(res))
end

function Platform.Chat:Print(text)
    if DEFAULT_CHAT_FRAME and type(DEFAULT_CHAT_FRAME.AddMessage) == "function" then
        DEFAULT_CHAT_FRAME:AddMessage(tostring(text or ""))
    end
end

function Platform.Chat:SendPartyChat(message, channelOverride)
    if type(message) ~= "string" or message == "" then
        return false, "empty_message"
    end
    local msg = message
    if #msg > 255 then
        msg = msg:sub(1, 255)
    end
    local channel = channelOverride or (Platform.Group and Platform.Group:GetChannel())
    if not channel then
        return false, "not_in_party"
    end
    local sendFn = (C_ChatInfo and type(C_ChatInfo.SendChatMessage) == "function" and C_ChatInfo.SendChatMessage)
        or rawget(_G, "SendChatMessage")
    if type(sendFn) ~= "function" then
        return false, "no_send_chat_api"
    end
    local ok, err = pcall(sendFn, msg, channel)
    if not ok then
        return false, tostring(err)
    end
    return true, channel
end

----------------------------------------------------------------------------
-- Group & Units (safe multi-return handling for Lua 5.1)
----------------------------------------------------------------------------

function Platform.Group:IsInRaid()
    if type(IsInRaid) == "function" then
        return IsInRaid() == true
    end
    return false
end

function Platform.Group:IsInGroup()
    if type(IsInGroup) == "function" then
        if IsInGroup(LE_PARTY_CATEGORY_HOME) then
            return true
        end
        if LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
            return true
        end
        return IsInGroup() == true
    end
    return false
end

function Platform.Group:IsInParty()
    return self:IsInGroup() or self:IsInRaid()
end

local function UnitIsLeaderUnit(unit)
    if type(UnitIsGroupLeader) ~= "function" then
        return false
    end
    if UnitIsGroupLeader(unit) == true then
        return true
    end
    if type(IsInGroup) == "function" then
        if LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
            if UnitIsGroupLeader(unit, LE_PARTY_CATEGORY_INSTANCE) == true then
                return true
            end
        end
        if LE_PARTY_CATEGORY_HOME and IsInGroup(LE_PARTY_CATEGORY_HOME) then
            if UnitIsGroupLeader(unit, LE_PARTY_CATEGORY_HOME) == true then
                return true
            end
        end
    end
    return false
end

function Platform.Group:IsLeader()
    if not self:IsInParty() then
        return false
    end
    return UnitIsLeaderUnit("player")
end

function Platform.Group:IsSenderLeader(sender, allowSelf)
    if type(sender) ~= "string" or sender == "" then
        return false
    end
    if self:IsSelf(sender) then
        return allowSelf == true
    end
    local shortSender = self:ShortName(sender)
    if not shortSender then
        return false
    end
    shortSender = shortSender:lower()
    for i = 1, 4 do
        local unit = "party" .. i
        if type(UnitExists) == "function" and UnitExists(unit) and UnitIsLeaderUnit(unit) then
            local unitShort = self:ShortName(self:FullUnitName(unit))
            if unitShort and unitShort:lower() == shortSender then
                return true
            end
        end
    end
    return false
end

function Platform.Group:GetChannel()
    if self:IsInRaid() then
        return "RAID"
    end
    if self:IsInGroup() then
        if LE_PARTY_CATEGORY_INSTANCE and type(IsInGroup) == "function" and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
            return "INSTANCE_CHAT"
        end
        return "PARTY"
    end
    return nil
end

function Platform.Group:GetRoleKey()
    if not self:IsInParty() then
        return "solo"
    end
    if self:IsLeader() then
        return "leader"
    end
    return "member"
end

function Platform.Group:ShortName(name)
    if IsSecret(name) or type(name) ~= "string" or name == "" then
        return nil
    end
    local trimmed = name:gsub("^%s+", "")
    if trimmed == "" then
        return nil
    end
    return trimmed:match("^([^%-%s]+)") or trimmed
end

function Platform.Group:FullUnitName(unit)
    if type(unit) ~= "string" or unit == "" then
        return nil
    end
    local name, realm
    if type(UnitFullName) == "function" then
        name, realm = UnitFullName(unit)
    elseif type(UnitName) == "function" then
        name, realm = UnitName(unit)
    end
    if IsSecret(name) or type(name) ~= "string" or name == "" then
        return nil
    end
    if IsSecret(realm) or type(realm) ~= "string" or realm == "" then
        realm = nil
        if type(GetNormalizedRealmName) == "function" then
            local norm = GetNormalizedRealmName()
            if not IsSecret(norm) and type(norm) == "string" and norm ~= "" then
                realm = norm
            end
        end
    end
    if type(realm) == "string" and realm ~= "" then
        return name .. "-" .. realm
    end
    return name
end

function Platform.Group:PlayerName()
    return self:ShortName(self:FullUnitName("player"))
end

function Platform.Group:FullPlayerName()
    return self:FullUnitName("player")
end

function Platform.Group:IsSelf(sender)
    if IsSecret(sender) or type(sender) ~= "string" or sender == "" then
        return false
    end
    local fullMe = self:FullPlayerName()
    local shortMe = self:PlayerName()
    local shortSender = self:ShortName(sender)
    if fullMe and sender:lower() == fullMe:lower() then
        return true
    end
    if shortMe and shortSender and shortSender:lower() == shortMe:lower() then
        return true
    end
    return false
end

function Platform.Group:GetUnitClass(unit)
    local localized, token
    if type(UnitClass) == "function" then
        localized, token = UnitClass(unit)
    end
    if IsSecret(token) then
        token = nil
    end
    if IsSecret(localized) then
        localized = nil
    end
    return token, localized
end

function Platform.Group:GetClassRGB(classToken)
    if classToken and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classToken] then
        local c = RAID_CLASS_COLORS[classToken]
        return c.r or 0.9, c.g or 0.9, c.b or 0.9
    end
    return 0.85, 0.82, 0.76
end

function Platform.Group:GetClassColorHex(classToken)
    local r, g, b = self:GetClassRGB(classToken)
    return string.format("%02x%02x%02x",
        math.floor(math.max(0, math.min(1, r)) * 255 + 0.5),
        math.floor(math.max(0, math.min(1, g)) * 255 + 0.5),
        math.floor(math.max(0, math.min(1, b)) * 255 + 0.5))
end

function Platform.Group:IsUnitConnected(unit)
    if type(unit) ~= "string" or unit == "" then
        return true
    end
    local fn = rawget(_G, "UnitIsConnected")
    if type(fn) == "function" then
        return fn(unit) == true
    end
    return true
end

function Platform.Group:GetPartyUnits()
    local out = {}
    if not self:IsInParty() then
        return out
    end
    for i = 1, 4 do
        local unit = "party" .. i
        if type(UnitExists) == "function" and UnitExists(unit) then
            local full = self:FullUnitName(unit)
            local short = self:ShortName(full) or unit
            local classToken, className = self:GetUnitClass(unit)
            local isLead = UnitIsLeaderUnit(unit)
            out[#out + 1] = {
                unit = unit,
                name = short,
                fullName = full or short,
                classToken = classToken,
                className = className or "",
                isLeader = isLead,
            }
        end
    end
    return out
end

----------------------------------------------------------------------------
-- Quest Log
----------------------------------------------------------------------------

function Platform.QuestLog:GetTitle(questID)
    if type(questID) ~= "number" or questID <= 0 then
        return ""
    end
    if C_QuestLog and type(C_QuestLog.GetTitleForQuestID) == "function" then
        local ok, title = pcall(C_QuestLog.GetTitleForQuestID, questID)
        if ok and type(title) == "string" and title ~= "" then
            return title
        end
    end
    return ""
end

function Platform.QuestLog:GetQuestLink(questID, fallbackTitle)
    if type(questID) ~= "number" or questID <= 0 then
        return nil
    end
    local qid = math.floor(questID)
    local fn = rawget(_G, "GetQuestLink")
    if type(fn) == "function" then
        local ok, link = pcall(fn, qid)
        if ok and type(link) == "string" and link ~= "" then
            return link
        end
    end
    -- WoW Forever 16001 verified native level-0 quest link format (QuestieLink.BuildNativeLink):
    -- clickable for no-addon players and upgraded by Questie's ChatFilter for Questie users.
    if type(fallbackTitle) == "string" and fallbackTitle ~= "" then
        local safe = fallbackTitle:gsub("[\r\n\t|%[%]]", " "):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
        if #safe > 60 then
            safe = safe:sub(1, 60)
        end
        if safe ~= "" then
            return "|cffffff00|Hquest:" .. tostring(qid) .. ":0|h[" .. safe .. "]|h|r"
        end
    end
    return nil
end

function Platform.QuestLog:IsOnQuest(questID)
    if type(questID) ~= "number" or questID <= 0 then
        return false
    end
    if C_QuestLog and type(C_QuestLog.IsOnQuest) == "function" then
        local ok, on = pcall(C_QuestLog.IsOnQuest, questID)
        if ok and on == true then
            return true
        end
    end
    return false
end

function Platform.QuestLog:IsCompleted(questID)
    if type(questID) ~= "number" or questID <= 0 then
        return false
    end
    if C_QuestLog and type(C_QuestLog.IsQuestFlaggedCompleted) == "function" then
        local ok, done = pcall(C_QuestLog.IsQuestFlaggedCompleted, questID)
        if ok and done == true then
            return true
        end
    end
    return false
end

function Platform.QuestLog:IsComplete(questID)
    if type(questID) ~= "number" or questID <= 0 then
        return false
    end
    if C_QuestLog and type(C_QuestLog.IsComplete) == "function" then
        local ok, c = pcall(C_QuestLog.IsComplete, questID)
        if ok and c == true then
            return true
        end
    end
    return false
end

function Platform.QuestLog:IsPushable(questID)
    if type(questID) ~= "number" or questID <= 0 then
        return false
    end
    if C_QuestLog and type(C_QuestLog.IsPushableQuest) == "function" then
        local ok, p = pcall(C_QuestLog.IsPushableQuest, questID)
        if ok then
            return p == true
        end
    end
    return false
end

function Platform.QuestLog:IsUnitOnQuest(unit, questID)
    if type(unit) ~= "string" or type(questID) ~= "number" or questID <= 0 then
        return false
    end
    if C_QuestLog and type(C_QuestLog.IsUnitOnQuest) == "function" then
        local ok, on = pcall(C_QuestLog.IsUnitOnQuest, unit, questID)
        if ok and on == true then
            return true
        end
    end
    return false
end

function Platform.QuestLog:GetMyQuests()
    local list, set = {}, {}
    if not (C_QuestLog and type(C_QuestLog.GetNumQuestLogEntries) == "function" and type(C_QuestLog.GetInfo) == "function") then
        return list, set
    end
    local okN, num = pcall(C_QuestLog.GetNumQuestLogEntries)
    local total = (okN and tonumber(num)) or 0
    for i = 1, total do
        local okI, info = pcall(C_QuestLog.GetInfo, i)
        if okI and type(info) == "table" and not info.isHeader then
            local qid = tonumber(info.questID)
            if qid and qid > 0 and not set[qid] then
                qid = math.floor(qid)
                local title = (type(info.title) == "string" and info.title ~= "") and info.title or self:GetTitle(qid)
                if title == "" then
                    title = "Quest " .. tostring(qid)
                end
                local entry = {
                    questID = qid,
                    title = title,
                    complete = self:IsComplete(qid),
                    pushable = self:IsPushable(qid),
                }
                set[qid] = entry
                list[#list + 1] = entry
            end
        end
    end
    return list, set
end

function Platform.QuestLog:ShareQuest(questID)
    if type(questID) ~= "number" or questID <= 0 then
        return false, "invalid_quest"
    end
    if Platform.Combat:InLockdown() then
        return false, "combat"
    end
    if not Platform.Group:IsInParty() then
        return false, "not_in_party"
    end
    if not self:IsPushable(questID) then
        return false, "not_shareable"
    end
    local logIndex
    if C_QuestLog and type(C_QuestLog.GetLogIndexForQuestID) == "function" then
        local okIdx, idx = pcall(C_QuestLog.GetLogIndexForQuestID, questID)
        if okIdx then
            logIndex = idx
        end
    elseif type(GetQuestLogIndexByID) == "function" then
        local okIdx, idx = pcall(GetQuestLogIndexByID, questID)
        if okIdx then
            logIndex = idx
        end
    end
    if not logIndex then
        return false, "not_in_log"
    end
    local push = rawget(_G, "QuestLogPushQuest")
    if type(push) ~= "function" then
        return false, "api_unavailable"
    end
    local ok = pcall(push, logIndex)
    if not ok then
        return false, "push_failed"
    end
    local title = self:GetTitle(questID)
    return true, (title ~= "" and title or ("Quest " .. tostring(questID)))
end

----------------------------------------------------------------------------
-- Map (read-only art layers + user waypoints)
----------------------------------------------------------------------------

function Platform.Map:GetMapName(mapID)
    if type(mapID) == "number" and mapID > 0 and C_Map and type(C_Map.GetMapInfo) == "function" then
        local ok, info = pcall(C_Map.GetMapInfo, mapID)
        if ok and type(info) == "table" and type(info.name) == "string" and info.name ~= "" then
            return info.name
        end
    end
    return "Map " .. tostring(mapID or 0)
end

function Platform.Map:GetUserWaypoint()
    if not (C_Map and type(C_Map.HasUserWaypoint) == "function" and type(C_Map.GetUserWaypoint) == "function") then
        return nil
    end
    local okHas, has = pcall(C_Map.HasUserWaypoint)
    if not okHas or has ~= true then
        return nil
    end
    local okGet, pt = pcall(C_Map.GetUserWaypoint)
    if not okGet or type(pt) ~= "table" then
        return nil
    end
    local mapID = tonumber(pt.uiMapID)
    local pos = pt.position
    local x, y
    if type(pos) == "table" then
        if type(pos.GetXY) == "function" then
            local okXY, px, py = pcall(pos.GetXY, pos)
            if okXY then
                x, y = tonumber(px), tonumber(py)
            end
        else
            x, y = tonumber(pos.x), tonumber(pos.y)
        end
    end
    if mapID and mapID > 0 and x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
        return {
            questID = 0,
            mapID = math.floor(mapID),
            x = x,
            y = y,
            title = self:GetMapName(math.floor(mapID)),
        }
    end
    return nil
end

function Platform.Map:CanSetUserWaypointOnMap(mapID)
    if type(mapID) ~= "number" or mapID <= 0 then
        return false
    end
    if C_Map and type(C_Map.CanSetUserWaypointOnMap) == "function" then
        local ok, can = pcall(C_Map.CanSetUserWaypointOnMap, math.floor(mapID))
        if ok then
            return can == true
        end
    end
    return true
end

function Platform.Map:GetUserWaypointHyperlink()
    if C_Map and type(C_Map.GetUserWaypointHyperlink) == "function" then
        local ok, link = pcall(C_Map.GetUserWaypointHyperlink)
        if ok and type(link) == "string" and link ~= "" then
            return link
        end
    end
    return nil
end

function Platform.Map:SetUserWaypoint(mapID, x, y)
    if not (C_Map and type(C_Map.SetUserWaypoint) == "function"
        and UiMapPoint and type(UiMapPoint.CreateFromCoordinates) == "function") then
        return false, "no_map_api"
    end
    local m = tonumber(mapID)
    local px = tonumber(x)
    local py = tonumber(y)
    if not m or m <= 0 or not px or not py or px < 0 or px > 1 or py < 0 or py > 1 then
        return false, "invalid_coords"
    end
    m = math.floor(m)
    if not self:CanSetUserWaypointOnMap(m) then
        return false, "map_not_pinnable"
    end
    local okPt, pt = pcall(UiMapPoint.CreateFromCoordinates, m, px, py)
    if not okPt or not pt then
        return false, "create_point_failed"
    end
    local okSet = pcall(C_Map.SetUserWaypoint, pt)
    if not okSet then
        return false, "set_waypoint_failed"
    end
    if C_SuperTrack and type(C_SuperTrack.SetSuperTrackedUserWaypoint) == "function" then
        pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
    end
    return true, nil
end

function Platform.Map:GetArt(mapID)
    if not (C_Map and type(C_Map.GetMapArtLayers) == "function" and type(C_Map.GetMapArtLayerTextures) == "function") then
        return nil
    end
    local okL, layers = pcall(C_Map.GetMapArtLayers, mapID)
    local layer = okL and type(layers) == "table" and layers[1] or nil
    if type(layer) ~= "table" then
        return nil
    end
    if (tonumber(layer.layerWidth) or 0) <= 0 or (tonumber(layer.layerHeight) or 0) <= 0
        or (tonumber(layer.tileWidth) or 0) <= 0 or (tonumber(layer.tileHeight) or 0) <= 0 then
        return nil
    end
    local okT, textures = pcall(C_Map.GetMapArtLayerTextures, mapID, 1)
    if not okT or type(textures) ~= "table" or not textures[1] then
        return nil
    end
    return layer, textures
end

function Platform.Map:GetUnitPosition(mapID, unit)
    if not (C_Map and type(C_Map.GetPlayerMapPosition) == "function") then
        return nil
    end
    local ok, pos = pcall(C_Map.GetPlayerMapPosition, mapID, unit)
    if not ok or type(pos) ~= "table" or type(pos.GetXY) ~= "function" then
        return nil
    end
    local okXY, x, y = pcall(pos.GetXY, pos)
    if not okXY or type(x) ~= "number" or type(y) ~= "number" then
        return nil
    end
    if (x == 0 and y == 0) or x < 0 or x > 1 or y < 0 or y > 1 then
        return nil
    end
    return x, y
end

function Platform.Map:GetPlayerPosition()
    if not (C_Map and type(C_Map.GetBestMapForUnit) == "function") then
        return nil
    end
    local okM, mapID = pcall(C_Map.GetBestMapForUnit, "player")
    mapID = okM and tonumber(mapID) or nil
    if not mapID or mapID <= 0 then
        return nil
    end
    mapID = math.floor(mapID)
    local x, y = self:GetUnitPosition(mapID, "player")
    if not x or not y then
        return nil
    end
    return {
        questID = 0,
        mapID = mapID,
        x = x,
        y = y,
        title = self:GetMapName(mapID),
    }
end

----------------------------------------------------------------------------
-- Portrait (Forever 16001 uses SetPortraitTexture, never SetPortraitToTexture)
----------------------------------------------------------------------------

function Platform.Portrait:SetUnitPortrait(texture, unit, fallbackPath)
    if not texture or type(texture.SetTexture) ~= "function" then
        return false
    end
    if type(unit) == "string" and unit ~= "" and type(SetPortraitTexture) == "function" then
        local ok = pcall(SetPortraitTexture, texture, unit)
        if ok then
            return true
        end
    end
    if fallbackPath then
        texture:SetTexture(fallbackPath)
    end
    return false
end

----------------------------------------------------------------------------
-- UI & Gamepad
----------------------------------------------------------------------------

function Platform.UI:MakeResizable(frame, minW, minH, maxW, maxH)
    if not frame then
        return
    end
    if type(frame.SetResizable) == "function" then
        frame:SetResizable(true)
    end
    if type(frame.SetResizeBounds) == "function" then
        frame:SetResizeBounds(minW, minH, maxW, maxH)
    end
end

function Platform.UI:StartSizingSafe(frame, point)
    if not frame or Platform.Combat:InLockdown() then
        return false
    end
    if type(frame.StartSizing) == "function" then
        frame:StartSizing(point or "BOTTOMRIGHT")
        return true
    end
    return false
end

function Platform.UI:PlayClickSound()
    if type(PlaySound) == "function" and SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then
        pcall(PlaySound, SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    end
end

function Platform.UI:OpenContextMenu(owner, buildFn)
    if MenuUtil and type(MenuUtil.CreateContextMenu) == "function" and type(buildFn) == "function" then
        MenuUtil.CreateContextMenu(owner, buildFn)
        return true
    end
    return false
end

function Platform.Gamepad:IsEnabled()
    if C_GamePad and type(C_GamePad.IsEnabled) == "function" then
        local ok, yes = pcall(C_GamePad.IsEnabled)
        return ok and yes == true
    end
    return false
end

function Platform.Gamepad:IsUsingGamepad()
    if type(IsUsingGamepad) == "function" then
        local ok, yes = pcall(IsUsingGamepad)
        return ok and yes == true
    end
    return false
end

----------------------------------------------------------------------------
-- Native Settings
----------------------------------------------------------------------------

function Platform.Settings:IsAvailable()
    return Settings ~= nil
        and type(Settings.RegisterVerticalLayoutCategory) == "function"
        and type(Settings.RegisterAddOnCategory) == "function"
end

function Platform.Settings:RegisterVerticalCategory(name)
    if not self:IsAvailable() then
        return nil
    end
    return Settings.RegisterVerticalLayoutCategory(name)
end

function Platform.Settings:RegisterSetting(category, variable, key, tbl, varType, name, defaultVal)
    if not (Settings and type(Settings.RegisterAddOnSetting) == "function") then
        return nil
    end
    return Settings.RegisterAddOnSetting(category, variable, key, tbl, varType, name, defaultVal)
end

function Platform.Settings:CreateCheckbox(category, setting, tooltip)
    if not (Settings and type(Settings.CreateCheckbox) == "function") then
        return nil
    end
    return Settings.CreateCheckbox(category, setting, tooltip)
end

function Platform.Settings:RegisterCategory(category)
    if not (category and Settings and type(Settings.RegisterAddOnCategory) == "function") then
        return false
    end
    Settings.RegisterAddOnCategory(category)
    return true
end

function Platform.Settings:OpenCategory(category)
    if not category or Platform.Combat:InLockdown() then
        return false, "combat"
    end
    if Platform.Gamepad:IsUsingGamepad() then
        local msg = (ns.L and ns.L.CHAT_SETTINGS_GAMEPAD)
            or "Controller mode: open Options > AddOns > PartySync for Queston."
        Platform.Chat:Print("|cffe6b84c[PartySync]|r " .. msg)
        return false, "gamepad"
    end
    local catID = type(category.GetID) == "function" and category:GetID() or nil
    local util = rawget(_G, "C_SettingsUtil")
    if type(util) == "table" and type(util.OpenSettingsPanel) == "function" and catID ~= nil then
        local ok = pcall(util.OpenSettingsPanel, catID)
        if ok then
            return true, nil
        end
    end
    if Settings and type(Settings.OpenToCategory) == "function" and catID ~= nil then
        local ok = pcall(Settings.OpenToCategory, catID)
        if ok then
            return true, nil
        end
    end
    return false, "unavailable"
end

----------------------------------------------------------------------------
-- AddOns & Legacy Conflict Guard
----------------------------------------------------------------------------

function Platform.AddOns:GetVersion(addonName)
    if C_AddOns and type(C_AddOns.GetAddOnMetadata) == "function" then
        local ok, ver = pcall(C_AddOns.GetAddOnMetadata, addonName, "Version")
        if ok and type(ver) == "string" and ver ~= "" then
            return ver
        end
    end
    return "1.0.0"
end

function Platform.AddOns:IsLoaded(name)
    if C_AddOns and type(C_AddOns.IsAddOnLoaded) == "function" then
        local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, name)
        return ok and loaded == true
    end
    return false
end

function Platform.AddOns:Disable(name)
    if C_AddOns and type(C_AddOns.DisableAddOn) == "function" then
        local ok = pcall(C_AddOns.DisableAddOn, name)
        return ok
    end
    return false
end
