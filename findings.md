# Findings

The short version of [progress.md](progress.md). Numbers are from the test machine (Ryzen 7 5800X3D, RTX 5080, 32 GB RAM, Windows 11 Pro) on the 140 s walk route or 5–7 min driving routes, unless a line says otherwise.

**Deep-dive guides:**
- **[GPU-optimization.md](GPU-optimization.md)** — Every verified GPU, DXIL shader, HW RT, and VRAM win (and where the `33.4 ms` RTX 5080 frame actually goes).
- **[CPU-optimization.md](CPU-optimization.md)** — Every verified CPU, memory reclamation (`8.02 GB` BCn mip `MEM_RESET`), write-watch, and texture-streaming win.
- **[what-not-to-do.md](what-not-to-do.md)** — Every tested switch, eviction hack, and code change that regressed FPS, caused stutters, corrupted visuals, or crashed (with exact measurements so nobody repeats them).

## Where things stand (2026-12-08 — Experimental Build `73A6D40FE95EED69`)

> **Build label: `Experimental`** — The latest `znver3` + User-PGO Experimental build (`73A6D40FE95EED69`) adds bit-exact DXIL `CALLS=512`, lock-free `watch.rs` epoch fast-paths, the **Lunar Midnight Glass UI Suite** (Slim Pro F3 HUD, 3-bar CompileBar, Pre-Launch Splash), **Zero-Visual-Loss Memory & Stability Pack** (`DXCache` trim `-9.85 GB` committed RAM / `-3.69 GB` Shared RAM, `<3 GB` free-RAM trim, never-drop GPU culling PSOs), and the **Texture Flicker & Mip-Upgrade Fix** (`REMAP_LIMIT=262144`, unmapped-head tail preservation, 8-frame partial-mip re-check, `VICTORY_SLOT_EVICT=0`), while keeping **100% authentic native Xbox shaders**.

| Profile | fps | Median | Min / Peak | Submit / Prep | VRAM / RAM |
| --- | --- | --- | --- | --- | --- |
| Series S, native (heavier save, 2026-12-03) | 23.8 | 43.5 ms | — | ~34 ms | — |
| Series S, native (`Luna.exe` `v2026.12.04.06`, `PGO + x86-64-v3`) | 29.2 | 34.2 ms | — | — | — |
| Series X 1440p, native (no HW RT, 2026-12-04) | 24.4 | 41.0 ms | 17.3 / 29.7 | 34.1 ms | — |
| Series X 1440p, native + HW RT ON baseline (`SAMPLED_MARKS=1`, `TEX_PARK=1`, 2026-12-06) | 18.0 | 56.8 ms | — | ~20–34 ms | 14.8 GB / 32+ GB |
| Series X 1440p, native + HW RT ON — 6.5 min driving (`LOD=0.5`, `MEM_RESET` + `HWRT_FAST_TRACE`, 2026-12-07) | 26.0 | 39.8 ms | 26.8–29.8 final 2 min | 18.2–23.4 ms | 13.4 GB / 18.4 GB WS |
| **Series X 1440p, native + HW RT ON — Full `LOD=1` (Experimental, 2026-12-07)** | **29.62 avg / 29.5 med** | **31.8–33.9 ms** | **28.7 min / 31.0 peak** (`0` >50 ms) | **22.2 ms** | **12.44 GB VRAM (`2.46 GB` free) / 27.4 GB commit** |
| **Series S, native + HW RT ON — Full `LOD=1` (Experimental, 2026-12-07)** | **35.5 avg / 36.0 med** | **27.8–28.9 ms** | **34.8 min / 37.0 peak** (`0` >50 ms) | **17.6 ms** | **9.57 GB VRAM (`5.64 GB` free) / 22.0 GB commit** |

