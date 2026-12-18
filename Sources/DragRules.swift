import CoreGraphics
import Foundation

struct Target: Hashable {
    let rawValue: String
    let label: String

    private init(_ id: String, _ label: String) {
        self.rawValue = id
        self.label = label
    }

    // Open-source builds ship with zero preconfigured applications.
    // Users opt in per app via the popover or System Settings -> Privacy & Security.
    static let builtins: [Target] = []

    static let chromeBundleID = "com.google.Chrome"
    static let chromeBetaBundleID = "com.google.Chrome.beta"

    static func webAppSource(_ id: String) -> String? {
        for (prefix, source) in [("com.google.Chrome.app.", "Chrome"),
                                 ("com.google.Chrome.beta.app.", "Chrome Beta")] where id.hasPrefix(prefix) {
            let suffix = id.dropFirst(prefix.count).utf8
            if suffix.count == 32 && suffix.allSatisfy({ (97...112).contains($0) }) { return source }
        }
        return nil
    }

    var isWebApp: Bool { Self.webAppSource(rawValue) != nil }
    var isChromeMain: Bool { rawValue == Self.chromeBundleID }
    var isChromeBrowser: Bool { rawValue == Self.chromeBundleID || rawValue == Self.chromeBetaBundleID }

    private static let key = "ExtraApplications"
    private static let excludedKey = "ExcludedApplications"
    private static let discoveredLock = NSLock()
    private static var discoveredMap = [String: String]()

