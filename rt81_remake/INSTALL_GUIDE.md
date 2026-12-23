# Installation Guide — Windows RT 8.1 ARM32 on Galaxy J2 Pro (`SM-J250F`)

Step-by-step guide for installing **Windows RT 8.1 Build 9600 (ARM32)** on **Samsung Galaxy J2 Pro (`SM-J250F` / `j2y18lte`)** using the single-stage Remake toolkit — **no WinPE bootstrap and no USB OTG cable required**.

> [!IMPORTANT]
> **Component Provenance (What comes from where)**
> - **Added in this fork (`datanonymus`):**
>   - **Qualcomm WCN3610 Wi-Fi driver `v1.0.0.256`** ([`drivers/qualcomm_wcn3610_wifi/`](../drivers/qualcomm_wcn3610_wifi/README.md)) and its pure-`cmd.exe` CLM-safe installer ([`Install-WiFi-256.cmd`](../drivers/qualcomm_wcn3610_wifi/windows/ndis/Install-WiFi-256.cmd)).
>   - **Windows RT 8.1 Installation Remake** (`rt81_remake/scripts/`, this guide, [TROUBLESHOOTING.md](TROUBLESHOOTING.md), and [GITHUB_RELEASE_v1.0.0.256.md](GITHUB_RELEASE_v1.0.0.256.md)).
> - **Provided by upstream `bargmy` repositories (NOT prebuilt in Git):**
>   - **UEFI `Mu-J250F` (`build-272`):** [`bargmy/kernel_samsung_msm8917_UEFI`](https://github.com/bargmy/kernel_samsung_msm8917_UEFI)
>   - **`J250fStorageFilter`, `Imagis IST3038H` Touch 1.5, `SamsungPhysicalKeys`:** [`bargmy/J250_Windows_Drivers`](https://github.com/bargmy/J250_Windows_Drivers) (source & driver zips live directly in [`../drivers/j250f_storage_filter/`](../drivers/j250f_storage_filter/), [`../drivers/ist3038h_touch/`](../drivers/ist3038h_touch/), and [`../drivers/samsung_physical_keys/`](../drivers/samsung_physical_keys/)).

Run all PC commands from an **elevated PowerShell (Run as Administrator)** at the **root of this repository** (`<REPO_ROOT>`).

> [!CAUTION]
> **Critical Safety Rules**
> 1. **Back up first (Stage 0)** before writing to any partition on the device.
> 2. **NEVER flash over `recovery` (`mmcblk0p24`, TWRP)** or modify the physical GPT/PIT.
> 3. **ONLY flash `Mu-J250F` (`build-272`) to `boot` (`mmcblk0p23`).**
> 4. **NEVER run `adb reboot` from TWRP** on Samsung MSM8917 — it loops back into Recovery. Always tap **Reboot → System** manually in TWRP.
> 5. **NEVER use `dd conv=notrunc`** inside Samsung TWRP (unsupported; fails with `dd: conv option disabled`).

---

## Already on Upstream bargmy Windows RT 8.1? (Upgrade Without Reinstalling)

**You do NOT need to format or reinstall Windows RT 8.1.** `v1.0.0.256` uses the **exact same** `Mu-J250F` Rev-7 WCNSS handoff contract (`0xD9000000`, `JNW3`, `WRSC`, `ACPI\HNBW0001`), the **exact same** 4 `J250F-WCNSS-*.bin` ESP files, and the **exact same** `J250fStorageFilter` Synthetic GPT layout (`mmcblk0p46` = `200 MiB` ESP, `mmcblk0p48` = Windows NTFS, Disk GUID `D6E542CF-F93A-45C0-BD70-8B30AA5786B4`) as upstream `bargmy`.

### Case A — Already running Wi-Fi `0.0.0.243` (`ACPI\HNBW0001` active)

No Windows reinstall and **no re-extraction of the 4 `J250F-WCNSS-*.bin` files** needed:

1. Download and extract `j250f-rt81-wcnss-wifi-v1.0.0.256-release.zip` from **GitHub Releases** onto Windows RT 8.1 (for example, `C:\J250FSetup\WiFi-256\`).
2. Right-click **`Install-WiFi-256.cmd`** → **Run as administrator**.
   - Automatically creates `C:\J250FSetup\` if absent.
   - Imports `J250FWoATestSign.cer` into `Root` and `TrustedPublisher` via `certutil.exe -addstore -f` (existing `bargmy` installs only trust `HienoB-Driver-Test.cer`; importing this cert prevents **Code 52** alongside your existing `testsigning on` BCD).
   - Stages `v1.0.0.256` and **preserves your existing `NetworkAddress`**.
3. If Device Manager keeps `0.0.0.243` (`HienoB`) bound due to the `Provider` change (`HienoB` → `datanonymus`), open `devmgmt.msc` → **Network adapters** → right-click **Qualcomm WCN3610 Wi-Fi** → **Update Driver Software...** → **Browse my computer for driver software** → select the extracted folder to bind **`1.0.0.256`**, then **Restart Windows RT 8.1** once.

### Case B — Already on `bargmy` Windows RT 8.1, but Wi-Fi was never set up (or UEFI is older than Rev-7 / `build-272`)

Your `mmcblk0p48` Windows installation stays completely untouched:

1. Boot **TWRP** and back up your current `boot` (`mmcblk0p23`) and `apnhlos` (`mmcblk0p43`) via `.\rt81_remake\scripts\backup_j250f_quick.ps1`.
2. Update `boot` (`mmcblk0p23`) to `Mu-J250F` Rev-7 (`build-272` or newer, ending with `SEANDROIDENFORCE`):
   ```powershell
   & "<ADB_PATH>" push "<UEFI_IMG_PATH>" /tmp/uefi.img
   & "<ADB_PATH>" shell "dd if=/tmp/uefi.img of=/dev/block/mmcblk0p23 bs=1048576 && sync && rm -f /tmp/uefi.img"
   ```
   *(Never pass `conv=notrunc` in Samsung TWRP.)*
3. Stage the 4 `J250F-WCNSS-*.bin` payloads onto FAT32 ESP `mmcblk0p46` using [Stage 4](#stage-4--stage-the-4-wcnss-payloads-on-esp-mmcblk0p46--transfer-wi-fi-v100256) (`rt81_remake/scripts/stage_j250f_wifi_esp.ps1`) or upstream `bargmy`'s UEFI guide, then tap **Reboot → System** in TWRP.
4. Once `ACPI\HNBW0001` appears in Windows RT 8.1, follow **Case A** above to install Wi-Fi `v1.0.0.256`.

> [!NOTE]
> - Keep `testsigning on` (and `nointegritychecks on` if previously set) enabled in BCD (`bcdedit /enum {current}`).
> - If you install `J250fWifi.inf` manually through Device Manager instead of running `Install-WiFi-256.cmd`, `jw_log.c` fails safely without affecting driver operation — create `C:\J250FSetup\` (`mkdir C:\J250FSetup`) only if you want `C:\J250FSetup\wifi_drv.log` written.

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

`deploy_win81rt_j250f.ps1` verifies this exact geometry on the phone before streaming anything.

---

## Stage 0 — Prerequisites & Mandatory Backup

### Requirements
- **Phone:** Samsung Galaxy J2 Pro (`SM-J250F` / `j2y18lte`), unlocked bootloader, **TWRP** installed on `mmcblk0p24`.
- **PC:** Windows 10/11 (PowerShell as **Administrator**), **Python 3** on `PATH`, **Android Platform Tools (`adb.exe`)**, USB cable.
- **User-supplied Windows image:** Legitimate **Windows RT 8.1 Build 9600 ARM32 ISO** containing `\sources\install.wim` Index `1` (`Architecture: arm`, `Version: 6.3.9600`). Do **not** use x86/x64/ARM64 images.
- **UEFI image:** `Mu-J250F` (`build-272`, ending with `SEANDROIDENFORCE`), obtained or built from [`bargmy/kernel_samsung_msm8917_UEFI`](https://github.com/bargmy/kernel_samsung_msm8917_UEFI).

### Prepare Local Remake Inputs (Not Tracked in Git)

Because `rt81_remake/out/` and `rt81_remake/staging/` are gitignored, populate these directories locally before running Stage 1:
1. Build and test-sign `J250fStorageFilter.sys` from [`drivers/j250f_storage_filter/`](../drivers/j250f_storage_filter/) using `llvm-mingw` (`build.ps1`) and your own self-signed test certificate (`NotBefore` covering UEFI epoch `2019-01-01`), then place:
   - `rt81_remake\out\J250fStorageFilter.sys` (ARM32 `0x01C4`, signed with `/fd SHA256 /ph`)
   - `rt81_remake\out\J250FWoATestSign.cer` (your public cert, or the release public cert if using prebuilt binaries)
2. Extract upstream `HienoB` driver packages from this repository into `rt81_remake\staging\`:
   - `Imagis-IST3038H-Touchscreen-1.5.zip` (from `drivers\ist3038h_touch\`) → `rt81_remake\staging\drivers_inject\touch\`
   - `Samsung-Physical-Keys.zip` (from `drivers\samsung_physical_keys\`) → `rt81_remake\staging\drivers_inject\keys\`
   - Copy `HienoB-Driver-Test.cer` (included inside the Touch/Keys zips) → `rt81_remake\out\HienoB-Driver-Test.cer`
   - Create `rt81_remake\staging\drivers_bundle\` (optional fallback bundle copied to `C:\J250FSetup\Drivers\`).

### Mandatory Critical-Partition Backup (Phone in TWRP)

Boot into **TWRP**, connect USB, and run:

```powershell
cd "<REPO_ROOT>"
powershell -NoProfile -ExecutionPolicy Bypass -File ".\rt81_remake\scripts\backup_j250f_quick.ps1" `
    -AdbPath "<ADB_PATH>" `
    -OutputRoot ".\rt81_remake\backups"
```

This creates `.\rt81_remake\backups\j250f_stock_<timestamp>\` with SHA-256 verification and `SHA256SUMS.txt`:
- Layout metadata: `by_name.txt`, `proc_partitions.txt`, `sysfs_sectors.txt`
- `gpt_first_2mb.bin` (`2,097,152 B`)
- `efs_<dev>.img` (resolved dynamically via `by-name/efs`)
- `boot_mmcblk0p23.img`, `recovery_mmcblk0p24.img`, `modem_mmcblk0p42.img`, `apnhlos_mmcblk0p43.img`
- **`userdata` (`mmcblk0p48`) is intentionally skipped** to keep backup fast and lightweight.

---

## Stage 1 — Prepare Fixed VHD & Verify ARM32 BCD Offline (`-PrepareOnly`)

Build and inspect the entire Windows RT 8.1 disk image **on your PC before touching the phone**:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ".\rt81_remake\scripts\deploy_win81rt_j250f.ps1" `
    -IsoPath "<ISO_PATH>" `
    -ImageIndex 1 `
    -VhdPath ".\rt81_remake\out\j250f_win81rt.vhd" `
    -EspLetter "S" `
    -WinLetter "W" `
    -PrepareOnly
```

**What this automates:**
1. Removes any stale VHD (`Remove-StaleVhd`), creates an `11,400 MiB` fixed VHD, runs `convert gpt`, **deletes auto-created MSR partition(s)**, and creates `ESP` (`200 MiB`, `offset=1024 KB`, LBA `2048..411647`) and `WIN` (`11,100 MiB`, `offset=205824 KB`, LBA `411648..23144447`).
2. Patches primary & backup GPT headers/tables via `rt81_remake/scripts/patch_vhd_guids.py` and strictly asserts both GUIDs and exact LBA offsets.
3. Mounts `<ISO_PATH>`, verifies `Architecture: arm` and `Version: 6.3.9600`, and runs `dism /Apply-Image /Index:1`.
4. Installs signed `rt81_remake\out\J250fStorageFilter.sys` (SHA-256 verified), injects Touch 1.5 + Physical Keys via `dism /Add-Driver /ForceUnsigned`, stages `rt81_remake\staging\drivers_bundle\*` to `C:\J250FSetup\Drivers\`, and writes the non-`pause` `C:\b.cmd` bootstrap.
5. Loads offline `SOFTWARE` and installs **both** public certs (`J250FWoATestSign.cer` and `HienoB-Driver-Test.cer`) into `ROOT` and `TrustedPublisher`.
6. Loads offline `SYSTEM` and registers `J250fStorageFilter` (`Start=0`, `ErrorControl=3`, `DiskDrive` `LowerFilters`), sets `sdbus\Parameters\DisableHS200Support=1`, disables `PagingFiles` / `CrashDumpEnabled` / `HibernateEnabled` / `HiberbootEnabled` (matching the unmodified filter), and sets `Setup\CmdLine = cmd /c C:\b.cmd`.
7. Copies ARM32 UEFI boot files + `bootarm.efi` (verifying PE Machine `0x01C4`), creates the BCD (`testsigning on`, `nointegritychecks on`, `recoveryenabled no`, `bootlog yes`, `bootstatuspolicy ignoreallfailures`), stamps `BCD00000000` / `System=1` / `TreatAsSystem=1`, converts device elements to native GPT via `rt81_remake/scripts/patch_bcd_native_gpt.py --require-system-store`, and prints `bcdedit /enum all /v`.
8. Keeps the ESP clean of `J250F-WCNSS-LIVE.bin` for the initial OOBE boot, then cleanly detaches the VHD.

*(Optional: to rebuild registry/`b.cmd`/BCD on an existing valid VHD without re-running `dism /Apply-Image`, pass `-ResumeVhd`.)*

---

## Stage 2 — Stream ESP (`p46`), Windows (`p48`) & Flash UEFI (`p23`)

> [!WARNING]
> This step **erases all existing data on `cache` (`mmcblk0p46`) and `userdata` (`mmcblk0p48`)**. Ensure your phone is booted into **TWRP** and connected over USB.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ".\rt81_remake\scripts\deploy_win81rt_j250f.ps1" `
    -UefiImgPath "<UEFI_IMG_PATH>" `
    -AdbPath "<ADB_PATH>" `
    -VhdPath ".\rt81_remake\out\j250f_win81rt.vhd" `
    -FlashOnly
```

**What this automates:**
1. Streams the `200 MiB` ESP slice to `/dev/block/mmcblk0p46` and the `11,100 MiB` NTFS slice to `/dev/block/mmcblk0p48` via `adb forward` + `nc | gunzip -c | dd` with **drain-before-FIN** and exact byte-count verification.
2. Pushes `Mu-J250F` (`build-272`, checking `SEANDROIDENFORCE`) to `/tmp/uefi_j250f.img`, writes it to `/dev/block/mmcblk0p23` (`bs=1048576`, **no `conv=notrunc`**), and verifies the exact SHA-256 readback before removing `/tmp/uefi_j250f.img`.

**Manual step:** When the script reports `DEPLOYMENT COMPLETE!`, tap **Reboot → System** on the J2 Pro TWRP screen (**do NOT run `adb reboot`**).

---

## Stage 3 — First Boot & OOBE

1. On first boot, `C:\b.cmd` runs automatically before `windeploy.exe`:
   - Mounts the ESP (`mountvol S: /S`), loads `HKLM\BCD00000000`, sets `System=1` and `TreatAsSystem=1`, restores `Setup\CmdLine` to `oobe\windeploy.exe`, runs Setup, writes `C:\J250FSetup\bcd-bootstrap.log`, and automatically restarts after 5 seconds when Setup returns `0`.
2. Complete Windows RT 8.1 OOBE using the touchscreen and reach the Desktop.

> [!NOTE]
> `J250F-WCNSS-LIVE.bin` is intentionally **absent** during OOBE so `ACPI\HNBW0001` remains hidden until the OS finishes initial setup cleanly.

---

## Stage 4 — Stage the 4 WCNSS Payloads on ESP (`mmcblk0p46`) & Transfer Wi-Fi `v1.0.0.256`

Reboot back into **TWRP** (Power + Volume Up), connect USB, and run:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ".\rt81_remake\scripts\stage_j250f_wifi_esp.ps1" `
    -AdbPath "<ADB_PATH>" `
    -EspWifiDir ".\rt81_remake\staging\esp_wifi" `
    -ApnhlosImg ".\rt81_remake\backups\j250f_stock_<timestamp>\apnhlos_mmcblk0p43.img"
```

This script prepares/validates and pushes all **4 files** to the root of FAT32 ESP `/dev/block/mmcblk0p46` (**`J250F-WCNSS-LIVE.bin` last**):
1. `J250F-WCNSS-TRIAL.bin` (`6,608,048 B`, `JWN2` magic) — packed from your own stock `apnhlos_mmcblk0p43.img` via `rt81_remake/scripts/pack_wcnss_known.py --from-apnhlos`
2. `J250F-WCNSS-NV.bin` (`29,816 B`) — stock `WCNSS_qcom_wlan_nv.bin`
3. `J250F-WCNSS-MAC.bin` (`2,108 B`) — extracted by `rt81_remake/scripts/extract_wcnss_mac.py` from `drivers/qualcomm_wcn3610_wifi/windows/drivers/qualcomm_wcnss/wcnss_expected_config.h`
4. `J250F-WCNSS-LIVE.bin` (`26 B`) — ASCII `J250F-LIVE-VERSION-ONLY-V1` (no newline/BOM)

> [!NOTE]
> `pack_wcnss_known.py` and `stage_j250f_wifi_esp.ps1` now share the same list of two known-working `SM-J250F` `JWN2` SHA-256 hashes (`53b5fe6616f0...` and `315588e22183...`). If your device runs another regional `apnhlos` firmware revision, both scripts print a clear `WARN`, still enforce exact `6,608,048 B` + `JWN2` header integrity, and verify remote `sha256sum` on `mmcblk0p46` matches your local file (pass `--strict-hash` to `pack_wcnss_known.py` if you want hard-fail matching).

### Manual Step: Transfer Wi-Fi `v1.0.0.256` Release onto Windows RT 8.1

Download and extract `j250f-rt81-wcnss-wifi-v1.0.0.256-release.zip` from **GitHub Releases** (checksums in [GITHUB_RELEASE_v1.0.0.256.md](GITHUB_RELEASE_v1.0.0.256.md)). Because **TWRP on J2 Pro lacks NTFS support for `mmcblk0p48`**, transfer the extracted folder via the **FAT32 ESP (`mmcblk0p46`)** while still in TWRP:

```powershell
& "<ADB_PATH>" shell "mkdir -p /tmp/esp_j250f && mount -t vfat /dev/block/mmcblk0p46 /tmp/esp_j250f && mkdir -p /tmp/esp_j250f/WiFi256"
& "<ADB_PATH>" push "<PATH_TO_EXTRACTED_WIFI256>\." /tmp/esp_j250f/WiFi256/
& "<ADB_PATH>" shell "sync && umount /tmp/esp_j250f && rmdir /tmp/esp_j250f"
```

Then tap **Reboot → System** in TWRP so `Mu-J250F` activates **`ACPI\HNBW0001`**.

---

## Stage 5 — Install Wi-Fi `v1.0.0.256` (Pure `cmd.exe`, CLM-Safe) & Verify

1. Inside Windows RT 8.1, open **Command Prompt as Administrator** and copy the staged release from the FAT32 ESP to `C:\J250FSetup\WiFi-256\`:

```cmd
mountvol S: /S
xcopy /E /I /Y S:\WiFi256 C:\J250FSetup\WiFi-256
mountvol S: /D
```

2. Right-click **`C:\J250FSetup\WiFi-256\Install-WiFi-256.cmd`** → **Run as administrator**.
   - 100% pure `cmd.exe` (no PowerShell — completely safe under Windows RT 8.1 Constrained Language Mode).
   - Trusts `J250FWoATestSign.cer` into `Root` + `TrustedPublisher`, verifies `ACPI\HNBW0001`, stages `J250fWifi.inf` (`pnputil.exe -i -a`), dynamically locates the Net class key, preserves or generates a unique `02XXXXXXXXXX` `NetworkAddress`, sets `Enable11n=1` / `EnableAmpdu=1`, and checks the bound `DriverVersion`.
   - If upgrading from `0.0.0.243` (`HienoB` → `datanonymus`) and Windows keeps `0.0.0.243` bound, follow the on-screen Device Manager prompt to bind **`1.0.0.256`**.
3. **Restart Windows RT 8.1** once.

### Post-Install Verification

Run in Command Prompt:

```cmd
netsh wlan show interfaces
ipconfig /all
```

Check:
- **Device Manager (`devmgmt.msc`) → Network adapters:** `Qualcomm WCN3610 Wi-Fi (J250F)` running version `1.0.0.256` (`datanonymus`), Problem Code `0`.
- **Installer log:** `C:\J250FSetup\wifi_install_256.log`
- **Runtime log:** `C:\J250FSetup\wifi_drv.log` (expect `INIT OK`, `Enable11n=1`, `EnableAmpdu=1`, `BA_RX OK win=32`, `err=0/0`, `pois=0`).
- **A-MPDU toggle (optional):** Run `C:\J250FSetup\WiFi-256\Toggle-Ampdu.cmd` as Administrator and restart.

---

## Stage 6 — Safe Rollback to Android Stock

1. Boot into **TWRP** (`mmcblk0p24`, Power + Volume Up).
2. Restore your backed-up stock `boot` image (no `conv=notrunc`):

```powershell
& "<ADB_PATH>" push ".\rt81_remake\backups\j250f_stock_<timestamp>\boot_mmcblk0p23.img" /tmp/stock_boot.img
& "<ADB_PATH>" shell "dd if=/tmp/stock_boot.img of=/dev/block/mmcblk0p23 bs=1048576 && sync && rm -f /tmp/stock_boot.img"
```

3. In TWRP, wipe/reformat `Cache` (`mmcblk0p46`) and `Data` (`mmcblk0p48`) back to `ext4` (or flash your preferred stock/custom Android ROM), then tap **Reboot → System**.

---

For Wi-Fi release notes & checksums, see **[GITHUB_RELEASE_v1.0.0.256.md](GITHUB_RELEASE_v1.0.0.256.md)**. For errors and workarounds, see **[TROUBLESHOOTING.md](TROUBLESHOOTING.md)**.
