# PartySync for Queston — Requirements

**Target Client:** World of Warcraft: Forever (`Interface: 16001`)  
**Pinned Source:** Build `1.60.1.71139` · Commit `d9c22e32cb240afb82bb2ecefbb78ef935333f59`  
**Addon Folder:** `Interface\AddOns\PartySync` · **SavedVariables:** `PartySyncDB` · **Wire Prefix:** `PartySync1`

| ID | Area | Requirement | Acceptance Criteria |
|---|---|---|---|
| `REQ-01` | Platform & Target | Target WoW: Forever (`16001`) first with all client APIs isolated in `Platform/Forever16001.lua`. | No direct WoW API calls in `Framework`, `Net`, `Services`, or pure-Lua tests. |
| `REQ-02` | Micro-Framework | Internal `Kernel` (DI + wake/sleep), `EventBus` (owner-scoped + coalesced), `Store` (state slices), `Scheduler` (debounce/throttle/combat queue), `Schema`, and `Logger`. | Addon stays dormant when solo; burst updates coalesce to 1 UI pass; combat-restricted actions queue cleanly. |
| `REQ-03` | Legacy Conflict Guard | Detect if legacy `QuestonPartySync` is enabled/loaded alongside `PartySync`. | Calls `C_AddOns.DisableAddOn("QuestonPartySync")` and warns user to `/reload`. |
| `REQ-04` | Pure-Lua Net Engine | Universal `Net/Framer.lua` (`<=255B`, chunking, TTL), typed `Net/Codec.lua`, and `Net/Router.lua` with solo Loopback Test mode. | Zero duplicate chunking in services; passes offline Lua 5.1 round-trip, out-of-order, and TTL tests. |
| `REQ-05` | Provider Abstraction | Capability-driven `Providers/Registry.lua` with `NativeFallback` (priority 10) and modular 5-file `QuestonForever` SDK (priority 100) using `Q:RegisterCallback`. | Core services/UI contain zero `_G.QuestonForever` references; fallback activates seamlessly without Queston. |
| `REQ-06` | Plan & Waypoint Sync | Leader push, member pull, ACK tracking, catch-up focus layering (`PlanShelf`), and waypoint queue broadcast. | Sync updates both the receiver's active plan and waypoint, verified via `/ps test` loopback and live party. |
| `REQ-07` | Roster & Presence | Live party portraits, provider badge, active plan/stop, and per-member waypoint tracking (`PLAN_STATE`, `MEMBER_WP`). | Hover shows member card; clicking focuses the member in the Inspector Drawer. |
| `REQ-08` | Quest Diff & Share | Exchange party quest logs, compute diffs (`Missing from Party`, `Missing from Me`, `All`), and support 1-click Share / Ask to Share. | Accurate diffs and safe combat-guarded sharing. |
| `REQ-09` | Chain Gap Analysis | Prerequisite DAG traversal (`catchup`, `everyone`, `aligned`), nearest starter giver resolution, and numbered sync checklist. | Identifies both teammate gaps and steps everyone is missing; supports catch-up plan & waypoint-only actions. |
| `REQ-10` | UI/UX Redesign | Party Roster Strip, Guided & Tactical modes, horizontal scrollable Chain Bead Timeline, and resizable auto-flipping Inspector Drawer (`Live Map`, `Member Quests`, `Party Plans`). | Gated on Phase 1 interactive HTML mock-up approval; zero per-refresh allocations; colors exclusively from `UI/Tokens.lua`. |
| `REQ-11` | Blizzard Settings | Discoverable native Settings category (`Settings.RegisterVerticalLayoutCategory`) backed by validated `PartySyncDB`. | Opens safely out of combat; persists across `/reload`. |
| `REQ-12` | Localization | Complete English fallback catalog in `Locales/enUS.lua` with metatable safeguard and stable semantic keys. | Zero hardcoded user-facing strings in services or views. |
| `REQ-13` | Controller Support | Keyboard & Forever gamepad parity (`Escape`/`B` close hierarchy, `LB`/`RB` tab/filter cycling, focus ring, adaptive hints). | Preserves mouse/keyboard behavior; hardware checks tracked separately from static checks. |
| `REQ-14` | Optional Plugins (Phase 6) | Modular add-on plugins (`QuestonHook`, `AmbientDock`, `TrackerBadges`, `HoldUp`, `AutoSync`) built on `Kernel` + `uiHost`. | Can be toggled/unloaded independently without touching core services. |
