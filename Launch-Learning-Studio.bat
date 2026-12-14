@echo off
setlocal EnableExtensions
title Full-Stack Learning Studio

cd /d "%~dp0learning-app"

if not exist "node_modules\express" (
    echo Installing Learning Studio dependencies...
    call npm.cmd install --no-audit --no-fund
)

echo Starting Full-Stack Learning Studio on http://localhost:4545 ...
start "" "http://localhost:4545"
start "Full-Stack Learning Studio Server" cmd /k "node server.js"

if "%~1" NEQ "--no-pause" timeout /t 2 >nul
