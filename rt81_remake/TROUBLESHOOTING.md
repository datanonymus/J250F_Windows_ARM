# Troubleshooting — Galaxy J2 Pro (`SM-J250F`) Windows RT 8.1 Remake

Known issues, verified root causes, and practical fixes for the Windows RT 8.1 ARM32 Remake toolkit and `J250fWifi.sys` `v1.0.0.256`.

---

## 1. PowerShell Constrained Language Mode (CLM) Blocks `.ps1` Scripts

**Symptom:** Running `Set-J250fWifiAddress.ps1` (or other PowerShell scripts using `.NET` types like `[System.Security.Cryptography.RandomNumberGenerator]` or `New-ItemProperty`) fails on stock Windows RT 8.1 with `Cannot create type. Only core types are supported in this language mode` or similar CLM errors.

**Root Cause:** Stock Windows RT 8.1 enforces **PowerShell Constrained Language Mode (CLM)** under Device Guard / Code Integrity policy.

**Fix:**
- **Do NOT use `.ps1` scripts inside Windows RT 8.1.**
- Use the **pure `cmd.exe`** scripts included in this fork ([`drivers/qualcomm_wcn3610_wifi/windows/ndis/`](../drivers/qualcomm_wcn3610_wifi/windows/ndis/)) and in the `v1.0.0.256` GitHub Release ZIP:
  - [`Install-WiFi-256.cmd`](../drivers/qualcomm_wcn3610_wifi/windows/ndis/Install-WiFi-256.cmd) (checks Admin via `whoami /groups | find "S-1-16-12288"`, trusts the certificate via `certutil.exe`, locates `ACPI\HNBW0001` dynamically via `reg.exe`, and generates a unique `02XXXXXXXXXX` `NetworkAddress` using pure `cmd.exe` arithmetic).
  - [`Toggle-Ampdu.cmd`](../drivers/qualcomm_wcn3610_wifi/windows/ndis/Toggle-Ampdu.cmd) (toggles `EnableAmpdu` between `1` and `0` using pure `reg.exe`).

---

## 2. "Disable device" Button Is Grayed Out in Device Manager

**Symptom:** In `devmgmt.msc`, right-clicking `Qualcomm WCN3610 Wi-Fi (J250F)` shows **Disable** grayed out even when opened as Administrator.

**Root Cause (Verified):**
- **Not a bug in `J250fWifi.sys` or `J250fWifi.inf`.** The driver sets `AttributeFlags = HARDWARE_DEVICE | BUS_MASTER | SURPRISE_REMOVE_OK | NO_HALT_ON_SUSPEND` (no `NOT_DISABLEABLE` flags) and standard Net INF settings (`Characteristics = 0x84`, `BusType = 15`).
- Direct inspection of the `J250WIFI` ACPI SSDT inside `Mu-J250F` (`build-272`, `J250fWifi.asl`, `_HID = "HNBW0001"`) confirmed it declares `_CRS` and `_STA` **without `Method (_DIS, 0, NotSerialized)`**. On Windows, `acpi.sys` PDO clears `DN_DISABLEABLE` (`PNP_DEVICE_NOT_DISABLEABLE`) for ACPI devices that claim `_CRS` resources without `_DIS`.

