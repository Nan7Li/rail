import SwiftUI

enum MorePage: String, Hashable, CaseIterable {
    case requests, rules, logs, dns, decrypt, modules, capture, test, probe, diagnostics, sets, automation, mode, resolver, ip, system, routes, tailscale, lists, backup, delay, udp, tls, traffic, ruling, connecting, rewriting, checking, appearance

    var title: String {
        switch self {
        case .requests: L("請求"); case .rules: L("規則"); case .logs: L("日誌"); case .dns: L("DNS 記錄")
        case .decrypt: L("HTTPS 解密"); case .modules: L("模組"); case .capture: L("抓包")
        case .test: L("網絡測試"); case .probe: L("分流探測"); case .diagnostics: L("網絡診斷")
        case .sets: L("規則集"); case .automation: L("自動切換"); case .mode: L("代理模式"); case .resolver: "DNS"; case .ip: "IPv6"; case .system: L("路由系統服務"); case .routes: L("VPN 路由"); case .tailscale: "Tailscale"; case .udp: "UDP"; case .tls: L("TLS 指紋")
        case .lists: L("地理資料庫"); case .backup: L("備份與還原"); case .delay: L("延遲測試")
        case .traffic: L("流量記錄"); case .ruling: L("規則與分流"); case .connecting: L("連接方式"); case .rewriting: L("抓包與改寫"); case .checking: L("檢查網絡"); case .appearance: L("外觀")
        }
    }
    /// What this page is for, in words a first visit can use.
    var purpose: String {
        switch self {
        case .tailscale: L("一邊用代理，一邊連到自己的裝置。")
        case .connecting: L("連線、DNS 和路由設定。")
        case .ruling: L("網站走代理，還是直連。")
        case .traffic: L("連線、DNS 查詢和日誌。")
        case .checking: L("連不上時，找出哪一步出錯。")
        case .rewriting: L("查看或修改 App 的請求。")
        default: hint
        }
    }
    private var icon: String {
        switch self {
        case .requests: "arrow.left.arrow.right"; case .rules: "list.bullet"; case .logs: "text.alignleft"; case .dns: "text.magnifyingglass"
        case .decrypt: "lock.open"; case .modules: "puzzlepiece.extension"; case .capture: "dot.radiowaves.left.and.right"
        case .test: "bolt"; case .probe: "signpost.right"; case .diagnostics: "stethoscope"
        case .sets: "books.vertical"; case .automation: "arrow.triangle.2.circlepath"; case .mode: "switch.2"; case .resolver: "server.rack"; case .ip: "globe"; case .system: "iphone"; case .routes: "arrow.triangle.branch"; case .tailscale: "circle.grid.3x3"; case .udp: "paperplane"; case .tls: "touchid"
        case .lists: "map"; case .backup: "externaldrive"; case .delay: "timer"
        case .traffic: "chart.bar.xaxis"; case .ruling: "signpost.right.and.left"; case .connecting: "network"; case .rewriting: "wand.and.stars"; case .checking: "stethoscope"; case .appearance: "paintbrush"
        }
    }
    /// What is inside a page that only leads to others.
    var pages: [MorePage] {
        switch self {
        case .traffic: [.requests, .dns, .logs]
        case .ruling: [.rules, .sets, .probe, .lists]
        case .connecting: [.automation, .mode, .resolver, .ip, .udp, .tls, .routes, .system]
        case .rewriting: [.capture, .decrypt, .modules]
        case .checking: [.diagnostics, .test, .delay]
        default: []
        }
    }
    var hint: String {
        switch self {
        case .requests: L("哪些連線正在使用，各走哪個節點。"); case .dns: L("查詢過的域名和結果。"); case .logs: L("內核的運行記錄。")
        case .rules: L("正在使用的規則和命中次數。"); case .sets: L("加入自己的規則集。"); case .probe: L("查一個網站會符合哪條規則。"); case .lists: L("按國家和網站分流用的資料。")
        case .automation: L("節點失效或換了網絡時，自動換節點。"); case .routes: L("哪些地址不經過 VPN。"); case .system: L("系統服務是否經過 VPN，一般不用改。")
        case .udp: L("QUIC、STUN，以及節點不支援 UDP 時怎麼辦。"); case .tls: L("節點的 TLS 連線看起來像哪個瀏覽器。")
        case .capture: L("查看 App 發出的請求。"); case .decrypt: L("安裝證書後才能看到 HTTPS 的內容。"); case .modules: L("用模組修改請求和網頁。")
        case .diagnostics: L("連不上網時，找出是哪一步出錯。"); case .test: L("查看出口 IP，測試常用網站。"); case .delay: L("測速用的網址和超時時間。")
        default: ""
        }
    }
    var label: some View { Label { Text(title) } icon: { Image(systemName: icon).foregroundStyle(Style.icon) } }

