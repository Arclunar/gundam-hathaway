@echo off
setlocal
set "XI_ROOT=%~dp0.."
set "XI_GODOT=C:\Mini_Program\Godot\4.7.1\Godot_v4.7.1-stable_win64.exe"
if defined GODOT_EXE set "XI_GODOT=%GODOT_EXE%"
if not exist "%XI_GODOT%" (
  echo Godot executable not found: "%XI_GODOT%"
  echo Set GODOT_EXE to your Godot executable and run again.
  pause
  exit /b 1
)
if "%~1"=="" (
  "%XI_GODOT%" --path "%XI_ROOT%" res://scenes/xi_testbed.tscn -- --sortie
) else (
  "%XI_GODOT%" --path "%XI_ROOT%" res://scenes/xi_testbed.tscn %*
)
exit /b %errorlevel%
