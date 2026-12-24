#Requires -RunAsAdministrator
<#
.SYNOPSIS
    1-touch Windows RT 8.1 ARM32 (Build 9600) Remake deployer for
    Samsung Galaxy J2 Pro (SM-J250F / j2y18lte) — NO WinPE stage required!

.DESCRIPTION
    Builds a fixed VHD matching J250fStorageFilter's exact Synthetic GPT geometry:
      - Disk GUID: D6E542CF-F93A-45C0-BD70-8B30AA5786B4
      - Partition 1 (ESP, FAT32): start LBA 2048, 409,600 sectors (200 MiB) -> mmcblk0p46
        Unique GUID: 0000002E-0000-0000-0000-000000000000
      - Partition 2 (WIN, NTFS):  start LBA 411648, 22,732,800 sectors (11,100 MiB <= 22,740,952) -> mmcblk0p48
        Unique GUID: 00000030-0000-0000-0000-000000000000

    Workflow:
      1) Create Fixed VHD + stamp Synthetic GPT primary/backup GUIDs & CRCs
      2) Mount Windows RT 8.1 ARM32 ISO, verify Architecture=arm / Build 9600, apply install.wim Index 1
      3) Configure offline (J250fStorageFilter Start=0 LowerFilter, sdbus DisableHS200Support=1,
         both test certs into ROOT+TrustedPublisher, Touch 1.5 + Physical Keys via DISM,
         Wi-Fi 243 bundle staged at C:\J250FSetup\Drivers, non-pause C:\b.cmd bootstrap)
      4) Copy ARM32 UEFI boot files + bootarm.efi, create native-GPT BCD (strip VHD parent locator)
      5) Stream ESP -> p46 and NTFS -> p48 via adb forward + nc + gunzip + dd (drain-before-FIN),
         flash Mu-J250F-j250f-build-272-DEBUG.img -> p23 (NO conv=notrunc), verify SHA-256 readback,
         and prompt user to tap Reboot -> System in TWRP (NO adb reboot).

    Use -PrepareOnly first to build & verify VHD + BCD strictly on PC before touching the phone.
#>
[CmdletBinding()]
param(
    [string]$IsoPath = '',
    [int]$ImageIndex = 1,
    [string]$UefiImgPath = '',
    [string]$AdbPath = 'adb',
    [string]$VhdPath = '',
    [string]$EspLetter = 'S',
    [string]$WinLetter = 'W',
    [switch]$PrepareOnly,
    [switch]$ResumeVhd,
    [switch]$FlashOnly
)

$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($VhdPath)) {
    $VhdPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'out\j250f_win81rt.vhd'
}

# Fixed constants matching Mu-J250F build-272 + J250fStorageFilter geometry
$DiskGuid           = 'D6E542CF-F93A-45C0-BD70-8B30AA5786B4'
$EspGuid            = '0000002E-0000-0000-0000-000000000000'
$WinGuid            = '00000030-0000-0000-0000-000000000000'
$ExpectedDiskSectors = [int64]30777344
$ExpectedP46Start    = [int64]7503872
$ExpectedP46Sectors  = [int64]409600
$ExpectedP48Start    = [int64]8036352
$ExpectedP48Sectors  = [int64]22740952
$TargetWinSizeMiB    = 11100
$ExpectedWinSectors  = [int64]22732800   # 11,100 MiB (fits cleanly inside p48's 22,740,952 sectors)

$ScriptDir    = Split-Path -Parent $MyInvocation.MyCommand.Path
$RemakeRoot   = Split-Path -Parent $ScriptDir
$OutDir       = Join-Path $RemakeRoot 'out'
$StagingDir   = Join-Path $RemakeRoot 'staging'
$FilterSys    = Join-Path $OutDir 'J250fStorageFilter.sys'
$OwnCerPath   = Join-Path $OutDir 'J250FWoATestSign.cer'
$HienoCerPath = Join-Path $OutDir 'HienoB-Driver-Test.cer'
$InjectDir    = Join-Path $StagingDir 'drivers_inject'
$BundleDir    = Join-Path $StagingDir 'drivers_bundle'
$PatchGptPy   = Join-Path $ScriptDir 'patch_vhd_guids.py'
$PatchBcdPy   = Join-Path $ScriptDir 'patch_bcd_native_gpt.py'