    @MainActor @ViewBuilder var view: some View {
        switch self {
        case .requests: RequestsView(); case .rules: RulesView(); case .logs: LogsView(); case .dns: DNSLogView()
        case .decrypt: DecryptView(); case .modules: ModulesView(); case .capture: CaptureView()
        case .test: TestView(); case .probe: ProbeView(); case .diagnostics: DiagnosticsView()
        case .sets: RuleSetsView(); case .automation: AutomationView(); case .mode: ProxyModeView(); case .resolver: ResolverView(); case .ip: IPView(); case .system: SystemRoutesView(); case .routes: RoutesView(); case .tailscale: TailscaleView(); case .udp: UDPView(); case .tls: FingerprintView()
        case .lists: ListsView(); case .backup: BackupView(); case .delay: DelaySettingsView()
        case .connecting: ConnectingView(); case .appearance: AppearanceView()
        case .traffic, .ruling, .rewriting, .checking: CategoryView(category: self)
        }
    }
}

struct MoreView: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store

    var body: some View {
        @Bindable var session = session
        NavigationStack(path: $session.morePath) {
            List {
                Section {
                    NavigationLink(value: MorePage.tailscale) { row(.tailscale, session.settings.tailscaleOn == true ? L("已開啟") : L("關閉")) }
                }
                Section {
                    NavigationLink(value: MorePage.connecting) { row(.connecting, connectingStatus) }
                    NavigationLink(value: MorePage.ruling) { row(.ruling, store.rules.isEmpty ? "" : L("\(store.rules.count) 條規則")) }
                    NavigationLink(value: MorePage.traffic) { row(.traffic, store.connections.isEmpty ? "" : L("\(store.connections.count) 個請求")) }
                    NavigationLink(value: MorePage.checking) { row(.checking) }
                    NavigationLink(value: MorePage.rewriting) { row(.rewriting) }
                }
                Section {
                    NavigationLink(value: MorePage.appearance) { MorePage.appearance.label.badge(Tones.title(Paint.shared.accent)) }
                    NavigationLink(value: MorePage.backup) { MorePage.backup.label }
                    Toggle(isOn: Binding { session.isDemo } set: { session.setDemo($0) }) { Label(L("示範模式"), systemImage: "theatermasks") }
                } header: { Text("App") } footer: { Text(L("示範模式用虛構的資料試用介面，不會連接 VPN。")) }
                Section {
                    LabeledContent(L("版本"), value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—")
                    LabeledContent(L("內核"), value: store.version.isEmpty ? "Concord" : "Concord " + store.version)
                    Link(L("原始碼"), destination: URL(string: "https://github.com/Nan7Li/rail")!)
                } header: { Text(L("關於")) } footer: { Text(L("Rail 和它的內核 Concord 都以 GPL-3.0 授權。")) }
            }
            .surface().controlBar()
            .contentMargins(.bottom, 76, for: .scrollContent)
            .navigationTitle(L("更多"))
            .navigationDestination(for: MorePage.self) { $0.view.toolbar(.hidden, for: .tabBar) }
        }
    }

    private var connectingStatus: String {
        let tunnel = session.settings.httpProxy == true ? L("HTTP 代理 + TUN") : "TUN"
        return "\(session.mode.title) · \(tunnel)"
    }

    private func row(_ page: MorePage, _ value: String = "") -> some View {
        HStack(spacing: 14) {
            page.label.labelStyle(.iconOnly).font(.body.weight(.semibold)).frame(width: 38, height: 38).background(Style.iconFill.opacity(0.13), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(page.title).foregroundStyle(Style.text)
                Text(page.purpose).font(.caption).foregroundStyle(Style.quiet).lineLimit(1)
            }
            Spacer(minLength: 8)
            if !value.isEmpty { Text(value).font(.subheadline).foregroundStyle(Style.quiet).lineLimit(1) }
        }
        .padding(.vertical, 2).accessibilityElement(children: .combine)
    }
}

