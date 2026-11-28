# Handover Log

Newest session first. Timestamps `YYYY-MM-DD hh:mm:ss` (local). Each session: Done · Changes · Decisions · Findings · Blockers · Next.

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