$EspLetter = $EspLetter.TrimEnd(':', '\').ToUpperInvariant()
$WinLetter = $WinLetter.TrimEnd(':', '\').ToUpperInvariant()

function Resolve-FullPath {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $Path }
    if ([System.IO.Path]::IsPathRooted($Path)) { return [System.IO.Path]::GetFullPath($Path) }
    return [System.IO.Path]::GetFullPath((Join-Path $PWD.ProviderPath $Path))
}

$IsoPath     = Resolve-FullPath $IsoPath
$UefiImgPath = Resolve-FullPath $UefiImgPath
$VhdPath     = Resolve-FullPath $VhdPath

function Resolve-Adb {
    param([string]$Hint)
    if ($Hint -and (Test-Path -LiteralPath $Hint)) { return $Hint }
    $cmd = Get-Command adb -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    throw "adb.exe not found at '$Hint' or on PATH."
}

function Resolve-Python {
    foreach ($c in @('python', 'python3', 'py')) {
        $cmd = Get-Command $c -ErrorAction SilentlyContinue
        if ($cmd) { return $cmd.Source }
    }
    throw 'Python 3 not found in PATH.'
}

function Invoke-Diskpart {
    param([string[]]$Lines)
    $tmp = [System.IO.Path]::GetTempFileName()
    try {
        $Lines | Set-Content -LiteralPath $tmp -Encoding ASCII
        $out = & diskpart /s $tmp 2>&1
        $code = $LASTEXITCODE
        $out | ForEach-Object { Write-Host "  $_" }
        if ($code -ne 0) { throw "diskpart failed with exit code $code" }
    } finally {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
    }
}

function Remove-StaleVhd {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $img = Get-DiskImage -ImagePath $Path -ErrorAction SilentlyContinue
    if ($img -and $img.Attached) {
        Write-Host "  Detaching stale attached VHD: $Path" -ForegroundColor Yellow
        try { Dismount-DiskImage -ImagePath $Path -ErrorAction Stop | Out-Null }
        catch { Invoke-Diskpart @("select vdisk file=""$Path""", 'detach vdisk noerr') }
        Start-Sleep -Seconds 1
    }
    for ($i = 1; $i -le 5; $i++) {
        try { Remove-Item -LiteralPath $Path -Force -ErrorAction Stop; Write-Host "  Removed stale VHD: $Path"; return }
        catch { Write-Host "  Retry $i/5 removing stale VHD ($($_.Exception.Message))..." -ForegroundColor Yellow; Start-Sleep -Seconds 1 }
    }
    throw "Could not remove stale VHD $Path (still in use). Detach it in Disk Management and re-run."
}

function Unload-OfflineHive {
    param([string]$HiveName)
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & reg query $HiveName 2>$null | Out-Null
    $loaded = ($LASTEXITCODE -eq 0)
    $ErrorActionPreference = $prev
    if (-not $loaded) { return }

    for ($i = 1; $i -le 5; $i++) {
        [gc]::Collect()
        [gc]::WaitForPendingFinalizers()
        Start-Sleep -Milliseconds 400
        $ErrorActionPreference = 'Continue'
        $out = & reg unload $HiveName 2>&1
        $code = $LASTEXITCODE
        $ErrorActionPreference = $prev
        if ($code -eq 0) {
            Write-Host "  Unloaded $HiveName cleanly."
            return
        }
        Write-Host "  Retry $i/5 unloading $HiveName ($($out -join ' '))..." -ForegroundColor Yellow
        Start-Sleep -Milliseconds 600
    }
    throw "Failed to unload offline hive $HiveName after 5 attempts."
}

function Set-OfflineRegValue {
    param(
        [string]$SubKeyPath,
        [string]$Name,
        [object]$Value,
        [Microsoft.Win32.RegistryValueKind]$Kind
    )
    $key = [Microsoft.Win32.Registry]::LocalMachine.CreateSubKey($SubKeyPath, $true)
    try {
        if (-not $key) { throw "Could not open/create HKLM\$SubKeyPath" }
        $key.SetValue($Name, $Value, $Kind)
        $key.Flush()
    } finally {
        if ($key) {
            $key.Close()
            $key.Dispose()
        }
    }
}

function Get-OfflineRegValue {
    param([string]$SubKeyPath, [string]$Name)
    $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($SubKeyPath, $false)
    try {
        if (-not $key) { return $null }
        return $key.GetValue($Name, $null)
    } finally {
        if ($key) {
            $key.Close()
            $key.Dispose()
        }
    }
}

function Build-CertRegistryBlob {
    param([string]$CerFile)
    $derBytes = [System.IO.File]::ReadAllBytes($CerFile)
    $sha1Alg = [System.Security.Cryptography.SHA1]::Create()
    $md5Alg  = [System.Security.Cryptography.MD5]::Create()
    try {
        $sha1 = $sha1Alg.ComputeHash($derBytes)
        $md5  = $md5Alg.ComputeHash($derBytes)
    } finally {
        $sha1Alg.Dispose()
        $md5Alg.Dispose()
    }
    $thumbprint = ([System.BitConverter]::ToString($sha1)).Replace('-', '').ToUpperInvariant()

    $ms = New-Object System.IO.MemoryStream
    $bw = New-Object System.IO.BinaryWriter($ms)
    try {
        foreach ($entry in @(
            @{ Id = [uint32]3;  Data = $sha1 },
            @{ Id = [uint32]4;  Data = $md5 },
            @{ Id = [uint32]32; Data = $derBytes }
        )) {
            $bw.Write([uint32]$entry.Id)
            $bw.Write([uint32]1)
            $bw.Write([uint32]$entry.Data.Length)
            $bw.Write([byte[]]$entry.Data)
        }
        $bw.Flush()
        return [pscustomobject]@{
            Thumbprint = $thumbprint
            Blob       = $ms.ToArray()
        }
    } finally {
        $bw.Dispose()
        $ms.Dispose()
    }
}

function Get-PeMachine {
    param([string]$FilePath)
    $fs = [System.IO.File]::OpenRead($FilePath)
    try {
        $br = New-Object System.IO.BinaryReader($fs)
        if ($br.ReadUInt16() -ne 0x5A4D) { return -1 }
        $fs.Seek(0x3C, [System.IO.SeekOrigin]::Begin) | Out-Null
        $peOff = $br.ReadInt32()
        $fs.Seek($peOff, [System.IO.SeekOrigin]::Begin) | Out-Null
        if ($br.ReadUInt32() -ne 0x00004550) { return -1 }
        return [int]$br.ReadUInt16()
    } finally {
        $fs.Dispose()
    }
}

function Get-TwrpDdWritePos {
    param(
        [string]$Adb,
        [string]$TargetBlockDev
    )
    $probe = "exec 2>/dev/null; for d in /proc/[0-9]*; do [ -r `$d/cmdline ] || continue; case `$(tr '\0' ' ' < `$d/cmdline) in *of=${TargetBlockDev}*) for f in `$d/fd/*; do case `$(readlink `$f) in ${TargetBlockDev}) grep '^pos:' `$d/fdinfo/`${f##*/}; exit 0;; esac; done;; esac; done; true"
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $out = (& $Adb shell $probe 2>&1) -join "`n"
    } finally {
        $ErrorActionPreference = $prevEap
    }
    if ($out -match 'pos:\s*(\d+)') {
        return [int64]$Matches[1]
    }
    return [int64]-1
}

