@echo off
chcp 65001 >nul
title Xiaomi Book S 12.4 双系统安装器
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo 正在请求管理员权限...
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0A51-DualBoot-Installer.ps1"
if %errorlevel% neq 0 pause
