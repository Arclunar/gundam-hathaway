@echo off
setlocal
set "XI_ROOT=%~dp0."
set "XI_GODOT=C:\Mini_Program\Godot\4.7.1\Godot_v4.7.1-stable_win64.exe"
if defined GODOT_EXE set "XI_GODOT=%GODOT_EXE%"
"%XI_GODOT%" --path "%XI_ROOT%" res://scenes/weapon_lab.tscn -- --simulation %*
exit /b %errorlevel%
