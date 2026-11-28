# System Mindmap

Living map; update when modules or relationships change. Detail lives in `architecture.md`; the machine-readable version is `graphify-out/graph.json`.

```
Ardour (fork)
├── Build & Ship
│   ├── waf + wscript (configure → build → i18n)
│   ├── Homebrew deps (/opt/homebrew) ─ glibmm@2.66, cairomm@1.14, pangomm@2.46, libsigc++@2, lilv, rubberband, aubio, fftw, taglib, liblo, vamp-plugin-sdk, libsamplerate, boost, gettext, jpeg-turbo
│   ├── tools/osx_packaging/osx_build → .app → ad-hoc sign → DMG → output/
│   └── graphify-out/ (knowledge graph) · .graphifyignore
├── Engine: libs/ardour
│   ├── AudioEngine ─▶ Backend (coreaudio | dummy | jack …)
│   ├── Session
│   │   ├── process() RT ─▶ Graph ─▶ Route/Track ─▶ Processors
│   │   │                                     ├── PluginInsert ─▶ LV2 / VST3 / AU / Lua DSP
│   │   │                                     ├── Amp, Panner (libs/panners), Meter, Delivery/Send
│   │   │                                     └── DiskReader/DiskWriter ◀─▶ Butler (disk thread)
│   │   ├── Playlists ─▶ Regions ─▶ Sources (sndfile / SMF)
│   │   ├── TriggerBox (clip launching / cue)
│   │   ├── Transport FSM, Locations/markers, TempoMap (libs/temporal)
│   │   └── State: XML (.ardour), undo history
│   └── Lua bindings · export (libs/audiographer) · analysis (vamp, aubio)
├── Foundations
│   ├── libs/pbd: Signal, RingBuffer, RCU, threads, XML, string_compose
│   ├── libs/temporal: timepos_t, superclock, BBT
│   └── libs/evoral: MIDI events, ControlList (automation)
├── GUI: gtk2_ardour
│   ├── ARDOUR_UI (app, windows, actions, keybindings)
│   ├── Editor/EditingContext (timeline, drags, editor_ops)
│   ├── Mixer_UI · RouteUI · ProcessorBox · plugin UIs (suil cocoa-in-gtk2)
│   ├── MidiView / Cue page / Recorder page
│   └── libs/canvas · libs/widgets · libs/gtkmm2ext · libs/waveview · libs/tk/* (GTK2 fork, Quartz)
├── Control Surfaces (libs/surfaces) ─ ControlProtocol plugins
│   └── mackie, osc, generic_midi, push2, launchpad*, faderport*, console1, us2400, websockets, mcp_http (AI/MCP)
└── Other executables: headless · luasession · session_utils · plugin scanners (fst, auscan) · vfork
```

## Key relationships to remember
- RT path: Backend → AudioEngine → Session → Graph → Route → Processor. Anything on it must be RT-safe.
- GUI never calls into RT; it posts SessionEvents or uses Controllables.
- Most-connected symbols (graph "god nodes"): `string_compose`, `shared_ptr`, `Editor`, `timepos_t`, `UIConfiguration`, `ARDOUR_UI`, `samplepos_t`, `EditingContext`, `samplecnt_t`, `MidiView`.

## Optimization targets (next phase)
DSP mix/peak functions (vDSP/NEON) · thread QoS on P vs E cores · GUI redraw rate & idle timers · waveview cache memory · bundle size.
