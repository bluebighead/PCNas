@echo off
chcp 65001 >nul
cd /d %~dp0
echo Installing PyInstaller ...
python -m pip install pyinstaller
echo.
echo Building dist\PC-NAS.exe (tray mode, no console window) ...
python -m PyInstaller --noconfirm --clean --onefile --noconsole --name PC-NAS ^
  --collect-all zeroconf ^
  --collect-all segno ^
  --collect-all pystray ^
  --hidden-import uvicorn.logging ^
  --hidden-import uvicorn.loops.auto ^
  --hidden-import uvicorn.protocols.http.auto ^
  --hidden-import uvicorn.protocols.websockets.auto ^
  --hidden-import uvicorn.lifespan.on ^
  tray.py
echo.
if exist dist\PC-NAS.exe (
    echo [OK] Built: %~dp0dist\PC-NAS.exe
    echo Put config.json next to the exe if you want a custom PIN/port.
) else (
    echo [ERROR] Build failed, check the output above.
)
pause
