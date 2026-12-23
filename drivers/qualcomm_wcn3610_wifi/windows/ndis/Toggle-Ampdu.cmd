@echo off
setlocal EnableExtensions EnableDelayedExpansion
title Toggle J250F WCN3610 Wi-Fi RX A-MPDU (EnableAmpdu)

whoami /groups | find "S-1-16-12288" >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Run as Administrator. Right-click Toggle-Ampdu.cmd -^> "Run as administrator".
    pause
    exit /b 1
)

set "KEY=HKLM\SYSTEM\CurrentControlSet\Services\J250fWifi\Parameters"
set "CUR=0"

for /f "tokens=3" %%A in ('reg.exe query "%KEY%" /v EnableAmpdu 2^>nul ^| find /i "EnableAmpdu"') do (
    set "RAW=%%A"
    if /i "!RAW!"=="0x1" set "CUR=1"
    if "!RAW!"=="1" set "CUR=1"
)

if "!CUR!"=="1" (
    set "NEXT=0"
    set "LABEL=OFF (0)"
) else (
    set "NEXT=1"
    set "LABEL=ON (1)"
)

echo Current EnableAmpdu: !CUR!  --^>  Setting EnableAmpdu to !LABEL!
reg.exe add "%KEY%" /v EnableAmpdu /t REG_DWORD /d !NEXT! /f
if errorlevel 1 (
    echo [ERROR] Failed to update EnableAmpdu in registry.
    pause
    exit /b 1
)

echo.
echo [OK] EnableAmpdu is now !LABEL!.
echo Restart Windows RT 8.1 once for the new setting to take effect.
pause
exit /b 0
