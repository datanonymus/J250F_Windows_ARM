@echo off
setlocal EnableExtensions EnableDelayedExpansion
title Galaxy J2 Pro (SM-J250F) WCN3610 Wi-Fi v1.0.0.256 Installer

if /i "%~1"=="/dry-run" goto :DryRun

:: ---------------------------------------------------------------------------
:: Pure cmd.exe installer for Windows RT 8.1 ARM32 (NT 6.3 / NDIS 6.40)
:: Zero PowerShell usage (safe under Windows RT 8.1 Constrained Language Mode)
:: ---------------------------------------------------------------------------

whoami /groups | find "S-1-16-12288" >nul 2>&1
if errorlevel 1 (
    echo [ERROR] This installer must run as Administrator.
    echo Right-click Install-WiFi-256.cmd and select "Run as administrator".
    pause
    exit /b 1
)

set "HERE=%~dp0"
set "INF_FILE=%HERE%J250fWifi.inf"
set "SYS_FILE=%HERE%J250fWifi.sys"
set "CAT_FILE=%HERE%J250fWifi.cat"
set "CER_FILE=%HERE%J250FWoATestSign.cer"
set "LOG_DIR=C:\J250FSetup"
set "LOG_FILE=%LOG_DIR%\wifi_install_256.log"
set "CLS_GUID={4d36e972-e325-11ce-bfc1-08002be10318}"
set "MAC_SALT=0"

echo [1/6] Checking package files in "%HERE%"...
for %%F in ("%INF_FILE%" "%SYS_FILE%" "%CAT_FILE%" "%CER_FILE%") do (
    if not exist "%%~F" (
        echo [ERROR] Missing required file: %%~F
        pause
        exit /b 1
    )
)

if not exist "%LOG_DIR%" mkdir "%LOG_DIR%" >nul 2>&1
> "%LOG_FILE%" echo ================================================================
>> "%LOG_FILE%" echo  J250F WCN3610 Wi-Fi v1.0.0.256 Install Log (%DATE% %TIME%)
>> "%LOG_FILE%" echo ================================================================

echo [2/6] Trusting public test-signing certificate (Root + TrustedPublisher)...
certutil.exe -addstore -f "Root" "%CER_FILE%" >> "%LOG_FILE%" 2>&1
if errorlevel 1 (
    echo [ERROR] certutil failed importing certificate into Root store.
    echo Check "%LOG_FILE%".
    pause
    exit /b 2
)
certutil.exe -addstore -f "TrustedPublisher" "%CER_FILE%" >> "%LOG_FILE%" 2>&1
if errorlevel 1 (
    echo [ERROR] certutil failed importing certificate into TrustedPublisher store.
    echo Check "%LOG_FILE%".
    pause
    exit /b 2
)
echo     [OK] Certificate installed to Root and TrustedPublisher.

echo [3/6] Checking ACPI\HNBW0001 device presence...
reg.exe query "HKLM\SYSTEM\CurrentControlSet\Enum\ACPI\HNBW0001" >nul 2>&1
if errorlevel 1 (
    echo [ERROR] ACPI\HNBW0001 was not found in the device tree.
    echo Stage all 4 verified J250F-WCNSS-*.bin files ^(ending with J250F-WCNSS-LIVE.bin^)
    echo on the FAT32 ESP ^(mmcblk0p46^), cold-boot Windows RT 8.1, then run this script again.
    >> "%LOG_FILE%" echo [ERROR] ACPI\HNBW0001 absent.
    pause
    exit /b 3
)
echo     [OK] ACPI\HNBW0001 is present.

echo [4/6] Staging and installing J250fWifi.inf via pnputil...
>> "%LOG_FILE%" echo === pnputil -i -a ===
pnputil.exe -i -a "%INF_FILE%" >> "%LOG_FILE%" 2>&1
set "PNP_RC=%errorlevel%"
>> "%LOG_FILE%" echo pnputil exit code: !PNP_RC!
echo     pnputil exit code: !PNP_RC!
if not "!PNP_RC!"=="0" if not "!PNP_RC!"=="3010" if not "!PNP_RC!"=="259" (
    echo [ERROR] pnputil failed with exit code !PNP_RC!.
    echo Check "%LOG_FILE%" and C:\Windows\INF\setupapi.dev.log.
    pause
    exit /b 4
)

