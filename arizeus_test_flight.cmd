@echo off
setlocal
call "%~dp0xi_test.cmd" -- --simulation --player-arizeus --flight-only %*
exit /b %errorlevel%
