@echo off
chcp 65001 >nul
schtasks /Delete /TN "PC-NAS" /F
echo [OK] PC-NAS autostart removed.
pause
