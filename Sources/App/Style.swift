import SwiftUI

/// The colours. Surfaces and text are the system's, so both looks and higher contrast come with them; the accent is ink, black on white and white on black, until the user picks another.
enum Style {
    static let page = Color(.systemGroupedBackground)
    static let card = Color(.secondarySystemGroupedBackground)
    /// On a card: a node that is not chosen, a quiet button.
    static let tile = Color(.tertiarySystemGroupedBackground)
    static let text = Color(.label)
    static let quiet = Color(.secondaryLabel)
    static let faint = Color(.tertiaryLabel)
    static let edge = Color(.separator)
    /// For words and small signs; `fill` is the brighter one for areas and lines. The user chooses them, see `Paint`.
    static var accent: Color { Paint.shared.tones.accent }
    static var fill: Color { Paint.shared.tones.fill }
    /// An area in full colour, and the signs on it.
    static var accentDeep: Color { Paint.shared.tones.deep }
    static var sign: Color { Paint.shared.tones.sign }
    static var toggle: Color { Paint.shared.tones.toggle }
    static var icon: Color { Paint.shared.iconTones.accent }
    static var iconFill: Color { Paint.shared.iconTones.fill }
    static var good: Color { Paint.shared.tones.good }
    static var slow: Color { Paint.shared.tones.slow }
    static var bad: Color { Paint.shared.tones.bad }
    /// The second colour of a chart, next to the brand's.
    static var info: Color { Paint.shared.tones.info }

    static func color(_ delay: Delay) -> Color {
        switch delay.tier {
        case .low: good
        case .slow: slow
        case .high, .failed: bad
        case .untested: quiet
        }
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

extension Delay {
    /// How good it is on a scale of five, and in a word.
    var bars: Int {
        guard case .measured(let ms) = self else { return 0 }
        return ms < Self.slowFrom / 2 ? 5 : ms < Self.slowFrom ? 4 : ms < Self.slowFrom * 2 ? 3 : ms < Self.highFrom ? 2 : 1
    }
    var word: String { switch bars { case 5: L("優秀"); case 4: L("良好"); case 3: L("一般"); case 2: L("偏慢"); case 1: L("很慢"); default: label } }
}

/// The oval buttons: filled for the main action, tinted for the one next to it.
struct PillStyle: ButtonStyle {
    /// Raised is for a ground that is tinted itself, like the chosen part of a `SegmentBar`.
    enum Kind { case filled, tinted, raised }
    var kind = Kind.filled
    var height: CGFloat = 50
    /// As wide as the card, or only as its words.
    var wide = true
    func makeBody(configuration: Configuration) -> some View { Pill(label: configuration.label, style: self).opacity(configuration.isPressed ? 0.7 : 1) }

    /// A view of its own, so that it is drawn again when the user picks another accent.
    private struct Pill<Label: View>: View {
        let label: Label
        let style: PillStyle
        private var ground: Color { switch style.kind { case .filled: Style.accentDeep; case .tinted: Style.fill.opacity(0.14); case .raised: Style.card } }
        var body: some View {
            label.font(style.wide ? .headline : .subheadline.weight(.semibold)).foregroundStyle(style.kind == .filled ? Style.sign : Style.accent).lineLimit(1)
                .padding(.horizontal, 14).frame(maxWidth: style.wide ? .infinity : nil).frame(height: style.height)
                .background { Capsule().fill(ground).shadow(color: .black.opacity(style.kind == .raised ? 0.1 : 0), radius: 3, y: 1) }.contentShape(.capsule)
        }
    }
}

/// Turns the VPN on and off. Filled while there is something to start, raised once it runs.
/// Its widest label always sets the width, so that it stays as it is from one state to the next.
struct PowerPill: View {
    @Environment(Session.self) private var session
    @Environment(Library.self) private var library
    var height: CGFloat = 40
    /// Without a subscription there is nothing to connect to yet.
    let add: () -> Void

    var body: some View {
        let on = session.isOn, busy = session.isWorking || session.vpn.isBusy, empty = library.selected == nil && !on && !busy
        let title = on ? L("斷開") : empty ? L("加入訂閱") : L("連接")
        Button { if empty { add() } else { Task { await session.toggle() } } } label: {
            ZStack {
                ForEach([L("加入訂閱"), L("連接"), L("斷開")], id: \.self) { Text($0).hidden() }
                if busy { ProgressView().tint(on ? Style.accent : Style.sign) } else { Text(title) }
            }
        }
        .buttonStyle(PillStyle(kind: on ? .raised : .filled, height: height, wide: false)).disabled(session.isWorking).accessibilityLabel(title)
    }
}

/// One word on a state that matters.
struct Pill: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text).font(.caption.weight(.medium)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.8)
            .padding(.horizontal, 8).padding(.vertical, 3).background(color.opacity(0.12), in: .capsule)
    }
}

