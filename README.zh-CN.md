<p align="center">
  <img src="Assets/AppIcon.svg" width="96" height="96" alt="Atoll 图标">
</p>

<h1 align="center">Atoll</h1>

<p align="center">
  <strong>面向 macOS 27+ 的极简零抖动灵动岛</strong><br>
  在同一块液态黑刘海中融合克制的媒体控制、通用 AI Agent 任务面板与即看即走的轻量提醒。
</p>

<p align="center">
  <a href="README.md">English</a> · 简体中文
</p>

<p align="center">
  <a href="https://www.apple.com/macos/"><img src="https://img.shields.io/badge/macOS-27%2B-000000?style=flat-square" alt="macOS 27+"></a>
  <a href="https://www.swift.org/"><img src="https://img.shields.io/badge/Swift-6-F05138?style=flat-square" alt="Swift 6"></a>
  <a href="#快速开始"><img src="https://img.shields.io/badge/Arch-Apple%20Silicon-555555?style=flat-square" alt="Apple Silicon"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-2ea44f?style=flat-square" alt="MIT 协议"></a>
</p>

<p align="center">
  <img src="Assets/demo.gif" width="960" alt="Atoll 演示：收起态播放、轻提示胶囊、音乐 / Agent 任务 / 设置三页，最后收回并显示未读铃铛">
</p>

完全基于 Swift 6 与 AppKit 纯 CLI（SwiftPM）构建，无需 Xcode GUI，零轮询定时器，无冗余杂项。

---

## 核心特性

- **原生硬件刘海轮廓** — 无论内置刘海屏还是外接显示器，均保持纯黑 MacBook Pro 刘海曲线与清晰凹耳（收起 `6pt` / 展开 `10pt`）。空闲时回归干净黑岛；展开尺寸锁定 `572 × 172 pt`，切歌零抖动。
- **克制的媒体控制与多源智能仲裁** — 基于 `mediaremote-adapter` 支持网易云音乐、Apple Music、Spotify 与浏览器媒体。网易云音乐常驻主位，播放网页临时视频时自动暂停网易云，支持后台同步网易云红心，无播放时呈现静谧暗黑空态。
- **通用 AI Agent 任务协议（`~/.atoll/todos.json`）** — 与具体 Agent 解耦，适配 Claude Code、Codex、Cursor 或任意本地脚本。原子写入 JSON 文件即可通过 `DispatchSource` 零轮询毫秒级同步到灵动岛；任务行按真实标签字体测宽排布状态列与来源列，既把可用空间留给标题，也让右侧辅助信息紧凑右对齐、空项不留冗余间距。
- **即看即走的轻量提醒（`~/.atoll/alerts.json`）** — 无已读历史负担的克制提醒通道：
  - `interrupt`（打断提醒）：在收起态横向平滑撑开 2.5 秒胶囊轻提示，鼠标悬停暂停倒计时，移开 0.4 秒收起，点击直达链接。
  - `quiet`（静默提醒）：仅在收起态叠加单个极简小铃铛与未读计数，点开即看、看完即消。
- **按需本机状态监控与内存吃紧提醒** — 设置页默认直达「本机」，展示 CPU、内存压力、Swap、磁盘、电池、热状态、开机时长与 Top 3 内存占用应用；仅在页面可见时于后台每 2 秒采样并在重开时沿用上次 CPU 读数避免闪 `0%`，同时配合零轮询内核内存压力提醒。
- **固定本地签名与极低资源占用** — 复刻固定本地自签名证书，重编更新不丢 macOS 辅助功能权限；目标常驻内存 `< 35 MB`、空闲 CPU `~0%`。

---

## 性能预算

| 指标 | 目标 |
| --- | --- |
| 常驻内存（主程序 + 媒体辅助进程） | < 35 MB RSS |
| 空闲 / 收起态 CPU 占用 | ~0%（零轮询定时器） |
| 切歌窗口几何偏移 | 0 pt（锁定展开尺寸） |
| 最低系统与架构 | macOS 27.0+ · Apple Silicon · Swift 6 |

---

## 快速开始

需要 Apple Silicon Mac、**macOS 27.0+** 及 Swift 6.4 命令行工具链：

```sh
swift test -j 2
./Scripts/build-app.sh
open build/Atoll.app
```

