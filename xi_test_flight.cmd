@echo off
setlocal
call "%~dp0xi_test.cmd" -- --simulation %*
exit /b %errorlevel%
