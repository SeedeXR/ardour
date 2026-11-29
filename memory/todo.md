# Roadmap & Tracker

Conventions: `- [x]` done · `- [ ]` open · ~~struck~~ = requirement changed, followed by the replacement task and *why*.

## M1: Working installable DMG (macOS arm64)
- [x] Install Homebrew build deps (glibmm@2.66, cairomm@1.14, pangomm@2.46, libsigc++@2, liblo, taglib, vamp-plugin-sdk, rubberband, libsamplerate, fftw, lilv, aubio, libusb, libxml2)
- [x] Configure waf for arm64 + CoreAudio/Dummy backends against Homebrew
- [x] Fix ydk/ytk build with newer glib (`DISABLE_VISIBILITY` on darwin)
- [x] Fix transitive-header build failures (lua shadowing, console1 `glibmm-2.4/` includes)
- [x] Full build of all targets (1874/1874, ~5 min)
- [x] Package `.app` + DMG via `tools/osx_packaging/osx_build` → `output/Ardour-9.10.53-arm64.dmg` (90.5 MB, app 288 MB)
- [x] Bundle `@rpath` Homebrew deps (libbrotlicommon was missing → launch failure)
- [x] Make `osx_build --noharvid` actually skip harvid/xjadeo downloads
- [x] Ad-hoc sign the bundle when no Developer ID is set (arm64 requirement)
- [x] Smoke test (automated): codesign verify, every dep resolves in-bundle, launches from DMG, 0 libs from /opt/homebrew, idle 0.1% CPU / 175 MB RSS at startup dialog
- [ ] **(user)** Manual smoke test: drag to Applications, new session, record/play, save, reopen. Automated equivalent passes (smoke.lua on the packaged app, also without Homebrew)
- [x] `output/` and `graphify-out/` gitignored
- [x] Knowledge graph (`graphify-out/`) + `.graphifyignore`
- [x] `memory/` project files

