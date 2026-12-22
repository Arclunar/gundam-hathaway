@echo off
rem 12-20: immersive battlefield - same sortie menu and combat as launch_test\hathaway_sim.cmd (Xi / Penelope /
rem Gustav, enemies, map, rules), plus interactive environment: cloud cover breaks locks, Minovsky density,
rem thunderstorm, sea steam / splashes / burning wrecks, Federation flotilla (searchlights, AA, star shells),
rem fishing boats and a resupply point. Best on the Pacific night map. No radio, no mission script.
call "%~dp0..\launch_test\xi_test.cmd" -- --sortie --immersive %*
exit /b %errorlevel%
