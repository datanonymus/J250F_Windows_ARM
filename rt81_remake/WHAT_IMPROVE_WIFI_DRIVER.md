# What Improved in Wi-Fi Driver `v1.0.0.256` (vs `0.0.0.243`)

Summary of performance, stability, architecture, and installer improvements in **`J250fWifi.sys` `v1.0.0.256`** (ARM32 / Windows RT 8.1 / NDIS 6.40) for **Samsung Galaxy J2 Pro (`SM-J250F`)**, backported from Galaxy J6+ (`j6p_wcnss_wifi` `v1.0.0.256`).

---

## Real-Hardware Benchmark (`SM-J250F`, Windows RT 8.1 Build 9600, `Mu-J250F build-272`)

| Metric | Verified Result |
| --- | --- |
| Driver Binary | `J250fWifi.sys` (`101,864 B`, PE `0x01C4` ARMNT, `NATIVE 6.3`, NDIS 6.40) |
| Peak Throughput | **34 Mbps** |
| Initialization Time | **`INIT OK elapsed=140ms`** |
| PHY / Mode | **802.11b/g/n** 2.4 GHz, 1x1 **HT20**, Short GI (`sgi20=1`, `Enable11n=1`) |
| Negotiated Link Rates | RX `144/144` (**72.2 Mbps** MCS7), TX **MCS6** (`r117/m6`) |
| RX Aggregation | Hardware **RX A-MPDU / Block Ack** (`EnableAmpdu=1`, `BA_RX OK win=32` on TIDs `0/1/7`, `rxBM=32`) |
| Health / Error Counters | `err=0/0`, `stOid=0`, `lkOid=0`, `pois=0`, RX rings full `[64,64]`, TX queues `[0,0]` |
| AP / Network Switching | Clean `DISASSOC` → `OID RESET` → `JOIN` without reboot |

---

## Side-by-Side Comparison (`0.0.0.243` vs `v1.0.0.256`)

| Area | Upstream `0.0.0.243` (`HienoB`) | Fork `v1.0.0.256` (`datanonymus`) |
| --- | --- | --- |
| Wi-Fi Standard | `802.11b/g` only (no HT20) | **`802.11b/g/n` HT20 + Short GI + WMM/QoS + IE 50** |
| RX A-MPDU (Block Ack) | Not supported | **Hardware RX A-MPDU (`EnableAmpdu=1`, `win=32`, TIDs `0/1/7`)** |
| NDIS Receive Path | Single synchronous `ReceiveNbl` | **128-entry NBL pool with batched indication (`rxBM=32`)** |
| QoS Data Frames (`0x0288`) | Dropped | **Accepted & processed** |
| Large MTU `drop(meta)` | Valid frames dropped by strict metadata filter | **Fixed** |
| Unsolicited SMD Indications (`unkInd=312`) | Permanently poisoned radio until reboot | **Safely handled without poisoning (`pois=0`)** |
| PnP Restart / Disable→Enable | One-shot handoff lockout (`Code 10`) | **`REPORT_CLEAN_STOP` + `soft_recover`** |
| Security Replay Protection | Basic last-PN check | **64-bit sliding replay window per TID** |
| ARMv7 Uncached DMA Copies | 64-bit `LDRD`/`STRD` volatile access risk | **Naturally aligned 32-bit DMA copies** |
| MAC Address Resolution | Hard-failed `Code 10` if Registry MAC missing | **3-tier fallback:** Registry → UEFI handoff TLV → placeholder |
| Runtime Diagnostics | `DbgPrintEx` only | **Lightweight `PASSIVE_LEVEL` logger (`C:\J250FSetup\wifi_drv.log`, 128 KB cap, fail-safe)** |
| Installer Compatibility | `Install-WiFi-243.cmd` hardcoded `\0000`; `.ps1` blocked by RT 8.1 CLM | **100% pure `cmd.exe` `Install-WiFi-256.cmd` + `Toggle-Ampdu.cmd` (CLM-safe, dynamic class lookup, auto-cert, auto `02XXXXXXXXXX` MAC)** |
| Hardware Contract | `ACPI\HNBW0001`, `J250fWifi`, `WRSC`, `0xD9000000` | **Preserved 100%** (with dynamic `_CRS` fallback) |