    static func cleanDisplayName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasSuffix(".app"), trimmed.count > 4 {
            return String(trimmed.dropLast(4))
        }
        return trimmed
    }

    static func validExtra(_ id: String) -> Bool {
        guard !id.isEmpty, id != "com.yifo98.glider", id != Bundle.main.bundleIdentifier,
              !builtins.contains(where: { $0.rawValue == id }) else { return false }
        return id.range(of: "^[a-zA-Z0-9][a-zA-Z0-9._-]+$", options: .regularExpression) != nil
    }

    static func runtime(_ id: String, name: String) -> Target? {
        let clean = cleanDisplayName(name)
        guard validExtra(id), !clean.isEmpty else { return nil }
        return Target(id, clean)
    }

    static func updateDiscovered(_ entries: [String: String]) {
        var sanitized = [String: String]()
        for (id, name) in entries {
            let clean = cleanDisplayName(name)
            if validExtra(id), !clean.isEmpty {
                sanitized[id] = clean
            }
        }
        discoveredLock.lock()
        discoveredMap = sanitized
        discoveredLock.unlock()
    }

    static func recordDiscovered(_ id: String, name: String) {
        let clean = cleanDisplayName(name)
        guard validExtra(id), !clean.isEmpty else { return }
        discoveredLock.lock()
        discoveredMap[id] = clean
        discoveredLock.unlock()
    }

    static func discoveredSnapshot() -> [String: String] {
        discoveredLock.lock()
        let copy = discoveredMap
        discoveredLock.unlock()
        return copy
    }

    static func excluded(in defaults: UserDefaults = .standard) -> [Target] {
        let entries = defaults.dictionary(forKey: excludedKey) as? [String: String] ?? [:]
        return entries.compactMap { id, label -> Target? in
            let clean = cleanDisplayName(label)
            guard validExtra(id), !clean.isEmpty else { return nil }
            return Target(id, clean)
        }.sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
    }

    static func isExcluded(_ id: String, in defaults: UserDefaults = .standard) -> Bool {
        let entries = defaults.dictionary(forKey: excludedKey) as? [String: String] ?? [:]
        return entries[id] != nil
    }

    @discardableResult static func setExcluded(_ id: String, name: String?,
                                               in defaults: UserDefaults = .standard) -> Bool {
        guard validExtra(id) else { return false }
        var entries = defaults.dictionary(forKey: excludedKey) as? [String: String] ?? [:]
        if let name {
            let clean = cleanDisplayName(name)
            guard !clean.isEmpty else { return false }
            entries[id] = clean
        } else {
            entries[id] = nil
        }
        defaults.set(entries, forKey: excludedKey)
        return true
    }

    static func extras(in defaults: UserDefaults = .standard) -> [Target] {
        let entries = defaults.dictionary(forKey: key) as? [String: String] ?? [:]
        let blocked = defaults.dictionary(forKey: excludedKey) as? [String: String] ?? [:]
        return entries.compactMap { id, label -> Target? in
            let clean = cleanDisplayName(label)
            guard validExtra(id), !clean.isEmpty, blocked[id] == nil else { return nil }
            return Target(id, clean)
        }.sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
    }

    static func managedExtras(in defaults: UserDefaults = .standard,
                              discovered: [String: String]? = nil) -> [Target] {
        let manual = defaults.dictionary(forKey: key) as? [String: String] ?? [:]
        let blocked = defaults.dictionary(forKey: excludedKey) as? [String: String] ?? [:]
        let synced = discovered ?? discoveredSnapshot()
        var merged = [String: String]()
        for (id, label) in manual {
            let clean = cleanDisplayName(label)
            guard validExtra(id), !clean.isEmpty, blocked[id] == nil else { continue }
            merged[id] = clean
        }
        for (id, label) in synced {
            let clean = cleanDisplayName(label)
            guard validExtra(id), !clean.isEmpty, blocked[id] == nil else { continue }
            if merged[id] == nil {
                merged[id] = clean
            }
        }
        return merged.map { Target($0.key, $0.value) }
            .sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
    }

    @discardableResult static func setExtra(_ id: String, name: String?,
                                            in defaults: UserDefaults = .standard) -> Bool {
        guard validExtra(id) else { return false }
        var entries = defaults.dictionary(forKey: key) as? [String: String] ?? [:]
        if let name {
            let clean = cleanDisplayName(name)
            guard !clean.isEmpty else { return false }
            entries[id] = clean
            // Explicitly adding an application lifts any prior exclusion.
            _ = setExcluded(id, name: nil, in: defaults)
        } else {
            entries[id] = nil
        }
        defaults.set(entries, forKey: key)
        return true
    }

    static func removeOrExclude(_ id: String, name: String, keepExcluded: Bool,
                                in defaults: UserDefaults = .standard) {
        guard validExtra(id) else { return }
        _ = setExtra(id, name: nil, in: defaults)
        if keepExcluded {
            _ = setExcluded(id, name: name, in: defaults)
        } else {
            _ = setExcluded(id, name: nil, in: defaults)
        }
    }

    static var allCases: [Target] { builtins + managedExtras() }

    init?(rawValue: String) {
        guard let match = Self.allCases.first(where: { $0.rawValue == rawValue }) else { return nil }
        self = match
    }

    func includesCaption(_ p: CGPoint, in rect: CGRect) -> Bool {
        guard isChromeMain, rect.width >= 280, rect.width <= 1400,
              rect.height >= 52, rect.height <= 520, rect.width > rect.height,
              rect.insetBy(dx: 8, dy: 6).contains(p) else { return false }
        let x = p.x - rect.minX, y = p.y - rect.minY
        if y < 32 && (x < 90 || x >= rect.width - 68) { return false }
        return y < rect.height - 26
    }

    // Coordinates are in global display points, with the main display's top left at (0, 0).
    func includes(_ p: CGPoint, in rect: CGRect) -> Bool {
        guard rect.width >= 300, rect.height >= 120, rect.contains(p) else { return false }
        let x = p.x - rect.minX, y = p.y - rect.minY
        // Chrome web apps use a separate 38-point title bar without the browser tab strip.
        // Leave the system controls on the left and the extension and menu buttons on the right.
        if isWebApp { return y >= 7 && y < 35 && x >= 90 && x < rect.width - 86 }
        let height: CGFloat
        switch rawValue {
        case "com.microsoft.VSCode", "com.google.antigravity": height = 33
        case "com.openai.codex": height = 36
        case "com.spotify.client": height = 40
        case _ where isChromeBrowser: height = 39
        default: height = 38
        }
        guard y >= 7, y < height, x >= 86, x < rect.width - 12 else { return false }
        // Avoid center command/search bars in popular Electron apps when opted in by the user.
        switch rawValue {
        case "com.microsoft.VSCode":
            if y >= 9 && x > rect.width * 0.32 && x < rect.width * 0.68 { return false }
        case "com.spotify.client":
            if y >= 9 && x > rect.width * 0.31 && x < rect.width * 0.69 { return false }
        case _ where isChromeBrowser:
            return x >= 126
        default:
            break
        }
        return true
    }
}

// Layer 3 can be a pass-through overlay covering a whole screen. Only a
// plausible Chrome caption on that layer is a candidate. A normal foreground
// window remains a boundary, including when its app is not configured.
enum SurfaceRoute: Equatable {
    case skip, stop, title, caption

    static func classify(layer: Int, target: Target?, frame: CGRect, point: CGPoint) -> Self {
        guard frame.contains(point) else { return .skip }
        if layer == 3 {
            return target?.includesCaption(point, in: frame) == true ? .caption : .skip
        }
        guard layer == 0 else { return .skip }
        return target?.includes(point, in: frame) == true ? .title : .stop
    }
}

