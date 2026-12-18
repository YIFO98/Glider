import CoreGraphics
import Foundation

var passed = 0
func expect(_ value: Bool, _ message: String) {
    guard value else { fatalError(message) }
    passed += 1
}

let frame = CGRect(x: -1200, y: -340, width: 1024, height: 768)
func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: frame.minX + x, y: frame.minY + y) }

// Open-source build ships with zero hardcoded applications.
expect(Target.builtins.isEmpty, "zero hardcoded builtins")

final class MemoryDefaults: UserDefaults {
    private var items = [String: Any]()
    override func dictionary(forKey defaultName: String) -> [String: Any]? { items[defaultName] as? [String: Any] }
    override func set(_ value: Any?, forKey defaultName: String) { items[defaultName] = value }
}
let prefs = MemoryDefaults()

for bad in ["", "com.yifo98.glider", "*", "org.example.*", "_bad.leading"] {
    expect(!Target.setExtra(bad, name: "Invalid", in: prefs), "reject self or invalid bundle id \(bad)")
}
expect(Target.extras(in: prefs).isEmpty, "empty by default")

// Opt-in targets exercise app-specific titlebar and Chrome Live Captions heuristics.
let chrome = Target.runtime("com.google.Chrome", name: "Google Chrome")!
let chromeBeta = Target.runtime("com.google.Chrome.beta", name: "Google Chrome Beta")!
let vscode = Target.runtime("com.microsoft.VSCode", name: "VS Code")!
let spotify = Target.runtime("com.spotify.client", name: "Spotify")!
let editor = Target.runtime("org.example.Editor", name: "Editor")!
let webAppID = "com.google.Chrome.app." + String(repeating: "a", count: 32)
let webAppBetaID = "com.google.Chrome.beta.app." + String(repeating: "b", count: 32)
let webApp = Target.runtime(webAppID, name: "Example · Chrome")!
let webAppBeta = Target.runtime(webAppBetaID, name: "Example · Chrome Beta")!

for target in [chrome, vscode, spotify, editor, webApp, webAppBeta] {
    expect(target.includes(p(250, 18), in: frame), "empty title \(target.rawValue)")
    expect(!target.includes(p(35, 18), in: frame), "traffic lights \(target.rawValue)")
    expect(!target.includes(p(250, 4), in: frame), "top edge \(target.rawValue)")
    expect(!target.includes(p(1018, 15), in: frame), "right edge \(target.rawValue)")
    expect(!target.includes(p(320, 60), in: frame), "content \(target.rawValue)")
    expect(!target.includes(p(300, -7), in: frame), "outside \(target.rawValue)")
    expect(!target.includes(p(150, 15), in: CGRect(origin: frame.origin, size: CGSize(width: 220, height: 300))), "panel")
}
expect(!vscode.includes(p(512, 18), in: frame), "VS Code search bar guard")
expect(!spotify.includes(p(512, 18), in: frame), "Spotify search bar guard")
expect(editor.includes(p(280, 35), in: frame), "generic Electron title bar")
expect(!editor.includes(p(280, 42), in: frame), "below generic title bar")

for role in ["AXTextField", "AXButton", "AXTab", "AXCheckBox", "AXSplitter", "AXTextArea", "AXRadioButton", "AXLink", "AXSlider", "AXSheet"] {
    expect(DragRules.interactive(role: role, subrole: nil), role)
}
expect(DragRules.interactive(role: "AXGroup", subrole: "AXTabButton"), "tab button")
expect(!DragRules.interactive(role: "AXGroup", subrole: nil), "plain group")
expect(!DragRules.plain([], clicks: 2), "double click")
for flag: CGEventFlags in [.maskAlternate, .maskControl, .maskShift, .maskCommand] {
    expect(!DragRules.plain(flag, clicks: 1), "modifier")
}
expect(DragRules.plain(.maskAlphaShift, clicks: 1), "caps lock")

// Chrome Live Captions overlay heuristics.
let bubble = CGRect(x: 1003, y: 636, width: 548, height: 108)
let header = CGPoint(x: 1270, y: 647)
expect(chrome.includesCaption(header, in: bubble), "caption title")
expect(chrome.includesCaption(CGPoint(x: 1270, y: 678), in: bubble), "caption text")
expect(!chrome.includes(header, in: bubble), "do not treat caption as ordinary title")
for other in [vscode, spotify, editor, webApp, chromeBeta] {
    expect(!other.includesCaption(header, in: bubble), "caption exclusive to Chrome")
}
for point in [CGPoint(x: 1050, y: 654), CGPoint(x: 1511, y: 653), CGPoint(x: 1270, y: 731), CGPoint(x: 1006, y: 672), CGPoint(x: 1300, y: 638)] {
    expect(!chrome.includesCaption(point, in: bubble), "caption controls and edges")
}
expect(!chrome.includesCaption(p(250, 18), in: frame), "exclude browser sheet")
expect(!chrome.includes(p(116, 20), in: frame), "tab search")
expect(chrome.includes(p(820, 29), in: frame), "tab bar blank")
expect(!chrome.includes(p(820, 48), in: frame), "address bar")

