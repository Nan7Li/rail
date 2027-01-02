import Foundation
import os

/// Copies the core's log into the log of the system, where a computer on the cable can read it.
/// Only while the user asks for it, because the lines name the sites that are visited. It ends with the tunnel.
actor SystemLog {
    private static let log = Logger(subsystem: "io.github.nan7li.rail", category: "core")
    private var client: CoreClient?
    var isOn: Bool { client != nil }

    func set(_ on: Bool) async throws {
        guard on != isOn else { return }
        guard on else { client?.close(); client = nil; Self.write("log off"); return }
        let new = CoreClient()
        new.event = { data in for case let item as [String: Any] in data as? [Any] ?? [data] { Self.write(Self.line(item)) } }
        client = new
        do {
            try await new.call("core.hello", CoreClient.hello)
            try await new.call("log.watch", ["level": "debug", "ignoreLogLevel": true])
            let mesh = try await new.call("mesh.watch", ["network": "tailscale"]) as? [String: Any]
            Self.write("log on")
            if let now = mesh?["snapshot"] as? [String: Any] { Self.write(Self.line(now)) }
        } catch { new.close(); client = nil; throw error }
    }

    private static func line(_ item: [String: Any]) -> String {
        if let text = item["text"] as? String { return "\(item["level"] ?? "") \(text)" }
        // The state of Tailscale, without its devices.
        let login = item["login"] as? [String: Any]
        return "tailscale \(item["state"] ?? "") login \(login?["state"] ?? "") \(login?["error"] ?? "") \(item["error"] ?? "")"
    }

    /// A login link lets whoever opens it add this phone to their network.
    private static func write(_ text: String) {
        let text = text.replacingOccurrences(of: #"/(a|register)/[^\s"]+"#, with: "/$1/…", options: .regularExpression)
        log.notice("\(text, privacy: .public)")
    }
}
