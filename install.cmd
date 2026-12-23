@echo off
chcp 65001 >nul
setlocal
title A Good Win
cd /d "%~dp0"
set "B64=%~dp0dist\AGoodWin.exe.b64"
set "EXE=%TEMP%\AGoodWin.exe"
if not exist "%B64%" (
  echo [A Good Win] 找不到 dist\AGoodWin.exe.b64
  pause
  exit /b 1
)
echo [A Good Win] 正在生成 AGoodWin.exe ...
certutil -f -decode "%B64%" "%EXE%" >nul
if errorlevel 1 (
  echo [A Good Win] 解码失败
  pause
  exit /b 1
)
echo [A Good Win] 启动 AGoodWin.exe（会请求管理员权限，UAC 选「是」）...
start "" "%EXE%" %*
exit /b 0
