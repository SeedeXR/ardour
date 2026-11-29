# Testing & Verification

An implementation is **incomplete** until every applicable test passes and performance stays within thresholds. "It compiles" is not verification.

## Zero-hallucination rule for tests
- Report real command output only. A skipped or failing test is reported as such.
- No test may assert on behaviour that was not actually observed in the code. No mocks of code paths that do not exist.

## Test levels (apply all that fit)
| Level | Tooling in this repo | When |
|---|---|---|
| Unit | cppunit suites in `libs/{ardour,pbd,temporal,evoral,audiographer,…}/test` (62 files in `libs/ardour/test`). `python3 ./waf configure --test … && python3 ./waf build && python3 ./waf test` | every engine/foundation change |
| Integration | Dummy backend + `luasession` scripts: create session, add tracks, import, play, export | engine flows, I/O, plugins |
| Regression | a repro test/script written before the fix, kept forever | every bug fix |
| Smoke | launch packaged app, new session, 1 audio + 1 MIDI track, play 10 s, save, quit, reopen | every DMG |
| End-to-end | record → edit → mix (plugin, automation) → export WAV; compare exported file | releases, transport/export changes |
| Performance | DSP load, idle CPU, RSS, launch time vs baseline (below) | any hot-path or GUI change |

## Current status (2026-11-29)
| Gate | Command | Result |
|---|---|---|
| Unit (cppunit) | `tools/macos/ci.sh unit` | 6 suites / 166 tests OK (pbd 42 incl. `concurrent_readers_test` regression, temporal 37, evoral 17, midi++2 3, audiographer 45, ardour 22). Excluded on macOS: `RWLockTest::run_thread_sequence_test` (see todo backlog). Needs `TMPDIR` without symlinks (script handles it) |
| Smoke/integration | `tools/macos/smoke.sh [App]` | 17 checks OK: engine start, session create, track + auto-connect, arm, record 2 s (peak 0.126), playback, save, export WAV. Stable 5/5 runs |
| Regression (CoreAudio) | headless device matrix (see instruction.md) | in/out pairs incl. BT headset @16 kHz start; failures report the real cause |
| CI | `.github/workflows/macos.yml` | green on SeedeXR/ardour (run 46239102297, 2026-11-29) |
| Performance | `SMOKE_SCRIPT=bench.lua /usr/bin/time -l tools/macos/smoke.sh [App]` | prints `BENCH <metric> <value>`; baselines below |

## Incremental validation
After every change: rebuild the touched libs, run their unit tests, exercise the affected UI flow in `gtk2_ardour/ardev`. Do not batch 10 changes before the first test.

## Resource profiling (mandatory for perf work)
- **CPU:** Instruments Time Profiler; `sample <pid> 5`; Ardour's own DSP load meter.
- **GPU/Energy:** Instruments Energy Log / `sudo powermetrics --samplers cpu_power,gpu_power -i 1000`.
- **Memory:** Instruments Allocations/Leaks; `footprint <pid>`; `vmmap --summary`.
- **Disk:** `fs_usage -w -f filesys <pid>` during playback/record.
- **Network:** only for surfaces (OSC/WebSockets/MCP HTTP): `nettop -p <pid>`.

## Baselines & thresholds
Record the first baseline on the reference machine (M-series, note model and macOS version) in this table, then treat >5 % regression as a failure.

Reference machine: Apple M4, 16 GB, macOS 27.2.1. Build: `--optimize`, VecLib DSP. Recorded 2026-11-29 (2 runs, values agree within 1 pt).

| Metric | Scenario | Baseline | Threshold |
|---|---|---|---|
| Engine start (headless) | Dummy, 48 kHz / 256 | 0.055 s | ≤ +5 % |
| Session create (headless) | empty session, luasession | 1.03 s | ≤ +5 % |
| Add 32 mono tracks | luasession | 0.05–0.08 s | ≤ +5 % |
| Process CPU, playback | 32 tracks (5 s recorded regions), 48 kHz / 256, Dummy | 24 % of one core | ≤ +5 % |
| Process CPU, playback | same + 32 × ACE Compressor | 30 % of one core | ≤ +5 % |
| Peak RSS (headless) | whole bench run (32 tracks + 32 plugins) | 360–405 MB | ≤ +5 % |
| Idle CPU / RSS (GUI) | packaged app at the startup dialog | 0.1 % / 175 MB | ≤ +5 % |
| Launch to session-ready (GUI) | empty / 32-track session, warm cache, build tree (`instant.xml` written) | 1.4–1.5 s | ≤ +5 % |
| Idle CPU (GUI, whole process) | empty session open, transport stopped, Dummy | 4.6–5.1 % (headless engine alone 2.1 %) | ≤ +5 % |
| Idle CPU (GUI, whole process) | 32-track session open, stopped, Dummy sine inputs | 23 % (headless engine alone 26 %: inputs are processed + metered while stopped) | ≤ +5 % |
| RSS (GUI) | empty / 32-track session | 260–280 MB / 644 MB | ≤ +5 % |
| xruns | 10 min playback, CoreAudio | _needs real hardware run_ (Dummy has no RT priority: ~5–11 xruns per bench run, indicative only) | 0 |

Measurement notes:
- GUI runs use an isolated profile, never the user's: `HOME=<scratch>` with a copy of `~/Library/Preferences/Ardour9/{config,ui_config,instant.xml,.a9}` (`.a9` = been-here-before marker, else the new-user wizard), engine state rewritten to `None (Dummy)`, `ARDOUR_TRY_AUTOSTART_ENGINE=1`, open the `.ardour` file (a directory must contain `<dirname>.ardour`). `top -stats idlew` is a saturating counter: not usable.
- `AudioEngine:get_dsp_load()` is peak-hold with ~5 s decay (`libs/ardour/ardour/dsp_load_calculator.h:84-88`): a single locate/record spike dominates for 10–15 s, and on the non-RT Dummy backend it is noisy. Use process CPU (`os.clock()` delta / wall time, all threads) as the baseline; the meter values are printed for reference only.
- DSP kernels (ns per call, 256 samples, idle M4): compute_peak default 402 / VecLib 9 / NEON 8; find_peaks 118 / 13 / 12; apply_gain 10 / 13 / 10; mix_with_gain 12 / 13 / 11. VecLib (what macOS builds dispatch, same as upstream) vs Ardour's aarch64 NEON: ≤ 4 ns per call apart, < 0.001 % of a 5.3 ms cycle. Kept VecLib (no fork divergence for a non-measurable gain).

Development-stack memory budget: keep the running app plus build tooling within the machine's comfortable working set; prefer lazy loading (plugin scan cache, on-demand waveviews), bounded caches, and avoiding duplicate dependencies.

## What every test pass must also check
API/ABI contracts of public headers; edge cases (0-length regions, sample-rate changes, session at max length); failure recovery (missing files, plugin crash in scanner); concurrency (RT vs GUI vs Butler); security assumptions of network surfaces; the user workflow the change affects.
