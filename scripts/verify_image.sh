#!/usr/bin/env bash
set -euo pipefail

# 构建后门禁校验：验证压缩完整性、MBR 分区边界（兼容现网 eMMC 分区表）与 fwtool 元数据
IMG_DIR="${1:-}"
if [ -z "$IMG_DIR" ] || [ ! -d "$IMG_DIR" ]; then
    echo "Usage: $0 <image-output-dir>" >&2
    exit 2
fi

IMG_FILE="$(find "$IMG_DIR" -maxdepth 2 -type f -name '*phicomm_n1*sysupgrade.img.gz' | head -n 1 || true)"
if [ -z "$IMG_FILE" ]; then
    IMG_FILE="$(find "$IMG_DIR" -maxdepth 2 -type f -name '*n1*sysupgrade.img.gz' | head -n 1 || true)"
fi

if [ -z "$IMG_FILE" ] || [ ! -f "$IMG_FILE" ]; then
    echo "[FAIL] No N1 sysupgrade.img.gz found in $IMG_DIR" >&2
    find "$IMG_DIR" -maxdepth 3 -ls >&2 || true
    exit 1
fi

echo "[CHECK] Found image: $IMG_FILE"
rc=0
gzip -t "$IMG_FILE" || rc=$?
if [ "$rc" -ne 0 ] && [ "$rc" -ne 2 ]; then
    echo "[FAIL] gzip integrity failed with exit code $rc" >&2
    exit "$rc"
fi
echo "[PASS] gzip integrity ok (rc=$rc, trailing fwtool metadata allowed)"

python3 - "$IMG_FILE" << 'PYEOF'
import gzip
import re
import struct
import sys

img_path = sys.argv[1]

with gzip.open(img_path, "rb") as g:
    mbr = g.read(512)

if len(mbr) != 512 or mbr[510:512] != b"\x55\xaa":
    raise SystemExit("[FAIL] Invalid MBR boot signature")

parts = []
for i in range(4):
    off = 446 + i * 16
    status, _, ptype, _, lba, secs = struct.unpack("<B3sB3sII", mbr[off:off + 16])
    parts.append((i + 1, ptype, lba, secs))
    print(f"[MBR] part {i + 1}: type=0x{ptype:02x} lba={lba} sectors={secs} ({secs * 512 // 1048576} MiB)")

p1_secs = parts[0][3]
p2_secs = parts[1][3]
p4_secs = parts[3][3]

# 严格对齐现网 /lib/upgrade/platform.sh 约束：p1 <= 64 MiB (131072), p2 <= 256 MiB (524288), p4 == 0
if p1_secs == 0 or p1_secs > 131072:
    raise SystemExit(f"[FAIL] p1 sectors={p1_secs} exceeds 64 MiB (131072 sectors)")
if p2_secs == 0 or p2_secs > 524288:
    raise SystemExit(f"[FAIL] p2 sectors={p2_secs} exceeds 256 MiB (524288 sectors)")
if p4_secs != 0:
    raise SystemExit(f"[FAIL] p4 sectors={p4_secs} must be 0 so /mnt/data is untouched")

with open(img_path, "rb") as f:
    f.seek(0, 2)
    sz = f.tell()
    f.seek(max(0, sz - 16384))
    tail = f.read()

if b"phicomm,n1" not in tail or b"supported_devices" not in tail:
    raise SystemExit("[FAIL] fwtool supported_devices / phicomm,n1 metadata missing at image tail")

m = re.findall(rb'\{[^{}]*"supported_devices"[^{}]*\}', tail)
print("[PASS] fwtool metadata found:", [x.decode("utf-8", "replace") for x in m])
print("[PASS] MBR partition boundaries verified for N1 eMMC sysupgrade")
PYEOF

(
    cd "$(dirname "$IMG_FILE")"
    sha256sum "$(basename "$IMG_FILE")" > sha256sums.txt
    cat sha256sums.txt
)
echo "[PASS] sha256sums.txt generated"
