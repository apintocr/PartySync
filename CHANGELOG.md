# Changelog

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
