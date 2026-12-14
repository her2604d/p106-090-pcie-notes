# Local LLM inference on a P106L / P106-090 6 GB (sm_61)

Measured on the same card as the PCIe notes (see [`../README.md`](../README.md)):

- GPU: NVIDIA P106L / P106-090, GP106, **sm_61**, 6 GB GDDR5, 640 CUDA / 5 SM,
  ~173 GB/s VRAM, 75 W; PCIe **Gen1 x2** (~0.40 GB/s H2D, ~0.42 GB/s D2H)
- Host: i5-11400 (6C/12T), 31 GiB RAM, CachyOS kernel `7.3.8-1-cachyos`
- Driver: NVIDIA `580.196.07` (CUDA 13.0 driver, CUDA 12 engines)
- Model: Qwen4-35B-A3B (MoE, 35B total / ~3B active, 40 layers x 256 experts)

Two engines were measured: **Strata** with the native 2.13-bit **Compact** pack
and **llama.cpp** with 4-bit Unsloth GGUFs. On this card stock llama.cpp is the
faster engine for raw tokens/s; Strata's native pack is a smaller quant and a
different quality point (see caveats below).

---

## 1. Strata: Qwen4-35B-A3B Compact (native pack)

Strata Terminal 0.2.31 (build 0.1.80), Qwen4 engine 0.1.79 CUDA 12 (`q4_lite`),
Qwen4-35B-A3B Compact (`Qwen4-35B-A3B-Compact.strata`, ~2.13-bit experts on
average, `Compact.gguf` trunk, `Qwen4-35B-A3B-PLE-Q4.gguf` lookup table 11.52 GB,
`Vision.strata` 0.89 GB), context 128k, KV int8, port 8081.

Recommended 6 GB launch:

```sh
strata launch --model compact --family qwen4-35b-a3b --context 128k \
  --vision on --tune skip --access local --port 8081 --no-tui --yes
```

Baseline: expert cache 436 slots / 0.54 GiB, prompt borrow 258 slots,
effective prefill chunk 512, `--spec 2`, VRAM 5533 MiB, RSS ~7.9 GiB.

| Metric | Result |
|---|---|
| Decode, short 33-token prompt (128 gen, temp 0) | **8.9 tok/s** |
| Decode, long 1066-token prompt (64 gen) | **8.5 tok/s** |
| Cold prefill 1066 tokens | **32.2 tok/s** (33.1 s TTFT) |
| 4K prompt (4632 tokens) | prefill 39.4 tok/s (117.7 s), decode 9.0 tok/s |
| 8K prompt (9242 tokens) | prefill 39.6 tok/s (233.5 s), decode 9.2 tok/s |
| 20-min soak (57 requests, 10,432 tokens) | decode median **9.30** (mean 9.27, p5 9.00, max 9.60), prompt median 25.0 |
| Thermals / power | GPU 35–40 °C, ~50 W mean in request windows, **0.186 tok/s/W**; no throttle/Xid/OOM |
| VRAM / RSS after long prompts | 5613 MiB / ~14.3–14.6 GiB (RssAnon ~3.5 GiB), swap 0 |

Tuning A/B on the same card:

| Change | Result |
|---|---|
| `--vision cpu` on CLI | silently ignored by the launcher (config keeps `vision.gpu=true`, tower 999 MiB stays on GPU); reported in Strata #9816 |
| Forced CPU vision reader (edit installed config `vision.gpu=false`) | cache 1160 slots / 1.41 GiB, VRAM 5277 MiB, images work, but decode drops to **7.0–7.1 tok/s**; cold prefill improves with larger chunk (34.5 / 45.9 / 49.3 tok/s at 512 / 1024 / 2048) |
| Prefill chunk 256 / 512 / 1024 / 2048 | 256: prefill 24.3, decode 8.9/8.3; **512: 32.2, 8.9/8.5**; 1024/2048 are coerced by the engine to 512 and identical |
| `STRATA_DENSE_F32=1`, `STRATA_IQ_STAGE_TABLES=1`, `STRATA_SM61_TABLE=0` | no change (8.9/8.5, byte-identical answers) |
| `STRATA_PREFILL_CPU_SHARE=0` | cold prefill 32.2 -> **18.8 tok/s**; keep default `auto` |
| `--mtp off` / `--drafting off` | no-op: drafting is already off and there is no MTP sidecar (`+0 MiB for the draft head`) |

