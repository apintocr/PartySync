std = "lua51"
self = false
max_line_length = false

ignore = {
    "212/_.*",
    "212/self",
    "432/self",
}

exclude_files = {
    ".release/**",
    "node_modules/**",
}

globals = {
    "PartySyncDB",
    "SLASH_PARTYSYNC1",
    "SLASH_PARTYSYNC2",
    "SlashCmdList",
    "PartySync_OnAddonCompartmentClick",
    "PartySync_RunBinding",
    "BINDING_HEADER_PARTYSYNC",
    "BINDING_NAME_PARTYSYNC_SYNC",
    "BINDING_NAME_PARTYSYNC_HUB",
    "BINDING_NAME_PARTYSYNC_MENU",
    "BINDING_NAME_PARTYSYNC_SHARE_PLAN",
    "BINDING_NAME_PARTYSYNC_SHARE_WAYPOINT",
}

read_globals = {
    "AddonCompartmentFrame",
    "BackdropTemplateMixin",
    "C_AddOns",
    "C_ChatInfo",
    "C_EncodingUtil",
    "C_GamePad",
    "C_Map",
    "C_QuestLog",
    "C_SuperTrack",
    "C_Texture",
    "C_Timer",
    "C_XMLUtil",
    "CreateFrame",
    "DEFAULT_CHAT_FRAME",
    "DialogBorderTranslucentTemplate",
    "GameTooltip",
    "GetCursorPosition",
    "GetLocale",
    "GetNormalizedRealmName",
    "GetNumGroupMembers",
    "GetQuestLogIndexByID",
    "GetTime",
    "InCombatLockdown",
    "IsInGroup",
    "IsInRaid",
    "IsMouseButtonDown",
    "IsShiftKeyDown",
    "IsUsingGamepad",
    "LE_PARTY_CATEGORY_HOME",
    "LE_PARTY_CATEGORY_INSTANCE",
    "MenuUtil",
    "Minimap",
    "PlaySound",
    "QuestLogPushQuest",
    "QuestonForever",
    "RAID_CLASS_COLORS",
    "SOUNDKIT",
    "SelectQuestLogEntry",
    "SetPortraitTexture",
    "Settings",
    "UIParent",
    "UISpecialFrames",
    "UiMapPoint",
    "UnitClass",
    "UnitExists",
    "UnitFullName",
    "UnitIsGroupLeader",
    "UnitName",
    "bit",
    "date",
    "format",
    "hooksecurefunc",
    "strsplit",
    "strtrim",
    "time",
    "tinsert",
    "tremove",
    "wipe",
}

files["tests/**/*.lua"] = {
    std = "lua51",
}
