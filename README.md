# Atoll

A whisper-quiet, zero-jitter Dynamic Island and universal AI agent command surface for macOS 27.

Atoll sits at the top edge of both built-in notch displays and external monitors—pairing an airy, zero-jitter media player with an open, agent-agnostic live task surface inside a single liquid-black Dynamic Island.

## Why Atoll

Existing macOS notch utilities carry years of legacy compatibility layers, unused file shelves, dynamic layout animations that jitter on track switches, and polling loops that burn memory and CPU. Atoll starts clean for **macOS 27+** with Swift 6, SwiftUI, and AppKit (built purely via SwiftPM CLI—no Xcode GUI required):

- **Single-Island Dual-Mode (572 × 172 pt)** — A fixed right rail keeps both destinations under the pointer. Music pairs a 124 pt cover with inline progress, a white playback control and a spectrum tinted by the cover. The task list keeps its own vertical scrolling and fades at the bottom.
- **Authentic Hardware Notch Silhouette** — Both built-in and external displays always preserve a pure-black MacBook Pro notch profile with crisp concave top ears (`6pt` collapsed / `10pt` expanded). When idle, it stays a clean empty obsidian notch—no gray hairline strip and no permanent orange privacy-like dot. Clicking anywhere outside the island (or pressing `Esc`) collapses it smoothly.
- **Zero-Jitter Media Control** — Fixed expanded frame geometry, background artwork downsampling, whisper-quiet low-saturation slow-breathing four-bar spectrum, and monotonic-clock 1 Hz progress interpolation that stops immediately when paused or collapsed. Built for NetEase Cloud Music, Apple Music, Spotify, and any system media player via `mediaremote-adapter`.
- **Universal Agent Todo Protocol (`~/.atoll/`)** — Works with any AI agent on any Mac (Claude Code, Codex, Cursor, OpenClaw, Z3 Code, Antigravity). Install Atoll, share the open protocol schema with your agent, and it updates `~/.atoll/todos.json` directly via CLI, MCP, or atomic JSON writes.
- **Extensible Later (Phase 3)** — Custom declarative widgets (`~/.atoll/widgets/*.json`) remain supported in the open protocol for future expansion once the core Dynamic Island reaches daily-driver perfection.

## Performance Budget

| Metric | Target |
| --- | --- |
| Resident memory (app + media helper) | < 35 MB RSS |
| Idle / collapsed CPU usage | ~0% (zero polling timers) |
| Track-switch window geometry shift | 0 pt (locked expanded frame) |
| Minimum OS | macOS 27.0+ (Apple Silicon / Swift 6) |

## Run Phase 1 locally

On Apple Silicon with macOS 27+ and the Swift 6.4 command-line toolchain, run from this checkout:

```sh
~/.local/bin/ze-heavy-guard -- swift test -j 2
Scripts/build-app.sh
open build/Atoll.app
```

The build script acquires the local heavy-task guard itself. The first build downloads the pinned [mediaremote-adapter v0.9.1](https://github.com/ungive/mediaremote-adapter/tree/v0.9.1) source, checks its SHA-256, compiles it with Clang and includes the BSD license. No CMake or Xcode GUI is needed. For local builds the script reuses an Atoll-specific signing certificate in `~/Library/Application Support/Atoll/Signing`. Keep this private directory on the build machine. The PKCS#12 file relies on local filesystem permissions and is imported into a temporary keychain only for signing. No system trust settings are changed. Set `ATOLL_SIGNING_IDENTITY` to use an existing code-signing identity instead.

Hover at the top center to expand. Move out for 180 ms to collapse, or click outside immediately. Click the right rail icons or swipe horizontally to switch pages. Scroll down from music to open tasks. After reaching the top of the list, pause and scroll up again to return to music. Global keyboard shortcuts are passive events subject to macOS accessibility permissions. The foreground app can also receive those keys.

Use the gear at the bottom of the rail for playback visibility, automatic pause and Accessibility status. Click the gear again to return to the previous page. Collapsing the island always leaves settings. The context menu shares the same visibility setting. Wheel gestures switch between music and tasks and never leave settings. Atoll defaults to showing playback and atomically saves the setting as `showPlaybackWhenCollapsed` in `~/.atoll/config.json`. Automatic pause defaults to on and is stored as `pauseNetEaseForExternalMedia`. Other configuration keys are preserved.

When another player starts, NetEase keeps the first slot. The second slot shows the system media source, which may identify the browser instead of the website. With automatic pause and Accessibility enabled, Atoll presses only the NetEase Pause menu item. Use the play control in the first slot to pause the active second source and resume NetEase. Closing a video does not resume music. Other transport commands are disabled on inactive sessions.

The NetEase heart presses the running player's favorite menu item in the background and checks the result after 200 ms. The open music page refreshes the state every 1.75 seconds. An untrusted build shows a settings button inside the island. The same action is in the context menu. It reveals the running app in Finder and opens Accessibility settings. After migrating from an ad hoc build, remove the stale Atoll entry if necessary and drag the selected app into the list. Click the heart again to retry. Apple Music uses AppleScript and may request Automation permission. Other players need to advertise a favorite command.

Z3 Code, Feishu bridges and scripts can drop notices into `~/.atoll/alerts.json`. Atoll watches the same folder as `todos.json`, without polling, so replace the file atomically (write a temporary file, then rename). The file holds one alert object, an array, or `{"alerts": [...]}`:

```json
[
  {"id": "z3-run-42", "source": "z3", "priority": "interrupt", "title": "需要你拍板",
   "summary": "Atoll 通知方案等你确认", "url": "https://example.com/run/42", "createdAt": "2026-12-17T03:50:00Z"},
  {"id": "feishu-msg-9", "source": "feishu", "priority": "quiet", "title": "王五：周会纪要已更新",
   "summary": "请在周四前补充", "url": "https://applink.feishu.cn/client/chat/open?openChatId=oc_x", "createdAt": 1797479400000}
]
```

`id` and `title` are required. `priority` defaults to `quiet`. `createdAt` accepts ISO 8601 or Unix seconds or milliseconds. `url` accepts HTTP(S) links with a host and app deep links. File, data and script schemes are dropped. An `interrupt` alert briefly widens the closed island into a capsule for 2.5 seconds. Hover pauses it, leaving dismisses it after 0.4 seconds, and a click opens the link. A `quiet` alert only adds a small bell with a count on the closed island. Click the bell to list unread alerts. Opening one removes it. Atoll removes shown or opened alerts from the file and keeps no read history. Interrupts older than 10 minutes are dropped without showing. Removing an entry from the file retracts it.

Run `Scripts/seed-demo-todos.sh` to add eight local examples only when the file is absent. The explicit `--force` flag replaces it. Phase 1 opens HTTP(S) links and app deep links on click. Shell actions, MCP, the standalone CLI and widgets are outside this build.

To run a passive check against an active media session, use the command below and change songs during the 30-second capture. It checks the AppKit frame without putting a second window on screen.

```sh
ATOLL_LIVE_BUNDLE="$PWD/build/Atoll.app" ~/.local/bin/ze-heavy-guard -- swift test -j 2 --filter liveEvents
```

## Repository Structure

```text
atoll/
├── Assets/               # AppIcon.svg, rasterized locally with AppKit
├── App/                  # Window shell, multi-display geometry, lifecycle
├── Modules/
│   ├── Media/            # Media event decoding and monotonic playback clock
│   └── Tasks/            # Todo protocol, ordering and DispatchSource file watcher
├── Tests/                # Data, panel, rendering and opt-in live media checks
├── Scripts/              # Pure CLI build, .app bundle assembly & local codesign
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
