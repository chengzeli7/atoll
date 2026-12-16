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

### Display Topology
- Observe `NSApplication.didChangeScreenParametersNotification` to recalculate top-center anchors when plugging/unplugging external monitors.
- **Built-in notch display**: flush with the physical notch silhouette when collapsed.
- **External non-notch display**:
  - **Playing media**: compact pill (16pt artwork left + live waveform right; waveform freezes on pause).
  - **Active tasks, no media**: minimal monochrome count pill (`◐ 2`).
  - **Completely idle**: collapses to a **4pt translucent hairline** centered at the top edge so hover entry stays effortless without leaving a heavy black block.
- **Urgent alert nudge**: when a high-priority item enters `needs_you`, briefly expands the pill horizontally for 3 seconds with a short label, then collapses back leaving an amber status dot.

---

## 3. Zero-Jitter Media Pipeline (`Modules/Media/`)

### Transport Layer
- Integrate [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD-3-Clause) as an isolated child process streaming newline-delimited JSON events over stdout.
- Never load private `MediaRemote.framework` directly into the main process (prevents crash propagation and entitlement fragility across macOS point updates).
- Phase 1 starts with an empirical capability probe on **macOS 27.2 + NetEase Cloud Music** to verify exact fields (`elapsedTime`, `timestamp`, `duration`, `playbackRate`, `artworkData`, play/pause, next/prev, seek, favorite).

### Eliminating Track-Switch Jitter
- Lock the expanded card frame (`width × height`) and each internal slot (fixed `64×64` artwork box, single-line clipped title/artist with smooth marquee only if overflowing, fixed progress bar height).
- Tag every incoming artwork payload with a monotonically increasing `trackGeneration`. Decode and downsample artwork to exact display pixel size (`128×128` @2x) off the main actor via `CGImageSourceCreateThumbnailAtIndex`. Discard stale callbacks if `trackGeneration` changed.
- Cross-fade strictly on the image layer (`opacity` transition); never animate container bounds on track changes.

### Real-Time Progress Without CPU Drain
- Store immutable playback anchor: `(baseElapsed: TimeInterval, anchorUptime: ContinuousClock.Instant, duration: TimeInterval, playbackRate: Double, isPlaying: Bool)`.
- Compute live elapsed time on demand:
  `elapsed = clamp(baseElapsed + (now - anchorUptime) * playbackRate, 0, duration)`
- Drive UI updates via a single 1 Hz `TimelineView(.periodic(from: .now, by: 1.0))` **mounted exclusively when `isExpanded && isPlaying`**.
- Collapsed or paused state unmounts the timeline completely → **0% CPU**.

---

## 4. Home Surface Layout (Single-Page Minimal)

Expanded home view keeps a strict 55 / 45 horizontal split with **no vertical divider line** and baseline-aligned visual rhythm:

- **Left 55% (Color Anchor — Media)**:
  - Rounded artwork thumbnail + subtle ambient tint
  - Title & artist (fixed 2-line budget)
  - Real-time 1 Hz scrubbable progress bar + `SF Mono` tabular timestamps
  - Minimal transport controls (previous, play/pause, next; optional like/repeat if player supports it)
- **Right 45% (Monochrome Anchor — Live Agent Pulse)**:
  - Pure monochrome typography (`SF Pro` + `SF Mono` tabular digits), zero icons, single colored status dot per row (`amber` = needs decision, `blue` = running, `gray` = waiting/upcoming).
  - Strictly **top 3 items** sorted by priority (`needs_you` → `working` → `waiting`/upcoming due time).
  - Clicking a row executes its bound action (deep link to Z3 Code thread, open URL/log, or mark complete).
  - Empty state: a single muted line (`All quiet`), never an empty bordered box.
- **Subtle Studio Entry**: a quiet icon in the top-right corner (and global hotkey `⌘⇧A`) transitions horizontally into the **Custom Studio** page when full todo triage or custom widgets are needed.

---

## 5. Kernel File Watcher & Custom Studio (`Modules/Pulse/`, `Modules/Studio/`)

- Watch `~/.atoll/` using `DispatchSource.makeFileSystemObjectSource` (with directory-level `write`/`rename` tracking so atomic `tmp → rename` writes from external agents never detach the watcher).
- Decode `todos.json` and `widgets/*.json` on a background serial queue using `Codable` with strict schema validation and graceful per-widget error isolation (one malformed JSON never crashes or blanks the panel).
- **Custom Studio** renders:
  1. Full agent todo list (filterable by bucket, quick add, mark done with atomic write-back).
  2. Declarative native SwiftUI widgets loaded live from `~/.atoll/widgets/*.json` (see [PROTOCOL.md](PROTOCOL.md)).

---

## 6. Verification & Performance Gates

Before shipping Phase 1 to replace `boring.notch`:
1. NetEase Cloud Music real-device verification on macOS 27.2: 1 Hz second-by-second progress matches player within ±1 s; 20 consecutive rapid track skips produce 0 pt window frame movement.
2. Activity Monitor / `ps` measurement over 10 minutes idle & 10 minutes playback: total RSS < 35 MB, collapsed/paused CPU ~0%.
3. Multi-display test: hot-plugging external display updates anchor cleanly; idle hairline appears on external monitor and expands smoothly on hover.
4. Atomic file update test: editing `~/.atoll/todos.json` externally updates the right-hand pulse within < 100 ms with zero polling.
