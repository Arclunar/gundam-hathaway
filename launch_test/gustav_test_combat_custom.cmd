@echo off
setlocal
chcp 65001 >nul
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\tools\xi_test_combat_custom.ps1" -GustavPlayer %*
exit /b %errorlevel%
