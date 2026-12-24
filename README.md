> **Fork Notice (`datanonymus`):** This fork of [`bargmy/J250_Windows_Drivers`](https://github.com/bargmy/J250_Windows_Drivers) keeps all original work and credits by **bargmy / HienoB** (paired with [`bargmy/kernel_samsung_msm8917_UEFI`](https://github.com/bargmy/kernel_samsung_msm8917_UEFI)) and adds **Qualcomm WCN3610 Wi-Fi `v1.0.0.256` (34 Mbps peak, 802.11n HT20, RX A-MPDU, CLM-safe pure-`cmd.exe` installer)** plus a streamlined **Windows RT 8.1 Installation Remake**.
>
> ### Guides & Documentation
> | Guide | Purpose |
> | --- | --- |
> | **[INSTALL_GUIDE.md](rt81_remake/INSTALL_GUIDE.md)** | Ultra-simple step-by-step Windows RT 8.1 installation commands |
> | **[EXPLAIN_INSTALL_GUIDE.md](rt81_remake/EXPLAIN_INSTALL_GUIDE.md)** | Full technical explanation, partition layout, provenance & safety rationale |
> | **[TUTORIAL_INSTALL_WIFI_DRIVER.md](rt81_remake/TUTORIAL_INSTALL_WIFI_DRIVER.md)** | Already on `bargmy` Windows RT 8.1? Upgrade to Wi-Fi `v1.0.0.256` without reinstalling |
> | **[WHAT_IMPROVE_WIFI_DRIVER.md](rt81_remake/WHAT_IMPROVE_WIFI_DRIVER.md)** | Full `0.0.0.243` → `v1.0.0.256` comparison & real-hardware 34 Mbps benchmarks |
> | **[TROUBLESHOOTING.md](rt81_remake/TROUBLESHOOTING.md)** | CLM, grayed-out Disable button, TWRP NTFS, upgrade & Code 52 fixes |
> | **[GITHUB_RELEASE_v1.0.0.256.md](rt81_remake/GITHUB_RELEASE_v1.0.0.256.md)** | Release notes & SHA-256 checksums for `v1.0.0.256` |
> | **[drivers/qualcomm_wcn3610_wifi/README.md](drivers/qualcomm_wcn3610_wifi/README.md)** | Wi-Fi driver source overview & installer scripts |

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

## Credits & Acknowledgments

- **[bargmy](https://github.com/bargmy)** — `J250_Windows_Drivers` (WCN3610 Wi-Fi driver foundation) and MSM8917 UEFI / PIL reference (`kernel_samsung_msm8917_UEFI`).
- **[Project Silicium / Mu-Silicium](https://github.com/Project-Silicium/Mu-Silicium)** — UEFI framework and MSM8917 ACPI templates.
- **[dattvo](https://github.com/dattvo)** — Because he lent me his Antigravity account while mine had run out of usage quota.
- **AI Agent Collaboration** — Developed transparently with AI coding agent assistance for cross-compilation debugging, disassembly verification, PE/COFF binary auditing, and documentation.
