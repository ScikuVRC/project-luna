<p align="center"><img src="assets/logo.svg" alt="Project Luna" width="560"></p>

# Project Luna

**For educational purposes only.**

**Aim: a steady 30 fps, native.** No DLSS, no frame generation: the game's own resolution, rendered and presented as it is.

Project Luna is a personal learning project about performance: how a translation layer that runs a console title's own code on a Windows PC spends its CPU and GPU time, and what it takes to reach that 30 fps.

- **Legally owned copy.** All testing is done with a legal dump of a game the author owns, made from their own copy.
- **No piracy.** Under no circumstances do we accept piracy. Nothing here helps anyone obtain, share or run a game they do not own, and requests of that kind will be ignored.
- **No game files.** This repository holds no game files of any kind: no game executables, no assets, no shader dumps, no saves, no screenshots. It holds notes, measurements, scripts and source patches only.
- **Builds.** Our own builds of the translation layer (not the game) are on the [Releases](https://github.com/ScikuVRC/project-luna/releases) page, with their complete corresponding source (GPL-3.0).
- **Current build status: Experimental (`v2026.12.08-experimental`).** The latest `znver3` + User-PGO Experimental build (`73A6D40FE95EED69`) adds bit-exact DXIL `CALLS=512` optimization, lock-free write-watch epoch fast-paths (`-2.3 to -2.9 ms` refreshes), the **Lunar Midnight Glass UI Suite** (Slim Pro F3 Telemetry HUD, 3-bar In-Game CompileBar, Pre-Launch Shader/Pipeline Splash), **Zero-Visual-Loss Memory & Stability Pack** (NVIDIA `DXCache` working-set trim `-9.85 GB` committed RAM / `-3.69 GB` Shared RAM, `<3 GB` free-RAM trim, never-drop GPU culling/depth-pyramid PSOs), and the **Texture Flicker & Mip-Upgrade Fix** (`REMAP_LIMIT` `262,144`, `same_ends` unmapped-head tail preservation, 8-frame partial-mip re-check cap, `VICTORY_SLOT_EVICT=0`), with 100% authentic native shaders. Keep a known-good stable fallback binary when testing.

## Using it

You are welcome to use this work: download `luna.exe` from [Releases](https://github.com/ScikuVRC/project-luna/releases), build the patches yourself, run the scripts, or try the settings. You need your own legally owned copy of the game, dumped from your own console. Release notes describe how to get started.

**Use it at your own risk. We are not responsible** for anything that happens from using this work or any build made from it: crashes, lost or damaged saves, hardware problems, account or platform action, or anything else. It is provided as is, with no warranty of any kind (GPL-3.0, sections 15 and 16). Back up your saves first.

## Progress

<p align="center"><img src="assets/all-runs.svg" alt="Project Luna — All Recorded Runs (log scale)" width="100%"></p>

## Where to start

| File | Contents |
| --- | --- |
| **[findings.md](findings.md)** | What has been learned, in short: where the frame time goes, what helped, what did not, and why. Start here. |
| **[GPU-optimization.md](GPU-optimization.md)** | Verified GPU, DXIL shader, HW RT, and VRAM optimizations (18.0 → 31.1 fps native 1440p HW RT). |
| **[CPU-optimization.md](CPU-optimization.md)** | Verified CPU, `MEM_RESET` RAM reclamation (8.02 GB), write-watch, and texture-streaming optimizations. |
| **[what-not-to-do.md](what-not-to-do.md)** | Proven regressions, stutters, visual bugs, and crashes — with measured numbers so nobody repeats them. |
| **[progress.md](progress.md)** | The full log: every round of work, with measurements, in order (newest first). |
| `data/results.csv` | Every benchmark run, one line each. |
| `patches/` | Source changes that were built and measured. `patches/experiments/` holds the ones that gave no gain, kept for the record. |
| `scripts/` | The unattended benchmark (`run-test.ps1`) and profiling capture scripts. |
| `tools/` | Python helpers used for the analysis. |
| `settings/victory-settings.txt` | The settings file used for the current test runs. |

## Test machine

Ryzen 7 5800X3D (8 cores / 16 threads), RTX 5080, 32 GB RAM, Windows 11 Pro.

## How runs are measured

- One walk route of 140 s from the same save, started by the benchmark script, with no one at the controls.
- Frame pacing is recorded by PresentMon from outside the process, as well as by the layer's own frame log.
- Tests are native: DLSS off, frame generation off, ray tracing off, unless a section says otherwise.
- Identical runs vary by about 1 fps, so smaller differences are treated as noise.

## Credits & Licence

Project Luna builds on open-source GPL-3.0 work by the broader community. All patches and builds remain under the GNU General Public License v3.0.

Thanks and credit to the authors and contributors of:

- **VIctory** and **VIctory-NVIDIA**
- **Darner** ([tyr0nsur/Darner](https://github.com/tyr0nsur/Darner))
- **Leila** ([tshadofr/Leila](https://github.com/tshadofr/Leila))
- **VIctory-xmem**
- **ReVIctory** & **SandBar**
- **victory-xiaohu** ([larpxiaohu/victory-xiaohu](https://github.com/larpxiaohu/victory-xiaohu))
- **victory-bogdy** ([ByBogdy/victory-bogdy](https://github.com/ByBogdy/victory-bogdy))
- **VIvidia**
