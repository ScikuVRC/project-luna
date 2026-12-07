# CPU, Memory & Streaming Optimization Guide

Measured CPU, RAM reclamation, write-watch, and texture-streaming optimizations in Project Luna. All numbers are from the reference rig (**Ryzen 7 5800X3D 8c/16t `znver3`, RTX 5080 16 GB, 32 GB RAM, Windows 11 Pro**).

For GPU, DXIL shader, and VRAM work see [GPU-optimization.md](GPU-optimization.md). For ideas that regressed FPS, caused stutters, or crashed see [what-not-to-do.md](what-not-to-do.md).

---

## 1. Where CPU Time Goes

In a native x86-64 console translation layer, the title's own game code runs directly on the CPU. The translation layer's CPU budget is dominated by **one bottleneck thread (`victory-submit`)** and **memory management**:

1. **Buffer refresh checks (`shadow.rs` / `watch.rs`):** `8,500–11,000` refreshes per frame, of which **~85–90% find nothing new**. The cost is not copying bytes — it is querying Windows write watches (`GetWriteWatch`), re-protecting 64 KiB guard blocks (`~450–600`/frame at `~21 µs` each), and per-refresh bookkeeping.
2. **Duplicate CPU RAM & Windows paging:** Xbox Series X|S has unified memory; PC has separate RAM and VRAM. After uploading BCn textures to VRAM, the title's CPU-side copy stays resident in RAM. On a 32 GB PC, RAM fills up and Windows starts paging hot structures to SSD, causing `49–73 ms` CPU refresh stutters.
3. **Bindless texture unchanged-checking (`texture.rs`):** Without block-level write tracking, `texture::unchanged()` performed full-texture CPU reads + BLAKE3 hashing on `~24,300` unchanged textures every 5 seconds (`~718 ms / 5 s`, `38%` of the texture pass), starving new texture uploads and causing texture pop-in while driving.
4. **Thread scheduling:** Spinning `THREAD_PRIORITY_HIGHEST` title job threads preempting `victory-submit` and command-list recording workers.

---

## 2. Verified CPU & Memory Wins

### 2.1 `MEM_RESET` CPU BCn Mip Reclamation (`VICTORY_DISCARD_UPLOADED_MIPS`, `xmem.rs`)
- **Impact:** Reclaimed **`8,215 MiB` (`8.02 GB`)** of duplicate CPU RAM across `15,889` uploaded textures during a 6.5-minute open-world drive (`10,300+` frames, **0 crashes, 0 errors**).
- **Result on 32 GB PC:** Working set stayed at `18.4 GB` with **`3.7 GB` FREE physical RAM** after 6.5 minutes of streaming. Eliminated SSD paging stutters and dropped CPU prep (`victory-submit`) from `49.6 ms` → **`18.2–23.4 ms`** (`refreshes: 9.9–11.2 ms`).
- **Critical implementation rule:** Use **`VirtualAlloc(..., MEM_RESET, PAGE_READWRITE)` ONLY** on interior 64 KiB-aligned pages of uploaded BCn textures. **NEVER use `DiscardVirtualMemory`** — `DiscardVirtualMemory` zeroes physical pages immediately, breaking post-upload validation and crashing the title at 23 s (see [what-not-to-do.md](what-not-to-do.md)). `MEM_RESET` leaves pages readable in RAM unless Windows actually needs the physical page under memory pressure.

