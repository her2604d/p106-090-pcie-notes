# VBIOS dump: P106L 6 GB (P106-090)

The card was dumped to answer two questions: what exactly is this 6 GB /
640 CUDA sample, and is its VBIOS modified? The answer: it is a stock
**P106L 6 GB** (P106-90 6 GB) image, not a reflash of a 3 GB card.

## Result

| | |
|---|---|
| Device | P106L / P106-090, `10de:1c09`, GP106, 6 GiB, 640 CUDA |
| VBIOS version | `86.06.5B.00.0A` |
| Size | 262 656 bytes (256.5 KiB) |
| SHA256 | `884b7bfdd7eebf859330656608e4bde456713e39dfb8367e3420a9899186698f` |
| MD5 | `51ba24c829d823b7ae91687fbf799ead` |
| SHA1 | `b98e478dbf3016f9d46bb06b8fffa0f9ba85d923` |
| Build / modification | 16.06.2017 / 14.07.2017 |
| UEFI | `0x30009 (x64)`, GP1xx, Microsoft UEFI CA 2011 |
| InfoROM | `G001.0000.01.04` |
| Dump tool | nvflash 5.867, exit code 0 |

`nvidia-smi` metadata from the image:

```
GP106 PG410 SKU 90 VGA BIOS
Version 86.06.5B.00.0A
Copyright (C) 1996-2017 NVIDIA Corp.
GP106 Board
Board power limit: 75.0 W
Memory support: GDDR5 Hynix / Micron / Samsung
Memory size: 6144 MB
Clocks: 1354 / 2002 / 1531 MHz
```

## It is a known image

The hashes match the public P106-90 6 GB `86.06.5B.00.0A` image:

- TechPowerUp VGA BIOS #265035 — same MD5 and SHA1;
- modbios.ru — same SHA256;
- TechPowerUp lists the same BIOS for Zotac P106-90, Manli P106-90 and
  "unknown P106-90".

Manli's P106L Mining Card F347G is documented as P106-090, **640 CUDA**,
3 GB / 6 GB GDDR5, 1354 / 1531 MHz, 75 W. That is exactly what this card
reports, so the 5 SM / 640 CUDA configuration is factory, not a modification.

## Why the file starts with `NVGI`

The image begins with `NVGI`, not with the usual `55 AA` option-ROM signature.
The `55AA`/`PCIR` structure is at offset `0xA00`. This is normal for this
image; the MD5/SHA1/SHA256 match against the public dump is the decisive check,
not the first two bytes.

## Why the first dump attempt failed

The first attempt ran after a normal reboot: a systemd unit unloaded the
already-loaded `nvidia` driver and then started `nvflash`. It failed with:

```
ERROR: A system restart might be required before running the utility.
Nvflash CPU side error Code:2
Error Message: Falcon In HALT or STOP state, abort uCode command issuing process.
```

For Pascal, `nvflash` requires that the NVIDIA driver **was never loaded** since
power-on, and that the operation is the **first** one that touches the flash
controller in that boot. Unloading an already-loaded driver is not enough: the
Falcon is already halted/stopped.

If a dump attempt fails, do not retry it in the same boot. A cold power cycle
is needed to clear the flash controller state.

## Driverless cold-boot procedure

1. Create `/etc/modprobe.d/zz-p106-vbios-window.conf`:

   ```
   blacklist nvidia
   blacklist nvidia_modeset
   blacklist nvidia_drm
   blacklist nvidia_uvm
   install nvidia /bin/false
   install nvidia_modeset /bin/false
   install nvidia_drm /bin/false
   install nvidia_uvm /bin/false
   ```

2. Rebuild the initramfs (`mkinitcpio -P` on Arch, `update-initramfs -u` on
   Debian/Ubuntu). The blacklist must be in the initramfs, otherwise udev may
   load `nvidia` before the dump unit runs.

3. Power the machine **off**, wait ~30 seconds, and power it on. A warm reboot
   is not enough.

4. Before the desktop starts, run exactly one nvflash save operation:

   ```
   nvflash -i 0 --save /var/lib/p106-vbios/p106-090.rom
   ```

   Do not run `--list`, `--check` or any other nvflash operation first: on
   Pascal, the first flash-controller operation consumes the window.

5. Remove the blacklist, load the driver again, and rebuild the initramfs:

   ```
   rm /etc/modprobe.d/zz-p106-vbios-window.conf
   modprobe nvidia_drm nvidia_uvm
   mkinitcpio -P
   ```

The repository automates steps 1–5:

```
sudo ./gen2/install-vbios-dump.sh /path/to/nvflash
# power off, wait 30 s, power on
```

The unit runs before `display-manager`, writes the dump to
`/var/lib/p106-vbios/`, restores the driver, rebuilds the initramfs and marks
itself done. The log is `/var/lib/p106-vbios/dump.log`.

## What is not included

The ROM itself is **not** in this repository. It is byte-identical to the public
P106-90 6 GB image, so publishing it adds no information. The hashes above are
enough to verify a local dump. There are also no flashing instructions: this
repository only documents a read-only `--save`.
