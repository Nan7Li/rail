import SwiftUI

/// The colours that come from the user's choice. `Style` hands them out.
struct Tones {
    var accent, fill, deep, sign, toggle, good, slow, bad, info: Color

    /// "ink", another name from `names`, or a colour of the user's own like "#4a7fd6".
    init(_ choice: String) {
        func pair(_ light: UInt32, _ dark: UInt32) -> Color {
            func color(_ hex: UInt32) -> UIColor { let p = Tone(hex).parts; return UIColor(red: p[0], green: p[1], blue: p[2], alpha: 1) }
            let (light, dark) = (color(light), color(dark))
            return Color(UIColor { $0.userInterfaceStyle == .dark ? dark : light })
        }
        (good, slow, bad, info) = (pair(0x1f7a4d, 0x5dcaa5), pair(0x96590a, 0xf2b45c), pair(0xb3303a, 0xf08a8f), pair(0x4a6a8a, 0x8fb0d0))
        sign = .white
        switch choice {
        case "ink":
            // Black on white and white on black. What tells good from bad is muted like mineral paint, and the red is a seal's.
            (accent, fill, deep) = (pair(0x17171a, 0xf2f2f0), pair(0x2b2b2f, 0xe4e4e0), pair(0x17171a, 0xf2f2f0))
            sign = pair(0xffffff, 0x17171a)
            (good, slow, bad, info) = (pair(0x4a6b5b, 0x9dbfae), pair(0x7d653c, 0xd3bd94), pair(0xa8382c, 0xe58a7c), pair(0x77777c, 0x98989d))
            toggle = pair(0x2b2b2f, 0x8e8e93)
            return
        case "cobalt": (accent, fill, deep) = (pair(0x2f5fb3, 0x8db4f5), pair(0x4a7fd6, 0x8db4f5), pair(0x3a68b8, 0x3a68b8))
        case "violet": (accent, fill, deep) = (pair(0x6a4bb0, 0xb9a2f0), pair(0x8566cc, 0xb9a2f0), pair(0x7556bd, 0x7556bd))
        case "pine": (accent, fill, deep) = (pair(0x1f6f5c, 0x6fc7ae), pair(0x2f8f78, 0x6fc7ae), pair(0x277a66, 0x277a66))
        default:
            if let own = Tone(choice) {
                let light = own.readable(on: Tone(0xffffff)).hex, dark = own.readable(on: Tone(0x1c1c1e)).hex
                (accent, fill, deep) = (pair(light, dark), pair(own.readable(on: Tone(0xffffff), 3).hex, dark), pair(light, light))
            } else { (accent, fill, deep) = (pair(0xb5472a, 0xf0997b), pair(0xe0704c, 0xf0997b), pair(0xc9583a, 0xc9583a)) }
        }
        toggle = accent
    }

    /// Until the user picks another.
    static let standard = "ink"
    static let names = ["ink", "coral", "cobalt", "violet", "pine"]
    static func title(_ name: String) -> String {
        switch name { case "coral": L("珊瑚"); case "ink": L("水墨"); case "night": L("墨底"); case "cobalt": L("鈷藍"); case "violet": L("紫藤"); case "pine": L("松綠"); default: L("自訂") }
    }
}

/// Every view that reads one of its colours is drawn again when the user picks others.
@Observable
final class Paint: @unchecked Sendable {
    static let shared = Paint()
    private(set) var accent: String
    /// Nil is the accent's.
    private(set) var icon: String?
    private(set) var tones: Tones
    private(set) var iconTones: Tones

    private init() {
        let store = UserDefaults.standard, first = store.string(forKey: "accent") ?? Tones.standard, second = store.string(forKey: "iconColor")
        (accent, icon) = (first, second)
        tones = Tones(first); iconTones = Tones(second ?? first)
    }
    /// After a backup was restored.
    @MainActor func load() {
        let store = UserDefaults.standard
        accent = store.string(forKey: "accent") ?? Tones.standard; icon = store.string(forKey: "iconColor")
        tones = Tones(accent); iconTones = Tones(icon ?? accent)
    }
    @MainActor func set(accent new: String) { accent = new; tones = Tones(new); if icon == nil { iconTones = tones }; UserDefaults.standard.set(new, forKey: "accent") }
    @MainActor func set(icon new: String?) { icon = new; iconTones = new.map(Tones.init) ?? tones; UserDefaults.standard.set(new, forKey: "iconColor") }
}

