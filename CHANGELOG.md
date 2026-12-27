# Changelog

## v1.0.13 (2026-12-27)
- **Performance optimizations (eliminating frame hitches, redundant QuestonForever calls, idle `OnUpdate` ticks, and store/network churn):**
  - **Provider Memoization (`Queston/ChainDriver.lua`, `Queston/Bridge.lua`, `Questie/QuestieProvider.lua`):** Cached prerequisite DAG walks, quest titles, and starter coordinates (`STARTER_TTL = 30s`, invalidated on `CHAINS_READY` / `Detach`), and cached Questie module/DB lookups keyed by loader/DB reference.
  - **Single-Pass Chain Analysis & O(1) Lookup (`Services/ChainService.lua`):** Eliminated double `Analyze()` inside `RefreshAnalysis()`, added O(1) `chainByQuest` index (removing fallback `Analyze()` from `GetEntryForQuest()`), deferred starter coordinate resolution while the Hub is closed (hydrating on `HubView:Show()`), consolidated refresh debounces, and added `debugprofilestop` timing stats in `/ps diag`.
  - **Plan-Scope Caching & Deduped Quest Log Broadcasts (`Services/QuestDiffService.lua`):** Cached `GetPlanScopeSet()` (invalidated on plan/chain/pref change), hoisted plan-scope check out of `HoldUpPlugin:Check()`'s loop, and skipped duplicate `QLOG_DATA` broadcasts when quest IDs are unchanged.
  - **Silent Unchanged Rebuilds & Presence Dedup (`Services/SessionService.lua`):** Added state signatures to skip redundant `STORE:session` / `STORE:localState` emissions and unchanged `PLAN_STATE` / `MEMBER_WP` broadcasts, and raised plan/waypoint push debounces (`1.0s` / `1.5s`).
  - **Zero Idle `OnUpdate` & Closed-Hub Render Guards (`UI/Kit.lua`, `UI/MapWidget.lua`, `UI/HubView.lua`):** Attached horizontal scroll drag `OnUpdate` only while actively dragging, detached `MapWidget` `OnUpdate` when hidden or empty (tick raised to `0.75s`), and skipped `HubView:Render()` on non-session slice updates when closed.
- Added Suite 17 unit tests verifying single-pass `RefreshAnalysis()`, O(1) `chainByQuest`, lazy starter skip, `BroadcastMyLog()` dedup, `GetPlanScopeSet()` TTL caching, and `RebuildSession()` noise suppression.

## v1.0.12 (2026-12-27)
- **Disabled the floating Ambient Co-op Dock sync bar by default & moved live sync status/actions to the Minimap button:**
  - Updated `Framework/Schema.lua` with `schemaVersion = 2`, `enableAmbientDock = false`, `enableShareBar = true`, `shareBarX = 32`, `shareBarY = 185`, and a one-time v1 -> v2 migration disabling the old floating dock while preserving explicit v2 user choices.
  - Added `MinimapButton:GetSyncStatusSummary()` to tint the minimap status dot (`emerald` synced, `amber` gap/behind/combat, `crimson` diverged, hidden solo), show live sync status, role, plan, and waypoint in the tooltip, and place primary sync actions (including **Ping My Pos**) and the **Chat Share Bar** toggle at the top of the right-click menu.
- **Added toggleable, draggable Chat Share Bar (`Plugins/ShareBar.lua`):**
  - Compact single-row bar sized to sit neatly near chat with 7 quick share buttons (**Next**, **Quest**, **Dest**, **/way**, **Here**, **Plan**, **Push**), a draggable brand-icon grip (right-click opens the Minimap menu), and an `X` hide button.
  - Toggleable via the Minimap right-click menu, Blizzard Settings (`Chat Share Bar`), or `/ps sharebar` (`/ps bar`).
  - Added Suite 16 unit tests verifying schema migration, minimap status summary colors, and `ShareBarPlugin` visibility/toggle/dispatch behavior.

