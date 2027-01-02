import Foundation
import Observation

/// The history that the app keeps, so that it can be read while the VPN is off.
@MainActor
@Observable
final class NoticeLog {
    private struct Saved: Codable { var book = NoticeBook(); var cleared = 0.0 }
    private var saved = Saved()
    private let folder: URL?

    /// Without a folder nothing is kept.
    init(folder: URL?) {
        self.folder = folder
        guard let folder else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        var target = folder; try? target.setResourceValues(values)
        if let data = try? Data(contentsOf: folder.appending(path: "notices.json")), let old = try? JSONDecoder().decode(Saved.self, from: data) { saved = old }
    }

    var entries: [Notice] { saved.book.entries }

    func merge(_ others: [Notice]) { change { $0.book.merge(others, after: $0.cleared) } }
    func add(_ notice: Notice, on: Set<Notice.Kind>) -> [NoticeBook.Alert] {
        var alerts: [NoticeBook.Alert] = []
        change { alerts = $0.book.add([notice], on: on) }
        return alerts
    }
    /// The tunnel may still have them, so the time is kept too.
    func clear() { change { $0.book.clear(); $0.cleared = Date.now.timeIntervalSince1970 } }

    private func change(_ action: (inout Saved) -> Void) {
        var next = saved
        action(&next)
        guard next.book.entries != saved.book.entries || next.cleared != saved.cleared else { return }
        saved = next
        guard let folder, let data = try? JSONEncoder().encode(next) else { return }
        #if os(iOS)
        try? data.write(to: folder.appending(path: "notices.json"), options: [.atomic, .completeFileProtection])
        #else
        try? data.write(to: folder.appending(path: "notices.json"), options: .atomic)
        #endif
    }
}
