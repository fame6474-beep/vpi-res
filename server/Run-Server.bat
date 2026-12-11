@echo off
title Hotel Varkala Park PMS - Localhost Testing Server
cd /d "%~dp0"

echo =======================================================
echo   Hotel Varkala Park PMS - Localhost Testing Launcher
echo =======================================================
echo Starting Localhost Web Server on http://localhost:5000 ...
echo Database Node: /test_env (Cloud Sandbox - Safe from Prod)
echo.

start "" "http://localhost:5000"
node server.js
pause
