<#
.SYNOPSIS
    Quick critical-partition backup script for Samsung Galaxy J2 Pro (SM-J250F / j2y18lte).
    Run while the device is booted into TWRP recovery with USB connected.
    Backs up ONLY critical partitions (NO userdata/Debian):
      - gpt_first_2mb.bin
      - efs (resolved dynamically via by-name/efs)
      - boot (mmcblk0p23)
      - recovery (mmcblk0p24)
      - modem (mmcblk0p42)
      - apnhlos (mmcblk0p43)

    Uses pure binary System.Diagnostics.Process streaming (ZERO PowerShell '>' redirection).
    DOES NOT modify any partition on the device.
#>
[CmdletBinding()]
param(
    [string]$AdbPath = 'adb',
    [string]$OutputRoot = ''
)

$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($OutputRoot)) {
    $OutputRoot = Join-Path (Split-Path -Parent $PSScriptRoot) 'backups'
}

if (-not (Test-Path -LiteralPath $AdbPath)) {
    $cmd = Get-Command adb -ErrorAction SilentlyContinue
    if ($cmd) {
        $AdbPath = $cmd.Source
    } else {
        throw "adb.exe not found at '$AdbPath' or on PATH."
    }
}
Write-Host "Using ADB: $AdbPath" -ForegroundColor Cyan

function Invoke-AdbShellOptional {
    param([string]$Command)
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $out = & $AdbPath shell $Command 2>$null
        $code = $LASTEXITCODE
        return [PSCustomObject]@{ Output = $out; ExitCode = $code }
    } finally {
        $ErrorActionPreference = $prev
    }
}

function Test-RemoteTool {
    param([string]$ToolName)
    $res = Invoke-AdbShellOptional -Command "command -v $ToolName >/dev/null 2>&1 && echo YES || echo NO"
    return ($res.Output -join ' ') -match 'YES'
}

# Verify TWRP root
$idRes = Invoke-AdbShellOptional -Command 'id'
if ($idRes.ExitCode -ne 0) {
    throw "ADB device not ready or failed 'id': $($idRes.Output)"
}
$idOut = ($idRes.Output -join ' ').Trim()
Write-Host "Device identity: $idOut" -ForegroundColor Gray
if ($idOut -notmatch 'uid=0\(root\)') {
    throw "ADB shell is not running as root. Boot into TWRP recovery first."
}

# Detect remote SHA-256 helper
$RemoteSha256 = $null
if (Test-RemoteTool 'sha256sum') {
    $RemoteSha256 = 'sha256sum'
} else {
    $bb = Invoke-AdbShellOptional -Command "busybox sha256sum /dev/null >/dev/null 2>&1 && echo YES || echo NO"
    if (($bb.Output -join ' ') -match 'YES') {
        $RemoteSha256 = 'busybox sha256sum'
    } else {
        $tb = Invoke-AdbShellOptional -Command "toybox sha256sum /dev/null >/dev/null 2>&1 && echo YES || echo NO"
        if (($tb.Output -join ' ') -match 'YES') {
            $RemoteSha256 = 'toybox sha256sum'
        }
    }
}
if ($RemoteSha256) {
    Write-Host "Remote hash tool: $RemoteSha256" -ForegroundColor Gray
} else {
    Write-Host "WARN: No remote sha256sum found in TWRP; will verify by byte size and record local SHA-256." -ForegroundColor Yellow
}

$timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$backupDir = Join-Path $OutputRoot "j250f_stock_$timestamp"
New-Item -ItemType Directory -Force -Path $backupDir | Out-Null
Write-Host "Backup destination: $backupDir" -ForegroundColor Cyan

# Step 1: Capture layout metadata
Write-Host "`n[1/3] Capturing partition layout metadata..." -ForegroundColor Yellow
$byNameRes = Invoke-AdbShellOptional -Command 'ls -la /dev/block/bootdevice/by-name/ 2>/dev/null || ls -la /dev/block/platform/soc/7824900.sdhci/by-name/'
$byNameRes.Output | Out-File -FilePath (Join-Path $backupDir 'by_name.txt') -Encoding utf8

