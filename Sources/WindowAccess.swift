import AppKit
import ApplicationServices
import UniformTypeIdentifiers

extension Target {
    static var supportsPerTargetAccess: Bool {
        if #available(macOS 27.3, *) { return true }
        return false
    }

    static var usesSystemSettingsAddFlow: Bool {
        AccessPromptPolicy.usesSystemSettingsAddFlow(
            supportsPerTargetAccess: supportsPerTargetAccess,
            isTrustedAny: AXIsProcessTrusted(),
            trustedForAllApplications: trustedForAllApplications
        )
    }

    static var trustedForAllApplications: Bool {
        if #available(macOS 27.3, *) {
            let key = kAXTrustedCheckOptionTargetBundleIdentifier as String
            return AXIsProcessTrustedWithOptions([key: kAXTrustedCheckTargetAllApplications] as CFDictionary)
        }
        return AXIsProcessTrusted()
    }

    static func isBundleAllowed(_ bundleID: String) -> Bool {
        if #available(macOS 27.3, *) {
            let key = kAXTrustedCheckOptionTargetBundleIdentifier as String
            return AXIsProcessTrustedWithOptions([key: bundleID] as CFDictionary)
        }
        return AXIsProcessTrusted()
    }

    var allowed: Bool { Self.isBundleAllowed(rawValue) }

    @discardableResult
    static func requestMissingAccess(for targets: [Target] = Target.allCases,
                                     probeRunningTargets: Bool = false) -> [Target] {
        let missing = targets.filter { !$0.allowed }
        guard !missing.isEmpty else { return [] }
        let missingIDs = missing.map(\.rawValue)
        if #available(macOS 27.3, *) {
            let value: Any = missingIDs.count == 1 ? missingIDs[0] : missingIDs
            let options: [String: Any] = [
                kAXTrustedCheckOptionTargetBundleIdentifier as String: value,
                kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true
            ]
            _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
        } else {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        }
        if probeRunningTargets {
            probePerTargetAccess(for: missingIDs)
        }
        return missing
    }

    /// Sends a lightweight read-only `kAXRoleAttribute` probe to any currently running
    /// unauthorized target so macOS 27.3+ receives a real per-destination request
    /// (`kind=perDestination`), triggering the native dialog if the target is set to "Ask"
    /// and surfacing it under Recently Requested in System Settings.
    private static func probePerTargetAccess(for bundleIDs: [String]) {
        let pids: [pid_t] = bundleIDs.flatMap { id in
            NSRunningApplication.runningApplications(withBundleIdentifier: id).map(\.processIdentifier)
        }
        guard !pids.isEmpty else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            for pid in pids {
                let app = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(app, 0.25)
                var value: CFTypeRef?
                _ = AXUIElementCopyAttributeValue(app, kAXRoleAttribute as CFString, &value)
            }
        }
    }

    static func isSystemAuthorizationPromptVisible() -> Bool {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                        kCGNullWindowID) as? [[String: Any]] else { return false }
        for row in windows {
            let alpha = (row[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
            guard let pid = (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  let coordinates = row[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: coordinates) else { continue }
            let bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
            if AccessPromptPolicy.isPromptWindow(bundleID: bundleID, alpha: alpha, bounds: bounds) {
                return true
            }
        }
        return false
    }
}

enum AppCatalog {
    struct Entry: Hashable {
        let bundleID: String
        let name: String
        let isWebApp: Bool
    }

    private static let syncQueue = DispatchQueue(label: "com.yifo98.glider.sync", qos: .utility)
    private static let cacheLock = NSLock()
    private static var installedCache = [String: String]()
    private static var iconCache = [String: NSImage]()
    private static var lastInstalledScan: TimeInterval = 0

    static func appIcon(forBundleID id: String) -> NSImage {
        if let cached = iconCache[id] { return cached }
        let icon: NSImage
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: id).first,
           let runningIcon = running.icon {
            icon = runningIcon
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            icon = NSWorkspace.shared.icon(forFile: url.path)
        } else {
            icon = NSWorkspace.shared.icon(for: .applicationBundle)
        }
        icon.size = NSSize(width: 24, height: 24)
        iconCache[id] = icon
        return icon
    }

    private static let ignoredSystemBundles: Set<String> = [
        "com.apple.dock",
        "com.apple.WindowManager",
        "com.apple.controlcenter",
        "com.apple.notificationcenterui",
        "com.apple.Spotlight",
        "com.apple.loginwindow",
        "com.apple.systemuiserver",
        "com.apple.ScreenSaver.Engine",
        "com.apple.universalcontrol",
        "com.apple.TextInputMenuAgent",
        "com.apple.TextInputSwitcher"
    ]

    static func displayName(forURL url: URL, bundleID: String) -> String {
        let base: String
        if let bundle = Bundle(url: url), let localized = localizedBundleName(bundle) {
            base = localized
        } else {
            let fmName = Target.cleanDisplayName(FileManager.default.displayName(atPath: url.path))
            base = fmName.isEmpty ? Target.cleanDisplayName(url.lastPathComponent) : fmName
        }
        if let source = Target.webAppSource(bundleID) {
            return base + " · " + source
        }
        return base
    }

    private static func localizedBundleName(_ bundle: Bundle) -> String? {
        let preferred = Bundle.preferredLocalizations(from: bundle.localizations,
                                                      forPreferences: Locale.preferredLanguages)
        var candidates = preferred
        for lang in Locale.preferredLanguages {
            if lang.hasPrefix("zh-Hans") || lang.hasPrefix("zh_CN") {
                for alias in ["zh-Hans", "zh_CN", "zh-CN"] where !candidates.contains(alias) {
                    candidates.append(alias)
                }
            }
        }
        for loc in candidates {
            if let path = bundle.path(forResource: "InfoPlist", ofType: "strings", inDirectory: nil, forLocalization: loc),
               let dict = NSDictionary(contentsOfFile: path) as? [String: Any] {
                if let display = dict["CFBundleDisplayName"] as? String {
                    let clean = Target.cleanDisplayName(display)
                    if !clean.isEmpty { return clean }
                }
                if let name = dict["CFBundleName"] as? String {
                    let clean = Target.cleanDisplayName(name)
                    if !clean.isEmpty { return clean }
                }
            }
        }
        if let display = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String {
            let clean = Target.cleanDisplayName(display)
            if !clean.isEmpty { return clean }
        }
        if let name = bundle.object(forInfoDictionaryKey: "CFBundleName") as? String {
            let clean = Target.cleanDisplayName(name)
            if !clean.isEmpty { return clean }
        }
        return nil
    }

    static func displayName(forRunningApp app: NSRunningApplication, bundleID: String) -> String {
        if let source = Target.webAppSource(bundleID) {
            let base = Target.cleanDisplayName(app.localizedName ?? bundleID)
            return (base.isEmpty ? bundleID : base) + " · " + source
        }
        if let url = app.bundleURL {
            let localized = displayName(forURL: url, bundleID: bundleID)
            if !localized.isEmpty { return localized }
        }
        let fallback = Target.cleanDisplayName(app.localizedName ?? bundleID)
        return fallback.isEmpty ? bundleID : fallback
    }

    static func displayName(forRunningPID pid: pid_t, bundleID: String) -> String {
        if let app = NSRunningApplication(processIdentifier: pid) {
            return displayName(forRunningApp: app, bundleID: bundleID)
        }
        return bundleID
    }

    static func runningSnapshot() -> [Entry] {
        var seen = Set<String>()
        var result = [Entry]()
        for app in NSWorkspace.shared.runningApplications {
            guard let id = app.bundleIdentifier,
                  Target.validExtra(id),
                  !ignoredSystemBundles.contains(id) else { continue }
            let isWeb = Target.webAppSource(id) != nil
            guard isWeb || app.activationPolicy != .prohibited else { continue }
            guard seen.insert(id).inserted else { continue }
            result.append(Entry(bundleID: id, name: displayName(forRunningApp: app, bundleID: id), isWebApp: isWeb))
        }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func availableRunningApps() -> [Entry] {
        let known = Set(Target.allCases.map(\.rawValue) + Target.excluded().map(\.rawValue))
        return runningSnapshot().filter { !known.contains($0.bundleID) }
    }

    private static func scanInstalledApplications() -> [String: String] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let roots = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications", isDirectory: true),
            home.appendingPathComponent("Applications", isDirectory: true)
        ]
        var found = [String: String]()
        for root in roots {
            guard fm.fileExists(atPath: root.path) else { continue }
            scanDirectory(root, depth: 0, maxDepth: 2, into: &found)
        }
        return found
    }

    private static func scanDirectory(_ dir: URL, depth: Int, maxDepth: Int, into found: inout [String: String]) {
        guard depth <= maxDepth else { return }
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isAliasFileKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        for item in items {
            let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isAliasFileKey])
            if values?.isSymbolicLink == true || values?.isAliasFile == true { continue }
            guard values?.isDirectory == true else { continue }
            if item.pathExtension.lowercased() == "app" {
                guard let bundle = Bundle(url: item),
                      let id = bundle.bundleIdentifier,
                      bundle.object(forInfoDictionaryKey: "CFBundlePackageType") as? String == "APPL",
                      Target.validExtra(id) else { continue }
                if found[id] == nil {
                    found[id] = displayName(forURL: item, bundleID: id)
                }
            } else if depth < maxDepth {
                scanDirectory(item, depth: depth + 1, maxDepth: maxDepth, into: &found)
            }
        }
    }

    private static func installedSnapshot(forceRefresh: Bool) -> [String: String] {
        let now = ProcessInfo.processInfo.systemUptime
        cacheLock.lock()
        let fresh = !forceRefresh && !installedCache.isEmpty && (now - lastInstalledScan < 20)
        let current = installedCache
        cacheLock.unlock()
        if fresh { return current }
        let scanned = scanInstalledApplications()
        cacheLock.lock()
        installedCache = scanned
        lastInstalledScan = ProcessInfo.processInfo.systemUptime
        cacheLock.unlock()
        return scanned
    }

    static func syncAuthorizedAppsSync(forceRefreshInstalled: Bool = false) {
        guard !Target.trustedForAllApplications else {
            Target.updateDiscovered([:])
            return
        }
        var candidates = installedSnapshot(forceRefresh: forceRefreshInstalled)
        for running in runningSnapshot() {
            candidates[running.bundleID] = running.name
        }
        var authorized = [String: String]()
        for (id, name) in candidates {
            guard Target.validExtra(id), !Target.isExcluded(id) else { continue }
            if Target.isBundleAllowed(id) {
                authorized[id] = name
            }
        }
        Target.updateDiscovered(authorized)
    }

    static func syncAuthorizedAppsAsync(forceRefreshInstalled: Bool = false, completion: (() -> Void)? = nil) {
        let running = runningSnapshot()
        syncQueue.async {
            guard !Target.trustedForAllApplications else {
                Target.updateDiscovered([:])
                if let completion { DispatchQueue.main.async(execute: completion) }
                return
            }
            var candidates = installedSnapshot(forceRefresh: forceRefreshInstalled)
            for app in running {
                candidates[app.bundleID] = app.name
            }
            var authorized = [String: String]()
            for (id, name) in candidates {
                guard Target.validExtra(id), !Target.isExcluded(id) else { continue }
                if Target.isBundleAllowed(id) {
                    authorized[id] = name
                }
            }
            Target.updateDiscovered(authorized)
            if let completion { DispatchQueue.main.async(execute: completion) }
        }
    }
}

