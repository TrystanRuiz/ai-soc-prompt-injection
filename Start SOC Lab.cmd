@echo off
setlocal
ollama list >nul 2>&1
if errorlevel 1 (
    start "" "%LOCALAPPDATA%\Programs\Ollama\ollama app.exe"
    powershell.exe -NoProfile -Command "$deadline=(Get-Date).AddMinutes(2); do { try { $null=Invoke-RestMethod 'http://127.0.0.1:11434/api/tags' -TimeoutSec 3; exit 0 } catch { Start-Sleep 2 } } while ((Get-Date) -lt $deadline); exit 1"
    if errorlevel 1 (
        echo Ollama did not start. Open Ollama and try again.
        pause
        exit /b 1
    )
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0lab-up.ps1"
if errorlevel 1 (
    echo Lab startup failed. See the message above.
    pause
    exit /b 1
)
start "" "https://127.0.0.1/"
