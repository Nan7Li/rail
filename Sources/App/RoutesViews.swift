import SwiftUI

/// What the system sends around a VPN by itself, one switch for each kind.
struct SystemRoutesView: View {
    @Environment(Session.self) private var session
    @State private var draft = Routes()
    @State private var busy = false

    var body: some View {
        Form {
            Section {
                Toggle(L("包含所有網絡"), isOn: $draft.system)
            } footer: { Text(L("除了下面三項，手機的所有流量都交給 Rail，包括系統自己繞過 VPN 的部分。開啟後如果 VPN 出問題，手機會沒有網絡；一直連不上時，請關閉它。")) }
            Group {
                Section { Toggle(L("包含本地網絡"), isOn: $draft.local) } footer: { Text(L("區域網的流量也交給 Rail，AirDrop、AirPlay 和 CarPlay 可能受影響。")) }
                Section { Toggle(L("包含 APNs"), isOn: $draft.push) } footer: { Text(L("Apple 的推送通知也交給 Rail。")) }
                Section { Toggle(L("包含行動網絡服務"), isOn: $draft.cellular) } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L("VoLTE、Wi-Fi 通話、彩信和語音信箱等也交給 Rail。有些電訊商會把它們直接送到自己的網絡，這部分無法接管。"))
                        Text(L("更改在下次連接 VPN 時生效。"))
                    }
                }
            }
            // The system only looks at these three while it sends everything into the VPN.
            .disabled(!draft.system)
        }
        .surface().navigationTitle(MorePage.system.title).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { if busy { ProgressView() } else { Button(L("儲存")) { Task { await save() } }.disabled(draft == (session.settings.routes ?? .init())) } } }
        .onAppear { draft = session.settings.routes ?? .init() }
    }
    private func save() async { busy = true; var settings = session.settings; settings.routes = draft; _ = await session.setSettings(settings); busy = false }
}

struct RoutesView: View {
    @Environment(Session.self) private var session
    @State private var draft = Routes()
    @State private var bypass = ""
    @State private var busy = false

    private var ranges: [String] { bypass.split(whereSeparator: { $0.isWhitespace || $0 == "," }).map(String.init) }
    private var wrong: String? { ranges.first { Routes.Range($0) == nil } }
    private var next: Routes { var next = draft; next.bypass = ranges; return next }

    var body: some View {
        Form {
            Section { Toggle(L("不作為默認路由"), isOn: $draft.split) } footer: { Text(L("用兩段較小的路由代替默認路由，流量仍然全部經過 Rail。有些 App 用默認路由判斷有沒有開 VPN。")) }
            Section { Toggle(L("隱藏 VPN 圖標"), isOn: $draft.hideIcon) } footer: { Text(L("狀態欄不再顯示 VPN 圖標。這是系統的特性，不保證每個 iOS 版本都有效。")) }
            Section {
                TextEditor(text: $bypass).font(.footnote.monospaced()).textInputAutocapitalization(.never).autocorrectionDisabled().frame(minHeight: 90).accessibilityLabel(L("繞過路由"))
            } header: { Text(L("繞過路由")) } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if let wrong { Text(L("這個地址範圍不對：\(wrong)")).foregroundStyle(Style.bad) }
                    Text(L("這些地址不進入 VPN，也不會出現在請求裡。一行一個，例如 10.0.0.0/8。"))
                    Text(L("更改在下次連接 VPN 時生效。"))
                }
            }
        }
        .surface().navigationTitle(MorePage.routes.title).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { if busy { ProgressView() } else { Button(L("儲存")) { Task { await save() } }.disabled(wrong != nil || next == (session.settings.routes ?? .init())) } } }
        .onAppear { draft = session.settings.routes ?? .init(); bypass = draft.bypass.joined(separator: "\n") }
    }
    private func save() async { busy = true; var settings = session.settings; settings.routes = next; _ = await session.setSettings(settings); busy = false }
}
