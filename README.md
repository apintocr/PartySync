# PartySync for Queston

A modular, provider-agnostic co-op party quest, chain, plan, and waypoint synchronization addon for **World of Warcraft: Forever** (`Interface: 16001`).

Built from the ground up with an internal reactive micro-framework, capability-driven Provider Abstraction Layer (shipping with a **Queston Forever SDK** + zero-dependency **Native Fallback**), universal chunked wire framing (`PartySync1`), and optional plugins.

## Architecture

```text
Plugins      (QuestonHook · AmbientDock · TrackerBadges · HoldUp · AutoSync)
   ↓
UI           (Tokens · Kit · MapWidget · HubView · InspectorDrawer · Minimap · Settings)
   ↓
Services     (SessionService · SyncService · QuestDiffService · ChainService)
   ↓
Providers    (Registry · NativeFallback [prio 10] · Queston SDK [prio 100])
   ↓
Net          (Framer <=255B · Codec · Router + Loopback Test)
   ↓
Framework    (Kernel DI/Dormancy · EventBus · Store · Scheduler · Schema · Logger)
   ↓
Platform     (Forever16001.lua — isolated pinned client APIs)
```

- **Strict Layer Isolation:** `Services/`, `UI/`, and `Plugins/` never reference `_G.QuestonForever` directly (enforced by `tools/validate.mjs`).
- **Solo Dormancy:** `Kernel` keeps listeners, timers, and ambient UI asleep until you join a party, open the Hub, or run `/ps test`.
- **Legacy Conflict Guard:** Automatically disables legacy `QuestonPartySync` if both are loaded simultaneously and prompts a `/reload`.

## Features

- **Party Roster Strip:** Live circular class-ring portraits (`SetPortraitTexture`), hover tooltips (Provider, Plan/Stop, Waypoint, Sync Status), click-to-inspect.
- **Two Hub Modes:**
  - **Guided Mode:** Reduced clicks, alignment bar, numbered action checklist, single role-aware CTA.
  - **Tactical Chain Board:** Filterable chain rail (`All`, `Catch-Up`, `All Missing`, `Aligned`), horizontal drag/wheel scrollable circular **Chain Bead Timeline**, Party Progress Matrix, numbered pickup coordinates checklist, and catch-up sync actions.
- **Auto-Flipping Inspector Drawer:** Resizable side panel with `Live Map` (read-only `C_Map` tile preview + member mini-portraits), `Member Quests` (filter & 1-click Share / Ask), and `Party Plans`.
- **Keyboard & Forever Controller Support:** `Esc` / `B` closes Drawer before Hub, `LB`/`RB` cycle tabs, `X` toggles Drawer, `A` runs primary sync, adaptive footer hints.
- **Optional Plugins (all toggleable in Options → AddOns → PartySync for Queston):**
  - Queston Plan Bar Sync/Request Button
  - Ambient Co-op Dock
  - Tracker Row Badges (Chain-Gap / Share / Wait)
  - Turn-In Hold-Up Alerts
  - Leader Auto-Sync (off by default)

## Slash Commands

`/ps` or `/partysync`:
- `/ps` or `/ps hub` — Toggle the PartySync Hub
- `/ps sync` — Leader pushes plan + waypoint; Member requests sync
- `/ps plan` / `/ps wp` — Push only plan or waypoint
- `/ps map` / `/ps plans` / `/ps quests` — Open Hub + Inspector Drawer to that tab
- `/ps guided` / `/ps tactical` — Switch Hub mode
- `/ps test` — Run a **solo loopback sync test** through `PartySync1`
- `/ps status` — Print Kernel state, Legacy Guard status, and resolved providers per capability
- `/ps options` — Open Blizzard Settings panel
- `/ps log` / `/ps debug` — Inspect recent diagnostic logs

## Extending with Another Provider

Register any table implementing `IsAvailable()` and one or more capability traits (`plan`, `catchup`, `waypoint`, `chains`, `partyProgress`, `uiHost`) with `ns.ProviderRegistry:Register(provider)`. Higher `priority` wins per capability; unavailable capabilities gracefully fall back.

## Development & CI

```bash
node tools/validate.mjs   # TOC, media, Lua 5.1, layer isolation & .pkgmeta
luacheck .                # Static Lua 5.1 lint
lua5.1 tests/run_tests.lua # Pure-Lua unit test suite
```
