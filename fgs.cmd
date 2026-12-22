@echo off
setlocal
set "SCRIPT_DIR=%~dp0"
call "%SCRIPT_DIR%windows\fgs.cmd" %*
exit /b %errorlevel%