// Extra opt-in, auto-discovery, and exclusion lifecycle.
expect(Target.setExtra("org.example.Editor", name: "Editor", in: prefs), "add")
expect(Target.setExtra("org.example.Editor", name: "Editor", in: prefs), "repeat")
expect(Target.extras(in: prefs).count == 1, "deduplicate")
expect(Target.setExtra("org.example.Editor", name: nil, in: prefs), "remove")
expect(Target.extras(in: prefs).isEmpty, "removed")

expect(Target.cleanDisplayName("Example.app") == "Example", "strip .app suffix")
expect(Target.validExtra("com.example.App_With_Underscore"), "underscore bundle id")

let discoveredSample = [
    "com.example.Alpha": "Alpha.app",
    "com.example.Beta": "Beta",
    "com.yifo98.glider": "Self"
]
let merged = Target.managedExtras(in: prefs, discovered: discoveredSample)
expect(merged.count == 2, "only valid non-self discovered entries")
expect(merged.contains(where: { $0.rawValue == "com.example.Alpha" && $0.label == "Alpha" }), "alpha discovered")

Target.removeOrExclude("com.example.Alpha", name: "Alpha", keepExcluded: true, in: prefs)
expect(Target.isExcluded("com.example.Alpha", in: prefs), "excluded persists")
let afterExclude = Target.managedExtras(in: prefs, discovered: discoveredSample)
expect(afterExclude.count == 1 && afterExclude.first?.rawValue == "com.example.Beta", "excluded hidden from discovered")
expect(Target.excluded(in: prefs).count == 1, "excluded listed for restore")

expect(Target.setExtra("com.example.Alpha", name: "Alpha", in: prefs), "re-adding lifts exclusion")
expect(!Target.isExcluded("com.example.Alpha", in: prefs), "exclusion lifted on add")
Target.removeOrExclude("com.example.Alpha", name: "Alpha", keepExcluded: false, in: prefs)
expect(!Target.isExcluded("com.example.Alpha", in: prefs), "plain remove does not exclude")

Target.updateDiscovered(discoveredSample)
expect(Target.discoveredSnapshot().count == 2, "runtime discovered store filters invalid")
Target.updateDiscovered([:])
expect(Target.discoveredSnapshot().isEmpty, "runtime discovered store clears")

// Web app detection & guards.
expect(Target.webAppSource(webAppID) == "Chrome", "stable web app")
expect(Target.webAppSource(webAppBetaID) == "Chrome Beta", "beta web app")
expect(chrome.isChromeBrowser && !chrome.isWebApp, "Chrome is a browser")
expect(chromeBeta.isChromeBrowser && !chromeBeta.isWebApp, "Chrome Beta is a browser")
for web in [webApp, webAppBeta] {
    expect(web.isWebApp && !web.isChromeBrowser, "web app title bar independent of browser tabs")
    expect(web.includes(p(140, 18), in: frame), "web app title")
    expect(web.includes(p(512, 19), in: frame), "web app middle")
    expect(web.includes(p(870, 34), in: frame), "web app title near bottom")
    expect(!web.includes(p(512, 35), in: frame), "web app loading strip")
    expect(!web.includes(p(87, 18), in: frame), "web app controls")
    expect(!web.includes(p(952, 18), in: frame), "web app extensions")
}

// Surface routing & gesture state machine.
let cover = CGRect(x: 2560, y: 0, width: 2560, height: 1440)
let appWin = CGRect(x: 2803, y: 179, width: 1931, height: 1041)
let hit = CGPoint(x: 3750, y: 197)
for overlay: Target? in [editor, chrome, nil] {
    expect(SurfaceRoute.classify(layer: 3, target: overlay, frame: cover, point: hit) == .skip, "passive overlay")
}
expect(SurfaceRoute.classify(layer: 0, target: editor, frame: appWin, point: hit) == .title, "secondary display title")
expect(SurfaceRoute.classify(layer: 3, target: chrome, frame: bubble, point: header) == .caption, "actual caption")
expect(SurfaceRoute.classify(layer: 3, target: chrome, frame: bubble, point: CGPoint(x: 1511, y: 653)) == .skip, "caption controls")
expect(SurfaceRoute.classify(layer: 0, target: nil, frame: cover, point: hit) == .stop, "unselected normal window blocks underlying")
expect(SurfaceRoute.classify(layer: 0, target: editor, frame: cover, point: hit) == .stop, "body blocks underlying")
expect(SurfaceRoute.classify(layer: 20, target: nil, frame: cover, point: hit) == .skip, "Dock overlay")
expect(!DragRules.confirmedMotion(from: cover, to: cover), "no motion")
expect(DragRules.confirmedMotion(from: appWin, to: appWin.offsetBy(dx: -16, dy: 0)), "confirmed horizontal drag")

