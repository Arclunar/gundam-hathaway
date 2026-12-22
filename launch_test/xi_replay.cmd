@echo off
setlocal
chcp 65001 >nul
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\tools\xi_replay.ps1" %*
exit /b %errorlevel%
