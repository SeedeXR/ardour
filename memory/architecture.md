# Architecture

Verified against the tree at `9.10-53-gb0c22d35f3`. Sizes: `libs/ardour` ≈300 `.cc`, `gtk2_ardour` ≈376 `.cc`.

## Layers
```
┌──────────────────────── gtk2_ardour (GUI executable "ardour-<ver>") ────────────────────────┐
│ ARDOUR_UI · Editor/EditingContext · Mixer_UI · RouteUI · ProcessorBox · MidiView · prefs  │
└──────────────┬───────────────────────────────────────────────┬───────────────────────────────┘
   libs/widgets, libs/gtkmm2ext, libs/canvas, libs/waveview      libs/tk/{ytk,ydk,ytkmm,ydkmm,ztk}
               │   (PBD::Signal, UI event loop)                   vendored GTK2 fork + Cocoa/Quartz
┌──────────────┴─────────────── libs/ardour (engine/model) ──────────────────────────────────┐
│ AudioEngine → Session → Route/Track → Processor chain (PluginInsert, Amp, Delivery, …)     │
│ DiskReader/DiskWriter + Butler · Playlist/Region/Source · TriggerBox (clips) · Lua         │
│ Plugins: LV2 (lilv/suil), VST3 (libs/vst3), AU (appleutility, auscan), LADSPA, Lua DSP      │
└──────┬──────────────┬──────────────────┬───────────────────┬──────────────────────────────┘
 libs/temporal   libs/evoral (MIDI)   libs/pbd (base)    libs/backends/* (audio I/O)
 timepos_t,      Sequence/Event       Signal, RingBuffer, coreaudio | dummy | jack | alsa |
 TempoMap        ControlList          RCU, XML, threads   portaudio | pulseaudio
                                       libs/surfaces/* (ControlProtocol plugins)
```
Other executables: `headless/` (`ardour-*-headless` server), `luasession/` (Lua CLI), `session_utils/` (export, new, copy-mixer…), `libs/fst` & `libs/auscan` (out-of-process plugin scanners), `libs/vfork` (exec wrapper).

## Threads
| Thread | Owner | Rules |
|---|---|---|
| Process (RT) | backend → `AudioEngine::process_callback` (`audioengine.cc:234`) → `Session::process` (`session_process.cc:80`) → routes | No alloc, no blocking locks, no I/O |
| Graph workers | `libs/ardour/graph.cc` parallel route processing | same RT rules |
| Butler | `butler.cc`: disk read-ahead/write-behind for DiskReader/DiskWriter | may block on disk |
| GUI | GTK main loop in `gtk2_ardour` | receives engine signals via `PBD::EventLoop` invalidation |
| Surfaces | each `ControlProtocol` runs its own event loop thread | talk to Session via signals/requests |

## Data & persistence
- **Session** = directory with `<name>.ardour` XML (state via `Stateful::get_state/set_state`), `interchange/<name>/audiofiles|midifiles`, `peaks/`, `plugins/`, `export/`.
- Audio sources via libsndfile; MIDI via SMF (`libs/evoral`); peaks cached in `peaks/`.
- User config: `~/Library/Preferences/Ardour9/` on macOS (`user_config_directory()` in `libs/ardour/filesystem_paths.cc`).

## Communication layers
- **PBD::Signal** (`libs/pbd/pbd/signals.h`) for model→view and cross-thread notification.
- **SessionEvent** queue for requests into the RT thread (locate, transport, etc.).
- **Undo/Command** (`libs/pbd/pbd/command.h`, `MementoCommand`) for edits.
- **Lua** bindings (`libs/ardour/luabindings.cc`) expose the model to scripts and to the GUI action system.
- **Control surfaces**: OSC (liblo), MIDI controllers, WebSockets (optional, needs libwebsockets), and the experimental **MCP over HTTP** surface (`libs/surfaces/mcp_http`, default port 4820) for AI-assisted control.

## Build & packaging
- waf (`./waf`, Python 3), top-level `wscript` + per-lib `wscript`. Configure options in `wscript` `options()`.
- macOS bundle/DMG: `tools/osx_packaging/osx_build` (copies `build/` outputs, relinks dylibs to `@executable_path/../lib`, signs, makes DMG).
- Dependencies on macOS in this fork come from Homebrew (`/opt/homebrew`), see `instruction.md`.

## Security considerations
- Network surfaces (OSC, WebSockets, MCP HTTP) listen on local ports: bind to localhost by default, validate all IDs (see `libs/surfaces/mcp_http/ISSUES.md`: `PBD::ID` string constructor is fail-open, use guarded lookups).
- Plugins run in-process; scanning is out-of-process to survive crashes.
- "Phone home" announcement check is compiled in (`PHONE_HOME=1`); disable with `--no-phone-home`.

## Scalability
Parallel route graph processing scales with cores; disk I/O decoupled via Butler buffers; waveform rendering threaded (`Threaded WaveViews: True`).
