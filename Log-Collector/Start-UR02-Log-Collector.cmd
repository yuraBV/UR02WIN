@echo off
setlocal
set "ur02Script=%~dp0UR02-Log-Collector.ahk"
for %%P in ("%ProgramW6432%" "%ProgramFiles%" "%LocalAppData%\Programs") do (
    if exist "%%~P\AutoHotkey\v2\AutoHotkey64.exe" (
        start "" "%%~P\AutoHotkey\v2\AutoHotkey64.exe" "%ur02Script%"
        exit /b 0
    )
    if exist "%%~P\AutoHotkey\v2\AutoHotkey32.exe" (
        start "" "%%~P\AutoHotkey\v2\AutoHotkey32.exe" "%ur02Script%"
        exit /b 0
    )
)
for /f "tokens=2,*" %%A in ('reg query "HKLM\SOFTWARE\AutoHotkey" /v InstallDir 2^>nul') do (
    for %%E in (AutoHotkey64.exe AutoHotkey32.exe) do (
        if exist "%%B\v2\%%E" (
            start "" "%%B\v2\%%E" "%ur02Script%"
            exit /b 0
        )
    )
)
echo AutoHotkey v2 was not found. Install UR02WIN, or open UR02-Log-Collector.ahk with AutoHotkey v2.
pause
exit /b 1
