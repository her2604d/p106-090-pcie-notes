# Changelog

## v0.3.0 — 2026-12-14

- Added `docs/INFERENCE.md`: Qwen4-35B-A3B on P106L 6 GB.
  - Strata 0.2.31 / Qwen4 engine 0.1.79 Compact results: 8.9 / 8.5 tok/s decode,
    32.2 tok/s cold prefill, 4K/8K prompts, 20-min soak (median 9.30 tok/s,
    0.186 tok/s/W), chunk/vision/switch A/B.
  - Optimized llama.cpp b13171 config: `UD-IQ4_XS` + `-ngl 99 -ncmoe 38
    -t 6 -fa on -c 8192 --spec-type draft-mtp --spec-draft-n-max 1` ->
    20.03 tok/s short / 20.97–21.02 long decode, 29.6 tok/s cold prefill,
    4859 MiB VRAM; comparison with UD-Q4_K_XL (thrash on 31 GiB RAM), MTP
    n-max 1/2/3, ncmoe sweep, `--moe-cache-mib` behaviour on 0.4 GB/s PCIe,
    `-ub`, `-fa`, fusion and context 16k.
  - Links to upstream issues/discussions with these data.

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
