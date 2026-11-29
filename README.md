<p align="center">
  <img src="Assets/app-icon.png" width="120" height="120" alt="看门狗 PortPup" />
</p>

<h1 align="center">看门狗 (PortPup)</h1>

<p align="center">
  <strong>极致「小而美」（~630 KB）的原生 macOS 菜单栏端口管理工具。</strong><br/>
  看清每个 <code>node</code>、<code>bun</code>、<code>python</code> 和本地服务背后的真实项目 —— 告别 250 MB 臃肿运行时。
</p>

<p align="center">
  <a href="https://xiaokarepo.github.io/PortPup/">官网介绍</a> · <a href="README.md">简体中文</a> · <a href="README.en.md">English</a>
</p>

<p align="center">
  <a href="https://github.com/xiaokaRepo/PortPup/releases"><img src="https://img.shields.io/github/v/release/xiaokaRepo/PortPup?color=22C55E&label=Release" alt="最新发布" /></a>
  <a href="https://github.com/xiaokaRepo/PortPup/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/xiaokaRepo/PortPup/ci.yml?branch=main&label=CI" alt="CI" /></a>
  <img src="https://img.shields.io/badge/macOS-13.0%2B-000000?logo=apple&logoColor=white" alt="macOS 13+" />
  <img src="https://img.shields.io/badge/应用体积-~630%20KB-22C55E" alt="应用体积 ~630 KB" />
  <img src="https://img.shields.io/badge/开源协议-MIT-A855F7" alt="MIT 开源协议" />
</p>

<p align="center">
  <a href="https://xiaokarepo.github.io/PortPup/"><img src="Assets/demo.gif" width="84%" alt="看门狗在线交互演示" /></a>
</p>

<p align="center">
  <a href="https://xiaokarepo.github.io/PortPup/"><strong>👉 点击前往官网直接在线模拟操作体验</strong></a>
</p>

<p align="center">
  <img src="Assets/screenshot-list.jpg" width="46%" alt="看门狗端口列表" />
  &nbsp;&nbsp;
  <img src="Assets/screenshot-detail.jpg" width="46%" alt="看门狗详情与快捷操作" />
</p>

---

## 核心特性

| 对比项 | 传统端口工具 | **看门狗 (PortPup)** |
| :--- | :--- | :--- |
| **应用体积** | 120 – 255 MB | **~630 KB**（arm64 主程序仅 280 KB） |
| **常驻内存** | 80 – 150 MB | **~15 – 25 MB**（关闭弹窗即销毁视图树） |
| **空闲 CPU** | 后台持续 `lsof` 轮询 | **0%**（仅展开面板时通过 `libproc` 扫描） |
| **服务识别** | 常退化为 `Node · PID` | 解析 **`process.title`**、**脚本路径反查 `package.json`**、**框架标签**与**父进程链** |

- **深度进程解析**：直接调用 macOS `libproc` + `sysctl`，自动识别 `Next.js`、`Vite`、`NestJS`、`MCP`、`FastAPI`、`Django`、`.app` Helper 子服务及自定义 `process.title`。
- **实用开发效率工具**：
  - **局域网真实 IP 复制**：对 `0.0.0.0` / `::` 监听的端口自动获取本机内网 IP，一键复制 `http://192.168.x.x:端口` 方便手机调试。
  - **常用服务置顶 & `NEW` 高亮**：支持置顶常用服务；2 分钟内新启动的服务自动显示 `NEW` 标签。
  - **一键快捷操作**：浏览器打开、复制命令、Finder 打开目录、在终端打开（支持 Ghostty / Warp / iTerm2 / 系统终端）、隐藏噪音端口、`SIGTERM` 优雅停止 / 二次确认 `SIGKILL` 强杀。
  - **零体积穿透工具联动**：仅在检测到本机已安装 `tailcat`、`cloudflared`、`Tailscale` 或 `ngrok` 时，在端口详情页显示快捷「内网穿透」跳转入口，一键在终端拉起分享；未安装时保持界面零干扰、零体积膨胀。
  - **快捷筛选与快捷键**：支持 **全部 / 开发服务 / 局域网 / 应用** 一键筛选；`⌘F` 搜索、`⌘R` 刷新、`Esc` 清空或关闭。
- **原生体验**：支持开机自启、中英文切换、菜单栏纯色/彩色看门狗图标切换，以及可选菜单栏端口数显示。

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
