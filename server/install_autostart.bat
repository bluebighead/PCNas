@echo off
chcp 65001 >nul
cd /d %~dp0
for /f "delims=" %%i in ('where pythonw 2^>nul') do (
    set "PYW=%%i"
    goto :found
)
echo [ERROR] pythonw.exe not found. Please install Python 3.10+ first.
pause
exit /b 1

:found
schtasks /Create /TN "PC-NAS" /TR "\"%PYW%\" \"%~dp0tray.py\"" /SC ONLOGON /F
echo [OK] PC-NAS will start automatically (tray mode) after you log in.
echo To remove it, run uninstall_autostart.bat
pause
