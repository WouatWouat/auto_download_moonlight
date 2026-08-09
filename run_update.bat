@echo off
title Moonlight Nightly Auto-Downloader
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0download_moonlight_nightly.ps1" -CreateShortcut
pause
