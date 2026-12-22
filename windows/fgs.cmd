@echo off
setlocal
set "SCRIPT_DIR=%~dp0"
where pwsh >nul 2>nul
if %errorlevel%==0 (
  pwsh -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%fgs.ps1" %*
  exit /b %errorlevel%
)
where powershell >nul 2>nul
if %errorlevel%==0 (
  powershell -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%fgs.ps1" %*
  exit /b %errorlevel%
)
echo PowerShell is required to run the native Windows bootstrap.
echo Install PowerShell 7 (pwsh) from https://aka.ms/powershell or use Windows PowerShell 5.1.
exit /b 1
