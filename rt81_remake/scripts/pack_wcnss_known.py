#!/usr/bin/env python3
"""
Pack stock SM-J250F WCNSS firmware (wcnss.mdt + wcnss.b00..b12) into the
exact JWN2 container (J250F-WCNSS-TRIAL.bin, 6,608,048 B) required by
Mu-J250F build-272.

Supports either:
  1) Directory containing extracted wcnss.mdt and wcnss.bXX files:
       pack_wcnss_known.py <wcnss_dir> <output.bin>
  2) Direct pure-Python FAT16/FAT32 extraction from apnhlos_mmcblk0p43.img:
       pack_wcnss_known.py --from-apnhlos <apnhlos.img> <output.bin>
"""
import argparse
import hashlib
from pathlib import Path
import struct
import sys

EXPECTED_SIZE = 6608048
KNOWN_SHA256S = {
    "53b5fe6616f0627da3fc3a23ef1fccf019c1557bb45dd868845a206f8fc1c65a": "J250FXWU2ATL1 reference",
    "315588e22183ce863a232c7e9e85a7102e0aace708826edf5e188f41e09b3dea": "verified SM-J250F stock build",
}


def check(condition: bool, message: str) -> None:
    if not condition:
        raise SystemExit(message)


def _fat_parse_dir(buf: bytes, start_off: int, is_fat16_root: bool, fat_read_chain):
    entries = {}
    i = 0
    while i + 32 <= len(buf):
        ent = buf[i : i + 32]
        i += 32
        first = ent[0]
        if first == 0x00:
            break
        if first == 0xE5:
            continue
        attr = ent[11]
        if attr == 0x0F:  # LFN entry
            continue
        if attr & 0x08:  # volume label
            continue
        name = ent[0:8].decode("ascii", errors="ignore").rstrip(" ")
        ext = ent[8:11].decode("ascii", errors="ignore").rstrip(" ")
        full = f"{name}.{ext}".lower() if ext else name.lower()
        clus_hi = struct.unpack_from("<H", ent, 20)[0]
        clus_lo = struct.unpack_from("<H", ent, 26)[0]
        clus = (clus_hi << 16) | clus_lo
        size = struct.unpack_from("<I", ent, 28)[0]
        entries[full] = (attr, clus, size)
    return entries


