# P106-090 PCIe link notes: Gen2 dwords accepted, x4 → x2 retrain, H2D ×11

Notes from a single P106-090 on Linux, testing the `RmForceEnableGen2` /
`RMPcieLinkSpeed` registry dwords that are commonly used for P104/P106 Gen2
unlocks.

**This is not a Gen2 success story.** The driver accepted the dwords, but the
endpoint never advertised Gen2 (`LnkCap2 = 0x02`). The useful side effect was a
link retrain from x4 to x2, which took H2D from 0.017–0.035 GB/s to 0.401 GB/s.

## Environment

| | |
|---|---|
| OS | CachyOS, kernel `7.3.8-1-cachyos` |
| Secure Boot | enabled |
| Driver | NVIDIA `580.196.07` proprietary (CUDA 13.0) |
| GPU | P106-090, `10de:1c09`, GP106, 6 GiB, 5 SM / 640 CUDA |
| VBIOS | `86.06.5B.00.0A` (non-standard; a reference P106-090 is 3 GiB / 768 CUDA) |
| BDF | `0000:01:00.0` |
| Root port | `00:01.0` (CPU PEG, 16 GT/s x16 capable) |
| Display | Intel iGPU (DP-1); the P106 has no video outputs |

The card identifies as a P106-090 but does not match the reference spec. Treat
the numbers below as data for this specific card, not for every P106-090.

## What was done

Registry dwords only — no `nvidia.ko` patch, no BAR0 writes, no unsigned
modules (Secure Boot is on):

```
# /etc/modprobe.d/p104-gen2.conf
options nvidia NVreg_RegistryDwords="RmForceEnableGen2=1;RMPcieLinkSpeed=0x1"
```

Then `mkinitcpio -P` and a reboot.

## Results

256 MiB pinned buffer, CUDA driver API, median of 5 runs:

| | before (Gen1 x4) | after (Gen1 x2) |
|---|---|---|
| Link speed | 2.5 GT/s | 2.5 GT/s |
| Link width | 4 | **2 (downgraded)** |
| `pcie.link.gen.current` / `.max` | 1 / 1 | 1 / **2** |
| LnkCap2 (endpoint) | 0x02 | 0x02 |
| LnkCtl2 TLS | 1 | 1 |
| H2D | 0.017–0.035 GB/s | **0.401 GB/s** |
| D2H | 0.818 GB/s | 0.419 GB/s |
| VRAM memset (sanity) | 172–174 GB/s | 171.5 GB/s |

After the reboot both the endpoint and the root port report
`Speed 2.5GT/s, Width x2 (downgraded)`.

`nvidia-smi` after the change:

```
pcie.link.gen.current = 1
pcie.link.gen.max     = 2
pcie.link.width.current = 2
pcie.link.width.max     = 4
```

## Interpretation

- The driver accepted the keys (`pcie.link.gen.max` went 1 → 2), but the
  endpoint still advertises only 2.5 GT/s (`LnkCap2 = 0x00000002`), so Gen2 was
  not enabled. Consistent with reports that the keys only permit Gen2 and a
  separate push + retrain is still required.
- The link retrained from x4 to x2, and H2D went up about 11×, while D2H halved.
  Both directions now sit at ~0.42 GB/s, which is the Gen1 x2 payload rate.
- This is consistent with a problem in lanes 2–3 (or in x4 mode) on this card,
  with x2 being the healthy configuration. It needs confirmation: force a
  retrain back to x4 from the root port (`LNKCTL` bit 5) and re-run the
  benchmark. If x4 comes back and H2D drops to ~0.03 GB/s again, the hypothesis
  is confirmed.

## Gotchas

- `CONFIG_IO_STRICT_DEVMEM=y` and no `iomem=relaxed` → BAR0 `mmap()` fails with
  `EINVAL`; reading BAR0 registers from userspace is not possible.
- Secure Boot blocks `gen2kr.ko` and patched `nvidia.ko` unless MOK is enrolled.
- `RmEnableGen2` does not exist in the 580.x driver; `RMPcieLinkSpeed=2` pins
  the target link speed instead.
- Writing `0x8C040.SPEED` at runtime has been reported to take the card down
  (see `mai1346/p104-gen2` and `WJNKAC/nvidia-p104-unlock-gen2-for-linux`);
  the safe window is probe-return.
- The driver resets the link to Gen1 on every `cuInit`
  (`rm_init_adapter → mode=1`), so any Gen2 state needs a watchdog.

## Caveats

One card, one machine, one before/after pair. The x2 improvement may be partly
coincidental. It should be reproduced after a cold boot and after forcing the
link back to x4.

## Reproduce

```
sudo ./gen2/try_gen2.sh          # install the dwords (backup + initramfs)
sudo reboot
./gen2/check_gen2.sh             # link state; run as root for lspci/setpci
python3 gen2/bench_pcie.py       # H2D / D2H / VRAM
```

## Rollback

```
sudo ./gen2/try_gen2.sh --revert
sudo reboot
```

Or manually: remove `/etc/modprobe.d/p104-gen2.conf`, run `mkinitcpio -P`,
reboot.

## Scripts

| File | Purpose |
|---|---|
| `gen2/p104-gen2.conf` | the modprobe config with the registry dwords |
| `gen2/try_gen2.sh` | install / revert the config, rebuild initramfs, `--dry-run` |
| `gen2/check_gen2.sh` | read-only link and driver status |
| `gen2/bench_pcie.py` | H2D / D2H / VRAM benchmark via the CUDA driver API |
| `gen2/root_link_dump.sh` | read-only LnkCap/LnkCap2/LnkCtl2/LnkSta dump (root) |
| `gen2/root_bar0_dump.sh` | read-only BAR0 dump (root; requires `iomem=relaxed`) |

The BDF is auto-detected by PCI ID `10de:1c09`; override with `BDF=...` if
needed.

## License

MIT
