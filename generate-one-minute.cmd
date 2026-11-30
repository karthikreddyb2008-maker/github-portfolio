@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0generate-one-minute.ps1" %*
if errorlevel 1 echo The one-minute render did not complete successfully.
pause
