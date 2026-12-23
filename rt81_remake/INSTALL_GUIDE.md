# Install Windows RT 8.1 on Galaxy J2 Pro (`SM-J250F`)

Simple step-by-step commands only. No technical essays.
- Want to know **how & why** each step works? Read **[EXPLAIN_INSTALL_GUIDE.md](EXPLAIN_INSTALL_GUIDE.md)**.
- Already running `bargmy`'s Windows RT 8.1 and just want the new Wi-Fi? Read **[TUTORIAL_INSTALL_WIFI_DRIVER.md](TUTORIAL_INSTALL_WIFI_DRIVER.md)**.
- Hit an error? Read **[TROUBLESHOOTING.md](TROUBLESHOOTING.md)**.

---

## Before You Start

Make sure you have:
- Galaxy J2 Pro (`SM-J250F`) with **TWRP** installed and a USB cable.
- Windows 10/11 PC with **Python 3**, **`adb.exe`**, and **PowerShell opened as Administrator**.
- Your **Windows RT 8.1 Build 9600 ARM32 ISO**.
- **`Mu-J250F` (`build-272`)** boot image.
- **`j250f-rt81-wcnss-wifi-v1.0.0.256-release.zip`** extracted to a folder (`<WIFI256_DIR>`).
- Local `rt81_remake\out\` and `rt81_remake\staging\` filled (see [EXPLAIN_INSTALL_GUIDE.md](EXPLAIN_INSTALL_GUIDE.md#preparing-local-out-and-staging-folders)).

Open **PowerShell as Administrator** at the repo root (`<REPO_ROOT>`):

```powershell
cd "<REPO_ROOT>"
```

---

## Step 1 — Back Up Your Phone

Boot your phone into **TWRP**, plug in USB, and run:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ".\rt81_remake\scripts\backup_j250f_quick.ps1" `
    -AdbPath "<ADB_PATH>" `
    -OutputRoot ".\rt81_remake\backups"
```

Save the folder created inside `rt81_remake\backups\` somewhere safe.

---

## Step 2 — Build Windows RT 8.1 on Your PC

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ".\rt81_remake\scripts\deploy_win81rt_j250f.ps1" `
    -IsoPath "<ISO_PATH>" `
    -ImageIndex 1 `
    -VhdPath ".\rt81_remake\out\j250f_win81rt.vhd" `
    -EspLetter "S" `
    -WinLetter "W" `
    -PrepareOnly
```

Wait until it finishes with **`-PrepareOnly COMPLETE!`**.

---

## Step 3 — Flash Windows & UEFI to Your Phone

Make sure your phone is still in **TWRP** and run (**this erases `cache` and `userdata`**):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ".\rt81_remake\scripts\deploy_win81rt_j250f.ps1" `
    -UefiImgPath "<UEFI_IMG_PATH>" `
    -AdbPath "<ADB_PATH>" `
    -VhdPath ".\rt81_remake\out\j250f_win81rt.vhd" `
    -FlashOnly
```

When you see **`DEPLOYMENT COMPLETE!`**, tap **Reboot → System** on the phone screen.
*(Do **NOT** run `adb reboot`.)*

---

## Step 4 — Finish First Boot

1. Wait on the first boot. Let the black script window finish and restart automatically.
2. Complete the Windows setup screens using the touchscreen until you reach the **Desktop**.

---

## Step 5 — Copy Wi-Fi Firmware & Driver Folder

1. Turn off the phone and boot back into **TWRP** (**Power + Volume Up**).
2. Run:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ".\rt81_remake\scripts\stage_j250f_wifi_esp.ps1" `
    -AdbPath "<ADB_PATH>" `
    -EspWifiDir ".\rt81_remake\staging\esp_wifi" `
    -ApnhlosImg ".\rt81_remake\backups\j250f_stock_<timestamp>\apnhlos_mmcblk0p43.img"
```

3. Copy the extracted Wi-Fi `v1.0.0.256` folder to the phone:

```powershell
& "<ADB_PATH>" shell "mkdir -p /tmp/esp_j250f && mount -t vfat /dev/block/mmcblk0p46 /tmp/esp_j250f && mkdir -p /tmp/esp_j250f/WiFi256"
& "<ADB_PATH>" push "<WIFI256_DIR>\." /tmp/esp_j250f/WiFi256/
& "<ADB_PATH>" shell "sync && umount /tmp/esp_j250f && rmdir /tmp/esp_j250f"
```

4. Tap **Reboot → System** in TWRP.

---

## Step 6 — Install Wi-Fi `v1.0.0.256` in Windows RT 8.1

1. Inside Windows RT 8.1, open **Command Prompt as Administrator** and run:

```cmd
mountvol S: /S
xcopy /E /I /Y S:\WiFi256 C:\J250FSetup\WiFi-256
mountvol S: /D
```

2. Open `C:\J250FSetup\WiFi-256\`, right-click **`Install-WiFi-256.cmd`** → **Run as administrator**.
3. **Restart** Windows RT 8.1.
4. Done! Connect to your 2.4 GHz Wi-Fi.

---

## Rollback to Android

Boot into **TWRP** and run:

```powershell
& "<ADB_PATH>" push ".\rt81_remake\backups\j250f_stock_<timestamp>\boot_mmcblk0p23.img" /tmp/stock_boot.img
& "<ADB_PATH>" shell "dd if=/tmp/stock_boot.img of=/dev/block/mmcblk0p23 bs=1048576 && sync && rm -f /tmp/stock_boot.img"
```

Then in TWRP, wipe/format **Cache** and **Data** back to `ext4` (or flash Android), and tap **Reboot → System**.

---

**More reading:** [EXPLAIN_INSTALL_GUIDE.md](EXPLAIN_INSTALL_GUIDE.md) · [TUTORIAL_INSTALL_WIFI_DRIVER.md](TUTORIAL_INSTALL_WIFI_DRIVER.md) · [WHAT_IMPROVE_WIFI_DRIVER.md](WHAT_IMPROVE_WIFI_DRIVER.md) · [TROUBLESHOOTING.md](TROUBLESHOOTING.md)
