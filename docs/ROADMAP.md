# Atoll Delivery Roadmap

## Phase 1 — Core Replacement for `boring.notch` (MVP)

**Goal**: Ship a daily-driver `Atoll.app` on macOS 27.2 that outperforms `boring.notch` on stability, smoothness, and memory—ready to uninstall `boring.notch`.

### Milestones
1. **NetEase Cloud Music Media Probe**
   - Verify `mediaremote-adapter` output fields and transport controls with NetEase Cloud Music on macOS 27.2.
   - Confirm exact behavior for `elapsedTime`, `timestamp`, `playbackRate`, artwork bytes, and rapid track skipping.
2. **SwiftPM Pure-CLI Project & Window Shell (Zero Xcode GUI)**
   - Swift 6 / macOS 27 SwiftPM package + CLI `.app` bundler & `codesign` script (`swift build` / `swift test` / `open Atoll.app`).
   - Multi-display borderless `NSPanel` with top-center anchors and crisp concave top ears (`6pt` collapsed / `10pt` expanded).
   - Pure empty obsidian default notch when idle (zero 4pt gray hairline, zero permanent orange dot); click-outside & `Esc` auto-collapse; zero focus stealing.
3. **Single-Island Dual-Mode — Music Page (`468×150pt` Locked)**
   - Locked expanded geometry (0 pt shift on track switch), airy layout, inline scrubbable progress bar, whisper-quiet low-saturation slow-breathing 6-bar spectrum.
   - Background thumbnail downsampling + generation-guarded cross-fade artwork; 1 Hz monotonic-clock progress (unmounted on collapse/pause → 0% idle CPU).
   - Balanced bottom-right task counter button (`≡ N`) + horizontal swipe / `←` `→` + whisper hairline pager.
4. **Single-Island Dual-Mode — Borderless Tasks Page (`468pt` Locked Width)**
   - Kernel `DispatchSource` watcher on `~/.atoll/todos.json`.
   - Borderless Raycast/Linear rows (`needs_you` soft amber wash; hover-only subtle highlight & chevron), adaptive height up to `224pt`, velvety bottom fade mask + trackpad inertial scrolling for 5–10+ items (order frozen during hover/scroll).
   - Contextual top-right live mini now-playing capsule (`16pt` art + title + mini spectrum) to spring back to Music in one click.
5. **Phase 1 Exit Criteria**
   - Total RSS < 35 MB (app + media helper) over 10-minute run.
   - 20 consecutive rapid track skips in NetEase Cloud Music with 0 window jitter.
   - Progress seconds stay synced within ±1 s while expanded and stop ticking when collapsed/paused.
   - Fluid 500ms height morph between Music ↔ Tasks with locked `468pt` width and instant click-outside collapse.

---

## Phase 2 — Universal Agent Bridge (MCP + CLI + Auto-Setup)

**Goal**: Make any AI agent on any Mac able to configure and drive Atoll in under 30 seconds.

### Milestones
1. Bundle standalone `atoll` CLI and `atoll-mcp` stdio MCP server.
2. Add Settings → **Copy Agent Setup** (generates ready-to-paste MCP/CLI/file onboarding instructions for Claude Code, Codex, Cursor, OpenClaw, Z3 Code, Antigravity).
3. Add optional local adapter syncing `~/.z3-code-dot/memory/TODOS.md` and live Z3 Code thread states into `~/.atoll/todos.json`.
4. Add interactive mark-done / write-back from the pulse list with atomic file locking.

---

## Phase 3 — Future Extensibility (Deferred Until Core Island Is Perfected)

**Goal**: Only after Phase 1 & 2 feel effortless as a daily driver, optionally add lightweight extensible surfaces without bloating the core Dynamic Island.

### Candidate Milestones
1. Optional declarative native widget cards hot-loaded from `~/.atoll/widgets/*.json` (kept strictly outside the core Music/Tasks experience).
2. Audio output quick-switcher via CoreAudio inside the Music card.
3. Built-in widget presets (system memory pressure, model quotas, PR CI status) on demand.
