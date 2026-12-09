@echo off
rem Double-click this to uninstall Forever Claude Overlay (a small window asks first).
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0Uninstall.ps1" %*
