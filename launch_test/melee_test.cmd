@echo off
setlocal
rem MEL-001 melee test ground. Usage: melee_test.cmd [foe] [player]   suits: XI PENELOPE GUSTAV MESSER (keys 6 / 7 switch in game)
if not defined GODOT_EXE set "GODOT_EXE=C:\Mini_Program\Godot\4.7.1\Godot_v4.7.1-stable_win64.exe"
set "FOE=%~1"
if "%FOE%"=="" set "FOE=PENELOPE"
set "MINE="
if /i "%~2"=="PENELOPE" set "MINE=--penelope"
if /i "%~2"=="GUSTAV" set "MINE=--player-gustav"
if /i "%~2"=="MESSER" set "MINE=--player-messer F01"
"%GODOT_EXE%" --path "%~dp0.." res://scenes/melee_lab.tscn -- --simulation --enemies --test-mode NORMAL --map PACIFIC --player-pedal OFF --melee-foe %FOE% %MINE%
exit /b %errorlevel%
