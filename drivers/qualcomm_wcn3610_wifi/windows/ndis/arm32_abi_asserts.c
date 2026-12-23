/* SPDX-License-Identifier: GPL-3.0-only */
/* arm32_abi_asserts.c - compile-time ARM32 (ARMNT) / NT 6.3 ABI checks for the J250F Wi-Fi miniport. */
#include "J250fWifi.h"

_Static_assert(sizeof(void *) == 4, "ARM32 pointer must be 4 bytes");
_Static_assert(sizeof(ULONG_PTR) == 4, "ARM32 ULONG_PTR must be 4 bytes");
_Static_assert(sizeof(uintptr_t) == 4, "ARM32 uintptr_t must be 4 bytes");
_Static_assert(sizeof(size_t) == 4, "ARM32 size_t must be 4 bytes");
_Static_assert(sizeof(LONG) == 4 && sizeof(ULONG) == 4, "LONG/ULONG must be 4 bytes");
_Static_assert(sizeof(ULONGLONG) == 8 && sizeof(LARGE_INTEGER) == 8, "64-bit scalars must be 8 bytes");
_Static_assert(sizeof(PHYSICAL_ADDRESS) == 8, "PHYSICAL_ADDRESS must be 8 bytes");
_Static_assert(sizeof(DOT11_MAC_ADDRESS) == 6, "DOT11_MAC_ADDRESS must be 6 bytes");
/* Handoff page: report[] is uint32_t words only (no pointers), identical on UEFI AArch32/Win RT. */
_Static_assert(sizeof(uint32_t) == 4, "uint32_t must be 4 bytes");
/* NDIS 6.40 object headers are packed 4-byte structures on every architecture. */
_Static_assert(sizeof(NDIS_OBJECT_HEADER) == 4, "NDIS_OBJECT_HEADER must be 4 bytes");