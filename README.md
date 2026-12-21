<p align="center">
  <img src="Assets/AppIcon.svg" width="96" height="96" alt="Atoll logo">
</p>

<h1 align="center">Atoll</h1>

<p align="center">
  <strong>A whisper-quiet, zero-jitter Dynamic Island for macOS 27+</strong><br>
  Calm media control, a universal AI agent task surface, and ephemeral alerts in a single liquid-black notch.
</p>

<p align="center">
  English · <a href="README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <a href="https://www.apple.com/macos/"><img src="https://img.shields.io/badge/macOS-27%2B-000000?style=flat-square" alt="macOS 27+"></a>
  <a href="https://www.swift.org/"><img src="https://img.shields.io/badge/Swift-6-F05138?style=flat-square" alt="Swift 6"></a>
  <a href="#quick-start"><img src="https://img.shields.io/badge/Arch-Apple%20Silicon-555555?style=flat-square" alt="Apple Silicon"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-2ea44f?style=flat-square" alt="MIT License"></a>
</p>

<p align="center">
  <img src="Assets/demo.gif" width="960" alt="Atoll demo: collapsed playback, an alert capsule, the music, agent task, settings and unread pages">
</p>

Built natively in Swift 6 and AppKit via SwiftPM CLI — no Xcode GUI, no polling timers, and no bloat.

---

## Highlights

- **Authentic Hardware Notch Silhouette** — Keeps a pure-black notch profile with crisp concave top ears (`6pt` collapsed / `10pt` expanded) on both built-in notch screens and external monitors. When idle, it rests as a clean obsidian notch with zero jitter on track switches (`572 × 172 pt` locked expanded frame).
- **Calm Media Player & Multi-Source Coordination** — Works with NetEase Cloud Music, Apple Music, Spotify, and browser playback via `mediaremote-adapter`. Keeps NetEase pinned in the primary slot, automatically pauses NetEase when temporary browser media starts, syncs NetEase favorites in the background, and falls back to a quiet dark empty state when nothing is playing.
- **Universal AI Agent Task Surface (`~/.atoll/todos.json`)** — Agent-agnostic by design (works with Claude Code, Codex, Cursor, or any local script). Update `~/.atoll/todos.json` atomically and Atoll reflects changes immediately via `DispatchSource` file watching; task rows measure status and source widths with the actual label font so titles use available space while trailing columns stay right-aligned with no empty gaps.
- **Ephemeral Alerts (`~/.atoll/alerts.json`)** — Minimal, zero-clutter notifications without read history:
  - `interrupt` alerts briefly widen the closed island into a 2.5 s capsule (hover pauses, leaving dismisses in 0.4 s, clicking opens the link).
  - `quiet` alerts add a dot to the bell in the expanded rail. The Unread page stays available when empty. The closed island stays unchanged.
- **On-Demand Machine Status & Memory Alerts** — Settings opens directly on `本机` with live CPU, memory pressure, swap, disk, battery, thermal, uptime, and top-3 memory apps (sampled off the main actor every 2 s only while visible, keeping the last CPU reading on reopen to avoid `0%` flashes), paired with zero-polling kernel memory-pressure alerts.
- **Stable Local Signing & Lightweight Footprint** — Uses a dedicated local signing identity so rebuilds keep macOS Accessibility permissions intact, targeting `< 35 MB` RSS and `~0%` idle CPU.

---

## Performance Budget

| Metric | Target |
| --- | --- |
| Resident memory (app + media helper) | < 35 MB RSS |
| Idle / collapsed CPU usage | ~0% (zero polling timers) |
| Track-switch window geometry shift | 0 pt (locked expanded frame) |
| Minimum OS & Architecture | macOS 27.0+ · Apple Silicon · Swift 6 |

---

## Quick Start

Requires Apple Silicon, **macOS 27.0+**, and the Swift 6.4 command-line toolchain:

```sh
swift test -j 2
./Scripts/build-app.sh
open build/Atoll.app
```

