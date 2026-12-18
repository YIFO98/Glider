import AppKit
import ApplicationServices
import OSLog
import SwiftUI
import UniformTypeIdentifiers

private let appName = "Glider"
private let appVersion = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "2.0.1"

private final class GliderApp: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let controller = DragController()
    private let store = GliderStore()
    private let popover = NSPopover()
    private var statusItem: NSStatusItem!
    private var paused = false
    private var stateText = ""
    private var iconState: MenuBarVisualState = .active
    private var count = 0
    private var latest = ""
    private var checkTimer: Timer?
    private var outsideClickMonitor: Any?
    private var pendingSettingsFallback: DispatchWorkItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = MenuBarIcon.image(for: .active)
            button.imagePosition = .imageOnly
            button.target = self
            button.action = #selector(statusButtonClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        configureStoreCallbacks()
        let hosting = NSHostingController(rootView: GliderPopoverView(store: store))
        hosting.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hosting
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self

        controller.onMove = { [weak self] label in
            guard let self else { return }
            self.count += 1
            self.latest = label
            self.refreshStore()
        }

        updateState()
        AppCatalog.syncAuthorizedAppsAsync(forceRefreshInstalled: true) { [weak self] in
            self?.updateState()
            Target.requestMissingAccess()
        }

        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            AppCatalog.syncAuthorizedAppsAsync { [weak self] in
                self?.updateState()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        checkTimer = timer
    }

    private func configureStoreCallbacks() {
        store.version = appVersion
        store.onToggleGlobalPause = { [weak self] shouldPause in
            self?.setPaused(shouldPause)
        }
        store.onToggleAppEnabled = { [weak self] item, enabled in
            self?.toggleApplication(item, enabled: enabled)
        }
        store.onRemoveApp = { [weak self] item in
            self?.removeUnauthorizedApp(item)
        }
        store.onAddRunningApp = { [weak self] entry in
            self?.addRunningApp(entry)
        }
        store.onPickApplications = { [weak self] in
            self?.closePopover()
            self?.addApplications()
        }
        store.onRequestMissingAccess = { [weak self] in
            self?.closePopover()
            self?.requestAccessInteractively()
        }
        store.onRequestAppAccess = { [weak self] item in
            self?.closePopover()
            if let target = Target(rawValue: item.id) {
                self?.requestAccessInteractively(for: [target])
            } else {
                self?.requestAccessInteractively()
            }
        }
        store.onOpenPrivacySettings = { [weak self] in
            self?.closePopover()
            self?.openPrivacySettings()
        }
        store.onShowSetupGuide = { [weak self] in
            self?.closePopover()
            self?.showSetupGuide()
        }
        store.onRevealInFinder = { [weak self] in
            self?.closePopover()
            self?.revealInFinder()
        }
        store.onQuit = { [weak self] in
            self?.quitApp()
        }
    }

    // MARK: - Status Bar Click & Popover Lifecycle

    @objc private func statusButtonClicked(_ sender: NSStatusBarButton) {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            closePopover()
            showQuickContextMenu(from: sender)
            return
        }
        if popover.isShown {
            closePopover()
        } else {
            openPopover(from: sender)
        }
    }

    private func openPopover(from button: NSStatusBarButton) {
        AppCatalog.syncAuthorizedAppsAsync { [weak self] in
            self?.updateState()
        }
        refreshStore()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        installOutsideClickMonitor()
    }

    private func closePopover() {
        popover.performClose(nil)
        removeOutsideClickMonitor()
    }

    func popoverDidClose(_ notification: Notification) {
        removeOutsideClickMonitor()
    }

    private func installOutsideClickMonitor() {
        removeOutsideClickMonitor()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, self.popover.isShown else { return }
            self.closePopover()
        }
    }

    private func removeOutsideClickMonitor() {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
    }

    private func showQuickContextMenu(from button: NSStatusBarButton) {
        let menu = NSMenu()
        let head = NSMenuItem(title: "\(appName) \(appVersion) · \(stateText)", action: nil, keyEquivalent: "")
        menu.addItem(head)
        menu.addItem(.separator())

        let toggleItem = NSMenuItem(title: paused ? "恢复 \(appName)" : "暂停 \(appName)", action: #selector(togglePauseAction), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        let privacyItem = NSMenuItem(title: "在「隐私与安全」中管理应用…", action: #selector(openPrivacySettings), keyEquivalent: "")
        privacyItem.target = self
        menu.addItem(privacyItem)

        let revealItem = NSMenuItem(title: "在访达中显示 \(appName)", action: #selector(revealInFinder), keyEquivalent: "")
        revealItem.target = self
        menu.addItem(revealItem)

        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "退出 \(appName)", action: #selector(quitApp), keyEquivalent: "")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    // MARK: - State Sync & Store Building

    private func updateState() {
        let globalAccess = Target.trustedForAllApplications
        let activeTargets = Target.allCases
        let total = activeTargets.count
        let missing = activeTargets.filter { !$0.allowed }

        let nextState: String
        let nextIcon: MenuBarVisualState

        if paused {
            controller.stop()
            nextState = "已暂停接管"
            nextIcon = .paused
        } else if total == 0 {
            controller.stop()
            if globalAccess {
                nextState = "全局授权已开 · 建议仅保留单项"
                nextIcon = .attention
            } else {
                nextState = "尚未添加应用 · 点「+ 添加应用」开始"
                nextIcon = .active
            }
        } else if missing.count == total {
            controller.stop()
            nextState = "等待辅助功能授权"
            nextIcon = .attention
        } else {
            controller.start()
            if globalAccess {
                nextState = "全局授权已开 · 建议仅保留单项"
                nextIcon = .attention
            } else if missing.isEmpty {
                nextState = "已授权 \(total)/\(total) · 单项同步中"
                nextIcon = .active
            } else {
                nextState = "待授权 \(missing.count) 项 · 已就绪 \(total - missing.count)/\(total)"
                nextIcon = .attention
            }
        }

        if nextState != stateText || nextIcon != iconState {
            stateText = nextState
            iconState = nextIcon
            statusItem.button?.image = MenuBarIcon.image(for: nextIcon)
            statusItem.button?.toolTip = "\(appName) \(appVersion) · \(stateText)"
            report.notice("\(appName, privacy: .public) \(appVersion, privacy: .public) state updated (active=\(total - missing.count)/\(total))")
        }

        refreshStore()
    }

    private func refreshStore() {
        let runningBundleIDs = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let activeTargets = Target.allCases
        let excludedTargets = Target.excluded()

        var seen = Set<String>()
        var allRows = [AppRowItem]()

        for target in activeTargets {
            guard seen.insert(target.rawValue).inserted else { continue }
            let display = target.isChromeMain ? "Chrome 和实时字幕" : target.label
            let isRunning = runningBundleIDs.contains(target.rawValue)
            allRows.append(AppRowItem(
                id: target.rawValue,
                name: display,
                isRunning: isRunning,
                isAllowed: target.allowed,
                isEnabled: true,
                isRecent: !latest.isEmpty && (latest == target.label || latest == display)
            ))
        }

        for target in excludedTargets {
            guard seen.insert(target.rawValue).inserted else { continue }
            let isRunning = runningBundleIDs.contains(target.rawValue)
            allRows.append(AppRowItem(
                id: target.rawValue,
                name: target.label,
                isRunning: isRunning,
                isAllowed: target.allowed,
                isEnabled: false,
                isRecent: false
            ))
        }

        let running = allRows.filter(\.isRunning)
            .sorted {
                if $0.isAllowed != $1.isAllowed { return !$0.isAllowed }
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
        let inactive = allRows.filter { !$0.isRunning }
            .sorted {
                if $0.isAllowed != $1.isAllowed { return !$0.isAllowed }
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }

        let candidates = AppCatalog.availableRunningApps()
        let missingCount = activeTargets.filter { !$0.allowed }.count

        store.globalPaused = paused
        store.globalAccessWarning = Target.trustedForAllApplications
        store.statusHeadline = stateText
        store.moveCount = count
        store.latestMovedName = latest
        store.runningApps = running
        store.inactiveApps = inactive
        store.availableRunningNormal = candidates.filter { !$0.isWebApp }
        store.availableRunningWeb = candidates.filter(\.isWebApp)
        store.missingAuthCount = missingCount
        store.usesSystemSettingsAddFlow = Target.usesSystemSettingsAddFlow
    }

    // MARK: - Actions

    private func setPaused(_ value: Bool) {
        paused = value
        if paused { controller.stop() }
        updateState()
    }

    @objc private func togglePauseAction() {
        setPaused(!paused)
    }

    private func toggleApplication(_ item: AppRowItem, enabled: Bool) {
        if enabled {
            _ = Target.setExcluded(item.id, name: nil)
            if !Target.isBundleAllowed(item.id) {
                _ = Target.setExtra(item.id, name: item.name)
            }
            AppCatalog.syncAuthorizedAppsAsync(forceRefreshInstalled: true) { [weak self] in
                self?.updateState()
            }
        } else {
            controller.stop()
            let stillAllowed = !Target.trustedForAllApplications && Target.isBundleAllowed(item.id)
            Target.removeOrExclude(item.id, name: item.name, keepExcluded: stillAllowed)
            AppCatalog.syncAuthorizedAppsAsync { [weak self] in
                self?.updateState()
            }
        }
        updateState()
    }

    private func removeUnauthorizedApp(_ item: AppRowItem) {
        Target.removeOrExclude(item.id, name: item.name, keepExcluded: false)
        updateState()
    }

    private func addRunningApp(_ entry: AppCatalog.Entry) {
        guard Target.setExtra(entry.bundleID, name: entry.name),
              let target = Target(rawValue: entry.bundleID) else { return }
        updateState()
        if !target.allowed {
            closePopover()
            requestAccessInteractively(for: [target])
        }
    }

    private func addApplications() {
        let panel = NSOpenPanel()
        panel.title = "添加 \(appName) 守护应用"
        panel.message = "选取一款或多款应用；若已在「隐私与安全」中授权，也可跳过此步自动生效。"
        panel.prompt = "添加"
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.treatsFilePackagesAsDirectories = false
        NSApp.activate()
        guard panel.runModal() == .OK else { return }
        var added = [Target]()
        for url in panel.urls {
            guard url.pathExtension.lowercased() == "app",
                  let bundle = Bundle(url: url), let id = bundle.bundleIdentifier,
                  bundle.object(forInfoDictionaryKey: "CFBundlePackageType") as? String == "APPL" else { continue }
            let name = AppCatalog.displayName(forURL: url, bundleID: id)
            guard Target.setExtra(id, name: name),
                  let target = Target(rawValue: id) else { continue }
            added.append(target)
        }
        updateState()
        let missing = added.filter { !$0.allowed }
        if !missing.isEmpty {
            requestAccessInteractively(for: missing)
        }
    }

    private func requestAccessInteractively(for targets: [Target]? = nil) {
        pendingSettingsFallback?.cancel()
        pendingSettingsFallback = nil

        let scope = targets ?? Target.allCases
        let missing = Target.requestMissingAccess(for: scope, probeRunningTargets: true)
        guard !missing.isEmpty else {
            updateState()
            return
        }

        // macOS 27.3+ silently drops AXIsProcessTrustedWithOptions prompts once the app
        // is already enrolled in per-app mode (`why=noDestination`), and also suppresses
        // prompts after denial/cooldown or for non-running targets. Give macOS a brief
        // window to present a native dialog; if none appears, jump to System Settings.
        let missingIDs = missing.map(\.rawValue)
        let fallback = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingSettingsFallback = nil
            let remainingCount = missingIDs.filter { !Target.isBundleAllowed($0) }.count
            let promptVisible = Target.isSystemAuthorizationPromptVisible()
            if AccessPromptPolicy.shouldOpenPrivacySettings(remainingMissingCount: remainingCount,
                                                            promptVisible: promptVisible) {
                report.notice("no system accessibility dialog shown (remaining=\(remainingCount)); opening Privacy Settings")
                self.openPrivacySettings()
            } else {
                self.updateState()
            }
        }
        pendingSettingsFallback = fallback
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: fallback)
    }

    @objc private func openPrivacySettings() {
        for path in ["com.apple.preference.security?Privacy_Accessibility",
                     "com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility",
                     "com.apple.settings.PrivacySecurity.extension"] {
            if let url = URL(string: "x-apple.systempreferences:" + path), NSWorkspace.shared.open(url) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences")
                        .first?.activate(options: [.activateAllWindows])
                }
                report.notice("opened privacy settings")
                return
            }
        }
        let alert = NSAlert()
        alert.messageText = "请在系统设置中打开「隐私与安全」"
        alert.informativeText = """
        在「系统与 App 保护覆盖」（旧版 macOS 为「辅助功能」）中按以下 4 步授权：
        1. 找到 Glider.app，点最右侧的 ⓘ（详细信息）；
        2. 在弹出窗口左下角点 +，选取要辅助拖动的应用；
        3. 将新应用右侧下拉权限选为「始终」（不要停留在「先请求许可」，否则不会自动同步）；
        4. 点右下角「完成」，Glider 会在 2 秒内自动同步生效。
        """
        alert.runModal()
    }

    private func showSetupGuide() {
        NSApp.activate()
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "如何为 Glider 添加并授权应用"
        alert.informativeText = """
        在 macOS 单项授权模式下，只需在系统设置里添加一次，Glider 会于 2 秒内自动双向同步：

        1. 打开系统设置 →「隐私与安全」→「系统与 App 保护覆盖」；
        2. 在列表找到 Glider.app，点最右侧的 ⓘ（详细信息）；
        3. 弹窗左下角点 +，选取需要辅助拖动的应用（也支持 Chrome 网页应用）；
        4. 将该应用右侧下拉框改为「始终」（关键：保持「先请求许可」不会自动同步），点右下角「完成」。

        之后想临时停用某个应用，直接在 Glider 面板关掉它的单应用开关即可，无需改动系统设置。
        """
        alert.addButton(withTitle: "打开隐私设置")
        alert.addButton(withTitle: "知道了")
        if alert.runModal() == .alertFirstButtonReturn {
            openPrivacySettings()
        }
    }

    @objc private func revealInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        pendingSettingsFallback?.cancel()
        pendingSettingsFallback = nil
        removeOutsideClickMonitor()
        checkTimer?.invalidate()
        controller.stop()
    }
}

if CommandLine.arguments.contains("--probe") {
    inspectWindows()
    exit(EXIT_SUCCESS)
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
private let delegate = GliderApp()
app.delegate = delegate
app.run()
