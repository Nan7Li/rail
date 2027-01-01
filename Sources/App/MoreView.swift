import SwiftUI

enum MorePage: String, Hashable, CaseIterable {
    case requests, rules, logs, dns, decrypt, modules, capture, test, probe, diagnostics, sets, automation, network, system, routes, tailscale, lists, backup

    var title: String {
        switch self {
        case .requests: L("請求"); case .rules: L("規則"); case .logs: L("日誌"); case .dns: L("DNS 記錄")
        case .decrypt: L("HTTPS 解密"); case .modules: L("模組"); case .capture: L("抓包")
        case .test: L("網絡測試"); case .probe: L("分流探測"); case .diagnostics: L("網絡診斷")
        case .sets: L("規則集"); case .automation: L("自動切換"); case .network: L("網絡設定"); case .system: L("路由系統服務"); case .routes: L("VPN 路由"); case .tailscale: "Tailscale"
        case .lists: L("地理資料庫"); case .backup: L("備份與還原")
        }
    }
    private var icon: String {
        switch self {
        case .requests: "arrow.left.arrow.right"; case .rules: "list.bullet"; case .logs: "text.alignleft"; case .dns: "text.magnifyingglass"
        case .decrypt: "lock.open"; case .modules: "puzzlepiece.extension"; case .capture: "dot.radiowaves.left.and.right"
        case .test: "bolt"; case .probe: "signpost.right"; case .diagnostics: "stethoscope"
        case .sets: "books.vertical"; case .automation: "arrow.triangle.2.circlepath"; case .network: "network"; case .system: "iphone"; case .routes: "arrow.triangle.branch"; case .tailscale: "circle.grid.3x3"
        case .lists: "map"; case .backup: "externaldrive"
        }
    }
    var label: some View { Label(title, systemImage: icon) }

    @MainActor @ViewBuilder var view: some View {
        switch self {
        case .requests: RequestsView(); case .rules: RulesView(); case .logs: LogsView(); case .dns: DNSLogView()
        case .decrypt: DecryptView(); case .modules: ModulesView(); case .capture: CaptureView()
        case .test: TestView(); case .probe: ProbeView(); case .diagnostics: DiagnosticsView()
        case .sets: RuleSetsView(); case .automation: AutomationView(); case .network: NetworkView(); case .system: SystemRoutesView(); case .routes: RoutesView(); case .tailscale: TailscaleView()
        case .lists: ListsView(); case .backup: BackupView()
        }
    }
}

struct MoreView: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    @AppStorage("look") private var look = Look.system
    @AppStorage("testURL") private var testURL = ""

    var body: some View {
        @Bindable var session = session
        NavigationStack(path: $session.morePath) {
            List {
                Section(L("查看")) {
                    NavigationLink(value: MorePage.requests) { MorePage.requests.label.badge(store.connections.count) }
                    NavigationLink(value: MorePage.rules) { MorePage.rules.label.badge(store.rules.count) }
                    links([.logs, .dns])
                }
                Section {
                    Toggle(L("自動連接"), isOn: Binding { session.vpn.onDemand } set: { on in Task { await session.setOnDemand(on) } }).disabled(session.isDemo || session.vpn.status == .invalid)
                    Toggle(L("允許區域網連接"), isOn: Binding { (store.isOnline ? store.config?.allowLan : session.settings.allowLan) ?? false } set: { on in
                        Task { await session.set(.allowLan(on, port: session.settings.port ?? CoreSettings.lanPort)) }
                    })
                    links([.network, .system, .routes, .automation, .tailscale])
                } header: { Text(L("網絡")) } footer: { Text(L("自動連接會在有網絡時接上 VPN，要先手動連接過一次才能開啟。")) }
                Section(L("規則與抓包")) { links([.sets, .decrypt, .modules, .capture, .lists]) }
                Section(L("工具")) { links([.test, .probe, .diagnostics, .backup]) }
                Section {
                    Picker(L("外觀"), selection: $look) { ForEach(Look.allCases, id: \.self) { Text($0.title) } }
                    LabeledContent(L("測速網址")) {
                        TextField(Session.defaultTestURL, text: $testURL).multilineTextAlignment(.trailing)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .onSubmit {
                                if !testURL.isEmpty, !testURL.lowercased().hasPrefix("http") { testURL = "https://" + testURL }
                                session.setTestURL()
                            }
                    }
                    Toggle(L("示範模式"), isOn: Binding { session.isDemo } set: { session.setDemo($0) })
                } header: { Text("App") } footer: { Text(L("示範模式用虛構的資料試用介面，不會連接 VPN。")) }
                Section {
                    LabeledContent(L("版本"), value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—")
                    LabeledContent(L("內核"), value: store.version.isEmpty ? "Concord" : "Concord " + store.version)
                    Link(L("原始碼"), destination: URL(string: "https://github.com/Nan7Li/rail")!)
                } header: { Text(L("關於")) } footer: { Text(L("Rail 和它的內核 Concord 都以 GPL-3.0 授權。")) }
            }
            .surface()
            .navigationTitle(L("更多"))
            .navigationDestination(for: MorePage.self) { $0.view }
        }
    }
    private func links(_ pages: [MorePage]) -> some View { ForEach(pages, id: \.self) { page in NavigationLink(value: page) { page.label } } }
}
