# Codex CLI Web Controller

把本地 Codex CLI Web 控制台（[codex-cli-showcase](../codex-cli-showcase)）封装成 macOS 原生 App 的桌面壳。

Web 控制台本身需要先跑一个 Vite 服务，再用浏览器访问 `http://localhost:5180/`。本项目用 WKWebView 把它装进独立 App：双击图标即可启动，App 会自动检查并拉起 Vite，不需要再手动开终端。

## 功能

- **一键启动**：启动时检测 `http://localhost:5180/`，服务已在运行就直接复用，没有运行则自动在 `codex-cli-showcase` 目录启动 Vite。
- **自动清理**：Vite 由 App 启动时，退出 App 会自动停止该进程；手动启动的 Vite 不受影响。
- **原生窗口**：普通窗口保留 macOS 标准标题栏并显示 `Codex CLI Web Controller`；进入全屏后由系统自动隐藏标题栏。默认尺寸 1280×820，最小 860×600，自动记忆上次窗口位置和大小；关闭最后一个窗口即退出 App。
- **启动反馈**：拉起 Vite 时显示加载页；启动超时、进程退出或页面加载失败时显示错误原因、日志路径和「重试」按钮。
- **完整控制台**：WKWebView 直接加载 Web 版全部功能——对话流、模型/推理强度/权限切换、命令与文件变更卡片、审批交互、收藏、主题切换等。
- **收藏共享**：收藏通过本地 Vite 服务保存到 `~/.codex/web-controller-state.json`（受 `CODEX_HOME` 影响），Chrome PWA 与原生 App 共用同一份数据。
- **原生菜单与快捷键**：提供 Codex / 编辑 / 视图 / 窗口四组标准菜单，支持重新加载、前进后退、缩放、全屏等。
- **外链处理**：`target="_blank"` 或新窗口链接交给系统默认浏览器打开。
- **圆角图标**：构建时自动把 `Resources/AppIcon.png` 处理成带透明边距、圆角和阴影的 `.icns`。

## 环境要求

- macOS 13+
- Swift 5.9+（安装 Xcode Command Line Tools 即可构建，无需 Xcode 工程）
- Node.js 20.19+ 或 22.12+（Vite 8 的运行要求）
- 本机已有 `codex-cli-showcase` 仓库并执行过 `npm install`
- 本机已安装并登录 Codex CLI，`codex app-server` 可用
- Python 3 + Pillow（可选，仅用于生成圆角图标；未安装时回退为方形图标）

## 与 codex-cli-showcase 联动使用

本项目不自带 Web 页面，而是把 [codex-cli-showcase](../codex-cli-showcase) 作为 Web 前端和 Codex CLI 桥接服务。推荐将两个仓库放在相邻目录：

```text
~/github/
├── codex-cli-showcase/         # Web 控制台、Vite 插件、codex app-server 桥接
└── codex-cli-web-controller/   # macOS App 桌面壳
```

### 1. 准备 Web 控制台

```bash
cd ~/github/codex-cli-showcase
npm install
codex login status
```

如果 `codex login status` 显示未登录，先执行 `codex login` 完成登录。准备好后不需要一直手动运行 `npm run dev`，App 启动时会自动检查并拉起 Vite。

如果仍希望在浏览器中使用 Web 控制台，可以单独运行：

```bash
cd ~/github/codex-cli-showcase
npm run dev
```

然后访问 `http://localhost:5180/`。此时再打开桌面 App，它会直接复用这个 Vite 服务，退出 App 也不会停止手动启动的服务。

### 2. App 如何联动

- App 默认加载 `http://localhost:5180/`，先探测服务是否已运行。
- 服务未运行时，App 在 `CODEX_PROJECT_DIR` 指定的目录执行 `./node_modules/.bin/vite --host 127.0.0.1 --port 5180 --strictPort`；默认目录是 `/Users/unzoa/github/codex-cli-showcase`。
- `codex-cli-showcase` 的 Vite 插件会挂载 `/codex-ws`，并在页面连接后启动 `codex app-server --stdio`，因此对话、审批和文件变更都使用本机 Codex CLI 的登录状态。
- 浏览器和桌面 App 共用 `~/.codex/web-controller-state.json`，收藏内容保持一致。
- 如果 Vite 由 App 拉起，退出 App 时会自动停止；如果 Vite 是手动启动的，退出 App 不会影响它。

