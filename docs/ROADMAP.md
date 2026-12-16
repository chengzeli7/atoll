# Atoll Delivery Roadmap

## Phase 1 — Core Replacement for `boring.notch` (MVP)

**Goal**: Ship a daily-driver `Atoll.app` on macOS 27.2 that outperforms `boring.notch` on stability, smoothness, and memory—ready to uninstall `boring.notch`.

### Milestones
1. **NetEase Cloud Music Media Probe**
   - Verify `mediaremote-adapter` output fields and transport controls with NetEase Cloud Music on macOS 27.2.
   - Confirm exact behavior for `elapsedTime`, `timestamp`, `playbackRate`, artwork bytes, and rapid track skipping.
2. **Swift 6 / macOS 27 Project & Window Shell**
   - Multi-display borderless `NSPanel` with top-center anchors for both built-in notch and external displays.
   - Idle 4pt translucent hairline on external displays; smooth hover expand/collapse; zero focus stealing.
3. **Zero-Jitter Media Player**
   - Locked expanded frame geometry (0 pt shift on track switch).
   - Background thumbnail downsampling + generation-guarded cross-fade artwork.
   - 1 Hz monotonic-clock progress bar (unmounted on collapse/pause → 0% idle CPU).
4. **Right-Hand Monochrome Agent Pulse (v1)**
   - Kernel `DispatchSource` watcher on `~/.atoll/todos.json`.
   - Top-3 monochrome pulse list (`needs_you` → `working` → `waiting`), click-to-open action, `All quiet` empty state.
   - Pill-state urgent nudge animation (3 s expand → amber dot).
5. **Phase 1 Exit Criteria**
   - Total RSS < 35 MB (app + media helper) over 10-minute run.
   - 20 consecutive rapid track skips in NetEase Cloud Music with 0 window jitter.
   - Progress seconds stay synced within ±1 s while expanded and stop ticking when collapsed/paused.

---

## Phase 2 — Universal Agent Bridge (MCP + CLI + Auto-Setup)

**Goal**: Make any AI agent on any Mac able to configure and drive Atoll in under 30 seconds.

### Milestones
1. Bundle standalone `atoll` CLI and `atoll-mcp` stdio MCP server.
2. Add Settings → **Copy Agent Setup** (generates ready-to-paste MCP/CLI/file onboarding instructions for Claude Code, Codex, Cursor, OpenClaw, Z3 Code, Antigravity).
3. Add optional local adapter syncing `~/.z3-code-dot/memory/TODOS.md` and live Z3 Code thread states into `~/.atoll/todos.json`.
4. Add interactive mark-done / write-back from the pulse list with atomic file locking.

---

## Phase 3 — Custom Studio (Zero-Recompile Extensible Workspace)

**Goal**: Let the user or any agent add arbitrary native widgets and manage the full todo list without opening Xcode.

### Milestones
1. Smooth horizontal transition from Home View to **Custom Studio** (top-right icon + `⌘⇧A` global shortcut).
2. Full agent todo manager inside Studio (bucket filter, quick add, complete/undo, jump to source).
3. Declarative widget engine hot-loading `~/.atoll/widgets/*.json` (`metric`, `progress`, `status_list`, `countdown`, `action_bar`, `text`) with per-widget error isolation and explicit `shell` command trust prompts.
4. Built-in widget presets gallery (system memory pressure, model quotas, PR CI status, focus timer).