function Stream-SliceToDevice {
    param(
        [string]$Adb,
        [string]$SourceFile,
        [int64]$ByteOffset,
        [int64]$ByteLength,
        [string]$TargetBlockDev,
        [int]$Port = 5555
    )
    Write-Host "`nStreaming $TargetBlockDev ($([math]::Round($ByteLength / 1MB, 1)) MiB raw, gzip compressed)..." -ForegroundColor Cyan
    & $Adb forward "tcp:$Port" "tcp:$Port" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "adb forward failed" }

    & $Adb shell "killall nc 2>/dev/null; true" | Out-Null
    $remoteCmd = "rm -f /tmp/j250f_dd.log /tmp/j250f_rx.sh; echo '#!/sbin/sh' > /tmp/j250f_rx.sh; echo 'gunzip -c 2>>/tmp/j250f_dd.log | dd of=$TargetBlockDev bs=1048576 2>>/tmp/j250f_dd.log && sync' >> /tmp/j250f_rx.sh; chmod 700 /tmp/j250f_rx.sh && nc -l -p $Port -e /tmp/j250f_rx.sh; rc=`$?; cat /tmp/j250f_dd.log 2>/dev/null; rm -f /tmp/j250f_rx.sh /tmp/j250f_dd.log; exit `$rc"
    $job = Start-Job -ScriptBlock {
        param($adbExe, $cmd)
        $out = & $adbExe shell $cmd 2>&1
        return [pscustomobject]@{ Code = $LASTEXITCODE; Out = ($out -join "`n") }
    } -ArgumentList $Adb, $remoteCmd

    Start-Sleep -Seconds 2
    $client = $null
    $netStream = $null
    $fs = $null
    $gz = $null
    try {
        $client = New-Object System.Net.Sockets.TcpClient
        $client.NoDelay = $true
        $client.SendBufferSize = 65536
        $connected = $false
        for ($i = 0; $i -lt 10; $i++) {
            try {
                $client.Connect('127.0.0.1', $Port)
                $connected = $true
                break
            } catch {
                Start-Sleep -Milliseconds 500
            }
        }
        if (-not $connected) { throw "Could not connect to TWRP nc listener on 127.0.0.1:$Port" }

        $netStream = $client.GetStream()
        $gz = New-Object System.IO.Compression.GZipStream($netStream, [System.IO.Compression.CompressionLevel]::Fastest, $true)
        $fs = [System.IO.File]::Open($SourceFile, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
        [void]$fs.Seek($ByteOffset, [System.IO.SeekOrigin]::Begin)

        $buf = New-Object byte[] (1MB)
        [int64]$remaining = $ByteLength
        [int64]$sentRaw = 0
        $lastPct = -1

        while ($remaining -gt 0) {
            $toRead = [int][Math]::Min([int64]$buf.Length, [int64]$remaining)
            $read = $fs.Read($buf, 0, $toRead)
            if ($read -le 0) { throw "Unexpected EOF reading $SourceFile" }
            $gz.Write($buf, 0, $read)
            $remaining -= $read
            $sentRaw += $read
            $pct = [int](($sentRaw * 100) / $ByteLength)
            if ($pct -ge $lastPct + 5 -or $remaining -eq 0) {
                Write-Host ("  {0,3}% ({1:N1} / {2:N1} MiB)" -f $pct, ($sentRaw / 1MB), ($ByteLength / 1MB))
                $lastPct = $pct
            }
        }
        $gz.Flush()
        $gz.Dispose()
        $gz = $null
        $netStream.Flush()

        # Drain-before-FIN (prevents adb forward A_CLSE truncating gzip trailer under eMMC backpressure)
        [int64]$nearEndThreshold = [Math]::Max([int64]0, $ByteLength - 4MB)
        [int64]$lastPos = -1
        [int64]$lastLogPos = -64MB
        $stablePolls = 0
        $missPolls = 0
        $drainDeadline = (Get-Date).AddSeconds(900)
        while ((Get-Date) -lt $drainDeadline) {
            if ($job.State -ne 'Running') { break }
            $pos = Get-TwrpDdWritePos -Adb $Adb -TargetBlockDev $TargetBlockDev
            if ($pos -ge 0) {
                $missPolls = 0
                if ($pos -ge $ByteLength) {
                    Write-Host ("  Draining eMMC write buffer: {0:N1} / {1:N1} MiB" -f ($pos / 1MB), ($ByteLength / 1MB))
                    break
                }
                if ($pos -eq $lastPos) {
                    $stablePolls++
                } else {
                    $stablePolls = 0
                    $lastPos = $pos
                }
                if (($pos - $lastLogPos) -ge 64MB -or $lastLogPos -lt 0) {
                    Write-Host ("  Draining eMMC write buffer: {0:N1} / {1:N1} MiB..." -f ($pos / 1MB), ($ByteLength / 1MB))
                    $lastLogPos = $pos
                }
                if ($pos -ge $nearEndThreshold -and $stablePolls -ge 3) {
                    Write-Host ("  Draining eMMC write buffer: {0:N1} / {1:N1} MiB (awaiting gunzip EOF)" -f ($pos / 1MB), ($ByteLength / 1MB))
                    break
                }
            } else {
                $missPolls++
                if ($missPolls -ge 3) { break }
            }
            Start-Sleep -Seconds 1
        }

        $client.Client.Shutdown([System.Net.Sockets.SocketShutdown]::Send)
        $res = Wait-Job -Job $job -Timeout 1800 | Receive-Job
        $netStream.Close()
        $netStream = $null
        $client.Close()
        $client = $null
        if (-not $res) { throw "Timed out waiting for TWRP dd receiver on $TargetBlockDev" }
        Write-Host "  TWRP receiver output: $($res.Out)"
        if ($res.Code -ne 0) { throw "TWRP receiver failed (exit $($res.Code)): $($res.Out)" }
        if ($res.Out -match 'gunzip:|pigz:|Illegal seek|corrupted|unexpected end') {
            throw "gunzip reported an error on ${TargetBlockDev}: $($res.Out)"
        }
        if ($res.Out -notmatch "(?<!\d)$ByteLength bytes\b") {
            throw "Byte count mismatch on $TargetBlockDev! Expected '$ByteLength bytes transferred', got: $($res.Out)"
        }
        Write-Host "  EXACT BYTE COUNT VERIFIED ($ByteLength bytes written to $TargetBlockDev)!" -ForegroundColor Green
    } finally {
        if ($job -and $job.State -ne 'Running') { $jErr = Receive-Job -Job $job -Keep -ErrorAction SilentlyContinue; if ($jErr) { Write-Host ("  [TWRP LOG]: " + ($jErr.Out -join "`n")) -ForegroundColor Yellow } }
        if ($gz)        { try { $gz.Dispose() }        catch {} }
        if ($fs)        { try { $fs.Dispose() }        catch {} }
        if ($netStream) { try { $netStream.Dispose() } catch {} }
        if ($client)    { try { $client.Dispose() }    catch {} }
        Remove-Job -Job $job -Force -ErrorAction SilentlyContinue
        & $Adb forward --remove "tcp:$Port" 2>$null | Out-Null
    }
}

