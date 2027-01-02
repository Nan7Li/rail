import Foundation

/// The client's half of VLESS Encryption: `mlkem768x25519plus.<look>.<rtt>.<padding…>.<keys…>`.
struct VLESSEncryption: Equatable, Sendable {
    enum Problem: Equatable, Sendable { case noKey, wrongKey, server }
    static let method = "mlkem768x25519plus"
    static let looks = ["native", "xorpub", "random"], trips = ["0rtt", "1rtt"]
    var look = "native"
    var trip = "0rtt"
    /// Empty for the core's own.
    var padding = ""
    /// One or more, separated by dots.
    var keys = ""

    init() {}
    /// Nil when it is not such a text. A server's own text is taken too, so that `problem` can say what it is.
    init?(_ text: String) {
        let parts = text.filter { !$0.isWhitespace }.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count > 3, parts[0] == Self.method, Self.looks.contains(parts[1]) else { return nil }
        (look, trip) = (parts[1], parts[2])
        // The core tells them apart by their length as well.
        padding = parts[3...].filter { $0.count < 20 }.joined(separator: ".")
        keys = parts[3...].filter { $0.count >= 20 }.joined(separator: ".")
    }

    private var list: [String] { keys.filter { !$0.isWhitespace }.split(separator: ".").map(String.init) }
    var text: String { ([Self.method, look, trip] + padding.filter { !$0.isWhitespace }.split(separator: ".").map(String.init) + list).joined(separator: ".") }
    var problem: Problem? {
        if !Self.trips.contains(trip) { return .server }
        if list.isEmpty { return .noKey }
        // 32 bytes are X25519, 1184 are ML-KEM-768. 64 are what an ML-KEM server keeps for itself.
        let sizes = list.map { key -> Int in
            guard !key.contains("="), !key.contains("+"), !key.contains("/") else { return 0 }
            let plain = key.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            return Data(base64Encoded: plain + String(repeating: "=", count: (4 - plain.count % 4) % 4))?.count ?? 0
        }
        if sizes.contains(64) { return .server }
        return sizes.allSatisfy { $0 == 32 || $0 == 1184 } ? nil : .wrongKey
    }
}
