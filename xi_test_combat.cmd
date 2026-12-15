@echo off
setlocal
if "%~1"=="" (
  call "%~dp0xi_test.cmd"
) else (
  call "%~dp0xi_test.cmd" -- --simulation --enemies %*
)
exit /b %errorlevel%