enum DragRules {
    static let grace: TimeInterval = 0.035
    static let distance: CGFloat = 4
    static let excluded: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
    static func plain(_ flags: CGEventFlags, clicks: Int64) -> Bool {
        clicks <= 1 && flags.intersection(excluded).isEmpty
    }
    static func interactive(role: String, subrole: String?) -> Bool {
        if let subrole, ["AXTabButton", "AXSearchField", "AXCloseButton", "AXMinimizeButton",
                          "AXZoomButton", "AXFullScreenButton"].contains(subrole) { return true }
        switch role {
        case "AXTabGroup", "AXButton", "AXTextField", "AXTextArea", "AXComboBox", "AXPopUpButton",
             "AXMenuButton", "AXRadioButton", "AXCheckBox", "AXLink", "AXTab", "AXMenu",
             "AXMenuItem", "AXSlider", "AXScrollBar", "AXSplitter", "AXIncrementor",
             "AXOutline", "AXRow", "AXDisclosureTriangle", "AXColorWell", "AXCell",
             "AXSheet", "AXDialog", "AXMenuBarItem", "AXSwitch": return true
        default: return false
        }
    }
    static func confirmedMotion(from a: CGRect, to b: CGRect) -> Bool {
        abs(a.minX - b.minX) > 1 || abs(a.minY - b.minY) > 1
    }
    static func close(_ a: CGRect, _ b: CGRect, tolerance: CGFloat = 2) -> Bool {
        abs(a.minX - b.minX) <= tolerance && abs(a.minY - b.minY) <= tolerance &&
        abs(a.width - b.width) <= tolerance && abs(a.height - b.height) <= tolerance
    }
}

enum AccessPromptPolicy {
    static let promptAgentBundleIDs: Set<String> = [
        "com.apple.accessibility.universalAccessAuthWarn",
        "com.apple.UserNotificationCenter"
    ]

    static func isPromptWindow(bundleID: String?, alpha: Double, bounds: CGRect) -> Bool {
        guard let bundleID, promptAgentBundleIDs.contains(bundleID) else { return false }
        return alpha > 0.01 && bounds.width >= 120 && bounds.height >= 60
    }

    static func shouldOpenPrivacySettings(remainingMissingCount: Int, promptVisible: Bool) -> Bool {
        remainingMissingCount > 0 && !promptVisible
    }

    /// On macOS 27.3+ once enrolled in per-app accessibility mode, System Settings is the
    /// single source of truth and automatically syncs back into Glider within 2 seconds.
    /// Routing "+ 添加应用" directly to Privacy Settings eliminates picking each app twice.
    static func usesSystemSettingsAddFlow(supportsPerTargetAccess: Bool,
                                          isTrustedAny: Bool,
                                          trustedForAllApplications: Bool) -> Bool {
        supportsPerTargetAccess && isTrustedAny && !trustedForAllApplications
    }
}

struct Gesture {
    let down: CGPoint
    let initial: CGRect
    let started: TimeInterval
    private(set) var firstMotion: TimeInterval?
    private(set) var moving = false
    private(set) var finished = false
    private var last: CGPoint?
    private var failures = 0

    init(down: CGPoint, initial: CGRect, started: TimeInterval) {
        self.down = down
        self.initial = initial
        self.started = started
    }

    // Before taking over, compare the actual position with the frame at mouse-down.
    mutating func next(_ point: CGPoint, now: TimeInterval, held: Bool, current: () -> CGRect?) -> CGPoint? {
        guard !finished, held, now >= started, now - started < 90 else {
            finished = true
            return nil
        }
        let dx = point.x - down.x, dy = point.y - down.y
        if !moving {
            guard hypot(dx, dy) >= DragRules.distance else { return nil }
            if firstMotion == nil { firstMotion = now }
            guard now - firstMotion! >= DragRules.grace else { return nil }
            guard let actual = current(), DragRules.close(actual, initial, tolerance: 1) else {
                finished = true
                return nil
            }
            moving = true
        }
        let goal = CGPoint(x: (initial.minX + dx).rounded(), y: (initial.minY + dy).rounded())
        if goal == last { return nil }
        return goal
    }
    mutating func result(_ goal: CGPoint, success: Bool, retryable: Bool) {
        if success {
            last = goal
            failures = 0
        } else {
            failures += 1
            if !retryable || failures >= 3 { finished = true }
        }
    }
}
