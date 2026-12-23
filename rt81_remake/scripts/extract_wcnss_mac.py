#!/usr/bin/env python3
"""Extract the 2,108-byte stock SM-J250F WCNSS MAC-start TLV payload."""
import hashlib
import pathlib
import re
import sys

EXPECTED_LEN = 2108
EXPECTED_SHA256 = "40845da8fff56ae4fb83f65be6fa5488fb2fb313e69add5e0b2f442a6fd8c0f8"


def main() -> int:
    if len(sys.argv) != 3:
        print(f"Usage: {sys.argv[0]} <wcnss_expected_config.h> <output.bin>", file=sys.stderr)
        return 2
    header = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
    match = re.search(r"expected_config\s*\[\s*2108\s*\]\s*=\s*\{(.*?)\}\s*;", header, re.S)
    if not match:
        raise SystemExit("Expected 2108-byte expected_config array not found")
    tokens = [part.strip() for part in match.group(1).split(",") if part.strip()]
    if not all(re.fullmatch(r"0x[0-9A-Fa-f]{2}", item) for item in tokens):
        raise SystemExit("Unexpected array contents in wcnss_expected_config.h")
    data = bytes(int(item, 16) for item in tokens)
    digest = hashlib.sha256(data).hexdigest()
    if len(data) != EXPECTED_LEN or digest != EXPECTED_SHA256:
        raise SystemExit(
            f"MAC-start payload mismatch: len={len(data)} sha256={digest} (expected {EXPECTED_LEN}, {EXPECTED_SHA256})"
        )
    output = pathlib.Path(sys.argv[2])
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_bytes(data)
    print(f"OK: {output} ({len(data)} B, sha256={digest})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
