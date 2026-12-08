@echo off
setlocal
rem E10: weapon testing uses the full testbed (same as xi_test_combat) (the standalone lab scene is for automated tests only).
call "%~dp0xi_test.cmd" -- --simulation --enemies %*
exit /b %errorlevel%
