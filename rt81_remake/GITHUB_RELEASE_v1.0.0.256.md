# Release Notes — J250F WCN3610 Wi-Fi `v1.0.0.256` (Windows RT 8.1 ARM32)

Qualcomm WCN3610 Native Wi-Fi NDIS 6.40 driver (`NTarm.6.3` / PE `0x01C4`) for **Samsung Galaxy J2 Pro (`SM-J250F` / `j2y18lte`)** running **Windows RT 8.1 Build 9600**, backported from Galaxy J6+ `j6p_wcnss_wifi` `v1.0.0.256`.

## Highlights

- **Peak throughput verified at 34 Mbps** on real `SM-J250F` hardware (`Mu-J250F build-272`).
- **802.11b/g/n HT20 + Short GI + WMM/QoS + IE 50** (RX `144/144` / 72.2 Mbps MCS7, TX MCS6 `r117/m6`).
- **Hardware RX A-MPDU / Block Ack** (`EnableAmpdu=1`, `BA_RX OK win=32` across TIDs `0/1/7`, `rxBM=32`) with 128-entry NBL batching.
- **Fast, clean initialization & switching:** `INIT OK elapsed=140ms`, `err=0/0`, `pois=0`, RX rings `[64,64]`, TX queues `[0,0]`, clean SSID switching (`DISASSOC` → `OID RESET` → `JOIN`).
- **100% pure `cmd.exe` installer (`Install-WiFi-256.cmd`):** Zero PowerShell dependency — completely bypasses Windows RT 8.1 Constrained Language Mode (CLM), auto-installs public cert `J250FWoATestSign.cer`, dynamically locates `ACPI\HNBW0001` class key, and generates a unique `02XXXXXXXXXX` `NetworkAddress` if missing.
- **Binary preserved untouched:** Exact hardware-tested `J250fWifi.sys` (`101,864 B`, SHA-256 `289e3821862b29b7...`) shipped byte-for-byte with matching `J250fWifi.cat` and `J250fWifi.inf`.

## What's Changed vs `0.0.0.243`

- Backported `unkInd` non-poisoning fix, `REPORT_CLEAN_STOP`, `soft_recover`, `drop(meta)` fix, 802.11n HT20, WMM/QoS, IE 50, RX A-MPDU, 128-entry NBL receive pool, replay window security update, and `jw_log.c` (`C:\J250FSetup\wifi_drv.log`).
- Replaced 64-bit DMA copies with 32-bit aligned accesses safe for ARMv7 uncached common buffers.
- Added `Toggle-Ampdu.cmd` (pure `cmd.exe`) to switch `EnableAmpdu` between `1` and `0`.
- Dropped PowerShell `.ps1` scripts from the installer package due to Windows RT 8.1 CLM.
- Kept `ACPI\HNBW0001`, service `J250fWifi`, `WRSC`, and `0xD9000000` handoff contract unchanged (with `_CRS` fallback).

## Quick Install / Upgrade

1. Extract `j250f-rt81-wcnss-wifi-v1.0.0.256-release.zip` on Windows RT 8.1 (with `testsigning on` and `ACPI\HNBW0001` active from the 4 `J250F-WCNSS-*.bin` ESP payloads).
2. Right-click **`Install-WiFi-256.cmd`** → **Run as administrator**.
3. **If upgrading from `0.0.0.243` (`HienoB` → `datanonymus`)** and Device Manager keeps `0.0.0.243` bound, open `devmgmt.msc` → **Network adapters** → **Update Driver Software...** → **Browse my computer** → point to the extracted folder to bind **`1.0.0.256`**.
4. **Restart Windows RT 8.1** once.

## Known Issues

- **"Disable device" button is grayed out in Device Manager:** Caused by missing `Method (_DIS, 0, NotSerialized)` in `Mu-J250F build-272`'s `J250WIFI` ACPI SSDT (`HNBW0001`), not by `J250fWifi.sys`. Disconnect/toggle Wi-Fi via Windows Networks flyout (`netsh wlan disconnect`) or test in `ncpa.cpl`.
- **2.4 GHz only** (WCN3610 hardware limitation).

## Credits

- **bargmy / HienoB** — `J250_Windows_Drivers` (`0.0.0.243`) and `Mu-J250F` UEFI Rev-7 handoff.
- **datanonymus** — Galaxy J6+ `v1.0.0.256` upgrades, ARM32 Windows RT 8.1 backport, and CLM-safe installer.

## SHA-256 Checksums

| File | Size (bytes) | SHA-256 |
| --- | ---: | --- |
| `j250f-rt81-wcnss-wifi-v1.0.0.256-release.zip` | 97102 | `5492defc3eebb2b1c8c4213e0bea54d1d5fcb0ba4b4b64a904b24b874380ff73` |
| `J250fWifi.sys` | 101864 | `289e3821862b29b75be5fa3f14e995e7562c5cc5bc371ccd7c9d9780595b995e` |
| `J250fWifi.inf` | 1948 | `38c36187b0490313407ad22a27eb5a321631c25a247598e67ae1148ff4fe7525` |
| `J250fWifi.cat` | 2038 | `23744f7d8c712f012c5d10101db7d4a30b538463829f034bfe0919f191387531` |
| `J250FWoATestSign.cer` | 818 | `b11da9f96a131096b31c9b8546f7bbeb9b3c17c4cfdc53fd4344d9c8f8baf43b` |
| `Install-WiFi-256.cmd` | 9827 | `cbbae95d21b290eace01734eb8bc8ec0d21c6413cbb43c39c5df778cdd751a1b` |
| `Toggle-Ampdu.cmd` | 1097 | `6373fceda733ad7ae21667b89f9f694bb8fb3f8b53ec233e142bac2b4fc42443` |
| `LICENSE` | 35823 | `230184f60bae2feaf244f10a8bac053c8ff33a183bcc365b4d8b876d2b7f4809` |
| `README.md` | 9217 | `caba960ad248987681f8ef34c9a149abed5e66f7ebddee7691b1f5371f8ef3d5` |
