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
- **Hardware notch geometry**: Pure obsidian `#000000` shape with authentic subtle concave top fillets (`6pt` collapsed → `10pt` expanded) and continuous bottom corners (`11–12pt` collapsed → `30pt` expanded).
- **Collapsed · Default Idle (no media)**: Always preserves the clean, empty pure-black MacBook Pro notch silhouette (`~184×31pt`)—never a gray 4pt hairline strip and never a permanent orange status dot that resembles macOS microphone/camera privacy indicators.
- **Collapsed · Playing Media**: Compact pill (`~236×32pt`) with `19pt` rounded artwork + single-line track title on the left, and a whisper-quiet four-bar spectrum (2 pt bars, 1.7–2.5 s alternating cycles, normalized OKLCH cover hue) on the right. Freezes cleanly when paused.
- **Click-outside / Escape auto-collapse**: Global mouse-down monitor outside the panel bounds + `Esc` key immediately collapse the expanded island back to its collapsed notch state—zero internal "Close" or "Collapse" chrome buttons.

---

## 3. Zero-Jitter Media Pipeline (`Modules/Media/`)

### Transport Layer
- Integrate [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD-3-Clause) as an isolated child process streaming newline-delimited JSON events over stdout.
- Never load private `MediaRemote.framework` directly into the main process (prevents crash propagation and entitlement fragility across macOS point updates).
- Phase 1 starts with an empirical capability probe on **macOS 27.2 + NetEase Cloud Music** to verify exact fields (`elapsedTime`, `timestamp`, `duration`, `playbackRate`, `artworkData`, play/pause, next/prev, seek, favorite).

### Eliminating Track-Switch Jitter
- Lock the expanded card frame (`width × height`) and each internal slot (fixed `124×124` artwork box, single-line clipped title/artist with smooth marquee only if overflowing, fixed progress bar height).
- Tag every incoming artwork payload with a monotonically increasing `trackGeneration`. Decode and downsample artwork to display pixel size (up to `248×248` @2x) off the main actor via `CGImageSourceCreateThumbnailAtIndex`. Discard stale callbacks if `trackGeneration` changed.
- Identify a song by title, artist and album. Keep a decoded image across missing, empty and malformed artwork updates. On track changes, hold the previous cover for up to 450 ms while decoding the replacement.
- Cross-fade strictly on the image layer (`opacity` transition); never animate container bounds on track changes.

### Real-Time Progress Without CPU Drain
- Store immutable playback anchor: `(baseElapsed: TimeInterval, anchorUptime: ContinuousClock.Instant, duration: TimeInterval, playbackRate: Double, isPlaying: Bool)`.
- Compute live elapsed time on demand:
  `elapsed = clamp(baseElapsed + (now - anchorUptime) * playbackRate, 0, duration)`
- Drive UI updates via a single 1 Hz AppKit timer **mounted exclusively when `isExpanded && isPlaying`**.
- Collapsed or paused state unmounts the timeline completely → **0% CPU**.

---

## 4. Expanded Surface (572 × 172 pt)

- Music, Tasks, Unread and Settings share a fixed 58 pt rail on the right. The tasks button displays a count and highlights pending decisions. The music button shows a live three-bar spectrum outside the music page. Unread stays in the rail even when empty. Quiet alerts add a dot to its bell and never change the collapsed silhouette.
- Music pairs a 124 pt cover on black with title, artist, source, scrubber, remaining time and transport controls. NetEase favorites use the background Accessibility menu. Apple Music uses AppleScript.
- Tasks use 32 pt rows and an amber status dot for decisions. Freeze order under the pointer and while scrolling. The last 26 pt fade at the scroll boundary.
- Scroll down through Music → Tasks → Unread → Settings → Music or up in reverse. A gesture that scrolls the task or unread list stays with it through momentum. Start a new gesture at an edge to turn the page. Precise input needs 24 pt of movement. AppKit phases or a 200 ms gap separate gestures, with a 240 ms lock after a page turn.
- Remember the last explicitly visited page. Until then, open Music during active playback and Tasks otherwise. Right-click to disable collapsed playback independently of expanded controls.

