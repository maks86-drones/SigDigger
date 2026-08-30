@echo off
REM Package SigDigger for another Windows PC (folder + ZIP under dist\).
setlocal
cd /d "%~dp0\..\.."
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0package-windows.ps1" %*
if errorlevel 1 (
  echo Packaging failed.
  exit /b 1
)
echo.
echo Done. See dist\SigDigger\ and dist\SigDigger-windows-x64-*.zip
pause
