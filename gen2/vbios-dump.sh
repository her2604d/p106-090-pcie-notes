#!/usr/bin/env bash
# One-shot VBIOS dump for a P106L / P106-090 (10de:1c09).
#
# Requires a driverless boot. Read-only with respect to the card: nvflash --save
# only, no flashing. Intended to run from p106-vbios-dump.service before the
# graphical session, but can be run manually as root on a driverless boot.
set -uo pipefail

OUTDIR="${OUTDIR:-/var/lib/p106-vbios}"
LOG="${LOG:-$OUTDIR/dump.log}"
CONF="${CONF:-/etc/modprobe.d/zz-p106-vbios-window.conf}"
NVFLASH="${NVFLASH:-/usr/local/sbin/nvflash}"
DEVICE_ID="${DEVICE_ID:-10de:1c09}"
ATTEMPTS="$OUTDIR/attempts"

[ "$(id -u)" -eq 0 ] || { echo "run as root" >&2; exit 1; }
mkdir -p "$OUTDIR"
exec >>"$LOG" 2>&1

echo "=== $(date -Is) boot $(cat /proc/sys/kernel/random/boot_id) ==="
BDF="$(lspci -Dn 2>/dev/null | awk -v id="$DEVICE_ID" '$3 ~ ("^" id) {print $1; exit}')"
echo "BDF=${BDF:-not found}"
if [ -z "$BDF" ]; then
    echo "ERROR: device $DEVICE_ID not found"
    exit 0
fi

if lsmod | grep -q '^nvidia '; then
    echo "ERROR: nvidia is already loaded; this is not a driverless boot."
    echo "The dump was not attempted. Power off, wait 30 s, power on."
    lsmod | grep '^nvidia'
    exit 0
fi
echo "driver is not loaded (driverless boot)"

N=$(cat "$ATTEMPTS" 2>/dev/null || echo 0)
N=$((N + 1))
echo "$N" >"$ATTEMPTS"
echo "attempt $N"

ROM="$OUTDIR/p106-090-$(date +%Y%m%d-%H%M%S).rom"
echo "== $NVFLASH -i 0 --save $ROM =="
timeout 120 "$NVFLASH" -i 0 --save "$ROM"
RC=$?
echo "nvflash exit=$RC"

OK=0
SIZE=0
if [ -s "$ROM" ]; then
    SIZE=$(stat -c %s "$ROM")
    echo "size=$SIZE bytes"
    if [ "$SIZE" -ge 65536 ] && [ "$SIZE" -le 4194304 ]; then
        OK=1
    fi
fi

rebuild_initramfs() {
    if command -v mkinitcpio >/dev/null 2>&1; then
        mkinitcpio -P
    elif command -v update-initramfs >/dev/null 2>&1; then
        update-initramfs -u
    else
        echo "no mkinitcpio/update-initramfs found; rebuild the initramfs manually"
    fi
}

reload_driver() {
    modprobe nvidia 2>/dev/null || true
    modprobe nvidia_modeset 2>/dev/null || true
    modprobe nvidia_drm 2>/dev/null || true
    modprobe nvidia_uvm 2>/dev/null || true
    echo "== modules after reload =="
    lsmod | grep '^nvidia' || true
}

if [ "$OK" -eq 1 ]; then
    echo "== successful dump =="
    md5sum "$ROM"
    sha1sum "$ROM"
    sha256sum "$ROM"
    strings "$ROM" | grep -m1 '86\.06\.5B\.00\.0A' || true
    chmod 644 "$ROM"

    # End of the window: remove the blacklist, bring the driver back, rebuild
    # the initramfs with the driver loaded.
    rm -f "$CONF"
    reload_driver
    echo "== rebuild initramfs (normal boot) =="
    rebuild_initramfs || echo "WARNING: initramfs rebuild failed"
    touch "$OUTDIR/.done"
    echo "OK"
else
    echo "ERROR: no usable dump file produced"
    if [ "$N" -ge 3 ]; then
        echo "giving up after $N attempts; restoring a normal initramfs"
        rm -f "$CONF"
        rebuild_initramfs || true
        systemctl disable p106-vbios-dump.service 2>/dev/null || true
        reload_driver
    else
        # Keep the blacklist for the next cold boot, but let the driver load in
        # this running system.
        mv "$CONF" "$CONF.tmp"
        reload_driver
        mv "$CONF.tmp" "$CONF"
    fi
fi
chmod 644 "$LOG" 2>/dev/null || true
echo "=== done ==="
