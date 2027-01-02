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

    private var busy: Bool { session.isWorking || session.vpn.isBusy }
    private var shown: Bool { session.isOn || busy }

    var body: some View {
        ZStack(alignment: .trailing) {
            if shown { pill.transition(.move(edge: .bottom).combined(with: .opacity)) } else { start.transition(.scale(scale: 0.6).combined(with: .opacity)) }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.horizontal, 20).padding(.vertical, 10)
        .animation(.spring(duration: 0.35, bounce: 0.2), value: shown)
    }

    private var start: some View {
        Button { Task { await session.toggle() } } label: {
            Image(systemName: "power").font(.title2.weight(.medium)).foregroundStyle(Style.accent).frame(width: 58, height: 58).contentShape(.circle).glass(Circle())
        }
        .buttonStyle(.plain).accessibilityLabel(L("連接"))
    }

    private var pill: some View {
        HStack(spacing: 2) {
            HStack(spacing: 7) {
                if busy { ProgressView().controlSize(.small) } else { Circle().fill(store.isOnline ? Style.good : Style.slow).frame(width: 8, height: 8) }
                if busy { Text(L("處理中")) } else if session.isDemo { Text(L("示範模式")) } else if let date = session.vpn.startedAt { Text(date, style: .timer).monospacedDigit() } else { Text(L("已連接")) }
            }
            .font(.subheadline.weight(.medium)).lineLimit(1)
            Spacer(minLength: 4)
            item("arrow.left.arrow.right", "\(store.connections.count)", L("請求")) { session.open(.requests) }
            Divider().frame(height: 20)
            item("stop.fill", nil, L("斷開")) { Task { await session.toggle() } }.disabled(session.isWorking)
        }
        .foregroundStyle(Style.text).padding(.leading, 18).padding(.trailing, 6).frame(height: 48).glass()
    }

    private func item(_ symbol: String, _ text: String?, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) { Image(systemName: symbol); if let text { Text(text).monospacedDigit() } }
                .font(.subheadline.weight(.medium)).frame(minWidth: 32).padding(.horizontal, 8).frame(height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityLabel(text.map { "\(label) \($0)" } ?? label)
    }
}