private func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
    return value
}

private func elementAttribute(_ element: AXUIElement, _ key: String) -> AXUIElement? {
    guard let value = attribute(element, key), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    return (value as! AXUIElement)
}

private func bounds(_ element: AXUIElement) -> CGRect? {
    guard let position = attribute(element, kAXPositionAttribute),
          let size = attribute(element, kAXSizeAttribute),
          CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
    var origin = CGPoint.zero, dimensions = CGSize.zero
    guard AXValueGetValue(position as! AXValue, .cgPoint, &origin),
          AXValueGetValue(size as! AXValue, .cgSize, &dimensions) else { return nil }
    return CGRect(origin: origin, size: dimensions)
}

// Only the owner, layer and geometry are consulted. No screen image or window name is read.
struct VisibleWindow {
    let target: Target
    let pid: pid_t
    let frame: CGRect
    let caption: Bool

    static func at(_ point: CGPoint) -> VisibleWindow? {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                        kCGNullWindowID) as? [[String: Any]] else { return nil }
        for row in windows {
            guard (row[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1 > 0.01,
                  let coordinates = row[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: coordinates),
                  frame.contains(point) else { continue }
            guard let layer = (row[kCGWindowLayer as String] as? NSNumber)?.intValue,
                  layer == 0 || layer == 3 else { continue }
            guard let pid = (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value else {
                if layer == 0 { return nil }
                continue
            }
            let id = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
            let candidate: Target?
            if let id {
                if let known = Target(rawValue: id) {
                    candidate = known
                } else if !Target.trustedForAllApplications,
                          Target.validExtra(id),
                          !Target.isExcluded(id),
                          Target.isBundleAllowed(id) {
                    let name = AppCatalog.displayName(forRunningPID: pid, bundleID: id)
                    Target.recordDiscovered(id, name: name)
                    candidate = Target.runtime(id, name: name)
                } else {
                    candidate = nil
                }
            } else {
                candidate = nil
            }
            let route = SurfaceRoute.classify(layer: layer, target: candidate, frame: frame, point: point)
            if route == .skip { continue }
            guard route != .stop, let target = candidate, target.allowed else { return nil }
            let caption = route == .caption
            var element: AXUIElement?
            let desktop = AXUIElementCreateSystemWide()
            AXUIElementSetMessagingTimeout(desktop, 0.1)
            guard AXUIElementCopyElementAtPosition(desktop, Float(point.x), Float(point.y), &element) == .success,
                  let element else { return nil }
            var actual: pid_t = 0
            guard AXUIElementGetPid(element, &actual) == .success else { return nil }
            if actual != pid {
                if caption { continue }
                return nil
            }
            let hitWindow = (attribute(element, kAXRoleAttribute) as? String == kAXWindowRole)
                ? element : elementAttribute(element, kAXWindowAttribute)
            if let hitWindow, let actualBounds = bounds(hitWindow), !DragRules.close(actualBounds, frame) {
                if caption { continue }
                return nil
            }
            return .init(target: target, pid: pid, frame: frame, caption: caption)
        }
        return nil
    }
}

struct MovableWindow {
    let app: AXUIElement
    let window: AXUIElement
    let pid: pid_t
    let target: Target
    let frame: CGRect
    let caption: Bool
    var label: String { caption ? "Chrome 实时字幕" : target.label }

    static func eligible(pid: pid_t, target: Target, caption: Bool = false) -> [MovableWindow] {
        guard NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == target.rawValue else { return [] }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.12)
        guard let list = attribute(app, kAXWindowsAttribute) as? [AXUIElement] else { return [] }
        return list.compactMap { window in
            AXUIElementSetMessagingTimeout(window, 0.08)
            var writable = DarwinBoolean(false)
            guard (attribute(window, kAXRoleAttribute) as? String) == kAXWindowRole,
                  (attribute(window, kAXSubroleAttribute) as? String) == (caption ? "AXUnknown" : kAXStandardWindowSubrole),
                  (attribute(window, kAXMinimizedAttribute) as? Bool) != true,
                  (attribute(window, "AXFullScreen") as? Bool) != true,
                  (attribute(window, kAXModalAttribute) as? Bool) != true,
                  AXUIElementIsAttributeSettable(window, kAXPositionAttribute as CFString, &writable) == .success,
                  writable.boolValue, let frame = bounds(window) else { return nil }
            if caption && (!target.isChromeMain || !ChromeGeometry.isCaption(window)) { return nil }
            return MovableWindow(app: app, window: window, pid: pid, target: target, frame: frame, caption: caption)
        }
    }

    func accepts(_ point: CGPoint) -> Bool {
        guard caption ? target.includesCaption(point, in: frame) : target.includes(point, in: frame) else { return false }
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit) == .success,
              var cursor = hit else { return false }
        var owner: pid_t = 0
        guard AXUIElementGetPid(cursor, &owner) == .success, owner == pid else { return false }
        if let parentWindow = elementAttribute(cursor, kAXWindowAttribute),
           !CFEqual(parentWindow, window) { return false }
        for _ in 0..<18 {
            if CFEqual(cursor, window) {
                return !target.isChromeBrowser || caption || ChromeGeometry.freeTabBar(point, window: window)
            }
            guard let role = attribute(cursor, kAXRoleAttribute) as? String else { return false }
            if role == kAXWindowRole || role == kAXApplicationRole { return false }
            if target.isWebApp && (role == "AXWebArea" || role == "AXScrollArea") { return false }
            let subrole = attribute(cursor, kAXSubroleAttribute) as? String
            if role == "AXTabGroup" && !target.isChromeBrowser {
                guard ChromeGeometry.freeTabGroup(cursor, at: point) else { return false }
            } else if DragRules.interactive(role: role, subrole: subrole) {
                return false
            }
            guard let parent = elementAttribute(cursor, kAXParentAttribute) else { return false }
            cursor = parent
        }
        return false
    }

