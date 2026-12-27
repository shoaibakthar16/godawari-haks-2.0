@echo off
title VeriCall Launcher
echo Starting VeriCall AI Backend on http://127.0.0.1:8000 ...
start "VeriCall Backend" /min cmd /c "cd /d \"%~dp0vericall_backend\" && python -m uvicorn app.main:app --host 127.0.0.1 --port 8000"

echo Starting VeriCall Background Live Call Monitor ...
start "VeriCall Live Monitor" /min cmd /c "cd /d \"%~dp0vericall_backend\" && python live_monitor.py"

if exist "%~dp0vericall_app\build\windows\x64\runner\Release\vericall_app.exe" (
    echo Launching VeriCall Windows Desktop App ...
    start "" "%~dp0vericall_app\build\windows\x64\runner\Release\vericall_app.exe"
) else (
    echo Windows .exe not built yet. Opening VeriCall Web preview ...
    start "VeriCall Web" /min cmd /c "cd /d \"%~dp0vericall_app\build\web\" && python -m http.server 8080 --bind 127.0.0.1"
    timeout /t 2 >nul
    start "" "http://127.0.0.1:8080"
)
