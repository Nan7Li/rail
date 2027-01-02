import Foundation
import os

/// What the extension does with the core: configuration, tunnel, and what the app asks for.
actor CoreHost {
    static let addresses = (v4: "172.19.0.1", v6: "fdfe:dcba:9876::1", dns: "172.19.0.2", mtu: 4064)
    let client = CoreClient()
    let automation: Automation
    let notifier: Notifier
    private let usage: Usage
    private let log = SystemLog()
    private let home: URL, port: Int, secret: String
    private var loaded = false, capturing = false
    /// Gives the system the port of the HTTP proxy, or 0 for none.
    private let setProxy: @Sendable (Int, [String]) async throws -> Void
    private var proxied = 0, exceptions: [String] = []
    private var gate: Gate?
    private var saved: URL { home.appending(path: "config.json") }
    private var running: URL { home.appending(path: "running.json") }

    /// The Clash interface listens on `port`, the core's own sessions on the one after it.
    init(home: URL, port: Int, secret: String, pace: Notifier.Pace = .init(), post: @escaping Notifier.Post = { _ in false }, setProxy: @escaping @Sendable (Int, [String]) async throws -> Void = { _, _ in }) {
        (self.setProxy, self.home, self.port, self.secret) = (setProxy, home, port, secret)
        let notifier = Notifier(client: client, home: home, pace: pace, post: post)
        self.notifier = notifier
        automation = Automation(client: client, home: home) { notice in Task { await notifier.record([notice]) } }
        usage = Usage(client: client, home: home)
    }

    /// `fresh`: the app sends the configuration in a moment. Until then nothing may leave the phone unproxied.
    /// `answered`: DNS servers that the core answers for, beside its own address.
    func start(fresh: Bool, dns: [String], tunnel: Int32?, workers: UInt32 = 0, answered: [String] = [], refuseV6: Bool = false) async throws {
        if !fresh, !FileManager.default.fileExists(atPath: saved.path) { throw CoreSession.Failure(message: "no configuration yet, open the app first") }
        var options = ConcordIosOptions()
        options.worker_threads = workers
        guard concord_start(&options) == 0 else { throw CoreSession.Failure(message: "the core did not start") }
        try await client.call("core.hello", CoreClient.hello)
        try await client.call("core.init", ["home": home.path])
        await notifier.start()
        if !dns.isEmpty { try await client.call("network.update", ["dnsServers": dns]) }
        if fresh { try await client.call("config.apply", ["source": ["fallback": ["reason": "waiting for the app", "host": host]]]) }
        else { try await apply(Data(contentsOf: saved)) }
        try await client.call("engine.start")
        if let tunnel {
            let own = Self.addresses
            try await client.call("tun.start", ["source": ["kind": "inherited", "handle": concord_adopt_fd(tunnel)], "mtu": own.mtu,
                                                "address": [own.v4 + "/30", own.v6 + "/126"], "dns": [own.dns] + answered, "refuseIpv6": refuseV6])
        }
        if !fresh { await follow(try Data(contentsOf: saved)) }
        let gate = try Gate(port: port + 1, secret: secret) { [weak self] method, params in
            guard let self else { throw CoreSession.Failure(message: "stopped") }
            return try await answer(method, params)
        }
        try await gate.open()
        self.gate = gate
        await automation.start()
        await usage.start()
    }

    func stop() async {
        await automation.stop()
        await notifier.stop()
        await usage.stop()
        gate?.close()
        _ = try? await client.call("tun.stop")
        _ = try? await client.call("engine.stop")
    }

    func sleep() async { _ = try? await client.call("network.closeIdle") }

    func networkChanged(interface: String?, dns: [String]) async {
        var change: [String: Any] = ["interfaceChanged": true, "dnsServers": dns]
        change["defaultInterface"] = interface
        _ = try? await client.call("network.update", change)
    }

    private var host: [String: Any] { ["externalController": "127.0.0.1:\(port)", "secret": secret] }

    private func answer(_ method: String, _ params: [String: Any]) async throws -> Any {
        switch method {
        case "rail.state": return ["loaded": loaded, "capturing": capturing, "logging": await log.isOn, "httpProxy": proxied]
        case "rail.capture":
            let on = params["on"] as? Bool ?? false
            try await client.call("config.patch", ["options": ["mitmCapture": on]])
            capturing = on
            return [:] as [String: Any]
        case "rail.log":
            try await log.set(params["on"] as? Bool ?? false)
            return [:] as [String: Any]
        case "rail.certificate":
            func pem(_ answer: Any) -> String? { ((answer as? [String: Any])?["certificate"] as? [String: Any])?["pem"] as? String }
            var text = pem(try await client.call("mitm.certificate"))
            if text == nil { text = pem(try await client.call("mitm.generateCertificate")) }
            guard let der = text.flatMap({ Data(base64Encoded: $0.split(whereSeparator: \.isNewline).filter { !$0.hasPrefix("-") }.joined()) }) else { throw CoreSession.Failure(message: "no certificate") }
            gate?.certificate = der
            return ["path": Gate.certificatePath]
        case "rail.load", "rail.save":
            guard let text = params["config"] as? String else { throw CoreSession.Failure(message: "no configuration") }
            let data = Data(text.utf8)
            if method == "rail.load" { try await apply(data, selection: params["selection"] as? [String: String]) }
            try data.write(to: saved, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            if method == "rail.load" { await follow(data) }
            return [:] as [String: Any]
        case "rail.lists": return Self.lists.compactMap { kind, names -> [String: Any]? in
            for name in names {
                guard let values = try? FileManager.default.attributesOfItem(atPath: home.appending(path: name).path), let date = values[.modificationDate] as? Date else { continue }
                return ["kind": kind, "size": values[.size] as? Int ?? 0, "date": date.timeIntervalSince1970]
            }
            return nil
        }
        // Only starts it. The file gets a new date when it is done, also when its content was the newest already.
        case "rail.updateList":
            try await client.call("geo.update", ["type": params["kind"] as? String ?? ""])
            return [:] as [String: Any]
        case "rail.usage": return await usage.report()
        case "rail.automation": return try await automation.status
        case "rail.setAutomation":
            try await automation.set(JSONSerialization.data(withJSONObject: params), keep: true)
            return [:] as [String: Any]
        case "rail.notices": return try JSONSerialization.jsonObject(with: JSONEncoder().encode(await notifier.report()))
        case "rail.setNotices":
            try await notifier.set(JSONDecoder().decode(Notifier.Options.self, from: JSONSerialization.data(withJSONObject: params)))
            return [:] as [String: Any]
        case "rail.clearNotices":
            await notifier.clear()
            return [:] as [String: Any]
        case "rail.revert":
            try await automation.revert(params["id"] as? String ?? "")
            return [:] as [String: Any]
        default: throw CoreSession.Failure(message: "unknown method \(method)")
        }
    }

    private func apply(_ data: Data, selection: [String: String]? = nil) async throws {
        guard let config = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw CoreSession.Failure(message: "the configuration is not an object") }
        let before = try? Data(contentsOf: running)
        try JSONSerialization.data(withJSONObject: Self.clean(config)).write(to: running, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var whole: [String: Any] = ["path": running.path, "host": host, "options": ["mitmCapture": capturing]]
        var kept = selection
        if kept == nil, loaded { kept = ((try? await client.call("config.general")) as? [String: Any])?["selections"] as? [String: String] }
        if let kept { whole["selection"] = kept }
        await notifier.applying()
        do {
            try await client.call("config.apply", ["source": ["whole": whole]])
            loaded = true
            // Scripts that modules name by address are downloaded beside the traffic.
            if let mitm = config["mitm"] as? [String: Any], (mitm["modules"] as? [Any])?.isEmpty == false { Task { [client] in _ = try? await client.call("mitm.fetchModule") } }
        } catch {
            // A refused configuration leaves the core with none, so the one before comes back.
            if loaded, let before, (try? before.write(to: running, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil {
                _ = try? await client.call("config.apply", ["source": ["whole": whole]])
            }
            throw error
        }
    }

    /// What the app asks for beside the configuration, in the key `rail`.
    private func follow(_ data: Data) async {
        let rail = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["rail"] as? [String: Any]
        rail_options(rail?["dropSTUN"] as? Bool ?? false, ["reject": 1, "direct": 2][rail?["udpFallback"] as? String ?? ""] ?? 0)
        var port = rail?["httpProxy"] as? Int ?? 0
        // Apps would lose their connection if the system sent them to a port that is closed or belongs to another app.
        if port > 0, await !listens(port) { port = 0 }
        let around = port > 0 ? rail?["exceptions"] as? [String] ?? [] : []
        guard port != proxied || around != exceptions else { return }
        do { try await setProxy(port, around); (proxied, exceptions) = (port, around) } catch { Logger().error("proxy: \(error.localizedDescription, privacy: .public)") }
    }

    /// The core opens its port a moment after it accepted the configuration, and says so when it could not.
    private func listens(_ port: Int) async -> Bool {
        for _ in 0..<20 {
            if Self.answers(port) { return await !hasFault() }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }
    private func hasFault() async -> Bool {
        // A session of its own, because the answer comes with a subscription.
        let own = CoreClient()
        defer { own.close() }
        guard (try? await own.call("core.hello", CoreClient.hello)) != nil, let state = try? await own.call("engine.state") as? [String: Any], let now = state["snapshot"] as? [String: Any] else { return true }
        return (now["faults"] as? [[String: Any]] ?? []).contains { $0["service"] as? String == "mixed" }
    }
    private static func answers(_ port: Int) -> Bool {
        let file = socket(AF_INET, SOCK_STREAM, 0)
        guard file >= 0 else { return false }
        defer { close(file) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(UInt16(clamping: port).bigEndian)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        return withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(file, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } } == 0
    }

    /// The names of the core for its lists, and of the files it looks for.
    private static let lists = [("MMDB", ["geoip.metadb"]), ("GEOSITE", ["geosite.dat", "GeoSite.dat"]), ("ASN", ["ASN.mmdb"])]

    /// The app decides how the core is reached and what listens; a subscription does not.
    static func clean(_ config: [String: Any]) -> [String: Any] {
        var config = config
        let own = (config["rail"] as? [String: Any])?["lists"] as? [String: Any]
        for key in ["external-controller", "external-controller-tls", "external-controller-unix", "external-controller-pipe", "external-controller-cors", "external-ui",
                    "external-ui-url", "external-ui-name", "external-doh-server", "secret", "listeners", "tunnels", "ss-config", "vmess-config", "tuic-server",
                    "interface-name", "routing-mark", "ntp", "tun", "rail"] { config[key] = nil }
        config["find-process-mode"] = "off" // iOS does not tell which app a connection belongs to
        let hours = own?["hours"] as? Int ?? 0
        config["geo-auto-update"] = hours > 0
        config["geo-update-interval"] = hours > 0 ? hours : nil
        var sources = config["geox-url"] as? [String: Any] ?? [:]
        for key in ["mmdb", "geosite", "asn"] { if let url = own?[key] as? String { sources[key] = url } }
        config["geox-url"] = sources.isEmpty ? nil : sources
        var profile = config["profile"] as? [String: Any] ?? [:]
        profile["store-selected"] = true
        config["profile"] = profile
        // The tunnel sends every DNS query here, so the core must answer them.
        var dns = config["dns"] as? [String: Any] ?? [:]
        if dns["enable"] as? Bool != true {
            dns["enable"] = true
            dns["enhanced-mode"] = "fake-ip"
            dns["nameserver"] = ["https://223.5.5.5/dns-query", "https://1.12.12.12/dns-query"]
            dns["fake-ip-filter"] = (dns["fake-ip-filter"] as? [String] ?? []) + ["*.lan", "*.local", "+.push.apple.com", "captive.apple.com", "time.*.com", "+.stun.*.*"]
        }
        dns["listen"] = nil
        config["dns"] = dns
        return config
    }
}