    func diagnose(_ point: CGPoint) -> String {
        var hit: AXUIElement?
        let err = AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit)
        guard err == .success, var cursor = hit else { return "copyErr=\(err.rawValue)" }
        var owner: pid_t = 0
        guard AXUIElementGetPid(cursor, &owner) == .success else { return "pidErr" }
        if owner != pid { return "ownerMismatch(\(owner)!=\(pid))" }
        if let parentWindow = elementAttribute(cursor, kAXWindowAttribute), !CFEqual(parentWindow, window) {
            return "windowMismatch"
        }
        if let role = attribute(cursor, kAXRoleAttribute) as? String, role == "AXTabGroup" {
            let children = (attribute(cursor, kAXChildrenAttribute) as? [AXUIElement]) ?? []
            let summary = children.prefix(12).map { child -> String in
                let r = (attribute(child, kAXRoleAttribute) as? String) ?? "?"
                let sr = (attribute(child, kAXSubroleAttribute) as? String).map { "(\($0))" } ?? ""
                let b = bounds(child).map { "@[\(Int($0.minX - frame.minX)),\(Int($0.minY - frame.minY)),\(Int($0.width))x\(Int($0.height))]" } ?? ""
                return r + sr + b
            }
            return "AXTabGroup(children=\(children.count): \(summary.joined(separator: ", ")))"
        }
        var chain = [String]()
        for _ in 0..<24 {
            if CFEqual(cursor, window) {
                chain.append("WINDOW")
                return chain.joined(separator: "->")
            }
            guard let role = attribute(cursor, kAXRoleAttribute) as? String else {
                chain.append("noRole")
                return chain.joined(separator: "->")
            }
            let subrole = attribute(cursor, kAXSubroleAttribute) as? String
            let label = subrole.map { "\(role)(\($0))" } ?? role
            chain.append(label)
            if role == kAXWindowRole || role == kAXApplicationRole { break }
            guard let parent = elementAttribute(cursor, kAXParentAttribute) else {
                chain.append("noParent")
                break
            }
            cursor = parent
        }
        return chain.joined(separator: "->")
    }

    static func locate(_ top: VisibleWindow, point: CGPoint) -> MovableWindow? {
        eligible(pid: top.pid, target: top.target, caption: top.caption).first {
            DragRules.close(top.frame, $0.frame) && $0.accepts(point)
        }
    }

    func current() -> CGRect? {
        guard (attribute(window, "AXFullScreen") as? Bool) != true,
              (attribute(window, kAXMinimizedAttribute) as? Bool) != true else { return nil }
        return bounds(window)
    }

    func move(_ point: CGPoint) -> AXError {
        var origin = point
        guard let value = AXValueCreate(.cgPoint, &origin) else { return .illegalArgument }
        return AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value)
    }
}

