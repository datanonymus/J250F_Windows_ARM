# Technical Explanation — Windows RT 8.1 Installation Guide

Detailed background, partition math, safety rationale, and under-the-hood explanations for every step in **[INSTALL_GUIDE.md](INSTALL_GUIDE.md)**.

---

## Component Provenance (What Comes From Where)

- **Added in this fork (`datanonymus`):**
  - **Qualcomm WCN3610 Wi-Fi driver `v1.0.0.256`** ([`drivers/qualcomm_wcn3610_wifi/`](../drivers/qualcomm_wcn3610_wifi/README.md)) and its pure-`cmd.exe` CLM-safe installer ([`Install-WiFi-256.cmd`](../drivers/qualcomm_wcn3610_wifi/windows/ndis/Install-WiFi-256.cmd)).
  - **Windows RT 8.1 Installation Remake** (`rt81_remake/scripts/` and these documentation files).
- **Provided by upstream `bargmy` repositories (NOT prebuilt in Git):**
  - **UEFI `Mu-J250F` (`build-272`):** [`bargmy/kernel_samsung_msm8917_UEFI`](https://github.com/bargmy/kernel_samsung_msm8917_UEFI)
  - **`J250fStorageFilter`, `Imagis IST3038H` Touch 1.5, `SamsungPhysicalKeys`:** [`bargmy/J250_Windows_Drivers`](https://github.com/bargmy/J250_Windows_Drivers) (source & driver zips live directly in [`../drivers/j250f_storage_filter/`](../drivers/j250f_storage_filter/), [`../drivers/ist3038h_touch/`](../drivers/ist3038h_touch/), and [`../drivers/samsung_physical_keys/`](../drivers/samsung_physical_keys/)).

---

## Partition & Synthetic GPT Layout

`J250fStorageFilter.sys` presents a non-destructive **Synthetic GPT** in RAM without altering your physical eMMC partition table:

| Physical Partition | Stock Name | Expected Geometry (Sectors) | Windows Role (Synthetic GPT) |
| --- | --- | --- | --- |
| `mmcblk0` | Full eMMC | `30,777,344` (`512 B` LBA) | Synthetic Disk GUID `D6E542CF-F93A-45C0-BD70-8B30AA5786B4` |
| `mmcblk0p23` | `boot` | — | `Mu-J250F` UEFI (`build-272`) |
| `mmcblk0p24` | `recovery` | — | **TWRP (UNTOUCHED)** |
| `mmcblk0p42` | `modem` | — | Stock modem (backed up, untouched) |
| `mmcblk0p43` | `apnhlos` | — | Stock APNHLOS (source for `wcnss.*`, untouched) |
| `mmcblk0p46` | `cache` | start `7,503,872` / size `409,600` (`200 MiB`) | **ESP (FAT32)** — Virtual LBA `2048..411647`, Unique `0000002E-0000-0000-0000-000000000000` |
| `mmcblk0p48` | `userdata` | start `8,036,352` / size `22,740,952` (`≈11,104 MiB`) | **Windows OS (`C:`, NTFS)** — `11,100 MiB` (`22,732,800` sec) @ Virtual LBA `411648..23144447`, Unique `00000030-0000-0000-0000-000000000000` |

`deploy_win81rt_j250f.ps1` verifies this exact eMMC geometry on the phone before streaming anything.

---

## Preparing Local `out/` and `staging/` Folders

Because `rt81_remake/out/` and `rt81_remake/staging/` are gitignored (they hold build artifacts, private signing keys, or extracted firmware blobs), populate them locally before running Step 2 of [INSTALL_GUIDE.md](INSTALL_GUIDE.md):

1. **Build and test-sign `J250fStorageFilter.sys`:**
   - Build from [`drivers/j250f_storage_filter/`](../drivers/j250f_storage_filter/) using `llvm-mingw` (`build.ps1`), which patches MinGW's `wdm.h` (`pshpack4.h → pshpack8.h`) so `sizeof(IO_STACK_LOCATION) == 0x28` matches Windows RT 8.1 ARM32.
   - Sign with `/fd SHA256 /ph` using your own self-signed test certificate (`NotBefore` covering UEFI's default build epoch `2019-01-01`).
   - Place:
     - `rt81_remake\out\J250fStorageFilter.sys` (ARM32 `0x01C4`)
     - `rt81_remake\out\J250FWoATestSign.cer` (public cert only)
2. **Stage upstream `HienoB` driver packages from this repository:**
   - Extract `Imagis-IST3038H-Touchscreen-1.5.zip` (from `drivers\ist3038h_touch\`) → `rt81_remake\staging\drivers_inject\touch\`
   - Extract `Samsung-Physical-Keys.zip` (from `drivers\samsung_physical_keys\`) → `rt81_remake\staging\drivers_inject\keys\`
   - Copy `HienoB-Driver-Test.cer` (from inside either zip) → `rt81_remake\out\HienoB-Driver-Test.cer`
   - Create `rt81_remake\staging\drivers_bundle\` (optional fallback bundle copied to `C:\J250FSetup\Drivers\`).

> [!NOTE]
> `deploy_win81rt_j250f.ps1` only requires legitimate **Windows RT 8.1 Build 9600 ARM32** media (`\sources\install.wim` Index `1`, `Architecture: arm`, `Version: 6.3.9600`). Do **not** use x86, x64, or ARM64 images.

---

## How Each Step Works Under the Hood

### Step 1 — `rt81_remake/scripts/backup_j250f_quick.ps1`
- Uses direct binary `System.Diagnostics.Process` output streaming from `adb exec-out "dd ..."` straight to a `FileStream`, avoiding **PowerShell 5.1's `>` redirection bug** (which converts binary streams to UTF-16LE text and silently corrupts partition images).
- Captures layout metadata (`by_name.txt`, `proc_partitions.txt`, `sysfs_sectors.txt`), `gpt_first_2mb.bin` (`2,097,152 B`), dynamically resolved `efs` (never guesses the partition number), `boot` (`p23`), `recovery` (`p24`), `modem` (`p42`), and `apnhlos` (`p43`) with SHA-256 readback verification and `SHA256SUMS.txt`.
- Intentionally skips `userdata` (`mmcblk0p48`) to keep backup fast and lightweight.

### Step 2 — `rt81_remake/scripts/deploy_win81rt_j250f.ps1 -PrepareOnly`
1. **Stale VHD cleanup & Win11 MSR removal:** Removes any leftover VHD (`Remove-StaleVhd`), creates an `11,400 MiB` fixed VHD, runs `convert gpt`, **deletes auto-created MSR partition(s)** (Windows 11 DiskPart silently inserts an MSR at `LBA 34..32767` that otherwise shifts the ESP down to `LBA 32768`), and pins exact offsets: `ESP` (`200 MiB`, `offset=1024 KB`, LBA `2048..411647`) and `WIN` (`11,100 MiB`, `offset=205824 KB`, LBA `411648..23144447`).
2. **GPT GUID & CRC patching (`patch_vhd_guids.py`):** Stamps the exact Synthetic Disk/ESP/WIN GUIDs into both primary and backup GPT headers/tables, recomputes both CRC32 checksums, and strictly asserts all LBA boundaries.
3. **Offline image application:** Mounts the ISO, asserts `Architecture: arm` and `Version: 6.3.9600`, and runs `dism /Apply-Image /Index:1`.
4. **Offline drivers, certs & `C:\b.cmd`:**
   - Installs signed `J250fStorageFilter.sys` (SHA-256 verified), injects Touch 1.5 & Physical Keys via `dism /Add-Driver /ForceUnsigned`, and copies `staging\drivers_bundle\*` into `C:\J250FSetup\Drivers\`.
   - Loads offline `SOFTWARE` and installs **both** `J250FWoATestSign.cer` and `HienoB-Driver-Test.cer` into `ROOT` and `TrustedPublisher`.
   - Loads offline `SYSTEM`, registers `J250fStorageFilter` (`Start=0`, `ErrorControl=3`, `DiskDrive` `LowerFilters`), sets `sdbus\Parameters\DisableHS200Support=1`, disables `PagingFiles` / `CrashDumpEnabled` / `HibernateEnabled` / `HiberbootEnabled` (required because the unmodified `J250fStorageFilter.sys` rejects `IRP_MN_DEVICE_USAGE_NOTIFICATION`), and redirects `Setup\CmdLine` to `cmd /c C:\b.cmd`.
   - Writes the non-`pause` `C:\b.cmd` bootstrap (ASCII, CRLF).
5. **ARM32 UEFI bootloader & native-GPT BCD (`patch_bcd_native_gpt.py`):**
   - Copies ARM32 EFI files + `bootarm.efi` and asserts PE Machine `0x01C4` (ARMNT) on `bootmgfw.efi`, `bootarm.efi`, and `winload.efi`.
   - Enables `testsigning on`, `nointegritychecks on`, `recoveryenabled no`, `bootlog yes`, `bootstatuspolicy ignoreallfailures`, stamps `Description\KeyName=BCD00000000`, `System=1`, `TreatAsSystem=1`, strips the embedded VHD parent locator path (`patch_bcd_native_gpt.py --require-system-store`), and prints `bcdedit /enum all /v`.
   - Intentionally keeps `J250F-WCNSS-LIVE.bin` off the ESP during first OOBE boot.

*(Passing `-ResumeVhd` reuses an existing valid VHD without re-running `dism /Apply-Image`.)*

### Step 3 — `deploy_win81rt_j250f.ps1 -FlashOnly`
- Streams the raw `200 MiB` ESP slice → `/dev/block/mmcblk0p46` and the raw `11,100 MiB` NTFS slice → `/dev/block/mmcblk0p48` via `adb forward` + `nc | gunzip -c | dd`.
- Uses **drain-before-FIN** (`Get-TwrpDdWritePos` monitoring `/proc/<pid>/fdinfo/<fd>` + `GZipStream(..., leaveOpen=$true)` + TCP half-close `Shutdown(Send)`) so `adb forward` cannot truncate the gzip trailer under eMMC write backpressure (preventing `gunzip: gzclose: Illegal seek`).
- Verifies the `SEANDROIDENFORCE` trailer on `Mu-J250F` before pushing to `/tmp/uefi_j250f.img`, writes to `/dev/block/mmcblk0p23` (`bs=1048576`, **without** `conv=notrunc`), and checks exact SHA-256 readback before deleting the temp file.

### Step 4 — First Boot & `C:\b.cmd`
- Before `windeploy.exe` launches, `C:\b.cmd` mounts the ESP (`mountvol S: /S`), loads `HKLM\BCD00000000`, ensures `System=1` and `TreatAsSystem=1` are active, restores `Setup\CmdLine` to `oobe\windeploy.exe`, runs Setup, saves `C:\J250FSetup\bcd-bootstrap.log`, and automatically calls `shutdown.exe /r /t 5` when Setup returns `0`.
- Keeping `J250F-WCNSS-LIVE.bin` absent during OOBE leaves `ACPI\HNBW0001` hidden until initial Windows setup finishes cleanly.

### Step 5 — `stage_j250f_wifi_esp.ps1`, `pack_wcnss_known.py` & `extract_wcnss_mac.py`
The 4 files staged on the root of FAT32 ESP `mmcblk0p46` (**`J250F-WCNSS-LIVE.bin` last**) satisfy `Mu-J250F`'s Rev-7 WCNSS live-handoff contract (`0xD9000000`, `JNW3`, `mReport[1]=7`, `WRSC`, `ACPI\HNBW0001`):
1. `J250F-WCNSS-TRIAL.bin` (`6,608,048 B`, `JWN2` magic) — packed directly from your own `apnhlos_mmcblk0p43.img` via `pack_wcnss_known.py --from-apnhlos` (pure-Python FAT16/FAT32 extractor, no 7-Zip needed).
2. `J250F-WCNSS-NV.bin` (`29,816 B`) — stock `WCNSS_qcom_wlan_nv.bin` (`9737fe2c3f47ff42...`).
3. `J250F-WCNSS-MAC.bin` (`2,108 B`) — extracted by `extract_wcnss_mac.py` from `drivers/qualcomm_wcn3610_wifi/windows/drivers/qualcomm_wcnss/wcnss_expected_config.h` (`40845da8fff56ae4...`).
4. `J250F-WCNSS-LIVE.bin` (`26 B`) — exact ASCII `J250F-LIVE-VERSION-ONLY-V1` (no newline/BOM, `d9dfe0724ebef66f...`).

Both `pack_wcnss_known.py` and `stage_j250f_wifi_esp.ps1` recognize the two verified `SM-J250F` `JWN2` hashes (`53b5fe6616f0627da3fc3a23ef1fccf019c1557bb45dd868845a206f8fc1c65a` ATL1 reference and `315588e22183ce863a232c7e9e85a7102e0aace708826edf5e188f41e09b3dea` verified stock build). If your regional `apnhlos` differs, both warn clearly, still enforce `6,608,048 B` + `JWN2` integrity, and verify remote `sha256sum` readback on `mmcblk0p46` (pass `--strict-hash` to `pack_wcnss_known.py` for hard-fail matching).

---

## Key Safety Rationale
- **Why no `adb shell "cat > ..."`?** `adb shell` allocates a PTY that can translate `0x0A → 0x0D 0x0A`, silently corrupting raw NTFS images.
- **Why no `dd conv=notrunc`?** Samsung TWRP's `dd` rejects it with `dd: conv option disabled`.
- **Why no `adb reboot`?** On Samsung MSM8917 bootloaders, `adb reboot` from TWRP loops back into Recovery; tap **Reboot → System** manually.
- **Why use FAT32 ESP (`mmcblk0p46`) to transfer `WiFi256`?** TWRP on `SM-J250F` lacks `ntfs-3g`, so it cannot mount `mmcblk0p48`. Mounting `mmcblk0p46` in TWRP and `mountvol S: /S` inside Windows RT 8.1 gives a safe read/write bridge for both driver packages and `wifi_drv.log`.

---

## Related Guides
- [INSTALL_GUIDE.md](INSTALL_GUIDE.md) — Simple step-by-step commands only
- [TUTORIAL_INSTALL_WIFI_DRIVER.md](TUTORIAL_INSTALL_WIFI_DRIVER.md) — In-place Wi-Fi `v1.0.0.256` upgrade for existing `bargmy` installs
- [WHAT_IMPROVE_WIFI_DRIVER.md](WHAT_IMPROVE_WIFI_DRIVER.md) — What changed & real-hardware benchmarks in Wi-Fi `v1.0.0.256`
- [TROUBLESHOOTING.md](TROUBLESHOOTING.md) — Common errors & fixes