### 2.2 Title Thread Priority Cap + Per-Recording `HostHeap::keep_ref` Dedup
- **Switches:** `VICTORY_TITLE_PRIORITY_MAX=0` (credit: Darner #199) + `VICTORY_KEEP_PER_LIST=1`.
- **Impact:** **`+2.66 fps` (`+12.3%`)** combined on Series X 1440p native (`21.7 → 24.4 fps` avg, min FPS **`11.4–13.4 → 17.3 fps`**, submit time `39.6 → 34.1 ms`, list-threads CPU **`-8.6 to -13.3 ms/frame`**).
- **Why:** Prevents spinning title worker threads from preempting `victory-submit`, and deduplicates redundant `HostHeap::keep_ref` lock/refcount traffic within each command-list recording.

### 2.3 Zero-Alloc Flat-Arena `nothing_new_all` (`watch.rs`, `shadow.rs`, `host.rs`)
- **Impact:** Eliminates **`~11,000+` heap allocations and frees per frame** on `victory-submit` in the `Shadow::new_look` / `nothing_new_all` hot path.
- **How:** Replaced per-refresh `Vec<u64>` allocations with a single reusable thread-local flat `notes: Vec<u64>` arena (`nothing_new_all_flat` + `new_look_into` + `nothing_new_all_into`).

### 2.4 Batched Write-Journal Reads (`VICTORY_NEW_BATCH=1`)
- **Impact:** **`+1.1 fps`** on top of `LATE_WAIT_LISTS=512` (`23.5 → 24.6 fps`, `9.0 s` at ≥30 fps, peak `29.8 fps`, longest frame spike cut from **`191.7 → 134.9 ms`**).
- **Why:** Batches write-watch journal reads across refresh flushes instead of taking repeated per-refresh kernel transitions.

### 2.5 Texture Queue Priority Fix (`again_unloaded → fresh → rechecks`, `descriptor/host.rs`)
- **Root cause found:** `Due::ordered_with()` tried to prioritize visible textures via `sampled_lately()`, which only works when `VICTORY_SAMPLED_MARKS=1`. With `VICTORY_SAMPLED_MARKS=0` (required for hardware early-Z / `-4.1 ms` GPU), the `hot` queue was always empty, causing `17,553` old unchanged `RECHECK_FRAMES` rechecks to drain **ahead** of `6,092–12,450` brand-new waiting textures (playdough pop-in).
- **Fix (`Due::ordered_with_priority`):** When `VICTORY_SAMPLED_MARKS=0`, serve **`again_unloaded` (`FLAG_SOON`/`FLAG_MAPPED`) → `fresh` (brand-new textures) → `rechecks` (old speculative rechecks)**.
- **Measured impact (Experimental build, full `LOD=1`, HW RT ON, combined with `VICTORY_INDIRECT_MERGE=1`):**
  - **Series X 1440p `LOD=1`:** `27.64 → 29.62 fps` avg (`31.0` peak, `0` >50 ms), CPU prep `24.31 → 22.20 ms`, VRAM **`13.85 → 12.44 GB` (`-1.42 GB`)**, Shared **`3,035 → 2,459 MB`**, Committed **`29.27 → 27.40 GB` (`-1.87 GB`)**.
  - **Series S + HW RT `LOD=1`:** `32.0 → 36.0 fps` median (`37` peak, `0` >50 ms), CPU prep **`22.3 → 17.6 ms` (`-4.8 ms`)**, VRAM **`11.42 → 9.57 GB` (`-1.85 GB`)**, Committed **`23.60 → 21.99 GB` (`-1.61 GB`)**.
- *(Note: `VICTORY_TEXTURE_WRITTEN_SINCE=1` was tested and reverted because disabling `heap_recheck()` left high-res mips streamed into already-mapped memory stuck as playdough — see [what-not-to-do.md](what-not-to-do.md).)*

### 2.6 Multi-Thread Lock & Counter Wins (Experimental Build)
- **Out-of-lock placed texture creation (`resource.rs`, `VIctory-xmem` PR #355):** Moves `create_at_address` outside `PLACED_TEXTURES.lock()` behind a dedicated `MAKING` mutex so list threads looking up textures never stall behind creation.
- **128-byte cache-line-padded descriptor lock stripes (`descriptor/host.rs`, `VIctory-xmem` PR #572):** `#[repr(align(128))] struct PaddedMadeLock(Mutex<()>)` eliminates false sharing across the 512 descriptor lock stripes on large heaps.
- **`diagnostics`-gated `NAMED_WHOLE` counters (`descriptor.rs`, `VIctory-xmem` PR #505):** Removes two global atomic cache-line bounces on every constant/placed descriptor write in release builds.
- **Thread-local `CountBatch` draw/dispatch batching (`list.rs` + `list/thin.rs`, `VIctory-xmem` PR #511):** Batches ~10,000+ per-frame `DRAWS`/`DISPATCHES` atomic updates across thin-list chunks.
- **`VICTORY_INDIRECT_MERGE=1` + `VICTORY_CARD_WINDOWS_IDLE_MS=5000` + `VICTORY_RECOMP_READBACK=3`:** Merges adjacent compatible indirect executions, retires idle 4 MiB card-copy windows 3× faster, and runs lifecycle-only Heap 0/2 `MEM_RESET` with zero readback skipping.

### 2.6 4× Faster Unmapped-Texture VRAM Sweep (`resource.rs`)
- **Change:** Raised `PART` from `8,192 → 32,768` so the full ~108K texture table is swept every **~3 s** instead of ~13 s, while keeping the safe `6 s` `STREAMED_OUT_IDLE_MS` grace window intact.
- **Impact (driving A/B):**
  - Avg FPS: `21.1 → 22.7 fps` (`-5.4 ms`)
  - Min FPS floor: **`9.2 → 16.1 fps` (`+75%`)**
  - Peak FPS: **`45.5 fps`**
  - CPU prep: `28.8 → 26.5 ms`
  - VRAM: `13.62 → 13.35 GB` (`1.32 GB` headroom), Shared RAM: `4,286 → 3,880 MB`, Committed RAM: `31,237 → 30,553 MB`.

### 2.7 Threading, Scheduling & Low-Overhead Settings
| Setting | Effect |
| --- | --- |
| `VICTORY_TITLE_AFFINITY=free` | Lets Windows schedule title threads freely; `21.1 → 22.9 fps` mean (credit: lew) |
| `VICTORY_SUBMIT_CORE=1` + `VICTORY_SUBMIT_CORE_ALONE=0` | `+1–2 fps` and cuts frame-time swings from ~60% → ~30% without starving recording threads |
| `VICTORY_THIN_THREADS=5`, `VICTORY_WIDE_THREADS=2`, `VICTORY_UNDER_THREADS=8` | Balanced recording/copy concurrency on 8c/16t Ryzen 7 5800X3D |
| `VICTORY_WC_BAR=1` | Write-combined uploads (`~+1 fps`) |
| `VICTORY_PROCESS_MEMORY=0` | Disables whole-process memory walk every 5 s (removes `100+ ms` hitches) |
| `VICTORY_TEXTURE_SOFT_MB=3000` | Safe resident texture cap on 16 GB cards (`5000` overflowed Shared RAM to `7.21 GB` and caused `0x887A0007`) |
| `VICTORY_LOD_SCALE=0.5` (default on 32 GB PCs) | Keeps HW RT BLAS (`429 MB` vs `1,399 MB`) and buffer refreshes inside 32 GB RAM without SSD paging (`0.75` / `1.0` selectable in `F1` menu) |

### 2.8 Compiler & Cache Optimizations
- **Fat-LTO + User-PGO (`-C target-cpu=znver3`):** Building `victory` with `lto = "fat"` and a 7-minute gameplay PGO profile (`llvm-profdata`) noticeably tightens `victory-submit` hot loops, descriptor hashing, and write-watch dispatch.
- **Hardware-autotuned `victory warm` (`autotune.rs`, `warm.rs`):** Replaces the hardcoded `AT_ONCE=40` with dynamic worker-process and batch sizing scaled to CPU threads, RAM, and VRAM (`16 processes × 320/batch` on 5800X3D + 32 GB RAM). Caches all `76,642` unique host pipelines offline for **0 runtime compile stalls**.
- **Off-thread logging:** `victory-core/src/logging.rs` already writes text logs via a bounded `mpsc::SyncSender` on a background thread, so normal file logging does not block `victory-submit`.

---

## 3. Remaining CPU / Memory Work

1. **No-op buffer refreshes:** `victory-submit` still checks `~8,500–9,500` buffer windows per frame where ~85% copy 0 bytes. Skipping genuinely unmodified ranges without breaking aliased Heap 0/2 skinning buffers is the cleanest remaining CPU win.
2. **Stage 2 buffer-window reclamation:** Dead buffer mirror windows (`~4.0 GB` span, down from `5.0 GB`) still accumulate slowly during long sessions.
