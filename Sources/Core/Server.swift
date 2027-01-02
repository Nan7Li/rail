import Foundation

/// Where the core inside the VPN extension listens: this phone's loopback only.
struct Server: Codable, Equatable, Sendable {
    var port: Int
    var secret: String
    var host = "127.0.0.1"

    var url: URL? { URL(string: "http://\(host):\(port)") }

    /// The port after this one belongs to the core's own sessions. Other apps can reach the loopback too, so the port is random and every request needs the secret.
    static func random() -> Server {
        Server(port: .random(in: 20_000...59_999), secret: (0..<4).map { _ in String(UInt64.random(in: .min ... .max), radix: 36) }.joined())
    }
}

/// What the user set in the app. It wins over what a subscription says.
struct CoreSettings: Codable, Equatable, Sendable {
    static let lanPort = 7890
    struct DNS: Codable, Equatable, Sendable { var servers: [String]; var realIP = false }
    struct Tailscale: Codable, Equatable, Sendable {
        var hostname = "rail-iphone"
        var exitNode = ""
        var subnets: [String] = []
        // Optional, because older settings do not have them.
        var acceptRoutes: Bool?
        var authKey: String?
        var controlURL: String?
        /// What the servers of Tailscale are reached through: DIRECT or a group. Nil is the main group, unless there is a server of the user's own.
        var via: String?
    }
    /// Single switches that the engine adds to the configuration.
    struct Extra: Codable, Equatable, Sendable {
        var closeOnSwitch = false
        /// Reads the host name from connections that only have an address.
        var sniff = false
        var blockQUIC = false
        /// These get their real addresses in fake-IP mode.
        var realIP: [String] = []
        /// "name address" or "name other-name".
        var hosts: [String] = []
    }
    /// Where the lists for GEOIP, GEOSITE and IP-ASN come from. Nil is the core's own address.
    struct Lists: Codable, Equatable, Sendable {
        var geoip: String?, geosite: String?, asn: String?
        /// Days between automatic updates, 0 for none.
        var days = 0
    }
    var mode = RunMode.rule
    /// Nil follows the subscription.
    var ipv6: Bool?
    var allowLan = false
    // All of these are optional, because older settings do not have them.
    var port: Int?
    var logLevel: String?
    var unifiedDelay: Bool?
    var dns: DNS?
    var dnsOn: Bool?
    var tailscale: Tailscale?
    var tailscaleOn: Bool?
    var mitm: Mitm?
    var routes: Routes?
    var extra: Extra?
    /// Apps that know HTTP proxies get one beside the tunnel.
    var httpProxy: Bool?
    /// Names and addresses that the system does not send to the HTTP proxy.
    var proxyExceptions: [String]?
    var dropSTUN: Bool?
    var lists: Lists?
    /// Nil goes on with the next rule, like other Clash cores.
    var udpFallback: UDPFallback?
    /// What the TLS of every node looks like: a name of the core, or "none". Nil leaves it to each node.
    var fingerprint: String?

    enum UDPFallback: String, Codable, CaseIterable, Sendable { case reject, direct }
    /// The port that is open while something uses it.
    var localPort: Int { port ?? Self.lanPort }

    var usedDNS: DNS? { dnsOn == true ? dns.flatMap { $0.servers.isEmpty ? nil : $0 } : nil }
    var usedTailscale: Tailscale? { tailscaleOn == true ? tailscale ?? .init() : nil }

    /// For the engine's `keep`. A port of zero stays closed; apps on the phone use the tunnel, not a port.
    var keep: String {
        var value: [String: Any] = ["mode": mode.rawValue, "allow-lan": allowLan, "bind-address": "*", "mixed-port": allowLan || httpProxy == true ? localPort : 0]
        for key in ["port", "socks-port", "redir-port", "tproxy-port"] { value[key] = 0 }
        if let ipv6 { value["ipv6"] = ipv6 }
        if let logLevel { value["log-level"] = logLevel }
        if let unifiedDelay { value["unified-delay"] = unifiedDelay }
        // For the extension, which takes it out again. Null removes what a subscription wrote there.
        var rail: [String: Any] = [:]
        if httpProxy == true { rail["httpProxy"] = localPort }
        if httpProxy == true, let proxyExceptions, !proxyExceptions.isEmpty { rail["exceptions"] = proxyExceptions }
        if let lists {
            var own: [String: Any] = ["hours": lists.days * 24]
            for (key, url) in [("mmdb", lists.geoip), ("geosite", lists.geosite), ("asn", lists.asn)] { own[key] = url }
            rail["lists"] = own
        }
        if dropSTUN == true { rail["dropSTUN"] = true }
        if let udpFallback { rail["udpFallback"] = udpFallback.rawValue }
        value["rail"] = rail.isEmpty ? NSNull() : rail
        return String(decoding: try! JSONSerialization.data(withJSONObject: value), as: UTF8.self)
    }

    mutating func apply(_ change: ConfigChange) {
        switch change {
        case .mode(let mode): self.mode = mode
        case .allowLan(let on, _, _): allowLan = on
        case .ipv6(let on): ipv6 = on
        }
    }
}
