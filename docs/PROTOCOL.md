# Atoll Universal Agent Protocol (v1)

Atoll is designed so **any AI agent on any computer**—Claude Code, Codex, Cursor, OpenClaw, Z3 Code, Antigravity, or custom scripts—can read and update your persistent todo list and custom widgets with zero vendor lock-in.

## 1. Local Directory Layout (`~/.atoll/`)

```text
~/.atoll/
├── todos.json              # Canonical agent-managed todo & live pulse state
├── widgets/                # Declarative custom native widgets (one JSON per widget)
│   ├── 01-quotas.json
│   └── 02-quick-actions.json
├── config.json             # Local user preferences (display, hotkeys, accent)
└── AGENT_SETUP.md          # Auto-generated copyable onboarding guide for any AI agent
```

### Atomic Write Rule
Writers MUST write to `<target>.tmp.<pid>` in the same directory and `rename(2)` onto the target file. Atoll watches directory events via `DispatchSource` and reloads within < 100 ms without polling.

---

## 2. Todo & Live Pulse Schema (`~/.atoll/todos.json`)

```json
{
  "schemaVersion": 1,
  "updatedAt": "2026-12-16T17:30:00+08:00",
  "items": [
    {
      "id": "T141",
      "title": "Dynamic Opening tech plan & Linear breakdown",
      "bucket": "working",
      "status": "Planning",
      "source": "z3-code",
      "priority": 2,
      "progress": 0.45,
      "dueAt": null,
      "action": {
        "type": "deeplink",
        "label": "Open thread",
        "target": "t3code://threads/..."
      },
      "updatedAt": "2026-12-16T17:24:00+08:00"
    }
  ]
}
```

### Field Reference

| Field | Type | Description |
| --- | --- | --- |
| `id` | `string` | Stable unique identifier (e.g. `T141`, `PR-2093`, or UUID) |
| `title` | `string` | Concise human-readable title (recommended ≤ 36 chars for 1-line pulse) |
| `bucket` | `enum` | `needs_you` (amber, top priority), `working` (blue), `waiting` (muted), `done` |
| `status` | `string?` | Short 2–6 char status tag (e.g. `Review`, `18:00`, `CI Green`) |
| `source` | `string?` | Originating agent or system (`claude-code`, `codex`, `z3-code`, `openclaw`, `manual`) |
| `priority` | `integer?` | `1` (urgent) to `4` (low); ties sort by `updatedAt` descending |
| `progress` | `number?` | Optional `0.0...1.0` live progress for active agent tasks |
| `dueAt` | `ISO8601?` | Optional deadline; triggers countdown badge when within 60 minutes |
| `action` | `object?` | `type`: `deeplink` \| `url` \| `shell` \| `none`; `target`: destination string |

### Home Pulse Projection Rule
Atoll's expanded Home View automatically displays the **top 3 non-`done` items** ordered by:
1. `bucket` (`needs_you` > `working` > `waiting`)
2. Imminent `dueAt` (within 60 minutes promoted alongside `needs_you`)
3. `priority` ascending, then `updatedAt` descending

---

## 3. Declarative Custom Widget Schema (`~/.atoll/widgets/*.json`)

Drop any valid `.json` file into `~/.atoll/widgets/` to immediately render a native SwiftUI card inside Atoll's **Custom Studio** page—zero Xcode compilation required.

```json
{
  "schemaVersion": 1,
  "id": "quotas",
  "title": "Model Quotas",
  "order": 10,
  "span": "half",
  "blocks": [
    { "type": "metric", "label": "Kaon Today", "value": "$1.31", "sub": "/ $200", "tone": "ok" },
    { "type": "progress", "label": "Codex Weekly", "value": 0.95, "detail": "95% left", "tone": "info" },
    {
      "type": "action_bar",
      "actions": [
        { "label": "Refresh", "type": "shell", "target": "~/.local/bin/refresh-quotas", "confirm": false },
        { "label": "Open Z3", "type": "url", "target": "http://127.0.0.1:5733" }
      ]
    }
  ]
}
```

