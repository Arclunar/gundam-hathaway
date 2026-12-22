@echo off
rem F12: re-record the scripted combat demo with Godot Movie Maker (AVI/MJPEG + audio, 1920x1080 @ 60 fps).
rem Usage: xi_demo_record.cmd [output.avi]   default: work\demo\demo_latest.avi
setlocal
set "XI_ROOT=%~dp0.."
set "XI_GODOT=C:\Mini_Program\Godot\4.7.1\Godot_v4.7.1-stable_win64_console.exe"
if defined GODOT_EXE set "XI_GODOT=%GODOT_EXE%"
set "XI_OUT=%~1"
if "%XI_OUT%"=="" set "XI_OUT=%XI_ROOT%\work\demo\demo_latest.avi"
if not exist "%XI_ROOT%\work\demo" mkdir "%XI_ROOT%\work\demo"
if exist "%XI_ROOT%\work\godot.lock" (
  echo work\godot.lock exists - another Godot run is active. Try again later.
  exit /b 1
)
echo demo_record %date% %time%> "%XI_ROOT%\work\godot.lock"
"%XI_GODOT%" --path "%XI_ROOT%" --write-movie "%XI_OUT%" --fixed-fps 60 --resolution 1920x1080 res://scenes/xi_testbed.tscn -- --simulation --enemies --demo --no-capture
set "XI_RC=%errorlevel%"
del "%XI_ROOT%\work\godot.lock"
echo Recorded: %XI_OUT%
exit /b %XI_RC%
