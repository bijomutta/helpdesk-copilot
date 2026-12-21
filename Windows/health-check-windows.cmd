@echo off
REM health-check-windows.cmd - double-click launcher for health-check-windows.ps1
REM Runs the check with this one-time permission (Bypass) so Windows does not
REM block the script, opens the report, and keeps the window open to read.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0health-check-windows.ps1" -Open %*
set RC=%ERRORLEVEL%
echo.
pause
exit /b %RC%
