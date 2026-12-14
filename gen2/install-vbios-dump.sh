#!/usr/bin/env bash
# Install the one-shot P106L/P106-090 VBIOS dump.
#
# Usage:
#   sudo ./install-vbios-dump.sh /path/to/nvflash
#
# The nvflash binary is not bundled (NVIDIA license). Download it from
# https://www.techpowerup.com/download/nvidia-nvflash/ and extract x64/nvflash.
#
# After installation the machine must be powered OFF and back ON (a warm reboot
# is not enough). The unit runs before the desktop, saves the dump to
# /var/lib/p106-vbios/, restores the driver and rebuilds the initramfs.
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "run as root" >&2; exit 1; }

HERE="$(cd "$(dirname "$0")" && pwd)"
OUTDIR=/var/lib/p106-vbios
CONF=/etc/modprobe.d/zz-p106-vbios-window.conf
NVFLASH_SRC="${1:-}"

if [ -z "$NVFLASH_SRC" ]; then
    if [ -x /usr/local/sbin/nvflash ]; then
        NVFLASH_SRC=/usr/local/sbin/nvflash
    elif command -v nvflash >/dev/null 2>&1; then
        NVFLASH_SRC="$(command -v nvflash)"
    else
        echo "usage: $0 /path/to/nvflash" >&2
        echo "download: https://www.techpowerup.com/download/nvidia-nvflash/" >&2
        exit 2
    fi
fi
[ -x "$NVFLASH_SRC" ] || { echo "not executable: $NVFLASH_SRC" >&2; exit 2; }

mkdir -p "$OUTDIR"

cat >"$CONF" <<'EOF'
# Temporary window for the P106L/P106-090 VBIOS dump: keep the NVIDIA driver
# out of the boot so nvflash can be the first tool to touch the GPU.
blacklist nvidia
blacklist nvidia_modeset
blacklist nvidia_drm
blacklist nvidia_uvm
install nvidia /bin/false
install nvidia_modeset /bin/false
install nvidia_drm /bin/false
install nvidia_uvm /bin/false
EOF

echo "== rebuild initramfs =="
if command -v mkinitcpio >/dev/null 2>&1; then
    if ! mkinitcpio -P >"$OUTDIR/mkinitcpio.log" 2>&1; then
        echo "mkinitcpio failed; rolling back"
        rm -f "$CONF"
        mkinitcpio -P >>"$OUTDIR/mkinitcpio.log" 2>&1 || true
        tail -20 "$OUTDIR/mkinitcpio.log"
        exit 1
    fi
    tail -5 "$OUTDIR/mkinitcpio.log"
elif command -v update-initramfs >/dev/null 2>&1; then
    update-initramfs -u
else
    echo "no mkinitcpio/update-initramfs found" >&2
    exit 1
fi

if command -v lsinitcpio >/dev/null 2>&1; then
    IMG="$(ls /boot/initramfs-*.img 2>/dev/null | head -1 || true)"
    if [ -n "$IMG" ] && lsinitcpio "$IMG" | grep -q 'zz-p106-vbios-window.conf'; then
        echo "blacklist embedded in $IMG: yes"
    else
        echo "WARNING: could not verify the blacklist in $IMG"
    fi
fi

install -m 0755 "$HERE/vbios-dump.sh" /usr/local/sbin/p106-vbios-dump.sh
if [ "$NVFLASH_SRC" != /usr/local/sbin/nvflash ]; then
    install -m 0755 "$NVFLASH_SRC" /usr/local/sbin/nvflash
fi
install -m 0644 "$HERE/p106-vbios-dump.service" /etc/systemd/system/p106-vbios-dump.service
systemctl daemon-reload
systemctl enable p106-vbios-dump.service

echo
echo "Installed. Now:"
echo "  1) power off (not reboot), wait ~30 s, power on"
echo "  2) after boot: cat $OUTDIR/dump.log"
echo
echo "The dump is written to $OUTDIR/ and the driver is restored automatically."
