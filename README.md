<p align="center"><img src="assets/logo.svg" alt="Project Luna" width="560"></p>

# Project Luna

**For educational purposes only.**

**Aim: a steady 30 fps, native.** No DLSS, no frame generation: the game's own resolution, rendered and presented as it is, with the game's own shaders.

Project Luna is a personal learning project about performance: how a translation layer that runs a console title's own code on a Windows PC spends its CPU and GPU time, and what it takes to reach that 30 fps.

- **Legally owned copy.** All testing is done with a legal dump of a game the author owns, made from their own copy.
- **No piracy.** Under no circumstances do we accept piracy. Nothing here helps anyone obtain, share or run a game they do not own, and requests of that kind will be ignored.
- **No game files.** This repository holds no game files of any kind: no game executables, no assets, no shader dumps, no saves, no screenshots. It holds notes, measurements, scripts and source patches only.
- **Latest build:** [`v2026.12.08.2`](https://github.com/ScikuVRC/project-luna/releases/latest), with its complete source attached (GPL-3.0).

## Quick start (prebuilt)

1. Download `luna.exe` from the [latest release](https://github.com/ScikuVRC/project-luna/releases/latest).
2. Put it in your own game dump folder, next to `game_scarlett_master.exe`.
3. Double-click `luna.exe`. On NVIDIA cards Windows asks once for administrator rights, to set the driver's shader heap; say yes.

The first start builds the shader cache and takes a while. Later starts are quick.

## Build it yourself

You need Windows 10 or 11 (64-bit) and about 10 GB of free disk space.

1. **Install the C++ build tools.** Get [Visual Studio Build Tools](https://visualstudio.microsoft.com/visual-cpp-build-tools/) and tick **Desktop development with C++** in the installer.
2. **Install Rust.** Get `rustup-init.exe` from [rustup.rs](https://rustup.rs) and accept the defaults. The exact Rust version the source needs is installed automatically on the first build.
3. **Get the source.** Download `luna-source.zip` from the [latest release](https://github.com/ScikuVRC/project-luna/releases/latest) and unzip it into a folder of its own, outside your game folder.
4. **Build.** Open PowerShell in that folder and run:

   ```powershell
   cargo build --release --locked -p victory
   ```

   The first build takes 10 to 30 minutes.
5. **Use it.** The result is `target\release\victory.exe`. Rename it to `luna.exe` if you like, and use it as in the quick start.

The vendor SDKs (DLSS, FSR, the D3D12 Agility SDK) are not part of the source and are not needed to build.

The files in `patches/` show what each round of work changed. They are for reading. The source in the release already has them all.

## Fork it, change it, take it anywhere

This is free software under the [GNU GPL v3.0](https://www.gnu.org/licenses/gpl-3.0.html). **You are free to fork this project and move it in whatever direction you see fit**: change it, rebuild it, rename it, publish your own builds. The licence asks only that you keep the GPL licence and the credit notices in the source, and that anyone you give a build to can get its source too.

## Read the studies

Every study, measurement and note in this repository is free to read, share and quote: the findings, the full progress log, the optimisation guides, the list of what did not work, the raw benchmark results. They are here so nobody has to measure the same thing twice.

| File | Contents |
| --- | --- |
| **[findings.md](findings.md)** | What has been learned, in short: where the frame time goes, what helped, what did not, and why. Start here. |
| **[GPU-optimization.md](GPU-optimization.md)** | Verified GPU, DXIL shader, hardware ray tracing and VRAM work. |
| **[CPU-optimization.md](CPU-optimization.md)** | Verified CPU, memory, write-watch and texture-streaming work. |
| **[what-not-to-do.md](what-not-to-do.md)** | What made things slower, stutter, look wrong or crash, with numbers, so nobody repeats it. |
| **[progress.md](progress.md)** | The full log: every round of work, with measurements, newest first. |
| `data/results.csv` | Every benchmark run, one line each. |
| `patches/` | Source changes that were built and measured. `patches/experiments/` holds the ones that gave no gain. |
| `scripts/` | The unattended benchmark (`run-test.ps1`) and profiling capture scripts. |
| `tools/` | Python helpers used for the analysis. |
| `settings/victory-settings.txt` | The settings file used for the test runs. |

## Progress

<p align="center"><img src="assets/all-runs.svg" alt="Project Luna — All Recorded Runs (log scale)" width="100%"></p>

## Test machine and method

Ryzen 7 5800X3D (8 cores / 16 threads), RTX 5080, 32 GB RAM, Windows 11 Pro.

- The same save and route every time, started by a script, with no one at the controls.
- Frame pacing is recorded by PresentMon from outside the process, and by the layer's own frame log.
- Native: DLSS off, frame generation off. Each section says whether ray tracing was on.
- Identical runs vary by about 1 fps, so smaller differences are treated as noise.

## Use at your own risk

**We are not responsible** for anything that happens from using this work or any build made from it: crashes, lost or damaged saves, hardware problems, account or platform action, or anything else. It is provided as is, with no warranty of any kind (GPL-3.0, sections 15 and 16). Back up your saves first.

## Credits & Licence

Project Luna builds on open-source GPL-3.0 work by the broader community. All patches and builds remain under the GNU General Public License v3.0.

Thanks and credit to the authors and contributors of:

- **VIctory** and **VIctory-NVIDIA**
- **Darner** ([tyr0nsur/Darner](https://github.com/tyr0nsur/Darner))
- **Leila** ([tshadofr/Leila](https://github.com/tshadofr/Leila))
- **VIctory-xmem**
- **ReVIctory** & **SandBar**
- **victory-bogdy** ([ByBogdy/victory-bogdy](https://github.com/ByBogdy/victory-bogdy))
- **VIvidia**
