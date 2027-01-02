import CoreImage
import Foundation

/// What a QR code of a panel or of another app holds.
enum ScannedCode: Equatable, Sendable {
    case subscription(name: String, url: String)
    /// Links, a WireGuard file, or a configuration; the engine finds out whether it can use them.
    case nodes(String)

    init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: "\u{feff}")))
        guard !text.isEmpty else { return nil }
        guard !text.contains("\n"), let mark = text.range(of: "://") else {
            // Base64 of links, as some panels give it, or a WireGuard file.
            let plain = Self.base64(text)
            guard plain?.contains("://") == true || text.localizedCaseInsensitiveContains("[Interface]") || text.contains("\n") else { return nil }
            self = .nodes(text); return
        }
        let scheme = text[..<mark.lowerBound].lowercased(), rest = String(text[mark.upperBound...])
        switch scheme {
        case "http", "https": self = .subscription(name: URL(string: text)?.fragment(percentEncoded: false) ?? "", url: text); return
        case "sub":
            let parts = rest.split(separator: "#", maxSplits: 1).map(String.init)
            guard let url = parts.first.flatMap(Self.base64), Self.isWeb(url) else { return nil }
            self = .subscription(name: parts.count > 1 ? parts[1].removingPercentEncoding ?? parts[1] : "", url: url); return
        case "shadowrocket" where rest.hasPrefix("add/"):
            guard let inner = Self(rest.dropFirst(4).removingPercentEncoding ?? String(rest.dropFirst(4))) else { return nil }
            self = inner; return
        case "hiddify" where rest.hasPrefix("import/"):
            guard let inner = Self(String(rest.dropFirst(7))) else { return nil }
            self = inner; return
        // clash://install-config?url=…, sing-box://import-remote-profile?url=…#name, and their like.
        case "clash", "clashmeta", "mihomo", "stash", "surge", "loon", "sing-box", "v2rayng", "karing", "rail":
            guard let parts = URLComponents(string: text), let url = parts.queryItems?.first(where: { ["url", "sub"].contains($0.name) })?.value, Self.isWeb(url) else { return nil }
            self = .subscription(name: parts.queryItems?.first { $0.name == "name" }?.value ?? parts.fragment ?? "", url: url); return
        case "vless", "vmess", "trojan", "ss", "hysteria2", "hy2", "tuic", "anytls", "socks", "socks5", "wireguard", "wg": self = .nodes(text)
        default: return nil
        }
    }

    private static func isWeb(_ text: String) -> Bool { let text = text.lowercased(); return text.hasPrefix("https://") || text.hasPrefix("http://") }
    private static func base64(_ text: String) -> String? {
        let plain = text.filter { !$0.isWhitespace && $0 != "=" }.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        return Data(base64Encoded: plain + String(repeating: "=", count: (4 - plain.count % 4) % 4)).flatMap { String(data: $0, encoding: .utf8) }
    }

    /// Every QR code in a picture, also light ones on a dark page.
    static func texts(in picture: Data) -> [String] {
        guard let image = CIImage(data: picture, options: [.applyOrientationProperty: true]) else { return [] }
        let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        for image in [image, image.applyingFilter("CIColorInvert")] {
            let found = (detector?.features(in: image) ?? []).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
            if !found.isEmpty { return found }
        }
        return []
    }

    /// One result for everything that was found: a subscription, or else all nodes together.
    static func first(of texts: [String]) -> ScannedCode? {
        let codes = texts.compactMap(Self.init)
        if let subscription = codes.first(where: { if case .subscription = $0 { true } else { false } }) { return subscription }
        let links = codes.compactMap { if case .nodes(let text) = $0 { text } else { nil } }
        return links.isEmpty ? nil : links.count == 1 ? codes[0] : .nodes(links.filter { $0.contains("://") }.joined(separator: "\n"))
    }
}
