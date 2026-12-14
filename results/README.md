# Raw results

Captured on the test machine (CachyOS, kernel `7.3.8-1-cachyos`, NVIDIA
`580.196.07`, P106L / P106-090 6 GB, BDF `0000:01:00.0`).

| File | Contents |
|---|---|
| `bench-after.txt` | `gen2/bench_pcie.py 256 5` after the x4 → x2 retrain |
| `check-gen2.txt` | `gen2/check_gen2.sh` link status (non-root; lspci/setpci need root) |
| `vbios-hashes.txt` | VBIOS size, MD5/SHA1/SHA256 and public match |
| `nvflash-dump.log` | nvflash log: failed warm attempt and successful driverless cold boot |

The VBIOS ROM itself is not included; see `docs/vbios.md` for why.