## v1.0.11 (2026-12-27)
- **Slow, pre-checked quest sharing (prevents spam & redundant share prompts):**
  - Added `Platform.Group:IsUnitConnected(unit)` to skip offline party members during share checks.
  - Added `QuestDiffService:GetMembersMissingQuest(questID)` checking all known sources: native `C_QuestLog.IsUnitOnQuest`, merged remote logs (PartySync, QuestonForever, Questie), and `ChainService.remoteCompleted`.
  - Updated `QuestDiffService:ShareOne(questID, opts)` to verify at least one connected party member is missing the quest before calling `ShareQuest`, logging a clear skip notice (`CHAT_SHARE_ALREADY`) when everyone already has or completed it.
  - Updated `QuestDiffService:ShareAllPushable()` to pace multiple shares slowly (`SHARE_INTERVAL = 2.5s` apart) with a live re-check right before each `ShareQuest`, safe combat-lockdown deferral, and cancellation via `CancelShareQueue()` on `OnSleep()`.
- Added Suite 15 unit tests verifying pre-share skip checks, paced queue timing, live re-checks, offline unit skipping, and `OnSleep()` queue cancellation.

## v1.0.10 (2026-12-27)
- **Added "Active Plan Quests Only" scope (`scopeToActivePlan`) across all teammate types (Queston+PartySync, Queston-only, Questie-only, and No-Addon):**
  - Enriched `Queston/PlanDriver:GetTargetQuestIDs()` to extract quests from `step.pickups`, `step.questIDs`, `step.handins`, `step.nodes`, active `PlanShelf` focus keys, and `planner:PartQuests(key)` (cap raised to 120).
  - Added `QuestDiffService:GetPlanScopeSet()` and `IsQuestInPlanScope()` (automatically expands plan quest IDs to include their chain prerequisites so earlier chain steps remain visible). Gracefully falls back to checking all quests when no active plan exists.
  - Applied plan scoping across `QuestDiffService` (`ComputeDiff`, `GetMemberQuests`), `ChainService` (`GatherCandidates`, `Analyze`, `GetGuidedSummary`), `TrackerBadgesPlugin`, and `HoldUpPlugin`.
  - Added `PartyChatAssistService:SharePlanCheckToChat()` (**Post Current Plan Check + Pin** / `/ps plancheck`) to drop a native map pin at the first missing pre-quest starter and post ONE clickable-link line for missing plan quests/pre-quests (stays silent when aligned).
  - Added toggle controls in Blizzard Settings, the Minimap right-click menu, Tactical Mode's right header inside the Hub (`Plan Only` / `All Quests`), and `/ps planonly` (plus `PlanScope` in `/ps diag`).
- Added Suite 14 unit tests covering enriched plan quest extraction, 4-mode scoped diff/chain filtering, empty-plan fallback, and `SharePlanCheckToChat()`.

## v1.0.9 (2026-12-27)
- **Added Questie compatibility (both for Questie-only teammates without PartySync and local Questie users):**
  - New `Providers/Questie/QuestieProvider.lua` (priority `60`, below QuestonForever `100` and above NativeFallback `10`) implementing `partyProgress` (reads `QuestieComms.remoteQuestLogs`), `chains` (`QuestieDB` prereqs + starter NPC/Object coordinates converted from 0–100 to 0–1), and `waypoint` (`Questie.API.SetFocusQuest` + native map pins).
  - Added `ProviderRegistry:GetAllCapabilities()` so `QuestDiffService` merges remote quest logs from **all** available providers (QuestonForever + Questie).
  - Upgraded `Platform.QuestLog:GetQuestLink(questID, fallbackTitle)` to emit WoW Forever `16001`'s verified native level-0 quest link (`|cffffff00|Hquest:<id>:0|h[<title>]|h|r`) when Blizzard's `GetQuestLink` returns `nil` (pickup/pre-quests not in log), so Questie's `ChatFilter` upgrades it into an interactive Questie link and no-addon players can still click it.
  - Added **Next Step (Questie /way + Pin)** (`/ps way`) in the Minimap right-click **Share to Party Chat** submenu (zero new UI frames, zero automatic chat spam).
  - Added passive read-only prefix detection in `Net/Router.lua` (`RegisterPassivePrefix`) so teammates running **Questie** or **Queston** without PartySync are labeled `"Questie - Chat links"` / `"Queston - No PartySync"` instead of `"No Addon"`.
- Added Suite 13 unit tests covering level-0 fallback quest links, `/way` sharing, passive `"questie"` peer detection, and `QuestieProvider`.

