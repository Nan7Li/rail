import SwiftUI

extension View {
    /// The floating glass above the tab bar: what the VPN does now, and the way to switch it.
    func controlBar(hidden: Bool = false) -> some View { modifier(ControlBar(hidden: hidden)) }
}

/// Home already has the power widget, so the floating connect button stays off that page.
private struct ControlBar: ViewModifier {
    @Environment(Session.self) private var session
    let hidden: Bool
    func body(content: Content) -> some View {
        let idle = !session.isOn && !session.isWorking && !session.vpn.isBusy
        content.safeAreaInset(edge: .bottom, spacing: 0) { if !hidden, !(idle && session.tab == .home) { StatusBar() } }
    }
}

private struct StatusBar: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store

    @State private var adding = false

    private var busy: Bool { session.isWorking || session.vpn.isBusy }
    private var shown: Bool { session.isOn || busy }

    var body: some View {
        ZStack(alignment: .trailing) {
            if shown { pill.transition(.move(edge: .bottom).combined(with: .opacity)) } else { start.transition(.scale(scale: 0.6).combined(with: .opacity)) }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.horizontal, 20).padding(.vertical, 10)
        .animation(.spring(duration: 0.35, bounce: 0.2), value: shown)
        .sheet(isPresented: $adding) { AddProfile() }
    }

    private var start: some View { PowerPill(height: 48) { adding = true }.shadow(color: .black.opacity(0.12), radius: 8, y: 3) }

    private var pill: some View {
        HStack(spacing: 2) {
            HStack(spacing: 7) {
                if !busy { Circle().fill(store.isOnline ? Style.good : Style.slow).frame(width: 8, height: 8) }
                if busy { Text(L("處理中")) } else if session.isDemo { Text(L("示範模式")) } else if let date = session.vpn.startedAt { Text(date, style: .timer).monospacedDigit() } else { Text(L("已連接")) }
            }
            .font(.subheadline.weight(.medium)).lineLimit(1)
            Spacer(minLength: 4)
            item("arrow.left.arrow.right", "\(store.connections.count)", L("請求")) { session.open(.requests) }
            PowerPill { adding = true }
        }
        .foregroundStyle(Style.text).padding(.leading, 18).padding(.trailing, 4).frame(height: 48).glass()
    }

    private func item(_ symbol: String, _ text: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) { Image(systemName: symbol); Text(text).monospacedDigit() }
                .font(.subheadline.weight(.medium)).frame(minWidth: 32).padding(.horizontal, 8).frame(height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityLabel("\(label) \(text)")
    }
}