$procPartsRes = Invoke-AdbShellOptional -Command 'cat /proc/partitions'
$procPartsRes.Output | Out-File -FilePath (Join-Path $backupDir 'proc_partitions.txt') -Encoding utf8

$sysfsRes = Invoke-AdbShellOptional -Command 'for p in /sys/block/mmcblk0/mmcblk0p*; do echo "$(basename $p) start=$(cat $p/start) size=$(cat $p/size)"; done'
$sysfsRes.Output | Out-File -FilePath (Join-Path $backupDir 'sysfs_sectors.txt') -Encoding utf8
Write-Host "  Saved by_name.txt, proc_partitions.txt, sysfs_sectors.txt" -ForegroundColor Green

# Resolve efs dynamically (NEVER guess partition number)
$efsRes = Invoke-AdbShellOptional -Command 'readlink -f /dev/block/bootdevice/by-name/efs 2>/dev/null || readlink -f /dev/block/platform/soc/7824900.sdhci/by-name/efs 2>/dev/null'
$efsDev = ($efsRes.Output -join '').Trim()
if (-not ($efsDev -match '^/dev/block/mmcblk0p\d+$')) {
    throw "Failed to resolve efs partition dynamically from by-name/efs (got '$efsDev')."
}
$efsLeaf = Split-Path -Leaf $efsDev
Write-Host "  Resolved efs -> $efsDev" -ForegroundColor Green

$checksumLines = New-Object System.Collections.Generic.List[string]

function Get-RemoteBlockBytes {
    param([string]$BlockDev)
    $leaf = Split-Path -Leaf $BlockDev
    $szRes = Invoke-AdbShellOptional -Command "cat /sys/block/mmcblk0/$leaf/size 2>/dev/null"
    $sectorsStr = ($szRes.Output -join '').Trim()
    if ($sectorsStr -match '^\d+$') {
        return ([int64]$sectorsStr) * 512
    }
    return [int64]0
}

