<p align="center">
  <img src="Assets/app-icon.png" width="120" height="120" alt="PortPup Watchdog" />
</p>

<h1 align="center">PortPup (看门狗)</h1>

<p align="center">
  <strong>An ultra-lightweight (~630 KB), native macOS menu bar port manager.</strong><br/>
  See what is really running behind every <code>node</code>, <code>bun</code>, <code>python</code>, and app port — without 250 MB runtimes.
</p>

<p align="center">
  <a href="https://xiaokarepo.github.io/PortPup/">Website</a> · <a href="README.md">简体中文</a> · <a href="README.en.md">English</a>
</p>

<p align="center">
  <a href="https://github.com/xiaokaRepo/PortPup/releases"><img src="https://img.shields.io/github/v/release/xiaokaRepo/PortPup?color=22C55E&label=Release" alt="Latest Release" /></a>
  <a href="https://github.com/xiaokaRepo/PortPup/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/xiaokaRepo/PortPup/ci.yml?branch=main&label=CI" alt="CI" /></a>
  <img src="https://img.shields.io/badge/macOS-13.0%2B-000000?logo=apple&logoColor=white" alt="macOS 13+" />
  <img src="https://img.shields.io/badge/App%20Size-~630%20KB-22C55E" alt="App Size ~630 KB" />
  <img src="https://img.shields.io/badge/License-MIT-A855F7" alt="MIT License" />
</p>

<p align="center">
  <a href="https://xiaokarepo.github.io/PortPup/"><img src="Assets/demo.gif" width="84%" alt="PortPup Interactive Demo" /></a>
</p>

<p align="center">
  <a href="https://xiaokarepo.github.io/PortPup/"><strong>👉 Try the Live Interactive Watchdog Simulator</strong></a>
</p>

<p align="center">
  <img src="Assets/screenshot-list.jpg" width="46%" alt="PortPup Port List" />
  &nbsp;&nbsp;
  <img src="Assets/screenshot-detail.jpg" width="46%" alt="PortPup Process Inspector" />
</p>

---

## Features

| Metric | Typical Port Tools | **PortPup** |
| :--- | :--- | :--- |
| **App Size** | 120 – 255 MB | **~630 KB** (arm64 binary ~280 KB) |
| **Idle RAM** | 80 – 150 MB | **~15 – 25 MB** (destroys popover views on close) |
| **Idle CPU** | Background `lsof` polling | **0%** (scans via native `libproc` only when open) |
| **Runtime Context** | Often just `Node · PID` | Resolves **`process.title`**, **script-path `package.json`**, **framework tags**, & **PPID tree** |

- **Deep Process Resolution**: Reads Darwin `libproc` & `sysctl` directly to identify `Next.js`, `Vite`, `NestJS`, `MCP`, `FastAPI`, `Django`, `.app` Helper sidecars, and custom `process.title`.
- **Developer Workflow Boosters**:
  - **Real LAN IP Copy**: Automatically detects your Mac's local IP (`192.168.x.x`) for `0.0.0.0` / `::` endpoints for instant mobile testing.
  - **Pin to Top & `NEW` Badge**: Pin frequently watched services to the top; processes started within 2 minutes show a `NEW` tag.
  - **One-Click Actions**: Open in Browser, Copy Command, Reveal in Finder, Open in Terminal (Ghostty / Warp / iTerm2 / Terminal), Hide noisy ports, Graceful `SIGTERM`, and two-click `SIGKILL`.
  - **Zero-Bloat Tunnel Detection**: Detects locally installed `tailcat`, `cloudflared`, `Tailscale`, or `ngrok` on demand and surfaces a one-click Terminal launch menu inside port details—with zero bundled binaries and zero clutter when not installed.
  - **Quick Filters & Shortcuts**: Filter by **All / Dev / LAN / Apps**; `⌘F` search, `⌘R` refresh, `Esc` clear/close.
- **Native macOS Integration**: Launch at Login, bilingual UI (简体中文 / English), monochrome or colorful Watchdog icon, and optional menu bar port count.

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
