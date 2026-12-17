import AppKit
import ApplicationServices
import OSLog

let report = Logger(subsystem: "com.yifo98.glider", category: "WindowDrag")

// Only cancellation crosses threads. A single queue owns all AX work, including its timer.
// Each tick samples the latest pointer so a slow application cannot build up stale drag events.
private final class Press {
    private let lock = NSLock()
    private var ended = false
    let point: CGPoint
    let time = ProcessInfo.processInfo.systemUptime
    init(_ point: CGPoint) { self.point = point }

    func cancel() {
        lock.lock()
        ended = true
        lock.unlock()
    }
    var held: Bool {
        lock.lock()
        let active = !ended
        lock.unlock()
        return active && CGEventSource.buttonState(.combinedSessionState, button: .left)
    }
}

private final class MouseSession {
    let queue = DispatchQueue(label: "com.yifo98.glider.move", qos: .userInteractive)
    private var timer: DispatchSourceTimer?
    private var press: Press?
    var onMove: ((String) -> Void)?

    func stop() {
        press?.cancel()
        press = nil
        queue.async { [weak self] in self?.stopTimer() }
    }

    private func stopTimer() {
        timer?.cancel()
        timer = nil
    }

    func begin(_ point: CGPoint) {
        stop()
        let token = Press(point)
        press = token
        queue.async { [weak self] in
            guard let self else { return }
            guard token.held, let surface = VisibleWindow.at(point), token.held else { return }
            let start = ProcessInfo.processInfo.systemUptime
            let first = CGEvent(source: nil)?.location ?? point
            guard let window = MovableWindow.locate(surface, point: point), token.held else { return }
            var gesture = Gesture(down: point, initial: surface.frame, started: token.time)
            _ = gesture.next(first, now: start, held: true, current: { nil })
            var announced = false
            var accepted = false
            let source = DispatchSource.makeTimerSource(queue: self.queue)
            self.timer = source
            source.schedule(deadline: .now(), repeating: .milliseconds(8), leeway: .milliseconds(1))
            source.setEventHandler { [weak self] in
                guard let self else { return }
                autoreleasepool {
                    guard token.held, let mouse = CGEvent(source: nil),
                          DragRules.plain(mouse.flags, clicks: 1) else {
                        self.stopTimer()
                        return
                    }
                    if accepted && !announced, let actual = window.current(),
                       DragRules.confirmedMotion(from: surface.frame, to: actual) {
                        announced = true
                        let label = window.label
                        report.notice("window movement verified")
                        DispatchQueue.main.async { [weak self] in self?.onMove?(label) }
                    }
                    let result = gesture.next(mouse.location, now: ProcessInfo.processInfo.systemUptime,
                                              held: true, current: window.current)
                    if gesture.finished { self.stopTimer(); return }
                    guard let goal = result else { return }
                    guard (window.caption || NSRunningApplication(processIdentifier: window.pid)?.isActive == true),
                          token.held else { self.stopTimer(); return }
                    let error = window.move(goal)
                    gesture.result(goal, success: error == .success, retryable: error == .cannotComplete)
                    if error == .success || error == .cannotComplete { accepted = true }
                    if gesture.finished {
                        report.error("position request stopped, AX code \(error.rawValue)")
                        self.stopTimer()
                    }
                }
            }
            source.resume()
        }
    }
}

final class DragController {
    private let session = MouseSession()
    private var checkButton: Timer?
    private var pressed = false
    private var lastDown: TimeInterval = 0
    private var lastPoint = CGPoint.zero
    var onMove: ((String) -> Void)? {
        didSet { session.onMove = onMove }
    }

    func start() {
        guard checkButton == nil else { return }
        pressed = CGEventSource.buttonState(.combinedSessionState, button: .left)
        let timer = Timer(timeInterval: 0.010, repeats: true) { [weak self] _ in self?.buttonChanged() }
        timer.tolerance = 0.001
        checkButton = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func buttonChanged() {
        let held = CGEventSource.buttonState(.combinedSessionState, button: .left)
        guard held != pressed else { return }
        pressed = held
        if !held {
            session.stop()
            return
        }
        guard let event = CGEvent(source: nil) else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let double = now - lastDown < NSEvent.doubleClickInterval &&
            hypot(lastPoint.x - event.location.x, lastPoint.y - event.location.y) < 4
        lastDown = now
        lastPoint = event.location
        if !double && DragRules.plain(event.flags, clicks: 1) {
            session.begin(event.location)
        }
    }

    func stop() {
        checkButton?.invalidate()
        checkButton = nil
        session.stop()
    }
}
