# What Not To Do (Proven Regressions, Stutters & Crashes)

Every entry below was **actually built or enabled and measured** on the reference rig (**Ryzen 7 5800X3D, RTX 5080 16 GB Blackwell, 32 GB RAM, Windows 11 Pro**). This ledger exists so neither we nor anyone else wastes time repeating dead ends or re-introducing crashes and visual bugs.

---

## 1. Crashes & Visual Corruption (Hard Bans)

| Setting / Change | What Happened (Measured Evidence) | Rule |
| --- | --- | --- |
| **`DiscardVirtualMemory` in `xmem::discard_range`** | Immediately zeroes physical pages on call, tripping `victory_gpu::draw`'s 4-frame post-upload check (`200+` `changed after its upload` re-uploads) + `VICTORY_KEEP_SHOWN=checked` (`921 with other bytes shown neutral`) and **crashing the title at 23 s (`Frame 408`)**. | **NEVER use `DiscardVirtualMemory` for uploaded texture mips.** Use `VirtualAlloc(..., MEM_RESET, PAGE_READWRITE)` only (leaves pages readable until Windows reclaims under pressure; verified `8.02 GB` reclaimed, 0 crashes). |
| **`VICTORY_WINDOW_KB=1024` / `VICTORY_WINDOW_GROW=1`** | Looked good standing still (`-1.13 GB` / `-1.39 GB` VRAM), but while driving overlapping 1 MiB + 4 MiB windows leaked Shared RAM at **`+100 MB/s`** (`6,529 → 7,226 MB` in 7 s), dragged FPS to `16.5 fps` (`refreshes 20.3 ms`), and **crashed at 2.8 min with `0x887A0005 DXGI_ERROR_DEVICE_REMOVED`** at `33.9 GB` committed RAM. `WINDOW_GROW=1` spilled `+785 MB` to Shared and lost `-1.9 fps` from `TAKEN_OVER` slot migration. | **NEVER set `VICTORY_WINDOW_KB < 4096` or `VICTORY_WINDOW_GROW=1`.** Keep default 4 MiB windows. |
| **`VICTORY_SAMPLED_EVICT=1` / Bindless Slot Eviction (`VICTORY_SLOT_EVICT`)** | Causes **missing/black textures, visual glitches, and crashes**. Also requires `VICTORY_SAMPLED_MARKS=1`, which disables hardware early-Z / ZCULL and **loses `-4.1 ms` / `-1.9 fps`** on GPU. | **PERMANENTLY BANNED.** Keep `VICTORY_SAMPLED_EVICT=0` and `VICTORY_SAMPLED_MARKS=0`. |
| **`VICTORY_RECOMP_READBACK=2` default-on** | Skipped ~900 GPU→CPU readbacks/frame (`-48%` relay landing), but visual inspection caught it reproducing the **`#4028` `UNIFIED_ALIAS` face/hair-pulled-to-a-point corruption** (skipping readbacks on Heap 0/2 skinning/face-morph buffers aliased across overlapping `Shadow` windows). | Keep `VICTORY_RECOMP_READBACK=0` by default (opt-in research switch only). |
| **`VICTORY_HEAP_HOOKS=1`** | Triggered **`0x887A0007` (DXGI device removed / TDR)** during loading at 37 s. | Keep off. |
| **`VICTORY_TEX_PARK=0` (completely disabled)** | Looked fast on short routes, but on a 7-minute open-world drive VRAM crossed `15,248 / 14,980 MB`, tripping Windows WDDM's render-target eviction cliff (**`4.6 fps`**). | Keep `VICTORY_TEX_PARK=1` at `96%` / `384 MB` as a pure safety valve. |
| **`VICTORY_TEXTURE_SOFT_MB=5000` on 16 GB GPUs** | Combined with fast texture streaming, the `+2,000 MB` higher soft cap filled VRAM (`the card has no room for more`) and leaked Shared RAM at **`+115 MB/s`** up to **`7,214 MB`** (`34,550 MB` committed, only `830 MB` free RAM), dropping FPS to `9.0 fps` and crashing at frame 8347 with **`0x887A0007 DXGI_ERROR_DEVICE_RESET`**. | **Keep `VICTORY_TEXTURE_SOFT_MB=3000`** on 16 GB GPUs. |
| **`VICTORY_TEXTURE_WRITTEN_SINCE=1` (on non-`homes` trees)** | Automatically disables `heap_recheck()`, relying solely on `remapped_ranges` notices. When the title streams/decompresses high-res mips into already-mapped memory a few frames after uploading a low-res mip, `written_since()` returns `false` and **textures stay stuck as blurry playdough**. | **Keep `VICTORY_TEXTURE_WRITTEN_SINCE=0`.** Fix texture pop-in via `Due::ordered_with_priority` (`again_unloaded → fresh → rechecks`) instead. |

