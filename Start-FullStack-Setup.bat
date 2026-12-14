@echo off
setlocal EnableExtensions
title Full-Stack Developer Complete Auto-Installer ^& Learning Studio

echo ============================================================================
echo   FULL-STACK DEVELOPER COMPLETE AUTO-INSTALLER ^& LEARNING STUDIO
echo ============================================================================
echo.
echo [1/3] Running Full-Stack Auto-Installer ^& Auto-Setup...
echo       (Log and report will be saved to install_report.txt)
echo.

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\install_all.ps1" %*
set "INSTALL_EXIT=%ERRORLEVEL%"

echo.
echo [2/3] Running Verification ^& Auto-Fix Check...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\verify_and_fix.ps1"

echo.
echo [3/3] Starting Full-Stack Learning Studio...
if exist "%~dp0learning-app\server.js" (
    call "%~dp0Launch-Learning-Studio.bat" --no-pause
) else (
    echo Learning Studio server.js not found.
)

echo.
echo Setup complete! Check "%~dp0install_report.txt" for full details.
if "%~1" NEQ "--no-pause" pause
exit /b %INSTALL_EXIT%