- **Native 1440p HW RT at full `LOD=1` now hits ~30 fps on RTX 5080 (+65% over the 18.0 fps baseline):** moving from `18.0 fps` (`56.8 ms`) to **`29.62 fps` avg / `31.0 fps` peak (`31.8–33.9 ms` median, p95 `35.8–38.7 ms`, p99 `36.7–41.3 ms`, `0` frames >50 ms)** on Series X 1440p `LOD=1` — and **`35.5 fps` avg / `36.0 fps` median (`27.8–28.9 ms`, `0` >50 ms)** on Series S with full HW RT ON (`14/14` lifted shaders, `0` software fallbacks, **0 errors, no DLSS, no FG, 100% authentic native shaders**).
- **2026-12-07 verified wins (active in current Experimental Fat-LTO + User-PGO `znver3` build):**
  1. **`Due::ordered_with_priority` (`again_unloaded → fresh → rechecks` when `VICTORY_SAMPLED_MARKS=0`, `descriptor/host.rs`):** Fixed a queue starvation bug where `VICTORY_SAMPLED_MARKS=0` left the `hot` queue empty and let `17,553` old unchanged `RECHECK_FRAMES` rechecks drain ahead of `6,092–12,450` brand-new waiting textures (causing playdough pop-in). Serving `again_unloaded` (`FLAG_SOON`/`FLAG_MAPPED`) → `fresh` → `rechecks` lifted Series X `LOD=1` from `27.64 → 29.62 fps` (`-2.11 ms` prep, `-1.42 GB` VRAM, `-1.87 GB` RAM) and Series S + HW RT from `32.0 → 36.0 fps` (`-4.8 ms` prep, `-1.85 GB` VRAM).
  2. **`VICTORY_INDIRECT_MERGE=1` (`autotune.rs`):** Merges adjacent compatible `ExecuteIndirect` calls into single executions.
  3. **Upstream `VIctory-xmem` CPU/lock ports:** out-of-lock placed texture creation in `resource::texture_at` (PR #355), 128-byte cache-line-padded descriptor lock stripes `PaddedMadeLock` (PR #572), `diagnostics`-gated `NAMED_WHOLE` counters (PR #505), and thread-local `CountBatch` draw/dispatch batching (PR #511).
  4. **`MEM_RESET` CPU mip reclamation (`VICTORY_DISCARD_UPLOADED_MIPS`, `xmem.rs`):** marks interior 64 KiB pages of already-uploaded BCn textures with `VirtualAlloc(..., MEM_RESET, PAGE_READWRITE)` (never `DiscardVirtualMemory`). Reclaimed **`8,215 MiB` (`8.02 GB`)** of duplicate CPU RAM across `15,889` textures over 6.5 min driving, leaving **`3.7 GB` FREE physical RAM** on a 32 GB PC (`18.4 GB` working set).
  5. **`VICTORY_HWRT_FAST_TRACE` (`hwrt.rs`):** forces `PREFER_FAST_TRACE` on static world BLASes for faster Blackwell RT traversal.
  6. **`VICTORY_CARD_METER=0` by default (`autotune.rs`):** removes ~`484` `EndQuery(TIMESTAMP)` + `242` `ResolveQueryData` calls/frame in release builds (`+1.40 fps` / `+4.7%` on identical-camera A/B).
  7. **Group B DXIL shader optimizations ported from `VIctory-SandBar` (`opt.rs`, `lower.rs`):** pure `WaveReadLaneFirst` waterfall self-loop collapse (`789aab44` / `7bda1047`), bitcast/sign/abs peeling in `rdna::LEGACY` self-product checks (`1fbfc399`), and `bounded()` finiteness propagation (`082561de`).
  8. **Zero-alloc flat-arena `nothing_new_all` (`watch.rs`, `shadow.rs`, `host.rs`):** removes `~11,000+` per-frame `Vec<u64>` heap allocations on `victory-submit`.
  9. **4× faster unmapped-texture VRAM sweep (`resource.rs`, `PART=32,768`) + `VICTORY_CARD_WINDOWS_IDLE_MS=5000` + `VICTORY_RECOMP_READBACK=3` (lifecycle-only Heap 0/2 `MEM_RESET`, zero readback skipping).**
  10. **Reverted `VICTORY_TEXTURE_WRITTEN_SINCE=1`:** Disabled `heap_recheck()`, leaving high-res mips streamed into already-mapped memory stuck as playdough (replaced by `Due::ordered_with_priority` above; logged in [what-not-to-do.md](what-not-to-do.md)).
  11. **Hardware-autotuned `victory warm`, compact `F3` HUD, and upgraded `F1` menu:** `76,642` unique pipelines cached, 0 runtime compile stalls.
- **The bottleneck is now 95–99% GPU-bound on Series X 1440p HW RT ON:** `cardmeter` (`33.4 ms` GPU breakdown) shows almost every top pass is a translated compute shader (`3.04 ms`, `2.03 ms`, `1.84 ms`, `1.20 ms`, `0.95 ms`, `0.94 ms`, `0.84 ms`), with only 1 graphics pass (`0.91 ms`) in the top 10. See [GPU-optimization.md](GPU-optimization.md) for the full breakdown.
- **Per-pipeline GPU breakdown (`VICTORY_CARD_METER_PIPELINES=1`, `45.9 ms` total GPU, `41.5 ms` across `1,499` bindings of `1,712` pipelines):**
  - **Top 10 shaders = `10.12 ms` (~24% of GPU time):**
    1. `[compute f22a76fcb967ee59]`: **4.2–4.5 ms** (`5,292 µs` → **`4,469 µs`** after `coalesce_ray_queries`, `-823 µs` / **`-15.5%`**; 5 `TraceRayInline` sites, `22.4 KB` DXIL, `WaveSize=32`, `barrier=0, lds=0`).
    2. `[compute 6d7fe7745ab9c6d8]`: **1.30 ms** (`554 µs` × 2.3 binds, 7 `TraceRayInline` sites, `75.9 KB` DXIL).
    3. `[compute 7b2c3c1db2298f44]`: **0.94 ms** (`1,179 µs` × 0.8, `56.5 KB` DXIL, `1,486` selects, `937` phis).
    4. `[compute 48426bae580a080c]`: **0.64 ms** (`1,577 µs` × 0.4, `3.1 KB` DXIL).
    5. `[compute 87bf9e3f2bf2f052]`: **0.58 ms** (`79 µs` × 7.3, `barrier=16, lds=269`).
    6. `[compute b58eb3ca6ee46427]`: **0.53 ms** (`658 µs` × 0.8, 8 `TraceRayInline` sites).
    7. `[compute 3592426e3e9142d8]`: **0.48 ms** (`590 µs` × 0.8, 8 `TraceRayInline` sites).
    8–10. `[vertex 25ebc92075b62822 / pixel 48e74d16cbfa45e3]` (`0.48 ms`), `[compute 2dc364df5d3278b8]` (`0.45 ms`), `[mesh fd3e058909945af2 / pixel efc089fe381c43bf-mask]` (`0.44 ms`).
  - **Next 40 shaders (#11–#50) = `~7.4 ms` (~18% of GPU time):** RT lighting/reflections, shadows, denoisers, post-processing (`0.15–0.44 ms` each).
  - **Long tail (~1,662 remaining pipelines) = `~24.0 ms` (~58% of GPU time):** GBuffer mesh/vertex/pixel draws, foliage, terrain, decals (`0.01–0.14 ms` each). All 14 RT compute shaders lift to hardware `RayQuery` (`0` software fallbacks).
- **2026-12-06 clean-room GPU & UX wins:**
  - **DXIL `coalesce_ray_queries` + wave/helper-lane folds (`victory-shader/src/emit/bitcode/opt.rs`):** exact backward CFG liveness + greedy interference coloring per `constRayFlags` reduces 5–8 live `allocateRayQuery` handles down to 2–3, cutting `#1 f22a76fcb967ee59` by **`-823 µs` (`-15.5%`)** and lifting non-PGO thin-LTO gameplay from `21.4 fps` (`48.4 ms`) to **`22.5–24.7 fps` (`40.5–44.5 ms`)**.
  - **Root signature constant-cache hint (`DATA_STATIC_WHILE_SET_AT_EXECUTE`)** on read-only root CBVs/SRVs (keeping `DATA_VOLATILE` on root UAVs).
  - **DXR Layer v2 (`hwrt.rs`, `shadow.rs`) + stage-narrowed buffer barriers (`list.rs`):** VB mega-batching in `SANITIZE_BATCH_HLSL` and read-only IB clamp skips.
  - **Instant window launch (`play.rs`):** skips blocking CMD `preload` by default so the game window opens immediately and shows live shader/pipeline progress on the in-game `CompileBar` (`VICTORY_CMD_PRELOAD=1` opts back in).
  - **External clean-room DXIL override loader (`VICTORY_SHADER_OVERRIDES` / `VICTORY_OVERRIDE_INFO` in `pipeline/overrides.rs`):** loads `<hash>.<stage>.dxil` compiled directly with `dxc -O3` from outside the repo while preserving the `HostShader` root-signature contract and automatic pipeline-library cache keying.
- **2026-12-04 CPU breakthrough (+2.66 fps / +12.3% on Series X 1440p native):** combining per-recording `HostHeap::keep_ref` deduplication (`VICTORY_KEEP_PER_LIST=1`, cutting list-threads CPU by ~8.6–13.3 ms/frame) with title thread priority cap (`VICTORY_TITLE_PRIORITY_MAX=0`, stopping spinning `HIGHEST` job threads from preempting `victory-submit`) lifted average FPS from **21.7 → 24.4**, min FPS from **11.4–13.4 → 17.3**, and cut submit time from **39.6 → 34.1 ms**.
- **Auto-Tune is built into `Luna.exe`:** detects CPU threads, physical RAM, and DXGI GPU VRAM at startup so 8 GB, 12 GB, and 16+ GB cards get the right defaults automatically (`VICTORY_AUTO_TUNE=0` disables it).

## Head-to-head with another translation layer (2026-12-09)

Same machine, same save, same spot, standing still, 180 s measured after 60 s to settle. Both on Series X settings, 1440p native, DLSS off, frame generation off, hardware ray tracing on, 60 fps cap. PresentMon from outside, `nvidia-smi` every second.

| | Other layer | Luna (`v2026.12.07` build) |
| --- | --- | --- |
| Average fps | 38.8 | 31.3 |
| Frame time p95 / p99 | 29.9 / 32.3 ms | 56.2 / 98.9 ms |
| 1% low | 30.9 fps | 10.1 fps |
| Frames over 50 ms | 0 | 468 |
| GPU busy per frame | 16.2 ms | 27.9 ms |
| Card memory | 8.2 GB | 14.0 GB + 4.5 GB spilled to system memory |
| CPU preparing per frame | 5.0 ms | 20.1 ms |
| Title memory copied per frame | 0.3 MB | 39 MB |

- **The gap is memory, not shaders.** Luna keeps host copies of the title's streamed buffers and brings them up to date every frame: 39 MB copied a frame, 9.5 ms of refreshes (4,741 of 5,735 asks copied nothing), 4.0 ms asking the write watch, 3.1 ms waiting for card fetches, and 4.4 GB of host copies on the card. The other layer writes a streamed buffer to the card once, when the title makes it, and never copies it again. Luna's card overflowing into system memory is also why its GPU busy time is so much higher.
- **Not quite like for like.** The other layer ran with its hand-written replacement shaders turned off (none loaded), at native 1440p. Without them it cannot translate five compute programs, the ray-traced local shadow passes (`CS_TraceShadowRays_*`), and drops their dispatches, so in this run it did not trace local shadows at all. Part of its lower GPU time is work it skipped. Its documented defaults also upscale from a lower internal resolution, which this test turned off. The CPU and memory gap (5 ms against 20 ms preparing, 0.3 MB against 39 MB copied a frame) is real either way.
- **Its replacement shaders, as its own source describes them:** most are the translator's own output decompiled to HLSL, keeping the game's alpha-test code for ray hits that are not opaque, with each departure from the console code listed. About a dozen are restructured by hand and say they compute the same thing. Neither the source nor its documentation mentions fewer rays, forced-opaque GI rays, fewer raymarch steps or cheaper denoisers. None of that was checked pixel for pixel.

## Streamed buffers on the card: what the first try taught (2026-12-09)

A local experiment (`VICTORY_PIECES=1`, not in any release yet) rebuilt that idea on Luna's own copies. The title's buffer creation and release are hooked, and a streamed buffer's bytes go once into card memory the CPU can map (GPU upload heaps, found by capability, not by card name). Lookups answer with that piece first. About 66,000 buffers (about 800 MB) went to the card with no errors. Lessons, each found by measuring:

- **Every per-buffer object costs something per frame.** Each piece was its own host copy, and Luna's once-a-frame pass over the bindless heap's ~81,000 buffer views asked every one of them for a refresh: 99,000 to 160,000 refreshes a frame that copied nothing (13.7 fps). Leaving pieces out of that pass and out of the lists' refresh queues brought it back to break-even (28.3 fps against 28.9 with pieces off, same exe).
- **Pieces replace host copies one for one.** With pieces on, host copies on the card fell from 4,395 MB to 3,067 MB while pieces held 1,342 MB, and the texture queue went from "no room, new textures wait" to "room". The remaining 3 GB of host copies is mostly not streamed buffers.
- **A buffer is often made before its bytes arrive.** DirectStorage fills it afterwards, through physical pages the write watch never sees. A piece copied at creation kept the old bytes, and textures flickered. Pieces must take those late writes too.
- **The GPU writes some buffers that the title reads back.** A piece keeps a shader's write on the card only, so the title kept reading old data: blurry textures (the title never saw which sharper levels were asked for) and weak ray tracing. Buffers a shader may write (unordered access) have to stay host copies, and the layer's own CPU-side buffer copies into title memory must reach the pieces too.
- **New builds start with a cold pipeline library.** A changed translator empties the shared host pipeline library, so the first run of any new build compiles shaders the whole time (5.1 fps). Measure only the second run, and expect the stable build to rebuild its library once afterwards.

## Where the frame time goes

- **One thread decides the frame: the submitting thread.** It prepares and sends each frame's work, 80-87% busy. The other worker threads are 55-65% busy.
- About 14 ms a frame of that thread is **refreshing buffers**: finding what the game changed in its memory and copying it up to the graphics card.
  - About 4-6 ms of that is asking Windows which pages were written.
  - One 174 MB buffer is refreshed about 12 times a frame.
- Per frame about 35-56 MB is copied, at about 4.5 GB/s. Bursts reach 100-115 MB and drop the frame rate to 16-17 fps.
- **Most of what is checked has not changed.** Of about 9,000 refreshes a frame, 8,000 find nothing new. When something did change, only 10-20% of the bytes sent are new, in runs of 20-40 bytes spread over every page.
- The rest of the CPU time is spread out with no single hotspot: the graphics driver (about 17%), descriptor work for each draw, texture decoding, and the guard faults the game takes when it writes to watched memory (about 5,000 a second, each cheap).
- **GPU side:** about 21 ms a frame of commands in 5,000-6,000 small commands. No single shader is over 1.2 ms.

## What helped (all settings, no code)

| Change | Effect |
| --- | --- |
| `VICTORY_KEEP_PER_LIST=1` (per-recording `HostHeap::keep_ref` deduplication) | -8.6 ms/frame list-threads CPU, +0.65 fps |
| `VICTORY_TITLE_PRIORITY_MAX=0` (cap spinning title job threads; Darner #199) | **+2.18 fps** alone, **+2.66 fps (+12.3%)** combined with `KEEP_PER_LIST=1` (submit 39.6 → 34.1 ms, min 11.4 → 17.3 fps) |
| A reserved core for the submitting thread (`VICTORY_SUBMIT_CORE=1`) | +1-2 fps |
| Thread tuning (`THIN_THREADS=5`, `WIDE_THREADS=2`, `LAND_SKIP=1`, `HELPER_PRIORITY=2`) | +11% with ray tracing on |
| `VICTORY_SUBMIT_CORE_ALONE=0` | frame swings cut from about 60% to about 30% |
| Write-combined uploads (`VICTORY_WC_BAR=1`) | about +1 fps |
| No whole-process memory walk every 5 s (`VICTORY_PROCESS_MEMORY=0`) | removes the 100+ ms hitches |
| Texture checks spread over frames (`VICTORY_TEXTURE_TURN_SPREAD=1`) | a small but steady gain |
| A short cap on waiting for new pipelines (`VICTORY_SCREEN_WAIT_MS=500`) | shorter freezes in new areas |
| Series S profile instead of Series X | 24.9 → 30.6 fps on the lighter save |
| A bigger page file (48-64 GB) | stopped pipeline creation failing when Windows ran out of commit |

## What did not help (measured)

Each of these was built or switched on and measured against the same baseline. None moved the frame rate beyond noise, or it made things worse.

- **Removing textures entirely**: no gain. Texture work follows streaming, not the number of draws.
- **Capping the game's memory to 16 GB**: no change in speed, on Series S and on Series X (where the game otherwise holds ~19.4 GB). It is kept for the RAM it frees: `Play-Luna.cmd` applies it through `scripts/ram-cap.ps1`.
- **Checksumming textures less often** (adaptive back-off): checksum work halved, no fps gain.
- **Moving the texture pass to helper threads**: worse, from lock contention.
- **Opening more memory blocks per guard fault**: much worse (25 vs 29 fps). It cut no faults and added copies.
- **Narrowing refreshes to the changed pieces of a buffer**: no gain. The cost is in the checking, not the copying.
- **Sending only the changed dwords** (`VICTORY_SEND_CHANGED=1`): slower. The changes are too small and too scattered.
- **More copy threads** (`WIDE_THREADS` 4 or 6): no gain. The copies are limited by memory bandwidth and the driver.
- **Turning off the driver's background shader work** (`VICTORY_D3D12_BACKGROUND=0`): no gain.
- **Letting the card read the game's memory in place**: 2.6-3.3 fps, because the GPU reads across PCIe.
- **Hashing and caching buffer copies** (a common suggestion): already done. The expensive part is knowing what changed, not copying it.
- **A per-frame view cache, read-back pools, a write epoch, other forks' copy changes**: no gain.
- **2nd Direct host queue for async compute (`VICTORY_ASYNC_QUEUE=1`, 2026-12-06):** deadlock-free and zero crashes over 60 s (`19.9 fps / 50.0 ms`), but 7.0 cross-queue fence waits per frame prevented net GPU overlap. Kept opt-in.
- **Marking `waveGetLaneIndex` as `Effect::Pure` in DXIL `opt.rs` (2026-12-06):** `+1.3 ms` regression (`20.3 fps / 49.7 ms`) from Blackwell VGPR live-range pressure. Reverted.
- **Hoisting `RayQuery::Committed*` reads (`hoist_ray_query_committed_reads`, 2026-12-06):** `+6–11 ms` regression (`18.2–21.1 fps`) by stretching committed scalar live ranges across downstream branches on Blackwell. Reverted (`coalesce_ray_queries` alone kept).
- **Pre-compiling 50,000+ pipelines offline:** eliminates first-visit stutter only — does not increase steady-state FPS once active scene pipelines (~1,700) are cached.
- **`VICTORY_SHADER_OPT=511` (`WIDE` 4-dword load coalescing on RTX 5080, 2026-12-06):** severe Blackwell regression (`39.2 ms → 63.7–75.5 ms` GPU; `#1 f22a76fcb967ee59` `3.7 → 9.7–11.6 ms`) from 4-aligned VGPR tuple pressure and wasted loads on conditional fields. Keep default `447`.
- **Deleting dead `dx.op.allocateRayQuery` calls after coalescing (2026-12-06):** unexpectedly regressed all 4 top RT shaders by 2×–5× on Blackwell (`39.2 → 49.7 ms` GPU) while non-RT shaders stayed identical. Reverted.
- **1-to-1 mechanical DXIL→HLSL lift compiled with `dxc -O3` (2026-12-06):** `dxc` rotated/duplicated every `RayQuery::Proceed()` loop (`5 → 10` calls), regressing `#1 f22a76fcb967ee59` (`3.7 → 6.4 ms`). Algorithmic `RAY_FLAG_FORCE_OPAQUE` (`528 → 529`) on indirect GI rays cut `#1` by `-3.41 ms` (`-33%`), proving HLSL gains require algorithmic simplification rather than mechanical recompilation.
- **`VICTORY_HEAP_HOOKS=1` (2026-12-06):** caused `0x887A0007` (DXGI device removed / TDR) during loading at 37 s. Kept off.

## RAGE Heap 0/2 Readback Classification (`VICTORY_RECOMP_READBACK=2`, 2026-12-06)

- Enabling `VICTORY_RECOMP_READBACK=2` (`mem_hook.rs` + `recomp_mem.rs`, hooking `AllocResourceMemoryFromHeap0or2` and `FreeResourceMemoryFromHeap0or2`) + wiring `recomp_mem` GPU-only subrange refresh-skip into `shadow.rs` / `watch.rs` ran with **0 crashes** on Series X 1440p HW RT and delivered:
  - **GPU compare passes:** `343` → **`105`/frame** (`-69.4%`)
  - **GPU hash passes:** `44` → **`23`/frame** (`-47.7%`)
  - **Copyback / relay landing:** `7.3 ms` → **`3.8–4.7 ms`** (`-48%`)
  - **GPU→CPU readbacks skipped:** **`~900/frame` (`75–80 MB/frame`)** + **`+110` GPU-only subrange refreshes/frame**
- **Reverted to opt-in (`VICTORY_RECOMP_READBACK=0` by default, 2026-12-06):** in-game visual inspection caught `VICTORY_RECOMP_READBACK=2` reproducing the `#4028` `UNIFIED_ALIAS` face/hair-pulled-to-a-point artifact (skipping readbacks on Heap 0/2 skinning/face-morph buffers aliased across overlapping `Shadow` windows). Kept opt-in only for research.

## Study of `VIctory-SandBar` (credit: `SandBar-developer/VIctory-SandBar`, 2026-12-06)

Studying [`SandBar-developer/VIctory-SandBar`](https://github.com/SandBar-developer/VIctory-SandBar) (same `VIctory-NVIDIA` upstream lineage, GPL-3.0) surfaced four concrete fixes and ideas applicable to Project Luna:

1. **DXIL `RayQuery` matrix op swap (`187` vs `188`, originally found in `VIctory-NVIDIA` #214):** our `victory-shader/src/emit/shader.rs` currently swaps `COMMITTED_OBJ_TO_WORLD_3X4` (`187`, should be `188`) and `CANDIDATE_WORLD_TO_OBJ_3X4` (`188`, should be `187`) per Microsoft's DXIL spec, causing interior light flicker under HW RT.
2. **HW RT stability & visual fixes:** snapshotting `Transform3x4` (12 floats) at record time for deferred BLAS builds (preventing garbage kilometer-wide triangles), fixing TLAS `Arc` ref-count clone breaking reuse, checking cached CPU-decoded meshlet IBs against title memory, and keeping shader-written RT inputs on the card (`rtcard.rs`).
3. **Automatic working-set RAM pinning (`SetProcessWorkingSetSizeEx`):** dynamically pins the game's working set every 2 s up to `RAM - max(RAM/8, 4 GiB)` (`28 GiB` on 32 GB PCs) to stop Windows from paging the title out to disk.
4. **`VICTORY_MEMORY_MODEL=optimistic`:** alternative memory model replacing write-watch polling on read-only GPU arena ranges with explicit writer notifications.

## Compared with a friend's private tree (lew, 2026-12-03)

lew shared a private tree (GPL-3.0) with permission. It started from an older base of the same layer, but carries more than 1,000 measured runs of its own work.

- Most of its measured speed-ups already exist in our tree in another form: in-place copies, a step index, notes on unmapped blocks, a separate descriptor-sync thread, and thread priorities.
- **Two are new to us, and were measured on our build** (Series X):
  - **Title thread affinity left to Windows** (`VICTORY_TITLE_AFFINITY=free`). lew measured -5.7 ms a frame. Our tree already has the switch, off by default. **Here, four runs a side: 22.9 fps mean (22.3-23.3) against 21.1 (18.6-23.0).** The 679 ms hitch of the first round did not come back. `free` is the steadier choice.
  - **Skipping the game's flag writes that change nothing** (`VICTORY_SKIP_SAME_STORES`). It patches five places in build 1.0.2.1, which otherwise trip the write guard every frame. lew measured -1.6 ms a frame and refresh copying cut from 26.5 to 8.4 ms. **Here: about -4 fps, rejected** (17.7 / 18.0 against 21.7 / 22.3). Refreshes took 57.5 ms a frame instead of 15.7: our write guard pays more for blocks that stay locked than lew's does.

## The refresh, measured (2026-12-03)

- The refresh cost is not copying. It is **making memory blocks read-only again** after the game writes them, so the next write is caught: about 450-600 blocks of 64 KiB a frame, about 21 microseconds each, 12.5 ms a frame on all threads, plus about 6 ms a frame waiting for the lock that guards them.
- The blocks are spread out: 1.3 blocks per call, each block re-protected about 0.3 times a frame. Joining calls would save little.
- **Changing the protection outside our lock** (`VICTORY_PROTECT_UNLOCKED=1`): no gain (22.1 / 22.9 fps against 22.3). Windows does these changes one at a time per process, so the wait only moved into Windows.
- **Slow runs:** some walks run at 15-19 fps from start to end (3 of the last ~60). **A slow run makes the same copies at half the speed** (1.9 GB/s against 3.8-4.0 GB/s) for the whole run. Re-protects, the guards' lock, RAM, page faults and start-up are all the same as in normal runs. Being tested: the graphics card's PCIe link (Gen 4 x16 in eight normal walks; no slow walk logged yet).

## Tier 1 Native 1440p HW RT Wins (`VICTORY_TEX_PARK=0` + `VICTORY_SAMPLED_MARKS=0` + `VIctory-SandBar` Fixes, 2026-12-06)

Measured on the Ryzen 7 5800X3D + RTX 5080 (16 GB) at true 100% 2560×1440 Native, HW RT ON, No DLSS, No FG, zero quality loss (30 s heavy-save route):

| Configuration | Route FPS | Median Frame | Draws/frame | Delta vs Baseline |
|---|---:|---:|---:|---:|
| Baseline (`SAMPLED_MARKS=1`, `TEX_PARK=1`) | `18.0 fps` | `56.8 ms` | `3,496` | — |
| + `VICTORY_TEX_PARK=0` (`SAMPLED_MARKS=1`) | **`20.2 fps`** | **`49.4 ms`** | `3,318` | **`+2.2 fps` (`-7.4 ms`)** |
| + `VICTORY_SAMPLED_MARKS=0` + DXIL `187`/`188` (`TEX_PARK=0`) | **`22.1 fps`** | **`45.3 ms`** | `4,226` | **`+4.1 fps` (`-11.5 ms`)** |
| Final Fat-LTO build (`SAMPLED_MARKS=0`, `TEX_PARK=0` on 16 GB+ auto-tune, SandBar HW RT fixes) | **`22.5 fps`** | **`43.7 ms`** | **`4,930`** | **`+4.5 fps` (`-13.1 ms`, peak `28.2 fps / 35.5 ms`, 0 crashes)** |
| + `VICTORY_LATE_WAIT_LISTS=512` (eliminates `8.1 ms` `256 lists in the air` drain settles) | **`23.5 fps`** | **`41.8 ms`** | `3,910` | **`+5.5 fps` (`-15.0 ms`, `0.0 ms` settles, peak `28.6 fps / 34.9 ms`)** |
| + `VICTORY_NEW_BATCH=1` (batched write-journal read across refresh flushes) | **`24.6 fps`** | **`41.8 ms`** | `3,499` | **`+6.6 fps` (`+36.7%`, `9.0 s` at ≥30 fps, peak `29.8 fps / 33.5 ms`, longest spike `191.7 → 134.9 ms`, 0 crashes)** |

- **`VICTORY_TEX_PARK=1`, `VICTORY_TEX_PARK_PERCENT=96`, `VICTORY_TEX_PARK_LESS_MB=384` on 16 GB+ GPUs (revised 2026-12-07):** `VICTORY_TEX_PARK=0` gained `+2.2 fps` (`-7.4 ms`) over the old 90% default, but on 7-minute exploration runs VRAM crossed `15,248 / 14,980 MB` and hit the Windows WDDM eviction cliff (`4.6 fps`). Setting `TEX_PARK=1` with `TEX_PARK_PERCENT=96` and `TEX_PARK_LESS_MB=384` keeps normal gameplay 100% in GDDR7 while acting as a pure safety valve against the WDDM cliff. Never lower `TEX_PARK_PERCENT` below `96` on 16 GB cards (see [what-not-to-do.md](what-not-to-do.md)).
- **`VICTORY_SAMPLED_MARKS=0` by default (`-4.1 ms` / `+1.9 fps` on top of `TEX_PARK=0`; credit: `VIctory-SandBar` `533eecf` / upstream `0185ab56`):** `VICTORY_SAMPLED_MARKS=1` injected a root UAV (`SLOT_SAMPLED`) + `waveIsFirstLane` + `atomicBinOp` into ~839 pixel shaders even when `VICTORY_SAMPLED_EVICT=0` was off, disabling hardware early-Z / ZCULL across the GBuffer/foliage/terrain long tail. Disabling it restores early-Z with identical visuals.
- **`VIctory-SandBar` / upstream `VIctory-NVIDIA` fixes landed:**
  - Fixed DXIL `RayQuery` matrix op swap (`187` = `CANDIDATE_WORLD_TO_OBJ_3X4`, `188` = `COMMITTED_OBJ_TO_WORLD_3X4`, `VIctory-NVIDIA #214`).
  - Ported TLAS `Arc` clone reuse fix (`7fb56e9` / `a27e063`) and deferred BLAS `Transform3x4` snapshot (`bc5eaf3` / `6a5f7ee`, `VICTORY_HWRT_TX_COPY`).
  - Verified automatic working-set RAM pinning (`keep_ram_auto`, `b0997d1`) is active.
- **Diagnostic note on `recomp_mem::on_free` shadow reclamation:** Wiring `on_free` into `shadow::let_go_idle` ran 10+ minutes with 0 crashes, but reclaimed `0 MB` because `LOOSE` windows are 4 MiB slabs shared by dozens of ~200 KiB Heap 0/2 allocations (`~5,400` allocs across `~1,083 MB`), so freeing a single allocation leaves live neighbors in the same 4 MiB slab.
- **Tier 2 RayQuery audit:** Verified `rayquery.rs` already emits per-site `RAY_FLAG_FORCE_OPAQUE` (when no non-opaque candidate callback exists) plus `SKIP_PROCEDURAL_PRIMITIVES`, and `coalesce_ray_queries` already retains one live `allocateRayQuery` per distinct `constRayFlags`.

## Post-Tier-1 GPU Profile (`VICTORY_CARD_METER_PIPELINES=1`, 2026-12-06)

Profiling the new Fat-LTO build (`SAMPLED_MARKS=0` + `TEX_PARK=0` + DXIL `187`/`188` + SandBar HW RT fixes) on Series X 1440p Native + HW RT ON revealed a major bottleneck shift:

- **Total GPU list time dropped from `41–46 ms` → `32.6 ms` (`28.9–36.1 ms` steady)** — the RTX 5080 is now **under the `33.3 ms` (30 fps) GPU budget** at true 100% 1440p Native with HW RT ON.
- **Sum of all 1,643 pipelines dropped from `~41.5 ms` → `26.4 ms`** (`1,155` bindings/frame); our upload + compare GPU lists are down to `0.1 ms + 0.1 ms`.
- **Top remaining GPU pipelines:** `#1 a53a7977fe762268` (`2.41 ms`), `#2 7b2c3c1db2298f44` (`0.87 ms`), `#3 48426bae580a080c` (`0.46 ms`, BLAS/TLAS build window), `#4 2dc364df5d3278b8` (`0.44 ms`), `#5 b8f3f7979d6bbc50` (`0.38 ms`), `#6 8f8dd4e691330c74` (`0.34 ms`).
- **New primary gap to 30 fps (`43.7 ms → 33.3 ms`):** CPU submission & pipeline bubbles (`preparing_ms: 19.8 ms`, `submit_ms: 21.0 ms`, `victory-send: 8.7 ms`, `1.6 ms` settles on `256 lists in the air`, `gpu_idle_ms: 2.5–6.4 ms`, and `6.2 ms` inter-list GPU bubble between `26.4 ms` shader work and `32.6 ms` list time).

## Next

1. **Continue DXIL shader optimization on the top compute passes** (`3.04 ms`, `2.03 ms`, `1.84 ms`, `1.20 ms` in `cardmeter`) — the RTX 5080 is now 95–99% GPU-bound, so every millisecond shaved in `victory-shader` converts directly into steady-state native 1440p HW RT FPS.
2. **Drive down the remaining `~8,500–9,500` no-op buffer refresh checks/frame** on `victory-submit` so `LOD=1.0` stays inside 32 GB RAM and `< 20 ms` CPU prep.
3. **Measure `VICTORY_TEXTURE_WRITTEN_SINCE=1` (`4a2dd530`) in long driving runs** to quantify the pop-in reduction and CPU texture-pass savings on RTX 5080.
