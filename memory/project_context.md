# Project Context

## What this is
A working fork of **Ardour** (open-source DAW, GPLv2+, https://ardour.org), tracked from upstream `master`. Version at fork point: `9.10-53-gb0c22d35f3` (`git describe`, 2026-11-24).

## Vision
A self-built Ardour that is installable as a normal macOS `.dmg`, runs natively on Apple Silicon, and is tuned for the M4 generation: lower CPU/energy per track, lower memory footprint, and a fast, responsive UI, while staying close enough to upstream to keep merging it.

## Objectives (in order)
1. **Reproducible local build + DMG** (macOS arm64) from this tree using Homebrew dependencies. *Status: in progress, see todo.md M1.*
2. **Apple Silicon optimization**: profile first (Instruments / `powermetrics`), then target DSP hot paths (Accelerate/vDSP, NEON in `libs/ardour` mix/peak functions), P-core/E-core thread placement (QoS for the process threads vs Butler/GUI), and reduce idle CPU in the GUI.
3. **Resource efficiency**: smaller bundle, lower RSS at idle and with large sessions, fewer redundant redraws.
4. Keep upstream merges cheap.

## Deliverables
- `output/Ardour-<version>-arm64.dmg`: installable bundle (gitignored).
- Patches in-tree with clear commit messages; packaging fixes in `tools/osx_packaging/osx_build`.
- Benchmarks and profiling notes recorded in `memory/handover_session.md` and `memory/test.md` baselines.

## Target users
Musicians, producers, and audio engineers on Apple Silicon Macs; the maintainer as first user.

## Constraints
- C++17, waf build system, vendored GTK2 fork (`libs/tk/ytk` etc.); no toolkit rewrite.
- Realtime safety must never regress.
- Unsigned (ad-hoc signed) builds for local use; Developer ID signing + notarization only via `APPLE_DEVELOPER_ID_FOR_APPLICATION` env when distributing.
- GPL: any distributed binary must ship with source availability.

## Success metrics
- DMG installs by drag-to-Applications and launches on a clean user account on M-series.
- Create session → record/import audio → play → export works end-to-end.
- Optimization phase: measured improvement vs the recorded baseline (DSP load %, idle CPU %, RSS MB, launch time s) with no regression elsewhere.

## Evaluation criteria
Every change: builds clean, tests pass, affected workflow exercised, performance within thresholds in `test.md`, memory files updated.