---

## Detailed Improvement Notes

### Performance & Throughput
- **802.11n HT20 + Short GI (`sgi20=1`) + WMM/QoS:** Unlocks MCS0–7 link rates on 2.4 GHz (RX up to 72.2 Mbps, TX verified at MCS6).
- **IE 50 (`Extended Supported Rates`):** Fixes Android SoftAPs throttling legacy stations down to 11 Mbps.
- **Hardware RX A-MPDU / Block Ack + 128-entry NBL receive batching:** Greatly reduces per-packet overhead and boosts real-world peak speed to **34 Mbps**.
- **Configurable flags:** `Enable11n` and `EnableAmpdu` live under `HKLM\SYSTEM\CurrentControlSet\Services\J250fWifi\Parameters` (switch `EnableAmpdu` easily with `Toggle-Ampdu.cmd`).

### Stability & ARM32 Safety
- **Non-poisoning unsolicited indications (`unkInd=312`):** Async firmware messages no longer trigger permanent radio death.
- **`REPORT_CLEAN_STOP` & `soft_recover`:** Clean teardown and recovery across AP switches, `OID RESET`, and driver restarts.
- **ARMv7 uncached DMA safety:** Replaced 64-bit DMA buffer copies in `wcnss_dma_engine.c` and `wcnss_radio.c` with naturally aligned 32-bit accesses.
- **Compile-time ABI verification (`arm32_abi_asserts.c`):** Asserts `sizeof(void*) == 4`, `ULONG_PTR == 4`, and NDIS 6.40 struct sizes; passed `verify_imports()` against Windows RT 8.1 `ntoskrnl.exe` (37 imports), `ndis.sys` (19 imports), and `hal.dll` (1 import) with zero Windows 10-only APIs.
- **Fail-safe logging (`jw_log.c`):** Caps `C:\J250FSetup\wifi_drv.log` at 128 KB and buffers harmlessly if `C:\J250FSetup\` does not exist.

### Installer & UX
- **`Install-WiFi-256.cmd`:** Pure `cmd.exe` (no PowerShell / CLM errors), uses `whoami /groups | find "S-1-16-12288"` instead of `net session`, imports `J250FWoATestSign.cer` into `Root` + `TrustedPublisher` via `certutil.exe`, resolves `ACPI\HNBW0001` dynamically (never hardcodes `\0000`), preserves any existing `NetworkAddress`, or generates a random locally-administered `02XXXXXXXXXX` address (excluding firmware test MAC `024A32353001`).

---

## Known Issues & Technical Notes

- **"Disable device" button is grayed out in Device Manager:** Verified root cause is missing `Method (_DIS, 0, NotSerialized)` in `Mu-J250F build-272`'s `J250WIFI` ACPI SSDT (`HNBW0001`), causing `acpi.sys` PDO to set `PNP_DEVICE_NOT_DISABLEABLE` — **not** a bug in `J250fWifi.sys`. Workaround: `netsh wlan disconnect` / Windows Networks flyout / `ncpa.cpl`.
- **2.4 GHz band only:** Hardware limitation of Qualcomm WCN3610.
- **ARMv7 DMA barrier note:** `JwBarrier()` uses `__dmb(_ARM_BARRIER_SY)` paired with Windows ARMNT `WRITE_REGISTER_ULONG` around doorbell/DXE MMIO writes; stable under verified tests (`err=0/0`, `pois=0`, 34 Mbps).

---

## Credits

- **bargmy / HienoB** — Original `J250_Windows_Drivers` (`0.0.0.243`) and `Mu-J250F` UEFI Rev-7 handoff.
- **datanonymus** — Galaxy J6+ `v1.0.0.256` upgrades, ARM32 Windows RT 8.1 backport, and CLM-safe installer.

**See also:** [TUTORIAL_INSTALL_WIFI_DRIVER.md](TUTORIAL_INSTALL_WIFI_DRIVER.md) · [GITHUB_RELEASE_v1.0.0.256.md](GITHUB_RELEASE_v1.0.0.256.md) · [TROUBLESHOOTING.md](TROUBLESHOOTING.md)