/// The pages of one kind.
private struct CategoryView: View {
    @Environment(Store.self) private var store
    let category: MorePage

    var body: some View {
        List {
            ForEach(category.pages, id: \.self) { page in
                Section {
                    NavigationLink(value: page) {
                        LabeledContent {
                            if let value = status(page) { Text(value).foregroundStyle(Style.quiet).lineLimit(1) }
                        } label: { page.label }
                    }
                } footer: { Text(page.hint) }
            }
        }
            .listSectionSpacing(14)
            .surface()
            .toolbar(.hidden, for: .tabBar)
            .navigationTitle(category.title).navigationBarTitleDisplayMode(.inline)
    }
    private func status(_ page: MorePage) -> String? {
        switch page {
        case .requests: store.connections.isEmpty ? nil : "\(store.connections.count)"
        case .rules: store.rules.isEmpty ? nil : "\(store.rules.count)"
        default: nil
        }
    }
}

/// Like Loon: one address for nodes, one for the direct way, and how long to wait.
private struct DelaySettingsView: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    @State private var draft = DelayTest()

    var body: some View {
        Form {
            Section { address(L("代理測試網址"), $draft.proxy, DelayTest.proxyURL) } header: { Text(L("代理測試網址")) } footer: { Text(L("用來測試節點。用 http 開頭的網址，結果會更快出來。")) }
            Section { address(L("直連測試網址"), $draft.direct, DelayTest.directURL) } header: { Text(L("直連測試網址")) } footer: { Text(L("用來測試不經過節點的網絡。")) }
            Section { Stepper(L("超時：\(draft.seconds) 秒"), value: $draft.seconds, in: 2...15) } footer: { Text(L("超過這個時間還沒有結果，就算超時。每個節點最多試兩次。")) }
            Section {
                Picker(L("統一延遲"), selection: Binding { session.settings.unifiedDelay } set: { new in Task { await session.edit { $0.unifiedDelay = new } } }) { Text(L("跟隨訂閱")).tag(Bool?.none); Text(L("開啟")).tag(Bool?.some(true)); Text(L("關閉")).tag(Bool?.some(false)) }
            } footer: { Text(L("統一延遲會去掉建立連線的時間，讓不同協議的延遲可以互相比較。")) }
            Section { Button(L("恢復預設")) { draft = DelayTest() }.disabled(draft == DelayTest()) }
        }
        .settings(L("延遲測試"))
        .onAppear { draft = store.tests }
        .onDisappear { session.setTests(DelayTest(proxy: clean(draft.proxy, DelayTest.proxyURL), direct: clean(draft.direct, DelayTest.directURL), seconds: draft.seconds)) }
    }
    private func address(_ title: String, _ text: Binding<String>, _ standard: String) -> some View {
        TextField(standard, text: text).keyboardType(.URL).code().accessibilityLabel(title)
    }
    private func clean(_ text: String, _ standard: String) -> String {
        let text = text.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? standard : text.lowercased().hasPrefix("http") ? text : "http://" + text
    }
}
