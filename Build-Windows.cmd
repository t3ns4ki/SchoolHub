@echo off
powershell -NoProfile -File "%~dp0scripts\build-windows.ps1"
if errorlevel 1 (echo Build failed. See the error above. & pause & exit /b 1)
pause
