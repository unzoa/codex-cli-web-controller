import AppKit
import Foundation
import WebKit

private let defaultURL = "http://localhost:5180/"
private let defaultProjectDir = "/Users/unzoa/github/codex-cli-showcase"
private let shellBackground = NSColor(calibratedRed: 0.086, green: 0.106, blue: 0.133, alpha: 1)

final class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    private var window: NSWindow!
    private var webView: WKWebView!
    private var targetURL: URL!
    private var serverProcess: Process?
    private var serverLogHandle: FileHandle?
    private var serverStarting = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = NSApp.setActivationPolicy(.regular)
        targetURL = resolveTargetURL()

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.userContentController.add(self, name: "retry")

        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        webView.underPageBackgroundColor = shellBackground
        webView.translatesAutoresizingMaskIntoConstraints = false

        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1280, height: 820),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Codex CLI Web Controller"
        window.titleVisibility = .visible
        window.titlebarAppearsTransparent = false
        window.collectionBehavior = [.fullScreenPrimary]
        window.backgroundColor = shellBackground
        window.tabbingMode = .disallowed
        window.minSize = NSSize(width: 860, height: 600)
        window.setFrameAutosaveName("CodexWebController.MainWindow")
        window.center()

        let content = NSView()
        window.contentView = content
        content.addSubview(webView)

        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            webView.topAnchor.constraint(equalTo: content.topAnchor),
            webView.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])

        setupMenu()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        prepareServerAndLoad()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "retry")
        if let process = serverProcess, process.isRunning {
            serverProcess = nil
            process.terminate()
        }
        try? serverLogHandle?.close()
        serverLogHandle = nil
    }

    private func resolveTargetURL() -> URL {
        let raw =
            CommandLine.arguments.dropFirst().first
            ?? ProcessInfo.processInfo.environment["CODEX_WEB_URL"]
            ?? defaultURL
        return URL(string: raw) ?? URL(string: defaultURL)!
    }

    private func resolveProjectDir() -> String {
        ProcessInfo.processInfo.environment["CODEX_PROJECT_DIR"] ?? defaultProjectDir
    }

    private var serverLogURL: URL {
        let library =
            FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())
        return library
            .appendingPathComponent("Logs", isDirectory: true)
            .appendingPathComponent("CodexWebController", isDirectory: true)
            .appendingPathComponent("vite.log")
    }

    private func isLocalTarget() -> Bool {
        guard let host = targetURL.host?.lowercased() else { return false }
        return host == "localhost" || host == "127.0.0.1" || host == "::1"
    }

    private func isServerReachable(_ completion: @escaping (Bool) -> Void) {
        var request = URLRequest(url: targetURL)
        request.httpMethod = "GET"
        request.timeoutInterval = 1.0
        request.cachePolicy = .reloadIgnoringLocalCacheData
        URLSession.shared.dataTask(with: request) { _, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let reachable = error == nil && status >= 200 && status < 500
            DispatchQueue.main.async { completion(reachable) }
        }.resume()
    }

    private func prepareServerAndLoad() {
        if serverStarting { return }
        if !isLocalTarget() {
            loadTarget()
            return
        }
        isServerReachable { [weak self] reachable in
            guard let self else { return }
            if reachable {
                self.loadTarget()
                return
            }
            self.serverStarting = true
            self.showLoadingPage()
            self.startViteServer()
            self.waitForServer(attempts: 60)
        }
    }

    private func loadTarget() {
        webView.load(URLRequest(url: targetURL))
    }

    /// GUI 启动的 App 不经过交互式 shell，~/.zshrc 里的 nvm 不会被加载，
    /// 导致 `#!/usr/bin/env node` 找不到 node。这里主动解析 node 所在目录并前置到 PATH。
    private func resolveNodeBinDir(projectDir: String) -> String? {
        let fm = FileManager.default
        var candidates: [String] = []

        // 1. 显式指定
        if let explicit = ProcessInfo.processInfo.environment["CODEX_NODE_BIN"], fm.isExecutableFile(atPath: explicit) {
            return (explicit as NSString).deletingLastPathComponent
        }

        // 2. 项目 .nvmrc 指定的版本
        let nvmVersions = NSHomeDirectory() + "/.nvm/versions/node"
        let nvmrc = projectDir + "/.nvmrc"
        if let raw = try? String(contentsOfFile: nvmrc, encoding: .utf8) {
            let version = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !version.isEmpty {
                candidates.append(nvmVersions + "/v" + version + "/bin")
            }
        }

        // 3. nvm default 别名
        if let raw = try? String(contentsOfFile: NSHomeDirectory() + "/.nvm/alias/default", encoding: .utf8) {
            let version = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !version.isEmpty {
                candidates.append(nvmVersions + "/v" + version + "/bin")
            }
        }

        // 4. 已安装的 nvm 版本（按版本号降序）
        if let versions = try? fm.contentsOfDirectory(atPath: nvmVersions) {
            let sorted = versions.sorted { a, b in
                let na = a.dropFirst().split(separator: ".").compactMap { Int($0) }
                let nb = b.dropFirst().split(separator: ".").compactMap { Int($0) }
                for (x, y) in zip(na, nb) where x != y { return x > y }
                return na.count > nb.count
            }
            candidates.append(contentsOf: sorted.map { nvmVersions + "/" + $0 + "/bin" })
        }

        // 5. Homebrew / 系统路径
        candidates.append(contentsOf: ["/opt/homebrew/bin", "/usr/local/bin"])

        return candidates.first { fm.isExecutableFile(atPath: $0 + "/node") }
    }

    private func startViteServer() {
        if let process = serverProcess, process.isRunning { return }
        let projectDir = resolveProjectDir()
        guard FileManager.default.fileExists(atPath: projectDir) else {
            serverStarting = false
            showStartupError("找不到项目目录：\(projectDir)")
            return
        }
        guard let nodeBinDir = resolveNodeBinDir(projectDir: projectDir) else {
            serverStarting = false
            showStartupError("未找到 node 可执行文件，请先安装 Node.js 或设置 CODEX_NODE_BIN。")
            return
        }

        let logURL = serverLogURL
        do {
            try FileManager.default.createDirectory(
                at: logURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if !FileManager.default.fileExists(atPath: logURL.path) {
                FileManager.default.createFile(atPath: logURL.path, contents: nil)
            }
            let logHandle = try FileHandle(forWritingTo: logURL)
            logHandle.seekToEndOfFile()
            serverLogHandle = logHandle

            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = [
                "-lc",
                "exec ./node_modules/.bin/vite --host 127.0.0.1 --port 5180 --strictPort",
            ]
            process.currentDirectoryURL = URL(fileURLWithPath: projectDir, isDirectory: true)
            var environment = ProcessInfo.processInfo.environment
            let existingPath = environment["PATH"] ?? "/usr/bin:/bin"
            environment["PATH"] = nodeBinDir + ":" + existingPath
            process.environment = environment
            process.standardOutput = logHandle
            process.standardError = logHandle
            process.terminationHandler = { [weak self] proc in
                DispatchQueue.main.async {
                    guard let self, self.serverProcess === proc else { return }
                    self.serverProcess = nil
                    guard proc.terminationStatus != 0 else { return }
                    self.serverStarting = false
                    self.showStartupError("Vite 进程已退出（code \(proc.terminationStatus)）。")
                }
            }
            try process.run()
            serverProcess = process
        } catch {
            serverStarting = false
            showStartupError("无法启动 Vite：\(error.localizedDescription)")
        }
    }

    private func waitForServer(attempts: Int) {
        guard attempts > 0 else {
            serverStarting = false
            showStartupError("本地 Vite 服务启动超时。")
            return
        }
        isServerReachable { [weak self] reachable in
            guard let self else { return }
            if reachable {
                self.serverStarting = false
                self.loadTarget()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    self.waitForServer(attempts: attempts - 1)
                }
            }
        }
    }

    private func showLoadingPage() {
        let html = """
        <!doctype html>
        <html lang="zh-CN">
        <head>
          <meta charset="utf-8">
          <style>
            :root { color-scheme: dark; }
            body {
              margin: 0;
              min-height: 100vh;
              display: grid;
              place-items: center;
              background: #161b22;
              color: #c9d1d9;
              font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif;
            }
            .card { text-align: center; }
            .spinner {
              width: 24px;
              height: 24px;
              margin: 0 auto 16px;
              border: 2px solid #30363d;
              border-top-color: #58a6ff;
              border-radius: 50%;
              animation: spin 0.8s linear infinite;
            }
            h1 { margin: 0 0 8px; font-size: 16px; color: #e6edf3; }
            p { margin: 0; color: #8b949e; font-size: 13px; }
            @keyframes spin { to { transform: rotate(360deg); } }
          </style>
        </head>
        <body>
          <div class="card">
            <div class="spinner"></div>
            <h1>正在启动本地 Codex 服务…</h1>
            <p>首次启动可能需要几秒钟</p>
          </div>
        </body>
        </html>
        """
        webView.loadHTMLString(html, baseURL: nil)
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        if message.name == "retry" {
            prepareServerAndLoad()
        }
    }

    private func setupMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu(title: "Codex")
        appMenu.addItem(
            withTitle: "关于 Codex",
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: ""
        )
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "隐藏 Codex", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(
            withTitle: "隐藏其他",
            action: #selector(NSApplication.hideOtherApplications(_:)),
            keyEquivalent: "h"
        )
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(
            withTitle: "显示全部",
            action: #selector(NSApplication.unhideAllApplications(_:)),
            keyEquivalent: ""
        )
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 Codex", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu

        let viewMenuItem = NSMenuItem()
        mainMenu.addItem(viewMenuItem)
        let viewMenu = NSMenu(title: "视图")
        viewMenu.addItem(withTitle: "重新加载", action: #selector(reloadPage), keyEquivalent: "r")
        viewMenu.addItem(withTitle: "后退", action: #selector(goBack), keyEquivalent: "[")
        viewMenu.addItem(withTitle: "前进", action: #selector(goForward), keyEquivalent: "]")
        viewMenu.addItem(.separator())
        let fullScreen = viewMenu.addItem(
            withTitle: "进入全屏",
            action: #selector(toggleFullScreen),
            keyEquivalent: "f"
        )
        fullScreen.keyEquivalentModifierMask = [.command, .control]
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: "实际大小", action: #selector(resetZoom), keyEquivalent: "0")
        viewMenu.addItem(withTitle: "放大", action: #selector(zoomIn), keyEquivalent: "+")
        viewMenu.addItem(withTitle: "缩小", action: #selector(zoomOut), keyEquivalent: "-")
        viewMenuItem.submenu = viewMenu

        let windowMenuItem = NSMenuItem()
        mainMenu.addItem(windowMenuItem)
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(
            withTitle: "最小化",
            action: #selector(NSWindow.performMiniaturize(_:)),
            keyEquivalent: "m"
        )
        windowMenu.addItem(withTitle: "缩放", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "关闭", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenuItem.submenu = windowMenu

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
    }

    @objc private func reloadPage() {
        prepareServerAndLoad()
    }

    @objc private func goBack() {
        webView.goBack()
    }

    @objc private func goForward() {
        webView.goForward()
    }

    @objc private func toggleFullScreen() {
        window.toggleFullScreen(nil)
    }

    @objc private func resetZoom() {
        webView.pageZoom = 1.0
    }

    @objc private func zoomIn() {
        webView.pageZoom = min(webView.pageZoom + 0.1, 2.0)
    }

    @objc private func zoomOut() {
        webView.pageZoom = max(webView.pageZoom - 0.1, 0.5)
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        showLoadError(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        showLoadError(error)
    }

    private func showLoadError(_ error: Error) {
        showErrorPage(
            title: "无法连接本地 Codex Web 服务",
            message: "请确认 codex-cli-showcase 已安装依赖，然后点击下方按钮重新启动本地服务。",
            detail: "当前地址：\(targetURL.absoluteString)\n\(error.localizedDescription)",
            buttonTitle: "重试"
        )
    }

    private func showStartupError(_ message: String) {
        showErrorPage(
            title: "本地 Codex 服务启动失败",
            message: "请检查项目目录、依赖和日志后点击下方按钮重试。",
            detail: "\(message)\n日志：\(serverLogURL.path)",
            buttonTitle: "重试"
        )
    }

    private func showErrorPage(
        title: String,
        message: String,
        detail: String,
        buttonTitle: String
    ) {
        let titleText = htmlEscape(title)
        let messageText = htmlEscape(message)
        let detailText = htmlEscape(detail)
        let buttonText = htmlEscape(buttonTitle)
        let html = """
        <!doctype html>
        <html lang="zh-CN">
        <head>
          <meta charset="utf-8">
          <style>
            :root { color-scheme: dark; }
            body {
              margin: 0;
              min-height: 100vh;
              display: grid;
              place-items: center;
              background: #161b22;
              color: #c9d1d9;
              font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif;
            }
            .card {
              max-width: 560px;
              padding: 28px 32px;
              border: 1px solid #30363d;
              border-radius: 12px;
              background: #1c2129;
            }
            h1 { margin: 0 0 12px; font-size: 18px; color: #e6edf3; }
            p { margin: 8px 0; line-height: 1.7; }
            code {
              padding: 2px 6px;
              border-radius: 4px;
              background: #0d1117;
              color: #ffa657;
            }
            button {
              margin-top: 16px;
              padding: 8px 16px;
              border: 1px solid #58a6ff;
              border-radius: 7px;
              background: #58a6ff;
              color: #0d1117;
              font-weight: 600;
              cursor: pointer;
            }
          </style>
        </head>
        <body>
          <div class="card">
            <h1>\(titleText)</h1>
            <p>\(messageText)</p>
            <p style="color:#8b949e;font-size:12px;white-space:pre-wrap">\(detailText)</p>
            <button onclick="window.webkit.messageHandlers.retry.postMessage(null)">\(buttonText)</button>
          </div>
        </body>
        </html>
        """
        webView.loadHTMLString(html, baseURL: nil)
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            NSWorkspace.shared.open(url)
        }
        return nil
    }

    private func htmlEscape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
