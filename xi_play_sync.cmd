@echo off
rem Sync an isolated playtest copy (D:\Life_Program\Hathaway_play) from this working tree.
rem The copy has its own .godot import cache and its own user:// data, so playing it never
rem touches the cache or settings the agents use for tests. Re-run any time to pick up updates.
setlocal
set "SRC=%~dp0."
set "DST=D:\Life_Program\Hathaway_play"
set "XI_GODOT=C:\Mini_Program\Godot\4.7.1\Godot_v4.7.1-stable_win64_console.exe"
if defined GODOT_CONSOLE_EXE set "XI_GODOT=%GODOT_CONSOLE_EXE%"

if exist "%SRC%\work\godot.lock" (
  echo An agent is running Godot right now ^(work\godot.lock^). Code may be mid-change; try again later.
  type "%SRC%\work\godot.lock"
  pause
  exit /b 1
)

echo [1/4] Copying project files ...
robocopy "%SRC%" "%DST%" /MIR /R:1 /W:1 /NFL /NDL /NJH /NP ^
  /XD "%SRC%\.git" "%SRC%\.godot" "%SRC%\.claude" "%SRC%\work" "%SRC%\docs" "%SRC%\tests" "%SRC%\assets\arts\visual" ^
  /XF xi_play_sync.cmd xi_play.cmd >nul
if errorlevel 8 ( echo Copy failed. & pause & exit /b 1 )

if not exist "%DST%\.godot" (
  echo [2/4] First sync: seeding the import cache ^(about 2 GB, once^) ...
  robocopy "%SRC%\.godot" "%DST%\.godot" /E /R:1 /W:1 /NFL /NDL /NJH /NP >nul
  if errorlevel 8 ( echo Cache copy failed. & pause & exit /b 1 )
) else (
  echo [2/4] Import cache already present.
)

echo [3/4] Writing version and separate user data dir ...
for /f %%i in ('git -C "%SRC%" rev-parse --short HEAD 2^>nul') do set "REV=%%i"
git -C "%SRC%" diff --quiet HEAD -- 2>nul || set "REV=%REV%*"
> "%DST%\build_id.txt" echo %REV% synced %DATE% %TIME:~0,5%
> "%DST%\override.cfg" (
  echo [application]
  echo config/use_custom_user_dir=true
  echo config/custom_user_dir_name="Hathaway_play"
)

echo [4/4] Importing changed assets in the copy ^(its own cache^) ...
"%XI_GODOT%" --path "%DST%" --headless --import >"%DST%\import_log.txt" 2>&1
echo Done. Version: %REV%. Start with xi_play.cmd ^(or: xi_play.cmd flight^).
pause