Notes:
- The CLI `--vision cpu` bug is reported as Niko1221/Strata#9816.
- `--mtp off`/`--drafting off` behaviour is discussed in Niko1221/Strata#9802.
  The HF model card lists an optional `Qwen4-35B-A3B-MTP.strata` (0.38 GB)
  draft sidecar; it was not installed in the Compact setup tested here.
- Qwen4-35B-A3B Compact quality on the HF card: 89.3% next-word agreement with
  BF16 (3.69% sure-word flips, KL 0.213); Balanced 96.8% / 0.13% / 0.027; Ultra
  97.6% / 0.04% / 0.013 (36 prompts).

### Strata MTP sidecar on 6 GB

The HF card lists `Qwen4-35B-A3B-MTP.strata` (375,226,368 bytes, sha256
`33251c4b0d37c7f1daae070c85d27636310a097a7353f5595f6e9114a4632248`). In Terminal 0.2.31
a plain `strata launch ... --mtp on` does not use it on this install:

- without the sidecar file next to `Compact.gguf`, the launcher records `mtp: on` in
  `choices.json` but leaves `drafting: off`, no `qwen4_mtp` key, no download, engine argv
  unchanged (`--spec 2` only);
- with the raw `.strata` file next to `Compact.gguf`, the config gets
  `qwen4_mtp: .../Qwen4-35B-A3B-MTP.strata` and `qwen4_mtp_mode: on`, but the server treats
  the config as main-converted and expects the converted runtime folder `mtp/rt` -
  `mtp_files_missing(main=True)` returns `.../dense.bin`, the start prints "the draft layer is
  not complete on this computer" and drops `--mtp` (engine log `+0 MiB for the draft head`,
  decode 8.7 / 8.4 tok/s, i.e. baseline);
- manual conversion works:
  `tools/qwen4_mtp_strata_rt.py --strata .../Qwen4-35B-A3B-MTP.strata --out .../main/compact/mtp/rt`
  and `qwen4_mtp = .../main/compact/mtp/rt` -> engine starts with `--mtp .../mtp/rt --spec 2`,
  log `strata mtp: draft layer loaded (Q4S .strata), 391 MiB of VRAM`, drafts accepted 57/70;
  - 128k + `--vision on`: launch fails rc=6 (cache 325 slots, prefill buffers do not fit);
  - 32k + `--vision off`: works, 1109 cache slots, VRAM 5496 MiB, decode 9.6 short / 9.4 long
    tok/s, cold prefill 1066 46.4 tok/s (23.0 s).

Reported in Niko1221/Strata#9802. Baseline config restored afterwards (128k, vision on, no MTP,
5534 MiB VRAM). Sidecar file and `mtp/rt` remain on disk but are not referenced by the installed
config.

### Strata with an external GGUF: UD-IQ4_XS

Tried the community recipe (Strata + Unsloth UD-IQ4_XS) on this card through
`strata launch --model UD-IQ4_XS --family qwen4-35b-a3b --model-path <snapshot>/UD-IQ4_XS
--custom-label p106-iq4xs --context 128k --vision off --mtp off --tune skip --port 8081`.
The launcher prepared `prepared/UD-IQ4_XS/trunk40-UD-IQ4_XS.gguf` and a custom pack locally and
served the model on engine 0.1.79 CUDA 12 (`--vram-reserve-mib 512 --kv int8 --spec 2
--max-context 131072 --kv-resident 8192`, prompt chunk 4096 -> 2048):

- expert cache **1311 slots / 2.08 GiB**, borrow 520 slots, 681 MiB VRAM free, **5465 MiB** used;
- decode: short 7.3 / 8.9 / 8.5 (median **8.5 tok/s**), long 7.1 / 8.5 (median **7.8 tok/s**);
- cold prefill 1066: **39.7 tok/s (26.8 s)**;
- expert-cache hit rate 53-66% during decode.

So on this 5-SM P106L the larger 4.25 bpw GGUF does **not** improve Strata decode over the native
Compact pack (8.9 / 8.5); it only improves cold prefill (39.7 vs 32.2 tok/s). The GTX 1060 result
(25-32 tok/s) does not transfer to 640 CUDA / 5 SM. Stock llama.cpp with the same UD-IQ4_XS file
and MTP (`-ncmoe 38 --spec-type draft-mtp --spec-draft-n-max 1`) remains much faster at 20-21 tok/s
decode / 29.6 tok/s cold prefill.