def extract_wcnss_from_apnhlos(img_path: Path) -> dict[str, bytes]:
    """Minimal read-only FAT16/FAT32 extractor for image/wcnss.* inside APNHLOS."""
    data = img_path.read_bytes()
    check(len(data) >= 512, "APNHLOS image too small")
    bytes_per_sec = struct.unpack_from("<H", data, 11)[0]
    sec_per_clus = data[13]
    rsvd_sec = struct.unpack_from("<H", data, 14)[0]
    num_fats = data[16]
    root_ent_cnt = struct.unpack_from("<H", data, 17)[0]
    tot_sec_16 = struct.unpack_from("<H", data, 19)[0]
    fat_sz_16 = struct.unpack_from("<H", data, 22)[0]
    tot_sec_32 = struct.unpack_from("<I", data, 32)[0]
    check(bytes_per_sec in (512, 1024, 2048, 4096) and sec_per_clus > 0 and num_fats > 0,
          "APNHLOS does not look like a valid FAT16/FAT32 image")

    fat_sz = fat_sz_16 if fat_sz_16 != 0 else struct.unpack_from("<I", data, 36)[0]
    root_dir_secs = ((root_ent_cnt * 32) + (bytes_per_sec - 1)) // bytes_per_sec
    first_data_sec = rsvd_sec + (num_fats * fat_sz) + root_dir_secs
    tot_sec = tot_sec_16 if tot_sec_16 != 0 else tot_sec_32
    data_sec = max(0, tot_sec - first_data_sec)
    count_clusters = data_sec // sec_per_clus if sec_per_clus else 0
    is_fat32 = (fat_sz_16 == 0) or (count_clusters >= 65525)
    fat_off = rsvd_sec * bytes_per_sec
    clus_bytes = sec_per_clus * bytes_per_sec

    def next_cluster(clus: int) -> int:
        if is_fat32:
            off = fat_off + clus * 4
            if off + 4 > len(data):
                return 0x0FFFFFFF
            return struct.unpack_from("<I", data, off)[0] & 0x0FFFFFFF
        else:
            off = fat_off + clus * 2
            if off + 2 > len(data):
                return 0xFFFF
            return struct.unpack_from("<H", data, off)[0]

    def is_eoc(val: int) -> bool:
        return val >= 0x0FFFFFF8 if is_fat32 else val >= 0xFFF8

    def read_chain(start_clus: int, max_bytes: int | None = None) -> bytes:
        out = bytearray()
        clus = start_clus
        seen = set()
        while clus >= 2 and not is_eoc(clus) and clus not in seen:
            seen.add(clus)
            sec = first_data_sec + (clus - 2) * sec_per_clus
            off = sec * bytes_per_sec
            if off >= len(data):
                break
            chunk = data[off : off + clus_bytes]
            out.extend(chunk)
            if max_bytes is not None and len(out) >= max_bytes:
                return bytes(out[:max_bytes])
            clus = next_cluster(clus)
        return bytes(out[:max_bytes]) if max_bytes is not None else bytes(out)

    if is_fat32:
        root_clus = struct.unpack_from("<I", data, 44)[0]
        root_buf = read_chain(root_clus)
    else:
        root_off = (rsvd_sec + num_fats * fat_sz) * bytes_per_sec
        root_buf = data[root_off : root_off + root_dir_secs * bytes_per_sec]

    root_entries = _fat_parse_dir(root_buf, 0, not is_fat32, read_chain)
    check("image" in root_entries and (root_entries["image"][0] & 0x10),
          "Could not find 'image/' directory inside APNHLOS FAT image")
    _, img_clus, _ = root_entries["image"]
    img_entries = _fat_parse_dir(read_chain(img_clus), 0, False, read_chain)

    files: dict[str, bytes] = {}
    for fname, (attr, clus, size) in img_entries.items():
        if attr & 0x10:
            continue
        if fname == "wcnss.mdt" or (fname.startswith("wcnss.b") and len(fname) == 9):
            raw = read_chain(clus, size)
            check(len(raw) == size, f"Truncated {fname} in APNHLOS (got {len(raw)}, expected {size})")
            files[fname] = raw

    check("wcnss.mdt" in files, "wcnss.mdt not found in APNHLOS image/")
    return files


