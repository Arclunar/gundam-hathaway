@echo off
setlocal
if not defined GODOT_EXE set "GODOT_EXE=C:\Mini_Program\Godot\4.7.1\Godot_v4.7.1-stable_win64.exe"
"%GODOT_EXE%" --path "%~dp0.." res://tools/explosion_lab.tscn %*
exit /b %errorlevel%
