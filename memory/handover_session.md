# Handover Log

Newest session first. Timestamps `YYYY-MM-DD hh:mm:ss` (local). Each session: Done · Changes · Decisions · Findings · Blockers · Next.

---

## Session 2026-11-29 · Export question, first commit + push to fork, CI on GitHub

### Done
- "Can't export": not a bug. User session had only the Master bus (no track → nothing recorded → no session range → "No timespan has been selected!"). Session had `realtime-export` on (slow, not broken). Told user: add a track, arm, record, then export with the Session timespan.
- Committed the work so far as 6 commits on `master` and pushed to the user's fork **SeedeXR/ardour** (git remote `seedexr`; `origin` stays upstream Ardour). Fork `master` was at upstream `b0c22d35f3`, push was a fast-forward.
- CI: the fork has **no tags**, so `git describe` (wscript version) fails. The workflow now fetches upstream tags when `git describe` fails.

### Loop iteration (todo burn-down, 2026-11-29 02:30–03:30)
- CI run 2 (46201138969): build + unit green, **smoke red**: Dummy backend runs ~1/6 realtime on the GitHub VM (2 s wall = 15872 samples). smoke.lua now waits on sample positions (timeouts 60/30 s) and logs `INFO dummy realtime ratio`.
- RWLock data race fixed. First fix (mutex around the map) was flagged by /code-review: made `reader_trylock()` able to block in RT. Final: per-thread depth in `thread_local std::map<RWLock const*, unsigned>` in `rwlock.cc` (reader_* now out-of-line, nested class deleted). TSan 0 warnings, 5/5 stress runs, regression test `RWLockTest::concurrent_readers_test`.
- CoreAudio: RT-policy / workgroup-join failures logged via fprintf(stderr) (PBD::warning is not thread-safe across the N process threads starting at once); "no IO workgroup" warned once per start; `AudioOutputUnitStart` failure → own state -13 "failed to start the audio device"; pcm_start no longer double-unlocks `_discovery_lock` on the -11 path; pcm_stop removes property listeners on failed starts too.
- Engine dialog: sample-rate message no longer contradicts itself (rate listed but refused → "device refused it"; in/out + Bluetooth hint only for separate devices); `!_have_control` early returns log a warning, not an error.
- osx_build: media chmod path, signing order (helpers first, failures abort), `LSMinimumSystemVersion` = newest bundled minos (27.2), locale copies only glib20 from the stack (was every Homebrew package's catalogs), @rpath deps also resolved from `$(brew --prefix)/opt/*/lib`, us2400 glob guard. ci.sh package: clear error when HEAD moved since configure.
- CI: packaged-app step also runs GUI `--version` + smoke under `sandbox-exec` denying `/opt/homebrew`.
- Measured (test.md): headless + GUI baselines, hotspots, VecLib vs NEON (kept VecLib), workgroup join verified at runtime.
- Lesson: never edit `osx_build` while a packaging run executes it (bash reads scripts incrementally) — happened twice, both runs restarted.

### User decisions (2026-11-29 ~03:25) and M5
- Enable WebSockets, JACK, LRDF (done, see todo M5). No Apple Developer ID (struck). Nothing upstream (struck): fork only.
- Device hot-plug like macOS/CapCut (done, see todo M5). Gotchas found:
  - CoreAudio discovery ignores channel-less devices (`coreaudio_pcmio.cc:579`): a test device must wrap a real one.
  - `AudioHardwareDestroyAggregateDevice` from a process other than the creator often does not take effect (returns noErr). Leaked 9 test aggregates on the user's Mac during GUI checks, all removed (probe shows only the MacBook mic/speakers). Create+destroy in one process (`agg hold`), retry until `DeviceIsAlive` is gone.
  - GUI startup blocks on "Engine I/O device has changed since you last opened this session" when the session was made with another backend: make GUI test sessions with the same backend/devices.
  - After startup, GUI log messages go to the Log window only (not stdout): the stderr trace in libardour is the scriptable signal.

### Third /code-review (full diff incl. M5): 7 important + 2 nits, all fixed
- Hot-plug diff moved from the device-list thread to the GUI thread (CoreAudio enumerate_* mutate static vectors; `_backend` swapped without lock).
- RWLock final design: per-lock `std::map<thread::id, depth>` under `_depth_lock`; `reader_trylock` only try-locks it (RT never waits); `ReaderLock` records `_owner`, release/destructor unlock for the owner (cross-thread release no longer leaves a stale depth on the acquirer). Test `cross_thread_release_test` checks both sides; it caught `~ReaderLock` still unlocking for the current thread.
- switch_device restores previous devices on failure; prompt re-checks after the modal, guards re-entrancy, skips when not in control (JACK).
- pcm_start error path releases `_discovery_lock` before `pcm_stop()` (discover() only try-locks).
- build_lrdf skip requires the patched lrdf.pc.

### Fourth /code-review: 3 important + 1 pre-existing + 3 nits, all fixed
- RWLock FINAL: per-thread `std::map<RWLock const*, std::atomic<unsigned>>` (leaked ptr, thread_local), no shared mutex; nested lock = CAS increment only while depth > 0; `ReaderLock` keeps the `std::atomic*` from acquire and releases through it from any thread. trylock fails only on writer contention. (Per-lock mutex version made RT trylock fail spuriously / unlock wait.)
- CoreAudio device maps: own `_device_map_lock`, discover() builds locally and swaps. NOT `_discovery_lock`: pcm_start holds it while `create_aggregate_device` spins the CFRunLoop, which dispatches GUI requests (EngineControl::device_list_changed → enumerate) on the same thread → self-deadlock at GUI startup. Found only by the GUI run (sample of the stuck main thread), not by unit tests.
- Hot-plug snapshot re-baselines silently on backend change; upstream typo `change_bufsize` → `change_rate` (not-in-control path); test aggregate is private (invisible to other apps, auto-removed if the test dies).
- smoke: JACK backend check needs a JACK library; `SMOKE_EXPECT_JACK=0` for the no-Homebrew sandbox run, CI checks the module file is bundled.

### Fifth /code-review: 2 important + 2 pre-existing + 3 nits
- Reverted my `change_rate` "typo fix" (broke Start with externally running JACK at another rate).
- Hot-plug prompt runs from `Glib::signal_idle` (`ARDOUR_UI::offer_audio_device`), not modal inside the request handler (its GLib source does not recurse: a modal there stalls all cross-thread GUI requests).
- CoreAudio: `_rediscover_pending` (device change during pcm_start is rescanned after unlock); `delete []` for `_device_ids`. Remaining pre-existing: `_device_ids/_device_ins/_device_outs` arrays are reallocated by discover() without readers locking (upstream race, EngineControl hits it too) → backlog.
- Snapshot re-baselined on every engine `Running`.
- GUI launches stopped after the idle-prompt change: two runs ended at the Audio/MIDI Setup window / quit quietly (likely the user closing the windows I kept opening). The idle-deferred prompt variant was not observed on screen; the modal-in-handler variant was (twice).

### Sixth /code-review: 1 important + 1 pre-existing + 3 nits
- `_rediscover_pending` now consumed by discover() itself too (lost hot-plug when two scans collide).
- Device table swap (pre-existing race) fixed, see todo.
- Hot-plug test: callback state in a shared_ptr captured by value, explicit disconnect, Dummy backend restored.
- RWLock nits (per-thread map growth, raw cross-thread unlock) documented as accepted trade-offs in rwlock.cc/rwlock.h.

### Result (2026-11-29 ~11:20)
- Pushed `d98908293e..2c6591c9c8` to SeedeXR/ardour (5 commits). CI run 46239102297: **all green** (deps incl. liblrdf build, configure feature asserts, build, unit 6 suites incl. DeviceHotplugTest — the CoreAudio test ran, the runner has a default device —, smoke, package, packaged-app smoke with and without Homebrew). Dummy realtime ratio on the runner: 0.17. Artifacts: DMG 83.8 MB + build-logs.
- Final local reviews: 7 rounds of /code-review + ponytail passes; last round reported no regressions.
- Open: user-only items in todo.md.

### Next
- User checks (todo.md): GUI smoke, DJI retest, contrast, hot-plug prompt with the real receiver.
- Push, watch CI (`gh run list -R SeedeXR/ardour`), fix anything red.
- User-only items in todo.md (manual GUI test, DJI retest, visual contrast check, Developer ID, upstreaming approval, optional deps decision).

---

## Session 2026-11-24 (2) · Audio engine won't start (DJI mic → oraimo), tests + CI

**Start:** 2026-11-24 23:40:00 · user report: "can't configure midi" when starting to record; calibrate says "failed to start or connect to audio-engine"; latency-measure results grey on grey.

### Timeline
- 23:40:00 Dialog text = `gtk2_ardour/engine_dialog.cc` "Could not configure Audio/MIDI engine with given settings." (`push_state_to_backend` returned >0; real reason only went to the Log window — upstream TODO).
- 23:41:00 `~/Library/Preferences/Ardour9/stderr.log`: `CoreaudioPCM Error: \0\0\0\0 ` (empty) + `failed to set samplerate`.
- 23:43:00 CoreAudio probe (scratch C tool): oraimo BoomPop N = two devices: mic (in, **16 kHz only**) and speaker (out, 16k|48k; 1 ch @16k while its mic is in use = Bluetooth HFP). DJI mic **not connected** during the session.
- 23:44:00 Root causes found (all in `libs/backends/coreaudio/coreaudio_pcmio.cc`):
  1. `ardourRates[]` lacked 16000/32000 → BT headset mic has zero usable rates → `set_sample_rate` fails → generic dialog error.
  2. `AudioOutputUnitStart` failure fell through to `error:` with empty message and `err==0` → NUL bytes in the log.
  3. `pcm_stop()` in the error path sets `_state=-1` → every start failure reported as "Invalid Device ID".
- 23:45:00 Latency-measure contrast: `clearlooks.rc.in` `fg[INSENSITIVE] = shade(0.7,@background)` ≈ #2b2b2b on #3d3d3d (~1.25:1).
- 23:47:00 Headless device matrix via `luasession` (old app vs new build, one process per case):
  | in → out @rate | old | new |
  |---|---|---|
  | MacBook mic → MacBook speakers @48k | OK | OK |
  | oraimo → oraimo @16k | fail (16k not offered) | **OK** |
  | MacBook mic → oraimo @48k (headset in HFP) | "Invalid Device ID" | "Sample rate is not supported" + log names devices/rates |
- 23:50:00 Smoke test `tools/macos/smoke.sh` (Dummy backend) 3/3 green against installed app.

### Changes
- `coreaudio_pcmio.cc`: +16k/32k rates; log AudioOutputUnitStart failure with OSStatus; never print NUL; error line names in/out device + rate; keep real `_state` across `pcm_stop()`; `err` initialised; set-rate failure logs device/requested/actual rate.
- `engine_dialog.{cc,h}`: `push_error()` stores the reason; start/calibrate dialogs show it; `sample_rate_error()` lists supported rates or says the devices share none (BT headset hint).
- `clearlooks.rc.in`: `fg[INSENSITIVE] = mix(0.5, @foreground, @background)` (~3.6:1).
- New `tools/macos/ci.sh` (deps/configure/build/unit/smoke/package; logs → `build-logs/`), `tools/macos/smoke.{sh,lua}`, `.github/workflows/macos.yml`. `.gitignore`: `/build-logs/`.

- 23:53:00 Reconfigured with `--test` (cppunit); unit: pbd aborted (canonical-path tests: `/var` symlink in TMPDIR → fixed in script; RWLock sequence test: libc++ writer preference → excluded on `__APPLE__` with comment). Then 6/6 suites, 165 tests OK.
- 23:56:00 Smoke on build tree 17/17 OK (2 runs).
- 23:58:00 Packaging failed: DMG temp volume "Resource busy" right after the Finder AppleScript → `osx_build` now retries detach. Ejected the user's mounted old installer DMG (same volume name).
- 00:01:00 New DMG verified: codesign strict OK, contrast fix in bundled `clearlooks.rc`, smoke OK against the mounted app, device matrix 4/4 start, 0 Homebrew refs.

### Result
`output/Ardour-9.10.53-arm64.dmg` (90,553,635 bytes, sha256 `a902f6f14a646cc60f982051d77ad9067537c18d3541e1f3c7e20a7fa61e60c6`). Previous kept as `output/Ardour-9.10.53-arm64-previous.dmg` until the user confirms.

### Next
1. User: install the new DMG, plug in the DJI receiver, set macOS Sound › Input to the DJI mic, pick DJI in / oraimo out @48 kHz in Ardour, record.
2. Push to the user's own GitHub repo to run the workflow (not done: outward-facing, `origin` is upstream).
3. RWLock backlog items before M3 threading work.

### Findings
- A Bluetooth headset whose mic is in use (e.g. it is macOS's default input and some app opens it) drops its output to 16 kHz mono (HFP). Then 48 kHz with that output is impossible. Fix for the user: set macOS Sound › Input to the DJI/MacBook mic so the headset stays in A2DP (48 kHz stereo).
- `origin` is upstream `Ardour/ardour`; the workflow only runs once pushed to the user's own GitHub repo.

---

## Session 2026-11-24 · M1 bootstrap: memory, graph, first DMG

**Start:** 2026-11-24 21:30:00 · base `9.10-53-gb0c22d35f3` on `master`, clean tree · macOS 27.2.1, arm64.

### Timeline
- 21:31:00 Inspected repo + toolchain (Xcode, Homebrew, graphify present). Ardour 9.x vendors its GTK2 fork in `libs/tk`, so only glib/cairo/pango-level deps are needed from Homebrew.
- 21:35:00 `brew install` of 14 missing deps (see instruction.md).
- 21:40:00 graphify: `.graphifyignore` written; AST extraction of 2,575 files → 54,041 nodes; 3 docs semantically extracted; graph 54,058 nodes / 113,493 edges / 1,387 communities; HTML exported in aggregated community view (graph > 5,000 nodes).
- 21:41:00 configure failed: boost not found → `--boost-include`.
- 21:43:00 build failed in `libydk`: "aliases are not supported on darwin" → `DISABLE_VISIBILITY` for darwin in `libs/tk/{ydk,ytk}/wscript`.
- 21:47:00 build failed in `liblua`: `/opt/homebrew/include/lua.h` (5.4) shadowed bundled Lua 5.3 → switched to keg-specific include dirs.
- 21:49:00 configure needed jpeg-turbo headers (ydk-pixbuf); build needed libarchive headers (`libs/pbd/pbd/file_archive.h` is public).
- 21:53:00 build: console1 used `"glibmm-2.4/glibmm/main.h"` includes → `<glibmm/main.h>`; transitive headers (`sndfile.h`, `fftw3.h`, `cairo/cairo.h`) → added `/opt/homebrew/include` via `--also-include` (safe: after local includes). **Build 1874/1874 OK in 5m06s.**
- 22:04:00 package: ad-hoc signing broke on universal binary (`file` per-arch lines) → filtered; then on shell wrappers in `MacOS/` → sign all files there.
- 22:08:00 package OK. Verification found `libbrotlidec` → `@rpath/libbrotlicommon` not bundled → `osx_build` now collects/relinks `@rpath/` deps. Re-packaged.
- 22:12:00 Verified DMG: `codesign --verify --deep --strict` OK; all deps resolve in-bundle; launched from DMG with `ARDOUR_BUNDLED=true`: alive 30 s, 0.1 % CPU, 175 MB RSS, splash + startup dialog windows created, 0 dylibs loaded from `/opt/homebrew`.

### Changes
- `libs/tk/ydk/wscript`, `libs/tk/ytk/wscript`: `DISABLE_VISIBILITY` on darwin.
- `tools/osx_packaging/osx_build`: `--noharvid` now disables harvid + xjadeo downloads (was a no-op); ad-hoc `codesign` of `lib/` Mach-O + all `MacOS/` files + bundle when no Developer ID; dependency walker also bundles/relinks `@rpath/` deps.
- `libs/surfaces/console1/c1_plugin_operations.cc`: `"glibmm-2.4/glibmm/…"`/`"glib-2.0/glib/…"` → standard `<glibmm/…>`/`<glib/…>` includes.
- `.gitignore`: `/output/`, `/graphify-out/`. New `.graphifyignore`. New `memory/` (12 files).

### Decisions (ADR-style)
- **Homebrew as dependency stack** instead of Ardour's private `~/gtk/inst` stack. *Why:* zero extra bootstrap, everything native arm64. *Cost:* the bundle copies Homebrew dylibs; newer library versions than upstream tests with (glib visibility issue above).
- **Backends:** CoreAudio + Dummy only. JACK/PortAudio/ALSA/Pulse not needed on macOS. **LRDF off** (legacy LADSPA metadata).
- **graphify scope:** Ardour-authored code only; vendored libs, data, translations, docs excluded (`.graphifyignore`). Communities auto-labelled `dir: top-symbol` (1,387 too many to hand-label).

### Findings
- Graph god nodes: `string_compose`, `shared_ptr`, `Editor`, `timepos_t`, `UIConfiguration`, `ARDOUR_UI`. No import cycles.
- Graph health: undirected build collapses parallel call+reference edges (123,364 raw → 113,493); expected, not data loss.
- No CI in this fork.

### Result
`output/Ardour-9.10.53-arm64.dmg` (90,549,829 bytes, sha256 `e2825fba3664e1d2842146622c9c512e18277247ab2b677971461a6636875173`). Ad-hoc signed, not notarized → first open: right-click → Open (or System Settings → Privacy & Security → Open Anyway).

### Blockers
None. Not yet exercised: audio I/O, session create/record/export (needs a human at the GUI).

### Next
1. User manual smoke test (todo M1).
2. M2 baselines: launch time, idle CPU, DSP load, RSS → `test.md`.
3. `--test` configure + `./waf test` to get the unit-test baseline.
