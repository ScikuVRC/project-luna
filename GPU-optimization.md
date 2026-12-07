# GPU Optimization Guide

Measured GPU, DXIL shader, HW RT, and VRAM optimizations in Project Luna. All numbers are from the reference rig (**Ryzen 7 5800X3D, RTX 5080 16 GB Blackwell, 32 GB RAM, Windows 11 Pro**) at **true 100% native 2560×1440 with HW RT ON** (no DLSS, no frame generation, zero visual downgrade).

For CPU, memory, and streaming work see [CPU-optimization.md](CPU-optimization.md). For ideas that regressed FPS, broke visuals, or crashed see [what-not-to-do.md](what-not-to-do.md).

---

## 1. Baseline → Current Native 1440p HW RT Trajectory

| Stage | FPS (avg / med) | Frame time | GPU busy | Key change |
| --- | --- | --- | --- | --- |
| Baseline (`SAMPLED_MARKS=1`, `TEX_PARK=1` @ 90%) | `18.0 fps` | `56.8 ms` | `41–46 ms` | Stock defaults |
| + `TEX_PARK` kept in GDDR7 (`96%` safety valve) | `20.2 fps` | `49.4 ms` | `~39 ms` | Stopped PCIe texture spillover (`-7.4 ms`) |
| + `VICTORY_SAMPLED_MARKS=0` + DXIL `187`/`188` | `22.1–22.5 fps` | `43.7–45.3 ms` | **`32.6 ms`** | Restored hardware early-Z / ZCULL (`-4.1 ms`) |
| + `LATE_WAIT_LISTS=512` + `NEW_BATCH=1` | `24.6 fps` | `41.8 ms` | `~33 ms` | Eliminated `8.1 ms` `256 lists in the air` drain settles |
| + `MEM_RESET` + `VICTORY_HWRT_FAST_TRACE` (6.5 min drive) | `26.0 / 25.2 fps` | `39.8 ms` | `95–99%` | Static BLAS `PREFER_FAST_TRACE` + 0 paging |
| + `VICTORY_CARD_METER=0` + Group B DXIL opts (`LOD=0.5` spawn A/B) | `29.75 / 31.10 fps` | `32.2 ms` | `33.1 ms` | Removed ~484 timestamp queries/frame (`+1.40 fps`, `31.90` peak) |
| **Experimental Build (`LOD=1` Series X 1440p + HW RT, 2026-12-07)** | **`29.62 / 29.5 fps`** | **`31.8–33.9 ms`** | **`12.44 GB` VRAM (`2.46 GB` free)** | `again_unloaded → fresh → rechecks` + `INDIRECT_MERGE=1` (`31.0` peak, `0` >50 ms) |
| **Experimental Build (`LOD=1` Series S + HW RT, 2026-12-07)** | **`35.5 / 36.0 fps`** | **`27.8–28.9 ms`** | **`9.57 GB` VRAM (`5.64 GB` free)** | Full `14/14` HW RT shaders lifted, `0` >50 ms, `17.6 ms` prep, `22.0 GB` RAM |

---

## 2. Where the `33.4 ms` RTX 5080 Frame Actually Goes

With `VICTORY_SAMPLED_MARKS=0` and CPU prep down to `~18–23 ms`, the RTX 5080 is **95–99% GPU-bound** (`0.4–1.0 ms` idle behind CPU). Profiling with `VICTORY_CARD_METER=1` + `VICTORY_CARD_METER_PIPELINES=1` shows:

- **Almost every top pass is a translated compute shader**, not rasterization:
  - Top compute passes: `3.04 ms`, `2.03 ms`, `1.84 ms`, `1.20 ms`, `0.95 ms`, `0.94 ms`, `0.84 ms`.
  - Only **1 graphics pass** (`0.91 ms`) appears in the top 10.
- **All 14 RT compute shaders lift to hardware `RayQuery`** (`0` software fallbacks).
- **Upload + compare host GPU lists** are down to `0.1 ms + 0.1 ms`.
- Because the GPU is saturated, **any work shifted onto the GPU (e.g., GPU detiling) slows the frame down**, and **any millisecond saved in DXIL shader optimization converts directly into FPS**.

