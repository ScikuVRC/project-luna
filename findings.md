# Findings

The short version of [progress.md](progress.md). Numbers are from the test machine (Ryzen 7 5800X3D, RTX 5080, 32 GB) on the 140 s walk route, unless a line says otherwise.

## Where things stand (2026-12-04)

| Profile | fps | Median | Min / Max | Submit thread | GPU busy |
| --- | --- | --- | --- | --- | --- |
| Series S, native (heavier save, 2026-12-03) | 23.8 | 43.5 ms | — | ~34 ms | 24.4 ms |
| **Series S, native (`Luna.exe` `v2026.12.04.05`, `PGO + v3 + mem_hook`)** | **31.0** (**54.6% ≤ 33.4 ms**) | **31.5 ms** (31.7 fps) | **94.5 ms longest** | **27.4 ms** (`thin 123.2 ms`) | **~24.4 ms** |
| Series X 1440p, native (same save, baseline) | 21.7 | 21.9 fps | 11.4 / 27.3 | 39.6 ms | 36.6 ms |
| **Series X 1440p, native (`Luna.exe` 2026-12-04)** | **24.4** | **24.4 fps** | **17.3 / 29.7** | **34.1 ms** | **34.0 ms** |

- On the lighter save (outdoors, boat), Series S native reached 32.5-33.2 fps, with 77-87% of seconds at 30 or more. The heavier save starts indoors and costs about 8 fps.
- **2026-12-04 breakthrough (+2.66 fps / +12.3% on Series X 1440p native):** combining per-recording `HostHeap::keep_ref` deduplication (`VICTORY_KEEP_PER_LIST=1`, cutting list-threads CPU by ~8.6–13.3 ms/frame) with Darner's title thread priority cap (`VICTORY_TITLE_PRIORITY_MAX=0`, stopping spinning `HIGHEST` job threads from preempting `victory-submit`) lifted average FPS from **21.7 → 24.4**, min FPS from **11.4–13.4 → 17.3**, and cut submit time from **39.6 → 34.1 ms**.
- **Auto-Tune is now built into `Luna.exe`:** detects CPU threads, physical RAM, and DXGI GPU VRAM at startup so 8 GB, 12 GB, and 16+ GB cards get the right defaults automatically (`VICTORY_AUTO_TUNE=0` disables it).
- **The CPU is still the primary limit**, though on Series X 1440p the GPU (~34 ms) sits right beside it.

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

1. Find why copies sometimes run at half speed for a whole run (PCIe link, then where the driver puts upload memory).
2. The refresh cost on the submitting thread: fewer checks of memory that has not changed.
3. The per-draw buffer lookup and descriptor work.