### Supported Native Block Types (v1)
- `metric` — Label, bold tabular value, optional secondary suffix, optional status tone (`neutral` / `ok` / `warn` / `error` / `info`)
- `progress` — Label, `0.0...1.0` fill bar, optional right-aligned detail text
- `status_list` — Compact rows with colored dot, label, right-aligned monospace value, optional click action
- `countdown` — Live local countdown to an ISO-8601 `targetAt` timestamp (0 polling when collapsed)
- `action_bar` — Row of native buttons supporting `url`, `deeplink`, or allowlisted `shell` commands
- `text` — Short muted note or status summary (max 3 lines)

### Security Guardrail for `shell` Actions
- `shell` actions NEVER auto-execute on file load or hover; they run strictly on explicit user click.
- Commands require an opt-in trust toggle in Atoll Settings (default: prompt once per command hash before first execution).

---

## 3a. Alert Schema (`~/.atoll/alerts.json`)

Short notices from Z3 Code, Feishu bridges or scripts. Atoll watches it with the same directory source as `todos.json`, so follow the atomic write rule. The file may hold one alert object, an array of alerts, or `{"alerts": [...]}`.

```json
[
  {"id": "z3-run-42", "source": "z3", "priority": "interrupt", "title": "需要你拍板",
   "summary": "Atoll 通知方案等你确认", "url": "https://example.com/run/42", "createdAt": "2026-12-17T03:50:00Z"},
  {"id": "feishu-msg-9", "source": "feishu", "priority": "quiet", "title": "王五：周会纪要已更新",
   "summary": "请在周四前补充", "url": "https://applink.feishu.cn/client/chat/open?openChatId=oc_x", "createdAt": 1797479400000}
]
```

| Field | Required | Notes |
|---|---|---|
| `id` | yes | Unique per alert. Atoll suppresses repeats within a session. A quiet alert may be promoted to an interrupt once with the same id. |
| `title` | yes | Short title. |
| `source` | no | `z3` or `feishu` pick an icon. Other names get a neutral bell. |
| `priority` | no | `interrupt` or `quiet`. Defaults to `quiet`. |
| `summary` | no | One plain sentence. |
| `url` | no | HTTP(S) with a host or an app deep link. `file`, `data`, `javascript` are dropped. |
| `createdAt` | no | ISO 8601, Unix seconds or Unix milliseconds. Orders unread items. |

- `interrupt`: the closed island widens into a capsule for 2.5 s. Hover pauses, leaving dismisses after 0.4 s, a click opens `url`. Interrupts older than 10 minutes are dropped without showing.
- `quiet`: a dot on the expanded Unread tab. The tab always opens, even with zero alerts. The collapsed island stays unchanged. Leaving the unread page clears only alerts whose title and summary remained fully visible for at least 0.8 seconds continuously. Opening one removes it immediately. 清空未读 removes all current quiet alerts without opening links or consuming pending interrupts. Coordinate changes to the file with an exclusive flock on `~/.atoll/.alerts.lock` across the full read-modify-write.
- Atoll deletes shown or opened alerts from the file and keeps no read history. Producers may remove an entry to retract it.

---

## 4. Universal Agent Onboarding (3 Integration Paths)

Atoll provides a **one-click "Copy Agent Setup"** button inside Settings that copies a concise prompt containing:

1. **MCP Server (`atoll-mcp`, preferred)** — Standard stdio MCP server bundled with Atoll exposing:
   - `atoll_todo_list`, `atoll_todo_upsert`, `atoll_todo_complete`, `atoll_todo_delete`
   - `atoll_widget_upsert`, `atoll_widget_delete`
   - `atoll_pulse_nudge` (trigger a 3-second subtle pill notification)
2. **CLI (`atoll`)** — Lightweight binary symlinked to `~/.local/bin/atoll`:
   - `atoll todo add --id T142 --bucket needs_you --title "Approve release"`
   - `atoll todo done T142`
   - `atoll widget set quotas ./quotas.json`
3. **Direct File Write Fallback** — For agents without MCP or CLI permissions, direct atomic JSON write to `~/.atoll/todos.json` or `~/.atoll/widgets/*.json`.