---

## 3. Verified GPU Wins

### 3.1 Restore Hardware Early-Z / ZCULL (`VICTORY_SAMPLED_MARKS=0`)
- **Impact:** **`-4.1 ms` / `+1.9 fps`** on RTX 5080; dropped total GPU list time from `41–46 ms` → **`32.6 ms`** (under the `33.3 ms` 30 fps GPU budget).
- **Why:** `VICTORY_SAMPLED_MARKS=1` injected a root UAV (`SLOT_SAMPLED`) + `waveIsFirstLane` + `atomicBinOp` into ~839 pixel shaders even when `VICTORY_SAMPLED_EVICT=0` was disabled. A pixel shader with a UAV write forces the GPU to disable hardware early-Z / ZCULL across the entire GBuffer, foliage, and terrain long tail.
- **Credit:** `VIctory-SandBar` (`533eecf`) / upstream (`0185ab56`).
- **Rule:** Keep `VICTORY_SAMPLED_MARKS=0` and `VICTORY_SAMPLED_EVICT=0` permanently.

### 3.2 VRAM Safety Valve Without PCIe Spillover (`VICTORY_TEX_PARK=1`, `96%`, `384 MB`)
- **Impact:** **`-7.4 ms` / `+2.2 fps`** vs the old 90% parking threshold, while preventing the Windows WDDM eviction cliff (`4.6 fps`) on 7-minute open-world drives.
- **Why:** `TEX_PARK` does **not** free VRAM — it moves textures from fast GDDR7 into slow PC Shared RAM over PCIe. At `90%` (~13.3 GB on a 16 GB card), active textures spilled to PCIe and throttled shader fetches. Turning `TEX_PARK=0` completely off fixed the spillover but let VRAM cross `15,248 / 14,980 MB` during long drives, tripping WDDM's render-target eviction cliff.
- **Sweet spot for 16 GB+ GPUs:** `VICTORY_TEX_PARK=1`, `VICTORY_TEX_PARK_PERCENT=96`, `VICTORY_TEX_PARK_LESS_MB=384` (keeps normal gameplay 100% in GDDR7 at `14.4 / 14.8 GB` with zero WDDM cliffs).

### 3.3 Disable Always-On GPU Timestamp Queries (`VICTORY_CARD_METER=0`)
- **Impact:** **`+1.40 fps` (`+4.7%`)** on identical-camera RTX 5080 A/B (`29.70 → 31.10 fps` median, `28.95 → 29.75 fps` avg, `31.90 fps` peak, `-0.70 ms` GPU, zero visual change).
- **Why:** `cardmeter` was the only always-on GPU profiler in release builds, issuing **~484 `EndQuery(TIMESTAMP)` + `242` `ResolveQueryData` calls per frame**.
- **Rule:** Default `VICTORY_CARD_METER=0` in `autotune.rs`; pass `VICTORY_CARD_METER=1` only when actively profiling.

### 3.4 Static World BLAS `PREFER_FAST_TRACE` (`VICTORY_HWRT_FAST_TRACE`)
- **Impact:** Faster Blackwell BVH traversal on static world geometry; paired with `MEM_RESET`, sustained **`26.0 fps` avg / `25.2 fps` median** (`26.8–29.8 fps` final 2 min, `95–99%` GPU busy) over a 6.5-minute drive.
- **Why:** Forces `D3D12_RAYTRACING_ACCELERATION_STRUCTURE_BUILD_FLAG_PREFER_FAST_TRACE` (clearing `PREFER_FAST_BUILD`) on static world BLAS builds in `crates/victory-gpu/src/hwrt.rs`, paying a tiny one-time build cost for faster ray traversal on every subsequent frame.

### 3.5 Eliminate In-Flight Command-List Drain Stalls (`VICTORY_LATE_WAIT_LISTS=512`)
- **Impact:** **`+1.0 fps` (`-1.9 ms`)** (`22.5 → 23.5 fps`, `0.0 ms` drain settles).
- **Why:** The default `256 lists in the air` cap forced `1.6–1.9` GPU drain settles per frame (`8.1 ms` lost waiting for lists to retire). Raising the cap to `512` keeps the GPU fed continuously.

