# Design System & UX Standards

Single source of truth for GUI work in `gtk2_ardour`. Ardour's UI is a GTK2 fork (`libs/tk/ytk`) with custom Cairo widgets (`libs/widgets`) and a canvas (`libs/canvas`). Extend these; do not introduce a new toolkit.

## Information architecture
Main window tabs ("pages"): **Editor** (timeline) · **Mixer** · **Recorder** · **Cue** (clip launching). Supporting windows: Preferences, Session Properties, Plugin Manager, Audio/MIDI Setup, Export. Every feature lives in one of these; new top-level windows need a strong reason.

## Core user flows (must stay frictionless)
1. Launch → Audio/MIDI Setup → New/Recent session.
2. Add track → arm → record → stop → edit region.
3. Insert plugin → open its UI → automate a parameter.
4. Mix → export (Session → Export).
5. Save → reopen with state intact.

## Design tokens
Colors are **not** hard-coded: they come from theme files `gtk2_ardour/themes/*-ardour.colors` and are accessed via `UIConfiguration::color("name")` / modifiers. Add a named color to the theme files rather than a literal RGB. Fonts: `ArdourSans.ttf`, `ArdourMono.ttf` (bundled), sizes via `UIConfiguration` font scaling. Spacing and sizes scale with `UIConfiguration::get_ui_scale()`; never use fixed pixel sizes without scaling.

## Components
Reuse before creating: `ArdourButton`, `ArdourKnob`, `ArdourFader`/`SliderController`, `ArdourDropdown`, `ArdourCtrlBase`, `Pane`, `Tabbable`, `ArdourDialog`, `ArdourWindow` (in `libs/widgets` and `gtk2_ardour`). Canvas items (`ArdourCanvas::Rectangle`, `Text`, `Polygon`, …) for timeline content.

## States & feedback
Every interactive element defines: normal · hover · active/pressed · selected · insensitive · focused. Long operations (scan, import, export, cleanup) show progress with a cancel option. Errors are shown in context and logged to the Log window; never fail silently. Transport state, record state, and DSP load are always visible (status bar / toolbar).

## Accessibility
Keyboard reachability for every action (bindings in `gtk2_ardour/ardour.keys`, actions in `ardour.menus`); sufficient contrast in default themes; tooltips on icon-only buttons; respect UI scale for low-vision users; color is never the only state signal (pair with icon/text).

## Responsive behaviour
Windows must work from 1280×800 (13" MacBook) up to multi-monitor; panes remember sizes; mixer strips can narrow; HiDPI (Retina) rendering via Quartz backing scale.

## HCI heuristics we enforce
Visible system status · match musician vocabulary · undo for every edit · consistency with existing widgets and bindings · error prevention (confirm destructive ops) · recognition over recall (menus mirror shortcuts) · minimal cognitive load (progressive disclosure for advanced options).

## Performance as UX
Redraw only invalidated areas; no animations or timers when idle; meters throttled to display refresh; big sessions must scroll at display rate on M-series.
