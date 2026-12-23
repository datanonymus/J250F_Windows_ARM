# Qualcomm WCN3610 Native Wi-Fi Driver for Samsung Galaxy J2 Pro (`SM-J250F`)

**Current version in this fork: `v1.0.0.256` (ARM32 / Windows RT 8.1 / NDIS 6.40)**

Backport of the Galaxy J6+ (`j6p_wcnss_wifi` `v1.0.0.256`) stability fixes, **802.11n HT20**, **WMM/QoS**, and **hardware RX A-MPDU** upgrades onto [`bargmy`](https://github.com/bargmy/J250_Windows_Drivers)'s `Build 243` baseline, preserving the `Mu-J250F` Rev-7 ACPI live-handoff contract (`ACPI\HNBW0001`, `J250fWifi`, `WRSC`).

## Real-Hardware Verification (`SM-J250F`, Windows RT 8.1 Build 9600)

- **Peak throughput:** **34 Mbps** (2.4 GHz 1x1 HT20, Short GI `sgi20=1`, RX `144/144` / 72.2 Mbps MCS7, TX MCS6 `r117/m6`).
- **RX aggregation:** Hardware RX A-MPDU / Block Ack (`EnableAmpdu=1`, `BA_RX OK win=32` on TIDs `0/1/7`, `rxBM=32`) with a 128-entry NBL receive pool.
- **Initialization & stability:** `INIT OK elapsed=140ms`, `err=0/0`, `stOid=0`, `lkOid=0`, `pois=0`, clean AP switching without reboot, and 32-bit aligned DMA copies safe for ARMv7 uncached common buffers.
- **Key fixes over `0.0.0.243`:** `unkInd` non-poisoning fix, `REPORT_CLEAN_STOP`, `soft_recover`, `drop(meta)` fix, IE 50 (`Extended Supported Rates`), security replay window update, 3-tier MAC resolution, and `PASSIVE_LEVEL` logging to `C:\J250FSetup\wifi_drv.log`.

## Requirements

- Matching [`Mu-J250F`](https://github.com/bargmy/kernel_samsung_msm8917_UEFI) UEFI (`build-272`) with `ACPI\HNBW0001` and the 4 `J250F-WCNSS-*.bin` payloads staged on the FAT32 ESP (`mmcblk0p46`).
- Windows RT 8.1 ARM32 with `testsigning on` and `nointegritychecks on`.
- 2.4 GHz band only (WCN3610 hardware limitation), channels 1–11, Open / WPA2-Personal CCMP.

## Installation (`v1.0.0.256`, CLM-Safe Pure `cmd.exe`)

> [!IMPORTANT]
> Do **not** run `.ps1` scripts (such as legacy `Set-J250fWifiAddress.ps1`) on stock Windows RT 8.1 — they are blocked by **PowerShell Constrained Language Mode (CLM)**. Use the pure `cmd.exe` installer instead.

1. Download and extract `j250f-rt81-wcnss-wifi-v1.0.0.256-release.zip` from **GitHub Releases** (see [Release Notes & SHA-256 Checksums](../../rt81_remake/GITHUB_RELEASE_v1.0.0.256.md)).
2. Right-click [`Install-WiFi-256.cmd`](windows/ndis/Install-WiFi-256.cmd) → **Run as administrator**.
   - Installs public cert `J250FWoATestSign.cer` into `Root` and `TrustedPublisher`, stages `J250fWifi.inf` via `pnputil.exe -i -a`, dynamically resolves the `ACPI\HNBW0001` Net class key, and preserves or generates a unique locally-administered `02XXXXXXXXXX` `NetworkAddress`.
3. If upgrading from `0.0.0.243` (`HienoB` → `datanonymus`) and Device Manager keeps `0.0.0.243` bound, open `devmgmt.msc` → **Network adapters** → **Update Driver Software...** → browse to the extracted folder to bind **`1.0.0.256`**.
4. **Restart Windows RT 8.1** once.

- Optional: run [`Toggle-Ampdu.cmd`](windows/ndis/Toggle-Ampdu.cmd) as Administrator to toggle `EnableAmpdu` (`1 <-> 0`).
- Full OS setup & ESP staging walkthrough: **[Installation Guide](../../rt81_remake/INSTALL_GUIDE.md)** and **[Troubleshooting](../../rt81_remake/TROUBLESHOOTING.md)**.

## Known Issues

- **"Disable device" grayed out in Device Manager:** Caused by missing `Method (_DIS, 0, NotSerialized)` in `Mu-J250F build-272`'s `J250WIFI` ACPI SSDT (`HNBW0001`), not by `J250fWifi.sys`. See [TROUBLESHOOTING.md](../../rt81_remake/TROUBLESHOOTING.md#2-disable-device-button-is-grayed-out-in-device-manager).

## Building from Source

- Requires Python 3, LLVM/Clang (`armv7-pc-windows-msvc`) + `ld.lld`, WDK kernel headers, and your own Windows RT 8.1 ARM32 reference binaries (`ntoskrnl.exe`, `ndis.sys`, `hal.dll`) — none of these Microsoft binaries are distributed in this repository.
- See the build scripts under `tools/` (including `tools/build_native.py` from upstream and the `v1.0.0.256` ARM32 build/packaging scripts if present) and `tools/test_host.py` for host unit tests.

## Upstream Baseline (`Build 243` by `bargmy / HienoB`)

This driver builds directly on `bargmy`'s `Build 243` (`0.0.0.243`) NDIS 6.40 miniport, which introduced Linux `wcn36xx` JOIN power propagation, BSSID tracking across channel changes, and auth retry teardown on `SM-J250F`. Any legacy `243` archive retained in this directory is kept strictly as an upstream reference/rollback baseline.