**Workarounds:**
- Disconnect or toggle Wi-Fi using the Windows **Networks** flyout or `netsh wlan disconnect`.
- Use `ncpa.cpl` (Network Connections) to inspect adapter state.
- **Permanent fix (future UEFI update):** Add an empty `Method (_DIS, 0, NotSerialized) {}` to `J250fWifi.asl` in [`bargmy/kernel_samsung_msm8917_UEFI`](https://github.com/bargmy/kernel_samsung_msm8917_UEFI) and rebuild `Mu-J250F` (the same fix verified on Galaxy J6+).

---

## 3. TWRP Cannot Mount NTFS `mmcblk0p48` (No `ntfs-3g`)

**Symptom:** Inside TWRP on `SM-J250F`, mounting `/dev/block/mmcblk0p48` fails because TWRP lacks `ntfs-3g` / kernel NTFS write support. You cannot directly edit `C:\J250FSetup\` or push drivers to `p48` from TWRP.

**Fix — Use the FAT32 ESP (`mmcblk0p46`) as a Bridge & Emergency Bypass:**
- **Emergency Wi-Fi bypass (no NTFS needed):** In TWRP, disable the WCNSS live-handoff marker so `Mu-J250F` hides `ACPI\HNBW0001` on the next boot:
  ```sh
  mkdir -p /tmp/esp_j250f
  mount -t vfat /dev/block/mmcblk0p46 /tmp/esp_j250f
  mv /tmp/esp_j250f/J250F-WCNSS-LIVE.bin /tmp/esp_j250f/J250F-WCNSS-LIVE.bin.disabled
  sync
  umount /tmp/esp_j250f
  ```
- **Transferring driver packages IN or logs OUT:**
  - From TWRP, push folders to `/tmp/esp_j250f/<folder>/` (keep total ESP usage well under `200 MiB`).
  - Inside Windows RT 8.1 (elevated `cmd.exe`), mount the ESP temporarily to read or drop off `C:\J250FSetup\wifi_drv.log`:
    ```cmd
    mountvol S: /S
    copy C:\J250FSetup\wifi_drv.log S:\wifi_drv.log
    mountvol S: /D
    ```
  - Pull `S:\wifi_drv.log` later from TWRP via `adb pull /tmp/esp_j250f/wifi_drv.log`.

---

## 4. Upgrading Wi-Fi from `0.0.0.243` (`HienoB`) to `1.0.0.256` (`datanonymus`) Stays on `0.0.0.243`

**Symptom:** `Install-WiFi-256.cmd` finishes staging, `pnputil.exe -i -a` succeeds (`0`, `3010`, or `259`), yet Device Manager still shows `0.0.0.243` (`HienoB`).

**Root Cause:** The INF `Provider` changed from `HienoB` (`0.0.0.243`) to `datanonymus` (`1.0.0.256`). Windows may prefer keeping the existing provider bound until explicitly updated.

**Fix:**
1. Open **`devmgmt.msc`** → expand **Network adapters**.
2. Right-click **`Qualcomm WCN3610 Wi-Fi`** → **Update Driver Software...**.
3. Choose **Browse my computer for driver software** → point to `C:\J250FSetup\WiFi-256\` (or choose **Let me pick from a list...** → **`Qualcomm WCN3610 Wi-Fi (J250F)`**, version **`1.0.0.256 [12/23/2026]`**).
4. **Restart Windows RT 8.1** once. Your existing `NetworkAddress` is preserved automatically.

---

## 5. Code 52 / Unsigned Driver or Certificate Trust Errors

**Symptom:** Device Manager reports **Code 52** (*Windows cannot verify the digital signature for the drivers required for this device*) or `pnputil` rejects the package.

**Checklist:**
1. Confirm the BCD has both test-signing flags enabled on the OS loader entry (set automatically by `rt81_remake/scripts/deploy_win81rt_j250f.ps1`):
   ```cmd
   bcdedit /enum {current}
   ```
   Verify `testsigning Yes` and `nointegritychecks Yes`.
2. Re-import the public test-signing certificate into both stores (elevated `cmd.exe`):
   ```cmd
   certutil.exe -addstore -f "Root" "C:\J250FSetup\WiFi-256\J250FWoATestSign.cer"
   certutil.exe -addstore -f "TrustedPublisher" "C:\J250FSetup\WiFi-256\J250FWoATestSign.cer"
   ```
   For Touch 1.5 / Physical Keys, `deploy_win81rt_j250f.ps1` already installs `HienoB-Driver-Test.cer` offline into `ROOT` + `TrustedPublisher`.
3. Check the system clock: `J250FWoATestSign.cer` is valid `2018-01-01` → `2039-12-31` (covers `Mu-J250F`'s default build epoch). Note that the upstream `HienoB-Driver-Test.cer` carries a later `NotBefore` date (`2026-12-10`), so keeping `testsigning on` + `nointegritychecks on` is essential when the device clock has not yet synced via NTP.

---

## 6. Other Common Remake Issues

| Symptom | Cause & Fix |
| --- | --- |
| `SAFETY ABORT: VHD ESP layout mismatch (got start=32768...)` | An older VHD kept Windows 11 DiskPart's auto-created MSR partition (`LBA 34..32767`). Re-run `rt81_remake/scripts/deploy_win81rt_j250f.ps1 -PrepareOnly` **without** `-ResumeVhd` so it deletes the MSR and rebuilds with `offset=1024` / `offset=205824`. |
| `dd: conv option disabled` in TWRP | Samsung TWRP's `dd` rejects `conv=notrunc`. Remove `conv=` (all Remake scripts already omit it). |
| `adb reboot` loops back into TWRP | Normal behavior on Samsung MSM8917 bootloaders. Tap **Reboot → System** manually in TWRP. |
| `WARN: SHA-256 differs from the 2 recorded stock builds` on `J250F-WCNSS-TRIAL.bin` | Normal when your `SM-J250F` runs a different regional `apnhlos` firmware revision than the two recorded builds (`53b5fe6616f0...` ATL1 reference and `315588e22183...` verified stock build). Both `rt81_remake/scripts/pack_wcnss_known.py` and `rt81_remake/scripts/stage_j250f_wifi_esp.ps1` still enforce exact `6,608,048 B` + `JWN2` header integrity and remote `sha256sum` readback match on `mmcblk0p46`. Pass `--strict-hash` to `pack_wcnss_known.py` only if you want hard-fail matching against those two hashes. |
| `Wi-Fi` missing after flashing `p46`/`p48` | Expected on first OOBE boot (`J250F-WCNSS-LIVE.bin` is intentionally not staged yet). Run `rt81_remake/scripts/stage_j250f_wifi_esp.ps1` after OOBE and cold-boot. |
| `netsh wlan` shows no 5 GHz networks | Qualcomm WCN3610 supports **2.4 GHz only** (hardware limitation). |

---

For full installation steps, see **[INSTALL_GUIDE.md](INSTALL_GUIDE.md)**. For release notes and checksums, see **[GITHUB_RELEASE_v1.0.0.256.md](GITHUB_RELEASE_v1.0.0.256.md)**.
