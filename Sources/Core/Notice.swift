import Foundation

/// Something that happened while nobody looked. The tunnel and the app both make them, and the app keeps them.
struct Notice: Codable, Equatable, Identifiable, Sendable {
    /// What has a switch of its own.
    enum Kind: String, Codable, CaseIterable, Sendable { case group, script, resource, network }
    enum Event: String, Codable, Sendable {
        /// A group that chooses by itself took another node, failover left a dead one, or a network scene chose one.
        case switched, failover, scene
        case script, updated, failed, network
        var kind: Kind { switch self { case .switched, .failover, .scene: .group; case .script: .script; case .updated, .failed: .resource; case .network: .network } }
    }
    /// The first four are named like the core does.
    enum Resource: String, Codable, Sendable {
        case nodes = "proxyProvider", rules = "ruleProvider", geo, module = "mitmModule", subscription
        var title: String { switch self { case .nodes: L("節點列表"); case .rules: L("規則集"); case .geo: L("地理資料庫"); case .module: L("模組"); case .subscription: L("訂閱") } }
    }

    var id = UUID().uuidString
    /// When it last happened, and when it first did. In seconds since 1970.
    var time: Double
    var first: Double
    var event: Event
    /// The group, the script's headline or the resource.
    var name = ""
    var from = ""
    /// The node, or the kind of network.
    var to = ""
    /// What a script said, or why something failed.
    var text = ""
    var resource: Resource?
    var count = 1
    /// Whether a notification was shown for it.
    var told = false
    var kind: Kind { event.kind }

    init(_ event: Event, name: String = "", from: String = "", to: String = "", text: String = "", resource: Resource? = nil, at time: Date = .now) {
        (self.time, first) = (time.timeIntervalSince1970, time.timeIntervalSince1970)
        self.event = event
        self.name = event == .script ? Self.clean(name, 80) : String(name.prefix(80))
        (self.from, self.to) = (String(from.prefix(80)), String(to.prefix(80)))
        self.text = Self.clean(text, 200)
        self.resource = resource
    }

    /// What a page shows; the words are found when it is shown, so they follow the language.
    var title: String { event == .network ? L("網絡已切換") : name }
    var detail: String {
        switch event {
        case .switched: return "\(from) → \(to)"
        case .failover: return L("\(from) 連不上，已換成 \(to)")
        case .scene: return L("換了網絡，改用 \(to)")
        case .script: return text
        case .updated: return L("\(resource?.title ?? "") 已更新")
        case .failed: return L("\(resource?.title ?? "") 更新失敗") + (text.isEmpty ? "" : "\n" + text)
        case .network: return to == "wifi" ? L("現在使用 Wi-Fi") : L("現在使用行動網絡")
        }
    }