# --- Validate required PC inputs ---
$Python = Resolve-Python
if (-not $FlashOnly) {
    if (-not $ResumeVhd -and [string]::IsNullOrWhiteSpace($IsoPath)) {
        throw 'Missing -IsoPath. Pass the path to your Windows RT 8.1 Build 9600 ARM32 ISO (-IsoPath <path-to-win81rt-arm32.iso>).'
    }
    $reqList = @($FilterSys, $OwnCerPath, $HienoCerPath, $InjectDir, $BundleDir, $PatchGptPy, $PatchBcdPy)
    if (-not $ResumeVhd) { $reqList = @($IsoPath) + $reqList }
    foreach ($req in $reqList) {
        if (-not (Test-Path -LiteralPath $req)) { throw "Required input missing: $req" }
    }
    if ((Test-Path "${EspLetter}:\") -or (Test-Path "${WinLetter}:\")) {
        throw "Drive letter ${EspLetter}: or ${WinLetter}: is already in use. Pass free letters via -EspLetter / -WinLetter."
    }
} else {
    if (-not (Test-Path -LiteralPath $VhdPath)) { throw "-FlashOnly: VHD not found at $VhdPath" }
    if (-not (Test-Path -LiteralPath $PatchGptPy)) { throw "Missing GPT patcher: $PatchGptPy" }
}
if (-not $PrepareOnly) {
    if ([string]::IsNullOrWhiteSpace($UefiImgPath)) {
        throw 'Missing -UefiImgPath. Pass the path to your Mu-J250F boot image (-UefiImgPath <path-to-Mu-J250F.img>).'
    }
    if (-not (Test-Path -LiteralPath $UefiImgPath)) { throw "UEFI image missing: $UefiImgPath" }
    $uefiTail = [System.IO.File]::ReadAllBytes($UefiImgPath)
    $tailStr = [System.Text.Encoding]::ASCII.GetString($uefiTail, $uefiTail.Length - 64, 64)
    if ($tailStr -notmatch 'SEANDROIDENFORCE') {
        throw "SAFETY ABORT: $UefiImgPath is missing SEANDROIDENFORCE trailer!"
    }
    $UefiSize = [int64]$uefiTail.Length
    $UefiSha256 = (Get-FileHash -LiteralPath $UefiImgPath -Algorithm SHA256).Hash.ToLowerInvariant()
    $uefiTail = $null
}

$VhdAttached = $false
$IsoMounted  = $false
$SoftLoaded  = $false
$SysLoaded   = $false
$BcdLoaded   = $false

try {
    if (-not $FlashOnly) {
        # Pre-flight check on TWRP geometry only when flashing
        if (-not $PrepareOnly) {
            $Adb = Resolve-Adb -Hint $AdbPath
            $idOut = (& $Adb shell 'id' 2>&1) -join ' '
            if ($LASTEXITCODE -ne 0 -or $idOut -notmatch 'uid=0\(root\)') {
                throw "ADB shell is not TWRP root: $idOut"
            }
            $geomCmd = 'echo DISK=$(cat /sys/block/mmcblk0/size); echo P46=$(cat /sys/block/mmcblk0/mmcblk0p46/start)/$(cat /sys/block/mmcblk0/mmcblk0p46/size); echo P48=$(cat /sys/block/mmcblk0/mmcblk0p48/start)/$(cat /sys/block/mmcblk0/mmcblk0p48/size)'
            $geomOut = (& $Adb shell $geomCmd 2>&1) -join "`n"
            Write-Host "Device geometry:`n$geomOut" -ForegroundColor Gray
            if ($geomOut -notmatch "DISK=$ExpectedDiskSectors" -or
                $geomOut -notmatch "P46=$ExpectedP46Start/$ExpectedP46Sectors" -or
                $geomOut -notmatch "P48=$ExpectedP48Start/$ExpectedP48Sectors") {
                throw "SAFETY ABORT: Phone eMMC geometry does NOT match expected J250F layout!"
            }
        }

        Write-Host '=== [1/5] Creating Fixed VHD & stamping Synthetic GPT GUIDs ===' -ForegroundColor Yellow
        $vhdDir = Split-Path -Parent $VhdPath
        if (-not (Test-Path -LiteralPath $vhdDir)) { New-Item -ItemType Directory -Force -Path $vhdDir | Out-Null }

        if ($ResumeVhd) {
            if (-not (Test-Path -LiteralPath $VhdPath)) { throw "-ResumeVhd: VHD not found at $VhdPath" }
            $existingImg = Get-DiskImage -ImagePath $VhdPath -ErrorAction SilentlyContinue
            if ($existingImg -and $existingImg.Attached) {
                try { Dismount-DiskImage -ImagePath $VhdPath -ErrorAction Stop | Out-Null }
                catch { Invoke-Diskpart @("select vdisk file=""$VhdPath""", 'detach vdisk') }
            }
            Write-Host "  -ResumeVhd: reusing $VhdPath" -ForegroundColor Green
        } else {
            Remove-StaleVhd -Path $VhdPath

            # Stage A: create + attach + convert GPT (Win11 DiskPart auto-creates MSR here)
            Invoke-Diskpart @(
                "create vdisk file=""$VhdPath"" maximum=11400 type=fixed",
                "select vdisk file=""$VhdPath""",
                'attach vdisk',
                'convert gpt'
            )
            $VhdAttached = $true
            Start-Sleep -Seconds 2
            $newDiskNum = (Get-DiskImage -ImagePath $VhdPath | Get-Disk).Number

            # Stage B: delete every auto-created partition (MSR) so the GPT starts empty
            $autoParts = @(Get-Partition -DiskNumber $newDiskNum -ErrorAction SilentlyContinue)
            foreach ($ap in $autoParts) { Write-Host ("  Auto-created partition #{0} type={1} offset={2} size={3}" -f $ap.PartitionNumber, $ap.GptType, $ap.Offset, $ap.Size) -ForegroundColor Yellow }
            for ($k = 0; $k -lt $autoParts.Count; $k++) {
                Invoke-Diskpart @("select disk $newDiskNum", 'select partition 1', 'delete partition override')
            }
            $left = @(Get-Partition -DiskNumber $newDiskNum -ErrorAction SilentlyContinue)
            if ($left.Count -ne 0) { throw "Failed to remove auto-created MSR/partitions ($($left.Count) remain)." }
            Write-Host "  Removed $($autoParts.Count) auto-created partition(s) (MSR). GPT is empty." -ForegroundColor Green

            # Stage C: explicit offsets (KB): ESP LBA 2048..411647, WIN LBA 411648..23144447
            Invoke-Diskpart @(
                "select disk $newDiskNum",
                'create partition efi size=200 offset=1024',
                'format quick fs=fat32 label="ESPJ250F"',
                "create partition primary size=$TargetWinSizeMiB offset=205824",
                'format quick fs=ntfs label="WINJ250F"',
                "select vdisk file=""$VhdPath""",
                'detach vdisk'
            )
            $VhdAttached = $false

            Write-Host "`nPatching primary & backup GPT headers/tables..."
            & $Python $PatchGptPy $VhdPath $DiskGuid $EspGuid $WinGuid
            if ($LASTEXITCODE -ne 0) { throw 'patch_vhd_guids.py failed!' }
        }

        # Verify exact Synthetic GPT offsets match J250fStorageFilter
        $offRaw = & $Python $PatchGptPy --dump-offsets $VhdPath
        if ($LASTEXITCODE -ne 0) { throw 'patch_vhd_guids.py --dump-offsets failed!' }
        $offMap = @{}
        foreach ($line in $offRaw) {
            if ($line -match '^([A-Z0-9_]+)=(.+)$') { $offMap[$Matches[1]] = $Matches[2] }
        }
        [int64]$espStartLba = [int64]$offMap['ESP_START_LBA']
        [int64]$espEndLba   = [int64]$offMap['ESP_END_LBA']
        [int64]$espSectors  = [int64]$offMap['ESP_SECTORS']
        [int64]$winStartLba = [int64]$offMap['WIN_START_LBA']
        [int64]$winSectors  = [int64]$offMap['WIN_SECTORS']
        Write-Host ("  VHD GPT Layout: ESP LBA {0}..{1} ({2} sec) | WIN LBA {3} ({4} sec)" -f $espStartLba, $espEndLba, $espSectors, $winStartLba, $winSectors)
        if ($espStartLba -ne 2048 -or $espEndLba -ne 411647 -or $espSectors -ne $ExpectedP46Sectors) {
            throw "SAFETY ABORT: VHD ESP layout mismatch (got LBA $espStartLba..$espEndLba, sec=$espSectors; expected 2048..411647, sec=$ExpectedP46Sectors). Re-run without -ResumeVhd to rebuild."
        }
        if ($winStartLba -ne 411648 -or $winSectors -ne $ExpectedWinSectors -or $winSectors -gt $ExpectedP48Sectors) {
            throw "SAFETY ABORT: VHD WIN layout mismatch (got start=$winStartLba, sec=$winSectors; expected start=411648, sec=$ExpectedWinSectors <= $ExpectedP48Sectors). Re-run without -ResumeVhd to rebuild."
        }

        Write-Host "`nAttaching VHD and verifying GUIDs..."
        Invoke-Diskpart @(
            "select vdisk file=""$VhdPath""",
            'attach vdisk'
        )
        $VhdAttached = $true
        Start-Sleep -Seconds 2

        $diskImg = Get-DiskImage -ImagePath $VhdPath
        $diskNum = ($diskImg | Get-Disk).Number
        $attachedDisk = Get-Disk -Number $diskNum
        $attachedParts = @(Get-Partition -DiskNumber $diskNum | Sort-Object Offset)

        if ($attachedParts.Count -ne 2) {
            throw "SAFETY ABORT: expected exactly 2 partitions (ESP+WIN, no MSR), found $($attachedParts.Count). Re-run without -ResumeVhd to rebuild."
        }

        $actualDiskGuid = $attachedDisk.Guid.Trim('{', '}').ToUpperInvariant()
        if ($actualDiskGuid -ne $DiskGuid) {
            throw "VHD Disk GUID mismatch: expected $DiskGuid, got $actualDiskGuid"
        }
        $espPart = $attachedParts | Where-Object { $_.GptType -ieq '{c12a7328-f81f-11d2-ba4b-00a0c93ec93b}' } | Select-Object -First 1
        $winPart = $attachedParts | Where-Object { $_.GptType -ieq '{ebd0a0a2-b9e5-4433-87c0-68b6b72699c7}' } | Select-Object -First 1
        if (-not $espPart -or -not $winPart) { throw 'Could not locate ESP/WIN partitions on VHD.' }
        if ($espPart.PartitionNumber -ne 1 -or $winPart.PartitionNumber -ne 2) {
            throw "SAFETY ABORT: unexpected partition numbering (ESP=#$($espPart.PartitionNumber), WIN=#$($winPart.PartitionNumber); expected #1/#2). Re-run without -ResumeVhd to rebuild."
        }
        if ([int64]$espPart.Offset -ne 1048576 -or [int64]$winPart.Offset -ne 210763776) {
            throw "SAFETY ABORT: unexpected byte offsets (ESP=$($espPart.Offset), WIN=$($winPart.Offset); expected 1048576/210763776). Re-run without -ResumeVhd to rebuild."
        }
        if ($espPart.Guid.Trim('{', '}').ToUpperInvariant() -ne $EspGuid -or
            $winPart.Guid.Trim('{', '}').ToUpperInvariant() -ne $WinGuid) {
            throw 'VHD Partition GUID mismatch!'
        }
        if ([string]$espPart.DriveLetter -ine $EspLetter) {
            Set-Partition -DiskNumber $diskNum -PartitionNumber $espPart.PartitionNumber -NewDriveLetter $EspLetter | Out-Null
        }
        if ([string]$winPart.DriveLetter -ine $WinLetter) {
            Set-Partition -DiskNumber $diskNum -PartitionNumber $winPart.PartitionNumber -NewDriveLetter $WinLetter | Out-Null
        }
        Start-Sleep -Seconds 1
        Write-Host '  GUID & LBA VERIFICATION PASSED 100%!' -ForegroundColor Green

        if ($ResumeVhd) {
            Write-Host "`n=== [2/5] -ResumeVhd: skipping DISM Apply-Image ===" -ForegroundColor Yellow
            if (-not (Test-Path "${WinLetter}:\Windows\System32\winload.efi")) {
                throw "-ResumeVhd failed: ${WinLetter}:\Windows\System32\winload.efi missing!"
            }
        } else {
            Write-Host "`n=== [2/5] Mounting Windows RT 8.1 ARM32 ISO & applying install.wim Index $ImageIndex ===" -ForegroundColor Yellow
            $isoDisk = Mount-DiskImage -ImagePath $IsoPath -PassThru
            $IsoMounted = $true
            Start-Sleep -Seconds 1
            $isoVol = $isoDisk | Get-Volume | Select-Object -First 1
            if (-not $isoVol -or -not $isoVol.DriveLetter) {
                throw "Could not resolve drive letter for mounted ISO $IsoPath"
            }
            $wimPath = "$($isoVol.DriveLetter):\sources\install.wim"
            if (-not (Test-Path -LiteralPath $wimPath)) {
                throw "install.wim not found at $wimPath"
            }

            $wimInfo = (& dism /Get-WimInfo /WimFile:"$wimPath" /Index:$ImageIndex 2>&1) -join "`n"
            Write-Host $wimInfo -ForegroundColor Gray
            if ($LASTEXITCODE -ne 0) { throw "dism /Get-WimInfo failed ($LASTEXITCODE)" }
            if ($wimInfo -notmatch 'Architecture\s*:\s*arm\s*$' -and $wimInfo -notmatch 'Architecture\s*:\s*arm(\r|\n)') {
                throw "SAFETY ABORT: Image is NOT ARM32 (got unexpected Architecture in WIM info)!"
            }
            if ($wimInfo -notmatch 'Version\s*:\s*6\.3\.9600') {
                throw "SAFETY ABORT: Image is NOT Windows RT 8.1 Build 9600!"
            }

            & dism /Apply-Image /ImageFile:"$wimPath" /Index:$ImageIndex /ApplyDir:"${WinLetter}:\"
            if ($LASTEXITCODE -ne 0) { throw "dism /Apply-Image failed ($LASTEXITCODE)" }

            Dismount-DiskImage -ImagePath $IsoPath | Out-Null
            $IsoMounted = $false
        }

        Write-Host "`n=== [3/5] Offline Config (Filter, Dual Certs, Touch+Keys, Wi-Fi Bundle, b.cmd) ===" -ForegroundColor Yellow
        # 3a. Copy signed J250fStorageFilter.sys and verify SHA-256
        $dstFilter = "${WinLetter}:\Windows\System32\drivers\J250fStorageFilter.sys"
        Copy-Item -LiteralPath $FilterSys -Destination $dstFilter -Force
        if ((Get-FileHash -LiteralPath $FilterSys -Algorithm SHA256).Hash -ne
            (Get-FileHash -LiteralPath $dstFilter -Algorithm SHA256).Hash) {
            throw 'J250fStorageFilter.sys copy SHA-256 mismatch!'
        }
        Write-Host "  Installed signed J250fStorageFilter.sys -> $dstFilter"

        # 3b. Inject Touch 1.5 & Physical Keys offline via DISM
        & dism /Image:"${WinLetter}:\" /Add-Driver /Driver:"$InjectDir" /Recurse /ForceUnsigned
        if ($LASTEXITCODE -ne 0) { throw "dism /Add-Driver failed ($LASTEXITCODE)" }
        Write-Host '  Injected Touch 1.5 & Samsung Physical Keys offline.'

        # 3c. Stage post-OOBE driver bundle into C:\J250FSetup\Drivers
        $stageDst = "${WinLetter}:\J250FSetup\Drivers"
        if (-not (Test-Path -LiteralPath $stageDst)) { New-Item -ItemType Directory -Force -Path $stageDst | Out-Null }
        Copy-Item -Path (Join-Path $BundleDir '*') -Destination $stageDst -Recurse -Force
        Write-Host "  Staged full driver bundle (Touch/Keys/WiFi-241/243/Set-MAC/Certs/Install-WiFi-243-Fixed.cmd) -> $stageDst"

        # 3d. Write non-pause C:\b.cmd bootstrap (CRLF, ASCII without BOM)
        $bCmdLines = @(
            '@echo off',
            'setlocal',
            'title Windows Setup',
            'if not exist C:\J250FSetup md C:\J250FSetup',
            'call :main > C:\J250FSetup\bcd-bootstrap.log 2>&1',
            'set "result=%errorlevel%"',
            'type C:\J250FSetup\bcd-bootstrap.log',
            'if not "%result%"=="0" goto failed',
            'echo Setup returned zero. Requesting a clean restart.',
            'shutdown.exe /r /t 5',
            'if errorlevel 1 goto failed',
            'exit /b 0',
            '',
            ':main',
            'echo Loading the system BCD...',
            'reg query HKLM\BCD00000000 >nul 2>&1',
            'if errorlevel 1 (',
            '    mountvol S: /S || exit /b 11',
            '    reg load HKLM\BCD00000000 S:\EFI\Microsoft\Boot\BCD || exit /b 12',
            ')',
            'reg add HKLM\BCD00000000\Description /v System /t REG_DWORD /d 1 /f || exit /b 13',
            'reg add HKLM\BCD00000000\Description /v TreatAsSystem /t REG_DWORD /d 1 /f || exit /b 14',
            'bcdedit /enum {bootmgr} || exit /b 15',
            'echo SYSTEM_BCD_OK',
            'reg add HKLM\SYSTEM\Setup /v CmdLine /t REG_SZ /d "oobe\windeploy.exe" /f || exit /b 16',
            'start "" /wait "%SystemRoot%\System32\oobe\windeploy.exe"',
            'set "setupresult=%errorlevel%"',
            'echo Setup returned %setupresult%',
            'exit /b %setupresult%',
            '',
            ':failed',
            'echo Setup bootstrap stopped. Preserve C:\J250FSetup\bcd-bootstrap.log.',
            'echo Do not repeatedly restart Setup or overwrite its registry hives.',
            'cmd.exe /k',
            'exit /b 1'
        )
        [System.IO.File]::WriteAllText("${WinLetter}:\b.cmd", ($bCmdLines -join "`r`n") + "`r`n", (New-Object System.Text.ASCIIEncoding))
        Write-Host "  Wrote ${WinLetter}:\b.cmd (CRLF, ASCII, no BOM, no pause)."

        # 3e. Offline SOFTWARE hive: install BOTH public certs into ROOT + TrustedPublisher
        Unload-OfflineHive 'HKLM\J250_SOFT'
        Unload-OfflineHive 'HKLM\J250_SYS'
        $softHive = "${WinLetter}:\Windows\System32\config\SOFTWARE"
        & reg load HKLM\J250_SOFT $softHive
        if ($LASTEXITCODE -ne 0) { throw 'reg load SOFTWARE failed' }
        $SoftLoaded = $true

        foreach ($cerInfo in @(
            @{ Label = 'J250FWoATestSign'; Path = $OwnCerPath },
            @{ Label = 'HienoB-Driver-Test'; Path = $HienoCerPath }
        )) {
            $blob = Build-CertRegistryBlob -CerFile $cerInfo.Path
            foreach ($store in @('ROOT', 'TrustedPublisher')) {
                $sub = "J250_SOFT\Microsoft\SystemCertificates\$store\Certificates\$($blob.Thumbprint)"
                Set-OfflineRegValue -SubKeyPath $sub -Name 'Blob' -Value $blob.Blob -Kind ([Microsoft.Win32.RegistryValueKind]::Binary)
            }
            Write-Host "  Installed $($cerInfo.Label) ($($blob.Thumbprint)) -> offline ROOT + TrustedPublisher"
        }
        Unload-OfflineHive 'HKLM\J250_SOFT'
        $SoftLoaded = $false

        # 3f. Offline SYSTEM hive: filter registration, HS200 off, power/pagefile policy, Setup CmdLine
        $sysHive = "${WinLetter}:\Windows\System32\config\SYSTEM"
        & reg load HKLM\J250_SYS $sysHive
        if ($LASTEXITCODE -ne 0) { throw 'reg load SYSTEM failed' }
        $SysLoaded = $true

        $selDefault = Get-OfflineRegValue -SubKeyPath 'J250_SYS\Select' -Name 'Default'
        if ($null -eq $selDefault -or [int]$selDefault -lt 1 -or [int]$selDefault -gt 999) {
            throw "Invalid Select\Default value in offline SYSTEM hive: $selDefault"
        }
        $cs = 'ControlSet{0:D3}' -f [int]$selDefault

        $svcSub = "J250_SYS\$cs\Services\J250fStorageFilter"
        Set-OfflineRegValue -SubKeyPath $svcSub -Name 'Type'         -Value 1 -Kind ([Microsoft.Win32.RegistryValueKind]::DWord)
        Set-OfflineRegValue -SubKeyPath $svcSub -Name 'Start'        -Value 0 -Kind ([Microsoft.Win32.RegistryValueKind]::DWord)
        Set-OfflineRegValue -SubKeyPath $svcSub -Name 'ErrorControl' -Value 3 -Kind ([Microsoft.Win32.RegistryValueKind]::DWord)
        Set-OfflineRegValue -SubKeyPath $svcSub -Name 'ImagePath'    -Value '\SystemRoot\System32\drivers\J250fStorageFilter.sys' -Kind ([Microsoft.Win32.RegistryValueKind]::ExpandString)

        $diskClassSub = "J250_SYS\$cs\Control\Class\{4d36e967-e325-11ce-bfc1-08002be10318}"
        $existingLowerRaw = Get-OfflineRegValue -SubKeyPath $diskClassSub -Name 'LowerFilters'
        $newLower = New-Object System.Collections.Generic.List[string]
        $newLower.Add('J250fStorageFilter')
        if ($existingLowerRaw) {
            foreach ($item in $existingLowerRaw) {
                if ($item -and $item -ine 'J250fStorageFilter') { $newLower.Add([string]$item) }
            }
        }
        Set-OfflineRegValue -SubKeyPath $diskClassSub -Name 'LowerFilters' -Value ([string[]]$newLower.ToArray()) -Kind ([Microsoft.Win32.RegistryValueKind]::MultiString)
        Write-Host "  Registered J250fStorageFilter (Start=0, ErrorControl=3) LowerFilters=$($newLower -join ', ')"

        Set-OfflineRegValue -SubKeyPath "J250_SYS\$cs\Services\sdbus\Parameters" -Name 'DisableHS200Support' -Value 1 -Kind ([Microsoft.Win32.RegistryValueKind]::DWord)

        # Match unmodified J250fStorageFilter policy (rejects DEVICE_USAGE_NOTIFICATION for paging/dump/hiber)
        Set-OfflineRegValue -SubKeyPath "J250_SYS\$cs\Control\Session Manager\Memory Management" -Name 'PagingFiles' -Value ([string[]]@()) -Kind ([Microsoft.Win32.RegistryValueKind]::MultiString)
        Set-OfflineRegValue -SubKeyPath "J250_SYS\$cs\Control\CrashControl" -Name 'CrashDumpEnabled' -Value 0 -Kind ([Microsoft.Win32.RegistryValueKind]::DWord)
        Set-OfflineRegValue -SubKeyPath "J250_SYS\$cs\Control\Power" -Name 'HibernateEnabled' -Value 0 -Kind ([Microsoft.Win32.RegistryValueKind]::DWord)
        Set-OfflineRegValue -SubKeyPath "J250_SYS\$cs\Control\Session Manager\Power" -Name 'HiberbootEnabled' -Value 0 -Kind ([Microsoft.Win32.RegistryValueKind]::DWord)
        Write-Host '  Set sdbus\DisableHS200Support=1; disabled PagingFiles/CrashDump/Hibernate/Hiberboot (matches stock filter).'

        # Redirect initial Setup launch to C:\b.cmd
        Set-OfflineRegValue -SubKeyPath 'J250_SYS\Setup' -Name 'CmdLine' -Value 'cmd /c C:\b.cmd' -Kind ([Microsoft.Win32.RegistryValueKind]::String)
        Write-Host '  Set Setup\CmdLine = cmd /c C:\b.cmd'

        Unload-OfflineHive 'HKLM\J250_SYS'
        $SysLoaded = $false

        Write-Host "`n=== [4/5] Building ARM32 UEFI Bootloader & Native-GPT BCD (NO WinPE) ===" -ForegroundColor Yellow
        $efiMsBoot = "${EspLetter}:\EFI\Microsoft\Boot"
        $efiFonts  = "${EspLetter}:\EFI\Microsoft\Boot\Fonts"
        $efiRes    = "${EspLetter}:\EFI\Microsoft\Boot\Resources"
        $efiBoot   = "${EspLetter}:\EFI\Boot"
        foreach ($d in @($efiMsBoot, $efiFonts, $efiRes, $efiBoot)) {
            if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Force -Path $d | Out-Null }
        }

        Copy-Item -Path "${WinLetter}:\Windows\Boot\EFI\*" -Destination $efiMsBoot -Recurse -Force
        Copy-Item -Path "${WinLetter}:\Windows\Boot\Fonts\*" -Destination $efiFonts -Recurse -Force
        if (Test-Path -LiteralPath "${WinLetter}:\Windows\Boot\Resources") {
            Copy-Item -Path "${WinLetter}:\Windows\Boot\Resources\*" -Destination $efiRes -Recurse -Force
        }
        $bootmgfw = Join-Path $efiMsBoot 'bootmgfw.efi'
        $bootarm  = Join-Path $efiBoot 'bootarm.efi'
        $winload  = "${WinLetter}:\Windows\System32\winload.efi"
        Copy-Item -LiteralPath $bootmgfw -Destination $bootarm -Force

        # Verify all 3 EFI/loader binaries are ARM32 (0x01C4 ARMNT)
        foreach ($bin in @($bootmgfw, $bootarm, $winload)) {
            $mach = Get-PeMachine -FilePath $bin
            if ($mach -ne 0x01C2 -and $mach -ne 0x01C4) {
                throw ("PE Machine mismatch on {0}: got 0x{1:X4}, expected 0x01C2 (ARM UEFI) or 0x01C4 (ARMNT)" -f $bin, $mach)
            }
            Write-Host ("  Verified ARM32 PE (0x{1:X4}): {0}" -f $bin, $mach) -ForegroundColor Green
        }

        $bcdStore = Join-Path $efiMsBoot 'BCD'
        if (Test-Path -LiteralPath $bcdStore) { Remove-Item -LiteralPath $bcdStore -Force }
        & bcdedit /createstore $bcdStore
        if ($LASTEXITCODE -ne 0) { throw 'bcdedit /createstore failed' }
        & bcdedit /store $bcdStore /create '{bootmgr}' /d 'Windows Boot Manager'
        if ($LASTEXITCODE -ne 0) { throw 'bcdedit create {bootmgr} failed' }
        & bcdedit /store $bcdStore /set '{bootmgr}' device "partition=${EspLetter}:"
        & bcdedit /store $bcdStore /set '{bootmgr}' path '\EFI\Microsoft\Boot\bootmgfw.efi'
        & bcdedit /store $bcdStore /set '{bootmgr}' locale en-US
        & bcdedit /store $bcdStore /set '{bootmgr}' displaybootmenu no
        & bcdedit /store $bcdStore /timeout 0

        $createOut = (& bcdedit /store $bcdStore /create /d 'Windows RT 8.1' /application osloader) -join "`n"
        if ($LASTEXITCODE -ne 0 -or $createOut -notmatch '(\{[0-9A-Fa-f\-]{36}\})') {
            throw "Failed to create OS loader entry in BCD: $createOut"
        }
        $osGuid = $Matches[1]
        & bcdedit /store $bcdStore /set $osGuid device "partition=${WinLetter}:"
        & bcdedit /store $bcdStore /set $osGuid osdevice "partition=${WinLetter}:"
        & bcdedit /store $bcdStore /set $osGuid path '\Windows\system32\winload.efi'
        & bcdedit /store $bcdStore /set $osGuid systemroot '\Windows'
        & bcdedit /store $bcdStore /set $osGuid locale en-US
        & bcdedit /store $bcdStore /set $osGuid nx OptIn
        & bcdedit /store $bcdStore /set $osGuid testsigning on
        & bcdedit /store $bcdStore /set $osGuid nointegritychecks on
        & bcdedit /store $bcdStore /set $osGuid recoveryenabled no
        & bcdedit /store $bcdStore /set $osGuid bootlog yes
        & bcdedit /store $bcdStore /set $osGuid debug off
        & bcdedit /store $bcdStore /set $osGuid bootstatuspolicy ignoreallfailures
        & bcdedit /store $bcdStore /set '{bootmgr}' default $osGuid
        & bcdedit /store $bcdStore /displayorder $osGuid /addfirst

        # Mark BCD hive as an official Windows System Store
        Unload-OfflineHive 'HKLM\J250_BCD'
        & reg load HKLM\J250_BCD $bcdStore
        if ($LASTEXITCODE -ne 0) { throw 'reg load BCD failed' }
        $BcdLoaded = $true
        Set-OfflineRegValue -SubKeyPath 'J250_BCD\Description' -Name 'KeyName'       -Value 'BCD00000000' -Kind ([Microsoft.Win32.RegistryValueKind]::String)
        Set-OfflineRegValue -SubKeyPath 'J250_BCD\Description' -Name 'System'        -Value 1             -Kind ([Microsoft.Win32.RegistryValueKind]::DWord)
        Set-OfflineRegValue -SubKeyPath 'J250_BCD\Description' -Name 'TreatAsSystem' -Value 1             -Kind ([Microsoft.Win32.RegistryValueKind]::DWord)
        Unload-OfflineHive 'HKLM\J250_BCD'
        $BcdLoaded = $false
        Remove-Item -Path "${bcdStore}.LOG*" -Force -ErrorAction SilentlyContinue

        Write-Host '  Stripping VHD parent locator from BCD -> native GPT...' -ForegroundColor Cyan
        & $Python $PatchBcdPy --require-system-store $bcdStore $bcdStore $DiskGuid $EspGuid $WinGuid
        if ($LASTEXITCODE -ne 0) { throw 'patch_bcd_native_gpt.py failed!' }
        Remove-Item -Path "${bcdStore}.LOG*" -Force -ErrorAction SilentlyContinue

        Write-Host "`n  Final BCD verification (bcdedit /store $bcdStore /enum all /v):" -ForegroundColor Green
        & bcdedit /store $bcdStore /enum all /v

        # Intentionally leave J250F-WCNSS-LIVE.bin & J250F-ADSP.bin OFF the ESP for clean first OOBE boot!
        Write-Host "`n  NOTE: ESP kept clean (no J250F-WCNSS-LIVE.bin / J250F-ADSP.bin) for first OOBE boot." -ForegroundColor Gray

        Write-Host "`nDetaching VHD cleanly..."
        Invoke-Diskpart @(
            "select vdisk file=""$VhdPath""",
            'detach vdisk'
        )
        $VhdAttached = $false
    }

    if ($PrepareOnly) {
        Write-Host "`n=== -PrepareOnly COMPLETE! VHD ready & BCD verified at $VhdPath ===" -ForegroundColor Green
        Write-Host 'Zero commands were sent to the phone. Next step (when TWRP is connected):' -ForegroundColor Cyan
        Write-Host "  powershell -NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -FlashOnly" -ForegroundColor White
        exit 0
    }

    # --- Step 5: Stream slices to TWRP & flash UEFI build-272 to p23 ---
    Write-Host "`n=== [5/5] Streaming ESP -> p46, WIN -> p48 & flashing UEFI -> p23 ===" -ForegroundColor Yellow
    $existingImg = Get-DiskImage -ImagePath $VhdPath -ErrorAction SilentlyContinue
    if ($existingImg -and $existingImg.Attached) {
        try { Dismount-DiskImage -ImagePath $VhdPath -ErrorAction Stop | Out-Null }
        catch { Invoke-Diskpart @("select vdisk file=""$VhdPath""", 'detach vdisk') }
    }

    $offsetsRaw = & $Python $PatchGptPy --dump-offsets $VhdPath
    if ($LASTEXITCODE -ne 0) { throw 'patch_vhd_guids.py --dump-offsets failed' }
    $offMap = @{}
    foreach ($line in $offsetsRaw) {
        if ($line -match '^([A-Z0-9_]+)=(.+)$') { $offMap[$Matches[1]] = $Matches[2] }
    }
    [int64]$espStartByte = [int64]$offMap['ESP_START_LBA'] * 512
    [int64]$espLenBytes  = [int64]$offMap['ESP_SECTORS'] * 512
    [int64]$winStartByte = [int64]$offMap['WIN_START_LBA'] * 512
    [int64]$winLenBytes  = [int64]$offMap['WIN_SECTORS'] * 512

    if ([int64]$offMap['ESP_SECTORS'] -gt $ExpectedP46Sectors) {
        throw "SAFETY ABORT: ESP slice exceeds p46!"
    }
    if ([int64]$offMap['WIN_SECTORS'] -gt $ExpectedP48Sectors) {
        throw "SAFETY ABORT: WIN slice exceeds p48!"
    }

    $Adb = Resolve-Adb -Hint $AdbPath
    & $Adb shell 'umount /tmp/esp_j250f 2>/dev/null; umount /cache 2>/dev/null; umount /data 2>/dev/null; umount /sdcard 2>/dev/null; sync' | Out-Null
    Stream-SliceToDevice -Adb $Adb -SourceFile $VhdPath -ByteOffset $espStartByte -ByteLength $espLenBytes -TargetBlockDev '/dev/block/mmcblk0p46' -Port 5556
    Stream-SliceToDevice -Adb $Adb -SourceFile $VhdPath -ByteOffset $winStartByte -ByteLength $winLenBytes -TargetBlockDev '/dev/block/mmcblk0p48' -Port 5556

    # Flash UEFI build-272 to mmcblk0p23 (NO conv=notrunc!)
    Write-Host "`nFlashing $UefiImgPath ($UefiSize B) -> /dev/block/mmcblk0p23 (boot)..." -ForegroundColor Cyan
    & $Adb push $UefiImgPath /tmp/uefi_j250f.img
    if ($LASTEXITCODE -ne 0) { throw 'adb push UEFI image failed!' }
    $flashOut = (& $Adb shell 'dd if=/tmp/uefi_j250f.img of=/dev/block/mmcblk0p23 bs=1048576 2>&1 && sync') -join "`n"
    if ($LASTEXITCODE -ne 0) { throw "dd to mmcblk0p23 failed: $flashOut" }
    Write-Host "  dd output: $flashOut" -ForegroundColor Gray

    # Verify readback SHA-256 of exact $UefiSize bytes
    $rbCmd = "head -c $UefiSize /dev/block/mmcblk0p23 2>/dev/null | sha256sum"
    $rbOut = (& $Adb shell $rbCmd 2>&1) -join ' '
    if ($rbOut -notmatch '([0-9a-fA-F]{64})') {
        $rbCmd = "dd if=/dev/block/mmcblk0p23 bs=$UefiSize count=1 2>/dev/null | sha256sum"
        $rbOut = (& $Adb shell $rbCmd 2>&1) -join ' '
    }
    if ($rbOut -match '([0-9a-fA-F]{64})') {
        $rbHash = $Matches[1].ToLowerInvariant()
        if ($rbHash -ne $UefiSha256) {
            throw "CRITICAL: p23 readback SHA-256 mismatch! expected=$UefiSha256 got=$rbHash"
        }
        Write-Host "  p23 READBACK SHA-256 VERIFIED ($rbHash)!" -ForegroundColor Green
    } else {
        throw "Could not verify p23 readback SHA-256 (got: $rbOut)"
    }
    & $Adb shell 'rm -f /tmp/uefi_j250f.img && sync' | Out-Null

    Write-Host "`n============================================================" -ForegroundColor Green
    Write-Host 'DEPLOYMENT COMPLETE!' -ForegroundColor Green
    Write-Host 'On Galaxy J2 Pro TWRP, tap Reboot > System to boot Windows RT 8.1!' -ForegroundColor Yellow
    Write-Host '(Do NOT run adb reboot — Samsung MSM8917 loops back into TWRP.)' -ForegroundColor Yellow
    Write-Host '============================================================' -ForegroundColor Green
} finally {
    if ($SoftLoaded) { [gc]::Collect(); Start-Sleep -Milliseconds 300; & reg unload HKLM\J250_SOFT 2>$null | Out-Null }
    if ($SysLoaded)  { [gc]::Collect(); Start-Sleep -Milliseconds 300; & reg unload HKLM\J250_SYS  2>$null | Out-Null }
    if ($BcdLoaded)  { [gc]::Collect(); Start-Sleep -Milliseconds 300; & reg unload HKLM\J250_BCD  2>$null | Out-Null }
    if ($IsoMounted) {
        try { Dismount-DiskImage -ImagePath $IsoPath -ErrorAction Stop | Out-Null } catch {}
    }
    if ($VhdAttached) {
        Write-Host 'Cleanup: detaching VHD...'
        try { Dismount-DiskImage -ImagePath $VhdPath -ErrorAction Stop | Out-Null }
        catch {
            try { Invoke-Diskpart @("select vdisk file=""$VhdPath""", 'detach vdisk') }
            catch { Write-Warning "VHD detach cleanup warning: $_" }
        }
    }
}
