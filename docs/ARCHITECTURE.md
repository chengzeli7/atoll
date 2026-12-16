# Atoll Architecture

## 1. Design Principles

1. **Target macOS 27+ exclusively.** No legacy macOS fallback branches, no deprecated AppKit/SwiftUI shims. Use Swift 6 strict concurrency, `@Observable`, and modern AppKit `NSPanel` behavior directly.
2. **Geometry never depends on dynamic content.** Expanded width and height are fixed constants per display profile. Track changes, long titles, or live task updates never resize the window or trigger parent spring animations.
3. **Zero polling on idle.** When collapsed or paused, no timers tick. Progress interpolation runs strictly while expanded and playing; file state updates arrive via kernel `DispatchSource` events.
4. **Strict resource ceiling.** Total resident memory (including the isolated `mediaremote-adapter` helper) is budgeted under **35 MB RSS** so Atoll stays invisible even on 16 GB machines running heavy IDE and agent workloads.

---

## 2. Multi-Display Window Shell (`App/`)

### Window Configuration
- Subclass `NSPanel` with:
  - `.borderless` + `.nonactivatingPanel` (hovering or clicking never steals focus from Android Studio, editors, or meetings)
  - `level = .mainMenu + 3` (stays cleanly above the menu bar and full-screen windows when configured)
  - `collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]`
  - `isOpaque = false`, `backgroundColor = .clear`, `hasShadow = false` (crisp shadow rendered inside the shape layer only when expanded)

### Display Topology & Collapsed States
- Observe `NSApplication.didChangeScreenParametersNotification` to recalculate top-center anchors when plugging/unplugging external monitors.
- **Hardware notch geometry**: Pure obsidian `#000000` shape with authentic subtle concave top fillets (`6pt` collapsed → `10pt` expanded) and continuous bottom corners (`11–12pt` collapsed → `24pt` expanded).
- **Collapsed · Default Idle (no media)**: Always preserves the clean, empty pure-black MacBook Pro notch silhouette (`~184×31pt`)—never a gray 4pt hairline strip and never a permanent orange status dot that resembles macOS microphone/camera privacy indicators.
- **Collapsed · Playing Media**: Compact pill (`~244×32pt`) with `19pt` rounded artwork + single-line track title on the left, and a whisper-quiet 6-bar low-saturation slow-breathing spectrum (`1.5pt` hairline bars, `1.24–1.76s` organic sway, palette derived from artwork) on the right. Freezes cleanly when paused.
- **Click-outside / Escape auto-collapse**: Global mouse-down monitor outside the panel bounds + `Esc` key immediately collapse the expanded island back to its collapsed notch state—zero internal "Close" or "Collapse" chrome buttons.

---

## 3. Zero-Jitter Media Pipeline (`Modules/Media/`)

### Transport Layer
- Integrate [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD-3-Clause) as an isolated child process streaming newline-delimited JSON events over stdout.
- Never load private `MediaRemote.framework` directly into the main process (prevents crash propagation and entitlement fragility across macOS point updates).
- Phase 1 starts with an empirical capability probe on **macOS 27.2 + NetEase Cloud Music** to verify exact fields (`elapsedTime`, `timestamp`, `duration`, `playbackRate`, `artworkData`, play/pause, next/prev, seek, favorite).

### Eliminating Track-Switch Jitter
- Lock the expanded card frame (`width × height`) and each internal slot (fixed `88×88` artwork box, single-line clipped title/artist with smooth marquee only if overflowing, fixed progress bar height).
- Tag every incoming artwork payload with a monotonically increasing `trackGeneration`. Decode and downsample artwork to display pixel size (up to `176×176` @2x) off the main actor via `CGImageSourceCreateThumbnailAtIndex`. Discard stale callbacks if `trackGeneration` changed.
- Identify a song by title, artist and album. Keep a decoded image across missing, empty and malformed artwork updates. On track changes, hold the previous cover for up to 450 ms while decoding the replacement.
- Cross-fade strictly on the image layer (`opacity` transition); never animate container bounds on track changes.

### Real-Time Progress Without CPU Drain
- Store immutable playback anchor: `(baseElapsed: TimeInterval, anchorUptime: ContinuousClock.Instant, duration: TimeInterval, playbackRate: Double, isPlaying: Bool)`.
- Compute live elapsed time on demand:
  `elapsed = clamp(baseElapsed + (now - anchorUptime) * playbackRate, 0, duration)`
- Drive UI updates via a single 1 Hz AppKit timer **mounted exclusively when `isExpanded && isPlaying`**.
- Collapsed or paused state unmounts the timeline completely → **0% CPU**.

---

## 4. Expanded Surface: Single-Island Dual-Mode (`468pt` Locked Width)

Rather than cramming a media player and task list into a crowded split card—or adding a clunky bottom tab bar—Atoll uses a **Single-Island Dual-Mode** layout where width stays strictly locked at **`468pt`** and height smoothly morphs with gentle damping (`~500ms`, minimal overshoot):

- Both pages share a 72 × 26 pt capsule at (20, 10). A matched geometry animation moves the 34 × 22 pt selection between two fixed buttons.
- **Music (468 × 162 pt)** pairs an 88 pt cover and local glow with a single column of song metadata, scrubber, time labels and playback controls. NetEase favorites use the background Accessibility menu. Apple Music uses AppleScript.
- **Tasks (468 pt wide, up to 228 pt tall)** keeps a monochrome count at top right. The list uses 32 pt rows with an amber wash for decisions. Beyond four rows, a fading edge and native scrolling reveal the remaining items. Freeze order under the pointer and while scrolling.
- Use the icons, horizontal swipes or arrow keys. Scroll down on music to enter tasks. Scroll up at the top of tasks to return. Vertical inertia alone never switches pages.
- Without playback, open tasks. During playback, remember the last page. Right-click to disable collapsed playback independently of expanded controls.

---

## 5. Kernel File Watcher & Pure CLI Build Pipeline (`Modules/Tasks/`, `Scripts/`)

- Watch `~/.atoll/` using `DispatchSource.makeFileSystemObjectSource` (directory-level `write`/`rename` tracking so atomic `tmp → rename` writes from external agents never detach the watcher).
- Decode `todos.json` on a background serial queue using `Codable` with strict schema validation and per-item resilience (malformed JSON never crashes or blanks the panel).
- **Zero-Xcode-GUI Build**: Built as a native SwiftPM executable package (`Package.swift` + `swift build` / `swift test`), assembled into `Atoll.app` (`Info.plist`, app icon, bundled `mediaremote-adapter`) and ad-hoc signed via `codesign` purely from the CLI.

---

## 6. Verification & Performance Gates

Before shipping Phase 1 to replace `boring.notch`:
1. NetEase Cloud Music real-device verification on macOS 27.2: 1 Hz second-by-second progress matches player within ±1 s; 20 consecutive rapid track skips produce 0 pt window frame movement.
2. Activity Monitor / `ps` measurement over 10 minutes idle & 10 minutes playback: total RSS < 35 MB, collapsed/paused CPU ~0%.
3. Multi-display & interaction test: hot-plugging external display updates anchor cleanly; click-outside & `Esc` collapse reliably; empty default notch preserves authentic hardware silhouette; switching Music ↔ Tasks keeps width locked at `468pt` with smooth height damping; 8+ tasks scroll smoothly with bottom fade mask and hover-frozen ordering.
4. Atomic file update test: editing `~/.atoll/todos.json` externally updates the Tasks view within < 100 ms with zero polling.
