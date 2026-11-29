<p align="center">
  <img src="Assets/app-icon.png" width="128" height="128" alt="PortPup 图标" />
</p>

<h1 align="center">PortPup</h1>

<p align="center">
  <strong>极致「小而美」（~650 KB）的原生 macOS 菜单栏端口管理工具，配有一只会啃骨头的线条小狗图标。</strong><br/>
  彻底看清每个 <code>node</code>、<code>bun</code>、<code>python</code> 和本地应用端口背后的真实服务 —— 告别 Electron 与 250 MB 臃肿运行时。
</p>

<p align="center">
  <a href="README.md">English</a> · <a href="README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <a href="https://github.com/xiaokaRepo/PortPup/releases"><img src="https://img.shields.io/github/v/release/xiaokaRepo/PortPup?color=22C55E&label=Release" alt="最新发布" /></a>
  <a href="https://github.com/xiaokaRepo/PortPup/actions/workflows/ci.yml"><img src="https://github.com/xiaokaRepo/PortPup/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
  <img src="https://img.shields.io/badge/macOS-13.0%2B-000000?logo=apple&logoColor=white" alt="macOS 13+" />
  <img src="https://img.shields.io/badge/Swift-纯原生%20AppKit-F05138?logo=swift&logoColor=white" alt="纯原生 Swift AppKit" />
  <img src="https://img.shields.io/badge/应用体积-~650%20KB-22C55E" alt="应用体积 ~650 KB" />
  <img src="https://img.shields.io/badge/空闲%20CPU-0%25-3B82F6" alt="空闲 0% CPU" />
  <img src="https://img.shields.io/badge/开源协议-MIT-A855F7" alt="MIT 开源协议" />
</p>

---

<p align="center">
  <img src="Assets/menubar-preview.png" width="440" alt="PortPup 菜单栏图标预览" /><br/>
  <sub>遵循 Kubai Line 24×24 线性图标规范绘制 —— 静止态、点击啃骨头微动效、以及可选彩色线条小狗模式。</sub>
</p>

---

## 为什么做 PortPup？

很多本地端口管理工具要么打包了庞大的 Electron / Node.js 运行时（体积 100–255 MB、常驻内存 100 MB+），要么在遇到后台守护进程或全局脚本时，只展示光秃秃的 `Node · PID 27996`，根本看不出跑的是什么服务。

| 对比项 | 常见打包运行时 / Electron 工具 | **PortPup** |
| :--- | :--- | :--- |
| **应用总体积** | 120 – 255 MB | **~650 KB**（arm64 主程序仅 ~280 KB） |
| **常驻内存** | 80 – 150 MB | **~15 – 25 MB**（关闭弹窗即销毁视图树） |
| **空闲 CPU 占用** | 后台定时 `lsof` 轮询 | **0.0%**（仅打开面板时通过 `libproc` 扫描） |
| **Node / Bun / Python 识别** | 经常退化为裸 `Node · PID` | 自动解析 **`process.title`**、**脚本路径反查 `package.json`**、**工作目录**、**框架标签**与**父进程链** |
| **外部依赖** | Electron / Node.js / `lsof` | **零外部依赖**（纯 Swift + Darwin `libproc`） |

---

## 核心特性

- **深度进程与服务识别**
  - 直接调用 macOS 内核接口 `libproc` 与 `sysctl(KERN_PROCARGS2)`，**无需反复 fork `lsof` 子进程**。
  - 彻底解决 Node 进程信息缺失：支持识别自定义 `process.title`（如 `Paseo Daemon`），同时从**入口脚本路径**和**工作目录 `cwd`** 双向向上查找 `package.json`（提取包名、版本、描述），自动识别 `Next.js`、`Vite`、`Nuxt`、`NestJS`、`MCP`、`FastAPI`、`Django` 等主流框架，区分 `.app` 多个 Helper 的 sidecar 子目录，并还原完整父进程链（如 `launchd → Antigravity → node`）。
