# Tutorial — Install / Upgrade Wi-Fi `v1.0.0.256` (Already on `bargmy` Windows RT 8.1)

> [!IMPORTANT]
> **You do NOT need to format or reinstall Windows RT 8.1.**
> `v1.0.0.256` uses the **exact same** `Mu-J250F` Rev-7 handoff (`0xD9000000`, `WRSC`, `ACPI\HNBW0001`), the **exact same** 4 `J250F-WCNSS-*.bin` ESP files, and the **exact same** `J250fStorageFilter` Synthetic GPT layout (`mmcblk0p46` / `mmcblk0p48`) as upstream `bargmy`.

---

## Case A — You Already Have Wi-Fi `0.0.0.243` Working (`ACPI\HNBW0001` Present)

You do **not** need to touch TWRP or re-extract the 4 `J250F-WCNSS-*.bin` files.

1. Download and extract **`j250f-rt81-wcnss-wifi-v1.0.0.256-release.zip`** from **GitHub Releases** to a folder on Windows RT 8.1 (for example, `C:\J250FSetup\WiFi-256\`).
   - Checksums: [GITHUB_RELEASE_v1.0.0.256.md](GITHUB_RELEASE_v1.0.0.256.md).
2. Right-click **`Install-WiFi-256.cmd`** → **Run as administrator**.
   - Automatically creates `C:\J250FSetup\`.
   - Imports `J250FWoATestSign.cer` into `Root` and `TrustedPublisher` via `certutil.exe -addstore -f` (prevents **Code 52** alongside your existing `testsigning on` BCD).
   - Stages `v1.0.0.256` (`pnputil.exe -i -a`) and **keeps your existing `NetworkAddress`**.
   - Uses 100% pure `cmd.exe` (works under Windows RT 8.1 PowerShell Constrained Language Mode).
3. If the script says **`[UPGRADE STEP REQUIRED]`** (Windows kept `HienoB` `0.0.0.243` bound because `Provider` changed to `datanonymus`):
   - Open **`devmgmt.msc`** → expand **Network adapters**.
   - Right-click **`Qualcomm WCN3610 Wi-Fi`** → **Update Driver Software...**.
   - Choose **Browse my computer for driver software** → select your extracted folder (or **Let me pick...** → **`Qualcomm WCN3610 Wi-Fi (J250F)`**, version **`1.0.0.256 [12/23/2026]`**).
4. **Restart Windows RT 8.1** once.

---

## Case B — Already on `bargmy` Windows RT 8.1, But No Wi-Fi Yet (or Older UEFI)

Your `mmcblk0p48` Windows partition stays **untouched**:

1. Boot **TWRP** (**Power + Volume Up**) and back up `boot` (`p23`) and `apnhlos` (`p43`):
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File ".\rt81_remake\scripts\backup_j250f_quick.ps1" `
       -AdbPath "<ADB_PATH>" `
       -OutputRoot ".\rt81_remake\backups"
   ```
2. Flash `Mu-J250F` Rev-7 (`build-272` or newer, ending with `SEANDROIDENFORCE`) to `boot` (`mmcblk0p23`):
   ```powershell
   & "<ADB_PATH>" push "<UEFI_IMG_PATH>" /tmp/uefi.img
   & "<ADB_PATH>" shell "dd if=/tmp/uefi.img of=/dev/block/mmcblk0p23 bs=1048576 && sync && rm -f /tmp/uefi.img"
   ```
   *(Never pass `conv=notrunc` in Samsung TWRP.)*
3. Stage the 4 `J250F-WCNSS-*.bin` files onto FAT32 ESP `mmcblk0p46` (**`J250F-WCNSS-LIVE.bin` last**):
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File ".\rt81_remake\scripts\stage_j250f_wifi_esp.ps1" `
       -AdbPath "<ADB_PATH>" `
       -EspWifiDir ".\rt81_remake\staging\esp_wifi" `
       -ApnhlosImg ".\rt81_remake\backups\j250f_stock_<timestamp>\apnhlos_mmcblk0p43.img"
   ```
   *(Optionally also push the extracted `WiFi256` folder onto `/tmp/esp_j250f/WiFi256/` while in TWRP, then copy it in Windows RT via `mountvol S: /S`.)*
4. Tap **Reboot → System** in TWRP (**do NOT run `adb reboot`**).
5. Once `ACPI\HNBW0001` appears in Windows RT 8.1, follow **Case A** above.

---

## Verify It Works

Open Command Prompt in Windows RT 8.1:

```cmd
netsh wlan show interfaces
ipconfig /all
```

- Check **Device Manager (`devmgmt.msc`) → Network adapters:** `Qualcomm WCN3610 Wi-Fi (J250F)` version `1.0.0.256` (`datanonymus`), Problem Code `0`.
- Installer log: `C:\J250FSetup\wifi_install_256.log`
- Runtime driver log: `C:\J250FSetup\wifi_drv.log` (expect `INIT OK`, `Enable11n=1`, `EnableAmpdu=1`, `BA_RX OK win=32`, `err=0/0`, `pois=0`).
- Optional: right-click **`Toggle-Ampdu.cmd`** → **Run as administrator** and restart to switch `EnableAmpdu` between `1` and `0`.

> [!NOTE]
> - Keep `testsigning on` (and `nointegritychecks on` if set) enabled in BCD (`bcdedit /enum {current}`).
> - If you install `J250fWifi.inf` manually through Device Manager instead of running `Install-WiFi-256.cmd`, `jw_log.c` fails safely without affecting the driver; run `mkdir C:\J250FSetup` only if you want `C:\J250FSetup\wifi_drv.log` written.

---

## Roll Back to `0.0.0.243` (If Needed)

- **Device Manager:** Right-click `Qualcomm WCN3610 Wi-Fi (J250F)` → **Properties** → **Driver** → **Roll Back Driver** (or **Update Driver Software...** → **Let me pick...** → select `0.0.0.243 [HienoB]`), then restart.
- **Emergency bypass via TWRP:** Mount `/dev/block/mmcblk0p46` (`vfat`) and rename `J250F-WCNSS-LIVE.bin` to `J250F-WCNSS-LIVE.bin.disabled` so `ACPI\HNBW0001` stays hidden on boot.

---

**See also:** [WHAT_IMPROVE_WIFI_DRIVER.md](WHAT_IMPROVE_WIFI_DRIVER.md) · [TROUBLESHOOTING.md](TROUBLESHOOTING.md) · [INSTALL_GUIDE.md](INSTALL_GUIDE.md)