### 3.6 DXIL Shader Compiler Optimizations (`victory-shader`)
All shader optimizations are 100% clean-room IR/bitcode passes preserving exact RDNA2 semantics:

1. **`coalesce_ray_queries` (`opt.rs`):** Exact backward CFG liveness + greedy interference coloring per `constRayFlags` reduces 5–8 live `allocateRayQuery` handles down to 2–3 per shader. Cut the `#1` RT compute shader (`f22a76fcb967ee59`) from `5,292 µs` → **`4,469 µs` (`-823 µs` / `-15.5%`)**.
2. **Pure `WaveReadLaneFirst` waterfall self-loop collapse (`opt.rs`, ported from `VIctory-SandBar` `789aab44` / `7bda1047`):** Eliminates redundant scalarization waterfall loops when the loop body is pure and uniform.
3. **Bitcast/sign/abs peeling in `rdna::LEGACY` self-product checks (`lower.rs`, `1fbfc399`):** Recognizes more `0 * inf` legacy-mul patterns that cannot produce `NaN`, avoiding extra clamping instructions.
4. **`bounded()` finiteness propagation (`lower.rs`, `082561de`):** Propagates finite-range proofs through `i32` bitcasts, selects, constants, and bounded `Exp`, trimming redundant `NaN`/clamp guards in translated compute shaders.
5. **Root signature `DATA_STATIC_WHILE_SET_AT_EXECUTE`:** Set on read-only root CBVs/SRVs (keeping `DATA_VOLATILE` on root UAVs) so the Blackwell driver can promote constant loads into its constant cache.
6. **DXIL `RayQuery` matrix op swap fix (`shader.rs`, `VIctory-NVIDIA #214` / `VIctory-SandBar`):** Swapped `187` (`CANDIDATE_WORLD_TO_OBJ_3X4`) and `188` (`COMMITTED_OBJ_TO_WORLD_3X4`) to match Microsoft's DXIL specification, fixing interior HW RT light flicker.
7. **HW RT stability fixes (`hwrt.rs`, `VIctory-SandBar`):** TLAS `Arc` clone reuse fix (`7fb56e9`) and deferred BLAS `Transform3x4` snapshot (`bc5eaf3`, `VICTORY_HWRT_TX_COPY`) preventing stretched geometry on deferred builds.

---

## 4. GPU Ideas Tested & Rejected (Summary)

See [what-not-to-do.md](what-not-to-do.md) for full logs and root causes:
- **`VICTORY_GPU_DETILE=1`:** Steals compute from a 95–99% busy RTX 5080 (`31.10 → 30.00 fps`, `-1.10 fps`).
- **`VICTORY_SHADER_OPT=511` (`WIDE` 4-dword load coalescing):** Severe Blackwell VGPR tuple pressure (`39.2 → 63.7–75.5 ms` GPU). Keep `447`.
- **Hoisting `RayQuery::Committed*` reads / `waveGetLaneIndex` as `Effect::Pure`:** Increased Blackwell VGPR live-range pressure (`+1.3 ms` to `+11 ms` regressions).
- **Deleting dead `allocateRayQuery` calls after coalescing:** Regressed top 4 RT shaders 2×–5× on Blackwell (`39.2 → 49.7 ms`).
- **2nd Direct queue for async compute (`VICTORY_ASYNC_QUEUE=1`):** 7.0 cross-queue fence waits/frame prevented net overlap (`19.9 fps`).
- **`VICTORY_INDIRECT_BATCH=3`:** Identical-camera A/B (`29.70 vs 29.80 fps` median) — pure noise. Keep `2`.
- **Removing TAA:** Only saves ~1–2 ms while destroying denoised RT GI, reflections, hair, and foliage.
- **1-to-1 mechanical DXIL→HLSL lift with `dxc -O3`:** `dxc` rotated/duplicated `RayQuery::Proceed()` loops (`5 → 10` calls), regressing `#1` RT shader (`3.7 → 6.4 ms`).
