# PartySync for Queston Guidelines

## Target & Architecture
- **Target client:** World of Warcraft: Forever (`Interface: 16001`, pinned build `1.60.1.71139`, commit `d9c22e32cb240afb82bb2ecefbb78ef935333f59`).
- **Strict 6-layer separation:**
  `Platform -> Framework -> Net -> Providers -> Services -> UI -> Plugins`
- **Provider isolation:** Core `Services/*` and `UI/*` must **never** access `_G.QuestonForever` directly. All integration goes through `Providers/Registry.lua` capability traits (`plan`, `catchup`, `waypoint`, `chains`, `partyProgress`, `uiHost`).
- **Platform isolation:** All WoW client APIs go through `Platform/Forever16001.lua`. Do **not** use `SetPortraitToTexture` (use `SetPortraitTexture` wrapped in `pcall` with a fallback), do **not** use `SetMinResize` (use `SetResizable` + `SetResizeBounds`), and never short-circuit multi-return Blizzard calls with `and` (e.g., `local _, class = UnitClass and UnitClass(unit)` drops the 2nd return).
- **Solo dormancy:** Subsystems register with `Framework/Kernel.lua` (`OnInit`, `OnWake`, `OnSleep`) and stay completely dormant while solo (no background listeners, timers, or heavy frames allocated until in a party, Hub open, or Loopback Test active).
- **Third-party frame safety:** Always use `HookScript` (never `SetScript`) on Blizzard or QuestonForever frames.

## UI & UX Standards
- All views read colors exclusively from `UI/Tokens.lua` — no hardcoded RGB literals inside `UI/*`.
- Pool and reuse frames/textures via `UI/Kit.lua` — never allocate inside `Refresh()` / `Render()`.
- Keep keyboard and WoW Forever controller parity: `Escape` / `B (PAD2)` closes the Inspector Drawer before the Hub; `LB` / `RB` cycle tabs or filters; visible focus ring and adaptive input hints via `Platform.Gamepad:IsUsingGamepad()`.
- Match the approved Phase 1 UI/UX mock-up (`partysync_ui_mockup.html`).

## Networking & Legacy Safety
- Wire prefix: `PartySync1` (framed via `Net/Framer.lua`, `<= 255` bytes per message, TTL reassembly).
- Legacy `QuestonPartySync` is deactivated via `AddOns.txt` and guarded at runtime by `Kernel`'s Legacy Conflict Guard (`C_AddOns.DisableAddOn("QuestonPartySync")` + reload warning).

## Verification
Before claiming completion on any phase:
1. `node tools/validate.mjs`
2. `node "<wow-addon-development>/scripts/validate-addon.mjs" "<PartySyncDir>" --target forever`
3. `lua5.1 tests/run_tests.lua` (when Lua 5.1 is available locally, and in CI alongside `luacheck .`)
4. Clearly separate static checks, unit tests, simulator checks, and live in-game/controller verification.
