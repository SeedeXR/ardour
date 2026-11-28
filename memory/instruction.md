# Implementation Instructions

## Directory structure (what goes where)
| Path | Contents |
|---|---|
| `libs/ardour` | engine/model. RT-safe code only on the process path |
| `libs/pbd`, `libs/temporal`, `libs/evoral` | foundations; no GUI deps |
| `libs/backends/<name>` | audio/MIDI I/O backends |
| `libs/surfaces/<name>` | control-surface plugins (`ControlProtocol`) |
| `libs/widgets`, `libs/gtkmm2ext`, `libs/canvas` | reusable GUI building blocks |
| `libs/tk/*` | vendored GTK2 fork; patch minimally, comment why |
| `gtk2_ardour` | the GUI application |
| `share/` | runtime data (scripts, templates, midi maps, themes) |
| `tools/osx_packaging` | macOS bundle + DMG |
| `memory/` | project memory (this folder) |
| `output/` | packaged DMGs (gitignored) |
| `graphify-out/` | knowledge graph (gitignored, regenerate) |

## One command (same as CI)
`tools/macos/ci.sh deps|configure|build|unit|smoke|package|all` — logs in `build-logs/<step>.log` (gitignored). `.github/workflows/macos.yml` calls exactly these steps.
Smoke test alone: `tools/macos/smoke.sh` (build tree) or `tools/macos/smoke.sh /Volumes/Ardour-*/Ardour9.app`.

## Build on macOS arm64 (verified 2026-11-24)
```sh
# one-time deps
brew install glibmm@2.66 cairomm@1.14 pangomm@2.46 libsigc++@2 liblo taglib \
  vamp-plugin-sdk rubberband libsamplerate fftw lilv aubio libusb libxml2 boost gettext jpeg-turbo

# pkg-config must see keg-only formulas
export PKG_CONFIG_PATH=$(for f in curl libarchive libxml2 glibmm@2.66 cairomm@1.14 pangomm@2.46 libsigc++@2 icu4c@78 zlib-ng-compat; do printf "%s:" "$(brew --prefix $f)/lib/pkgconfig"; done)/opt/homebrew/lib/pkgconfig

H=/opt/homebrew/opt
python3 ./waf configure --arm64 --with-backends=coreaudio,dummy --no-lrdf --optimize \
  --boost-include=$H/boost/include \
  --also-include=/opt/homebrew/include,$H/gettext/include,$H/jpeg-turbo/include,$H/libarchive/include \
  --also-libdir=/opt/homebrew/lib
python3 ./waf build -j$(sysctl -n hw.ncpu)
python3 ./waf i18n_mo          # translations for the bundle
# full build: 1874 tasks, ~5 min on this machine
```
Gotchas (all hit and fixed):
- `./waf` shebang is `python`; call `python3 ./waf`.
- `--boost-include` must be the boost **keg** dir: it lands in CXXFLAGS *before* local includes, so `/opt/homebrew/include` there lets Homebrew's Lua 5.4 `lua.h` shadow bundled Lua 5.3. `--also-include=/opt/homebrew/include` is safe: waf puts `env.INCLUDES` *after* task includes.
- libardour/libpbd public headers include `sndfile.h`, `fftw3.h`, `archive.h`, `cairo/cairo.h` without exporting the include path; upstream's single-prefix stack hides this, so `/opt/homebrew/include` must be in `--also-include`. Keg-only libarchive needs its own entry.
- Newer glib defines `G_HAVE_GNUC_VISIBILITY` on Darwin → ydk/ytk alias tables fail ("aliases are not supported on darwin"). Fixed with `DISABLE_VISIBILITY` in `libs/tk/{ydk,ytk}/wscript` darwin branch.

## Run from the build tree (no packaging)
`gtk2_ardour/ardev` (sets env and launches the built binary).

## Package a DMG
```sh
cd tools/osx_packaging
./osx_build --public --noharvid --stack /opt/homebrew
mv Ardour-*.dmg ../../output/
```
No `APPLE_DEVELOPER_ID_FOR_APPLICATION` → the script ad-hoc signs every Mach-O in `lib/` and every file in `MacOS/` (required on arm64).
`--public` downloads Harrison XT LV2s, x42 GM synth, and Ardour bundled media (network needed; cached in `/var/tmp`).

## Verify a DMG (run every time)
```sh
hdiutil attach -nobrowse -readonly output/Ardour-*.dmg
codesign --verify --deep --strict /Volumes/Ardour-*/Ardour9.app
# all non-system deps must resolve inside the bundle (no /opt/homebrew, no unresolved @rpath)
ARDOUR_BUNDLED=true DYLD_PRINT_LIBRARIES=1 /Volumes/Ardour-*/Ardour9.app/Contents/MacOS/Ardour9 2>&1 | grep /opt/homebrew   # expect nothing
```
Running `Contents/MacOS/Ardour9` directly needs `ARDOUR_BUNDLED=true` (Finder sets it via Info.plist `LSEnvironment`); without it the app exits with "ARDOUR_DLL_PATH not set".

## Debugging audio-engine start failures
- Dialog text + `~/Library/Preferences/Ardour9/stderr.log` (CoreAudio lines: `CoreaudioPCM Error: <step> failed (OSStatus …) in=… out=… rate=…`) + Window › Log.
- Headless repro without the GUI: luasession with `AudioEngine:set_backend("CoreAudio","","")`, `set_input_device_name`, `set_output_device_name`, `set_sample_rate`, `AudioEngine:start(false)`, `get_last_backend_error()`; one process per case (a failed start can poison the next).
- Bluetooth headsets: using their mic forces HFP → 16 kHz mono output. Keep macOS Sound › Input on a non-headset mic for 48 kHz.

## Coding standards
- Follow the surrounding file. Upstream style: tabs for indentation, space before `(` in calls/declarations (`foo (a, b)`), braces on the same line for control flow, on their own line for functions.
- `std::shared_ptr` (Ardour 8+ migrated off boost::shared_ptr). Strings to user via `string_compose` + `_()` for i18n.
- New GUI strings go through `_()`; new engine signals via `PBD::Signal`; persistent state via `get_state/set_state` with backwards compatibility.
- Platform code: `#ifdef __APPLE__` / `PLATFORM_WINDOWS` or `sys.platform` in wscript.

## Process flow for a change
1. Session start (`session_start.md`) → pick item in `todo.md`.
2. Read the code path end to end; query the graph.
3. Write the failing test / repro first (bugs).
4. Implement the smallest root-cause change.
5. Build, run tests, exercise in the app (`ardev`), profile if perf-relevant.
6. Update `todo.md`, `handover_session.md`, and any affected doc.

## Optimization principles
Profile with Instruments (Time Profiler, Allocations, Energy) or `sample`/`powermetrics`; change one thing; compare against baseline; keep scalar fallbacks.

## CI/CD expectations
No CI exists in this fork yet (no `.github/workflows`). Target: a macOS arm64 job that configures, builds, runs `./waf test`, and packages the DMG as an artifact. Until then, the local sequence above is the gate.