## M1.1: Audio engine start (user report 2026-11-24)
- [x] CoreAudio: offer 16/32 kHz (BT headset mics), real error states, readable error log
- [x] Engine dialog shows the actual reason; calibrate dialog too
- [x] Insensitive text contrast (latency tab grey on grey)
- [x] Headless smoke test (Dummy): engine, session, record, playback, save, export
- [ ] **(user)** Retest with the DJI mic plugged in → oraimo out @48 kHz (not connected during the session)
- [ ] **(user)** Visually confirm new dialog text + contrast in the GUI (built and bundled; no screenshots of the user's screen)

## M2: Baseline & profiling
- [x] Record baselines in `test.md`: headless engine/session/track timings, process CPU @32 tracks ± 32 compressors, peak RSS (`tools/macos/bench.lua`). GUI launch + GUI idle with a session open still need a GUI run → see M2 GUI item
- [x] Enable and run cppunit suites (`--test`): 6 suites, 165 tests green (`tools/macos/ci.sh unit`)
- [x] Profile 32-track playback (`sample`, headless Dummy, 2026-11-29). Top self time excluding waits: memmove (Dummy sine gen) 97, dynamic_cast family ~190 (callers: Route::roll, AudioPort::cycle_start, process_output_buffers, plus graph topological_sort/direct_feeds during resort), sem_post 36, DummyAudioPort::get_buffer 21, PortManager::cycle_start 15, RWLock enter_nested 13, Graph::run_one 13, read 11, VMResampler::process 10. Biggest lever: per-cycle dynamic_casts in Route/Port (upstream code, ~3 % of a core @32 tracks)
- [x] GUI idle CPU (isolated HOME + Dummy, see test.md): empty session 4.6–5 % whole process vs 2.1 % headless → GUI ≈ 3 %; 32 tracks 23 % ≈ headless 26 % (engine processes/meters inputs while stopped). Redraw frequency not measured separately; GUI share too small to matter

## M3: Apple Silicon (M4) optimization
- [x] vDSP/NEON: macOS arm64 dispatches VecLib (`globals.cc:280`, `ARM NEON support: False`, `build_target='sequoia'`, same as upstream). Benchmarked vs Ardour's aarch64 NEON: ≤ 4 ns/call apart at 256 samples (test.md). Kept VecLib
- [x] Thread QoS: process + graph threads already get Mach time-constraint policy (`coreaudio_backend.cc:334,777`). Butler NOT lowered: it must refill disk buffers before the RT thread drains them, utility QoS on E-cores risks dropouts. Plugin scanning is a separate process
- [x] CoreAudio workgroup: already upstream (`coreaudio_backend.cc:780-827`), compiled in (MAC_OS_X_VERSION_MAX_ALLOWED=110000). Verified at runtime on MacBook Pro mic/speakers: no join/RT warnings. Failures were DEBUG_TRACE only (compiled out in release) → now PBD::warning
- [x] GUI idle wakeups: measured GUI share ≈ 3 % of a core with a session open; nothing worth changing (YAGNI). The 32-track idle cost is engine-side input processing (upstream behaviour)
- [x] Bundle size: app 288 MB / DMG 90.5 MB. Biggest: media clips 68 MB, gmsynth.lv2 34 MB + Harrison.lv2 24 MB, locale 29 MB, patchfiles 23 MB (all features, kept). Fixed: locale bundled every Homebrew package's catalogs (wget, rpm, hunspell, postgres pltcl…) → `osx_build` copies only glib20 from the stack: locale 29 → 9 MB, DMG 90.5 → 84.1 MB

## M4: Resource efficiency
- [x] Waveview/peak caches: already bounded upstream (single WaveViewCache, `waveform-cache-size` default 100 MB, evicts when `full()`, `wave_view_private.cc:119`); peaks are read from peak files on demand. RSS measured: GUI 32-track session 644 MB, headless bench 360–405 MB (test.md)
- [x] Plugins: startup uses the scan cache only (`discover-plugins-on-start` default false, `startup_fsm.cc:410`); plugin editor windows are created on first open (`ProcessorBox::get_editor_window`, `processor_box.cc:4035`). Nothing to change
- [x] CI: `.github/workflows/macos.yml` (build, unit, smoke, package, smoke the DMG, upload DMG + logs). Runs on the fork SeedeXR/ardour (remote `seedexr`)

## Backlog / research
- [x] pbd `RWLockTest::run_thread_sequence_test` excluded on macOS: libc++ `std::shared_mutex` is writer-preferring. Same in upstream's official macOS builds (also libc++), so not fork-specific; same-thread recursion is handled by PBD::RWLock's per-thread count
- [x] `PBD::RWLock::shared_recursive_mutex::_count` data race fixed (guarded by `_count_lock`). Repro: TSan 12 races + SEGV; plain build hung. Regression: `RWLockTest::concurrent_readers_test`. Upstream report still to do (see upstreaming item)
- [x] `osx_build` ad-hoc signing order: helpers first, then main executable; failures now abort (was `find -exec`, exit status ignored)
- [x] `osx_build` bundled-media chmod now uses `${PRODUCT_PKG_DIR}/${MediaClips}`
- ~~Upstream to Ardour~~ — *user decision 2026-11-29: nothing goes upstream; all work stays in the fork SeedeXR/ardour.*
- ~~Optional deps currently off: decide~~ — *user decision 2026-11-29: enable all* → M5 below
- ~~Developer ID signing + notarization~~ — *user decision 2026-11-29: no Apple Developer ID; ad-hoc signing stays (first open: right-click → Open).*
- [x] Minimum macOS: Homebrew dylibs are built for the host macOS (minos 26–27.2), not the bundle's 11.0 → `osx_build` now writes `LSMinimumSystemVersion` = newest bundled `minos` (27.2 today) so older macOS refuses cleanly instead of dyld aborting. Supporting older macOS would need deps built with `MACOSX_DEPLOYMENT_TARGET` (own stack, not Homebrew bottles)
- [x] `osx_build`: skip unmatched `share/us2400/*.device` glob
- [x] Bundle runs without Homebrew: `sandbox-exec` denying `/opt/homebrew` → GUI binary `--version` (all dylibs load) + full smoke pass; negative control (build tree) aborts `Library not loaded`. In CI

## M5: Optional features + device hot-plug (user request 2026-11-29)
- [x] WebSockets control surface: Homebrew `libwebsockets` 5.1, auto-detected by `libs/surfaces/wscript:63`; smoke checks the surface is listed
- [x] JACK backend: Homebrew `jack` 1.9.22 headers, `--with-backends=coreaudio,dummy,jack`, weak-linked (`*** WEAK-JACK: using Homebrew` at runtime; works when the user installs JACK, not bundled); smoke checks the backend is listed
- [x] LRDF: liblrdf 0.6.1 (sha256 d579417c…) built static into `build-deps/prefix` by `ci.sh deps`; `lrdf.pc` rewritten so raptor2 is on the link line; runtime `add_lrdf_data` seen in the GUI log
- [x] Tests: `ci.sh configure` fails unless lrdf/libwebsockets/jack are found (they are `mandatory=False` upstream); smoke.lua checks JACK backend + WebSockets surface
- [x] Audio device hot-plug: GUI thread diffs `AudioEngine::device_names()` snapshots on every `DeviceListChanged` (`ARDOUR_UI::audio_device_list_changed`; not on the device-list thread: backend enumeration is not thread-safe). Logs to the Log window + stderr trace `ARDOUR_UI: audio device connected/disconnected: X`; prompt "Use it" / "Use as input/output/both" (re-entrancy guarded, re-checks recording/engine/device after the modal) → `EngineControl::switch_device` (stop, select, start; restores the previous devices and restarts on any failure; refuses when the engine is not under Ardour's control, e.g. JACK). Tests: `DeviceHotplugTest::test_diff` + `test_coreaudio_hotplug` (real aggregate wrapping the default output; SKIPPED with a message on machines without audio devices, e.g. CI). Not exercised: clicking a "Use…" button
- [ ] **(user)** Plug in the DJI receiver while Ardour runs → prompt → "Use as input" → engine restarts on the DJI mic
- Note (accepted limit): devices are identified by name (as everywhere in Ardour): a second, identically named device is not reported as new
- [x] Pre-existing upstream race fixed: `CoreAudioPCM::discover()` builds the device table (ids/ins/outs/count + 4 name maps) locally and swaps it under `_device_map_lock`; readers use `device_at()`; `pcm_start` bounds check moved under `_discovery_lock`; `delete []`; a device change during another scan is rescanned (`_rediscover_pending` consumed by discover() and pcm_start())

