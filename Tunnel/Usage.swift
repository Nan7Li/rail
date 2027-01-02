import Foundation

/// Adds up what went through the core on each day. The app cannot do this, because it is closed most of the time.
actor Usage {
    private struct Sum: Codable {
        var up = 0, down = 0, direct = 0
        static func += (a: inout Sum, b: Sum) { a.up += b.up; a.down += b.down; a.direct += b.direct }
    }
    private struct Book: Codable { var days: [String: Sum] = [:]; var all = Sum(); var since = Date.now.timeIntervalSince1970 }

    private let client: CoreClient, file: URL
    private var book = Book(), loop: Task<Void, Never>?

    init(client: CoreClient, home: URL) { self.client = client; file = home.appending(path: "usage.json") }

    func start() async {
        if let data = try? Data(contentsOf: file), let old = try? JSONDecoder().decode(Book.self, from: data) { book = old }
        await collect() // the first one starts the recording
        loop = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(300)) } catch { return }
                await self?.collect()
            }
        }
    }
    func stop() async { loop?.cancel(); await collect() }

    private static func day(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private func collect() async {
        guard let batch = (try? await client.call("usage.take")) as? [String: Any], let id = batch["id"] as? Int, id != 0 else { return }
        for entry in batch["entries"] as? [[String: Any]] ?? [] {
            let up = entry["up"] as? Int ?? 0, down = entry["down"] as? Int ?? 0
            let sum = Sum(up: up, down: down, direct: entry["direct"] as? Bool == true ? up + down : 0)
            book.days[Self.day(Date(timeIntervalSince1970: Double(entry["slot"] as? Int ?? 0) / 1000)), default: Sum()] += sum
            book.all += sum
        }
        if book.days.count > 62 { for day in book.days.keys.sorted().dropLast(62) { book.days[day] = nil } }
        if let data = try? JSONEncoder().encode(book) { try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
        _ = try? await client.call("usage.ack", ["id": id])
    }

    func report() async -> [String: Any] {
        await collect()
        let today = Self.day(.now), month = today.prefix(8)
        func object(_ sum: Sum) -> [String: Any] { ["up": sum.up, "down": sum.down, "direct": sum.direct] }
        let inMonth = book.days.filter { $0.key.hasPrefix(month) }.values.reduce(into: Sum()) { $0 += $1 }
        return ["today": object(book.days[today] ?? Sum()), "month": object(inMonth), "all": object(book.all), "since": Int(book.since)]
    }
}
