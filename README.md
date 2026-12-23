> **Fork Notice (`datanonymus`):** This fork of [`bargmy/J250_Windows_Drivers`](https://github.com/bargmy/J250_Windows_Drivers) keeps all original work and credits by **bargmy / HienoB** (paired with [`bargmy/kernel_samsung_msm8917_UEFI`](https://github.com/bargmy/kernel_samsung_msm8917_UEFI)) and adds two major upgrades for **Samsung Galaxy J2 Pro (`SM-J250F` / `j2y18lte`)** on **Windows RT 8.1 ARM32**:
>
> 1. **Qualcomm WCN3610 Wi-Fi `v1.0.0.256` ([`drivers/qualcomm_wcn3610_wifi/`](drivers/qualcomm_wcn3610_wifi/README.md)):** Backported from Galaxy J6+ (`j6p_wcnss_wifi` `v1.0.0.256`) with **802.11n HT20, WMM/QoS, IE 50, hardware RX A-MPDU (`BA_RX win=32`), 32-bit ARMv7 DMA safety, `unkInd` / `REPORT_CLEAN_STOP` / `soft_recover` stability fixes**, verified at **34 Mbps peak** on real `SM-J250F` hardware. Includes a **pure `cmd.exe` installer** ([`Install-WiFi-256.cmd`](drivers/qualcomm_wcn3610_wifi/windows/ndis/Install-WiFi-256.cmd)) that bypasses **Windows RT 8.1 PowerShell Constrained Language Mode (CLM)**.
> 2. **Windows RT 8.1 Installation Remake ([`rt81_remake/`](rt81_remake/INSTALL_GUIDE.md)):** Streamlined single-stage, zero-OTG offline VHD deployment scripts (no WinPE stage, removes Win11 DiskPart MSR shift, drain-before-FIN streaming, no `conv=notrunc`, no `adb reboot`), full step-by-step **[Installation Guide](rt81_remake/INSTALL_GUIDE.md)**, **[Troubleshooting Guide](rt81_remake/TROUBLESHOOTING.md)**, and **[GitHub Release Notes (`v1.0.0.256`)](rt81_remake/GITHUB_RELEASE_v1.0.0.256.md)**.
>
> - **[Already on upstream `bargmy` Windows RT 8.1? Upgrade to Wi-Fi `v1.0.0.256` without reinstalling](rt81_remake/INSTALL_GUIDE.md#already-on-upstream-bargmy-windows-rt-81-upgrade-without-reinstalling)**

---

# J250_Windows_Drivers
ARM32 based Windows drivers for Samsung Galaxy J2 Pro 2018 ( Booted windows through Project Mu )

# Status

- WIFI = WORKING
- Touchscreen = WORKING
- Audio = WORKING, **GLITCHY**
- EMMC FILTERER = WORKING
- PHYSICAL BUTTONS = WORKING
- [Qualcomm Adreno 308 GPU](drivers/qualcomm_adreno_308/) = **INCOMPLETE. Hardware acceleration does not work yet.**
- other drivers are not implemented yet