let start = p(200, 20)
func sample() -> Gesture { Gesture(down: start, initial: frame, started: 0) }
var test = sample()
for (t, offset) in [(0.001, 0.0), (0.005, 3.0), (0.01, 4.0), (0.04, 15.0)] {
    expect(test.next(p(200 + offset, 20), now: t, held: true, current: { fatalError("early query") }) == nil, "grace")
}
let first = test.next(p(231, 40), now: 0.05, held: true, current: { frame })
expect(first == p(31, 20), "position")
test.result(first!, success: true, retryable: false)
expect(test.next(p(231, 40), now: 0.06, held: true, current: { nil }) == nil, "deduplicate")
expect(test.next(start, now: 0.08, held: true, current: { nil }) == frame.origin, "return to start")
expect(test.next(p(255, 80), now: 0.09, held: false, current: { nil }) == nil && test.finished, "release")

var retry = sample()
_ = retry.next(p(210, 20), now: 0, held: true, current: { frame })
for i in 1...3 {
    let goal = retry.next(p(240, 20), now: 0.05 * Double(i), held: true, current: { frame })
    expect(goal == p(40, 0), "retry")
    retry.result(goal!, success: false, retryable: true)
    expect(retry.finished == (i == 3), "bounded retries")
}
var stale = sample()
expect(stale.next(p(250, 20), now: 95, held: true, current: { frame }) == nil && stale.finished, "watchdog")

// Access prompt detection & Settings fallback policy.
let dialogFrame = CGRect(x: 400, y: 200, width: 420, height: 190)
expect(AccessPromptPolicy.isPromptWindow(bundleID: "com.apple.accessibility.universalAccessAuthWarn", alpha: 1.0, bounds: dialogFrame), "detect universalAccessAuthWarn prompt")
expect(AccessPromptPolicy.isPromptWindow(bundleID: "com.apple.UserNotificationCenter", alpha: 1.0, bounds: dialogFrame), "detect UserNotificationCenter prompt")
expect(!AccessPromptPolicy.isPromptWindow(bundleID: "com.apple.notificationcenterui", alpha: 1.0, bounds: dialogFrame), "ignore unrelated Notification Center banners")
expect(!AccessPromptPolicy.isPromptWindow(bundleID: "com.apple.accessibility.universalAccessAuthWarn", alpha: 0.0, bounds: dialogFrame), "ignore invisible prompt window")
expect(!AccessPromptPolicy.isPromptWindow(bundleID: "com.apple.accessibility.universalAccessAuthWarn", alpha: 1.0, bounds: CGRect(x: 0, y: 0, width: 20, height: 20)), "ignore tiny helper window")
expect(!AccessPromptPolicy.isPromptWindow(bundleID: nil, alpha: 1.0, bounds: dialogFrame), "ignore nil bundle id")
expect(AccessPromptPolicy.shouldOpenPrivacySettings(remainingMissingCount: 1, promptVisible: false), "open settings when macOS suppresses prompt")
expect(!AccessPromptPolicy.shouldOpenPrivacySettings(remainingMissingCount: 1, promptVisible: true), "do not cover visible native system prompt")
expect(!AccessPromptPolicy.shouldOpenPrivacySettings(remainingMissingCount: 0, promptVisible: false), "do not open settings when already authorized")
expect(AccessPromptPolicy.usesSystemSettingsAddFlow(supportsPerTargetAccess: true, isTrustedAny: true, trustedForAllApplications: false), "macOS 27.3+ enrolled per-app mode uses one-step System Settings add flow")
expect(!AccessPromptPolicy.usesSystemSettingsAddFlow(supportsPerTargetAccess: true, isTrustedAny: false, trustedForAllApplications: false), "macOS 27.3+ initial setup keeps in-app picker menu")
expect(!AccessPromptPolicy.usesSystemSettingsAddFlow(supportsPerTargetAccess: true, isTrustedAny: true, trustedForAllApplications: true), "global trust mode keeps in-app picker menu")
expect(!AccessPromptPolicy.usesSystemSettingsAddFlow(supportsPerTargetAccess: false, isTrustedAny: true, trustedForAllApplications: false), "older macOS keeps in-app picker menu")

print("PASS \(passed) checks")