struct AppearanceView: View {
    @AppStorage("look") private var look = Look.system
    @State private var appIcon = UIApplication.shared.alternateIconName
    @State private var problem: String?
    private static let icons: [(name: String, ground: UInt32, line: UInt32)] = [("coral", 0xf0997b, 0xffffff), ("ink", 0xf6f5f1, 0x17171a), ("night", 0x17171a, 0xf6f5f1), ("cobalt", 0x4a7fd6, 0xffffff), ("violet", 0x8566cc, 0xffffff), ("pine", 0x2f8f78, 0xffffff)]

    var body: some View {
        let paint = Paint.shared
        Form {
            Section { Picker(L("深淺"), selection: $look) { ForEach(Look.allCases, id: \.self) { Text($0.title) } } }
            Section { Swatches(chosen: paint.accent) { paint.set(accent: $0) } } header: { Text(L("強調色")) } footer: { Text(L("按鈕、選中的項目和路線用的顏色。水墨只用黑白，好壞狀態也換成較淡的顏色。")) }
            Section {
                Toggle(L("跟隨強調色"), isOn: Binding { paint.icon == nil } set: { paint.set(icon: $0 ? nil : paint.accent) })
                if let icon = paint.icon { Swatches(chosen: icon) { paint.set(icon: $0) } }
            } header: { Text(L("圖標顏色")) } footer: { Text(L("代理組和選單裡的圖標。訂閱自帶的圖片圖標不會改變。")) }
            Section {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: Space.gap)], spacing: 14) {
                    ForEach(Self.icons, id: \.name) { icon in
                        let name = icon.name == "coral" ? nil : "AppIcon-" + icon.name
                        Button { change(name) } label: {
                            VStack(spacing: 7) {
                                sample(icon.ground, icon.line)
                                    .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(appIcon == name ? Style.accent : Style.edge.opacity(0.5), lineWidth: appIcon == name ? 2.5 : 0.5) }
                                Text(Tones.title(icon.name)).font(.footnote).foregroundStyle(appIcon == name ? Style.accent : Style.quiet)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(appIcon == name ? .isSelected : [])
                    }
                }
                .padding(.vertical, 6)
            } header: { Text(L("主畫面的 App 圖標")) } footer: { Text(problem ?? L("更換時系統會提示一次。")).foregroundStyle(problem == nil ? Style.quiet : Style.bad) }
        }
        .settings(L("外觀"))
    }

    private func sample(_ ground: UInt32, _ line: UInt32) -> some View {
        func color(_ hex: UInt32) -> Color { let p = Tone(hex).parts; return Color(red: p[0], green: p[1], blue: p[2]) }
        return Image(systemName: "point.topleft.down.to.point.bottomright.curvepath").font(.system(size: 28, weight: .semibold)).scaleEffect(x: -1)
            .foregroundStyle(color(line)).frame(width: 60, height: 60).background(color(ground), in: .rect(cornerRadius: 14, style: .continuous))
    }
    private func change(_ name: String?) {
        guard name != appIcon else { return }
        Task {
            do { try await UIApplication.shared.setAlternateIconName(name); problem = nil } catch { problem = L("圖標沒有換成：\(error.localizedDescription)") }
            appIcon = UIApplication.shared.alternateIconName
        }
    }
}

/// The ready colours and one of the user's own.
private struct Swatches: View {
    let chosen: String
    let pick: (String) -> Void

    var body: some View {
        let own = Tone(chosen)
        HStack(spacing: 0) {
            ForEach(Tones.names, id: \.self) { name in
                let on = name == chosen
                Button { pick(name) } label: {
                    VStack(spacing: 6) {
                        Circle().fill(Tones(name).fill).frame(width: 30, height: 30).padding(4).overlay { Circle().strokeBorder(on ? Style.text : .clear, lineWidth: 2) }
                        Text(Tones.title(name)).font(.caption2).foregroundStyle(on ? Style.text : Style.quiet).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
            VStack(spacing: 6) {
                ColorPicker(L("自訂"), selection: Binding { let p = (own ?? Tone(0xe0704c)).parts; return Color(red: p[0], green: p[1], blue: p[2]) } set: { color in
                    var (r, g, b): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
                    if UIColor(color).getRed(&r, green: &g, blue: &b, alpha: nil) { pick(Tone(r, g, b).text) }
                }, supportsOpacity: false).labelsHidden().frame(width: 38, height: 38)
                Text(L("自訂")).font(.caption2).foregroundStyle(own == nil ? Style.quiet : Style.text)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.vertical, 4)
    }
}