function Dump-BinaryVerified {
    param(
        [string]$RemotePath,
        [string]$LocalFile,
        [string]$DdExtraArgs = '',
        [int64]$ExpectedBytes = 0
    )

    $leaf = Split-Path -Leaf $LocalFile
    Write-Host "  Dumping $RemotePath -> $leaf..." -NoNewline

    $ddCmd = if ($DdExtraArgs) {
        "dd if=$RemotePath bs=1048576 $DdExtraArgs 2>/dev/null"
    } else {
        "dd if=$RemotePath bs=1048576 2>/dev/null"
    }

    # Pure binary stream directly from adb.exe stdout -> FileStream (NO shell text redirection!)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $AdbPath
    $psi.Arguments = "exec-out `"$ddCmd`""
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true

    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    $fs = $null
    try {
        if (-not $proc.Start()) {
            throw "Failed to launch adb.exe"
        }
        $stderrTask = $proc.StandardError.ReadToEndAsync()
        $fs = [System.IO.File]::Open($LocalFile, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
        $proc.StandardOutput.BaseStream.CopyTo($fs, 1048576)
        $fs.Flush()
        $fs.Close()
        $fs = $null
        $proc.WaitForExit()
        $errText = $stderrTask.Result
        if ($proc.ExitCode -ne 0) {
            throw "adb exec-out exited with $($proc.ExitCode): $errText"
        }
    } finally {
        if ($fs) { try { $fs.Dispose() } catch {} }
        if ($proc) { try { $proc.Dispose() } catch {} }
    }

    if (-not (Test-Path -LiteralPath $LocalFile)) {
        throw "Output file missing: $LocalFile"
    }
    $actualBytes = (Get-Item -LiteralPath $LocalFile).Length
    if ($actualBytes -le 0) {
        throw "Output file is empty: $LocalFile"
    }
    if ($ExpectedBytes -gt 0 -and $actualBytes -ne $ExpectedBytes) {
        throw "Size mismatch for ${leaf}: got $actualBytes bytes, expected $ExpectedBytes bytes!"
    }

    $localHash = (Get-FileHash -LiteralPath $LocalFile -Algorithm SHA256).Hash.ToLowerInvariant()

    if ($RemoteSha256) {
        $hashCmd = if ($DdExtraArgs) {
            "dd if=$RemotePath bs=1048576 $DdExtraArgs 2>/dev/null | $RemoteSha256"
        } else {
            "$RemoteSha256 $RemotePath"
        }
        $rHashRes = Invoke-AdbShellOptional -Command $hashCmd
        $rHashLine = ($rHashRes.Output -join ' ').Trim()
        if ($rHashLine -match '([0-9a-fA-F]{64})') {
            $remoteHash = $Matches[1].ToLowerInvariant()
            if ($remoteHash -ne $localHash) {
                Write-Host " SHA256 MISMATCH!" -ForegroundColor Red
                throw "SHA-256 mismatch on ${leaf}! local=$localHash remote=$remoteHash"
            }
            Write-Host (" OK ({0:N2} MiB, SHA256 verified)" -f ($actualBytes / 1MB)) -ForegroundColor Green
        } else {
            Write-Host (" OK ({0:N2} MiB, local SHA256 recorded; remote hash unavailable)" -f ($actualBytes / 1MB)) -ForegroundColor Yellow
        }
    } else {
        Write-Host (" OK ({0:N2} MiB, local SHA256 recorded)" -f ($actualBytes / 1MB)) -ForegroundColor Yellow
    }

    $checksumLines.Add("$localHash  $leaf  ($actualBytes bytes)")
}

# Step 2: First 2 MB raw GPT
Write-Host "`n[2/3] Backing up first 2 MiB of /dev/block/mmcblk0 (raw GPT)..." -ForegroundColor Yellow
Dump-BinaryVerified -RemotePath '/dev/block/mmcblk0' -LocalFile (Join-Path $backupDir 'gpt_first_2mb.bin') -DdExtraArgs 'count=2' -ExpectedBytes 2097152

# Step 3: Critical partitions ONLY (NO userdata/p48)
Write-Host "`n[3/3] Backing up 5 critical partitions (efs, boot, recovery, modem, apnhlos)..." -ForegroundColor Yellow
$targets = @(
    @{ Dev = $efsDev;                  File = "efs_${efsLeaf}.img" }
    @{ Dev = '/dev/block/mmcblk0p23';  File = 'boot_mmcblk0p23.img' }
    @{ Dev = '/dev/block/mmcblk0p24';  File = 'recovery_mmcblk0p24.img' }
    @{ Dev = '/dev/block/mmcblk0p42';  File = 'modem_mmcblk0p42.img' }
    @{ Dev = '/dev/block/mmcblk0p43';  File = 'apnhlos_mmcblk0p43.img' }
)

foreach ($t in $targets) {
    $check = Invoke-AdbShellOptional -Command "test -b $($t.Dev) && echo OK || echo MISSING"
    if (($check.Output -join '') -notmatch 'OK') {
        throw "Expected block device missing in TWRP: $($t.Dev)"
    }
    $expBytes = Get-RemoteBlockBytes -BlockDev $t.Dev
    Dump-BinaryVerified -RemotePath $t.Dev -LocalFile (Join-Path $backupDir $t.File) -ExpectedBytes $expBytes
}

$checksumLines | Set-Content -LiteralPath (Join-Path $backupDir 'SHA256SUMS.txt') -Encoding ASCII
Write-Host "`nBACKUP COMPLETE (userdata/p48 untouched)!" -ForegroundColor Green
Write-Host "Saved to: $backupDir" -ForegroundColor Cyan
Write-Host "Checksums: $(Join-Path $backupDir 'SHA256SUMS.txt')" -ForegroundColor Cyan