## v1.0.8 (2026-12-27)
- **Added manual no-addon Party Chat Assist (Minimap right-click submenu + slash commands, zero new UI frames, zero automatic chat spam):**
  - New `Services/PartyChatAssistService.lua` supporting:
    - **Next Quest & Destination + Pin** (`/ps chat`)
    - **Next Quest (Link) + Pin** (`/ps sharequest`)
    - **Next Destination + Pin** (`/ps sharedest`)
    - **My Current Location + Pin** (`/ps sharepos`)
    - **Share Missing Quests (Native)** (`QuestLogPushQuest` via Blizzard's built-in quest share prompt)
    - **Post Missing Quests to Chat** (uses native `C_QuestLog.IsUnitOnQuest` checks, stays silent when everyone has them)
  - Always drops a native Blizzard user waypoint map pin (`C_Map.SetUserWaypoint`) when the map allows it (`C_Map.CanSetUserWaypointOnMap`) and attaches `C_Map.GetUserWaypointHyperlink()`.
  - Hyperlink-safe message assembly (`<= 250` bytes, never slices inside `|H...|h|r` links) and solo preview when not in a party.
  - Added `Platform.Chat:SendPartyChat`, `Platform.QuestLog:GetQuestLink`, `Platform.Map:CanSetUserWaypointOnMap`, and `Platform.Map:GetUserWaypointHyperlink` in `Platform/Forever16001.lua`.
- Added Suite 12 unit tests covering pin dropping, quest/pin links, non-pinnable maps, missing quests, and solo preview.

## v1.0.7 (2026-12-27)
- **Fixed missing font glyph squares (`□`) in UI:**
  - Replaced unsupported Unicode glyphs in `Locales/enUS.lua` (`Inspector v` / `Inspector >` / `X` / `Open Chain Board >`) and `UI/HubView.lua` (`<` / `>` timeline buttons, `(Lead)` / `(Temp Lead)` labels) and `UI/InspectorDrawer.lua`.
  - Replaced the portrait leader star glyph (`★`) in `UI/Kit.lua` with Blizzard's native `Interface\GroupFrame\UI-Group-LeaderIcon` crown texture (shown for both WoW party leader and Temporary Sync Leader).
  - Replaced the resize grip glyphs (`◢` / `◣`) in `UI/Kit.lua` with Blizzard's native `UI-ChatIM-SizeGrabber` textures (flipped horizontally for `BOTTOMLEFT`).

## v1.0.6 (2026-12-27)
- **Added opt-in Temporary Sync Leader (delegated sync authority):**
  - When the WoW party leader has no compatible addon (or whenever any PartySync teammate offers to lead), a PartySync user can send a `LEAD_OFFER` request (**Lead Sync** button / `/ps lead` / minimap menu).
  - Teammates receive a Chronicle-styled **Accept / Decline** toast (works even with the Hub closed) and `/ps accept` / `/ps decline`. Once accepted, the initiator becomes the **Temporary Sync Leader** and can push plans, waypoints, and catch-up syncs to consenting teammates without needing WoW party lead.
  - Added `LEAD_OFFER`, `LEAD_ACCEPT`, and `LEAD_RELEASE` (high-priority in `Net/Router.lua`, zero raw `|` chars in `Net/Codec.lua`).
  - Added **Step Down** (`/ps release`), auto-clearing when leaving the party, when the temp leader leaves, or when you become the real WoW party leader.
  - Wired effective sync leader across `SyncService`, `ChainService`, `AutoSyncPlugin`, `AmbientDockPlugin`, `QuestonHookPlugin`, `MinimapButton`, `HubView`, and `/ps diag`.
- Added Suite 11 unit tests covering protocol round-trips, pug-leader detection, offer/accept/decline/release lifecycle, and authorization checks.

## v1.0.5 (2026-12-27)
- **Added proactive token-bucket priority throttle queue in `Net/Router.lua`:**
  - Respects WoW Forever `1.60.1`'s addon message throttle with a 6-token burst bucket and 1.2 tokens/sec sustained refill rate (single pump timer, `0.06s` chunk pacing gap).
  - Three priority lanes: `high` (`SYNC_WP`, `SYNC_PLAN`, `SYNC_REQ`, `SYNC_ACK`, `SHARE_REQ`), `normal` (`HELLO_REQ`, `HELLO`, `PLAN_STATE`, `MEMBER_WP`), and `low` (`QLOG_REQ`, `QLOG_DATA`, `CHAIN_QUERY`, `CHAIN_REPLY`).
  - Coalesces stale unstarted queued snapshots (`HELLO*`, `PLAN_STATE`, `MEMBER_WP`, `QLOG*`, `CHAIN_QUERY`) without ever cutting an in-flight multi-chunk message.
  - Exponential backoff (`1.2s -> 2.0s -> 3.5s -> 5.0s`) on `addon_throttle` / `channel_throttle`, `5.0s` backoff on `lockdown`, per-frame retry cap (`MAX_RETRIES = 6`), queue cap (`MAX_QUEUE_SIZE = 64`), and automatic cleanup of remaining chunks on fatal error or `OnSleep()`.
  - Increased `Framer.DEFAULT_TTL` from `20s` to `45s` for paced multi-chunk `SYNC_PLAN` transfers.
- Enhanced `/ps diag` Router line with `throttled`, `coalesced`, `dropped`, `q` (queue depth), `tok` (tokens), and `pause` remaining.
- Added Suite 10 unit tests covering pacing, priority preemption, coalescing, exponential backoff, fatal chunk dropping, and sleep cleanup.

## v1.0.4 (2026-12-26)
- **Fixed QuestonForever plan sync reverting to the old plan:** `PlanDriver` previously called `planner:Follow()` synchronously immediately after `PlanRoutes:Follow(route)` / `PlanShelf:Focus()` / `ApplyRawKeys()`. In QuestonForever, `Planner:Follow()` reads `self:Shown()` (still the old plan while the new route builds asynchronously) and overwrites `charState.chosen` back to the old plan ID. Replaced `ForcePlannerFollow` with `RequestPlannerFollow` so `PlanRoutes`'s own `PLAN_CHANGED` listener applies follow once the new route is ready, and added `PrepareDungeon` / `complete:` / `next:` / `elsewhere:` support.
- **Fixed gamepad `[ADDON_ACTION_FORBIDDEN] SetPreferredGamepadInteractTarget()` when closing Settings:**
  - `Platform.Settings:OpenCategory` now prefers engine-dispatched `C_SettingsUtil.OpenSettingsPanel` on keyboard/mouse, and refuses to open `SettingsPanel` from addon code in controller mode (printing the menu path to chat instead).
  - Deferred `SettingsPanel` `SetValueChangedCallback` and `MinimapButton`'s `"Open Settings"` callback via `Time:After(0, ...)` so neither runs inside Blizzard's `MenuUtil` / `SettingsPanel` commit/close stacks.
- Added Suite 9 unit tests covering async plan follow safety and gamepad Settings handling.

## v1.0.3 (2026-12-26)
- **Fixed party peer discovery ("No Addon" when party member has PartySync):**
  - `Platform.Group:ShortName` now normalizes both hyphenated (`"Anterya-Moonlight"`) and space-delimited (`"Anterya Moonlight"`) WoW Forever `1.60.1` sender names, and `SessionService` keys remote peer tables by lowercase short name.
  - `SessionService` now performs staggered presence broadcasts (`HELLO` -> `PLAN_STATE` -> `MEMBER_WP`), sends symmetric one-shot replies when discovering an unknown peer, pings on `GROUP_CHANGED` / Hub open (throttled) / Hub Refresh button, and retries discovery every 10s while any party member still shows `No Addon`.
  - Added `issecretvalue` guards on `CHAT_MSG_ADDON` arguments and unit name/class lookups.
  - `Net/Router.lua` now tracks `prefixRegistered`, `prefixResult`, `sent`, `received`, `refused`, `retried`, `lastError`, and last RX sender details, checks `C_ChatInfo.IsAddonMessagePrefixRegistered` before registering, and retries once on `addon_throttle` / `channel_throttle`.
  - Enhanced `/ps diag` with Router stats and per-member `addon=yes/NO ver=...` output, and added `/ps hello` (`/ps discover`).
- Added Suite 8 regression tests covering space-delimited names, secret values, symmetric handshake deduplication, and Router throttle retry/stats.

## v1.0.2 (2026-12-26)
- **Fixed live party messaging (`V2` wire format):** Switched `Net/Framer.lua` delimiter from `|` to `^` (`V2^<id>^<idx>/<total>^<type>^<payload>`) and escaped `|` / `^` inside `Net/Codec.lua`. Previously, `V1|1|1/1|HELLO|` contained `|H` (WoW chat hyperlink escape), causing the server to silently drop or reject party addon messages.
- **Added always-visible Quick Sync Bar:** Added a compact button strip directly under the Party Roster Strip (visible in both Guided & Tactical modes) with simple 1-click **Sync Waypoint**, **Sync Plan**, and **Sync All** (Leader) / **Request Sync** and **Copy Leader WP** (Member) / **Test Loopback** and **Ping My Pos** (Solo).
- **Player-position waypoint fallback:** `SyncService:PushWaypoint()` falls back to the player's current map coordinates (`C_Map.GetBestMapForUnit("player")`) when no Queston/user waypoint is set, plus new `/ps here` command.
- **Improved TX failure logging:** `Net/Router.lua` now logs warnings on failed or throttled `SendAddonMessage` calls.
- Added wire-format regression assertions ensuring zero raw `|` characters ever appear in any transmitted frame.

## v1.0.1 (2026-12-26)
- **Fixed `Bindings.xml` duplicate header warning:** Keep `header="PARTYSYNC"` on the first `<Binding>` only and define global `BINDING_HEADER_PARTYSYNC` / `BINDING_NAME_PARTYSYNC_*` labels in `Locales/enUS.lua`.
- **Fixed combat `ADDON_ACTION_BLOCKED` hazard:** Removed `EnableKeyboard(true)` (letting `UISpecialFrames` handle `Escape` natively) and guarded `SetPropagateKeyboardInput` with `not InCombatLockdown()` inside `UI/Kit.lua`.
- **Fixed Blizzard Settings reactivity bug:** `Store:Set("prefs", ...)` now stores a shallow copy so direct mutations to `PartySyncDB` still fire `STORE:prefs` notifications (plus `force` flag in `SettingsPanel`).
- **Fixed solo `0/6 caps` header display:** `ProviderRegistry:OnInit()` now runs a read-only capability scan while staying dormant.
- **Fixed sync race & loopback cutoff:** `SyncService:PushAll()` staggers waypoint push `0.45s` after plan push, verifies leader authority via `IsSenderLeader()`, and holds loopback test mode for `4.0s`.
- **Added native `QUEST_LOG_UPDATE` listener:** `QuestDiffService` now updates party quest diffs even without QuestonForever.
- **UI/UX polish & layout fixes:** Moved header capability pill to subtitle row (no Guided Mode collision), auto-resized Hub on Guided/Tactical toggle, widened left rail & fixed filter widths, anchored timeline directly with brass connectors & bead drag-scrolling + scrollbar, fixed tooltip RGB arguments, added `End Catch-Up` button state, dynamically sized drawer member pills, removed duplicate `InspectorDrawer` renders, added empty-quests message & drawer Refresh button, removed idle `OnUpdate` on Minimap button, fixed `AmbientDock` dragging, restored dynamic `QuestonHook` tab placement, and added `/ps diag`.
- Added regression tests for `Store` prefs isolation and `ProviderRegistry:OnInit()`.

## v1.0.0 (2026-12-26)
- Clean-slate architecture for **PartySync for Queston** targeting WoW: Forever (`Interface: 16001`).
- Added `Platform/Forever16001.lua` isolating all pinned client APIs.
- Added internal micro-framework (`Kernel`, `EventBus`, `Store`, `Scheduler`, `Schema`, `Logger`) with solo dormancy and Legacy `QuestonPartySync` Conflict Guard.
- Added universal pure-Lua networking engine (`PartySync1`: `Framer`, `Codec`, `Router` with solo loopback test).
- Added capability-driven `ProviderRegistry`, `NativeFallback` provider, and modular 5-file `QuestonForever` SDK (`Bridge`, `PlanDriver`, `WaypointDriver`, `ChainDriver`, `UIHookDriver`).
- Added provider-agnostic services (`SessionService`, `SyncService`, `QuestDiffService`, `ChainService`).
- Added composable Chronicle-styled UI (`Tokens`, `Kit`, `MapWidget`, `HubView` Guided + Tactical, auto-flipping `InspectorDrawer`, `MinimapButton`, `SettingsPanel`, `SlashCommands`).
- Added optional modular plugins (`QuestonHook`, `AmbientDock`, `TrackerBadges`, `HoldUp`, `AutoSync`).
- Added `tools/validate.mjs`, `tests/run_tests.lua`, `.pkgmeta`, and GitHub Actions CI/Release workflows.
