<p align="center"><img src="assets/logo.svg" alt="Project Luna" width="560"></p>

# Project Luna

**For educational purposes only.**

**Aim: a steady 30 fps, native.** No DLSS, no frame generation: the game's own resolution, rendered and presented as it is.

Project Luna is a personal learning project about performance: how a translation layer that runs a console title's own code on a Windows PC spends its CPU and GPU time, and what it takes to reach that 30 fps.

- **Legally owned copy.** All testing is done with a legal dump of a game the author owns, made from their own copy.
- **No piracy.** Under no circumstances do we accept piracy. Nothing here helps anyone obtain, share or run a game they do not own, and requests of that kind will be ignored.
- **No game files.** This repository holds no game files of any kind: no game executables, no assets, no shader dumps, no saves, no screenshots. It holds notes, measurements, scripts and source patches only.
- **Builds.** Our own builds of the translation layer (not the game) are on the [Releases](https://github.com/ScikuVRC/project-luna/releases) page, with their complete source (GPL-3.0).

The work builds on open-source GPL-3.0 software, and the patches here are under the same licence. Credit to the original authors is kept in the notes and patches.

## Using it

You are welcome to use this work: download a build from [Releases](https://github.com/ScikuVRC/project-luna/releases) (`Luna.exe`, or `Luna-16GB.exe`, which holds the game's RAM to 16 GB), build the patches yourself, run the scripts, try the settings. You need your own legally owned copy of the game, dumped from your own console. The release notes say how to start.

**Use it at your own risk. We are not responsible** for anything that happens from using this work or any build made from it: crashes, lost or damaged saves, hardware problems, account or platform action, or anything else. It is provided as is, with no warranty of any kind (GPL-3.0, sections 15 and 16). Back up your saves first.

## Progress

<p align="center"><img src="assets/all-runs.svg" alt="Project Luna — All Recorded Runs (log scale)" width="100%"></p>

## Where to start

| File | Contents |
| --- | --- |
| **[findings.md](findings.md)** | What has been learned, in short: where the frame time goes, what helped, what did not, and why. Start here. |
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
