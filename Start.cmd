@echo off
rem Double-click me. Asks for administrator rights, then runs the builder next to this file.
net session >nul 2>&1
if errorlevel 1 (
  set "SELF=%~f0"
  powershell -NoProfile -Command "Start-Process -FilePath $env:SELF -Verb RunAs"
  exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Build-Surface3Usb.ps1"
pause