echo [5/6] Resolving adapter class key dynamically and checking NetworkAddress...
set "DRV="
for /f "tokens=1,2,*" %%A in ('reg.exe query "HKLM\SYSTEM\CurrentControlSet\Enum\ACPI\HNBW0001" /s /v Driver 2^>nul ^| find /i "REG_SZ"') do (
    if /i "%%A"=="Driver" set "DRV=%%C"
)
if not defined DRV (
    echo [ERROR] Could not read Driver class value under HKLM\SYSTEM\CurrentControlSet\Enum\ACPI\HNBW0001.
    echo Check "%LOG_FILE%".
    pause
    exit /b 5
)
echo !DRV! | find /i "%CLS_GUID%\" >nul
if errorlevel 1 (
    echo [ERROR] Unexpected Net class key format: !DRV!
    pause
    exit /b 5
)
set "ADAPTER=HKLM\SYSTEM\CurrentControlSet\Control\Class\!DRV!"
echo     Adapter key: !ADAPTER!
>> "%LOG_FILE%" echo Adapter key: !ADAPTER!

set "CUR_MAC="
for /f "tokens=1,2,*" %%A in ('reg.exe query "!ADAPTER!" /v NetworkAddress 2^>nul ^| find /i "REG_SZ"') do (
    if /i "%%A"=="NetworkAddress" set "CUR_MAC=%%C"
)
set "NEED_MAC=1"
if defined CUR_MAC (
    set "CUR_MAC=!CUR_MAC: =!"
    if not "!CUR_MAC!"=="" (
        if /i not "!CUR_MAC!"=="000000000000" (
            if /i not "!CUR_MAC!"=="024A32353001" (
                set "NEED_MAC=0"
            )
        )
    )
)

if "!NEED_MAC!"=="0" (
    echo     [OK] Preserved existing NetworkAddress: !CUR_MAC!
    >> "%LOG_FILE%" echo Preserved existing NetworkAddress: !CUR_MAC!
) else (
    call :GenerateRandomMac
    if not defined GEN_MAC (
        echo [ERROR] Failed to generate a valid locally-administered MAC address.
        pause
        exit /b 6
    )
    reg.exe add "!ADAPTER!" /v NetworkAddress /t REG_SZ /d "!GEN_MAC!" /f >> "%LOG_FILE%" 2>&1
    if errorlevel 1 (
        echo [ERROR] Failed to write NetworkAddress to !ADAPTER!.
        pause
        exit /b 6
    )
    echo     [OK] Generated and saved unique NetworkAddress: !GEN_MAC!
    >> "%LOG_FILE%" echo Generated NetworkAddress: !GEN_MAC!
)

echo [6/6] Applying driver parameters (Enable11n=1, EnableAmpdu=1) and verifying version...
reg.exe add "HKLM\SYSTEM\CurrentControlSet\Services\J250fWifi\Parameters" /v Enable11n /t REG_DWORD /d 1 /f >> "%LOG_FILE%" 2>&1
reg.exe add "HKLM\SYSTEM\CurrentControlSet\Services\J250fWifi\Parameters" /v EnableAmpdu /t REG_DWORD /d 1 /f >> "%LOG_FILE%" 2>&1
sc.exe config J250fWifi start= demand >> "%LOG_FILE%" 2>&1
sc.exe config WlanSvc start= auto >> "%LOG_FILE%" 2>&1

set "DRV_VER="
for /f "tokens=1,2,*" %%A in ('reg.exe query "!ADAPTER!" /v DriverVersion 2^>nul ^| find /i "REG_SZ"') do (
    if /i "%%A"=="DriverVersion" set "DRV_VER=%%C"
)
echo     Active DriverVersion: !DRV_VER!
>> "%LOG_FILE%" echo Active DriverVersion: !DRV_VER!

echo.
echo ================================================================
if "!DRV_VER!"=="1.0.0.256" (
    echo  [SUCCESS] Bound DriverVersion = 1.0.0.256 ^(datanonymus^)
    echo  at !ADAPTER!
    echo.
    echo  Restart Windows RT 8.1 once to initialize v1.0.0.256 cleanly.
) else (
    echo  [UPGRADE STEP REQUIRED]
    echo  The v1.0.0.256 package is staged, but Windows kept "!DRV_VER!" bound
    echo  ^(expected when upgrading from HienoB 0.0.0.243 to datanonymus 1.0.0.256^).
    echo.
    echo  1. Open Device Manager ^(devmgmt.msc^).
    echo  2. Expand "Network adapters".
    echo  3. Right-click "Qualcomm WCN3610 Wi-Fi" -^> "Update Driver Software...".
    echo  4. Choose "Browse my computer for driver software".
    echo  5. Point to: "%HERE%"
    echo     ^(or "Let me pick..." -^> "Qualcomm WCN3610 Wi-Fi ^(J250F^)" 1.0.0.256 [12/23/2026]^).
    echo  6. Restart Windows RT 8.1 once.
)
echo  Install log: %LOG_FILE%
echo  Runtime log: C:\J250FSetup\wifi_drv.log
echo ================================================================
pause
exit /b 0

