@echo off
rem VR version of immersive_city.cmd (Pico 4 Ultra: start PICO Connect streaming and SteamVR first).
rem Keyboard and mouse fly as before; click the game window once so it has the keyboard. Home = recentre the view.
call "%~dp0..\launch_test\xi_test.cmd" --xr-mode on -- --sortie --immersive --immersive-city --vr --vr-log %*
exit /b %errorlevel%
