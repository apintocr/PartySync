# Changelog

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
