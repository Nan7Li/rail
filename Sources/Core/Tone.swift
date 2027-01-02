import Foundation

/// A colour as 0xrrggbb, and how well it reads on another.
struct Tone: Equatable, Sendable {
    var hex: UInt32
    init(_ hex: UInt32) { self.hex = hex & 0xffffff }
    init?(_ text: String) { guard text.hasPrefix("#"), text.count == 7, let hex = UInt32(text.dropFirst(), radix: 16) else { return nil }; self.hex = hex }
    init(_ red: Double, _ green: Double, _ blue: Double) {
        func byte(_ part: Double) -> UInt32 { UInt32((min(1, max(0, part)) * 255).rounded()) }
        hex = byte(red) << 16 | byte(green) << 8 | byte(blue)
    }
    var text: String { String(format: "#%06x", hex) }
    var parts: [Double] { [hex >> 16 & 255, hex >> 8 & 255, hex & 255].map { Double($0) / 255 } }

    private var light: Double { let p = parts.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }; return 0.2126 * p[0] + 0.7152 * p[1] + 0.0722 * p[2] }
    func contrast(_ other: Tone) -> Double { let (a, b) = (max(light, other.light), min(light, other.light)); return (a + 0.05) / (b + 0.05) }

    /// Darker or lighter, only as much as is needed to be read on `ground`.
    func readable(on ground: Tone, _ wanted: Double = 4.5) -> Tone {
        let end = ground.light > 0.18 ? 0.0 : 1.0
        for step in 0...20 {
            let part = Double(step) / 20, p = parts.map { $0 + (end - $0) * part }, tone = Tone(p[0], p[1], p[2])
            if tone.contrast(ground) >= wanted { return tone }
        }
        return Tone(end, end, end)
    }
}
