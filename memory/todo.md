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
- [ ] Manual smoke test by user: drag to Applications, new session, record/play, save, reopen
- [x] `output/` and `graphify-out/` gitignored
- [x] Knowledge graph (`graphify-out/`) + `.graphifyignore`
- [x] `memory/` project files

## M1.1: Audio engine start (user report 2026-11-24)
- [x] CoreAudio: offer 16/32 kHz (BT headset mics), real error states, readable error log
- [x] Engine dialog shows the actual reason; calibrate dialog too
- [x] Insensitive text contrast (latency tab grey on grey)
- [x] Headless smoke test (Dummy): engine, session, record, playback, save, export
- [ ] User: retest with the DJI mic plugged in → oraimo out @48 kHz (not connected during the session)
- [ ] Visually confirm new dialog text + contrast in the GUI (built and bundled, not looked at)

## M2: Baseline & profiling
- [ ] Record baselines in `test.md` (launch time, idle CPU, DSP load @32 tracks, RSS)
- [x] Enable and run cppunit suites (`--test`): 6 suites, 165 tests green (`tools/macos/ci.sh unit`)
- [ ] Instruments Time Profiler on playback of a 32-track session; list top 10 hotspots
- [ ] Measure GUI idle CPU and redraw frequency

## M3: Apple Silicon (M4) optimization
- [ ] Verify vDSP/NEON paths for mix/gain/peak functions (`BUILD_VECLIB_OPTIMIZATIONS` is on; check what is actually dispatched on arm64)
- [ ] Thread QoS: process/graph threads on P-cores (realtime/workgroup), Butler and scanners at utility QoS
- [ ] Join the CoreAudio audio workgroup (`os_workgroup`) for graph worker threads
- [ ] Reduce GUI idle wakeups (timers, meters when transport stopped)
- [ ] Bundle size: strip unused locales/plugins; measure DMG size

## M4: Resource efficiency
- [ ] Bounded waveview/peak caches; measure RSS with large sessions
- [ ] Lazy plugin UI and scan cache review
- [x] CI: `.github/workflows/macos.yml` (build, unit, smoke, package, smoke the DMG, upload DMG + logs). Not yet run on GitHub: `origin` is upstream; needs the user's own repo

## Backlog / research
- [ ] pbd `RWLockTest::run_thread_sequence_test` excluded on macOS: libc++ `std::shared_mutex` is writer-preferring, a new reader in another thread blocks behind a waiting writer. Check whether Ardour relies on cross-thread reader preference (deadlock risk) before M3 threading work
- [ ] `PBD::RWLock::shared_recursive_mutex::_count` (`libs/pbd/pbd/rwlock.h`) is a `std::map` mutated by concurrent readers without a lock (data race, possible crash). Report/fix upstream
- [ ] `osx_build` signs `MacOS/Ardour9` before the helper scripts → harmless "code object is not signed at all" noise (final `codesign --verify --deep --strict` passes)
- [ ] Upstream bug: `osx_build` bundled-media chmod uses `${MediaClips}` without `${PRODUCT_PKG_DIR}/` prefix (harmless, permissions step skipped)
- [ ] Consider upstreaming: ydk/ytk `DISABLE_VISIBILITY`, console1 include fix, osx_build ad-hoc signing + @rpath + `--noharvid`
- [ ] Optional deps currently off: libwebsockets (WebSockets surface), JACK backend, LRDF. Decide if needed
- [ ] Developer ID signing + notarization flow for distribution
- [ ] Verify the bundle runs on a Mac *without* Homebrew (all `/opt/homebrew` dylibs must be relinked into `Contents/lib`; fontconfig is covered: `bundle_env_cocoa.cc:167` points `FONTCONFIG_FILE` at the shipped `Resources/fonts.conf`)
