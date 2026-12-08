<p align="center"><img src="assets/logo.svg" alt="Project Luna" width="480"></p>

# Project Luna: 30 fps without frame generation

**Status (2026-12-08, `v2026.12.08-experimental` — EXPERIMENTAL BUILD):** True 100% Native, Full `LOD=1`, HW RT ON, No DLSS, No FrameGen, 100% authentic native shaders untouched (RTX 5080 + Ryzen 7 5800X3D):
- **Series X 1440p Native + HW RT ON (Fat-LTO `znver3` + User-PGO, `AAD8E453437728B0`):** **29.62 fps avg / 29.5 fps med / 31.0 fps peak** (min floor `28.7 fps`, last 5 s median **31.8–33.9 ms**, p95 **35.8–38.7 ms**, p99 **36.7–41.3 ms**, **`0` >50 ms, `0` >100 ms**, `preparing 22.20 ms`, VRAM **12,435 / 14,895 MB** with `2.46 GB` free, Shared `2,459 MB`, Committed `27,403 MB`, `0` errors).
- **Series S Native + HW RT ON (`AAD8E453437728B0`):** **35.5 fps avg / 36.0 fps med / 37 fps peak** (last 6 s median **27.8–28.9 ms**, p95 **32.4–37.3 ms**, p99 **33.7–44.4 ms**, **`0` >50 ms, `0` >100 ms**, `preparing 17.6 ms`, VRAM **9.57 / 15.21 GB** with `5.64 GB` free, Shared `1,834 MB`, Committed `21.99 GB`, `14/14` HW RT shaders lifted, `0` errors).
- **`luna-experimental.exe`** (`73A6D40FE95EED69`, **Experimental**, `znver3` + User-PGO — adds DXIL `CALLS=512`, lock-free `watch.rs` epoch fast-path, Lunar Midnight Glass F3 Slim Pro HUD + 3-bar CompileBar + Pre-Launch Splash, `DXCache` working-set trim, never-drop GPU culling PSOs, and Texture Flicker & Mip-Upgrade Fix). Patch: `patches/luna-2026-12-08-stability-ui-texture-fix.patch`. Builds: [Releases](https://github.com/ScikuVRC/project-luna/releases). Short version: [findings.md](findings.md).

## 2026-12-08: `v2026.12.08.2`: NVIDIA profile inside the exe, RAM floor 0 by default

Release [`v2026.12.08.2`](https://github.com/ScikuVRC/project-luna/releases/tag/v2026.12.08.2) (`luna.exe`, Fat-LTO `znver3` + User-PGO) carries everything from the entry below, plus:

1. **The NVIDIA shader-heap fix is in the exe (`patches/luna-2026-12-08-nvprofile-in-exe.patch`, `apps/victory/src/nvprofile.rs`):** at every start the exe reads the driver's 0x001abc0f value for its own file name. If it is not 2 GB (1 GB on cards under 12 GB VRAM), the exe starts itself once more as administrator to write it. Windows asks once; after that the prompt only returns if a driver update drops the profile. A "No" is remembered and not asked again. `luna.exe nvidia-profile` sets it by hand, `--status` checks it, `--remove` puts back what was there (the same backup file as the script). `VICTORY_NV_PROFILE=0` leaves the driver alone. No CMD needed; `NVIDIA-Profile-Luna.cmd` stays for older builds.
2. **`VICTORY_KEEP_RAM_GB=0` is a built-in default** (it was already off when unset; now it is named in the start's switch line, so the log shows it). `=auto` or a number in `victory-settings.txt` still override it.

## 2026-12-08: software RT builder fix, RAM floor off, NVIDIA profile script

1. **Software ray tracing's structure builder ran in no session (fixed, `patches/luna-2026-12-08-rtbuilder-ramfloor-crashprint.patch`):** with `VICTORY_HW_RT` off, the builder's check built its 53 programs load-only. Programs missing from the pipeline library were skipped instead of compiled (16 of 53 on this rig), and one failed check turned the builder off for the whole run. Rays then found nothing: the indirect light was the ambient stand-in and about 350 draws or dispatches a frame were dropped, which made "software RT" look faster than hardware RT (25.0 vs 23.4 fps). The builder's programs are now marked used and compiled, and a builder that is not ready is looked at again after 30 frames. With the fix software RT traces for real and is far slower than hardware RT: **use hardware RT.**
2. **RAM floor off by default (`VICTORY_KEEP_RAM_GB=0`, same patch, also in `settings/victory-settings.txt`):** the automatic working-set floor left Windows and the driver 2.5–3.8 GB on testers' PCs with the game holding 25–35 GB, followed by 0.3–5 fps and GPU device losses; with `=0` the losses stopped. It was no faster on the 32 GB rig. `=auto` brings the old floor back, a number sets a fixed floor.
3. **Crash reports reach the log:** the crash reporter's and the RAM floor's console prints no longer panic when Windows refuses the write (error 1453), which had hidden the real GPU error in two testers' crash logs.
4. **NVIDIA driver profile (`NVIDIA-Profile-Luna.cmd`, `scripts/nvidia-profile-luna.ps1`):** sets the driver's 0x001abc0f heap to 2 GB (1 GB on cards under 12 GB) for `luna.exe`, `victory.exe` and every `luna*.exe`, in a profile named "Project Luna". VRAM is read from the registry, not from the GPU's name. `-Status` shows it, `-Remove` puts back what was there. Needs an elevated prompt.
5. **`Play-Luna.cmd`** starts `Scarlet\luna-new.exe` first, then `Scarlet\luna.exe`.

Also measured, no change kept: a table-entry carry from the previous fill at the same root slot (only 44% of entries repeat), and the existing submission-split switches (`VICTORY_CUT_WAITING=1`, `VICTORY_JOIN_PARTS=4`): no gain over `JOIN_PARTS=8`.

## 2026-12-08: `v2026.12.08-experimental` — DXIL `CALLS=512`, Lock-Free Write-Watch, Lunar Midnight Glass UI Suite, `-9.85 GB` RAM Trim & Texture Flicker/Mip Fix

1. **Bit-Exact DXIL `CALLS=512` Promoted into `DEFAULT` (`959`, `victory-shader/src/emit/bitcode/opt.rs`):**
   - Wave-chain uniformity, `IMad`/`UMad` identities, `IMax`/`IMin`/`UMax`/`UMin` bounds & commutative CSE, `Ibfe`/`Ubfe`/`Bfi`, idempotent `FAbs`/`Saturate`, and finite `FMax`/`FMin` — verified bit-exact on RTX 5080 + WARP + `dxil.dll`.
2. **Lock-Free Write-Watch Frame-Prep Fast Path (`watch.rs`, `host.rs`):**
   - Replaced up to ~7,900 per-span `OWNED.read()` lock acquisitions & `BTreeMap::range()` walks under `JOURNAL.read()` in `nothing_new_all_flat` with a single lazy `OWNED.read()` + lock-free `WRITTEN_EPOCHS::all_within_slice` O(1) radix lookup; removed per-flush `ask_ahead` & timing `Vec` allocations (`refreshes` `12.8 → 9.9–10.5 ms`, `p95_ms_typical` `75.1 → 64.7 ms`).
3. **Lunar Midnight Glass UI Suite (`panel.rs`, `luna_ui.rs`, `splash.rs`, `pipeline/library.rs`, `pipeline/make.rs`):**
   - **Slim Lunar Pro F3 HUD (`236×192`):** `Off → Slim → Large → Off` with aligned `FPS / 1%`, `FRAME ms`, `GPU ms / % / °C`, `CPU ms`, `VRAM`, `RES • RT • UPSCALER`, and bottom frametime graph.
   - **3-Bar In-Game `CompileBar`** (`ALL PIPELINES`, `SHADERS`, `ACTIVE PIPELINES`) + **Pre-Launch Shader & Pipeline Compiler Window** (`splash.rs`) with live ETA and `CONTINUE TO GAME (ENTER)`.
   - **RAM-Aware Boot Preload (`VICTORY_EARLY_ALL=1`)** + translator-update cache preservation (`is_stale_pipeline_entry`).
4. **Zero-Visual-Loss Memory & Stability Pack (`dxcache_trim.rs`, `host.rs`, `pipeline.rs`, `pipeline/make.rs`):**
   - Paced `VirtualUnlock` working-set trim on NVIDIA `DXCache` mapped views (`VICTORY_DXCACHE_TRIM=1`, verified live: Committed RAM **`37,108 → 27,255 MB` (`-9.85 GB`)**, Shared RAM **`7,670 → 3,984 MB` (`-3.69 GB`)**), `<3 GB` free-RAM standing trim, and never-drop GPU culling / depth-pyramid pipelines (`VICTORY_CULL_FIRST=1`).
5. **Texture Flicker & Mip-Upgrade Fix (`descriptor/host.rs`, `draw.rs`, `play.rs`):**
   - Raised `REMAP_LIMIT` (`32,768 → 262,144`) to eliminate `13.16M` remap-history evictions; extended `same_ends()` to preserve moved/mip-upgraded texture slots when mip 0 is unmapped on one side and the non-uniform coarse mip tail matches (eliminating flat neutral-grey flashes); capped partial-mip re-check backoff to 8 frames (`most.min(8)`); set `VICTORY_SLOT_EVICT=0` default (removing 29 ms idle eviction scans).
   - Patch: `patches/luna-2026-12-08-stability-ui-texture-fix.patch`.

## 2026-12-07: `v2026.12.07-experimental` — Experimental Build: `Due::ordered_with_priority` Fix, `VICTORY_RECOMP_READBACK=3`, `VICTORY_INDIRECT_MERGE=1`, `VIctory-xmem` Lock/CPU Wins

1. **Texture Streaming Priority Fix (`Due::ordered_with_priority`, `descriptor/host.rs`):**
   - With `VICTORY_SAMPLED_MARKS=0`, `sampled_lately()` always returned `false`, leaving `hot` empty and letting `17,553` old `RECHECK_FRAMES` rechecks starve `6,092–12,450` newly waiting textures in `fresh`.
   - Reordered `Due::ordered_with_priority` to drain **`again_unloaded → fresh → rechecks`** when `VICTORY_SAMPLED_MARKS=0`, delivering **+2.0 fps** on Series X 1440p `LOD=1` (`27.64 → 29.62 avg`, min floor `22.8 → 28.7 fps`), **+3.5 fps** on Series S + HW RT (`32.0–32.8 → 35.5 avg / 36.0 med / 37 peak`), and **`-1.42 to -1.85 GB` VRAM** (`85/85` `descriptor::host` unit tests pass).
2. **`VICTORY_RECOMP_READBACK=3` (Lifecycle-Only, Zero Readback Skipping) + `VICTORY_CARD_WINDOWS_IDLE_MS=5000`:**
   - Added mode `3` (`mem_hook.rs`, `recomp_mem.rs`, `resource.rs`, `autotune.rs`, `play.rs`) which retains `mem_reset` lifecycle reclamation (`43 MB` at spawn) while skipping **`0`** GPU writes and **`0`** texture readbacks (eliminating the `#4028` `UNIFIED_ALIAS` face/hair corruption seen in mode `2`; `5/5` `recomp_mem` unit tests pass).
3. **`VIctory-xmem` Clean-Room CPU/Lock Ports & `VICTORY_INDIRECT_MERGE=1` (0 Shader/Cache Changes):**
   - Out-of-lock placed texture creation (`resource.rs`, PR `#355`), 128-byte cache-line-padded `PaddedMadeLock` descriptor stripes (`descriptor/host.rs`, PR `#572`), `diagnostics`-gated `NAMED_WHOLE` counters (`descriptor.rs`, PR `#505`), thread-local `CountBatch` draw/dispatch batching (`list.rs` + `list/thin.rs`, PR `#511`), and `VICTORY_INDIRECT_MERGE=1` enabled by default (`autotune.rs`).
4. **Regressions Found & Documented (`what-not-to-do.md`):**
   - `VICTORY_TEXTURE_WRITTEN_SINCE=1` (on non-`homes` trees): disables `heap_recheck()`, leaving streamed high-res mips stuck as blurry playdough — reverted to `0`.
   - `VICTORY_TEXTURE_SOFT_MB=5000`: leaked Shared RAM at `+115 MB/s` up to `7,214 MB` (`34,550 MB` committed) and crashed with `0x887A0007 DXGI_ERROR_DEVICE_RESET` — kept at safe `3000 MB` default.

## 2026-12-06: `v2026.12.06.09` — Clean-Room CPU/GPU Layers 1–7, DXR GPU Layer, In-Game Shader & Pipeline Progress Bars & Fresh Fat-LTO PGO

1. **CPU & Submission Architecture (Layers 1–7, 100% clean-room):**
   - **Quiet Shadow Hardware Tripwire (`VICTORY_QUIET_TRIPWIRE=1`, `quiet.rs`):** arms quiet private shadows with `PAGE_READONLY` and fast-skips 16 MiB `GUARDED` buckets via write-epoch tracking. Hardened `arm` / `on_write_fault` / `disarm_range` to hold `PAGES.write()` across `VirtualProtect` with a 32-entry recent-disarm ring + `VirtualQuery` retry check, eliminating concurrent multi-thread fault races (`5/5` `quiet` unit tests pass, `0` crashes).
   - **Multi-Frame Descriptor Cache & Range-Scoped Invalidation (`VICTORY_FRAME_LIST_VIEWS=120`, `descriptor/host.rs`, `draw.rs`, `resource.rs`):** expanded `ListViews` staging slab `65,536 → 262,144` slots, added 32-entry range-scoped invalidation ring (`0.06–0.09` full clears/f, `81.6–82.4%` hit rate), batched thread-local stats, hoisted `(frame, inval_gen)` once per draw, single-lookup `with_listed_into`, and draw-wide `CopyBatch`.
   - **Prelude Recording Offload (`VICTORY_PRELUDE_SEND=1`):** offloads prelude command recording onto `victory-send` (`-4 to -6 ms` off the submitting thread).
   - **Narrowed Enhanced Barriers (`VICTORY_NARROW_BARRIERS=1`, ON by default):** narrows ~820–850 enhanced barrier groups/f + ~44 placed-copy barriers/f down to `2.0` global barriers/f.
   - **HW RT VRAM Headroom Trim (`resource.rs`, `VICTORY_LARGE_TEXTURE_FIRST=1`):** automatically trims `VICTORY_TEXTURE_SOFT_MB` by `-800 MB` (floor `2,000 MB`) when `VICTORY_HW_RT=1` is active so RT acceleration structures never push GDDR7 over budget (`13,754 / 14,929 MB`, `~1.2 GB` headroom, 100% visual fidelity).
2. **Clean-Room DXR GPU Layer (`hwrt.rs`):**
   - **Static BLAS `PREFER_FAST_TRACE`:** promotes non-`ALLOW_UPDATE` static BLASes to `PREFER_FAST_TRACE` (clearing `PREFER_FAST_BUILD`) for tighter BVH traversal on every `RayQuery` pass.
   - **Vectorized `copy_vb` (`SANITIZE_HLSL`):** replaces 3× scalar `Load` with `Load3` / `Load2` across ~360 dynamic VB sanitize dispatches/frame.
   - **Targeted UAV Barriers:** replaces global `pResource = NULL` UAV barriers on small BLAS waves (`<= 16`), pre-remap TLAS `InstanceDescs`, and post-TLAS builds with resource-targeted UAV barriers.
3. **In-Game Shader & Pipeline Compilation Bars (`host/panel.rs`, `host/font.rs`, `shader_cache.rs`, `pipeline/make.rs`):**
   - Bottom-center HUD displaying both **SHADERS** (`cached + compiled / total`, active workers, `/s`, ETA) and **PIPELINES** (`built / total`, queued, `/s`, ETA) with colour-coded ASCII progress bars (`YELLOW` while compiling, `GREEN` when `READY`).
   - Automatically appears during compilation waves, holds `READY` for 2.5 s, and costs zero GPU/CPU work while idle (`VICTORY_COMPILE_BAR=0` disables).
4. **Fresh Fat-LTO `znver3` + Live PGO Verification (`luna.exe` `5D2FC580EF26B1D8`):**
   - Trained on live Native 1440p HW RT gameplay (`19` `.profraw` files merged to `16.2 MB` `merged.profdata`, `99.99%` match across the workspace).
   - **60 s Series X Native 1440p HW RT ON (No DLSS, No FrameGen, `0` crashes):** **22.0 fps**, **45.5 ms median**, **55.7 ms p95 typical**, **81.7 ms p95 worst 10%**, `preparing 17.8 ms`, `submit 19.3 ms`, `translate_cpu 149.6 ms`, `gpu_idle 1.4 ms`, `draws_avg 5,853.2`.
   - Patch: `patches/luna-2026-12-06-layers-dxr-compilebar.patch`.

## 2026-12-04 (Part 5): `v2026.12.04.05` — 28.9 fps Series S / 23.6 fps Series X 1440p, `askcost`, `TEX_PARK`, Darner & Mandy ports, fresh 3.08T PGO & modernized Luna F1/F3 UI

1. **CPU & Submit Performance Ports (all 100% shader-cache compatible):**
   - **Dynamic cost-based write-watch coalescing (`VICTORY_ASK_JOIN_COST=1`, ON by default; ported from `tshadofr/Leila` `askcost.rs`):** fits a live 3×3 linear cost model to `GetWriteWatch` calls; verified **+0.9 fps / -1.8 ms median** on non-PGO `x86-64-v3`, cutting `watch` from `4.23–4.40 → 3.66 ms/frame`. (`VICTORY_ASK_FAST=1` also ported opt-in, left OFF by default after A/B showed `+0.87 ms` extra refresh copies.)
   - **`CardedTable` sorted range index (`VICTORY_SEND_COPIED_INDEX=1`, ON; ported from `ProjectLeonida/mandy` PR `#3493`):** replaces linear scan over all carded buffers in `send_copied` with a sorted table + 64-entry `block_max_end` skip index.
   - **8-lane hardware AES-NI texture digest (`TrustNo1/Darner` PR `#442`):** accelerates texture change hashing on x86-64 CPUs with AES-NI.
   - **32-byte AVX2 fast-skip in `merge_piece` (`TrustNo1/Darner` PR `#440`):** skips unchanged 32-byte blocks during GPU→CPU buffer merge without overwriting concurrent title writes.
   - **`VICTORY_WIDE_SPIN=150`:** raised from `30 → 150 µs` after Nsight Systems 2026.4 showed `victory-wide-0/1` parking/waking `7,150×/s`; verified **-22% fewer context switches/sec** (`5,565–5,614/s`) in follow-up Nsight capture.
2. **Texture, VRAM & Ray Tracing Fixes:**
   - **Texture Park (`VICTORY_TEX_PARK=1`, `VICTORY_TEX_PARK_LESS_MB=1000`, ON; ported from `tshadofr/Leila` `pool.rs`):** overflows non-RT/non-DS textures to an L0 system-memory pool near the 90% VRAM target so render targets, depth buffers, and shadow maps stay pinned in fast GDDR7. Held VRAM at `13,507 / 14,960 MB` across a 5-minute Series X 1440p walk (eliminating the `14.4 / 14.4 GB` WDDM eviction cliff).
   - **Streamed alias texture refresh (`TrustNo1/Darner` PR `#433`):** notifies `descriptor::host::remapped_ranges` for all alias views on `stream_written` so placed textures written through an alias always refresh.
   - **Hardware RT BLAS refit guard (`VICTORY_HW_RT_REFIT_BUILT`, ON; `TrustNo1/Darner` PR `#446`):** prevents BLAS refits from reading a source whose build list has not been submitted yet.
3. **Reflections, Indoor Lighting & Modernized Luna UI:**
   - **Darner PR `#18` (`VICTORY_AMBIENT_AIR_ROOM=1`, ON):** bounds near-camera air haze to `min(room_luma, seen_luma)` to eliminate milky green indoor/menu haze.
   - **Darner PR `#15` (`VICTORY_RAYMISS_CLEAR=1`, ON):** clears the opaque reflections' miss buffer when skipped so glossy surfaces no longer show stale-frame glitter or coloured blocks.
   - **Darner PR `#14` & `#17`** (`VICTORY_RAYMISS_ESTIMATED`, `VICTORY_AMBIENT_SPECULAR_FILL`, opt-in) + Leila V2 indoor ambient defaults (`VICTORY_AMBIENT=0.8`, `VICTORY_AMBIENT_AIR=1`, `VICTORY_AMBIENT_ALPHA=4`).
   - **Modernized Project Luna F1 Settings Menu & F3 Stats Panel:** midnight-sky gradient (`#141a33 → #0b0f1f`), crescent moon badge, lavender → ivory → aurora-mint accent bar, active-row pill, and 2-tone area sparklines.
4. **Fresh 3.08-Trillion-Count LLVM PGO + `x86-64-v3` Build:**
   - Re-trained on live gameplay (`15.31 MB` `merged.profdata`, **54,341 functions**, **3.08 trillion** executed blocks — zero `victory-gpu` hash mismatches).
   - **Official 140 s Series S walk (`luna.exe` `61E038EB78DB623E`):** **28.9 fps**, **34.6 ms med**, **57.2 ms p95**, **106.8 ms max**, `submit 27.5 ms`, `preparing 25.7 ms`, `watch 3.66 ms`, `refreshes 12.72 ms`, `gpu_idle 4.5 ms`, `translate_cpu 139.5 ms`, `draws_avg 5,336.7`, `0 errors`.
   - **300 s Series X 1440p walk (with AMD uProf + Nsight Systems attached):** **23.6 fps**, **43.3 ms med**, `peak VRAM 13,507 / 14,960 MB`, `draws_avg 5,783.9`, `0 errors`.

## 2026-12-04 (Part 4): LLVM PGO + `x86-64-v3`, `bcpack` history reuse (`Darner bfc8c50`), DLSS FG RGBA8 probe (`Darner #177`) & AMD uProf audit

1. **AMD uProf 60 s A/B (`VICTORY_GUARD_HOT=500` rejected):**
   - Tested `VICTORY_GUARD_HOT=500` (from `ReVIctory aadf2cc3`) with AMD uProf attached: **hard reject** (`26.43 → 10.03 fps`; `refreshes` jumped `13.8 → 58.2 ms` as `vcruntime140!memcpy` tripled `18.93 → 58.93 CPU-s` and `victory_safe_copy_at` quadrupled `8.69 → 35.06 CPU-s`).
   - Symbolicated baseline uProf Top Rust hotspots: `Luna.exe` (`278.7 CPU-s` #1 module), led by `draw::State::tables` (`5.00 s`), `shadow::lookup_buffer` (`3.50 s`), `Shadow::refresh` (`2.17 s`), and `mi_malloc_aligned` (`2.14 s`).
2. **LLVM PGO + `x86-64-v3` (100% shader-cache compatible):**
   - Instrumented build trained on real Series S gameplay (`45.8 MB` `.profraw`, **1.12 trillion** executed block counts across 22,000 functions, including indirect-call value profiling).
   - Paired same-session 1 s route benchmark: **+1.33 fps (+5.3%) avg**, **+1.6 fps median**, **+2.0 fps p10**, **`thin` CPU -10.8 ms/frame** (`162.3 → 151.5 ms`).
3. **Cache-compatible upstream ports:**
   - **Darner `bfc8c50` (`crates/victory-formats/src/bcpack.rs`):** reuses thread-local `BC7_HISTORY` (~21.5 KiB) and `BC6_HISTORY` (~11 KiB) rings across DirectStorage decode calls, eliminating per-texture heap alloc/zero-init (85/85 `victory-formats` tests pass).
   - **Darner `#177` (`host.rs`, `queue.rs`, `streamline/probe/fg.rs`):** adds `PresentComposition` with explicit `DXGI_FORMAT_R8G8B8A8_UNORM` output format so the combined DLSS Frame Generation probe passes validation on cards that reject FP16 back buffers.
4. **Final verification (`Luna.exe` `EBAF7256D6C02A95`, Series S native, 140 s heavy save, `VICTORY_SKIP_BINK=1`, 0 errors):**
   - **Official `run-test.ps1`:** **28.4 fps** (`4,003 frames` / `141 s`), **35.0 ms median**, **33% of seconds ≤ 33.4 ms**, `preparing 27.3 ms`, `submit 28.9 ms`, `translate_cpu 142.8 ms` (-19.5 ms/frame vs. non-PGO `v3`), `gpu_idle 6.3 ms`, `crashed=false`.
5. Patch: `patches/luna-2026-12-04-pgo-bcpack-fgprobe.patch`.

## 2026-12-04 (Part 3): Off-thread retirement sweeper, root-argument dedup & `x86-64-v3` (AVX2) build

1. **Off-thread GPU retirement sweeper (`VICTORY_SWEEP_OFF_THREAD=1`, ported from `victory-xiaohu v2.1`, `crates/victory-gpu/src/host/sweeper.rs`):**
   - Moves post-present GPU fence retirement and resource dropping off `victory-submit` onto a dedicated background thread (`victory-sweep`), enabled by default in Auto-Tune.
2. **Per-recording root-argument deduplication (`VICTORY_ROOT_ARG_SKIP=1`, ported from `victory-xiaohu v2.1`, `crates/victory-gpu/src/root_args.rs`, `draw.rs`, `host.rs`):**
   - Tracks a per-recording epoch on `HostList::reset()` and skips redundant `SetGraphicsRootDescriptorTable` / `SetGraphicsRootConstantBufferView` / `SetGraphicsRoot32BitConstants` calls when the slot already holds the same handle/GPU-VA/constants (`1,227–2,193` skipped D3D12 calls/frame). Enabled by default in Auto-Tune.
   - All 15/15 unit tests (`host::sweeper`, `root_args`, `draw::zero_alloc_tests`, `autotune`) pass.
3. **`x86-64-v3` (AVX2 / FMA / BMI2) release build (`RUSTFLAGS="-C target-cpu=x86-64-v3"`):**
   - Auto-vectorizes hot descriptor/buffer scan loops and shadow refreshes without touching the shader translator or invalidating existing shader caches (requires any Haswell / Zen 1+ CPU from 2013+).
4. **Series S native (140 s walks, `VICTORY_SKIP_BINK=1`, 0 errors):**

| Series S native build | Avg FPS | Median | p10 | Min / Max | ≥30 FPS | `victory-submit` | `thin` |
| --- | ---: | ---: | ---: | --- | ---: | ---: | ---: |
| `v2026.12.04.02` (`Luna.exe`) | 27.19 | 27.3 | 23.4 | 21.0 / 32.7 | 22.0% | 29.9 ms | 132.4 ms |
| `+ SWEEP_OFF_THREAD + ROOT_ARG_SKIP` (baseline ISA, 2-walk avg) | 26.86 | 26.9 | 23.4 | 19.3 / **40.5** | 14.8% | **24.2–24.8 ms** | **83.0–84.7 ms** |
| **`+ x86-64-v3` (AVX2/FMA/BMI2, `v2026.12.04.03`, 2-walk avg)** | **27.65** | **28.4 (35.4 ms)** | **23.6** | **20.4 / 36.8** | **32.5%** | **~24.5 ms** | **~83 ms** |

5. Patch: `patches/luna-2026-12-04-sweeper-rootargs-avx2.patch`.

## 2026-12-04 (Part 2): `SUBMIT_SPLIT=1`, `WIDE_SPIN=30`, lock-free fast paths, `CopyBatch`, Darner #192/#163 & async Opus offload

1. **Buffer lookup + negative caching (`shadow.rs`):** cached `class_max`/`class_min` arrays on `Buffers`, added negative caching (`FoundHit::Miss`) in the 4,096-slot `FOUND` cache, and skipped `fence(SeqCst)` on misses. `Buffers::find()` vanished completely from uProf Top 10 (>10 CPU-s/60 s saved).
2. **Batched `CopyDescriptors` (`CopyBatch` in `descriptor/host.rs`, `draw.rs`):** 64-entry stack batch flushing main + twin descriptors in one `CopyDescriptors` call per table. `State::tables()` dropped `22.36 s → 19.21 s` (-3.1 CPU-s/60 s).
3. **Submitting-thread offload & worker spin (`VICTORY_SUBMIT_SPLIT=1` + `VICTORY_WIDE_SPIN=30` in Auto-Tune):**
   - `VICTORY_SUBMIT_SPLIT=1` alone (without `ASK_FIRST=1`) moved **~4.9–5.4 ms/frame** (`card_record` + `ExecuteCommandLists`) off `victory-submit` onto `victory-send` with only `0.3 ms` wait.
   - Adding `VICTORY_WIDE_SPIN=30` avoids 50+ µs worker wakeup latency across ~95 refresh bursts/frame.
   - **Series S native (140 s walks, 0 errors):**

| Series S native config | Avg FPS | Median | p10 | Min / Max | ≥30 FPS | `victory-submit` | `victory-send` | GPU |
| --- | ---: | ---: | ---: | --- | ---: | ---: | ---: | ---: |
| 2026-12-03 baseline | 23.80 | 23.0 | — | — | — | ~34.0 ms | — | 24.4 ms |
| `Luna-batch.exe` (2-walk avg) | 26.27 | 27.0 | 22.9 | 13.6 / 31.7 | 10.2% | 31.4 ms | — | 23.7 ms |
| `+ SUBMIT_SPLIT=1` (2-walk avg) | 27.71 | 28.2 | 23.3 | 21.0 / 34.9 | 28.1% | 28.5 ms | 4.4 ms | 24.7 ms |
| **`+ SUBMIT_SPLIT=1 + WIDE_SPIN=30` (2-walk avg)** | **28.83** | **29.2 (33.8 ms)** | **24.7** | **22.7 / 37.1** | **29.3%** | **28.3 ms** | **4.4 ms** | **23.4 ms** |
| Final `Luna.exe` (`0B74DEB5B4F0CA50`) verification | 27.19 | 27.3 | 23.4 | 21.0 / 32.7 | 22.0% | 29.9 ms | 5.4 ms | 27.3 ms |

4. **Lock-free fast paths (`Shadow::has_before` + `HostHeap::kept_raw`):**
   - `Shadow::has_before` (`AtomicBool`) skips ~8,600 `before_me.lock()` acquisitions/frame in `Shadow::forward` (`Shadow::refresh` dropped `2.44 → 1.88 CPU-s` in 60 s uProf, -23%).
   - `HostHeap::kept_raw` (`Box<[AtomicUsize]>`) makes unchanged slots in `keep`/`keep_ref` and empty dynamic slots in `take_kept` lock-free (`HostHeap::keep` vanished from uProf Top 10; `ntdll` lock overhead dropped `8.11 → 7.10 CPU-s`).
5. **Upstream ports:**
   - **Darner #192** (`pipeline/library.rs`): skips stale legacy root `host-pipelines.bin` / `.next.bin` from older translators (`VICTORY_LIBRARY_KEEP_OLD=1` keeps old).
   - **Darner #163** (`descriptor.rs`): mirrors descriptor records crossing a 4 KiB watch-page boundary (`sync_record_parts`); cut descriptor sync bytes read from `32.4 → 14.8 MB/frame` and `making` by 20%.
   - **ReVIctory `71de60b` (`apu.rs`):** async Opus decoding + conversion on 4 dedicated worker threads (`VICTORY_APU_ASYNC=1`, 14/14 unit tests pass, 0 errors in 140 s walk + uProf). `dsp.rs` stays synchronous (async DSP raced on `XDspDeactivate` / `XDSP_E_PENDING_RESULTS`).
6. Patch: `patches/luna-2026-12-04-submit-split-lockfree-apu.patch`.

## 2026-12-04: `keep_ref` deduplication, title priority cap, Auto-Tune & Neon F3 HUD

**1. Per-recording `HostHeap::keep_ref` deduplication (`VICTORY_KEEP_PER_LIST=1`):**
- Following the 2026-12-03 uProf call-stack profile (D3D12 `AddRef` at 12 CPU-seconds in 60 s, 98% from `HostHeap::keep_ref`), a counter (`VICTORY_KEPT_COUNT=1`) measured **6,266,723 `AddRef`s in 5 s**, of which only **851,415** were distinct per command-list recording (**~86% reduction**).
- Implemented `KeptBag` on `draw::State` (`make_listed_into`, `raw_at_into`, `raw_uav_at_into`, `constant_at_into`) to hold one COM reference per distinct resource per recording (retained across `tables_done(false)` until `reset`/`Drop` so re-submitted lists stay safe), and batch-level retirement of `between` in `card_steps` (`Slots::write` + sync `constant_slots_batch`) instead of cloning per slot across 11,000 constant views.
- Unit test added (`kept_bag_deduplicates_across_slots_and_releases`); all 12+ zero-alloc and panel tests pass.

**2. Title thread priority cap (`VICTORY_TITLE_PRIORITY_MAX=0`, ported from Darner #199):**
- Caps the title's 10 spinning `THREAD_PRIORITY_HIGHEST` job threads at `NORMAL` (`0`) while keeping `TIME_CRITICAL` (audio), stopping them from preempting `victory-submit` and its helper threads.

**Measured on `Luna.exe`** (Series X 1440p native, heavy indoor save, `VICTORY_LOD_SCALE=0.5`, 140 s walk route, 0 errors / 0 crashes):

| Run | Avg FPS | Median | p10 | Min / Max | Submit Thread | List-Threads CPU | GPU |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Base (a) | 21.40 | 21.6 | 19.4 | 11.4 / 25.2 | 41.0 ms | 175.3 ms/frame | 37.3 ms |
| Base (b) | 22.02 | 22.2 | 19.2 | 13.4 / 27.3 | 38.1 ms | 171.0 ms/frame | 35.8 ms |
| `VICTORY_KEEP_PER_LIST=1` | 22.36 | 22.5 | 19.6 | 13.8 / 27.8 | 38.2 ms | **164.6 ms/frame** | 35.2 ms |
| `VICTORY_TITLE_PRIORITY_MAX=0` | **23.89** | **24.9** | 20.2 | 16.6 / **30.0** | 34.7 ms | 168.3 ms/frame | 34.6 ms |
| **Both (`KEEP=1` + `PRIO=0`)** | **24.37** | **24.4** | **20.5** | **17.3** / 29.7 | **34.1 ms** | **159.9 ms/frame** | **34.0 ms** |

- **+2.66 fps (+12.3%)** over the 21.71 fps baseline mean, **min FPS 11.4–13.4 → 17.3**, **submit thread 39.6 → 34.1 ms (-5.5 ms/frame)**, and **list-threads CPU 173.2 → 159.9 ms (-13.3 ms/frame)**. Both are now enabled by default in Auto-Tune.

**3. Hardware Auto-Tune (`apps/victory/src/autotune.rs`, `VICTORY_AUTO_TUNE=0` to disable):**
- Community logs on an **8 GB RTX 5050 Laptop** (Series X pegged at 1–3 fps / 296 ms GPU vs Series S 13–17 fps) and a **12 GB RTX 3060 / 16 GB RAM PC** (Windows trimmed working set to 4.3 GB out of 32 GB private; `procmem` stalled 723–851 ms every 5 s; `VICTORY_SAMPLED_EVICT=1` caused white/grey tree foliage even with >2 GB VRAM free) showed the value of automatic per-machine tuning.
- At startup (< 5 ms), `Luna.exe` queries CPU threads, physical RAM, and DXGI adapter VRAM:
  - **≤ 8.5 GB VRAM:** Series S default, `POOL_SMALL=1`, `TEXTURE_SKIP_MIPS=1`, `SAMPLED_EVICT=0`, `TEXTURE_SOFT_MB=2000`.
  - **9–13 GB VRAM:** Series S default, `POOL_SMALL=1`, `TEXTURE_SKIP_MIPS=1`, `SAMPLED_EVICT=0`, `TEXTURE_SOFT_MB=2400` (`2000` on ≤ 18 GB RAM PCs).
  - **16+ GB VRAM:** Series X default, `POOL_SMALL=0`, `TEXTURE_SKIP_MIPS=0`, `WC_BAR=1`, `TEXTURE_SOFT_MB=3000`.
  - **CPU threads:** `≤ 8T → THIN=3, WIDE=1`; `9–16T → THIN=5, WIDE=2`; `> 16T → THIN=6, WIDE=2, SUBMIT_CORE_ALONE=1`.
  - **Universal defaults:** `PROCESS_MEMORY=0`, `TEXTURE_TURN_SPREAD=1`, `SCREEN_WAIT_MS=500`, `LAND_SKIP=1`, `HELPER_PRIORITY=2`, `GUARD_REST=3000`, `TITLE_AFFINITY=free`, `LOD_SCALE=0.5`, `KEEP_PER_LIST=1`, `TITLE_PRIORITY_MAX=0`. F1 / `victory-settings.txt` / `--set` / env vars always override.

**4. Ported fixes & Project Luna Neon F3 HUD:**
- **Project Luna Neon F3 HUD (`crates/victory-gpu/src/host/panel.rs`):** hot-pink → violet → cyan top gradient bar, midnight-slate box with section dividers, two-column color-coded metrics (including `SUBMIT`, `LOD SCALE`, `GAME RAM WS/PRIVATE`, `VRAM`, `SHARED`), CPUID/DXGI hardware specs, and 4 color-coded filled-area sparkline graphs (`FPS/60`, `CPU`, `RAM/PC`, `VRAM`).
- **Ported from VIctory-SandBar:** automatic working-set floor (`keep_ram_auto`, `b0997d1`; disabled in `Luna-16GB.exe` so it does not fight the 16 GB cap), and `XMemMapPhysicalPages` address-space overflow guard (`f8a6f1e`).
- **Ported from Darner:** bounded indoor particle/dust light (`VICTORY_AMBIENT_ALPHA=1`, PR #94), stale pipeline library translator check (`VICTORY_LIBRARY_KEEP_OLD=1` to keep old, PR #188), and chunked preload saves (`VICTORY_PRELOAD_SAVE_EVERY=<s>`, PR #147).
- **Source patch:** `patches/luna-2026-12-04-keep-autotune-hud.patch`.

## 2026-12-03 (afternoon): the refresh, measured and one change tried

**Where the refresh time goes** (Series X 1440p native, diagnostics build, walk route):
- The submitting thread spends about 12-14 ms a frame on refreshes: about 8,000 a frame, of which about 6,900 are known in advance to copy nothing. Sifting those out takes under 1 ms; asking Windows ahead takes nothing.
- The rest, about 8.5 ms, is the copies on the threads. The bytes are few (about 10 MB of written pages a frame). The cost is **making blocks read-only again**: about 450-600 blocks of 64 KiB a frame, 12.5 ms of protection changes a frame on all threads (about 21 microseconds each), plus about 6 ms a frame of threads waiting for the guards' lock.
- New counters (`made read-only per frame` in the diagnostics log): about 440 calls for 570 blocks, **1.3 blocks a call**, and the blocks are spread out (about 1,800 distinct blocks a second, each made read-only again only 0.3 times a frame). Joining blocks into fewer calls would save little, and no small set of blocks is cycling.

**Tried: changing the protection outside the guards' lock** (`VICTORY_PROTECT_UNLOCKED=1`, off by default; patch in `patches/experiments/`):
- The idea: the refresh threads held the guards' lock through each slow protection change, so they queued behind each other.
- The first version crashed the game during loading. A write fault that came the locked way found the block read-only but not yet in the guards' notes, could not open it, and passed the fault to the game. Fixed: blocks being protected outside the lock are opened by the locked way too, a per-block count of openings is compared across the unlocked time, and a block opened meanwhile is made writable again and told as written. After the fix: no crash, 72 guard tests pass.
- Release build, off / on interleaved:

| Run | fps | Refreshes on the submitting thread |
| --- | --- | --- |
| Off (a) | 22.3 | 14.1 ms |
| On (a) | 22.1 | 15.0 ms |
| Off (b) | 15.3 | 32.4 ms |
| On (b) | 22.9 | 14.0 ms |

- **No gain.** Leaving out the slow run, on and off are the same. Only about a third of the calls run outside the lock (the rest go through other routes), and those take longer: Windows changes protections one at a time per process, so the queue moved from our lock into Windows.

**Found on the way: slow runs.** About one run in five is slow from start to end: 15.3 and 18.6 fps instead of 22-23, the refreshes taking 32-50 ms a frame instead of 14, with the same number of refreshes. It happened with title affinity default and `free`, and with the lock change off. Cause not found yet; it may be worth more than any tuning here.

### The slow runs, narrowed (2026-12-03, evening)

16 walks on the diagnostic build (Series X 1440p, LOD 0.5, affinity `free`, lock change off): 15 at 21.9-23.3 fps, one at 19.0.

| | Slow walk | Normal walks |
| --- | --- | --- |
| Buffer copy speed (stats lines 2 to end) | 1.9 GB/s | 3.8-4.0 GB/s |
| Copied per frame | ~66 MB | 56-73 MB |
| Refreshes per frame | same | same |
| "Copying on the threads" | 32.3 ms | 9.3-10.4 ms |
| Blocks made read-only per frame | 538 (9.1 ms) | 508-577 (9.4-11.0 ms) |
| Waiting for the guards' lock | 3.5 ms | 4.5-6.4 ms |

- **A slow run is the same copies at half the speed, for the whole run.** The speed drops by the second stats line and stays down.
- **Ruled out:** re-protecting blocks and the guards' lock (same as normal), free RAM and page faults, the memory layout, write-combined totals, how many blocks are guarded, heap pages changed, and anything in the start-up log (no line kind differs).
- **Being tested:** the graphics card's PCIe link. Our copies cross PCIe into the card's memory (`VICTORY_WC_BAR=1`), and the link idles at Gen 1. Eight walks logged it once a second: all held Gen 4 x16 while busy, but none of those eight was slow, so it is not settled yet.
- If the link holds Gen 4 in a slow run too, the next suspect is where the driver puts our upload memory in that run.
- **Hunt with live detection:** 16 more walks of 75 s, each with the PCIe link, the CPU clock and a Windows kernel trace in a rolling buffer, and a watcher that saves the trace the moment the copy speed drops. None was slow: copies 3.7-4.1 GB/s, 22.1-23.4 fps. Since LOD 0.5 the count is 1 slow walk in 32, and that one only mildly (19.0 fps). Slow runs have become rare; the harness stays ready for one.

### Smaller textures on the card (2026-12-03, night)

lew suggested making textures smaller before they reach the card, to save VRAM. The cheap form of that needs no offline pass: leave out the largest mip level when the host copy is made. A new switch, `VICTORY_TEXTURE_SKIP_MIPS=n` (off by default), does it for block-compressed 2D textures of at least `VICTORY_TEXTURE_SKIP_FROM` texels (1024) on a side. It reuses the path the layer already has for textures made small when the card is full, so the shaders' views are moved down with the copy.

| Walk (Series X 1440p, LOD 0.5) | fps | Card memory in use | Texture copies |
| --- | --- | --- | --- |
| Off (a / b) | 23.1 / 22.8 | 14,182 MB | 4,310 MB |
| Skip 1 level (a / b) | 23.2 / 23.4 | 13,626 MB | 4,111 MB |

- No visible damage in the screenshots: surfaces textured, nothing black or garbled.
- fps: no change beyond noise.
- **Little VRAM saved on a 16 GB card**, because the texture queue fills the card up to its budget line either way; the room freed goes to keeping more textures. The switch is for cards with less memory, where it means fewer textures waiting for room.

### CPU profile with names (2026-12-03, night)

Two AMD uProf walks of today's build (23.4 and 23.8 fps): one of 60 s for hotspots, one of 40 s with call stacks. Microsoft's public symbols named the Windows and D3D12 parts; the NVIDIA driver (about 10%) has none.

Where the time goes (CPU-seconds in 60 s): our layer 39%, the game's code 30%, the NVIDIA driver 10%, the Windows kernel 8%, D3D12 5%. The five command-list threads are the busiest (57% each), then the submitting thread (52%).

| CPU-seconds in 60 s | What | Found to come from |
| --- | --- | --- |
| 13.8 | `memcpy` | mostly the GPU side's reads of the game's memory (`xmem::soft_read`), and sending buffers up |
| 13.5 | kernel `MiUnlockWorkingSetShared` | Windows' lock on the process's memory map: page faults, protection changes, write-watch queries |
| 12.0 | D3D12 `AddRef` | 98% from one place: `HostHeap::keep_ref`, cloning a resource pointer into a descriptor slot; called from `make_listed`, `constant_at_with_base` and `raw_at` |
| about 28 | per-draw work | descriptor tables, finding a draw's buffer copy, keeping heap records |
| about 17.6 | texture decoding | zlib and BCPack, off the critical path |

- **`AddRef` is the cheapest fix found so far.** Raising a reference count should cost nothing; 12 s means several list threads are fighting over the same objects' counts. Keeping one reference per heap for each distinct resource, rather than one per slot, would remove it.
- **Kernel time could not be traced to callers**: uProf takes user-space stacks only. That needs an xperf trace with kernel stacks.

## 2026-12-03: renamed, Series X, and lew's tree compared

**Renamed.** The test exes are `Scarlet\luna*.exe`; `luna-classes.exe` is the current stable build (sha256 `FBB6B54F...`, built from v2026.11.30.03 plus our changes). The launch scripts look for `luna.exe` first. A check run of the renamed setup passed: gameplay reached after 87 s, 140 s walk with no crash.

**Series S against Series X, native, same save and settings** (PresentMon):

| | Series S | Series X 1440p |
| --- | --- | --- |
| fps | 23.4 | 21.1 |
| Median / p95 / p99 frame | 43.5 / 58.7 / 71.6 ms | 48.6 / 73.1 / 89.3 ms |
| Frames over 100 ms | 0 | 2 |
| Frame-to-frame swings over 8 ms | 28% | 58% |
| CPU busy / GPU busy per frame | 43.7 / 24.4 ms | 48.7 / 33.0 ms |
| Draws per frame | 5,780 | 6,570 |

- Series X draws about 14% more and keeps the GPU at 33 ms, right at the 30 fps budget. The CPU is still the limit.
- The swings double because the CPU and GPU limits now sit close together. Untested idea: a 1080p-to-1440p picture would take the GPU out of the way.

**lew's tree** (GPL-3.0, shared privately with permission):
- It branched from an older base, around 24-28 November. It has none of our launcher or F1 settings, so it cannot run our walk test as it is. A side-by-side run was dropped.
- It carries more than 1,000 measured runs. Its measured speed-ups were checked one by one against our tree:
  - **Already in ours in another form:** in-place copies (`COPY_PLAIN`, `FILLS_PLAIN`; ours: `safecopy`), the step index (`STEP_INDEX`; ours: the batch index), notes on unmapped blocks (`ABSENT_ONCE`), a separate heap-sync thread (`SYNC_THREAD`), thread priorities (`GATING_PRIORITY`; ours: `HELPER_PRIORITY=2`), and AVX2 change runs.
  - **A variant of ours:** per-thread table views (`TABLE_VIEWS`, -2.6 ms for lew). Ours keeps views per list. It runs on the list threads, which are not our limit, so it is low priority.
  - **New to us:**
    - `VICTORY_TITLE_AFFINITY=free`: the game's threads run on any core. lew measured -5.7 ms a frame. Our tree has the switch, off by default. A/B running.
    - `VICTORY_SKIP_SAME_STORES`: five flag writes in build 1.0.2.1 are patched so that a write that changes nothing is skipped. lew measured -1.6 ms a frame, and refresh copying went from 26.5 to 8.4 ms. Ported into our working tree.

**Measured on our build** (Series X 1440p native, walk route, PresentMon):

| Run | fps | Median / p95 / p99 frame | Frames over 100 ms | CPU busy / GPU busy | Submitting thread |
| --- | --- | --- | --- | --- | --- |
| Affinity default (earlier run) | 21.1 | 48.6 / 73.1 / 89.3 ms | 2 | 48.7 / 33.0 ms | 42.0 ms |
| Affinity default | 21.7 | 48.9 / 76.6 / 90.0 ms | | 49.1 / 33.5 ms | 40.1 ms |
| **Affinity free** | **22.3** | 46.4 / 66.6 / 81.3 ms | | 46.8 / 33.0 ms | 40.5 ms |
| **Affinity free** | **23.3** | 43.3 / 73.3 / 84.9 ms (one 679 ms hitch) | | 44.0 / 33.3 ms | 36.7 ms |
| Same-stores on (`luna-same.exe`) | 17.7 | 54.9 / 86.9 / 97.7 ms | 8 | 56.4 / 33.0 ms | 57.9 ms |
| Same-stores off (same exe) | 21.7 | 47.9 / 72.7 / 87.6 ms | 3 | 46.8 / 32.2 ms | 40.9 ms |
| Same-stores on | 18.0 | 56.9 / 106.0 / 115.9 ms | 82 | 60.5 / 32.2 ms | 57.9 ms |
| Same-stores off | 22.3 | 44.8 / 75.4 / 86.0 ms | 1 | 45.0 / 31.8 ms | 38.6 ms |

- **Title affinity `free`: about +1.4 fps** and a median frame 2-5 ms shorter. One run had a 679 ms hitch and more swings, so it is not in the settings yet: it needs a repeat.

**Repeat, and a RAM cap on Series X** (same exe `luna-classes.exe`, same save, interleaved default / free; PresentMon):

| Run | fps | Median / p95 / p99 / max frame | Submitting thread |
| --- | --- | --- | --- |
| Affinity default (c) | 23.0 | 45.3 / 73.6 / 83.6 / 94 ms | 37.0 ms |
| **Affinity free (c)** | **23.2** | 43.6 / 73.4 / 84.5 / 94 ms | 36.2 ms |
| Affinity default (d) | 18.6 | 62.9 / 93.0 / 103.1 / 122 ms | 55.1 ms |
| **Affinity free (d)** | **22.9** | 41.4 / 76.3 / 89.8 / 135 ms | 36.7 ms |
| RAM capped at 16 GB, affinity default | 22.8 | 43.3 / 78.9 / 90.8 / 106 ms | 36.9 ms |

- **Affinity `free`, all four runs: 22.3, 23.3, 23.2, 22.9 fps (mean 22.9). Default: 21.1, 21.7, 23.0, 18.6 (mean 21.1).** `free` was never below 22.3 and the 679 ms hitch did not come back. The default side swings more: one run fell to 18.6 fps with the submitting thread at 55 ms a frame (cause not found; refreshes were heavy in that run). Verdict: `free` is the steadier choice, about +1 fps on average. Not in the settings until the user agrees.
- **RAM cap.** The game uses about 19.4 GB of physical memory on Series X (28.4 GB committed). The earlier 16 GB cap test was on Series S, where the game only reached ~15.8 GB, so it proved little. On Series X the cap held the working set at ~16.3 GB (commit ~29.7 GB, unchanged) with no loss: 22.8 fps, within the uncapped range. It is a Windows job object with a working-set limit, applied from outside by `scripts/ram-cap.ps1`; `Play-Luna.cmd` starts it for every game (`LUNA_RAM_CAP_GB`, default 16, `0` off). It frees about 3 GB of RAM for the rest of the PC. The page file is still needed, because commit is not capped.
- **Same-stores: about -4 fps, rejected.** All five sites were patched (the game's bytes matched build 1.0.2.1). Refreshes on the submitting thread took **57.5 ms a frame instead of 15.7**, though more of them found nothing to copy (8,896 against 8,287). Skipping the writes keeps blocks locked, and our guard and refresh path pays far more for locked blocks than lew's does. The two trees' write-watch designs have diverged, so the gain does not carry over. The port stays in the working tree, on unless `VICTORY_SKIP_SAME_STORES=0`. It is not in any installed exe.

**Earlier status (2026-12-03, night):** on the heavier save (indoors), Series S native: **ours 25.4-25.9 fps, SandBar with the same tuning 25.1-25.7**; [comparison and uProf profile](#victory-sandbar-vs-ours-and-a-uprof-profile-2026-12-03-night). Next: a save that starts outside, and the per-draw buffer lookup.

**Earlier status (2026-12-02, evening):** on the short test route, plain upstream v2026.11.30.03 with the Series S native settings runs at **32.5-33.2 fps, 77-87% of seconds at 30+**. **Long play is worse:** freezes of 1-12 s while new areas compile pipelines, and memory that grows by ~6 GB in 25 minutes ([long sessions](#long-play-sessions-freezes-and-memory-growth-2026-12-02)). Being worked on: freezes capped (`VICTORY_SCREEN_WAIT_MS=500`), memory growth traced (`VICTORY_PROCESS_MEMORY=1` for one session). New: a [bigger F3 panel](#a-readable-f3-panel-2026-12-02) (test build `victory-panel.exe`). Release [current-2026-12-01](https://github.com/ScikuVRC/victory-progress/releases/tag/current-2026-12-01) holds the exe and Series S settings. History follows below.

## Goal

- Stable 30 fps in the title under VIctory-NVIDIA, **without frame generation**. Later: 60.
- "Stable" = the test route averages 30 fps or more **and** at least 95% of its one-second windows have a median frame of 33.4 ms or less.
- The 60 fps cap stays in the settings (`VICTORY_MENU_FPS=60`).

## Machine

Ryzen 7 5800X3D (8 cores / 16 threads), RTX 5080, 32 GB RAM, Windows 11 Pro 26200. Page file on C: set to 16-32 GB (it was 2.5 GB with commit at 98%).

## Scoreboard

| Scene | Original exe + settings | Now | Target |
| --- | --- | --- | --- |
| Opening cutscene (~2,600 draws a frame) | 32.1-32.6 fps, 64-65% of seconds at 30+ | **37.0-37.2 fps, 80-85%** | 30 fps, 95% |
| Gameplay: mangroves, camera sweep (~3,800 draws) | 25.5 fps, 15% | **27.9-29.4 fps, 30-45%** | 30 fps, 95% |
| Gameplay, boat walk, **Series S native, no RT/FG** (2026-12-01) | 30.5 fps, 57-72% | **32.7-33.1 fps, 79-84%** | 30 fps, 95% |

Identical runs vary by about 1 fps and 10 points, so smaller differences are noise.

## Installed now

Since 2026-12-01, evening:
- **`Scarlet\victory.exe`**: plain upstream v2026.11.30.03 (sha256 `D178C927334740E0...`), unchanged. Every gain today came from settings.
- **`settings/victory-settings.txt`** (= release `current-2026-12-01`):
  - Series S profile (`VICTORY_MENU_CONSOLE=series-s`), DLSS off, frame generation 0, ray tracing off (`VICTORY_HW_RT=` empty).
  - `VICTORY_WC_BAR=1`, `VICTORY_GUARD_REST=3000`, `VICTORY_PROCESS_MEMORY=0`, `VICTORY_TEXTURE_TURN_SPREAD=1`.
  - The earlier thread tuning stays.
- Earlier setups are in `%LOCALAPPDATA%\victory\save-backups\victory-settings-*.txt` (Series X / DLSS Q / frame generation x2: `victory-settings-seriesx-dlssq-20261201-172132.txt`).

Before that (rolled back the same night):
- **`Scarlet\victory.exe` is plain upstream v2026.11.30.03** (sha256 `D178C927334740E0...`). `%LOCALAPPDATA%\victory\cache` is its own cache, and `translator.txt` names its translator (`7ff85b12...`).
- **The ported build is kept beside it, not in use:**
  - `Scarlet\victory-ported.exe` + `victory-ported.pdb` (sha `3D27941D...`).
  - `%LOCALAPPDATA%\victory\cache-ported`: its preloaded cache, stamped `9671ea0c...`.
  - Source: `patches/experiments/fox-ports-on-v2026.11.30.03.patch`.
  - To use it again, swap the exe names and the `cache` / `cache-ported` folders.

What happened while the ported build was installed:
- **First run on the installed setup: crashed about 70 s into gameplay.** The error was "a host command list did not close" (`0x80070057`). The cache worked: 2,953 shaders came from it and 1 was translated.
  - Plain .30.03 crashed the same way that night, in the `CARD_ALL=0` run.
  - It also hit two GPU hangs (`0x887A0006`).
  - All four crashes came after 02:35, 1-2 min into gameplay. In the 14 runs before that, across both nights, there were none.
  - The PC had been up 9 h, and the first hang forced a driver reset (nvlddmkm event 153). So restart before judging either build.
- **After a restart, two runs on the installed setup:**
  - Run 1: GPU hang (`0x887A0006`) about 70 s into gameplay. A restart doesn't fix it.
  - Run 2: passed. 17.7 fps, median 54.1 ms, slow thread 43.7 ms. RAM in use 22.2 GB, private 28.8 GB, VRAM 13.0 GB. Clean picture.
- **The RAM saving didn't hold:** installed, the ported build uses 22.2 GB in use, the same as plain .30.03 (21.7 / 22.4). The 20.6 / 20.9 GB measured before came from runs on a separately named, freshly built cache folder. That cache is now the default, so the folder's name, not its contents, is the difference left; or it was chance.
- **Crash tally**, every crash early in gameplay:
  - Before 02:28 on 2026-12-01: 0 crashes in 14 runs.
  - Since: 6 in 11, on both builds. All 6 used the default (unnamed) cache folder. The 3 runs on a named cache folder all passed.
  - Nothing changed on the PC before the crashes began: no driver or Windows update, no settings or save change.
  - The next step to find it is a diagnostics build with `VICTORY_D3D12_DRED=light`, which records the GPU command list and command a hang stops in.
- **Settings** (`%LOCALAPPDATA%\victory\victory-settings.txt`) are unchanged:
  - Series X, 1440p, DLSS Quality, DLSS frame generation x2, 60 fps cap
  - Hardware ray tracing (`VICTORY_HW_RT=1`)
  - Thread tuning (`THIN_THREADS=5`, `WIDE_THREADS=2`, `LAND_SKIP=1`, `HELPER_PRIORITY=2`, `GUARD_REST=1000`, `SUBMIT_CORE_ALONE=1`)

## VIctory-SandBar vs ours, and a uProf profile (2026-12-03, night)

All runs: Series S native (DLSS off, no frame generation, RT off), LOD 0.75, the user's heavier save (house interior, ~5,800-5,900 draws a frame), walk route, 140 s. The F1 menu had switched DLSS to quality at 22:11 on 2026-12-02; the evening's runs after that were upscaled, and are not comparable. DLSS is off again.

**SandBar** (SandBar-developer/VIctory-SandBar `004eef6`, built from source with our LOD port and the ReVIctory API fixes: `Scarlet\victory-sandbar.exe`, sha `2635D386...`):

| Build | fps | median | p95 typical / worst tenth | longest | submit thread |
| --- | --- | --- | --- | --- | --- |
| Ours (`victory-elide.exe`) | 25.4 / 25.9 / 25.2* | 39.7 ms | 56.3-56.9 / 73.8 ms | 105 ms | 34.3-34.5 ms |
| Ours + API fixes (`victory-api.exe`) | 24.6* | 41.3 ms | 58.1 / 73.8 ms | 514 ms | 35.6 ms |
| SandBar, its defaults | 21.9 / 23.4 / 22.4* | 44-46 ms | 50-52 / 60 ms | 125 ms | 41.7-44.7 ms |
| **SandBar + our thread tuning** | **25.1 / 25.7** | 40.4-41.1 ms | **48.9 / 58-59 ms** | 338-442 ms | 35.0-35.7 ms |

\* under the uProf profiler (it costs little: 25.2 vs 25.4-25.9).

- SandBar's first runs were unfair: its settings file had none of our tuning (`THIN_THREADS=5`, `WIDE_THREADS=2`, `LAND_SKIP=1`, `SUBMIT_CORE=1`, `SUBMIT_CORE_ALONE=1`, `HELPER_PRIORITY=2`, `GUARD_REST=3000`, `WC_BAR=1`, `PROCESS_MEMORY=0`, `TEXTURE_TURN_SPREAD=1`, `SCREEN_WAIT_MS=500`, `SAMPLED_EVICT=0`), so it ran 8 list threads and an unpinned submit thread.
- With the same tuning, **SandBar's average equals ours** (within the ~1 fps noise). Its typical frames are steadier (p95 49 vs 56-58 ms), but it has rare hitches of 340-440 ms. Its card pools (Resizable BAR) do not shorten the submit thread on this PC.
- The API fixes are correctness only; no speed change was expected or seen.

**uProf** (AMD uProf 6.0, time-based hotspots, 60 s of the route, no call stacks; symbols resolved from our PDBs). The process used ~9 cores (552 s of CPU in 61 s). Hottest functions, seconds of CPU in 60 s, API build / SandBar:

| Function | API build | SandBar | What it is |
| --- | --- | --- | --- |
| `d3d12.dll` (one address) | 11.5 | 13.1 | in the D3D12 runtime, unresolved (no Microsoft symbols) |
| `vcruntime140` (one address) | 11.3 | 8.0 | almost certainly `memcpy` |
| `ntoskrnl` (top address) | 10.7 | 6.9 | kernel; with the rest of the kernel ~40 s / ~32 s |
| `shadow::find_buffer` + `lookup_buffer` | 12.5 | 14.7 | finding the shadow copy of a GPU address, every draw |
| `bcpack` decode (`step_slow`, `lanes_strip`) | 11.7 | 10.3 | texture decompression |
| `draw::State::tables` | 7.4 | 9.5 | root table setup per draw |
| `victory_safe_copy_at` / `merge` | 7.5+ | 6.4 | guarded copies |
| `zlib inflate` | 4.9 | 6.4 | streamed data |
| `HostHeap::keep` + `keep_ref` | 7.3 | 7.9 | descriptor bookkeeping |
| `texture::digest` | 3.7 | 0.9 | texture change checksums |
| title code (`victory-image`, top 4 addresses) | ~10 | ~16 | the game itself |

- Threads: `victory-submit` 115 s CPU in 143 s (80% busy, 20% kernel); the five `victory-list` threads ~105-110 s each.
- Nothing single stands out: the per-draw path (`find_buffer`, `tables`, `keep`) is ~27-32 s; texture decode and inflation ~16 s; copies ~19 s.
- **The best target for the submit thread is the per-draw lookup path.** `find_buffer` is the single hottest function of ours; caching the last few hits per list, or keying it by page, could take several ms off each frame.

## Series S native: steady-30 work (2026-12-01, evening)

All runs on the installed v2026.11.30.03, the boat walk, 140 s, frame generation off. "Seconds at 30+" = one-second windows with a median frame of 33.4 ms or less. Two identical runs differ by up to ~2 fps and ~20 points, so every result below has two runs on each side.

**How we got here, in order:**

| Step | Result |
| --- | --- |
| Profiled (xperf + wait chains) Series X with ray tracing | The title's frame thread lost 21% to VIctory's ray-tracing eviction (`hwrt::title_memory_freed` scans five whole tables per unmapped page). Fixed in code (range eviction), parked: ray tracing is off now. |
| Ray tracing off, DLSS off (native 1440p, Series X) | 24.9 fps, card 98-100% busy. Replays: only ~5 ms of the card's frame scales with resolution, ~23 ms is fixed. |
| Series S profile, native | **30.5-30.6 fps** (first average above 30). Card ~87-95%, frame thread ~86% busy. |
| + `VICTORY_WC_BAR=1` (large write-combined buffers in CPU-written card memory; Resizable BAR is on) | ~+1 fps, committed memory -1 GB, lowest free RAM 2.8 → 5.7 GB. |
| Long frames traced (diagnostics timeline) | Windows' process memory lock: VIctory's 5-second address-space walk (`procmem`) made thousands of `VirtualQuery` calls, one waited 157 ms; guard faults and `GetWriteWatch` queued behind it. |
| + `VICTORY_PROCESS_MEMORY=0`, `VICTORY_GUARD_REST=3000` | Longest frame 98-122 → 84-87 ms. |
| Texture refreshes traced | 28-32 MB of textures checksummed a frame, nothing found; **every 8th frame 21-37 ms of checksums** (the turn falls on the same frame for big aligned textures). |
| + `VICTORY_TEXTURE_TURN_SPREAD=1` | **32.7-33.1 fps, median 30.3-30.5 ms, 79-84% of seconds at 30+**, seconds with a frame > 45 ms 67-75% (was 77-83%). |

**What did not help:** 30 fps cap (`MENU_FPS=30`), `VICTORY_D3D12_BACKGROUND=0`, `VICTORY_WIDE_THREADS` 4/6, `VICTORY_GUARD_HOT=50` (25 fps), `VICTORY_TEXTURE_HOT=0`, an 8 GB VRAM cap (textures flicker: they need ~5.5 GB; Series S native needs a ~13-13.5 GB card budget).

**What is left** (the long frames now): the title's own code, its page remapping, command-list translation, and guard faults queuing behind each other (each protection change flushes every core's address cache). Steady 30 needs about 8 ms of headroom: the frame thread is at ~26 ms and the card at ~28-30 ms.

## The texture pass off the critical path (2026-12-02)

A diagnostics timeline showed every slow list call (14-20 ms) in the long frames was VIctory's **pass over textures picked by index** (`draw.rs` `heap_textures`). It runs inline on a list-recording thread, twice a frame (an "early" pass and the frame's pass, ~4 ms each, ~7.8 ms a frame together).

**What the mapping found:**
- The pass ends **0.14 ms (median) before its list closes**. Moving it to a thread of ours with the list waiting at close (as the buffer pass already is, `host/aside.rs`) would save almost nothing.
- Waiting at submission instead would need the pass to stop recording into the list (barriers, alias copies, movie planes), and the list's host object is moved between owners at submission. That is a large, risky change.
- The pass's own 5-second log line splits its cost: **~38% is asking whether a host copy still holds what memory holds** (`texture::unchanged`: the whole texture read and hashed, ~17,000 times per 5 s, ~30 us each). Staging uploads are ~18%.

**Code tried** (`patches/experiments/texture-looks-on-v2026.11.30.03.patch`, behind `VICTORY_TEXTURE_LOOKS=<threads>`, off by default): helper threads answer that question up to 64 slots ahead of the pass. The pass takes an answer only if it is for the same texture, level, host copy and held hash. Tests and clippy pass; the picture is unchanged.

| Runs (two each, interleaved) | fps | seconds at 30+ | submit ms | translate CPU ms/frame | texture pass ms per 5 s |
| --- | --- | --- | --- | --- | --- |
| Baseline (installed) | 33.2 / 32.5 | 87% / 77% | 26.0 / 26.8 | 124 / 127 | 1,245 / 1,253 |
| `VICTORY_COMING_AT_SUBMIT=1` (existing switch: lists wait for the buffer pass at submission, not close) | 32.4 / 33.1 | 73% / 83% | 26.9 / 26.2 | 126 / 123 | 1,277 / 1,221 |
| `VICTORY_TEXTURE_LOOKS=2` (new code) | **30.9 / 31.6** | **58% / 61%** | 28.1 / 28.0 | 131 / 130 | **1,062 / 1,171** |

**Result:**
- The helpers made the pass **10-15% cheaper**: the pass's own hashing fell from ~470 to 303-324 ms per 5 s.
- But **both runs were slower than both baselines** (-1.6 fps, -20 points), with submit +1.6 ms and translation CPU +5 ms a frame. The helpers themselves used only 0.09 of a core, so the loss is contention, not their work.
- `COMING_AT_SUBMIT` changes nothing measurable.
- **Neither is adopted.** The texture pass is not what holds the frame back, or not in a way that shaving it helps.

Also kept: `patches/experiments/texture-turn-backoff-on-v2026.11.30.03.patch` (`VICTORY_TEXTURE_TURN_BACKOFF=1`, 2026-12-01). It halved texture checksum work with no frame gain (32.7 / 31.7 fps).

## Guard faults: opening the blocks ahead (2026-12-02)

**Problem:** the timeline showed the game's threads waiting in Windows when they unprotect guarded 64 KiB blocks after a write fault.
- An unprotect call alone takes 0.06 ms (median). With 4-6 others in flight it takes 1.2-5.3 ms, up to 15.
- The slowest all come from one game instruction, on 20 threads.

**Code tried** (`patches/experiments/guard-open-ahead-on-v2026.11.30.03.patch`, `VICTORY_OPEN_AHEAD=<blocks>`, off by default):
- A write fault also opens up to N guarded blocks after its own in one call. It checks first, with one `VirtualQuery`, that they are really read-only.
- Each block opened ahead goes through the same bookkeeping as a fault-opened one, so no write is missed.
- Unit test added; all 70 guard tests pass. The picture is unchanged.

| Run (same exe) | fps | seconds at 30+ | submit ms |
| --- | --- | --- | --- |
| Off | 28.9 | 30% | 30.4 |
| `VICTORY_OPEN_AHEAD=8` | **25.1** | **0%** | **36.5** |

**Result: much worse; not adopted.** The second pair of runs was stopped, because the gap is far beyond noise.

Why it failed:
- The new fault line shows about **5,000 guard faults a second**. The timeline only had the slow unprotect calls; the earlier "~300 a second" was wrong.
- Opening ahead did not reduce the faults: the game does not write the next blocks.
- It added ~17,000 opened blocks a second. Each counts as written and is copied at every refresh while it rests.

Both runs here were slower than the earlier baselines. A browser had been opened in the meantime, so they compare only with each other.

## Submitting thread profile, current settings (2026-12-02)

xperf, 1 ms CPU samples with stacks, 60 s of the boat walk. Run `prof3`: 32.1 fps, submit 27.3 ms, the same as the baselines. The submitting thread was busy **87%** of the time.

| Part of the submitting thread | Share |
| --- | --- |
| Moving bytes: title memory into host copies (`host::read` → fault-safe copy, `xmem::soft_read` → `memcpy`) | **~24%** |
| Buffer host copies: take, copy, update (`Shadow::copy_stale`, `Batch::update`) | 13-18% |
| Texture refreshes (`Staging::refresh`): copy 6%, hash 5% | 12% |
| NVIDIA driver + D3D12 (`ExecuteCommandLists`, list resets, barriers) | ~17% |
| Asking Windows what was written (`GetWriteWatch` via `watch::ask_once`) | 8% |
| Recording card steps and preludes (`card_record`, `record_prelude`) | ~16% |

**What it says:**
- There is no single hotspot. The thread moves 35-56 MB a frame of memory the title wrote in 9-12.5 ms (about 4.5 GB/s), plus 20-35 MB of textures.
- The worst seconds copy **100-115 MB a frame**: 16-17 fps. Streaming bursts cause the drops, not a slow function.
- The submitting thread (~27 ms) and the card (~28-30 ms busy) are both near the 33 ms budget. Saving time on one side alone shows up little in fps. That is why tonight's three code changes, and the turn back-off, moved nothing.
- The copies are already spread over helper threads when the work is big (`wide_each_scoped` wakes as many as the chunks need), so more threads don't help.

**Upstream:** the VIctory-NVIDIA repository (`trustno1-coder/VIctory-NVIDIA`) is unavailable after a DMCA takedown (GitHub notice `2026-12-01-take-two-2`). No more upstream releases.

## Would finer write tracking copy less? (2026-12-02)

**Question:** writes are tracked in 64 KiB blocks, so would 4 KiB tracking copy less? The existing switch `VICTORY_SEND_CHANGED=1` answers it without new code: it sends only the dwords that changed into the host copies kept in the card's memory.

| Run | fps | seconds at 30+ | submit ms | sent up to the card per frame | copying on the submitting thread |
| --- | --- | --- | --- | --- | --- |
| Baseline (`base3-a`) | 33.3 | 85% | 26.0 | 22-27 MB in 6,000-10,600 ranges | 9.8 ms, 48 MB taken |
| `VICTORY_SEND_CHANGED=1` (`sendc-a`) | 31.9 | 73% | 27.2 | **2-5 MB in 124,000-160,000 ranges** | 11.4 ms, 46 MB taken |

No broken geometry or lighting on this route (the switch was turned off upstream after a run where geometry broke).

**What it says:**
- Only ~10-20% of what is sent actually changes. But the changes are tiny (20-40 bytes each) and spread everywhere: about two dozen per 4 KiB page of what is sent.
- **4 KiB tracking would still mark nearly every page as written.** It would copy almost as much and fault far more often. Not built.
- Sending only changed dwords cuts what goes up 5-10×, but comparing costs more submit time than it saves. Not adopted.
- The bytes the title writes each frame have to be read either way: that is the floor of this approach on a discrete GPU.

## The graphics card side (2026-12-02, afternoon)

**Renderer port** (title graphics memory used in place, `OpenExistingHeapFromAddress1`): on by default on the GPU side, but the memory side that orders the title's pages is off unless `VICTORY_PORT_CONSTANTS=1`, so this run refused it ("Scattered": two runs of one section in the wrong order). That is on purpose. Upstream measured it in place: **2.6-3.3 fps, 300 ms a frame on the GPU** (the card reads the title's memory over PCIe), against 18.5-18.9 off. Not a lever.

**Card time per command** (diagnostics build, `VICTORY_GPU_TIMES=1`, run `gtimes`; 18 fps because of the timestamps):

| Command kind | Card ms per frame | Per frame | Average each |
| --- | --- | --- | --- |
| Indirect draws and dispatches | 8.0-10.4 | 3,300-3,900 | ~2.6 us |
| Dispatches | 8.4-8.9 | ~1,200 | ~7 us |
| Texture alias copies (VIctory's) | ~1.0 | 82 | ~12 us |
| Draws and mesh draws | ~1.5 | 450-860 | ~2 us |
| **All commands** | **19-22** | **~5,000-6,000** | |

- No shader dominates: the heaviest is 1.1 ms (compute `7b2c3c1d`), and the top 30 together are ~10 ms.
- The card runs thousands of tiny commands. One mesh shader runs 351 times a frame for 0.11 ms in all (~0.3 us each). For commands this small, launch and drain overhead dominates.
- **Merging is not possible:** of 2,462 indirect executions a frame, 0 could join the one before. 1,663 come after the title rebound their resources, and 550 are of another kind or pipeline (`VICTORY_INDIRECT_MERGE` line).
- Only 4 full waits for earlier shader writes a frame: barriers are not the problem.
- In normal play the card is ~28 ms busy against ~21 ms of commands: the rest is VIctory's own lists and passes, and gaps.

**Tools:**
- Nsight Systems 2023.2.3 (installed): `nsys profile` works without admin, but **VIctory exits with code 101 at startup whenever nsys injects into it**, with no output. Not solved.
- Nsight Graphics 2026.4.1: downloaded (NVIDIA-signed); the install needs a UAC approval, and the one asked for timed out.
- PIX 2612.02: downloaded (Microsoft-signed), waiting for a UAC approval.
- GPU performance counters are admin-only on this driver (default), so Nsight Graphics traces need an elevated run.

**Later, with an elevated session:**
- Nsight Graphics and PIX are installed.
- Injection at launch fails with VIctory in all three tools: Nsight Graphics leaves the game suspended at 0 CPU, PIX's GPU-capture launch makes it exit, and `nsys` exits with code 101. PIX's attach for a timing capture fails with `0x80070057`.
- A WPR GPU trace (what GPUView reads) works but slows the game to ~13 fps while it records. The structure is still visible: ~100 command buffers a frame, nearly all on one queue; the compute and copy queues are 1-4% busy.

## A readable F3 panel (2026-12-02)

The F3 numbers panel drew a 5x7-dot font at 2 pixels a dot at 1080p and 1440p, white on black. Test build `Scarlet\victory-panel.exe`:
- Bigger: about one pixel per 430 lines, so 3 at 1080p and 1440p and 5 at 2160p.
- **F3 cycles** off → normal → large (half as big again) → off. `VICTORY_PANEL_SCALE=1..8` sets the size.
- The FPS line is green at 30+, yellow at 25-30 and red under 25. The panel's own cost and the legend are grey.
- Fixed: the box had 13 lines for 14, so the graphs' legend was never shown.
- 12 panel tests pass.

## Long play sessions: freezes and memory growth (2026-12-02)

The 140 s test route never shows these. Your own sessions do (`victory-panel.exe`):

| Session | Gameplay fps (median / slowest tenth) | Freezes | Memory |
| --- | --- | --- | --- |
| Series S native, 39 min | 23.8 / 15.1 | 1-12 s | process 25.2 → 31.5 GB private, PC RAM free 5.3 → 1.7 GB |
| Series X, DLSS Quality | 20.0 / 18.4 | up to 4.9 s | 28.1 GB private |
| Series X, native | 17.8 / 9.6 | 1.4-4.0 s | 29.2 GB private after 3 minutes |

**The freezes:**
- A full-screen pass whose pipeline is not built yet is waited for, up to 10 s (`VICTORY_SCREEN_WAIT_MS`, default 10,000). Other draws wait at most 0.5 s, then are skipped.
- Exploring compiled 755 new pipelines in the Series S session. With 2 GB of RAM free, each compile took seconds; one frame took 10 s.
- **Change:** `VICTORY_SCREEN_WAIT_MS=500` added to the settings. A missing pass is skipped after half a second, which is a brief glitch instead of a freeze.
- Pipelines compiled once stay cached (3,191 by the end), so a second visit does not compile them again.

**The memory growth** (Series S session):
- Card memory spilled into PC RAM: 2.7 → 4.7 GB. Card memory used: 12.4 → 13.8 GB. Textures on the card: 4.1 → 5.6 GB.
- VIctory's own buffer copies shrank, from 4.3 to 3.8 GB.
- **About 4 GB of the growth is outside VIctory's counters.** Next session runs with `VICTORY_PROCESS_MEMORY=1` (the per-kind breakdown, turned back off afterwards) to find it.
- Texture eviction let go of almost nothing. Of 52,000 idle textures, 33,000 are protected because a bindless slot still shows them. `VICTORY_SAMPLED_EVICT=1` would free 1.4-1.9 GB of textures no shader read lately, but upstream turned it off after foliage flickered.

**Elsewhere:** [XCL](https://github.com/xcl-dev/xcl) (another Xbox Series layer, also GPL-3.0) does not wait for pipelines: it uses a stand-in that draws nothing. Its UMA lets the GPU read PC memory directly, like VIctory's renderer port, which runs this game at 2.6-3.3 fps.

## Where a gameplay frame goes

The frame waits on one VIctory thread, the **submitting thread** (`victory-submit`): 31-33 ms a frame. For 30 fps it needs about 28 ms or less.

| Part of the submitting thread | ms per frame |
| --- | --- |
| Refreshes: copying memory the title wrote into the GPU's copies | 10.8-12.5 |
| Copies in the card's memory | 4.3-4.7 |
| Asking the write watch what changed | 3.7-4.4 |
| Planning the steps done on the card | 2.6-3.0 |
| The descriptor heaps' records | 1.0-1.8 |
| Sending lists, putting bytes under writes, after-send | ~3.5 |

The CPU as a whole is full: the game uses about 10.9 of 16 logical processors, all cores at 4.38 GHz (the 5800X3D's ceiling, no heat throttling). Translating command lists alone is about 150 ms of CPU a frame, spread over threads. **Adding threads makes it slower.**

Inside the refreshes, the global guards lock (`watch.rs`, `GUARDS`) is held across `VirtualProtect` calls; other threads queue on it.

## What helped (cutscene route)

| Change | Before → after |
| --- | --- |
| `THIN_THREADS=4` + `WIDE_THREADS=4` + `LAND_SKIP=1` | 32.3 → 34.0 fps |
| `HELPER_PRIORITY=2` | +0.5 fps (noise level, kept) |
| **`SUBMIT_CORE=1`** (local code: the last physical core reserved for the submitting thread) | 34.5 → 35.2-36.7 fps |
| `WIDE_THREADS=2` with the reserved core | 36.6 fps |
| `GUARD_REST=1000` | 36.7-37.9 fps |
| `THIN_THREADS=5` | 37.1-37.2 fps, 85% |

## What did not help

| Tried | Result |
| --- | --- |
| More threads (`THIN 6/7/12`, `UNDER 8`, `LAND 6`, `DSTORAGE_WORKERS=8`) | Same or worse |
| `GUARD_HOT=50` | Worse (31.3 fps) |
| `FAULT_UNLOCKED=1` | Same (cutscene 34.2; gameplay 28.7) |
| `MAP_RUNS=1`, `JOIN_PARTS=16` | Noise |
| `SUBMIT_FRAMES=2` | Worse |
| `GUARD_REST=10000` | Worse (34.7) |
| Local code: write epoch (from XEN), per-frame list-views cache, pooled read-backs | No fps gain (the cache cut translation CPU by 4.5%) |
| XEN's fused AVX2 `Shadow::take` | No gain |
| Upstream main's two card-copy commits (`041d0ee`, `225cba4`) | Gameplay 28.8 / 28.3 fps: no gain |
| `SPANS_QUICK=1`, `SYNC_FINE=1` | Already on: the launcher sets ~50 switches by default |
| `LAZY_VIEWS=1` | 28.7 / 27.9 fps: no gain |
| `WIDE_MERGE=1` | Does nothing while the relay is on |
| Closing Brave (YouTube) | No measurable gain |
| BIOS Curve Optimizer / PBO | Not tried: clocks already at the ceiling |
| Main branch `d4b5d51` | Crashes in the prologue on this machine; stay on the release |

## New release v2026.11.29.01: ray tracing off vs on

Same gameplay route, the settings file as installed (it still holds the tuning made for the old release), shaders preloaded.

| | Ray tracing off | Ray tracing on |
| --- | --- | --- |
| fps | 22.3 | 15.1 |
| Median frame | 40.6 ms | 56.3 ms |
| p95 frame (typical / worst tenth) | 59 / 83 ms | 99 / 301 ms |
| Longest frame | 0.6 s | 1.5 s |
| Seconds at 30+ | 3% | 0% |
| Draws per frame | 4,065 | 4,256 |
| GPU idle per frame | 27.6 ms | 25.3 ms |
| Translation CPU per frame | 162 ms | 224 ms |
| **Submitting thread per frame** | **41.0 ms** | **69.9 ms** |
| - refreshes | 12.1 | 16.5 |
| - copies in the card's memory | 8.1 | 18.9 |
| - after sending | 0.6 | 14.1 |
| - heap records | 4.3 | 10.4 |
| - write watch | 3.9 | 5.6 |
| - planning | 2.0 | 3.9 |

- With ray tracing on, the game makes about 103 ray-tracing structure builds and 18 ray-reading dispatches per frame.
- Only 2 shaders compiled during each route, so the freezes are not shader compiling.
- **The GPU is idle about 25 ms of every frame either way.** Ray tracing's cost here is VIctory's CPU-side work, not the RTX 5080.
- Picture with ray tracing on: deeper shading in and under the boat, but greenish-yellow bands on the water.
- Both runs show a garbled purple/orange texture on the boat's rear cooler (a bug in this release, not ray tracing).
- **This release ran the route slower than opt4 on the old release (22.3 vs 28-29 fps)**, and slower than the old official exe (25.5). Its process held ~27 GB private memory with ~4 GB commit left. Next: test it with its own defaults instead of the old tuning.

## Tuning the new release with ray tracing on

Same route, ray tracing on, shaders preloaded. One run each unless noted.

| Setup | fps | Slow thread | Notes |
| --- | --- | --- | --- |
| Release defaults (no tuning) | 11.4 | 108 ms | translation CPU 428 ms/frame |
| + old thread tuning (THIN 5, WIDE 2, LAND_SKIP, HELPER_PRIORITY 2, GUARD_REST 1000) | 15.1 | 70 ms | |
| **+ `SUBMIT_CORE_ALONE=1`** (upstream's version of the reserved core; off by default, and the old `SUBMIT_CORE=1` does nothing on a single-CCD CPU) | **19.4** | 48 ms | worst frame 0.23 s; clean picture |
| + constants heap in place + narrow barriers + placed fills | 2.2 | 615 ms | constants in place moved 185 MB to the card: after-send 378 ms |
| + narrow barriers alone | 10.4 | 102 ms | translation CPU doubles |
| + water light off | 16.9 | 71 ms | same median as on; dark navy water with a brown band |
| THIN_THREADS 6 | 12.7 | 77 ms | |
| Best setup, repeated | **6.3** | 165 ms | heavy green/blue noise on the water; GPU 34 ms/frame |

- Identical settings gave 19.4 and 6.3 fps.
- Ray tracing in this release is unstable here: when its noise appears, GPU time jumps and every part of the slow thread grows about 3x.
- Not memory: 25 GB free afterwards, the game under 10 GB.
- Not background load: nothing else busy, CPU at full boost.
- Stable 30 fps with ray tracing is not reachable with settings on this release. Installed: the tuning + `SUBMIT_CORE_ALONE=1`, ray tracing on.

### Series X, 2560x1440, DLSS Quality (user's choice, installed)

- Settings: `VICTORY_MENU_CONSOLE=series-x`, `VICTORY_MENU_RES=1440`, `VICTORY_MENU_DLSS=quality`. The TV (LG, active display) is set to 2560x1440 at 120 Hz (it was 1920x1080 at 120).
- DLSS renders 1706x960 and shows 2560x1440. Ray tracing on, thread tuning and reserved core as above.
- One run: **13.1 fps**, median frame 65 ms, worst frame 3.0 s; GPU idle 19.6 ms/frame.
- The slow thread took 92.6 ms. Its biggest parts:
  - heap records 27.7 ms
  - after sending 27.3 ms
  - card copies 19.7 ms
  - refreshes 17.7 ms
- Picture: the cleanest of all the ray-traced runs. No green/blue water noise, the cooler texture renders properly, sharper mangroves.

## Lowering RAM and VRAM (2026-12-01)

**Where the memory goes.** These numbers come from the layer's own breakdown during the base run's route, with Series X 1440p, DLSS Quality, frame generation and hardware ray tracing on.
- **Private memory: 29.2 GB in all, of which 22.2 GB sits in RAM.**
  - About 15 GB is the game's own memory at console addresses (4.8 GB private plus 10.2 GB mapped). The layer can't shrink this.
  - 4.5-4.8 GB is copies of the game's buffers.
  - 3.1-3.4 GB is graphics memory kept in PC RAM.
  - 1.1 GB is file-backed CPU mirrors.
  - 0.4 GB is shaders.
- **VRAM: 12.8 of a 14.2 GB budget.**
- The launcher already turns on the memory switches that are safe: `SLOT_EVICT`, `ALLOCATOR_TRIM`, `TEXTURE_SOFT_MB=3000` and `CARD_CPU_FILE`. It leaves two off on purpose, because they made foliage flicker: `LEVELS_ON_DEMAND` and `SAMPLED_EVICT`.

**Runs.** All on the same route with the thread tuning on. Each setup was switched with `--set`; the settings file was untouched.

| Run | fps | Median | Slow thread | RAM in use (peak) | Private (peak) | VRAM | Least free RAM | Result |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Installed .30.03 | 18.3 | 52.7 ms | 41.5 ms | 21.7 GB | 28.5 GB | 13.6 GB | 0.6 GB | ok |
| Installed .30.03, repeat | | | | | | | | **GPU hang at gameplay start** |
| Installed .30.03, third | | | | | | | | **GPU hang at gameplay start** |
| Installed .30.03, fourth | 17.6 | 54.7 ms | 42.7 ms | 22.4 GB | 29.0 GB | 13.3 GB | 1.1 GB | ok |
| Ported build (no switches) | 18.6 | 54.0 ms | 41.4 ms | **20.9 GB** | 28.8 GB | 13.4 GB | **2.1 GB** | ok |
| (ported + 3 switches, earlier) | 18.5 | 52.6 ms | 40.0 ms | **20.6 GB** | 28.4 GB | 13.3 GB | **2.6 GB** | ok |
| `CARD_ALL=0` | | | | | | | | **crash: invalid GPU command list** |
| `TEXTURE_SOFT_MB=1500` + `VRAM_BUDGET_MB=12288` | 18.1 | 54.1 ms | 42.8 ms | 22.5 GB | 28.3 GB | **12.8 GB** | 0.6 GB | ok |
| DLSS Balanced (`DLSS_MODE=balanced`) | 18.2 | 52.8 ms | 41.3 ms | 21.7 GB | 28.5 GB | 13.5 GB | 1.7 GB | ok |

**Verdict**
- **The ported build** (GUARD_BATCH + HOST_FLOAT) is the only change that lowered RAM. RAM in use was 20.6 and 20.9 GB against 21.7 and 22.4 GB installed, with 2-2.6 GB left free instead of 0.6-1.1. It allocates the same (private about 28.5 GB either way); Windows just keeps about 1-1.5 GB less of it in RAM. Its fps was 18.5 / 18.6 against 18.3 / 17.6: the same or a little better. It ran 3 of 3 without a crash.
- **VRAM caps** moved 0.8 GB from the card into PC RAM: VRAM 12.8 GB, but RAM 22.5 GB and only 0.6 GB left free. RAM is the scarcer of the two here, so this is worse. No visible missing textures.
- **DLSS Balanced** gives no fps (the CPU is the limit) and only -0.1 GB of VRAM. The picture is slightly softer. Not worth it.
- **`CARD_ALL=0`** crashed when gameplay began: a host command list didn't close (`0x80070057`). It's not usable, so it's not a fix for the hair either.
- **GPU hangs.** The installed .30.03 hung the GPU twice tonight, in runs 4 and 9 of the night, about 60-70 s in as gameplay began. The device was removed (`0x887A0006`) after the card stopped responding for 4.6-4.8 s, and nvlddmkm logged event 153 (driver reset) at both times. The settings were the same as in runs that passed, and there were no hangs in the 11 earlier .30.03 runs. It is likely upstream's hardware ray tracing. A diagnostics build with `VICTORY_D3D12_DEBUG=1` would name the command.
- The remaining RAM is the game's own memory plus the layer's copies of it. No setting tried here shrinks it. The big lever left is outside the game: other programs' RAM, since the PC drops to 0.6 GB free.

## FoxHound's fixes ported onto v2026.11.30.03 (2026-12-01)

FoxHound (readmet3xt-lab/foxhound, GPL-3.0, its own history) claims lower RAM and VRAM. Its v0.8.2 build has no ray tracing, and most of its memory work targets a texture path .30.03 doesn't have. So two of its changes were ported by hand onto .30.03 (`patches/experiments/fox-ports-on-v2026.11.30.03.patch`, branch `fox-mem-on-3003`):

- **GUARD_BATCH** (FoxHound's batched guards): a submission guards all the view memory it refreshes under one hold of the guards lock instead of one per range. `VICTORY_GUARD_BATCH`, on by default. There is a new stress test that loses no writes.
- **HOST_FLOAT** (FoxHound 9b11fac5): on an NVIDIA card the shader translator uses the card's own max/min, legacy multiply and med3 where they give the console's result to the bit. `VICTORY_HOST_FLOAT`, on by default; `0` restores the old forms. It changes the shader cache key.

Three upstream switches that were never tried also went in: `SUBMIT_SPLIT=1`, `ASK_FIRST=1`, `OFF_LINE=1`.

**Checks:**
- The build passes.
- The watch tests pass (70), including the new batched-guard test.
- On the card, the shader tests run 536 passed and 1 failed. The failure, `split_lds_wave32_read_after_read_barrier_coalescing_and_parity`, fails the same way on unmodified .30.03.
- Clippy's 3 errors are all already in the tag.

**Runs:** one each, same route. Series X 1440p, DLSS Quality, hardware ray tracing, thread tuning on. The ported exe ran on its own preloaded cache (`cache-ported`, 2,681 of 2,681 pipelines).

| Setup | fps | Median | p95 worst tenth | Slow thread | Translation CPU | GPU idle | RAM in use (peak) | Private (peak) | VRAM | Least free RAM |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| A: installed .30.03 | 18.3 | 52.7 ms | 100 ms | 41.5 ms | 199 ms | 16.6 ms | 21.7 GB | 28.5 GB | 13.6 GB | 0.6 GB |
| A + 3 switches | 18.5 | 51.5 ms | 102.5 ms | 38.5 ms | 194 ms | 17.9 ms | 21.7 GB | 29.5 GB | 13.9 GB | 0.8 GB |
| B: ported + 3 switches | 18.5 | 52.6 ms | 104.2 ms | 40.0 ms | 196 ms | 17.1 ms | **20.6 GB** | 28.4 GB | **13.3 GB** | **2.6 GB** |

Where the slow thread's time goes (ms per frame):

| Part | A | A + switches | B |
| --- | --- | --- | --- |
| asking the write watch | 5.2 | 7.7 | 9.9 |
| lists' steps | 22.9 | 22.3 | 21.8 |
| refreshes | 14.6 | 14.5 | 13.5 |
| card copies | 6.3 | 3.1 | 3.2 |

All three runs: 0 failed pipelines, no crash, the same clean picture (water, foliage, lighting checked side by side).

**Verdict**
- **fps: no measurable change.** 18.3 vs 18.5 vs 18.5 is inside the 0.4 fps noise between two identical runs.
- **The switches** halve the card copies (6.3 → 3.1 ms). They also move work into the write-watch questions (5.2 → 7.7 ms), so the slow thread gains 3 ms net, too little to show in fps.
- **GUARD_BATCH** moves guard work out of the refreshes (-1 ms) and into the write-watch step (+2 ms). Net no gain.
- **HOST_FLOAT** makes the GPU's shaders cheaper, but the GPU already waits 17 ms a frame for the CPU. It can't show in fps until the slow thread gets faster. It costs nothing and keeps the picture identical.
- **Memory:** B used 1.1 GB less RAM in use, 0.3 GB less VRAM, and left 2.6 GB free instead of 0.6. That is one run each, so it needs a repeat before it can be credited to the ports. The separate, freshly built pipeline library may also account for some of it.
- Nothing is installed: `Scarlet\victory.exe` is still upstream .30.03. The ported exe stays as `Scarlet\victory-ported.exe` with `cache-ported`.

## Are our fixes worth uploading? A/B on v2026.11.30.03 (2026-11-30)

One exe: v2026.11.30.03 built from source with our list-views cache ported behind an opt-in switch (`patches/experiments/list-views-frame-on-v2026.11.30.03.patch`). Its tests pass; clippy fails only on two errors already in upstream's .30.03 code (fixed later upstream). Each setup was switched on that exe. The settings file was reduced to the menu choices plus hardware ray tracing, on a copy of the warmed cache. Series X 1440p, DLSS Quality, hardware ray tracing.

| Setup | fps | Median | Slow thread | Translation CPU |
| --- | --- | --- | --- | --- |
| Upstream defaults | 16.8 | 60.1 ms | 49.6 ms | 238 ms |
| Upstream defaults, repeat | 16.4 | 62.9 ms | 51.4 ms | 244 ms |
| + reserved core (`SUBMIT_CORE_ALONE=1`) | 16.5 | 61.3 ms | 51.1 ms | 242 ms |
| **+ our thread tuning** | **18.4** | **54.5 ms** | **42.5 ms** | **198 ms** |
| + our list-views cache (`LIST_VIEWS_FRAME=1`) | 17.7 | 57.8 ms | 44.2 ms | 202 ms |

The tuning is `THIN_THREADS=5`, `WIDE_THREADS=2`, `LAND_SKIP=1`, `HELPER_PRIORITY=2` and `GUARD_REST=1000`.

All runs: 0 failed pipelines, same picture quality. Noise between the two default runs: 0.4 fps.

**Verdict**
- **Thread tuning: worth reporting.** +1.8 fps (+11%), the slow thread 8 ms faster, translation CPU 17% lower, all well above the noise.
  - On 16 logical processors upstream starts 8 translation and 6 refresh threads (`n/2` and `n*3/8`). On an 8-core X3D that oversubscribes the CPU.
  - Before proposing new defaults, find which knobs carry the gain.
- **Reserved core alone: no gain** here (16.5 vs 16.6). It should not be pushed as a default.
- **Our list-views cache: no gain** (17.7 vs 18.4 without it). Not worth uploading.
- Isolating which tuning knobs carry the gain was started and then **stopped at the user's request** before any run finished. The full tuning stays in the installed settings. Nothing has been posted upstream.

## Installed now (2026-11-30): v2026.11.30.03 with hardware ray tracing

- `Scarlet\victory.exe` = upstream **v2026.11.30.03** (sha256 `d178c927...`). Fallback with ray tracing off: `Scarlet\victory-opt4.exe` + `victory-opt4.pdb` (opt4; it crashes with ray tracing on).
- Settings add `VICTORY_SUBMIT_CORE_ALONE=1` (the reserved core in new releases) and `VICTORY_HW_RT=1` (hardware ray tracing on the RTX cores) to the existing ones:
  - Series X, 1440p, DLSS Quality, ray tracing on
  - THIN 5, WIDE 2, LAND_SKIP, HELPER_PRIORITY 2, GUARD_REST 1000
  - `SUBMIT_CORE=1`, read by the opt4 fallback only
  - The opt4-era settings are kept as `save-backups\victory-settings-opt4.txt`.
- Shader cache: .30.03's warmed cache moved into `%LOCALAPPDATA%\victory\cache`, so the first start loads it. The pipeline library is now per adapter: `pipelines\adapters\hardware-10de-2c02-...\host-pipelines.bin`.
- Measured with this setup: **17.8 fps**, 0 failed pipelines, clean picture.
- Dark navy water is upstream's default on NVIDIA (commit `dc76e3f2`, #739). The water-light shaders leave dark blocks on 32-lane cards and cost 5-15 ms a frame. `VICTORY_WATER_LIGHT=1` (F1, WATER LIGHT) brings them back.

## opt4 vs v2026.11.30.03 (2026-11-30)

Upstream shipped .29.05, .30.01, .30.02 and .30.03 in a day: memory-tracking speedups, a preload fix, a 2560x1440 picture on every monitor, hardware ray tracing (DXR) and hotfixes.

Each build was warmed up and preloaded on its own cache (.30.03 in `cache-3003`), with the page file at 48-64 GB. One run each on the same route: Series X, 1440p, DLSS Quality, on the 5120x1440 monitor.

| Build | fps | Median frame | p95 worst tenth | Slow thread | GPU idle | Failed pipelines |
| --- | --- | --- | --- | --- | --- | --- |
| opt4, ray tracing on | **crashed while loading** (access violation in the title) | | | | | |
| opt4, ray tracing off | 25.6 | 37.7 ms | 79 ms | 37.4 ms | 14.9 ms | 0 |
| .30.03, ray tracing off | **27.2** | 36.5 ms | 81 ms | **29.9 ms** | 5.5 ms | 0 |
| .30.03, software ray tracing | 13.5 | 70.5 ms | 632 ms | 59.1 ms | 15.3 ms | 0 |
| .30.03, hardware ray tracing (`VICTORY_HW_RT=1`) | **17.8** | 57.5 ms | 115 ms | 44.1 ms | 19.2 ms | 0 |

- opt4 is stable only with ray tracing off; its ray tracing path crashes.
- .30.03's slow thread is 7.5 ms faster than opt4's with ray tracing off. Its GPU now idles only 5.5 ms a frame, so at Series X 1440p DLSS Quality it is near the GPU's limit. A lighter DLSS mode should help there.
- Hardware ray tracing is 32% faster than software ray tracing and far smoother.
- Picture: no noise, ghosting or broken textures in any run. **.30.03 renders the water dark navy** where opt4 shows bright turquoise shallows; it looks like the water light is missing (to check). The taskbar shows over the 2560x1440 window on the ultrawide.

## Final cleanup (2026-11-29, end)

The user asked to keep the most stable build, delete the others and delete the shader compilation.

- **Kept: the opt4 build** (v2026.11.28.03 + `patches/opt4-installed-on-v2026.11.28.03.patch`), now `Scarlet\victory.exe` (sha256 `BB88CF4C...`) with `victory.pdb`. A backup is in `builds\opt4-submit-core`, and the same exe is in this repo's release `opt4-2026-11-29`.
- **Why it is the most stable:** ~20 runs on two routes repeated within ±1 fps (cutscene 37.0-37.2, gameplay 28.3-29.4), with a clean picture and no crashes in play. Upstream also calls .28.03 the fastest stable build. .29.01 swung 6-19 fps with ray tracing; .04 was broken.
- **Settings adapted to it:** `VICTORY_SUBMIT_CORE=1` (opt4's own switch) replaces `SUBMIT_CORE_ALONE=1`. `VICTORY_NATIVE_SIZE` was removed, since .28.03 always renders 2560x1440. Series X 1440p, DLSS Quality and ray tracing on are kept as chosen.
  - Ray tracing on .28.03 is the older, slower path and was never measured here.
- **Deleted:**
  - the shader and pipeline caches; the first start translates again, or use F1 PRELOAD SHADERS;
  - every other exe in `Scarlet` (.29.01, the official .28.03 copy, diag, prs, plus, broadside);
  - every other folder in `builds`;
  - tonight's worktrees and build folders.
- Official releases can be downloaded again from upstream if needed.

## Stopped here (2026-11-29, late night)

The user stopped the work: no progress toward 30 fps with ray tracing on.

- **Last clean measurements** (page file fixed, fresh warmed cache, Series X 1440p, DLSS Quality, ray tracing on, v2026.11.29.01): warm-up 16.0 fps, then 10.8 fps on the same settings. The swing between identical runs is still large.
- **Not measured:** `victory-prs.exe` (.01 + the 8 commits of PRs #1561/#1556/#2049), `victory-plus.exe` (+ 5 fork commits) and `victory-broadside.exe` (Broadside-RT rt-test-13 from source). All three are in `Scarlet\`, with copies in `%LOCALAPPDATA%\victory\builds\`.
- **Left installed:** `Scarlet\victory.exe` = v2026.11.29.01, and the page file at 48-64 GB. Settings:
  - Series X, 2560x1440, DLSS Quality
  - ray tracing on, frame generation off, 60 fps cap
  - THIN 5, WIDE 2, LAND_SKIP, HELPER_PRIORITY 2, GUARD_REST 1000
  - `SUBMIT_CORE_ALONE=1`
  - `VICTORY_NATIVE_SIZE=2560x1440`. .01 crashes at start on the 5120x1440 ultrawide without it (the UI-pool bug fixed upstream in .02).
- **For better fps now:** turn frame generation on (F1), turn ray tracing off (F1), or go back to Series S.
- **About 74 compute pipelines still fail** with `0x8007000e`, at one moment while loading, even with 30 GB of commit free. That is a fixed set of shaders the driver refuses, worth reporting upstream with a log.

## The real limiter tonight: Windows commit memory (2026-11-29, night)

- In every ray-tracing run, VIctory logged host pipelines failing with **`0x8007000E` (out of memory)**: 46-97 per run. After `clear-shaders`, when every pipeline had to be built live, it was ~960 (black screen, 10-20 s frames).
- The game holds 24-27 GB private memory. With 32 GB RAM and the page file sized at 16 GB (allowed 16-32), Windows had only ~4 GB of commit left during play. The driver's pipeline builds fail before Windows grows the page file.
- So failed pipelines mean dropped draws. That likely explains the ray tracing noise, the 6-19 fps swings, .04's broken picture and the "slow" PR build. **All ray-tracing results from today are suspect** and get rerun.
- Fix applied with the user's OK: page file on C: **48 GB initial, 64 GB maximum** (commit limit ~80 GB after a restart).
- Check in a log: `pipeline failures: N host pipelines failed (... 0x8007000e)` and `compile memory: ... MB left to commit`.
- Method mistakes found and fixed:
  - Merging PR branches pulls in every upstream commit between .01 and the PR base. The rebuilt `victory-prs.exe` cherry-picks only the 8 PR commits.
  - All versions share one pipeline library (`cache\pipelines\host-pipelines.bin`). Another translator rewrites it, so give other builds their own `VICTORY_CACHE_DIR`.

## Upstream hotfixes .02-.04 and community forks (2026-11-29, night)

- **v2026.11.29.04** (= .03 + a Series X start crash fix): with Series X 1440p, DLSS Quality and ray tracing it ran at **3.9 fps, with a broken picture**: the whole scene washed out, the boat smeared into stacked ghost copies.
  - Its frames take 320-590 ms while VIctory prepares for ~50 ms and the GPU idles ~310 ms; indirect draws dropped went from ~24 to ~200 per frame.
  - Shaders were not the cause: 3,764 were translated while loading, almost none during the route.
  - **Reverted to v2026.11.29.01**, which ran this setup cleanly at 13.1 fps. .04 is kept in `builds\release-v2026.11.29.04`.
- **Forks reviewed** (2,788). Useful work not in upstream:
  - Open PRs [#1561](https://github.com/trustno1-coder/VIctory-NVIDIA/pull/1561), [#1556](https://github.com/trustno1-coder/VIctory-NVIDIA/pull/1556), [#2049](https://github.com/trustno1-coder/VIctory-NVIDIA/pull/2049): lock contention, no-op refresh batching, sparse stale-copy checks.
  - Proudnoob4: lock-free watch fast paths, no freezes on compiles.
  - Spiderelite: `GUARD_FAST` and `COPY_FAST`; they conflict with current code.
  - nightmarecatt: ray tracing fixes; upstream fixed the same bugs its own way, and the translator parts conflict.
  - Kemerd's Broadside-RT: a separate GPL project; reports 21.9 vs 11.8 fps on an RTX 5090.
- In progress: .01 + the three PRs, built from source, to A/B on the same route.

## Leaving GPU writes on the card ("VRAM-first", an idea from Discord)

The claim: the CPU reads almost none of what VIctory copies back from the GPU, so keep GPU writes in VRAM and copy back only what the CPU really needs ("promote on first touch").

What this build already does: about 28 GB per frame of GPU writes to write-combined memory already stay on the card (`WC_NO_BACK`, for buffers of 1 MB or more). Only about 12-13 MB per frame comes back, on its own thread.

Measured on the gameplay route (previous release, opt4):

| Test | fps | Seconds at 30+ | Picture |
| --- | --- | --- | --- |
| Baseline | 28.3-28.9 | 35-41% | Correct |
| `WC_NO_BACK_MIN_KB=0`: every write-combined GPU write stays on the card | 31.4 | 62% | **Broken**: dark mangroves, green glowing patches, a see-through rectangle over the water. 7% fewer draws. |
| `WC_NO_BACK_MIN_KB=256` | 28.7 | 45% | Correct, no gain |
| `WC_BAR=1`: write-combined buffers live in VRAM through Resizable BAR | 30.4 | 56% | Broken (the see-through rectangle); 5% fewer draws; worse stutter |

What that shows:
- Both the gain and the breakage are in the ~3,100 copies under 64 KB.
- About 1.3 ms of the 3 ms the slow thread gained is real copy-back work. The rest likely comes from the broken image drawing less.
- The catch: changes go up judged against what the CPU last wrote. A counter the GPU raises and the CPU resets to 0 never goes up again if the GPU's value never came back.
- A correct "promote on first touch" version is possible but delicate, and worth roughly 1-2 ms.

## Next options

1. **Redesign the guards lock** (`crates/victory-gpu/src/watch.rs`): make `VirtualProtect` calls outside `GUARDS`. Estimated 2-4 ms a frame. Risky: a fault in between could crash, or a write could be missed (stale graphics). Needs in-flight/stale bitmaps and fault handlers that wait. Behind a switch, A/B'd like the rest. *Waiting on the go-ahead.*
2. **Card copies** (4.5 ms) and **write-watch questions** (3.7 ms): next biggest parts.
3. **A real gameplay CPU profile** with xperf (needs one admin prompt): VIctory's own sampler (`VICTORY_PROFILE`) crashes the game.
4. **Hardware**: a faster CPU (e.g. 9800X3D) would likely clear 30 outright.

## How the tests run

- `scripts\run-test.ps1` (in the VIctory folder, not committed upstream). Unattended, no admin:
  1. Restores the save.
  2. Presses A through the menus.
  3. Waits out the ~4.5 min cutscene.
  4. Sweeps the camera for 140 s.
  5. Closes the game cleanly and scores the route from the game's own log.
- Gameplay benchmark:

  ```powershell
  powershell -ExecutionPolicy Bypass -Command "& 'scripts\run-test.ps1' -Label NAME -Sets 'VICTORY_X=1' -RouteKind look -DelaySeconds 275 -RouteSeconds 140 -ShotsAt 20,100"
  ```

- Results: `%LOCALAPPDATA%\victory\captures\results.csv`. Each run's folder has the log, a summary and per-thread CPU.
- Screenshots are checked for correct rendering, then deleted.
- Never build while a run is going: it skews the numbers.

## Where things live

- Builds: `%LOCALAPPDATA%\victory\builds\` (plain, diag, opt1-opt5, patches).
- Source of the local patches: a git worktree of `v2026.11.28.03` with one local commit (`324f8b73`) in a temp folder. It can be lost on cleanup; the patches are also in `builds\`.
- Save backup used by every run: `%LOCALAPPDATA%\victory\save-backups\before-tests-20261129-024022`.

## Log

### 2026-12-03 (night)

- Built VIctory-SandBar from source with our LOD port and the ReVIctory API fixes. With our thread tuning it equals our build (25.1-25.7 vs 25.4-25.9 fps native on the heavier save); without it, 22-23 fps.
- Profiled both with AMD uProf. Hottest: shadow buffer lookups, texture decode, per-draw root tables, memcpy, kernel. Next target: the per-draw `find_buffer` path.
- The test harness now moves the player's saves aside instead of ever deleting them.
- Waiting on a new save that starts outside (the heavy area) to re-baseline.

### 2026-12-02 (night)

- Mapped the texture heap pass. It ends right before its list closes, so moving it to another thread with the wait at close cannot help.
- Wrote helper threads that answer its costliest question ahead of it (`VICTORY_TEXTURE_LOOKS`). The pass was 10-15% cheaper, but the game ran 1.6 fps slower in both runs. Not adopted; the patch is kept.
- `VICTORY_COMING_AT_SUBMIT=1`: no change. Fresh baselines: 33.2 / 32.5 fps.
- Also from 2026-12-01 late: `VICTORY_TEXSPK_PASS_MS=4` (a trade-off, not adopted) and the turn back-off patch (no frame gain).
- Guard faults: opening the next blocks with each fault (`VICTORY_OPEN_AHEAD=8`) made it much worse (25.1 vs 28.9 fps). There are ~5,000 guard faults a second, and the game does not write the next blocks. Patch kept.

### 2026-12-01 (afternoon and evening)

- Profiled with xperf, wait chains and frame replays. Ray tracing off, then DLSS off, then the Series S profile: first average above 30 fps (30.5).
- Added `VICTORY_WC_BAR=1`, `VICTORY_GUARD_REST=3000`, `VICTORY_PROCESS_MEMORY=0`, `VICTORY_TEXTURE_TURN_SPREAD=1`: 32.7-33.1 fps, 79-84% of seconds at 30+.
- Found two upstream bugs worth reporting: the ray-tracing eviction scan (fixed locally, parked) and the `procmem` walk holding the process memory lock.
- Release `current-2026-12-01`: the same .30.03 exe with these settings.

### 2026-11-29 (night to morning)

- Measured: the CPU was full (translation plus kernel time from write guards). Page file raised.
- Built the unattended test loop.
- Settings rounds: threads, land skip, helper priority, guard rest.
- Local code: reserved submit core (the one win), plus three changes with no gain.
- Cutscene: 32 → 37 fps.

### 2026-11-29 (morning)

- Screenshots showed every earlier test measured the opening cutscene. Added a gameplay route (mangroves, camera sweep).
- Gameplay: 25.5 → 29.4 fps.
- Upstream card-copy commits and `FAULT_UNLOCKED`: no gain.
- The built-in profiler still crashes.

### 2026-11-29 (afternoon)

- Found that the launcher already sets ~50 switches. Tried the rest that touch the submitting thread: no gain.
- Closing Brave: no gain.
- CPU at its clock ceiling.
- Settings are exhausted; next is code.

### 2026-11-29 (evening)

- Tested the "VRAM-first" idea: real fps, but only with broken rendering so far (see the section above).
- Upstream released v2026.11.29.01. Installed it as `Scarlet\victory.exe`; the old exe is kept as `victory-original-release.exe`. Local repo fast-forwarded to upstream main.
- Shaders preloaded for it: `victory.exe preload <game folder>`, 13 min, 6,143 pipelines.
- Benchmarked it with ray tracing off (22.3 fps) and on (15.1 fps); see the section above.
- Ray tracing turned on in the settings at the user's request (`VICTORY_BVH_BUILDER=1`). The previous settings file was saved as `save-backups\victory-settings-before-rt.txt`.

### 2026-12-01 (early morning)

- Ported FoxHound's GUARD_BATCH and HOST_FLOAT onto .30.03 and tried three untested upstream switches. One run each: 18.3 / 18.5 / 18.5 fps, so no fps change. The ported build used about 1 GB less RAM and 0.3 GB less VRAM (to repeat). See "FoxHound's fixes ported onto v2026.11.30.03".
- Screenshots were sent and then deleted. The save was untouched.
- Memory round: of the switches tried (CARD_ALL=0, VRAM caps, DLSS Balanced), none lowers RAM; the ported build does, by about 1-1.5 GB in two runs. The installed .30.03 hung the GPU twice at gameplay start. See "Lowering RAM and VRAM".
- Installed the ported build as `Scarlet\victory.exe`, with its preloaded cache as the default cache; upstream .30.03 and its cache are kept as `-3003-upstream`. The first run on it crashed early in gameplay, as plain .30.03 also did twice that night; restart, then test again.
- After a restart: one GPU hang, then one clean run (17.7 fps, RAM 22.2 GB). Installed, the ported build's RAM matches plain .30.03, so the earlier saving didn't hold. The crashes hit both builds and survive a restart.
- Rolled back to plain .30.03 (exe and cache). The ported build is kept as `victory-ported.exe` with `cache-ported`.