- On the first build, `Scripts/build-app.sh` downloads the pinned [mediaremote-adapter v0.9.1](https://github.com/ungive/mediaremote-adapter/tree/v0.9.1) source, verifies its SHA-256 checksum, compiles the helper with Clang, and bundles its BSD license.
- For local code signing, `Scripts/sign-local.sh` reuses a private Atoll certificate in `~/Library/Application Support/Atoll/Signing` (imported only into a temporary keychain, without modifying system trust settings). Set `ATOLL_SIGNING_IDENTITY` to sign with your own certificate instead.
- To load sample agent tasks into `~/.atoll/todos.json` when none exist:

```sh
./Scripts/seed-demo-todos.sh          # creates sample file if absent
./Scripts/seed-demo-todos.sh --force  # overwrites existing file
```

---

## Interactions & Settings

- **Expand / Collapse** — Hover the top-center notch to expand; move out for 180 ms to collapse, or click outside / press `Esc` to dismiss immediately.
- **Navigation** — Scroll down to cycle through Music → Tasks → Unread → Settings → Music, or up in reverse. In a long task or unread list, start a new gesture at the top or bottom to change pages. Horizontal swipes still switch between Music and Tasks, and the right rail jumps directly to any page. Reopening remembers the last page you stayed on (before a manual visit, active playback opens Music and otherwise Tasks). Settings opens on `本机`; click the gear again to return to the previous page.
- **Settings (`~/.atoll/config.json`)** — Toggle collapsed playback visibility (`showPlaybackWhenCollapsed`, default `true`), automatic NetEase pause on external media (`pauseNetEaseForExternalMedia`, default `true`), and inspect macOS Accessibility trust status.
- **Machine Status (Settings → 本机)** — CPU, memory used / total, kernel memory pressure with the same free percentage `memory_pressure` prints (below 25% turns amber), swap, boot volume space, battery, thermal state, uptime, and the three groups with the largest estimated resident memory. It samples off the main actor every 2 s only while this section is on screen, stops the moment you leave, and keeps the previous CPU reading while collecting a fresh delta on reopen so CPU never flashes `0%`.
- **Memory Alerts** — A kernel memory pressure dispatch source (no polling, sampled off the main actor) posts a quiet alert when the kernel reports pressure while free memory is below 25%, and a 2.5 s capsule when pressure turns critical or free memory falls below 10%; at most once per 15 minutes, retracting unread notices and stale capsules once pressure returns to normal. Opening either jumps to the status section without overwriting your remembered page. Toggle with the switch on that section (`memoryPressureAlerts`, default `true`).
- **Background Favorites** — Clicking the heart toggles NetEase favorites via its menu item in the background (requires Accessibility permission; Apple Music uses AppleScript Automation).

---

## Open Local Protocol (`~/.atoll/`)

Atoll watches `~/.atoll/` using `DispatchSource` (no polling). Always write files atomically (write to a temporary file in the same directory, then `rename`).

### Agent Tasks (`~/.atoll/todos.json`)

See [docs/PROTOCOL.md](docs/PROTOCOL.md) for the full schema. Any AI agent or automation script can publish active tasks, priorities, and clickable `http(s)` or app deep links.

### Ephemeral Alerts (`~/.atoll/alerts.json`)

Accepts a single alert object, an array, or `{"alerts": [...]}`:

```json
[
  {
    "id": "build-42",
    "source": "agent",
    "priority": "interrupt",
    "title": "Build Ready",
    "summary": "Release candidate passed all checks",
    "url": "https://example.com/runs/42",
    "createdAt": "2026-12-17T06:00:00Z"
  },
  {
    "id": "inbox-9",
    "source": "chat",
    "priority": "quiet",
    "title": "New Review Comment",
    "summary": "2 comments on PR #128",
    "url": "https://example.com/pulls/128",
    "createdAt": 1797487200000
  }
]
```

- **Required fields**: `id`, `title`. `priority` defaults to `quiet`.
- **`createdAt`**: ISO 8601 timestamp, Unix seconds, or Unix milliseconds. Interrupt alerts older than 10 minutes are ignored.
- **`url`**: Supports `http(s)` URLs with a host and app deep links (`file:`, `data:`, and script schemes are rejected).
- **Lifecycle**: When the title and summary stay fully visible for 0.8 seconds, the alert is marked as seen. Leaving the unread page removes seen alerts together so the list stays still while reading. Opening one or clearing all still acts immediately. Consumed alerts are removed from `alerts.json`. Deleting an entry retracts it.

---

## Live Verification

Run an opt-in 30-second passive check against an active media session (change tracks while it runs to verify zero frame shift):

```sh
ATOLL_LIVE_BUNDLE="$PWD/build/Atoll.app" swift test -j 2 --filter liveEvents
```

---

## Repository Structure

```text
atoll/
├── App/                  # Window shell, multi-display geometry, Music/Tasks/Settings/Inbox UI
├── Modules/
│   ├── Alerts/           # Ephemeral alert protocol, TTL filtering & atomic store
│   ├── Media/            # Media event decoding, source coordination & monotonic playback clock
│   ├── System/           # Machine status probes, formatting & memory alert policy
│   ├── Tasks/            # Todo protocol, ordering, font-measured row layout & file watcher
│   └── Geometry.swift    # Notch silhouette & locked frame math
├── Tests/                # Unit, rendering, interaction, alert & opt-in live media checks
├── Assets/               # AppIcon.svg, rasterized locally with AppKit
├── Scripts/              # Pure CLI build, .app bundle assembly, local signing & demo seed
└── docs/
    ├── ARCHITECTURE.md   # Technical architecture & performance redlines
    ├── PROTOCOL.md       # Open ~/.atoll/ schema for AI agents
    └── ROADMAP.md        # Phased delivery plan
```

---

## Documentation

- [Architecture & Performance Redlines](docs/ARCHITECTURE.md)
- [Universal Agent Protocol (`~/.atoll/`)](docs/PROTOCOL.md)
- [Delivery Roadmap](docs/ROADMAP.md)

## License

MIT License. See [LICENSE](LICENSE).
