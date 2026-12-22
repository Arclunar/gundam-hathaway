@echo off
rem 12-20: unified game entry - sortie menu picks the player suit (Xi / Penelope / Gustav / Arizeus),
rem enemies, map, difficulty, test mode and recording. Same project, same xi_testbed scene.
call "%~dp0xi_test.cmd"
exit /b %errorlevel%
