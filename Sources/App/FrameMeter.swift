import SwiftUI

/// Measures how smoothly the nodes of a group open, for `tools/frames.sh`. Runs only with `-measure` and the name of a group.
@MainActor
final class FrameMeter: NSObject {
    static var group: String? { UserDefaults.standard.string(forKey: "measure") }
    private var link: CADisplayLink?
    private var observer: CFRunLoopObserver?
    private var last = 0.0, woke = 0.0
    private var gaps: [Double] = [], work: [Double] = []

    private func start() {
        (last, woke, gaps, work) = (0, CACurrentMediaTime(), [], [])
        let link = CADisplayLink(target: self, selector: #selector(frame))
        link.add(to: .main, forMode: .common)
        self.link = link
        // From waking up to going back to sleep: how long the main thread was busy at a time.
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity([.afterWaiting, .beforeWaiting]).rawValue, true, .max) { [weak self] _, activity in
            MainActor.assumeIsolated {
                guard let self else { return }
                let now = CACurrentMediaTime()
                if activity == .afterWaiting { self.woke = now } else { self.work.append((now - self.woke) * 1000) }
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        self.observer = observer
    }
    @objc private func frame(_ link: CADisplayLink) {
        if last > 0 { gaps.append((link.timestamp - last) * 1000) }
        last = link.timestamp
    }
    private func stop(_ name: String) {
        link?.invalidate()
        if let observer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes) }
        func text(_ value: Double) -> String { String(format: "%.1f", value) }
        print("FRAMES \(name): \(gaps.count) frames, \(gaps.filter { $0 > 25 }.count) late, longest \(text(gaps.max() ?? 0)) ms; busy \(text(work.reduce(0, +))) ms, \(work.filter { $0 > 8 }.count) over 8 ms, longest \(text(work.max() ?? 0)) ms")
        fflush(stdout)
    }

    func run(_ name: String, seconds: Double = 0.8, _ action: () -> Void) async {
        start()
        action()
        try? await Task.sleep(for: .seconds(seconds))
        stop(name)
        try? await Task.sleep(for: .seconds(0.5))
    }
}