- **会动的「线条小狗啃骨头」菜单栏图标**
  - 遵循 Kubai Line 24×24 线性规范定制，小巧圆润、18pt 下依然清晰锐利。
  - 每次点击播放 60fps 460ms 阻尼弹簧微动画：**耳朵轻扇 + 开心弯弯眼 `^ ^` + 骨头轻晃啃动**，结束即销毁定时器。
  - 设置菜单支持一键切换 **极简纯色模板图标**（自动适配浅/深色菜单栏）与 **彩色线条小狗图标**（白毛 + 粉腮红 + 奶油骨头）。
- **可展开详情抽屉 & 安全快捷操作**
  - 点击任意进程展开完整详情：全部监听地址（高亮标注 **`仅本机`** 与 **`局域网可见 LAN`**）、包信息、入口脚本、工作目录、完整启动命令、父进程链、内存占用与运行时长。
  - 一键 **浏览器打开**、**复制地址 / 启动命令**、**在 Finder 打开目录**、**在终端打开目录**（自动适配 Ghostty / Warp / iTerm2 / 系统终端）、**隐藏常驻噪音端口**、**优雅停止（`SIGTERM`）** 以及二次确认 **强制结束（`SIGKILL`）**（发送信号前自动校验 PID 与启动时间，防止 PID 复用误杀）。
- **高效筛选、快捷键与中英文界面**
  - 支持按端口、服务名、完整命令行、目录、PID 实时模糊搜索。
  - 快捷筛选标签：**全部** / **开发服务** / **局域网** / **应用**。
  - 面板快捷键：`⌘F` 聚焦搜索、`⌘R` 立即刷新、`Esc` 清空搜索或关闭面板。
  - 默认跟随 macOS 系统语言自动切换 **简体中文 / English**，也可在设置中手动切换。
- **原生开机自启**
  - 支持 macOS 原生 `SMAppService.mainApp` 开机自启，并自带用户级 `LaunchAgents` 自动回退机制。

---

## 安装方式

### 从 GitHub Releases 下载（推荐）

1. 前往 [**Releases**](../../releases) 页面下载对应安装包：
   - `PortPup-vX.Y.Z-macos-arm64.zip`（Apple Silicon M 系列芯片，体积最小）
   - `PortPup-vX.Y.Z-macos-universal.dmg`（Apple Silicon + Intel 通用版）
2. 将 **`PortPup.app`** 拖入 **`/Applications`** 文件夹即可运行。
   > 由于应用使用本地 ad-hoc 签名，首次打开如遇系统安全提示，可右键点击 `PortPup.app` → **打开**，或在终端执行 `xattr -cr /Applications/PortPup.app`。

### 从源码编译

仅需 macOS 13+ 与 Xcode Command Line Tools（`swiftc`），零第三方包依赖：

```bash
git clone https://github.com/xiaokaRepo/PortPup.git
cd PortPup

# 编译 Apple Silicon 版（约 650 KB）
./scripts/build_app.sh --arch arm64

# 或编译 Universal 双架构通用版
./scripts/build_app.sh --arch universal

# 安装并启动
cp -R dist/PortPup.app /Applications/ && open /Applications/PortPup.app
```

---

## 自动构建与发布（GitHub Actions）

仓库内置了两套自动化工作流：
- **[`.github/workflows/ci.yml`](.github/workflows/ci.yml)**：每次向 `main` 推送代码或提 PR 时，自动验证 `arm64` 与 `universal` 编译、签名及扫描冒烟测试。
- **[`.github/workflows/release.yml`](.github/workflows/release.yml)**：推送 `v*` 版本标签（例如 `v1.0.0`）或手动触发时，自动构建 `arm64.zip`、`universal.zip`、`universal.dmg` 及 `SHA256SUMS.txt` 并发布 GitHub Release。

```bash
git tag v1.0.0
git push origin v1.0.0
```

---

## 开源协议

[MIT](LICENSE)
