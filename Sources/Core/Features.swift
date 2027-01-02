import Foundation

/// A list of sites with its own exit, for every profile.
struct RuleSet: Codable, Equatable, Identifiable, Sendable {
    enum Behavior: String, Codable, CaseIterable, Sendable { case domain, ipcidr, classical }
    var id: String
    var name: String
    var behavior = Behavior.domain
    var format = "mrs"
    var url: String?
    /// One rule per line, for a set without an address.
    var payload: String?
    var target = "DIRECT"
    var on = true

    /// The catalogue of the desktop app, from MetaCubeX/meta-rules-dat.
    static let catalog: [RuleSet] = {
        let base = "https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/meta/geo/"
        func site(_ id: String, _ name: String, _ file: String, _ target: String = "") -> RuleSet { RuleSet(id: id, name: name, url: base + "geosite/\(file).mrs", target: target) }
        return [
            RuleSet(id: "private", name: L("私有網絡"), behavior: .classical, format: "yaml", payload: """
            DOMAIN,localhost
            DOMAIN-SUFFIX,local
            DOMAIN-SUFFIX,localhost
            DOMAIN-SUFFIX,lan
            IP-CIDR,127.0.0.0/8,no-resolve
            IP-CIDR,10.0.0.0/8,no-resolve
            IP-CIDR,172.16.0.0/12,no-resolve
            IP-CIDR,192.168.0.0/16,no-resolve
            IP-CIDR,169.254.0.0/16,no-resolve
            IP-CIDR6,::1/128,no-resolve
            IP-CIDR6,fc00::/7,no-resolve
            IP-CIDR6,fe80::/10,no-resolve
            """),
            site("cn-domain", L("中國大陸網站"), "cn", "DIRECT"),
            RuleSet(id: "cn-ip", name: L("中國大陸 IP"), behavior: .ipcidr, url: base + "geoip/cn.mrs"),
            site("openai", "OpenAI", "openai"), site("anthropic", "Anthropic", "anthropic"), site("github", "GitHub", "github"),
            site("google", "Google", "google"), site("telegram", "Telegram", "telegram"), site("netflix", "Netflix", "netflix"),
            site("ads", L("廣告"), "category-ads-all", "REJECT"),
        ]
    }()
}

/// What the extension counted, also while the app was closed.
struct Usage: Codable, Equatable, Sendable {
    struct Sum: Codable, Equatable, Sendable {
        var up: Int; var down: Int
        /// The part of both that did not go through a node.
        var direct: Int
        var total: Int { up + down }
    }
    var today: Sum; var month: Sum; var all: Sum
    /// Unix seconds.
    var since: Int
}

struct Fetched: Decodable, Sendable { var status: Int; var ms: Int; var body: String }

/// What the extension does by itself while the app is closed.
struct Automation: Codable, Equatable, Sendable {
    struct Failover: Codable, Equatable, Sendable {
        var on = false
        /// Empty follows the group that the last rule uses.
        var group = ""
        var threshold = 2
        var cooldown = 300
        var interval = 60
    }
    struct Scene: Codable, Equatable, Identifiable, Sendable {
        enum Network: String, Codable, CaseIterable, Sendable { case wifi, cellular }
        var network: Network
        var mode = ""
        var group = ""
        var node = ""
        var id: Network { network }
        var isEmpty: Bool { mode.isEmpty && (group.isEmpty || node.isEmpty) }
    }
    var failover = Failover()
    var scenes: [Scene] = []
}

struct AutomationStatus: Decodable, Equatable, Sendable {
    struct Event: Decodable, Equatable, Identifiable, Sendable {
        var id: String
        var time: Int
        var group: String
        var previous: String
        var selected: String
        var failures: Int
        var reverted: Bool
    }
    var events: [Event]
    var failures: Int
    var network: String
    var sceneProblem: String
}

struct TailscaleStatus: Decodable, Equatable, Sendable {
    struct Login: Decodable, Equatable, Sendable { var state: String; var url: String?; var error: String? }
    struct Device: Decodable, Equatable, Identifiable, Sendable { var id: String; var name: String; var addrs: [String]; var online: Bool; var exitOption: Bool
        var os: String?
        /// Unix milliseconds, zero when unknown.
        var lastSeen: Int?
        var routes: [String]?
    }
    var state: String
    var login: Login
    var error: String?
    var own: Device?
    var peers: [Device]
    /// The name of the whole network, and the `id` of the exit node in use.
    var name: String?
    var exitNode: String?
}

struct TailscalePing: Decodable, Equatable, Sendable {
    var latencyUs: Int
    /// "direct" or "relay".
    var path: String
    var via: String
}
