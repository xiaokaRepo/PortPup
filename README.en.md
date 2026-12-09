<p align="center">
  <img src="Assets/app-icon.png" width="120" height="120" alt="PortPup Watchdog" />
</p>

<h1 align="center">PortPup (看门狗)</h1>

<p align="center">
  <strong>An ultra-lightweight (~780 KB), native macOS Liquid Glass menu bar port manager.</strong><br/>
  See the real project or Docker container behind every <code>node</code>, <code>bun</code>, <code>python</code>, and app port — without 250 MB runtimes.
</p>

<p align="center">
  <a href="https://xiaokarepo.github.io/PortPup/">Website</a> · <a href="README.md">简体中文</a> · <a href="README.en.md">English</a>
</p>

<p align="center">
  <a href="https://github.com/xiaokaRepo/PortPup/releases"><img src="https://img.shields.io/github/v/release/xiaokaRepo/PortPup?color=22C55E&label=Release" alt="Latest Release" /></a>
  <a href="https://github.com/xiaokaRepo/PortPup/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/xiaokaRepo/PortPup/ci.yml?branch=main&label=CI" alt="CI" /></a>
  <img src="https://img.shields.io/badge/macOS-13.0%2B-000000?logo=apple&logoColor=white" alt="macOS 13+" />
  <img src="https://img.shields.io/badge/App%20Size-~780%20KB-22C55E" alt="App Size ~780 KB" />
  <img src="https://img.shields.io/badge/License-MIT-A855F7" alt="MIT License" />
</p>

<p align="center">
  <a href="https://xiaokarepo.github.io/PortPup/"><img src="Assets/demo.gif" width="84%" alt="PortPup Interactive Demo" /></a>
</p>

<p align="center">
  <a href="https://xiaokarepo.github.io/PortPup/"><strong>👉 Try the Live Interactive Watchdog Simulator</strong></a>
</p>

<p align="center">
  <img src="Assets/screenshot-list.jpg" width="46%" alt="PortPup Obsidian Liquid Glass HUD" />
  &nbsp;&nbsp;
  <img src="Assets/screenshot-detail.jpg" width="46%" alt="PortPup Process Inspector" />
</p>

---

## Features

| Metric | Typical Port Tools | **PortPup** |
| :--- | :--- | :--- |
| **App Size** | 120 – 255 MB | **~780 KB** (arm64 binary 432 KB) |
| **Idle Footprint** | 80 – 150 MB | **~12 MB** (destroys HUD views on close) |
| **Idle CPU** | Background `lsof` polling | **0%** (scans via native `libproc` only when open) |
| **Runtime Context** | Often just `Node · PID` | Resolves **`process.title`**, **`package.json`**, **Docker containers**, &amp; **active conns** |

- **Obsidian Liquid Glass HUD**: Pin the floating HUD on top (`📌`), view live port ratio bar, LAN IP card, and active connection badges (`N conn`).
- **Deep Process & Docker Mapping**: Reads Darwin `libproc`, `sysctl`, and local Docker / OrbStack / Colima UNIX sockets directly to expose frameworks, container names/images, and `TSI_S_ESTABLISHED` connections.
- **Toggle Everything on Demand**: Independently toggle Docker mapping, active connections badge, Port/RAM/Newest sort pill, two-click Batch Stop Dev (skips pinned services), custom searchable service notes, `⌥ + Click` focus shortcut, and menu bar stats.
- **Zero-Bloat Tunnel Detection**: Detects locally installed `tailcat`, `cloudflared`, `Tailscale`, or `ngrok` and launches sharing commands in Terminal in one click — zero bundled binaries when unused.
- **Keyboard-First Workflow**: `⌘F` search (supports `:3000` &amp; custom notes), `⌘1`–`⌘4` filters, `⌘P` pin HUD, `⌘R` refresh, `Esc` clear/close.

---

## Installation

### Homebrew (Recommended)

```bash
brew tap xiaokaRepo/portpup https://github.com/xiaokaRepo/PortPup
brew install --cask portpup
```

Upgrade or uninstall:

```bash
brew upgrade --cask portpup
brew uninstall --cask portpup
```

### Download Release

Download from [**Releases**](https://github.com/xiaokaRepo/PortPup/releases):
- `PortPup-vX.Y.Z-macos-arm64.zip` (Apple Silicon — smallest build)
- `PortPup-vX.Y.Z-macos-universal.dmg` (Apple Silicon + Intel)

Drag `PortPup.app` to `/Applications`. If Gatekeeper warns on first launch, right-click → **Open**, or run `xattr -cr /Applications/PortPup.app`.

### Build from Source

```bash
git clone https://github.com/xiaokaRepo/PortPup.git
cd PortPup
./scripts/build_app.sh --arch arm64   # or --arch universal
cp -R dist/PortPup.app /Applications/ && open /Applications/PortPup.app
```

---

## License

[MIT](LICENSE)