如果 `codex-cli-showcase` 不在默认目录，可从终端通过 `CODEX_PROJECT_DIR` 指定路径后启动 App：

```bash
CODEX_PROJECT_DIR="$HOME/github/codex-cli-showcase" \
  "$HOME/Applications/Codex CLI Web Controller.app/Contents/MacOS/CodexWebController"
```

> 从 Finder 或 Launchpad 双击启动时不会读取 shell 中的环境变量。需要固定使用自定义路径时，请修改 `Sources/CodexWebController/main.swift` 中的 `defaultProjectDir` 后重新打包。

## 打包并运行本地 macOS App

以下命令均在 `codex-cli-web-controller` 目录执行。打包产物只包含桌面壳，不会把 `codex-cli-showcase`、Node.js 或 Codex CLI 一起打进 App。

### 日常使用：打包并安装到应用程序目录（推荐）

```bash
cd ~/github/codex-cli-web-controller
./scripts/install-app.sh
```

脚本依次执行：构建 release 版本并生成 `.app` → 结束正在运行的旧 App → 复制到 `~/Applications/Codex CLI Web Controller.app` → 向 LaunchServices 注册 → 自动打开 App。

之后可以从 Launchpad / Spotlight 启动，或把 `~/Applications/Codex CLI Web Controller.app` 拖到 Dock。**打开 App 即可使用，不需要再手动执行 `npm run dev`。**

### 临时构建并运行

只构建到项目内的 `build/` 目录，然后打开：

```bash
./scripts/build-app.sh
open "build/Codex CLI Web Controller.app"
```

也可以一步完成构建并打开：

```bash
./scripts/run-app.sh
```

`build-app.sh` 会执行 release 编译、组装 `.app`、生成 `.icns` 图标并进行 ad-hoc 签名。构建产物位于 `build/Codex CLI Web Controller.app`，Swift 编译缓存在 `.build/`，两者均已加入 `.gitignore`。

> 该 App 仅做 ad-hoc 签名，适合在本机运行；分发给其他电脑需要额外处理签名、公证，并把运行时依赖一并交付。

## 启动流程

```text
App 启动
  ├─ 解析目标地址（命令行参数 > CODEX_WEB_URL > 默认 http://localhost:5180/）
  ├─ 非本地地址（localhost / 127.0.0.1 / ::1 之外）→ 直接加载 WKWebView
  └─ 本地地址 → 探测目标地址（1 秒超时，HTTP 状态 < 500 视为可达）
        ├─ 可达 → 直接加载 WKWebView（复用已有服务）
        └─ 不可达 → 显示加载页，在 CODEX_PROJECT_DIR 启动
                    ./node_modules/.bin/vite --host 127.0.0.1 --port 5180 --strictPort
                  → 每 0.5 秒轮询一次，最多 60 次（30 秒）
                  → 就绪后加载 WKWebView；超时或进程退出则显示错误页
```

- 如果 Vite 是你手动启动的，App 会复用它，退出 App 不会停止它。
- 如果 Vite 是 App 启动的，退出 App 时会自动终止。
- Vite 启动日志：`~/Library/Logs/CodexWebController/vite.log`。
- 收藏共享状态文件：`~/.codex/web-controller-state.json`。

## 快捷键

| 快捷键 | 功能 |
| --- | --- |
| `⌘R` | 重新加载（会先检查本地服务，必要时重新拉起 Vite） |
| `⌘[` / `⌘]` | 后退 / 前进（也支持触控板双指滑动） |
| `⌘0` / `⌘+` / `⌘-` | 实际大小 / 放大 / 缩小（缩放范围 50%–200%，也支持双指捏合） |
| `⌃⌘F` | 进入 / 退出全屏 |
| `⌘C` / `⌘V` / `⌘X` / `⌘A` / `⌘Z` / `⇧⌘Z` | 复制 / 粘贴 / 剪切 / 全选 / 撤销 / 重做 |
| `⌘M` / `⌘W` / `⌘Q` | 最小化 / 关闭窗口 / 退出 App |

## 配置

