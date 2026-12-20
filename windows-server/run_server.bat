@echo off
chcp 65001 >nul
cd /d "%~dp0"
echo === Khoi dong RemoteMouse Windows 11 Server ===
python server.py %*
if errorlevel 1 (
    echo.
    echo [Loi] Server dung bat ngo. Kiem tra Python hoac chay setup_windows.ps1 truoc.
    pause
)
