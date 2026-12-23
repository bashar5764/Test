@echo off
title Arch Linux ARM for Xiaomi Poco F1 (beryllium) - Guided Installer
echo Starting Arch Linux ARM Guided Installer for Xiaomi Poco F1...
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0installer\install.ps1" %*
echo.
pause
