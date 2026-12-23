@echo off
setlocal
rem M01 / F01 / CMD
set SUIT=%~1
if "%SUIT%"=="" set SUIT=F01
call "%~dp0xi_test.cmd" -- --simulation --player-messer %SUIT% --flight-only
exit /b %errorlevel%
