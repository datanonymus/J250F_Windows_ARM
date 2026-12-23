<#
.SYNOPSIS
    Post-OOBE helper: stages the 4 verified WCNSS Wi-Fi payloads onto the J250F
    FAT32 ESP (/dev/block/mmcblk0p46) while the phone is booted into TWRP.

    Do NOT run this before the first Windows RT 8.1 OOBE boot completes cleanly.
    Once all 4 verified files are on p46, Mu-J250F build-272 enables ACPI\HNBW0001
    on the next cold boot.

    NEVER uses 'dd conv=notrunc', 'adb shell "cat > ..."', or 'adb reboot'.
#>
[CmdletBinding()]
param(
    [string]$AdbPath = 'adb',
    [string]$EspWifiDir = '',
    [string]$ApnhlosImg = ''
)

$ErrorActionPreference = 'Stop'

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RemakeRoot = Split-Path -Parent $ScriptDir
$RepoRoot = Split-Path -Parent $RemakeRoot
if ([string]::IsNullOrWhiteSpace($EspWifiDir)) {
    $EspWifiDir = Join-Path $RemakeRoot 'staging\esp_wifi'
}
$PackScript = Join-Path $ScriptDir 'pack_wcnss_known.py'
$ExtractMacScript = Join-Path $ScriptDir 'extract_wcnss_mac.py'
$ExpectedCfgHeader = Join-Path $RepoRoot 'drivers\qualcomm_wcn3610_wifi\windows\drivers\qualcomm_wcnss\wcnss_expected_config.h'

# Known-working SM-J250F JWN2 container hashes (6,608,048 B):
#   - J250FXWU2ATL1 reference: 53b5fe6616f0627da3fc3a23ef1fccf019c1557bb45dd868845a206f8fc1c65a
#   - Verified SM-J250F build: 315588e22183ce863a232c7e9e85a7102e0aace708826edf5e188f41e09b3dea
$KnownTrialHashes = @(
    '53b5fe6616f0627da3fc3a23ef1fccf019c1557bb45dd868845a206f8fc1c65a',
    '315588e22183ce863a232c7e9e85a7102e0aace708826edf5e188f41e09b3dea'
)

$Spec = @(
    @{ Name = 'J250F-WCNSS-TRIAL.bin'; Size = 6608048; Sha256 = '';                                                                  IsTrial = $true }
    @{ Name = 'J250F-WCNSS-NV.bin';    Size = 29816;   Sha256 = '9737fe2c3f47ff420dee6eb675d4f2d7f5d0a1c4a5e8321d560e0db53f73b5ca'; IsTrial = $false }
    @{ Name = 'J250F-WCNSS-MAC.bin';   Size = 2108;    Sha256 = '40845da8fff56ae4fb83f65be6fa5488fb2fb313e69add5e0b2f442a6fd8c0f8'; IsTrial = $false }
    @{ Name = 'J250F-WCNSS-LIVE.bin';  Size = 26;      Sha256 = 'd9dfe0724ebef66f7d37b7280a7fed6fbc67bdedb1ac6ad0482a5ca709f1f124'; IsTrial = $false }
)

if (-not (Test-Path -LiteralPath $EspWifiDir)) {
    New-Item -ItemType Directory -Force -Path $EspWifiDir | Out-Null
}

# 1. Auto-generate MAC & LIVE if missing
$macFile = Join-Path $EspWifiDir 'J250F-WCNSS-MAC.bin'
if (-not (Test-Path -LiteralPath $macFile) -and (Test-Path -LiteralPath $ExtractMacScript) -and (Test-Path -LiteralPath $ExpectedCfgHeader)) {
    & python $ExtractMacScript $ExpectedCfgHeader $macFile
    if ($LASTEXITCODE -ne 0) { throw "extract_wcnss_mac.py failed" }
}
$liveFile = Join-Path $EspWifiDir 'J250F-WCNSS-LIVE.bin'
if (-not (Test-Path -LiteralPath $liveFile)) {
    [System.IO.File]::WriteAllBytes($liveFile, [System.Text.Encoding]::ASCII.GetBytes('J250F-LIVE-VERSION-ONLY-V1'))
}

# 2. Auto-pack TRIAL from -ApnhlosImg (or latest backup) if missing
$trialFile = Join-Path $EspWifiDir 'J250F-WCNSS-TRIAL.bin'
if (-not (Test-Path -LiteralPath $trialFile)) {
    if (-not $ApnhlosImg) {
        $backupsDir = Join-Path $RemakeRoot 'backups'
        $latestBak = Get-ChildItem -Path $backupsDir -Directory -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if ($latestBak) {
            $candidate = Join-Path $latestBak.FullName 'apnhlos_mmcblk0p43.img'
            if (Test-Path -LiteralPath $candidate) { $ApnhlosImg = $candidate }
        }
    }
    if ($ApnhlosImg -and (Test-Path -LiteralPath $ApnhlosImg)) {
        Write-Host "Packing J250F-WCNSS-TRIAL.bin from $ApnhlosImg..." -ForegroundColor Cyan
        & python $PackScript --from-apnhlos $ApnhlosImg $trialFile
        if ($LASTEXITCODE -ne 0) { throw "pack_wcnss_known.py failed" }
    } else {
        throw "Missing $trialFile and no -ApnhlosImg found. Run backup_j250f_quick.ps1 first or pass -ApnhlosImg <path>."
    }
}

