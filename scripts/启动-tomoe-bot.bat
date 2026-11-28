@echo off
chcp 65001 >nul
setlocal EnableDelayedExpansion

set "BOT_DIR=%~dp0"
if "%BOT_DIR:~-1%"=="\" set "BOT_DIR=%BOT_DIR:~0,-1%"
set "TOMOE_BOT_HOME=%BOT_DIR%"
if "%TOMOE_PORT%"=="" set "TOMOE_PORT=22271"

if not defined TOMOE_AI_HOME (
    if exist "%BOT_DIR%\..\engine\data\installed_version.json" (
        for %%I in ("%BOT_DIR%\..\engine") do set "TOMOE_AI_HOME=%%~fI"
    ) else if exist "%BOT_DIR%\..\tomoe-ai\run_server.py" (
        for %%I in ("%BOT_DIR%\..\tomoe-ai") do set "TOMOE_AI_HOME=%%~fI"
    ) else if exist "F:\tomoe-ai\run_server.py" (
        set "TOMOE_AI_HOME=F:\tomoe-ai"
    )
)

echo [tomoe-bot 0.7.1+29] Bot Dir : %TOMOE_BOT_HOME%
echo [tomoe-bot 0.7.1+29] Port    : %TOMOE_PORT%
if defined TOMOE_AI_HOME (
    echo [tomoe-bot 0.7.1+29] AI Dir  : %TOMOE_AI_HOME%
) else (
    echo [tomoe-bot 0.7.1+29] AI Dir  : not detected ^(set TOMOE_AI_HOME if needed^)
)

:: Check control service :%TOMOE_PORT% (includes local ONNX PP-OCRv6 + OpenCV + contribution/update; no OAS 22268)
powershell -NoProfile -Command "try { $r = Invoke-WebRequest -UseBasicParsing -TimeoutSec 2 'http://127.0.0.1:%TOMOE_PORT%/tomoe-ai/health'; if ($r.StatusCode -eq 200) { exit 0 } else { exit 1 } } catch { exit 1 }"
if errorlevel 1 (
    if defined TOMOE_AI_HOME (
        if exist "%TOMOE_AI_HOME%\start.ps1" (
            echo [tomoe-bot] Starting tomoe-ai control service :%TOMOE_PORT% ...
            powershell -NoProfile -ExecutionPolicy Bypass -File "%TOMOE_AI_HOME%\start.ps1"
        ) else if exist "%TOMOE_AI_HOME%\..\start_all.ps1" (
            echo [tomoe-bot] Starting unified release control service :%TOMOE_PORT% ...
            powershell -NoProfile -ExecutionPolicy Bypass -File "%TOMOE_AI_HOME%\..\start_all.ps1" -Port %TOMOE_PORT% -NoBot
        )
    )
) else (
    echo [tomoe-bot] Control service :%TOMOE_PORT% is already online.
)

:: Check chat gateway :22300
powershell -NoProfile -Command "try { $r = Invoke-WebRequest -UseBasicParsing -TimeoutSec 2 'http://127.0.0.1:22300/health'; if ($r.StatusCode -eq 200) { exit 0 } else { exit 1 } } catch { exit 1 }"
if errorlevel 1 (
    if defined TOMOE_AI_HOME (
        set "PYW="
        if exist "%TOMOE_AI_HOME%\runtime\python\pythonw.exe" set "PYW=%TOMOE_AI_HOME%\runtime\python\pythonw.exe"
        if not defined PYW if exist "%TOMOE_AI_HOME%\.stackvenv-313\Scripts\pythonw.exe" set "PYW=%TOMOE_AI_HOME%\.stackvenv-313\Scripts\pythonw.exe"
        if defined PYW if exist "%BOT_DIR%\start_model.py" (
            echo [tomoe-bot] Starting chat gateway :22300 ...
            start "" /D "%TOMOE_AI_HOME%" "!PYW!" -E -s -u "%BOT_DIR%\start_model.py"
        )
    )
) else (
    echo [tomoe-bot] Chat gateway :22300 is already online.
)

echo [tomoe-bot] Launching tomoe-bot.exe ^(UI only, will NOT auto-run game tasks^)...
start "" /D "%BOT_DIR%" "%BOT_DIR%\tomoe-bot.exe"
endlocal
exit /b 0
