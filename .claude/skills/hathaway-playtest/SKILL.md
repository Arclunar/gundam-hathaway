---
name: hathaway-playtest
description: Run Hathaway's Godot tests, smoke runs and screenshots for the single-XI testbed (Simulation flight/aim/weapons/enemies). Use after changing scripts/simulation, scripts/testbed, weapon/aim/HUD code, or when asked to verify, smoke-test or capture screenshots.
---

# hathaway-playtest

Godot 4.7.1. Console exe (use this for tests, it prints to stdout):
`C:\Mini_Program\Godot\4.7.1\Godot_v4.7.1-stable_win64_console.exe` (override: `GODOT_EXE`). Project: `D:\Life_Program\Hathaway`.

## Rules
1. 程序员 and 美术师 may run Godot, one process at a time (shared `.godot` cache). Before running, create `work/godot.lock` containing your role + time; delete it when done. If it exists, wait.
2. Prefer `--headless`. Windowed runs pop a game window on the user's screen: at most one windowed round per stage, announce it in the delivery, never rerun to "make it pass".
3. Run only the tests related to the change. No full-suite runs unless the architect asks (stage S7).
4. Never send OS-level input (PowerShell mouse_event/SendInput, window focus tricks) — it can hit the user's own running game. Inject input only inside Godot (Input.parse_input_event / viewport.push_input) in a process you launched, and only kill processes whose PID you started.
5. Never read, write or run `D:\Life_Program\Hathaway_play` — it is the user's isolated playtest copy (synced by `xi_play_sync.cmd`, own .godot and user dir).
6. Report PASS/FAIL/NOT RUN with the real command and counts. A failure is reported, not retried away.

## Headless unit tests
```
G=C:/Mini_Program/Godot/4.7.1/Godot_v4.7.1-stable_win64_console.exe
"$G" --path D:/Life_Program/Hathaway --headless --script res://tests/test_simulation_flight.gd
"$G" --path D:/Life_Program/Hathaway --headless --script res://tests/test_simulation_aim.gd
"$G" --path D:/Life_Program/Hathaway --headless --script res://tests/test_simulation_weapons.gd
```

## Scene smoke runs (args after `--`)
| What | Scene + args | Window? |
|---|---|---|
| Classic testbed | `res://scenes/xi_testbed.tscn -- --smoke --no-capture` | windowed |
| Simulation flight | `res://scenes/xi_testbed.tscn -- --simulation --smoke --no-capture` | windowed |
| Weapon Lab | `res://scenes/weapon_lab.tscn -- --simulation --weapon-smoke --no-capture` | windowed |
| Enemies (2 Gustav, XI invincible) | `res://scenes/xi_testbed.tscn -- --simulation --enemies --enemy-smoke --no-capture` | headless OK |
| Animation family (H/cruise/strafe/climb/boost) | `res://scenes/xi_testbed.tscn -- --simulation --anim-smoke --no-capture` | headless OK (windowed for `anim_*.png`) |

Smoke modes set `require_window_focus=false`, so results do not depend on OS focus. Always add `--no-capture` to automated runs (R-NC, user: test windows must not grab the mouse); `Settings.automated` also treats `*-smoke`, `*-probe`, `--demo`, `--beam-shape`, `--calibrate` and `--script` runs as automated: no mouse capture, window takes no focus.

## Screenshots and logs
Smoke runs save PNG/logs under `work/xi_testbed/` (gitignored), e.g. `flight_01_cockpit.png`, `weapon_01_ads_dual_reticles.png`. In-game F8 also saves there. Put the PNG paths in every delivery that changes anything visible (HUD, camera, cockpit, reticles), so the architect/美术师 can review without the user hand-testing. Check text overlap and clipping in the image yourself before delivering.

## User-facing launchers (repo root)
Launchers live in `launch_test/` (moved 12-20; immersive battlefield: `launch_immersive/immersive_combat.cmd`). `xi_test.cmd` (Classic), `xi_test_flight.cmd` (Simulation), `xi_test_weapon.cmd` (Weapon Lab), `xi_test_combat.cmd` (2 Gustav). Keys: F1 view, F6 mode, F7 reset, F8 screenshot, F9 dual screen, F10 quit, Esc pause. Simulation keys are in `tools/xi_test_README.md`.
