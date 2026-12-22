@echo off
rem Play the isolated copy made by xi_play_sync.cmd. "xi_play.cmd flight" = no enemies.
setlocal
set "DST=D:\Life_Program\Hathaway_play"
set "XI_GODOT=C:\Mini_Program\Godot\4.7.1\Godot_v4.7.1-stable_win64.exe"
if defined GODOT_EXE set "XI_GODOT=%GODOT_EXE%"
if not exist "%DST%\project.godot" ( echo Run xi_play_sync.cmd first. & pause & exit /b 1 )
set "ARGS=--simulation --enemies"
if /i "%~1"=="flight" set "ARGS=--simulation"
if exist "%DST%\build_id.txt" type "%DST%\build_id.txt"
"%XI_GODOT%" --path "%DST%" res://scenes/xi_testbed.tscn -- %ARGS%