:: ---------------------------------------------------------------------------
:: Safe PC-only dry-run (NO registry, cert store, or DriverStore writes)
:: ---------------------------------------------------------------------------
:DryRun
echo === Install-WiFi-256.cmd DRY-RUN ^(PC-safe, zero system modifications^) ===

set "IS_ADMIN=NO"
whoami /groups | find "S-1-16-12288" >nul 2>&1
if not errorlevel 1 set "IS_ADMIN=YES"
echo [CHECK 1] Admin token check ^(S-1-16-12288^): !IS_ADMIN!

set "CLS_GUID={4d36e972-e325-11ce-bfc1-08002be10318}"
set "SAMPLE_LINE=    Driver    REG_SZ    {4d36e972-e325-11ce-bfc1-08002be10318}\0008"
set "DRV="
for /f "tokens=1,2,*" %%A in ("!SAMPLE_LINE!") do (
    if /i "%%A"=="Driver" set "DRV=%%C"
)
echo !DRV! | find /i "%CLS_GUID%\" >nul
if errorlevel 1 (
    echo [FAIL] Dynamic Driver REG_SZ parser failed on sample line.
    exit /b 10
)
echo [CHECK 2] Dynamic Driver parser OK: !DRV!

echo [CHECK 3] Generating 5 sample locally-administered unicast MACs:
set "MAC_SALT=0"
for /L %%T in (1,1,5) do (
    call :GenerateRandomMac
    if not defined GEN_MAC (
        echo [FAIL] Sample %%T returned empty MAC.
        exit /b 11
    )
    set "PREFIX=!GEN_MAC:~0,2!"
    if not "!PREFIX!"=="02" (
        echo [FAIL] Sample %%T prefix is !PREFIX!, expected 02.
        exit /b 11
    )
    set "LEN_CHECK=!GEN_MAC:~11,1!"
    set "LEN_OVER=!GEN_MAC:~12,1!"
    if not defined LEN_CHECK (
        echo [FAIL] Sample %%T shorter than 12 chars: !GEN_MAC!
        exit /b 11
    )
    if defined LEN_OVER (
        echo [FAIL] Sample %%T longer than 12 chars: !GEN_MAC!
        exit /b 11
    )
    echo   Sample %%T: !GEN_MAC!
)

echo === DRY-RUN PASSED (0 errors) ===
exit /b 0

:: ---------------------------------------------------------------------------
:: Pure cmd.exe locally-administered unicast MAC generator (02XXXXXXXXXX)
:: Excludes firmware test MAC 024A32353001 and placeholder 020000000001/0000
:: ---------------------------------------------------------------------------
:GenerateRandomMac
set "HEX=0123456789ABCDEF"
:GenMacRetry
set /a "MAC_SALT+=1"
set "TRAW=!TIME!"
set "TRAW=!TRAW::=!"
set "TRAW=!TRAW:.=!"
set "TRAW=!TRAW:,=!"
set "TRAW=!TRAW: =0!"
set /a "TNUM=1!TRAW:~-6! %% 1000000"
set /a "SEED=((!RANDOM! * 25173) + (TNUM * 131) + (MAC_SALT * 7919)) & 2147483647"
set "GEN_MAC=02"
for /L %%I in (1,1,10) do (
    set /a "SEED=((SEED * 1103515245) + 12345 + !RANDOM! + %%I) & 2147483647"
    set /a "NIB=(SEED >> 16) & 15"
    for %%N in (!NIB!) do set "GEN_MAC=!GEN_MAC!!HEX:~%%N,1!"
)
if /i "!GEN_MAC!"=="024A32353001" goto :GenMacRetry
if /i "!GEN_MAC!"=="020000000001" goto :GenMacRetry
if /i "!GEN_MAC!"=="020000000000" goto :GenMacRetry
exit /b 0
