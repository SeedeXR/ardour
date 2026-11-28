# Engineering Philosophy

1. **The audio thread is sacred.** Correct, glitch-free realtime audio outranks every other goal. A feature that can cause an xrun is a bug.
2. **Measure, then optimize.** No optimization without a profile showing the hotspot and a benchmark proving the gain. Record the baseline before the change.
3. **Native over generic.** On macOS use what the platform already provides (Accelerate/vDSP, CoreAudio, Grand Central Dispatch QoS, Metal-backed CoreAnimation via Cocoa) before adding portable abstractions or dependencies. Keep a scalar fallback for every SIMD path.
4. **Smallest correct change.** Reuse what exists in the codebase (PBD utilities, existing signals, existing UI widgets in `libs/widgets`). No speculative abstraction, no config for values that never change. Fix root causes in the shared path, not symptoms in one caller.
5. **Stay mergeable.** Follow upstream style and structure so `git merge upstream/master` stays routine. Vendored code is patched minimally and commented.
6. **Robustness.** Sessions are user data: never risk data loss. Fail loudly at boundaries (file I/O, plugin loading, network surfaces), degrade gracefully in the GUI.
7. **Efficient resource use.** Idle should cost close to nothing: no busy timers, no redraws of unchanged regions, lazy-load what is not on screen, free caches under memory pressure.
8. **Clean architecture.** Engine (`libs/ardour`) knows nothing about the GUI (`gtk2_ardour`). Communication crosses via `PBD::Signal` and the session's command/event queues, never by direct calls from RT into UI.
9. **Developer experience.** One command to build, one to package, one to test. Memory files and the graph keep the next contributor productive within minutes.
10. **Long-term extensibility.** Extend via existing extension points: Lua scripts, control surfaces (`ControlProtocol`), LV2/VST3/AU plugins, backends.