    /// Takes out what nobody should find in a history: the paths of links, passwords and keys.
    static func clean(_ text: String, _ limit: Int) -> String {
        // A script can say anything, also a whole page.
        var text = String(text.prefix(4000))
        while let link = text.range(of: #"[A-Za-z][A-Za-z0-9+.-]*://[^\s"'<>，。、）)\]]*"#, options: .regularExpression) {
            let host = URLComponents(string: String(text[link]))?.host ?? ""
            text.replaceSubrange(link, with: host.contains(".") ? host : "•••")
        }
        for (pattern, new) in [
            (#"(?i)(?<![a-z])((?:set-)?cookie|authorization)(\s*[=:：]\s*)[^\n]+"#, "$1$2•••"),
            (#"(?i)(?<![a-z])(access[-_]?token|refresh[-_]?token|token|password|passwd|pwd|secret|api[-_]?key|key|session|sid|uuid)("?\s*[=:：]\s*)[^\s,;&，；]+"#, "$1$2•••"),
            (#"(?i)(bearer\s+)\S+"#, "$1•••"),
            (#"(?=[A-Za-z0-9+/_=-]*[0-9])(?=[A-Za-z0-9+/_=-]*[A-Za-z])[A-Za-z0-9+/_=-]{24,}"#, "•••"),
        ] { text = text.replacingOccurrences(of: pattern, with: new, options: .regularExpression) }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.count > limit ? text.prefix(limit - 1) + "…" : text
    }
}

/// What the tunnel answers.
struct NoticeReport: Codable, Equatable, Sendable {
    var entries: [Notice] = []
    /// The kinds that the running core tells about.
    var kinds: [Notice.Kind] = []
}

/// The history, and the decision what is worth an interruption.
struct NoticeBook: Codable, Equatable, Sendable {
    struct Alert: Equatable, Sendable { var id: String; var title: String; var text: String; var notices: [String] }
    /// Of each kind, so that a talkative script does not push out the rest.
    static let limit = 50
    /// Interruptions of one kind in a minute.
    static let most = 5

    /// The newest first.
    private(set) var entries: [Notice] = []
    private var alerts: [Notice.Kind: [Double]] = [:]
    private enum CodingKeys: CodingKey { case entries }

    /// For how long the same thing again only counts up.
    private static func window(_ event: Notice.Event) -> Double {
        switch event { case .switched, .failover, .scene: 1800; case .script, .updated: 600; case .failed: 6 * 3600; case .network: 60 }
    }
    private static func same(_ a: Notice, _ b: Notice) -> Bool {
        a.event == b.event && a.name == b.name && a.resource == b.resource && (a.event != .script || a.text == b.text)
    }

    /// Writes down what happened at once, and answers with the notifications to show for the kinds that are `on`.
    mutating func add(_ batch: [Notice], on: Set<Notice.Kind>) -> [Alert] {
        var fresh: [Notice] = []
        for new in batch {
            var entry = new
            // A clock that was set back starts a new entry.
            if let index = entries.firstIndex(where: { Self.same($0, new) && (0..<Self.window(new.event)).contains(new.time - $0.first) }) {
                entry = entries.remove(at: index)
                (entry.time, entry.from, entry.to, entry.text, entry.count) = (new.time, new.from, new.to, new.text, entry.count + 1)
            }
            entries.insert(entry, at: 0)
            if on.contains(entry.kind), !entry.told { fresh.append(entry) }
        }
        bound()
        var result: [Alert] = []
        for event in fresh.map(\.event).reduce(into: [Notice.Event](), { if !$0.contains($1) { $0.append($1) } }) {
            let group = fresh.filter { $0.event == event }, now = group[0].time
            // What a script says is never summed up.
            for part in event == .script ? group.map({ [$0] }) : [group] {
                let recent = alerts[event.kind, default: []].filter { (0..<60).contains(now - $0) }
                guard recent.count < Self.most else { break }
                alerts[event.kind] = recent + [now]
                let ids = part.map(\.id)
                result.append(part.count == 1 ? Alert(id: ids[0], title: part[0].title, text: part[0].detail, notices: ids)
                    : Alert(id: ids[0], title: Self.sum(event, part.count), text: part.map(\.name).joined(separator: "、"), notices: ids))
                tell(ids, true)
            }
        }
        return result
    }
    private static func sum(_ event: Notice.Event, _ count: Int) -> String {
        switch event { case .updated: L("\(count) 項資源已更新"); case .failed: L("\(count) 項資源更新失敗"); default: L("\(count) 個代理組換了節點") }
    }

    /// The system refused to show it.
    mutating func tell(_ ids: [String], _ told: Bool) { for index in entries.indices where ids.contains(entries[index].id) { entries[index].told = told } }

    /// Takes over what the tunnel has, except what was cleared here.
    mutating func merge(_ others: [Notice], after cleared: Double) {
        let new = others.filter { $0.time > cleared }, ids = Set(new.map(\.id))
        entries = (entries.filter { !ids.contains($0.id) } + new).sorted { $0.time > $1.time }
        bound()
    }
    mutating func clear() { entries = [] }

    private mutating func bound() {
        var counts: [Notice.Kind: Int] = [:]
        entries = entries.filter { counts[$0.kind, default: 0] += 1; return counts[$0.kind]! <= Self.limit }
    }
}
