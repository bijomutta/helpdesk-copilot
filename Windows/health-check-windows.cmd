@echo off
REM health-check-windows.cmd
REM Double-click this file to run the Windows health check.
REM "-ExecutionPolicy Bypass" lets the script run this one time without
REM changing any Windows settings.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0health-check-windows.ps1"
REM Keep the window open so the results can be read.
pause