| 配置 | 默认值 | 说明 |
| --- | --- | --- |
| 命令行参数（第一个） | 无 | 目标 URL，优先级最高 |
| `CODEX_WEB_URL` | `http://localhost:5180/` | 要加载的 Web 地址 |
| `CODEX_PROJECT_DIR` | `/Users/unzoa/github/codex-cli-showcase` | Vite 所在项目目录 |
| `CODEX_NODE_BIN` | 自动探测 | 自动拉起 Vite 时使用的 Node.js 可执行文件路径 |

```bash
# 用环境变量覆盖
CODEX_PROJECT_DIR=/path/to/codex-cli-showcase \
CODEX_WEB_URL=http://localhost:5181/ \
  "build/Codex CLI Web Controller.app/Contents/MacOS/CodexWebController"

# 直接传 URL 参数
"build/Codex CLI Web Controller.app/Contents/MacOS/CodexWebController" \
  http://localhost:5181/
```

> 自动拉起 Vite 时端口固定为 `5180` 且带 `--strictPort`。如果把 `CODEX_WEB_URL` 改到其他端口，需要自行先启动对应端口的服务。

## 图标

替换 `Resources/AppIcon.png`（建议 1024×1024 PNG，非正方形会居中裁剪），然后重新构建：

```bash
./scripts/build-app.sh
```

构建脚本会自动生成透明边距、圆角、阴影并打包成 `AppIcon.icns`。如果 Finder/Dock 仍显示旧图标，执行 `./scripts/install-app.sh` 重新安装并重启 App；必要时重启 Dock 刷新缓存。

## 项目结构

```text
codex-cli-web-controller/
├── Package.swift                       # Swift Package 定义（macOS 13+，单可执行 target）
├── Sources/CodexWebController/
│   └── main.swift                      # 全部 App 逻辑：窗口、WebView、菜单、Vite 进程管理
├── Resources/
│   ├── Info.plist                      # Bundle 信息（显示名 Codex、本地网络 ATS 例外等）
│   └── AppIcon.png                     # 源图标
├── scripts/
│   ├── build-app.sh                    # swift build + 组装 .app + 生成 .icns + ad-hoc 签名
│   ├── install-app.sh                  # 构建并安装到 ~/Applications 后自动打开
│   ├── run-app.sh                      # 构建并打开 build/ 下的 App
│   └── round-icon.py                   # 生成带圆角/阴影的图标
└── README.md
```

## 常见问题

### 端口 5180 被占用

```bash
lsof -nP -iTCP:5180 -sTCP:LISTEN
```

如果是 Vite 服务，App 会直接复用；如果被其他程序占用，先停止该程序，或在启动 App 前设置 `CODEX_WEB_URL` 并同步调整 Vite 端口。

### Vite 启动失败

查看日志：

```bash
tail -100 ~/Library/Logs/CodexWebController/vite.log
```

确认 `codex-cli-showcase` 已执行 `npm install`、Node 版本满足 Vite 8 要求，并且 `CODEX_PROJECT_DIR` 指向正确目录。App 错误页上的「重试」会重新检查并启动本地服务。

### 全屏时标题栏

普通窗口保留标准标题栏；进入全屏后由 macOS 自动隐藏。鼠标移动到屏幕顶部时，系统可能临时显示标题栏。如果需要全屏时绝对不出现标题栏，需要改成 borderless 全屏窗口。

### 安装后仍显示旧图标

执行 `./scripts/install-app.sh` 重新安装并重启 App；必要时执行 `killall Dock` 刷新图标缓存。

### 卸载

退出 App 后删除 `~/Applications/Codex CLI Web Controller.app` 即可。可选清理：

```bash
rm -rf ~/Library/Logs/CodexWebController
rm -f  ~/.codex/web-controller-state.json
```

## 说明与限制

- 本项目只做 macOS 桌面壳，Vite 服务和 `codex app-server` 桥接仍来自 `codex-cli-showcase`。
- 只有本地地址（`localhost` / `127.0.0.1` / `::1`）才会自动拉起 Vite；其他地址直接加载，不做进程管理。
- App 使用 ad-hoc 签名，仅适合本机使用。如果要分发到其他电脑，需要把 `codex-cli-showcase` 的 Node 依赖和代码一起打包，或在 Swift 中实现 app-server 桥接。
- 版本 0.1.0，Copyright © 2026 unzoa。