- 首次构建时，`Scripts/build-app.sh` 会自动下载固定版本的 [mediaremote-adapter v0.9.1](https://github.com/ungive/mediaremote-adapter/tree/v0.9.1) 源码、校验 SHA-256、使用 Clang 编译动态库并内置其 BSD 许可证。
- 本地签名默认复用 `~/Library/Application Support/Atoll/Signing` 下的专用证书（仅导入临时钥匙串签名，不修改系统信任配置）；如需使用自有证书，可设置环境变量 `ATOLL_SIGNING_IDENTITY`。
- 如需写入示例 Agent 任务列表到 `~/.atoll/todos.json`：

```sh
./Scripts/seed-demo-todos.sh          # 文件不存在时写入示例
./Scripts/seed-demo-todos.sh --force  # 强制覆盖现有文件
```

---

## 交互与设置

- **展开与收起** — 鼠标移至屏幕顶部中央刘海自动展开；移出 180 ms 收起，点击岛外区域或按 `Esc` 立即收起。
- **页面切换** — 下滑按「音乐 → Agent 任务 → 设置 → 音乐」三页循环，上滑反向切换；长列表滚到顶或底后，再滑一次才翻页。横滑仍可在音乐和任务间切换，右侧竖栏可直达各页。再次展开会记住上次停留的页面（含设置页；手动切换前有播放默认进音乐，否则进任务）。设置默认打开「本机」，再次点击齿轮可返回进入设置前的页面。
- **设置项（`~/.atoll/config.json`）** — 支持切换收起态是否显示播放信息（`showPlaybackWhenCollapsed`，默认开启）、外部媒体播放时自动暂停网易云（`pauseNetEaseForExternalMedia`，默认开启）及查看辅助功能权限状态。
- **本机状态（设置 → 本机）** — 显示 CPU、内存已用 / 总量、系统内存压力与 `memory_pressure` 同口径的空闲百分比（低于 25% 标黄）、Swap、系统盘可用空间、电池、热状态、开机时长，以及估算驻留内存最多的 3 个进程组。仅在该分段可见时于后台每 2 秒采样一次，离开即停；重开时先保留上次 CPU 读数直到拿到新差值，避免瞬间闪 `0%`。
- **内存吃紧提醒** — 基于内核内存压力事件源（零轮询、后台采样）：内核报告内存压力且空闲低于 25% 时给出静默铃铛，压力严重或空闲低于 10% 时弹出 2.5 秒胶囊；同类提醒 15 分钟内最多一次，压力恢复正常后自动撤回未读与过期胶囊。点开提醒直接跳到本机状态且不覆盖上次记忆的页面。开关在本机分段右上角（`memoryPressureAlerts`，默认开启）。
- **后台红心同步** — 点击红心会在后台触发网易云菜单栏收藏并校验结果（需授予辅助功能权限；Apple Music 通过 AppleScript 自动化同步）。

---

## 开放本地协议（`~/.atoll/`）

Atoll 通过 `DispatchSource` 监听 `~/.atoll/` 目录（零轮询）。写入文件时请始终采用原子替换（同目录写临时文件后 `rename`）。

### Agent 任务（`~/.atoll/todos.json`）

完整字段规范见 [docs/PROTOCOL.md](docs/PROTOCOL.md)，任意 AI Agent 或自动化脚本均可写入待办状态、优先级与可点击的 `http(s)` 或应用深链。

### 轻量提醒（`~/.atoll/alerts.json`）

支持写入单个对象、对象数组或 `{"alerts": [...]}`：

```json
[
  {
    "id": "build-42",
    "source": "agent",
    "priority": "interrupt",
    "title": "构建完成",
    "summary": "发布候选包已通过全部检查",
    "url": "https://example.com/runs/42",
    "createdAt": "2026-12-17T06:00:00Z"
  },
  {
    "id": "inbox-9",
    "source": "chat",
    "priority": "quiet",
    "title": "新的评审意见",
    "summary": "PR #128 收到 2 条新评论",
    "url": "https://example.com/pulls/128",
    "createdAt": 1797487200000
  }
]
```

- **必填字段**：`id`、`title`；`priority` 默认为 `quiet`。
- **`createdAt`**：支持 ISO 8601 时间字符串、Unix 秒或毫秒时间戳；超过 10 分钟的 `interrupt` 提醒会自动丢弃不再打断。
- **`url`**：支持带主机的 `http(s)` 链接与常见应用深链（自动拦截 `file:`、`data:` 与脚本协议）。
- **生命周期**：未读页中，标题和摘要连续完整显示 0.8 秒即算看过。浏览时列表保持原位，收起、切页或关闭时统一清除看过的提醒。点击单条和「清空未读」仍立即生效。已处理的提醒会从 `alerts.json` 删除，直接删除文件中的条目也可撤回提醒。

---

## 实机被动校验

在播放音乐期间可运行 30 秒被动检查（中途切歌，用于验证窗口框架零偏移）：

```sh
ATOLL_LIVE_BUNDLE="$PWD/build/Atoll.app" swift test -j 2 --filter liveEvents
```

---

## 仓库结构

```text
atoll/
├── App/                  # 窗口壳层、多屏几何、音乐/任务/设置/未读面板 UI
├── Modules/
│   ├── Alerts/           # 轻量提醒协议、过期过滤与原子存储
│   ├── Media/            # 媒体事件解码、多源仲裁与单调时钟
│   ├── System/           # 本机状态采样、格式化与内存提醒策略
│   ├── Tasks/            # 待办协议、排序、真实字体测宽行布局与 DispatchSource 监听
│   └── Geometry.swift    # 刘海轮廓与锁定尺寸计算
├── Tests/                # 单元测试、渲染、交互、提醒与实机被动检查
├── Assets/               # AppIcon.svg，本地经 AppKit 光栅化
├── Scripts/              # 纯 CLI 构建、.app 打包、本地签名与示例脚本
└── docs/
    ├── ARCHITECTURE.md   # 架构设计与性能红线
    ├── PROTOCOL.md       # 开放 ~/.atoll/ 协议规范
    └── ROADMAP.md        # 分阶段路线图
```

---

## 更多文档

- [架构设计与性能红线](docs/ARCHITECTURE.md)
- [通用 Agent 本地协议（`~/.atoll/`）](docs/PROTOCOL.md)
- [分阶段路线图](docs/ROADMAP.md)

## 开源协议

MIT License，详见 [LICENSE](LICENSE)。
