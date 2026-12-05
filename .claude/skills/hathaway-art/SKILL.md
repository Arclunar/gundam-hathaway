---
name: hathaway-art
description: Rules for Hathaway cockpit/HUD/console art and film-reference work - status labeling, copyright handling, film timecodes, deliverable format. Use when designing or reviewing UI art, reticles, cockpit visuals, textures or mockups against the movie.
---

# hathaway-art

## Baseline
- Art baseline is film 2《闪光的哈萨维2 喀耳刻的魔女》(user decision 2026-12-04); film 1 is supplementary only.
- Combat reference range in film 2: **1:26:22 – 1:32:19**. The user already captured many frames into `assets/arts/visual/`. Use those first; extract new frames from the mkv only for an element that is still Pending and missing from the existing shots.
- Element index and status: `docs/references/cockpit/README.md`. Spec: `docs/design/panoramic_cockpit_ui_design.md`.
- Observed style: low-saturation grey-blue / pale violet thin lines, dark base, no glow. Avoid neon.

## Labeling (every element)
Verified (legible in a film frame) / Approximation / Original (game-only feature) / Pending (no evidence yet). Never call Approximation or Original a replica. Illegible film text is not invented.

## Copyright
Film frames, the mkv and audio stay local: `assets/arts/visual/` and `work/` are gitignored. Never copy them into committed folders. Committed assets are redrawn originals.

## Ownership and handoff
- 美术师 owns `assets/ui/simulation/`, `assets/vfx/`, `docs/references/cockpit/` and (since 2026-12-05) the visual-layer code: `scripts/ui/{xi_touch_console,cockpit_panorama,cockpit_readouts,third_person_hud,notify_stack,xi_attitude_tapes,hud}.gd`, `scripts/simulation/weapon_hud.gd`, `scripts/world/{fx,missile_ribbon}.gd`, new `tests/test_ui_*.gd`. Other scripts/tests belong to 程序员; ask them for new data fields. `.tscn` shared: notify before editing. Godot lock rule in hathaway-playtest.
- Deliver: SVG source + PNG (1x/2x for the 3840x2160 main screen; console is 1920x1080), `spec.md` with sizes as % of screen height, line widths, hex colors, alpha, per-state animation duration+curve, and the code location each change maps to.
- Touch console states for every control: normal, pressed, selected/active, disabled, rejected; dangerous actions need a confirm state.
- Review against in-game screenshots in `work/xi_testbed/` (see hathaway-playtest), side by side with the film frame.
