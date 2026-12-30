@echo off
setlocal
set "ur02Compiler=%~1"
if not defined ur02Compiler if exist "%ProgramFiles(x86)%\Inno Setup 6\ISCC.exe" set "ur02Compiler=%ProgramFiles(x86)%\Inno Setup 6\ISCC.exe"
if not defined ur02Compiler if exist "%ProgramFiles%\Inno Setup 6\ISCC.exe" set "ur02Compiler=%ProgramFiles%\Inno Setup 6\ISCC.exe"
if not defined ur02Compiler if exist "%LocalAppData%\Programs\Inno Setup 6\ISCC.exe" set "ur02Compiler=%LocalAppData%\Programs\Inno Setup 6\ISCC.exe"
if not defined ur02Compiler set "ur02Compiler=ISCC.exe"
"%ur02Compiler%" "%~dp0installer\UR02.iss"
exit /b %errorlevel%
