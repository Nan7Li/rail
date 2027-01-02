import Foundation

/// What ip.net.coffee says about the address that a node shows to the internet.
struct ExitReport: Equatable, Sendable {
    enum Kind: Sendable { case home, mobile, center, unknown }
    /// How clean it is, in words; the limits are those of the site.
    enum Grade: Sendable { case spotless, clean, fair, risky, bad }
    var ip: String
    var kind = Kind.unknown
    /// 0 to 100, more is cleaner.
    var score: Int?
    var country: String?
    var city: String?
    var owner: String?
    var asn: Int?
    /// What else it is known for, for example VPN or Tor.
    var marks: [String] = []

    var grade: Grade? {
        score.map { switch $0 { case 95...: .spotless; case 80...: .clean; case 50...: .fair; case 25...: .risky; default: .bad } }
    }

    /// The core cuts long answers, and then they are no JSON any more. What is needed stands at the front, so each value is looked up by itself.
    init?(ip: String, answer: String) {
        func value(_ key: String) -> String? {
            guard let start = answer.range(of: "\"\(key)\"\\s*:\\s*", options: .regularExpression)?.upperBound else { return nil }
            let rest = answer[start...]
            if rest.first == "\"" {
                // Read as JSON, because names can hold escaped signs.
                guard let word = rest.range(of: #"^"(\\.|[^"\\])*""#, options: .regularExpression) else { return nil }
                return (try? JSONDecoder().decode([String].self, from: Data("[\(rest[word])]".utf8)))?.first.flatMap { $0.isEmpty ? nil : $0 }
            }
            guard let end = rest.firstIndex(where: { ",}".contains($0) }) else { return nil }
            let word = rest[..<end].trimmingCharacters(in: .whitespacesAndNewlines)
            return word == "null" ? nil : word
        }
        guard let score = value("trust_score").flatMap(Double.init) else { return nil }
        self.ip = ip
        self.score = Int(min(100, max(0, score)).rounded())
        let home = value("isResidential") ?? (value("is_datacenter") == "true" ? "false" : nil)
        if home == "false" { kind = .center }
        else if value("is_mobile") == "true" || value("asn_kind") == "mobile" { kind = .mobile }
        else if home == "true" { kind = .home }
        country = value("countryCode")?.uppercased()
        city = value("city")
        owner = value("asOrganization") ?? value("company_name")
        asn = value("asn").flatMap(Int.init)
        marks = [("is_vpn", "VPN"), ("is_proxy", "Proxy"), ("is_tor", "Tor")].filter { value($0.0) == "true" }.map(\.1)
    }
    init(ip: String) { self.ip = ip }

    private static let site = "https://ip.net.coffee"

    /// Both questions go through the node, so the site only sees the address it is asked about. Nil when the node carries nothing.
    static func look(_ api: any Controlling, _ node: String) async -> ExitReport? {
        var ip = (try? await api.fetch(site + "/cdn-cgi/trace", via: node))?.body.split(separator: "\n").first { $0.hasPrefix("ip=") }.map { String($0.dropFirst(3)) }
        if ip == nil { ip = (try? await api.fetch("https://api.ipify.org", via: node))?.body.trimmingCharacters(in: .whitespacesAndNewlines) }
        // Only an address may become a part of the next question.
        guard let ip, (3..<46).contains(ip.count), ip.allSatisfy({ $0.isHexDigit || $0 == "." || $0 == ":" }) else { return nil }
        let answer = try? await api.fetch(site + "/api/iprisk/" + ip, via: node)
        return answer.flatMap { ExitReport(ip: ip, answer: $0.body) } ?? ExitReport(ip: ip)
    }
}

/// One way out, and the groups that use it now.
struct ExitWay: Equatable, Identifiable, Sendable { var node: String; var groups: [String]; var id: String { node } }

extension ProxySnapshot {
    /// The nodes that traffic leaves through: only what the rules really lead to, the main one first and the direct way last. Groups with the same node share one line.
    func exits(mode: RunMode?, targets: [String], main: String?) -> [ExitWay] {
        if mode == .direct { return [ExitWay(node: "DIRECT", groups: [])] }
        var names = [main].compactMap { $0 }
        if mode != .global { names += targets.isEmpty ? visibleGroups(mode: mode).map(\.name) : targets }
        var ways: [ExitWay] = [], seen: Set<String> = []
        for name in names where seen.insert(name).inserted {
            guard let leaf = route(from: name).last, let node = nodes[leaf], leaf != "DIRECT", !node.isBuiltIn else { continue }
            let group = name == leaf ? [] : [name]
            if let index = ways.firstIndex(where: { $0.node == leaf }) { ways[index].groups += group } else { ways.append(.init(node: leaf, groups: group)) }
        }
        let direct = mode != .global || main.map { route(from: $0).last == "DIRECT" } == true
        return ways + (direct ? [ExitWay(node: "DIRECT", groups: [])] : [])
    }
}
