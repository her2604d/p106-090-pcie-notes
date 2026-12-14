# Changelog

## v0.2.0 — 2026-12-14

- Identified the card as a factory **P106L 6 GB** (P106-090, 640 CUDA), not a
  reflashed 3 GB card.
- Added `docs/vbios.md`: VBIOS dump result, hashes, public match, and the
  driverless cold-boot nvflash procedure.
- Added `results/`: benchmark, link status, VBIOS hashes and the nvflash log.
- Added the one-shot VBIOS dump tooling:
  `gen2/vbios-dump.sh`, `gen2/p106-vbios-dump.service`,
  `gen2/install-vbios-dump.sh`.
- Added `docs/disclaimer.md` and a local syntax-check script `ci/check.sh`
  (the GitHub Actions workflow is not included: pushing it requires a token
  with the `workflow` scope).
- Reproduced the link result after a cold boot: H2D 0.399 GB/s, D2H 0.419 GB/s,
  VRAM 171.9 GB/s.

## v0.1.0 — 2026-12-14

- Initial notes: registry Gen2 dwords accepted, endpoint stays Gen1, link
  retrains x4 → x2, H2D grows ~11×.
- Added `gen2/` scripts for the dword experiment, link status and bandwidth
  benchmark.