---

## 2. llama.cpp on the same card

llama.cpp `b13171` (`d967bd480`), CUDA 12, sm_61, mmap unless noted. GGUFs from
`unsloth/Qwen4-35B-A3B-GGUF`; shard 2 (11.52 GB PLE `per_layer_token_embd` table)
is byte-identical across quants. Quants below 4 bits are not used (the earlier
UD-Q3_K_XL measurement was removed from disk; the 4-bit downloads are
**UD-Q4_K_XL** and **UD-IQ4_XS**).

`llama-bench -ngl 99 -ncmoe 40 -t 6 -fa on -p 512 -n 128 -r 1`:

| Quant | File size | pp512 | tg128 | Note |
|---|---:|---:|---:|---|
| **UD-IQ4_XS** (4.25 bpw) | 29.83 GiB | 23.37 | **15.10** | fits 31 GiB RAM; best here |
| UD-Q4_K_XL | 33.74 GiB | 19.42 | 14.74 | file > 31 GiB RAM, page-cache thrash |
| UD-Q3_K_XL (removed) | 28.75 GiB | 24.86 | 15.17 | <4-bit, not recommended |

`llama-server` short = 33-token prompt / 128 generated / temp 0 / 2 runs; long =
1066-token prompt / 64 generated; base flags `-ngl 99 -ncmoe 40 -t 6 -fa on -c 8192`:

| Config (UD-IQ4_XS unless noted) | Short decode | Long decode | Cold prefill 1066 | VRAM / RSS |
|---|---:|---:|---:|---:|
| Baseline, `-ncmoe 40` | 15.56 | — | — | 3039 MiB / 18.9 GiB |
| `--spec-type draft-mtp --spec-draft-n-max 1` | **19.45** | **20.20 / 20.33** | 28.4 tok/s (37.6 s) | 4335–4439 MiB |
| `--spec-draft-n-max 2` | 17.97 | — | — | 4343 MiB |
| `--spec-draft-n-max 3` (default) | 16.10 | — | — | 4373 MiB |
| **MTP `n-max 1` + `-ncmoe 38`** | **20.03** | **20.97 / 21.02** | **29.60 tok/s (36.0 s)** | 4859 MiB / 17.9 GiB |
| same, `-c 16384` | 19.38 | 20.33 / 20.23 | 29.62 tok/s (36.0 s) | 4973–5079 MiB / 17.9 GiB |
| MTP1 + `-ncmoe` 39 / 37 / 36 / 34 | 19.60 / 19.59 / 19.47 / OOM | — | — | 34 -> 6047 MiB then disconnect |
| MTP1 + `-ncmoe 38` + `-ub 2048` | 18.84 | 19.64 | 29.12 tok/s (36.6 s) | worse than auto `n_ubatch=1024` |
| MTP1, `-t 12` | 19.07 | — | — | `-t 6` slightly better |
| MTP1 + `-tb 12` | 18.99 | 19.86 / 19.91 | 28.39 tok/s (37.5 s) | no prefill gain |
| MTP1, `-fa off` | 19.11 | — | — | `-fa on` better and uses less VRAM |
| MTP1, `GGML_CUDA_DISABLE_FUSION=1` | 17.54 | — | — | fusion-off slower on b13171 |
| `-cmoe --moe-cache-mib 2048 --moe-cache-cpu-share 0.95` | 11.38 | — | — | copying misses over 0.4 GB/s PCIe kills speed |
| `-cmoe --moe-cache-mib 2048 / 2800 --moe-cache-cpu-share 1.0` (no MTP) | 15.77 / 16.10 | — | — | only +1–3% over 15.56 |
| MTP1 + cache 1536 / 1800 MiB (`share 1.0`) | 17.85 / 18.98 | — | — | no gain; 1024 MiB logs "budget too small for 1 layers, they are not cached" |
| UD-Q4_K_XL + MTP1 + `-ncmoe 38` | 17.18 (15.61 / 18.75) | — | — | RSS 20.3 GiB, first run suffers page-cache pressure |

Best configuration found for maximum decode speed on this card:

```sh
llama-server \
  -m ~/.cache/huggingface/hub/models--unsloth--Qwen4-35B-A3B-GGUF/snapshots/*/UD-IQ4_XS/Qwen4-35B-A3B-UD-IQ4_XS-00001-of-00002.gguf \
  -ngl 99 -ncmoe 38 -t 6 -fa on -c 8192 \
  --spec-type draft-mtp --spec-draft-n-max 1 \
  --host 127.0.0.1 --port 8082
```

- **~20.0 tok/s short / 21.0 tok/s long decode, 29.6 tok/s cold prefill (1066 tokens)**,
  VRAM 4859 MiB, RSS ~17.9 GiB. For comparison, Strata Compact on the same card:
  8.9 / 8.5 decode and 32.2 prefill, 5533 MiB VRAM (but a much smaller quant:
  Compact ~2.13-bit experts vs IQ4_XS 4.25 bpw — not quality-equivalent).
- The embedded Qwen4 MTP drafter in UD-IQ4_XS is worth **+25%** at
  `--spec-draft-n-max 1` (acceptance 0.76); default `n-max 3` is slower than no
  speculation on this CPU-offloaded MoE setup (16.10 vs 15.56 tok/s).
- `-ncmoe 38` (2 expert layers on the GPU) is optimal only together with MTP:
  the 2-token verify step benefits from GPU experts, whereas single-token decode
  without MTP is slightly faster with all 40 layers on CPU (15.10 vs 14.7–14.9).
- `--fit` auto-raises `n_ubatch` to 2048 at `-ncmoe 40` and picks 1024 at
  `-ncmoe 38`; forcing `-ub 2048` at `-ncmoe 38` was slower.
- `--moe-cache-mib` with `--moe-cache-cpu-share < 1` depends heavily on PCIe
  speed: on this Gen1 x2 link it is a large regression; even `share=1.0`
  gives only a small gain without MTP and none with MTP.
- Context 16k works at ~3% lower decode (19.38 short / 20.3 long) and
  ~5.0 GiB VRAM; 8k is the fastest setting.

Tuning harness lives outside this repository (generated per-config logs under
`tests_14.12.2026/OPT/` on the test machine).

---

## 3. Related reports and upstream contributions

- Strata P106L benchmark thread: <https://github.com/Niko1221/Strata/issues/9793>
- Strata `--vision cpu` launcher bug: <https://github.com/Niko1221/Strata/issues/9816>
- Strata `--mtp off` follow-up: <https://github.com/Niko1221/Strata/issues/9802>
- Strata docs PR for P106 mining cards: <https://github.com/Niko1221/Strata/pull/9794>
- llama.cpp discussions/issues with these measurements:
  - MTP draft on Qwen4: <https://github.com/ggml-org/llama.cpp/issues/34117>
  - `--fit` / moe-cache / ubatch: <https://github.com/ggml-org/llama.cpp/issues/34285>
  - moe-cache budget silently ignored: <https://github.com/ggml-org/llama.cpp/issues/32803>
  - CUDA scoreboard P106-090: <https://github.com/ggml-org/llama.cpp/discussions/15013>
- llamascal Qwen4 report: <https://github.com/average-user-887/llamascal/issues/4>
- qwen4-p100 sm_61 field report: <https://github.com/doteyeso-ops/qwen4-p100/issues/1>
- Miner Llama Qwen4 pre-tokenizer request: <https://github.com/Cinderella-Man/miner-llama/issues/11>

## 4. External references worth knowing

- Miner Llama single-card P106-090 calibration (Llama-2-7B: Q4_0 pp512 218 /
  tg128 19.45 tok/s; Q4_K_M 15.0; 75 W power cap active during decode):
  <https://github.com/Cinderella-Man/llms-on-crypto-mining-rigs/blob/main/docs/benchmarks/2026-10-22-single-card-calibration.md>
- llama.cpp Pascal CUDA graphs PR (+40% MoE on sm_61, open):
  <https://github.com/ggml-org/llama.cpp/pull/27721>
- llama.cpp int8 K.Q DP4A flash-attention for sm_61 (open):
  <https://github.com/ggml-org/llama.cpp/issues/34204>
- Vulkan vs CUDA decode on Pascal (open):
  <https://github.com/ggml-org/llama.cpp/issues/34604>
- Qwen4-35B-A3B on Tesla P100 sm_60 recipe (different arch; MTP/FA findings
  there are opposite to sm_61): <https://github.com/doteyeso-ops/qwen4-p100>