def pack_files(files: dict[str, bytes], output: Path, strict_hash: bool = False) -> None:
    mdt = files["wcnss.mdt"]

    def u16(offset: int) -> int:
        return struct.unpack_from("<H", mdt, offset)[0]

    def u32(offset: int) -> int:
        return struct.unpack_from("<I", mdt, offset)[0]

    check(52 <= len(mdt) <= 65536, "Invalid MDT length")
    check(mdt[:7] == b"\x7fELF\x01\x01\x01", "Expected little-endian ELF32 MDT")
    check(u16(40) == 52 and u16(42) == 32, "Unexpected ELF header sizes")
    entry, phoff, count = u32(24), u32(28), u16(44)
    check(0 < count <= 128 and 52 <= phoff <= len(mdt), "Invalid ELF table")
    check(count * 32 <= len(mdt) - phoff, "Truncated ELF table")

    segments = []
    for index in range(count):
        kind, _, _, address, filesz, memsz, flags, alignment = struct.unpack_from(
            "<8I", mdt, phoff + index * 32
        )
        if kind != 1 or ((flags >> 24) & 7) == 2 or not (filesz or memsz):
            continue
        check(memsz > 0 and filesz <= memsz, "Invalid load segment sizes")
        check(address + memsz <= 0xFFFFFFFF, "Segment address overflow")
        check(not alignment or alignment & (alignment - 1) == 0, "Invalid segment alignment")
        segments.append((index, address, filesz, memsz, alignment, (flags >> 27) & 1))

    check(bool(segments), "No load segments")
    check(len({segment[5] for segment in segments}) == 1, "Mixed relocation modes")
    minimum = min(segment[1] for segment in segments)
    limit = max(segment[1] + segment[3] for segment in segments)
    check(minimum % 4096 == 0, "Unaligned load image")
    check(any(s[1] <= entry < s[1] + s[3] for s in segments), "Entry outside load image")
    base = 0x8DA00000 if segments[0][5] else minimum
    size = (limit - minimum + 4095) & ~4095
    relocated_entry = base + entry - minimum
    check(0x8DA00000 <= base < 0x8E100000, "Image base outside reserved region")
    check(0 < size <= 0x8E100000 - base, "Image exceeds reserved region")
    check(
        (base, size, relocated_entry) == (0x8DA00000, 0x644000, 0x8DA0191C),
        f"Unexpected WCNSS load layout: base={base:#x} size={size:#x} entry={relocated_entry:#x}",
    )

    flat = bytearray(size)
    ranges = []
    for index, address, filesz, memsz, alignment, _ in segments:
        destination = base + address - minimum
        check(not alignment or ((destination ^ address) & (alignment - 1)) == 0,
              "Relocation breaks alignment")
        check(all(destination >= end or start >= destination + memsz for start, end in ranges),
              "Overlapping load segments")
        ranges.append((destination, destination + memsz))
        if filesz:
            seg_name = f"wcnss.b{index:02d}"
            check(seg_name in files, f"Missing segment file {seg_name}")
            data = files[seg_name]
            check(len(data) == filesz, f"Wrong size for {seg_name}: {len(data)} != {filesz}")
            offset = destination - base
            flat[offset : offset + filesz] = data

    package = struct.pack("<4s4I", b"JWN2", len(mdt), base, size, relocated_entry) + mdt + flat
    digest = hashlib.sha256(package).hexdigest()
    check(len(package) == EXPECTED_SIZE, f"Unexpected JWN2 size: {len(package)} != {EXPECTED_SIZE}")
    if digest in KNOWN_SHA256S:
        label = KNOWN_SHA256S[digest]
        output.parent.mkdir(parents=True, exist_ok=True)
        output.write_bytes(package)
        print(f"OK (known stock build: {label}): {output} ({len(package)} B, sha256={digest})")
        return
    if strict_hash:
        raise SystemExit(
            f"Strict hash check failed: {digest} is not in known SM-J250F builds ({list(KNOWN_SHA256S.keys())})"
        )
    print(
        f"WARN: SHA-256 differs from the 2 recorded stock builds "
        f"(normal for other regional SM-J250F apnhlos revisions): {digest}"
    )
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_bytes(package)
    print(f"OK: {output} ({len(package)} B, sha256={digest})")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--from-apnhlos", metavar="APNHLOS_IMG", help="Extract image/wcnss.* directly from APNHLOS FAT image.")
    ap.add_argument("--strict-hash", action="store_true", help="Fail unless SHA-256 matches a known recorded stock build.")
    ap.add_argument("source", nargs="?", help="Directory with wcnss.mdt and wcnss.bXX (when --from-apnhlos is not used).")
    ap.add_argument("output", help="Output path for J250F-WCNSS-TRIAL.bin")
    args = ap.parse_args()

    out = Path(args.output)
    if args.from_apnhlos:
        files = extract_wcnss_from_apnhlos(Path(args.from_apnhlos))
    else:
        if not args.source:
            ap.error("Provide <wcnss_dir> or --from-apnhlos <apnhlos.img>")
        src_dir = Path(args.source)
        files = {p.name.lower(): p.read_bytes() for p in src_dir.iterdir() if p.is_file()}
        check("wcnss.mdt" in files, f"wcnss.mdt not found in {src_dir}")
    pack_files(files, out, strict_hash=args.strict_hash)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