---

### Source arbitration and settings

The system stream owns the active transport. A targeted NetEase snapshot at source changes and on expansion restores the first slot even when a browser owns the stream. A separate thumbnail cache per slot releases the original image bytes after decoding. Each slot retains its own playback anchor.

Only the exact enabled Pause menu item in the running NetEase process can receive an automatic pause. Explicit resume checks for the Play item and verifies the temporary session before sending a pause command. It removes the temporary slot before pressing Play. The adapter sends commands globally, so a system session change between verification and delivery remains a race. Closing or pausing a temporary session never schedules a resume.

The gear opens a fixed-size settings page. Its permission check stops on exit. The favorite refresh runs every 1.75 seconds only on the expanded music page. The two persisted switches share one configuration store with the context menu.

### Machine status (`Modules/System/`, `App/SystemStatus.swift`)

Settings opens on 本机, followed by 通用. Refreshing the visible page preserves the selected section. The 本机 section shows CPU, memory used and total, kernel pressure with the `kern.memorystatus_level` free percentage (the number `memory_pressure` prints; below 25% is tight, below 10% critical), swap, boot volume space, battery, thermal state, uptime and the three largest estimated resident memory groups. Each PID contributes the smaller of its RSS and physical footprint. This limits inflation from shared mappings and nonresident pages, but is not a unique-page count or an additive breakdown of host memory. Helpers group under their outermost `.app` bundle. Java launchers use the Gradle group for Gradle and Kotlin build processes and otherwise remain java, even when the runtime ships with an IDE.

- Sampling runs on a `SystemSampler` actor, first after 0.6 s, then every 2 s, only while the section is on screen. Leaving the page, switching section or collapsing invalidates the timer and drops any late result. One sample costs about 5–20 ms including the process scan; disk space refreshes every fifth sample.
- Memory alerts come from `DispatchSource.makeMemoryPressureSource`, never a timer. `MemoryAlertPolicy` stays silent on kernel warnings with 25% or more free, posts a quiet alert below 25%, interrupts on critical pressure or below 10%, throttles each kind to once per 15 minutes and withdraws the quiet alert when pressure returns to normal. These alerts live only in `AlertInbox` memory with source `atoll`; `alerts.json` is never written for them. Opening one shows the status section.

## 5. Kernel File Watcher & Pure CLI Build Pipeline (`Modules/Tasks/`, `Scripts/`)

- Watch `~/.atoll/` using `DispatchSource.makeFileSystemObjectSource` (directory-level `write`/`rename` tracking so atomic `tmp → rename` writes from external agents never detach the watcher).
- Decode `todos.json` on a background serial queue using `Codable` with strict schema validation and per-item resilience (malformed JSON never crashes or blanks the panel).
- **Zero-Xcode-GUI Build**: Built as a native SwiftPM executable package (`Package.swift` + `swift build` / `swift test`), assembled into `Atoll.app` (`Info.plist`, app icon, bundled `mediaremote-adapter`) and signed using a reusable local identity via `codesign` purely from the CLI.

---

## 6. Verification & Performance Gates

Before shipping Phase 1 to replace `boring.notch`:
1. NetEase Cloud Music real-device verification on macOS 27.2: 1 Hz second-by-second progress matches player within ±1 s; 20 consecutive rapid track skips produce 0 pt window frame movement.
2. Activity Monitor / `ps` measurement over 10 minutes idle & 10 minutes playback: total RSS < 35 MB, collapsed/paused CPU ~0%.
3. Multi-display & interaction test: hot-plugging external display updates anchor cleanly; click-outside & `Esc` collapse reliably; empty default notch preserves authentic hardware silhouette; switching Music ↔ Tasks keeps the frame fixed at 572 × 172 pt; 8+ tasks scroll smoothly with bottom fade mask and hover-frozen ordering.
4. Atomic file update test: editing `~/.atoll/todos.json` externally updates the Tasks view within < 100 ms with zero polling.
