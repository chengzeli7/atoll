# Atoll

A whisper-quiet, zero-jitter Dynamic Island and universal AI agent command surface for macOS 27.

Atoll sits at the top edge of both built-in notch displays and external monitors—pairing a rock-solid, real-time media player with an open, agent-agnostic live task protocol and a zero-recompile custom workspace.

## Why Atoll

Existing macOS notch utilities carry years of legacy compatibility layers, unused file shelves, dynamic layout animations that jitter on track switches, and polling loops that burn memory and CPU. Atoll starts clean for **macOS 27+** with Swift 6, SwiftUI, and AppKit:

- **Zero-Jitter Media Control** — Fixed expanded window geometry, background artwork downsampling, and monotonic-clock 1 Hz progress interpolation that stops immediately when paused or collapsed. Built for NetEase Cloud Music, Apple Music, Spotify, and any system media player via `mediaremote-adapter`.
- **External Display First** — First-class borderless `NSPanel` anchored at the top center of external displays. Collapses into a subtle 4pt translucent hairline when completely idle instead of a dead black bar.
- **Single-Page Minimal Home** — No bloated file shelf or empty calendar filler. Left 55%: real-time media control; right 45%: a monochrome 3-row live pulse fed by your agents.
- **Universal Agent Todo Protocol (`~/.atoll/`)** — Works with any AI agent on any Mac (Claude Code, Codex, Cursor, OpenClaw, Z3 Code, Antigravity). Install Atoll, copy one setup block to your agent, and it configures itself via MCP, CLI, or plain JSON files.
- **Zero-Recompile Custom Studio** — Slide from the minimal home view into your personal workspace. Drop declarative JSON specs into `~/.atoll/widgets/` to hot-load native SwiftUI cards (metrics, progress bars, countdowns, status lists, quick action buttons) without opening Xcode.

## Performance Budget

| Metric | Target |
| --- | --- |
| Resident memory (app + media helper) | < 35 MB RSS |
| Idle / collapsed CPU usage | ~0% (zero polling timers) |
| Track-switch window geometry shift | 0 pt (locked expanded frame) |
| Minimum OS | macOS 27.0+ (Apple Silicon / Swift 6) |

## Planned Repository Structure

```text
atoll/
├── App/                  # Window shell, multi-display geometry, lifecycle
├── Modules/
│   ├── Media/            # mediaremote-adapter bridge, artwork cache, 1 Hz clock
│   ├── Pulse/            # Top-3 agent pulse & DispatchSource file watcher
│   └── Studio/           # Full todo view & declarative native widget engine
├── AgentBridge/          # Standalone MCP server & `atoll` CLI
└── docs/
    ├── ARCHITECTURE.md   # Technical architecture & performance redlines
    ├── PROTOCOL.md       # Open ~/.atoll/ schema for all AI agents
    └── ROADMAP.md        # Phased delivery plan & exit criteria
```

## Documentation

- [Architecture & Performance Redlines](docs/ARCHITECTURE.md)
- [Universal Agent Protocol (`~/.atoll/`)](docs/PROTOCOL.md)
- [Delivery Roadmap](docs/ROADMAP.md)

## License

MIT License. See [LICENSE](LICENSE).
