<p align="center">
  <img src="Assets/app-icon.png" width="128" height="128" alt="PortPup Icon" />
</p>

<h1 align="center">PortPup</h1>

<p align="center">
  <strong>An ultra-lightweight (~650 KB), native macOS menu bar port manager with a playful line-puppy icon.</strong><br/>
  See what is really running behind every <code>node</code>, <code>bun</code>, <code>python</code>, and app port — without Electron or 250 MB runtimes.
</p>

<p align="center">
  <a href="README.md">English</a> · <a href="README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <a href="https://github.com/xiaokaRepo/PortPup/releases"><img src="https://img.shields.io/github/v/release/xiaokaRepo/PortPup?color=22C55E&label=Release" alt="Latest Release" /></a>
  <a href="https://github.com/xiaokaRepo/PortPup/actions/workflows/ci.yml"><img src="https://github.com/xiaokaRepo/PortPup/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
  <img src="https://img.shields.io/badge/macOS-13.0%2B-000000?logo=apple&logoColor=white" alt="macOS 13+" />
  <img src="https://img.shields.io/badge/Swift-Pure%20AppKit-F05138?logo=swift&logoColor=white" alt="Pure Swift AppKit" />
  <img src="https://img.shields.io/badge/App%20Size-~650%20KB-22C55E" alt="App Size ~650 KB" />
  <img src="https://img.shields.io/badge/Idle%20CPU-0%25-3B82F6" alt="0% Idle CPU" />
  <img src="https://img.shields.io/badge/License-MIT-A855F7" alt="MIT License" />
</p>

---

<p align="center">
  <img src="Assets/menubar-preview.png" width="440" alt="PortPup Menu Bar Icon Preview" /><br/>
  <sub>Menu bar icon crafted following the Kubai Line 24×24 spec — idle, click chew animation, and optional colorful mode.</sub>
</p>

---

## Why PortPup?

Most local port managers either bundle heavy web/Node runtimes (100–250 MB on disk, 100+ MB idle RAM) or only show generic `node · PID 27996` labels when a daemon or global script isn't started inside a repo root.

| Metric | Typical Bundled / Electron Port Tools | **PortPup** |
| :--- | :--- | :--- |
| **App Bundle Size** | 120 – 255 MB | **~650 KB** (arm64 executable ~280 KB) |
| **Idle Memory** | 80 – 150 MB | **~15 – 25 MB** (destroys popover views on close) |
| **Idle CPU** | Background `lsof` polling | **0.0%** (scans via native `libproc` only when open) |
| **Node / Bun / Python Context** | Often just `Node · PID` | Resolves **`process.title`**, **script-path `package.json`**, **`cwd`**, **framework tags**, & **PPID tree** |
| **Dependencies** | Electron / Node.js / `lsof` | **Zero external dependencies** (pure Swift + Darwin `libproc`) |

---

## Features

- **Deep Service & Runtime Identification**
  - Reads `libproc` (`proc_listallpids`, `proc_pidfdinfo`, `PROC_PIDVNODEPATHINFO`) and `sysctl(KERN_PROCARGS2)` directly from macOS — **zero `lsof` subprocess spawning**.
  - Solves the bare `Node` problem: detects custom `process.title` (e.g. `Paseo Daemon`), walks up from **both** the entry script path and `cwd` to read `package.json` (`name`, `version`, `description`), extracts scoped npm/npx packages, detects frameworks (`Next.js`, `Vite`, `Nuxt`, `NestJS`, `MCP`, `FastAPI`, `Django`, etc.), identifies `.app` Helper sidecar folders, and traces the full parent process chain (`launchd → App → node`).
- **Playful Animated Menu Bar Puppy**
  - Custom **Maltese line-puppy chewing a bone** icon crafted on a 24×24 grid (Kubai Line design language).
  - Clicking plays a crisp 60fps 460ms damped-spring animation: floppy ears wiggle, eyes turn into happy `^ ^`, and the bone gently bobs.
  - Toggle between **monochrome macOS template** and **colorful white-fur + blush + cream-bone** style right in Settings.
- **Expandable Process Inspector & Safe Controls**
  - Click any row to view every listening endpoint (`127.0.0.1` Local vs `0.0.0.0` / `::` **LAN exposed**), package metadata, entry script, working directory, full launch command, parent process tree, RSS memory, and uptime.
  - One-click actions: **Open in Browser**, **Copy URL / Command**, **Reveal in Finder**, **Open in Terminal** (auto-detects Ghostty, Warp, iTerm2, or Terminal.app), **Hide noisy ports**, **Graceful Stop (`SIGTERM`)**, and two-click **Force Kill (`SIGKILL`)** with PID + start-time safety verification.
- **Fast Filtering, Shortcuts & Bilingual UI**
  - Instant search across port, service name, command line, directory, and PID.
  - One-click filter pills: **All**, **Dev**, **LAN**, **Apps**.
  - Keyboard shortcuts inside the popover: `⌘F` focus search, `⌘R` refresh, `Esc` clear search / close.
  - Automatic **English / 简体中文** localization following macOS language (with manual override in Settings).
- **Native Launch at Login**
  - Built-in `SMAppService.mainApp` toggle with automatic user `LaunchAgents` fallback.

---

## Installation

### Download from GitHub Releases (Recommended)

1. Go to the [**Releases**](../../releases) page and download either:
   - `PortPup-vX.Y.Z-macos-arm64.zip` (Apple Silicon — smallest build), or
   - `PortPup-vX.Y.Z-macos-universal.dmg` (Apple Silicon + Intel).
2. Drag **`PortPup.app`** into **`/Applications`**.
3. Open `PortPup.app`. *(Because releases are ad-hoc signed, if macOS Gatekeeper prompts on first launch, right-click `PortPup.app` → **Open**, or run `xattr -cr /Applications/PortPup.app`.)*

### Build from Source

Requires macOS 13+ and Xcode Command Line Tools (`swiftc`). No external packages needed.

```bash
git clone https://github.com/xiaokaRepo/PortPup.git
cd PortPup

# Build Apple Silicon (~650 KB)
./scripts/build_app.sh --arch arm64

# Or build Universal (Apple Silicon + Intel)
./scripts/build_app.sh --arch universal

# Install & launch
cp -R dist/PortPup.app /Applications/ && open /Applications/PortPup.app
```

---

## Automated Releases (GitHub Actions)

This repository includes two workflows:
- **[`.github/workflows/ci.yml`](.github/workflows/ci.yml)**: Builds and verifies both `arm64` and `universal` bundles on every push and PR to `main`.
- **[`.github/workflows/release.yml`](.github/workflows/release.yml)**: Automatically builds `arm64.zip`, `universal.zip`, `universal.dmg`, and `SHA256SUMS.txt` and publishes a GitHub Release whenever a version tag `v*` (e.g. `v1.0.0`) is pushed.

```bash
git tag v1.0.0
git push origin v1.0.0
```

---

## License

[MIT](LICENSE)
