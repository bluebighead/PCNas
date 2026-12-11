@echo off
chcp 65001 >nul
cd /d %~dp0
echo ============================================
echo   Starting PC-NAS server ...
echo   If dependencies are missing, run first:
echo     python -m pip install -r requirements.txt
echo ============================================
python run.py
pause
