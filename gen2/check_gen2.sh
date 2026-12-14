#!/usr/bin/env bash
# Read-only status of the P106-090 PCIe link.
# Run as root for lspci/setpci/BAR0; without root it still prints sysfs and nvidia-smi.
set -uo pipefail

BDF="${BDF:-$(lspci -Dn 2>/dev/null | awk '$3 ~ /^10de:1c09/ {print $1; exit}')}"
[ -n "$BDF" ] || { echo "!! P106-090 (10de:1c09) not found" >&2; exit 2; }
SYS="/sys/bus/pci/devices/$BDF"
[ -d "$SYS" ] || { echo "!! $BDF not found in sysfs" >&2; exit 2; }
ROOT=0; [ "${EUID:-$(id -u)}" -eq 0 ] && ROOT=1

echo "== date =="; date
echo "== kernel / driver =="; uname -r
grep -m1 'NVRM version' /proc/driver/nvidia/version 2>/dev/null || true
echo
echo "== BDF =="; echo "  $BDF"
echo
echo "== registry dwords =="
grep -m1 'RegistryDwords' /proc/driver/nvidia/params 2>/dev/null || echo "  no /proc/driver/nvidia/params (root needed?)"
echo
echo "== sysfs link =="
for f in current_link_speed current_link_width max_link_speed max_link_width; do
    printf '  %-20s %s\n' "$f" "$(cat "$SYS/$f" 2>/dev/null || echo n/a)"
done
echo
echo "== nvidia-smi =="
nvidia-smi --query-gpu=name,pcie.link.gen.current,pcie.link.gen.max,pcie.link.width.current,pcie.link.width.max --format=csv,noheader 2>&1 || true
echo
if [ "$ROOT" -eq 1 ]; then
    echo "== lspci =="
    lspci -vv -s "$BDF" 2>/dev/null | grep -E 'LnkCap:|LnkSta:|LnkCap2|LnkCtl2' | sed 's/^/  /'
    echo
    echo "== setpci (hex) =="
    for spec in "CAP_EXP+0x0c.l LNKCAP" "CAP_EXP+0x2c.l LNKCAP2" "CAP_EXP+0x30.l LNKCTL2" "CAP_EXP+0x12.w LNKSTA"; do
        off=${spec%% *}; name=${spec##* }
        printf '  %-8s = %s\n' "$name" "$(setpci -s "$BDF" "$off" 2>/dev/null || echo n/a)"
    done
    echo
    echo "== BAR0: 0x8C040 / 0x8841C / 0x8872C =="
    for off in 0x8C040 0x8841C 0x8872C; do
        printf '  %-8s = ' "$off"
        dd if="$SYS/resource0" bs=4 count=1 skip=$((off / 4)) 2>/dev/null | od -An -tx4 | tr -d ' \n'
        echo
    done
else
    echo "(lspci -vv / setpci / BAR0 skipped: run with sudo for the full picture)"
fi
echo
spd=$(cat "$SYS/current_link_speed" 2>/dev/null)
w=$(cat "$SYS/current_link_width" 2>/dev/null)
case "$spd" in
    5.0*|8.0*|16.0*) echo "RESULT: $spd x$w — Gen2+ active" ;;
    *)               echo "RESULT: $spd x$w — Gen1 (the driver may still allow Gen2)" ;;
esac