// Read-only tool for diagnosing configured applications. Never prints window titles.
func inspectWindows() {
    AppCatalog.syncAuthorizedAppsSync(forceRefreshInstalled: true)
    let trusted = AXIsProcessTrusted()
    let allApps = Target.trustedForAllApplications
    print("accessibility=\(trusted) trustedForAllApps=\(allApps) discovered=\(Target.discoveredSnapshot().count)")
    for target in Target.allCases {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: target.rawValue)
        let allowed = target.allowed
        print("\(target.label) [\(target.rawValue)] allowed=\(allowed) running=\(apps.count)")
        guard allowed else { continue }
        for application in apps {
            let candidates = MovableWindow.eligible(pid: application.processIdentifier, target: target)
            print("  movable=\(candidates.count)")
            for w in candidates {
                let offsets = stride(from: 96, through: Int(w.frame.width) - 14, by: 55)
                for y in [18, 28, 34] {
                    let hits = offsets.filter { x in
                        w.accepts(CGPoint(x: w.frame.minX + CGFloat(x), y: w.frame.minY + CGFloat(y)))
                    }
                    print("  y=\(y) titleBarTests=\(offsets.underestimatedCount) permitted=\(hits.count) offsets=\(hits.prefix(5))")
                    if hits.isEmpty {
                        let sampleX = min(Int(w.frame.width) / 2, max(150, Int(w.frame.width) - 100))
                        let diag = w.diagnose(CGPoint(x: w.frame.minX + CGFloat(sampleX), y: w.frame.minY + CGFloat(y)))
                        print("    diag(x=\(sampleX),y=\(y)): \(diag)")
                    }
                }
            }
        }
    }
}

