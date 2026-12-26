@echo off
setlocal DisableDelayedExpansion
if not exist "%~dp0runtime\dotnet.exe" goto incomplete
if not exist "%~dp0Village.dll" goto incomplete
if not exist "%~dp0Village.runtimeconfig.json" goto incomplete
set "mode=menu"
if /i "%~1"=="check" set "mode=check"
"%~dp0runtime\dotnet.exe" "%~dp0Village.dll" %mode%
set "result=%errorlevel%"
if not "%result%"=="0" if "%mode%"=="menu" pause
exit /b %result%

:incomplete
echo Missing launcher files. Extract the full Village ZIP into a new folder.
if /i not "%~1"=="check" pause
exit /b 1