/// A dot says how good it is, the words stay quiet so that the name next to them comes first.
struct StateDot: View {
    let text: String
    let color: Color
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(.footnote.monospacedDigit()).foregroundStyle(Style.quiet).lineLimit(1)
        }
        .fixedSize().accessibilityElement(children: .combine)
    }
}

struct DelayLabel: View {
    let delay: Delay
    var busy = false
    var body: some View {
        if busy { ProgressView().controlSize(.mini) } else {
            StateDot(text: delay.label, color: Style.color(delay))
        }
    }
}

/// The sizes every page takes its measures from.
enum Space { static let page: CGFloat = 16, gap: CGFloat = 12, card: CGFloat = 14, tile: CGFloat = 8 }
enum Radius { static let badge: CGFloat = 7, tile: CGFloat = 12, card: CGFloat = 22, widget: CGFloat = 22, sheet: CGFloat = 26 }

extension View {
    /// A card on the page: a hairline and a faint shadow set it off.
    func card(_ radius: CGFloat = Radius.card, fill: some ShapeStyle = Style.card) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background { shape.fill(fill).shadow(color: .black.opacity(0.05), radius: 5, y: 2) }
            .overlay { shape.strokeBorder(Style.edge.opacity(0.35), lineWidth: 0.5).allowsHitTesting(false) }
    }
}

extension EnvironmentValues {
    /// False while the page is not on the screen; charts and trains then rest.
    @Entry var isShown = true
}

/// The delay of a node to choose, in a box of a steady width.
struct DelayBadge: View {
    let delay: Delay
    var busy = false
    var body: some View {
        Text(busy ? "···" : delay.label).font(.caption.weight(.medium).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.8)
            .foregroundStyle(busy ? Style.quiet : Style.color(delay))
            .frame(minWidth: 44).padding(.horizontal, 6).padding(.vertical, 3)
            .background((busy ? Style.quiet : Style.color(delay)).opacity(0.11), in: .rect(cornerRadius: Radius.badge, style: .continuous))
            .accessibilityLabel(busy ? L("測試中") : delay.label)
    }
}

/// Picks one of a few. The chosen one is a raised pill that slides.
struct SegmentBar<Value: Hashable>: View {
    let items: [(value: Value, title: String)]
    let chosen: Value?
    let pick: (Value) -> Void
    @Namespace private var space
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.value) { item in
                let on = item.value == chosen
                Button { pick(item.value) } label: {
                    Text(item.title).font(.subheadline.weight(on ? .semibold : .regular)).foregroundStyle(on ? Style.accent : Style.text).lineLimit(1)
                        .frame(maxWidth: .infinity).frame(height: 32)
                        .background { if on { Capsule().fill(Style.card).shadow(color: .black.opacity(0.1), radius: 3, y: 1).matchedGeometryEffect(id: "on", in: space) } }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3).background(Color(.tertiarySystemFill), in: .capsule)
        .animation(still ? nil : .smooth(duration: 0.28), value: chosen)
    }
}

enum Look: String, CaseIterable {
    case system, light, dark
    var scheme: ColorScheme? { self == .system ? nil : self == .light ? .light : .dark }
    var title: String { switch self { case .system: L("跟隨系統"); case .light: L("淺色"); case .dark: L("深色") } }
}
