#!/usr/bin/env bash
# Install or revert the Gen2 registry-dword experiment for P106-090 (10de:1c09).
# Needs root (except --dry-run). Reversible: ./try_gen2.sh --revert
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
CONF_SRC="$HERE/p104-gen2.conf"
CONF_DST="/etc/modprobe.d/p104-gen2.conf"
BDF="${BDF:-$(lspci -Dn 2>/dev/null | awk '$3 ~ /^10de:1c09/ {print $1; exit}')}"
DRY=0
ACTION="install"
for arg in "$@"; do
    case "$arg" in
        --dry-run) DRY=1 ;;
        --revert)  ACTION="revert" ;;
        *) echo "usage: $0 [--dry-run] [--revert]" >&2; exit 2 ;;
    esac
done

if [ "$DRY" -eq 0 ] && [ "${EUID:-$(id -u)}" -ne 0 ]; then
    echo "Run with sudo: sudo $0 $*" >&2
    exit 1
fi

if [ "$ACTION" = "revert" ]; then
    echo "rm -f $CONF_DST"
    [ "$DRY" -eq 1 ] || rm -f "$CONF_DST"
    echo "Removed. Reboot to return to the previous behavior."
    exit 0
fi

if [ -z "$BDF" ] || ! lspci -Dn -s "$BDF" 2>/dev/null | grep -qi '10de:1c09'; then
    echo "!! No 10de:1c09 at ${BDF:-<auto>}. Check: lspci -Dn | grep -i 10de" >&2
    exit 2
fi

if [ -e "$CONF_DST" ] && ! cmp -s "$CONF_SRC" "$CONF_DST"; then
    BAK="$CONF_DST.bak.$(date +%F_%H-%M-%S)"
    if [ "$DRY" -eq 1 ]; then
        echo "Would back up the existing config: $BAK"
    else
        echo "Backing up the existing config: $BAK"
        cp -a "$CONF_DST" "$BAK"
    fi
fi

if [ "$DRY" -eq 1 ]; then
    echo "Would install $CONF_DST:"
else
    echo "Installing $CONF_DST:"
    install -m 0644 "$CONF_SRC" "$CONF_DST"
fi
sed 's/^/  /' "$CONF_SRC"

if command -v mkinitcpio >/dev/null 2>&1; then
    if [ "${EUID:-$(id -u)}" -ne 0 ]; then
        echo "Cannot inspect /boot without root; the real run will rebuild the initramfs if nvidia is present"
    else
        NEEDS_INITRAMFS=0
        for img in /boot/initramfs-*.img; do
            [ -e "$img" ] || continue
            if lsinitcpio "$img" 2>/dev/null | grep -qi nvidia; then NEEDS_INITRAMFS=1; break; fi
        done
        if [ "$NEEDS_INITRAMFS" -eq 1 ]; then
            echo "nvidia is in the initramfs — rebuilding (mkinitcpio -P)"
            [ "$DRY" -eq 1 ] || mkinitcpio -P
        else
            echo "nvidia is not in the initramfs — no rebuild needed"
        fi
    fi
elif command -v update-initramfs >/dev/null 2>&1; then
    echo "Rebuilding the initramfs (update-initramfs -u)"
    [ "$DRY" -eq 1 ] || update-initramfs -u
else
    echo "No mkinitcpio/update-initramfs found — skipping the initramfs"
fi

echo
echo "Done. Next:"
echo "  1) reboot:         sudo reboot"
echo "  2) after reboot:   bash $HERE/check_gen2.sh"
echo "  3) benchmark:      python3 $HERE/bench_pcie.py"
echo "Rollback:            sudo $0 --revert && sudo reboot"