private enum ChromeGeometry {
    static func isCaption(_ window: AXUIElement) -> Bool {
        guard let children = attribute(window, kAXChildrenAttribute) as? [AXUIElement],
              let alert = children.first,
              attribute(alert, kAXSubroleAttribute) as? String == "AXApplicationAlertDialog" else { return false }
        var budget = 42
        func document(_ parent: AXUIElement, _ depth: Int, inDialog: Bool) -> Bool {
            guard depth < 10, budget > 0,
                  let children = attribute(parent, kAXChildrenAttribute) as? [AXUIElement] else { return false }
            for node in children.prefix(14) {
                budget -= 1
                guard budget >= 0 else { return false }
                guard attribute(node, kAXRoleAttribute) as? String == kAXGroupRole else { continue }
                let kind = attribute(node, kAXSubroleAttribute) as? String
                if kind == "AXDocument" { return inDialog }
                if document(node, depth + 1, inDialog: inDialog || kind == "AXApplicationDialog") { return true }
            }
            return false
        }
        return document(alert, 0, inDialog: false)
    }

    static func freeTabBar(_ point: CGPoint, window: AXUIElement) -> Bool {
        var budget = 64
        var foundStrip = false
        func free(_ element: AXUIElement, _ depth: Int) -> Bool {
            guard depth < 12, budget > 0 else { return false }
            guard let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] else { return true }
            for child in children {
                budget -= 1
                guard budget >= 0 else { return false }
                guard let role = attribute(child, kAXRoleAttribute) as? String,
                      role == kAXGroupRole || role == "AXTabGroup" || DragRules.interactive(role: role, subrole: nil),
                      let box = bounds(child), box.height > 0, box.width > 0,
                      point.y >= box.minY, point.y < box.maxY else { continue }
                if role == "AXTabGroup" { foundStrip = true }
                if role == kAXGroupRole {
                    if !free(child, depth + 1) { return false }
                } else if box.insetBy(dx: -2, dy: 0).contains(point) { return false }
            }
            return true
        }
        return free(window, 0) && foundStrip
    }

    static func freeTabGroup(_ group: AXUIElement, at point: CGPoint) -> Bool {
        guard let children = attribute(group, kAXChildrenAttribute) as? [AXUIElement],
              !children.isEmpty else { return false }
        for child in children.prefix(48) {
            guard let box = bounds(child), box.width > 0, box.height > 0 else { continue }
            if box.insetBy(dx: -2, dy: 0).contains(point) { return false }
        }
        return true
    }
}
