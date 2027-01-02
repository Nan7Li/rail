import SwiftUI

/// Rail's own colours. Light pages are warm grey, dark ones nearly black; cards are told apart by brightness, not by borders.
enum Style {
    static let page = pair(0xf3f2f0, 0x0e0e10)
    static let card = pair(0xffffff, 0x1b1b1f)
    static let tile = pair(0xf3f2f0, 0x28282d)
    static let text = pair(0x1a1a1c, 0xf5f4f2)
    static let quiet = pair(0x6b6964, 0xa09e99)
    /// For words and small signs; `fill` is the brighter one for areas and lines.
    static let accent = pair(0xb5472a, 0xf0997b)
    static let fill = pair(0xe0704c, 0xf0997b)
    static let good = pair(0x1f7a4d, 0x5dcaa5)
    static let slow = pair(0x96590a, 0xf2b45c)
    static let bad = pair(0xb3303a, 0xf08a8f)

    /// Every group is a line with its own colour, like on a transit map.
    private static let lines = [
        fill, pair(0x5b4bc4, 0xafa9ec), pair(0x0b6fa8, 0x85b7eb), pair(0x1f7a4d, 0x5dcaa5),
        pair(0xa8366f, 0xed93b1), pair(0x87600c, 0xfac775), pair(0x0f6e6e, 0x6fd0cf), pair(0x7a4a1e, 0xd8a878),
    ]
    static func line(_ index: Int) -> Color { lines[index % lines.count] }
    /// The same colour, dark enough for small text.
    static func word(_ color: Color) -> Color { color == fill ? accent : color }

    static func color(_ delay: Delay) -> Color {
        switch delay.tier {
        case .low: good
        case .slow, .high: slow
        case .failed: bad
        case .untested: quiet
        }
    }

    private static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        func color(_ hex: UInt32) -> UIColor {
            UIColor(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        return Color(UIColor { color($0.userInterfaceStyle == .dark ? dark : light) })
    }
}

extension View {
    /// The system's liquid glass, for what floats above the page. Before iOS 26 it is a plain blurred material.
    @ViewBuilder func glass(_ shape: some Shape = Capsule()) -> some View {
        if #available(iOS 26.0, *) { glassEffect(.regular.interactive(), in: shape) } else { background(.regularMaterial, in: shape) }
    }
}

extension Delay {
    var label: String {
        switch self {
        case .untested: L("未測速")
        case .failed: L("連不上")
        case .timedOut: L("超時")
        case .missing: L("找不到節點")
        case .measured(let ms): "\(ms) ms"
        }
    }
}

struct DelayLabel: View {
    let delay: Delay
    var busy = false
    var body: some View {
        if busy { ProgressView().controlSize(.mini) } else {
            Text(delay.label).font(.caption.monospacedDigit().weight(.medium)).foregroundStyle(Style.color(delay)).lineLimit(1)
        }
    }
}

/// The way traffic takes, drawn as a line with stations.
struct RouteLine: View {
    let stops: [String]
    let color: Color
    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(stops.enumerated()), id: \.offset) { index, stop in
                VStack(spacing: 6) {
                    HStack(spacing: 0) {
                        Rectangle().fill(index == 0 ? .clear : color).frame(height: 3)
                        Circle().strokeBorder(color, lineWidth: 3).frame(width: 13, height: 13)
                        Rectangle().fill(index == stops.count - 1 ? .clear : color).frame(height: 3)
                    }
                    Text(stop).font(.caption2.weight(.medium)).foregroundStyle(Style.text).lineLimit(1).truncationMode(.middle).padding(.horizontal, 2)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(stops.joined(separator: " → "))
    }
}

enum Look: String, CaseIterable {
    case system, light, dark
    var scheme: ColorScheme? { self == .system ? nil : self == .light ? .light : .dark }
    var title: String { switch self { case .system: L("跟隨系統"); case .light: L("淺色"); case .dark: L("深色") } }
}
