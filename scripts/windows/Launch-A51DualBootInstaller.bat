@echo off
title Xiaomi Book S 12.4 Dual-Boot Installer
net session >nul 2>&1
if %errorlevel% neq 0 (
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0A51-DualBoot-Installer.ps1"
if %errorlevel% neq 0 pause
