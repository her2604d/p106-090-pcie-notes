#!/usr/bin/env bash
# Read-only BAR0 dump + link state (root). No writes.
set -uo pipefail

BDF="${BDF:-$(lspci -Dn 2>/dev/null | awk '$3 ~ /^10de:1c09/ {print $1; exit}')}"
[ -n "$BDF" ] || { echo "!! P106-090 (10de:1c09) not found" >&2; exit 2; }
SYS="/sys/bus/pci/devices/$BDF"

echo "== link =="
lspci -vv -s "$BDF" 2>/dev/null | grep -E 'LnkCap:|LnkSta:|LnkCtl2:' | sed 's/^/  /'
echo

echo "== BAR0 via python mmap (read-only) =="
BDF="$BDF" python3 - <<'EOF'
import mmap, os, struct
path = "/sys/bus/pci/devices/%s/resource0" % os.environ["BDF"]
try:
    f = open(path, "rb")
    m = mmap.mmap(f.fileno(), 0x100000, prot=mmap.PROT_READ)
    for off in (0x2241C, 0x880A4, 0x8841C, 0x88610, 0x8872C, 0x8C040, 0x8C1C0, 0x8C2C0, 0x8C300):
        v = struct.unpack_from("<I", m, off)[0]
        print(f"  0x{off:05X} = 0x{v:08X}")
    m.close()
except Exception as e:
    print("  mmap read failed:", repr(e))
EOF
echo

echo "== BAR0 via dd (read-only) =="
for off in 0x8841C 0x8C040 0x8C1C0; do
    printf '  0x%05X = ' "$off"
    dd if="$SYS/resource0" bs=4 count=1 skip=$((off / 4)) 2>/dev/null | od -An -tx4 | tr -d ' \n'
    echo
done
echo

echo "== holders =="
fuser -v /dev/nvidia* 2>&1 | head -5 || true
