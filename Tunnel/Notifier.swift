import Foundation

/// Hears from the core and the phone what happened, writes it down, and shows it when the user wants to know.
actor Notifier {
    /// Returns false when the system does not let the app show notifications.
    typealias Post = @Sendable (NoticeBook.Alert) async -> Bool
    struct Options: Codable { var on: Set<Notice.Kind> = []; var language: String? }
    /// Seconds. `settle`: how long a change has to stay. `load`: how long a new configuration is given to find its nodes and lists.
    struct Pace { var settle = 5.0, load = 45.0 }

    private enum Signal: Sendable { case route, lost, notice(Notice), resource(Notice.Resource, name: String, phase: String, error: String) }
    private struct Choice: Equatable { var now: String, fixed: String }

    private let client: CoreClient, home: URL, post: Post, pace: Pace
    private let signals: AsyncStream<Signal>, tell: AsyncStream<Signal>.Continuation
    private var options = Options(), book = NoticeBook(), kinds: Set<Notice.Kind> = [.network]
    private var listening: Task<Void, Never>?, saving: Task<Void, Never>?

    private var round = 0, look: Task<Void, Never>?, choices: [String: Choice] = [:]
    private var loading = Date.distantPast, loaded: Set<String> = [], failing: Set<String> = []
    private var batch: [Notice] = [], sending: Task<Void, Never>?
    private var network = "", change: Task<Void, Never>?

    init(client: CoreClient, home: URL, pace: Pace = Pace(), post: @escaping Post) {
        (self.client, self.home, self.pace, self.post) = (client, home, pace, post)
        // Bounded, because the core can be faster than this.
        let (signals, tell) = AsyncStream.makeStream(of: Signal.self, bufferingPolicy: .bufferingNewest(128))
        (self.signals, self.tell) = (signals, tell)
        client.event = { data in for case let item as [String: Any] in data as? [Any] ?? [data] { if let signal = Self.read(item) { tell.yield(signal) } } }
        client.lost = { tell.yield(.lost) }
    }

    /// Cuts long texts here already, before they wait.
    private static func read(_ item: [String: Any]) -> Signal? {
        func text(_ key: String) -> String { item[key] as? String ?? "" }
        if item["epoch"] != nil { return .route }
        switch item["type"] as? String {
        case "resourceUpdate":
            guard let kind = Notice.Resource(rawValue: text("kind")) else { return nil }
            return .resource(kind, name: text("name"), phase: text("phase"), error: String(text("error").prefix(1000)))
        case "scriptNotification":
            let title = text("title"), rest = [text("subtitle"), text("body")].filter { !$0.isEmpty }.map { String($0.prefix(2000)) }
            return .notice(Notice(.script, name: title.isEmpty ? text("script") : title, text: rest.joined(separator: "\n")))
        default: return nil
        }
    }

    private var file: URL { home.appendingPathComponent("notices.json") }
    private var settings: URL { home.appendingPathComponent("notice-options.json") }

    /// Before the core gets its first configuration, so that nothing is missed.
    func start() async {
        if let data = try? Data(contentsOf: file), let old = try? JSONDecoder().decode(NoticeBook.self, from: data) { book = old }
        if let data = try? Data(contentsOf: settings), let old = try? JSONDecoder().decode(Options.self, from: data) { options = old }
        useLanguage()
        listening = Task { [weak self, signals] in for await signal in signals { await self?.take(signal) } }
        await listen()
        // It sends one stamp for many changes, and costs the core nothing between them.
        if (try? await client.call("route.watch")) != nil { kinds.insert(.group) }
    }
    private func listen() async { if (try? await client.call("events.watch")) != nil { kinds.formUnion([.script, .resource]) } }

    func stop() { for task in [listening, look, sending, change, saving] { task?.cancel() }; write() }

    // MARK: What the app asks

    func set(_ next: Options) throws {
        try JSONEncoder().encode(next).write(to: settings, options: Self.protection)
        options = next
        useLanguage()
    }
    func report() -> NoticeReport { NoticeReport(entries: book.entries, kinds: Notice.Kind.allCases.filter(kinds.contains)) }
    func clear() { book.clear(); write() }
    /// The app can have a language of its own, which the system does not tell its extensions.
    private func useLanguage() { texts = options.language.flatMap { Bundle.main.path(forResource: $0, ofType: "lproj") }.flatMap(Bundle.init(path:)) ?? .main }

    // MARK: What happens

    private func take(_ signal: Signal) async {
        switch signal {
        case .route: lookSoon(pace.settle)
        // The core stops telling when it could not get rid of its news.
        case .lost: await listen()
        case .notice(let notice): await record([notice])
        case .resource(let kind, let name, let phase, let error): resource(kind, name, phase, error)
        }
    }

    func record(_ notices: [Notice]) async {
        for alert in book.add(notices, on: options.on) where await !post(alert) { book.tell(alert.notices, false) }
        guard saving == nil else { return }
        saving = Task { do { try await Task.sleep(for: .seconds(2)) } catch { return }; saving = nil; write() }
    }
    #if os(Linux)
    private static let protection: Data.WritingOptions = .atomic
    #else
    private static let protection: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
    #endif
    private func write() { if let data = try? JSONEncoder().encode(book) { try? data.write(to: file, options: Self.protection) } }

    /// A new configuration begins: what its groups choose first and its lists load first is no news.
    func applying() {
        round += 1
        (choices, loaded, loading) = ([:], [], Date().addingTimeInterval(pace.load))
        look?.cancel(); look = nil
        lookSoon(pace.load)
    }

    private func lookSoon(_ wait: Double) {
        guard look == nil else { return }
        look = Task { do { try await Task.sleep(for: .seconds(wait)) } catch { return }; look = nil; await lookAtGroups() }
    }

    /// Only the groups that choose by themselves. The user knows what they chose.
    private func lookAtGroups() async {
        let began = round
        guard let answer = try? await client.call("proxy.groups", ["limit": 1]) as? [String: Any], began == round else { return }
        var now: [String: Choice] = [:]
        for group in answer["groups"] as? [[String: Any]] ?? [] {
            guard let name = group["name"] as? String, let node = group["now"] as? String, !node.isEmpty, group["hidden"] as? Bool != true, group["type"] as? String != "Selector" else { continue }
            now[name] = Choice(now: node, fixed: group["fixed"] as? String ?? "")
        }
        let changed = now.compactMap { name, new -> Notice? in
            // A node that was pinned or let go by hand is the user's choice too.
            guard let old = choices[name], old.now != new.now, old.fixed == new.fixed || (!old.fixed.isEmpty && new.fixed.isEmpty && old.now != old.fixed) else { return nil }
            return Notice(.switched, name: name, from: old.now, to: new.now)
        }
        choices = now
        if !changed.isEmpty { await record(changed.sorted { $0.name < $1.name }) }
    }

    private func resource(_ kind: Notice.Resource, _ name: String, _ phase: String, _ error: String) {
        let key = kind.rawValue + "/" + name
        switch phase {
        case "updated":
            let first = Date() < loading && loaded.insert(key).inserted
            if failing.remove(key) == nil, first { return }
            send(Notice(.updated, name: name, resource: kind))
        case "unchanged": failing.remove(key); loaded.insert(key)
        case "failed":
            // Dropped for a newer configuration.
            guard error != "superseded" else { return }
            loaded.insert(key)
            // The core tries again and again; once is enough until it works.
            if failing.insert(key).inserted { send(Notice(.failed, name: name, text: error, resource: kind)) }
        default: break
        }
    }
    /// Lists are often updated together.
    private func send(_ notice: Notice) {
        batch.append(notice)
        guard sending == nil else { return }
        sending = Task {
            do { try await Task.sleep(for: .seconds(pace.settle)) } catch { return }
            let all = batch
            (batch, sending) = ([], nil)
            await record(all)
        }
    }

    /// `kind`: wifi or cellular.
    func networkIs(_ kind: String) {
        guard !kind.isEmpty else { return }
        change?.cancel()
        if network.isEmpty { network = kind } // the start of the tunnel is not a change
        guard kind != network else { return }
        change = Task {
            do { try await Task.sleep(for: .seconds(pace.settle)) } catch { return }
            network = kind
            await record([Notice(.network, to: kind)])
        }
    }
}
