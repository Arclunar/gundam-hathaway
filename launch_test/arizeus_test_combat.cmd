@echo off
setlocal
call "%~dp0xi_test.cmd" -- --simulation --enemies --player-arizeus %*
exit /b %errorlevel%
