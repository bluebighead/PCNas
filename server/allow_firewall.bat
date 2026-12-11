@echo off
chcp 65001 >nul
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo [ERROR] Please right-click this file and choose "Run as administrator".
    pause
    exit /b 1
)
netsh advfirewall firewall delete rule name="PC-NAS 8848" >nul 2>&1
netsh advfirewall firewall add rule name="PC-NAS 8848" dir=in action=allow protocol=TCP localport=8848
echo [OK] Inbound TCP port 8848 allowed.
echo If you changed the port in config.json, edit the port number in this file too.
pause
