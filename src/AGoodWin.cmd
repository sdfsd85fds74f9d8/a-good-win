@echo off
setlocal
set "AGW_SCRIPT=%~dp0AGoodWin.ps1"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%AGW_SCRIPT%" %*
set "AGW_CODE=%ERRORLEVEL%"
if "%~1"=="" pause
exit /b %AGW_CODE%
