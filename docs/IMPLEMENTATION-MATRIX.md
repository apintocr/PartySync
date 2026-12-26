# PartySync for Queston — Implementation Matrix

| Phase | Scope / `REQ-` IDs | Key Files | Unit Tests | Static Check | In-Game / Controller | Status |
|---|---|---|---|---|---|---|
| **Phase 0** | Workspace scaffold, TGA copy, legacy `QuestonPartySync` disabled in `AddOns.txt`, governance docs | `AGENTS.md`, `.luacheckrc`, `docs/*`, `Media/*.tga` | N/A | Passed | Pending `/reload` | **Done** |
| **Phase 1** | Interactive UI/UX mock-up approval gate (`REQ-10`, `REQ-13`) | `partysync_ui_mockup.html` (artifact) | N/A | Approved by user | N/A (Mock-Up) | **Done** |
| **Phase 2** | Platform layer, Micro-Framework, Legacy Guard, Net engine, Locales (`REQ-01`..`REQ-04`, `REQ-12`) | `Platform/Forever16001.lua`, `Framework/*`, `Net/*`, `Locales/enUS.lua` | Pending CI | Passed | Pending `/reload` | **Implemented** |
| **Phase 3** | Provider Registry, `NativeFallback`, modular QuestonForever SDK (`REQ-05`) | `Providers/Registry.lua`, `Providers/NativeFallback.lua`, `Providers/Queston/*` | Pending CI | Passed | Pending `/reload` | **Implemented** |
| **Phase 4** | Core co-op services (`REQ-06`..`REQ-09`) | `Services/*.lua` | Pending CI | Passed | Pending `/reload` | **Implemented** |
| **Phase 5** | UI Kit, HubView, InspectorDrawer, Minimap, Settings, Slash, TOC (`REQ-10`..`REQ-13`) | `UI/*.lua`, `Bootstrap.lua`, `PartySync.toc`, `Bindings.xml` | N/A | Passed | Pending `/reload` & gamepad test | **Implemented** |
| **Phase 6** | Optional feature plugins (`REQ-14`) | `Plugins/*.lua` | N/A | Passed | Pending `/reload` | **Implemented** |

## Verification Separation Policy
- **Design review:** Phase 1 HTML mock-up approved by user.
- **Static checks:** `node tools/validate.mjs` (36 Lua, 38 refs, 7 TGA — 0 errors) and `validate-addon.mjs --target forever` (1 TOC, 37 refs, 7 TGA — 0 errors).
- **Unit tests & lint:** `luacheck .` and `lua5.1 tests/run_tests.lua` executed via GitHub Actions CI (`apintocr/PartySync`).
- **In-game & Controller validation:** Real WoW: Forever (`16001`) `/reload`, `/ps test` loopback, live party sync, resize persistence, and gamepad testing are **not run** yet and await user testing in-game.