# 3. Try downloading pinned NV if missing
$nvFile = Join-Path $EspWifiDir 'J250F-WCNSS-NV.bin'
if (-not (Test-Path -LiteralPath $nvFile)) {
    $nvUrl = 'https://raw.githubusercontent.com/Samsung-j2y18lte-MSM8917/samsung_j2y18lte_dump/5f888bf0f69c5f9251b580d871379fbd4129e72b/system/etc/firmware/wlan/prima/WCNSS_qcom_wlan_nv.bin'
    Write-Host "Downloading pinned stock J250F-WCNSS-NV.bin..." -ForegroundColor Cyan
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Invoke-WebRequest -UseBasicParsing -Uri $nvUrl -OutFile $nvFile -TimeoutSec 30
}

# 4. Strictly verify all 4 payloads locally BEFORE touching phone
Write-Host "`n=== [1/2] Verifying all 4 WCNSS payloads locally ===" -ForegroundColor Yellow
$ResolvedHashes = @{}
foreach ($item in $Spec) {
    $p = Join-Path $EspWifiDir $item.Name
    if (-not (Test-Path -LiteralPath $p)) { throw "Missing payload: $p" }
    $len = (Get-Item -LiteralPath $p).Length
    $hash = (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($len -ne $item.Size) {
        throw "Payload size FAILED for $($item.Name): size=$len (exp $($item.Size))"
    }
    if ($item.IsTrial) {
        $magicBuf = New-Object byte[] 4
        $fs = [System.IO.File]::OpenRead($p)
        try { [void]$fs.Read($magicBuf, 0, 4) } finally { $fs.Dispose() }
        $magic = [System.Text.Encoding]::ASCII.GetString($magicBuf)
        if ($magic -ne 'JWN2') {
            throw "Payload header FAILED for $($item.Name): expected 'JWN2', got '$magic'"
        }
        if ($KnownTrialHashes -contains $hash) {
            Write-Host "  OK (known stock build): $($item.Name) ($len B, $hash)" -ForegroundColor Green
        } else {
            Write-Host "  WARN: $($item.Name) SHA-256 differs from the 2 recorded stock builds (normal for other regional SM-J250F apnhlos revisions): $hash" -ForegroundColor Yellow
        }
    } else {
        if ($hash -ne $item.Sha256) {
            throw "Payload verification FAILED for $($item.Name): size=$len (exp $($item.Size)), sha256=$hash (exp $($item.Sha256))"
        }
        Write-Host "  OK: $($item.Name) ($len B, $hash)" -ForegroundColor Green
    }
    $ResolvedHashes[$item.Name] = $hash
}

# 5. Push to /dev/block/mmcblk0p46 (FAT32 ESP) in TWRP, LIVE marker LAST
if (-not (Test-Path -LiteralPath $AdbPath)) {
    $cmd = Get-Command adb -ErrorAction SilentlyContinue
    if ($cmd) { $AdbPath = $cmd.Source } else { throw "adb.exe not found at $AdbPath" }
}

$idOut = (& $AdbPath shell 'id' 2>&1) -join ' '
if ($LASTEXITCODE -ne 0 -or $idOut -notmatch 'uid=0\(root\)') {
    throw "ADB shell is not TWRP root: $idOut"
}

Write-Host "`n=== [2/2] Pushing WCNSS payloads to /dev/block/mmcblk0p46 (LIVE marker LAST) ===" -ForegroundColor Yellow
$mountPoint = '/tmp/esp_j250f'
try {
    & $AdbPath shell "umount /cache 2>/dev/null; umount $mountPoint 2>/dev/null; mkdir -p $mountPoint && mount -t vfat /dev/block/mmcblk0p46 $mountPoint"
    if ($LASTEXITCODE -ne 0) { throw "Failed to mount /dev/block/mmcblk0p46 as vfat at $mountPoint" }

    foreach ($item in $Spec) {
        $localPath = Join-Path $EspWifiDir $item.Name
        $remotePath = "$mountPoint/$($item.Name)"
        & $AdbPath push $localPath $remotePath
        if ($LASTEXITCODE -ne 0) { throw "adb push failed for $($item.Name)" }
        $rHashOut = (& $AdbPath shell "sha256sum $remotePath" 2>&1) -join ' '
        $expectedRemote = $ResolvedHashes[$item.Name]
        if ($rHashOut -notmatch $expectedRemote) {
            throw "Remote SHA-256 mismatch for $remotePath : expected $expectedRemote, got $rHashOut"
        }
        Write-Host "  STAGED & VERIFIED: $remotePath" -ForegroundColor Green
    }

    & $AdbPath shell "sync && ls -la $mountPoint/J250F-WCNSS-*"
} finally {
    & $AdbPath shell "sync; umount $mountPoint 2>/dev/null; rmdir $mountPoint 2>/dev/null; true" | Out-Null
}

Write-Host "`nALL 4 WCNSS PAYLOADS STAGED CLEANLY!" -ForegroundColor Green
Write-Host "On Galaxy J2 Pro TWRP, tap Reboot > System (do NOT run adb reboot)." -ForegroundColor Cyan
Write-Host "In Windows RT, run C:\J250FSetup\Drivers\Install-WiFi-243-Fixed.cmd as Administrator." -ForegroundColor Cyan
