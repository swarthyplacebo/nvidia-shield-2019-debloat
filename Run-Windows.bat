@echo off
rem Double-click me. Runs the guided Shield debloat for this one session only (no system settings are changed).
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0shield-debloat.ps1" %*
echo.
pause
