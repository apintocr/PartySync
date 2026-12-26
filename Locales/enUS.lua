local _, ns = ...

local L = {
    -- Identity & Roles
    ADDON_TITLE = "PartySync for Queston",
    ADDON_SHORT = "PartySync",
    ADDON_SUBTITLE = "PartySync1 · %s · %d %s",
    MEMBER_SINGULAR = "Member",
    MEMBER_PLURAL = "Members",
    ROLE_LEADER = "Leader",
    ROLE_MEMBER = "Member",
    ROLE_SOLO = "Solo",
    YOU = "You",
    UNKNOWN = "Unknown",

    -- Legacy Conflict Guard
    LEGACY_CONFLICT_WARN = "Legacy addon 'QuestonPartySync' is loaded alongside PartySync. It has been disabled for you — please /reload to complete the switch.",

    -- Header & Modes
    MODE_GUIDED = "Guided",
    MODE_TACTICAL = "Tactical",
    BTN_INSPECTOR_OPEN = "Inspector ▾",
    BTN_INSPECTOR_CLOSED = "Inspector ▸",
    BTN_CLOSE = "✕",
    BTN_HIDE = "Hide",
    CAP_BADGE_FMT = "%s · %d/%d caps",

    -- Combat Banner
    COMBAT_BANNER = "Combat Lockdown Active: plan & quest share actions are queued safely and will run when combat ends.",
    COMBAT_QUEUED_FMT = "%d queued",
    COMBAT_ENQUEUED = "In combat — queued '%s' for when combat ends.",
    COMBAT_FLUSHED = "Combat ended — running %d queued action(s).",

    -- Roster Strip
    ROSTER_TITLE = "Party Roster Strip",
    ROSTER_HINT = "Hover portrait for details · Click to inspect",
    STATUS_SYNCED = "Synced",
    STATUS_SYNCED_ACK = "Synced (ACK ok)",
    STATUS_LEADER_SYNCED = "Leader · Synced",
    STATUS_BEHIND_FMT = "Behind %d step(s)",
    STATUS_DIVERGED = "Different plan",
    STATUS_FALLBACK = "WP Only (Native)",
    STATUS_NO_ADDON = "No addon",
    STATUS_UNKNOWN = "Awaiting status",

    -- Portrait Tooltip
    TIP_CLASS = "Class",
    TIP_PROVIDER = "Provider",
    TIP_PLAN = "Plan",
    TIP_WAYPOINT = "Waypoint",
    TIP_STATUS = "Status",
    TIP_NO_PLAN = "No active plan",
    TIP_NO_WP = "No active waypoint",
    TIP_SHIFT_HUB = "Shift-Click: Sync / Request",
    TIP_RIGHT_CLICK = "Right-Click: Quick Menu",
    TIP_LEFT_HUB = "Left-Click: Open Hub",

    -- Guided Mode
    GUIDED_ALIGN_FMT = "Party Alignment: %d/%d Synced",
    GUIDED_ALL_ALIGNED = "Everyone is aligned on your active plan and destination.",
    GUIDED_GAP_SUMMARY = "%d chain gap(s) · %d shareable quest(s) · %d on different plan",
    GUIDED_PLAN_TITLE = "What One-Click Sync Will Do",
    GUIDED_CTA_LEADER = "Sync Party & Layer Catch-Up",
    GUIDED_CTA_MEMBER = "Request Sync from Leader",
    GUIDED_CTA_END_CATCHUP = "End Catch-Up & Sync Main Plan",
    GUIDED_CTA_SOLO = "Test Loopback Sync (Solo)",
    GUIDED_OPEN_TACTICAL = "Open Chain Board →",
    GUIDED_STEP_SHARE = "Share %d pushable quest(s) with missing teammates",
    GUIDED_STEP_PLAN = "Push active plan (%s) and force planner follow",
    GUIDED_STEP_CATCHUP = "Layer Catch-Up Focus for %d chain(s) (%d missing pre-quest step(s))",
    GUIDED_STEP_WP = "Send active waypoint (%s) to all members (including Native Fallback)",
    GUIDED_STEP_MEMBER = "Request active plan, catch-up focus, and waypoint from %s",
    GUIDED_STEP_END = "End active Catch-Up Focus (%s) and restore your main plan",
    GUIDED_NOTHING = "Your party looks aligned. Clicking Sync will refresh your current plan & waypoint.",

    -- Tactical Mode
    FILTER_ALL = "All",
    FILTER_CATCHUP = "Catch-Up",
    FILTER_EVERYONE = "All Missing",
    FILTER_ALIGNED = "Aligned",
    CHAIN_NO_MATCH = "No chains match this filter yet.\nClick Refresh or join a party to analyze shared chains.",
    CHAIN_STEPS_FMT = "%d chain step(s)",
    CHAIN_STEP_HEADER = "Step %d: %s",
    CHAIN_STARTER_FMT = "Starter: %s (%.1f, %.1f)",
    CHAIN_STARTER_NONE = "Starter coordinates unavailable",
    CHAIN_MATRIX_MEMBER = "Member",
    CHAIN_PROCESS_TITLE = "Process Needed to Sync",
    CHAIN_ALIGNED_MSG = "Everyone in the party is ready or caught up on this chain.",
    CHAIN_PROCESS_PICKUP = "%d. Pick up '%s' from %s (%s %.1f, %.1f) — Needed by: %s",
    CHAIN_PROCESS_PICKUP_NOCOORDS = "%d. Pick up '%s' — Needed by: %s",
    CHAIN_PROCESS_GOAL = "%d. Continue together: %s",
    BTN_SET_WP = "Set Waypoint",
    BTN_SYNC_CATCHUP = "Sync Catch-Up Plan",
    BTN_REQUEST_PLAN = "Request Leader Plan",
    BTN_QUEUE_WPS = "Queue Waypoints Only",
    BTN_SHARE_MISSING = "Share Missing (%d)",
    BTN_END_CATCHUP = "End Catch-Up",
    BTN_REFRESH = "Refresh",
    BEAD_DONE = "Done",
    BEAD_LOG = "In Log",
    BEAD_MISSING = "Missing",
    BEAD_LOCKED = "Locked",

    -- Inspector Drawer
    DRAWER_TITLE = "Inspector Drawer",
    DRAWER_SIDE_RIGHT = "Right",
    DRAWER_SIDE_LEFT = "Auto-Flipped Left",
    DRAWER_TAB_MAP = "Live Map",
    DRAWER_TAB_QUESTS = "Member Quests",
    DRAWER_TAB_PLANS = "Party Plans",
    DRAWER_CTX_MAP = "Zone Preview: %s",
    DRAWER_CTX_QUESTS = "Inspecting: %s (%s)",
    DRAWER_CTX_PLANS = "Comparing %d Party Member(s)",
    DRAWER_ALL_PARTY = "All Party",

    -- Map Widget
    MAP_NO_WAYPOINT = "No active waypoint to preview.",
    MAP_TARGET_LEADER = "Leader's Target Waypoint",
    MAP_TARGET_MEMBER = "%s's Active Waypoint",
    MAP_NO_TILES = "Map tiles unavailable for this area.",
    BTN_MAP_SET = "Set on My Map",
    BTN_MAP_BROADCAST = "Broadcast Pin",

    -- Member Quests Tab
    QFILTER_MISSING_PARTY = "Missing Party",
    QFILTER_MISSING_ME = "Missing Me",
    QFILTER_ALL = "All",
    QEMPTY_FILTER = "No quests match this filter for %s.",
    QSTATUS_COMPLETE = "Ready to turn in",
    QSTATUS_PROGRESS = "In progress",
    QMISSING_FMT = "Missing: %s",
    QEVERYONE_HAS = "Everyone has",
    BTN_SHARE = "Share",
    BTN_ASK = "Ask",
    BTN_LOCKED = "Locked",
    BTN_FOCUS = "Focus",

    -- Footer Hints
    HINT_KB_CLOSE = "Esc: Close Drawer / Hub",
    HINT_KB_TIMELINE = "Drag / Wheel: Scroll Timeline",
    HINT_KB_INSPECT = "Click Portrait: Inspect Member",
    HINT_PAD_SYNC = "[A] Sync / Select",
    HINT_PAD_CLOSE = "[B] Close Drawer / Hub",
    HINT_PAD_TABS = "[LB]/[RB] Switch Tabs",
    HINT_PAD_DRAWER = "[X] Toggle Drawer",

    -- Chat & Sync Status
    CHAT_NOT_IN_PARTY = "You are not in a party. Use /ps test to run a solo loopback check.",
    CHAT_NOT_LEADER = "Only the party leader can push sync updates. Sent a request instead.",
    CHAT_SYNC_PUSHED = "Synced %s to party.",
    CHAT_SYNC_SENT_REQ = "Requested latest plan & waypoint from party leader.",
    CHAT_SYNC_APPLIED_PLAN = "Applied leader's plan: %s",
    CHAT_SYNC_PLAN_FAILED = "Could not apply leader's plan (%s).",
    CHAT_SYNC_PLAN_FALLBACK = "Leader sent a '%s' plan, which is not available on your current provider.",
    CHAT_SYNC_APPLIED_WP = "Updated waypoint: %s",
    CHAT_SYNC_WP_FAILED = "Could not apply waypoint (%s).",
    CHAT_SYNC_RETRYING = "Queston is still loading data — retrying plan apply shortly.",
    CHAT_LOOPBACK_START = "Running solo loopback sync test through PartySync1...",
    CHAT_LOOPBACK_DONE = "Loopback test complete: %s",
    CHAT_NO_PLAN = "No active plan to broadcast.",
    CHAT_NO_WP = "No active waypoint to broadcast.",
    CHAT_SHARED_ONE = "Shared quest: %s",
    CHAT_SHARE_FAILED = "Could not share quest (%s).",
    CHAT_SHARED_BATCH = "Shared %d pushable quest(s) with your party.",
    CHAT_SHARE_ASK_SENT = "Asked party to share quest #%d.",
    CHAT_SHARE_ASK_RECV = "%s asked to share: %s (use /ps quests or Share button).",
    CHAT_CHAIN_NONE = "All detected chains are already aligned.",
    CHAT_CHAIN_SENT = "Synced Catch-Up Focus '%s' with %d pickup waypoint(s).",
    CHAT_CHAIN_LOCAL = "Applied Catch-Up Focus '%s' locally (%d waypoint(s)).",
    CHAT_CHAIN_WP_SENT = "Queued %d pre-quest waypoint(s) for '%s'.",
    CHAT_CHAIN_NO_WP = "No starter coordinates found for missing pre-quests.",
    CHAT_CHAIN_ENDED = "Ended Catch-Up Focus and restored main plan.",
    CHAT_LOGS_REFRESHED = "Refreshed party quest logs and chain states.",
    CHAT_HOLDUP_WARN = "Hold up! %s completed '%s', but %s still working on it.",
    CHAT_HOLDUP_SELF = "Hold up! You completed '%s' — teammates still working on it: %s",
    CHAT_AUTOSYNC_PUSH = "Auto-sync: pushed updated plan to party.",

    -- Plugins
    QHOOK_SYNC = "Sync Party",
    QHOOK_REQUEST = "Request Sync",
    QHOOK_SOLO = "PartySync",
    DOCK_TITLE = "PartySync",
    BADGE_CHAIN_TITLE = "Party Chain Gap",
    BADGE_SHARE_TITLE = "Party Missing Quest",
    BADGE_WAIT_TITLE = "Waiting on Party",
    BADGE_MISSING_FMT = "Missing: %s",
    BADGE_PREREQ_FMT = "Pre-quests: %s",
    BADGE_CLICK_SHARE = "Click to share with party",
    BADGE_CLICK_CHAIN = "Click to open Chain Board",
    BADGE_LOCKED = "Not shareable (pick up / chain needed)",

    -- Minimap / Quick Menu
    MENU_TITLE = "PartySync for Queston",
    MENU_OPEN_HUB = "Open PartySync Hub",
    MENU_SYNC_LEADER = "Sync Party Now",
    MENU_SYNC_MEMBER = "Request Sync from Leader",
    MENU_SYNC_WP = "Sync Current Waypoint",
    MENU_SYNC_PLAN = "Sync Current Plan",
    MENU_COPY_WP = "Copy Leader Waypoint",
    MENU_MODE_GUIDED = "Switch to Guided Mode",
    MENU_MODE_TACTICAL = "Switch to Tactical Mode",
    MENU_TEST = "Run Solo Loopback Test",
    MENU_SETTINGS = "Open Settings",

    -- Quick Sync Bar
    BTN_SYNC_WP = "Sync Waypoint",
    BTN_SYNC_PLAN = "Sync Plan",
    BTN_SYNC_ALL = "Sync All",
    BTN_REQUEST_SYNC = "Request Sync",
    BTN_COPY_LEADER_WP = "Copy Leader WP",
    BTN_TEST_LOOPBACK = "Test Loopback",
    BTN_PING_HERE = "Ping My Pos",
    WP_COME_TO = "Come to %s (%s)",

    -- Blizzard Settings
    OPT_ENABLED = "Enable PartySync",
    OPT_ENABLED_TIP = "Master switch for PartySync networking and party features.",
    OPT_GUIDED_DEFAULT = "Start in Guided Mode",
    OPT_GUIDED_DEFAULT_TIP = "Show the simplified one-click Guided view by default.",
    OPT_SYNC_PLAN = "Sync Quest Plan",
    OPT_SYNC_PLAN_TIP = "Include the leader's active plan when syncing.",
    OPT_SYNC_WP = "Sync Waypoint",
    OPT_SYNC_WP_TIP = "Include the leader's active waypoint when syncing.",
    OPT_MINIMAP = "Show Minimap Button",
    OPT_MINIMAP_TIP = "Display the draggable PartySync minimap button.",
    OPT_HIDE_SOLO = "Hide UI When Solo",
    OPT_HIDE_SOLO_TIP = "Hide PartySync buttons and docks while not in a party.",
    OPT_CHAT = "Show Chat Notices",
    OPT_CHAT_TIP = "Print sync confirmations and status updates to chat.",
    OPT_HOOK = "Queston Plan Bar Button",
    OPT_HOOK_TIP = "Add a Sync/Request button inside Queston Forever's plan bar.",
    OPT_DOCK = "Ambient Co-op Dock",
    OPT_DOCK_TIP = "Show a compact floating status pill while in a party.",
    OPT_BADGES = "Tracker Row Badges",
    OPT_BADGES_TIP = "Show Share, Chain-Gap, and Wait badges on quest tracker rows.",
    OPT_HOLDUP = "Turn-In Hold-Up Alerts",
    OPT_HOLDUP_TIP = "Warn when completing a quest that teammates are still working on.",
    OPT_AUTOSYNC = "Auto-Sync Plan Changes (Leader)",
    OPT_AUTOSYNC_TIP = "Automatically push plan updates to the party when your plan changes.",
    OPT_DEBUG = "Debug Logging",
    OPT_DEBUG_TIP = "Record verbose diagnostic entries in /ps log.",
    CHAT_SETTINGS_GAMEPAD = "Controller mode: open Options > AddOns > PartySync for Queston (game panels cannot be opened from addons on gamepad).",

    -- Slash Help
    SLASH_HELP = "Commands: /ps [hub | sync | plan | wp | map | plans | quests | guided | tactical | test | status | options | log | debug | help]",
    SLASH_STATUS_HDR = "=== PartySync Status ===",
}

setmetatable(L, {
    __index = function(_, key)
        return tostring(key)
    end,
})

ns.L = L

-- Global keybinding display labels
BINDING_HEADER_PARTYSYNC = L.ADDON_TITLE
BINDING_NAME_PARTYSYNC_HUB = L.MENU_OPEN_HUB
BINDING_NAME_PARTYSYNC_SYNC = L.MENU_SYNC_LEADER
BINDING_NAME_PARTYSYNC_MENU = L.TIP_RIGHT_CLICK
BINDING_NAME_PARTYSYNC_SHARE_PLAN = L.OPT_SYNC_PLAN
BINDING_NAME_PARTYSYNC_SHARE_WAYPOINT = L.OPT_SYNC_WP