---

## 2. Severe FPS Regressions & Stutters

| Setting / Change | What Happened (Measured Evidence) | Rule |
| --- | --- | --- |
| **`VICTORY_TEX_PARK_PERCENT=82` or `90` on 16 GB GPUs** | `TEX_PARK` does **not** free VRAM — it evicts active textures from GDDR7 into **slow PCIe Shared RAM**. Lowering `96% → 82%` dumped `1.5 GB` into Shared RAM (`4.7 → 6.1 GB`), spiking GPU frame time from `47.9 → 67.8 ms` (`10–14 fps`) and committed RAM to `32.8 GB`. | **NEVER set `TEX_PARK_PERCENT` below `96` on 16 GB GPUs.** Keep `96%` / `384 MB`. |
| **`VICTORY_TEXSPK_PASS_MS=32` / `VICTORY_TEXTURE_STAGE_MS=64`** | Attempting to fix texture pop-in by widening per-frame texture time budgets let the in-frame bindless texture pass burn **`1,911 ms` / `5,000 ms`** (`1,140 ms` across 88 frame passes = **`13.0 ms/frame`**!), causing `17.6–17.8 fps` (`56.9 ms`) stutters while driving. | **Keep `VICTORY_TEXSPK_PASS_MS=8` and `VICTORY_TEXTURE_STAGE_MS=24` (defaults).** Fix pop-in by eliminating wasted BLAKE3 hashing (`VICTORY_TEXTURE_WRITTEN_SINCE=1`), not by stalling frames. |
| **`VICTORY_SHADER_OPT=511` (`WIDE` 4-dword load coalescing on Blackwell)** | Severe RTX 5080 regression: GPU time jumped **`39.2 → 63.7–75.5 ms`** (`#1` RT shader `f22a76fcb967ee59` regressed `3.7 → 9.7–11.6 ms`) due to 4-aligned VGPR tuple pressure and wasted loads on conditional fields. | Keep default `VICTORY_SHADER_OPT=447`. |
| **Hoisting `RayQuery::Committed*` reads (`hoist_ray_query_committed_reads`)** | **`+6–11 ms` GPU regression** (`18.2–21.1 fps`) by stretching committed scalar live ranges across downstream branches on Blackwell. | Reverted. Keep `coalesce_ray_queries` alone. |
| **Deleting dead `dx.op.allocateRayQuery` calls after coalescing** | Unexpectedly regressed all 4 top RT shaders by **2×–5×** on Blackwell (`39.2 → 49.7 ms` GPU) while non-RT shaders stayed identical. | Reverted. |
| **Marking `waveGetLaneIndex` as `Effect::Pure` in DXIL `opt.rs`** | **`+1.3 ms` GPU regression** (`20.3 fps / 49.7 ms`) from Blackwell VGPR live-range pressure. | Reverted. |
| **`VICTORY_GPU_DETILE=1` on a GPU-bound card** | On a 95–99% busy RTX 5080, offloading texture detiling to GPU compute steals shader time and **loses `-1.10 fps`** (`31.10 → 30.00 fps` on identical-camera A/B). | Keep OFF (CPU detile). |
| **`VICTORY_ASK_FAST=1` (off-thread write-watch reset)** | During a 4.5-minute drive, `asking the write watch` spiked to **`17.6 ms`** under heavy load from kernel PTE-lock contention with `victory-ask-reset`. | Keep off by default. |
| **`VICTORY_SKIP_SAME_STORES=1`** | Regressed **`-4 fps`** (`21.7–22.3 → 17.7–18.0 fps`); refreshes jumped from `15.7 → 57.5 ms/frame` because our write guard pays more for blocks that stay locked. | Rejected. |
| **`VICTORY_SUBMIT_CORE_ALONE=1` + `VICTORY_WIDE_THREADS=3`** | Regressed **`24.6 → 22.3 fps`** (`45.3 ms` median) by starving title and recording threads on an 8-core 5800X3D. | Keep `SUBMIT_CORE_ALONE=0` + `WIDE_THREADS=2`. |
| **`VICTORY_GUARD_REST=50000` (50 ms)** | Regressed **`24.6 → 23.6 fps`** (`preparing_ms` rose to `23.1 ms` because leaving guard blocks open 50 ms scanned more bytes). | Keep `VICTORY_GUARD_REST=3000`. |
| **`VICTORY_LOD_SCALE=1.0` on 32 GB RAM PCs** | Triples HW RT BLAS (`429 MB / 4,475 BLAS` → `1,399 MB / 7,597 BLAS`), jumps buffer refreshes to `11,021/frame`, and pushes committed RAM to `32.0–32.8 GB` (`9.4 GB` paged out to SSD → `55–73 ms` CPU stutters). | Default `0.5` on 32 GB systems; let users with 64 GB RAM opt into `0.75` or `1.0` via `F1` menu. |
| **Opening more memory blocks per guard fault** | Dropped FPS from **`29 → 25 fps`** — cut no faults and added copies. | Rejected. |
| **Letting the GPU read title memory in place across PCIe** | **`2.6–3.3 fps`** — GPU fetches stall across PCIe. | Rejected. |
| **1-to-1 mechanical DXIL→HLSL lift compiled with `dxc -O3`** | `dxc` rotated/duplicated every `RayQuery::Proceed()` loop (`5 → 10` calls), regressing `#1` RT shader (`3.7 → 6.4 ms`). | Mechanical lifts lose to direct DXIL IR optimization; HLSL rewrites only win when algorithmically simplified. |

