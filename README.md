<p align="center">
  <img src="Assets/app-icon.png" width="120" height="120" alt="看门狗 PortPup" />
</p>

<h1 align="center">看门狗 (PortPup)</h1>

<p align="center">
  <strong>极致「小而美」（~780 KB）的原生 macOS 液态玻璃菜单栏端口管理工具。</strong><br/>
  看清每个 <code>node</code>、<code>bun</code>、<code>python</code> 与 Docker 容器背后的真实服务 —— 告别 250 MB 臃肿运行时。
</p>

<p align="center">
  <a href="https://xiaokarepo.github.io/PortPup/">官网介绍</a> · <a href="README.md">简体中文</a> · <a href="README.en.md">English</a>
</p>

<p align="center">
  <a href="https://github.com/xiaokaRepo/PortPup/releases"><img src="https://img.shields.io/github/v/release/xiaokaRepo/PortPup?color=22C55E&label=Release" alt="最新发布" /></a>
  <a href="https://github.com/xiaokaRepo/PortPup/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/xiaokaRepo/PortPup/ci.yml?branch=main&label=CI" alt="CI" /></a>
  <img src="https://img.shields.io/badge/macOS-13.0%2B-000000?logo=apple&logoColor=white" alt="macOS 13+" />
  <img src="https://img.shields.io/badge/应用体积-~780%20KB-22C55E" alt="应用体积 ~780 KB" />
  <img src="https://img.shields.io/badge/开源协议-MIT-A855F7" alt="MIT 开源协议" />
</p>

<p align="center">
  <a href="https://xiaokarepo.github.io/PortPup/"><strong>👉 点击前往官网在线模拟操作与查看实机截图</strong></a>
</p>

---

## 核心特性

| 对比项 | 传统端口工具 | **看门狗 (PortPup)** |
| :--- | :--- | :--- |
| **应用体积** | 120 – 255 MB | **~780 KB**（arm64 主程序 432 KB） |
| **实际内存** | 80 – 150 MB | **~12 MB**（关闭悬浮窗即销毁视图树） |
| **空闲 CPU** | 后台持续 `lsof` 轮询 | **0%**（仅展开面板时通过 `libproc` 扫描） |
| **服务识别** | 常退化为 `Node · PID` | 解析 **`process.title`**、**`package.json`**、**Docker 容器** 与 **活跃连接** |

- **曜石液态玻璃悬浮 HUD**：支持右上角 **`📌` 固定窗口置顶**、端口分布比例条与实时网络卡片。
- **深度上下文识别**：直读 macOS `libproc`、`sysctl` 与本机 Docker / OrbStack / Colima UNIX Socket，自动识别框架（Next.js / Vite / MCP / FastAPI 等）、真实容器映射与 `ESTABLISHED` 活跃连接数（`N 连接`）。
- **全部增强按需开启**：可在 `⚙ 设置 → 增强功能开关` 中独立开关 Docker 容器映射、活跃连接徽章、排序胶囊（端口 / 内存 / 最新）、批量 `停 Dev`（跳过已置顶服务）、自定义备注，以及 `⌥ + 点击` 图标快捷聚焦。
- **零体积穿透联动**：自动检测本机 `tailcat`、`cloudflared`、`Tailscale` 或 `ngrok`，展开卡片一键在终端拉起分享；未安装时保持零体积、零干扰。
- **快捷键与原生细节**：`⌘F` 搜索（支持 `:3000` 与备注检索）、`⌘1`~`⌘4` 筛选、`⌘P` 固定浮窗、`⌘R` 刷新、`Esc` 关闭；支持开机自启、中英文与菜单栏统计切换。

---

## 安装方式

### Homebrew 安装（推荐）

```bash
brew tap xiaokaRepo/portpup https://github.com/xiaokaRepo/PortPup
brew install --cask portpup
```

更新与卸载：

```bash
brew upgrade --cask portpup
brew uninstall --cask portpup
```

### 下载安装包

前往 [**Releases**](https://github.com/xiaokaRepo/PortPup/releases) 下载：
- `PortPup-vX.Y.Z-macos-arm64.zip`（Apple Silicon 芯片，最小体积）
- `PortPup-vX.Y.Z-macos-universal.dmg`（Apple Silicon + Intel 通用版）

拖入 `/Applications` 即可使用。若首次打开遇 Gatekeeper 提示，右键 `PortPup.app` → **打开**，或执行 `xattr -cr /Applications/PortPup.app`。

### 从源码编译

```bash
git clone https://github.com/xiaokaRepo/PortPup.git
cd PortPup
./scripts/build_app.sh --arch arm64   # 或 --arch universal
cp -R dist/PortPup.app /Applications/ && open /Applications/PortPup.app
```

---

## 开源协议

[MIT](LICENSE)
