@echo off
setlocal
call "%~dp0xi_test.cmd" -- --simulation --player-gustav --flight-only %*
exit /b %errorlevel%
