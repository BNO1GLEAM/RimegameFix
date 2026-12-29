@echo off
chcp 65001 >nul
setlocal
set "PS1=%~dp0replace-weasel.ps1"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%PS1%" -Mode Original
set "RC=%ERRORLEVEL%"
echo.
echo Press any key to close...
pause >nul
exit /b %RC%
