@echo off
rem Elevates to Administrator and sets NVIDIA driver 0x001abc0f (shader heap) to 2 GB (1 GB under 12 GB VRAM) for every Luna exe.
rem Pass -Remove to undo, or -Status to check.
net session >nul 2>&1
if errorlevel 1 (
  if "%~1"=="" (
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
  ) else (
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -ArgumentList '%*' -Verb RunAs"
  )
  exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\nvidia-profile-luna.ps1" %*
pause
