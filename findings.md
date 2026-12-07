# Findings

The short version of [progress.md](progress.md). Numbers are from the test machine (Ryzen 7 5800X3D, RTX 5080, 32 GB) on the 140 s walk route, unless a line says otherwise.

## Where things stand (2026-12-06)

| Profile | fps | Median | Min / Max | Submit thread | GPU busy |
| --- | --- | --- | --- | --- | --- |
| Series S, native (heavier save, 2026-12-03) | 23.8 | 43.5 ms | — | ~34 ms | 24.4 ms |
| **Series S, native (`Luna.exe` `v2026.12.04.06`, `PGO + x86-64-v3`)** | **29.2** | **34.2 ms** | — | — | **~26 ms** |
| Series X 1440p, native (no HW RT, 2026-12-04) | 24.4 | 41.0 ms | 17.3 / 29.7 | 34.1 ms | 34.0 ms |
| Series X 1440p, native **+ HW RT ON** (`v2026.12.06.09`, Fat-LTO `znver3` + PGO) | 22.0 | 45.5 ms | — | ~10–14 ms prep | 45.9 ms |
| **Series X 1440p, native + HW RT ON (post-`v2026.12.06.09` DXIL ray-query coalescing + wave folds, non-PGO)** | **22.5–24.7** | **40.5–44.5 ms** | **14.8–18.8** (9,200-draw scenes) | **~10–14 ms prep** | **~41–45 ms** |

- **The bottleneck has flipped to 100% GPU-bound on Series X 1440p HW RT ON:** after CPU prep & thread-scheduling wins (Layers 1–7, `VICTORY_UNDER_THREADS=8`, inline `Batch::add` caching), CPU prep sits at **~10–14 ms** while the RTX 5080 spends **~41.5–45.9 ms** executing translated shaders and barriers.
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
- Default-enabled (`VICTORY_RECOMP_READBACK=2`, opt-out with `=0`).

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

## Next

1. **Fix DXIL `187`/`188` `RayQuery` matrix swap + add automatic working-set RAM pinning** (credited to `VIctory-SandBar` / upstream `VIctory-NVIDIA` #214).
2. **Cut Luna's VRAM (`13.5 GB + 4.0 GB` Shared PCIe spill → `< 12 GB`, 0 spill) and CPU prep (`17 ms → ~8–10 ms`)** inside our own codebase via clean-room `recomp_mem::on_free` VRAM reclamation and explicit writer/lifecycle tracking.
3. **Zero-tradeoff DXIL & GPU barrier wins** for the 24 ms long tail (`~1,662` pipelines).