---

## 3. No-Op / Pure Noise Ideas (Don't Waste Time Here)

- **`VICTORY_INDIRECT_BATCH=3`:** Identical-camera A/B (`29.70 vs 29.80 fps` median, `28.95 vs 28.80 fps` avg) — pure noise. Keep `2`.
- **`VICTORY_ASYNC_QUEUE=1` (2nd Direct queue for async compute):** Deadlock-free over 60 s (`19.9 fps / 50.0 ms`), but `7.0` cross-queue fence waits/frame prevented net GPU overlap.
- **`VICTORY_POOL_SMALL=1` / `VICTORY_TEXTURE_SOFT_MB=1500` on 16 GB GPUs:** Extra pool churn without shrinking total GPU footprint; historical `POOL_SMALL=1` runs also triggered aliasing/wall glitches.
- **More copy threads (`WIDE_THREADS=4` or `6`):** Limited by memory bandwidth and driver lock, not CPU thread count.
- **Sending only changed dwords (`VICTORY_SEND_CHANGED=1`):** Slower — changes are 20–40 bytes scattered across every page.
- **Re-protecting guard blocks outside our lock (`VICTORY_PROTECT_UNLOCKED=1`):** Windows serializes `VirtualProtect` per process anyway (`22.1–22.9 vs 22.3 fps`).
- **Turning off driver background shader work (`VICTORY_D3D12_BACKGROUND=0`):** No gain.
- **Pre-compiling 50,000+ pipelines offline for higher steady-state FPS:** Eliminates first-visit compile stutters only — does not increase steady-state FPS once active scene pipelines (`~1,700`) are cached.
- **Removing TAA:** Only saves `~1–2 ms` while destroying denoised RT GI, reflections, hair, and foliage.
- **Bulk HLSL shader replacement packs:** Replacing authentic RDNA2 RT/lighting/foliage shaders with simplified HLSL approximations yields noticeably softer, flatter lighting and foliage. Project Luna stays 100% clean-room with authentic console shaders.

---

## 4. Benchmarking & Tooling Pitfalls

1. **Never test with new temporary EXE filenames:** NVIDIA `DXCache` keys compiled driver shaders by EXE filename. Renaming the binary for every test forces a full driver recompile and invalidates A/B comparisons. Always reuse one consistent test binary name.
2. **Never run `victory warm` without `play`'s exact shader switches:** A mismatched shader-switch set changes the shader fingerprint and wastes the entire offline warm pass.
3. **Never trust standing-still VRAM wins without a 5+ minute driving test:** Both `VICTORY_WINDOW_KB=1024` (`-1.13 GB` standing still → `+100 MB/s` Shared leak & `DEVICE_REMOVED` while driving) and `VICTORY_TEX_PARK=0` (`+2.2 fps` standing still → `4.6 fps` WDDM cliff at 7 min) looked like huge wins at spawn and failed under real streaming load.
4. **Always verify visual correctness, not just FPS logs:** `VICTORY_RECOMP_READBACK=2` showed a massive `-48%` relay-landing reduction in logs before a screenshot revealed the `#4028` stretched face/hair corruption.
