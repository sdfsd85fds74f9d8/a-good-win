@echo off
chcp 65001 >nul
setlocal
title A Good Win
cd /d "%~dp0"
set "EXE=%~dp0dist\AGoodWin.exe"
if not exist "%EXE%" (
  echo [A Good Win] 首次使用：正在用系统自带 csc.exe 编译 AGoodWin.exe ...
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\launcher\build.ps1"
  if errorlevel 1 (
    echo [A Good Win] 编译失败。
    pause
    exit /b 1
  )
)
if not exist "%EXE%" (
  echo [A Good Win] 未找到 AGoodWin.exe。
  pause
  exit /b 1
)
echo [A Good Win] 启动 AGoodWin.exe（会请求管理员权限，UAC 选「是」）...
start "" "%EXE%" %*
exit /b 0
