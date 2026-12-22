@echo off
rem 12-22: immersive story mode in a coastal city at night - the same sortie menu (pick the Xi), then: a big
rem destructible seaside city (port, beach, CBD, old town, TV tower hill), land / stand on streets and roofs
rem (roofs give way). The story brings the enemies (squads of 6 Gustavs, sometimes a Penelope): they hold districts,
rem patrol or attack, so the menu offers no enemy or map choice; narration changes with where you fly and what you shoot down..
call "%~dp0..\launch_test\xi_test.cmd" -- --sortie --immersive --immersive-city %*
exit /b %errorlevel%
