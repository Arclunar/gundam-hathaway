@echo off
setlocal
call "%~dp0xi_test.cmd" -- --simulation --enemies --penelope %*
exit /b %errorlevel%
