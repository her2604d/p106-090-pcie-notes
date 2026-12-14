#!/usr/bin/env bash
# Read-only PCIe link dump for the P106-090 endpoint and its root port.
set -uo pipefail

BDF="${BDF:-$(lspci -Dn 2>/dev/null | awk '$3 ~ /^10de:1c09/ {print $1; exit}')}"
[ -n "$BDF" ] || { echo "!! P106-090 (10de:1c09) not found" >&2; exit 2; }
SYS="/sys/bus/pci/devices/$BDF"
RP="$(basename "$(dirname "$(readlink -f "$SYS")")")"

for dev in "$BDF" "$RP"; do
    echo "=== $dev ==="
    lspci -vv -s "$dev" 2>/dev/null | grep -E 'LnkCap:|LnkCap2:|LnkCtl2:|LnkSta:' | sed 's/^/  /'
    for spec in "CAP_EXP+0x0c.l LNKCAP" "CAP_EXP+0x2c.l LNKCAP2" "CAP_EXP+0x30.l LNKCTL2" "CAP_EXP+0x12.w LNKSTA" "CAP_EXP+0x10.w LNKCTL"; do
        off=${spec%% *}; name=${spec##* }
        printf '  %-8s = %s\n' "$name" "$(setpci -s "$dev" "$off" 2>/dev/null || echo n/a)"
    done
done

echo
echo "=== BAR0 (P106) ==="
for off in 0x8841C 0x8872C 0x8C040 0x880A4; do
    printf '  0x%05X = ' "$off"
    dd if="$SYS/resource0" bs=4 count=1 skip=$((off / 4)) 2>/dev/null | od -An -tx4 | tr -d ' \n'
    echo
done
