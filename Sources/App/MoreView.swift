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
    @State private var busy = false

    var body: some View {
        @Bindable var session = session
        NavigationStack(path: $session.morePath) {
            List {
                Section {
                    Picker(L("模式"), selection: Binding { session.mode } set: { mode in Task { await session.set(.mode(mode)) } }) {
                        ForEach(RunMode.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .disabled(session.isWorking)
                    link(.mode, session.settings.httpProxy == true ? L("HTTP 代理 + TUN") : "TUN")
                    link(.udp, session.settings.udpFallback?.rawValue.uppercased() ?? L("繼續匹配規則"))
                    link(.tls, FingerprintView.name(session.settings.fingerprint))
                    Toggle(L("自動連接"), isOn: Binding { session.vpn.onDemand } set: { on in Task { await session.setOnDemand(on) } })
                        .disabled(session.isDemo || session.vpn.status == .invalid)
                    link(.automation, session.automation.failover.on || !session.automation.scenes.isEmpty ? L("開啟") : L("關閉"))
                    link(.tailscale, session.settings.tailscaleOn == true ? L("已開啟") : L("關閉"))
                } header: { Text(L("連線")) } footer: { Text(L("自動連接會在有網絡時接上 VPN，要先手動連接過一次才能開啟。")) }
                Section {
                    link(.rules, count: store.rules.count)
                    link(.sets)
                    link(.resolver, session.settings.usedDNS == nil ? L("跟隨訂閱") : L("自己的"))
                    link(.probe)
                    link(.lists)
                    Toggle(L("識別連線的域名（SNI）"), isOn: extra(\.sniff)).disabled(busy)
                } header: { Text(L("分流")) } footer: { Text(L("只有 IP 的連線，也能按域名規則分流。")) }
                Section {
                    link(.routes, session.settings.routes.map { $0.bypass.isEmpty ? "" : L("繞過 \($0.bypass.count) 項") } ?? "")
                    link(.ip, IPView.name(session.settings.ipv6))
                    link(.system, session.settings.routes?.system == true ? L("開啟") : L("關閉"))
                    Toggle(L("切換節點時關閉連線"), isOn: extra(\.closeOnSwitch)).disabled(busy)
                    Toggle(L("允許區域網連接"), isOn: Binding { (store.isOnline ? store.config?.allowLan : session.settings.allowLan) ?? false } set: { on in
                        Task { await session.set(.allowLan(on, port: session.settings.localPort, stays: session.settings.httpProxy == true)) }
                    })
                } header: { Text(L("路由")) } footer: { Text(L("同一個網絡裡的其他裝置，可以經過這部手機上網。")) }
                Section {
                    link(.requests, count: store.connections.count)
                    link(.dns)
                    link(.logs)
                    Picker(L("日誌級別"), selection: Binding { session.settings.logLevel } set: { new in change { $0.logLevel = new } }) {
                        Text(L("跟隨訂閱")).tag(String?.none)
                        ForEach(["silent", "error", "warning", "info", "debug"], id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                    .disabled(busy)
                } header: { Text(L("觀測")) }
                Section {
                    link(.diagnostics)
                    link(.test)
                    link(.delay)
                } header: { Text(L("診斷")) }
                Section {
                    link(.capture)
                    link(.decrypt)
                    link(.modules)
                } header: { Text(L("進階")) }
                Section {
                    NavigationLink(value: MorePage.appearance) { MorePage.appearance.label.badge(Tones.title(Paint.shared.accent)) }
                    NavigationLink(value: MorePage.backup) { MorePage.backup.label }
                } header: { Text("App") }
                Section {
                    Toggle(isOn: Binding { session.isDemo } set: { session.setDemo($0) }) { Label(L("示範模式"), systemImage: "theatermasks") }
                } footer: { Text(L("示範模式用虛構的資料試用介面，不會連接 VPN。")) }
                Section {
                    LabeledContent(L("版本"), value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—")
                    LabeledContent(L("內核"), value: store.version.isEmpty ? "Concord" : "Concord " + store.version)
                    Link(L("原始碼"), destination: URL(string: "https://github.com/Nan7Li/rail")!)
                } header: { Text(L("關於")) } footer: { Text(L("Rail 和它的內核 Concord 都以 GPL-3.0 授權。")) }
            }
            .listSectionSpacing(18)
            .surface().controlBar()
            .contentMargins(.bottom, 76, for: .scrollContent)
            .navigationTitle(L("更多"))
            .navigationDestination(for: MorePage.self) { $0.view.toolbar(.hidden, for: .tabBar) }
        }
    }

    private func link(_ page: MorePage, _ value: String = "", count: Int? = nil) -> some View {
        NavigationLink(value: page) {
            LabeledContent {
                if let count { Text("\(count)").foregroundStyle(Style.quiet).monospacedDigit() }
                else if !value.isEmpty { Text(value).foregroundStyle(Style.quiet).lineLimit(1) }
            } label: { page.label }
        }
    }

    private func extra(_ key: WritableKeyPath<CoreSettings.Extra, Bool>) -> Binding<Bool> {
        Binding { session.settings.extra?[keyPath: key] ?? false } set: { on in change { var extra = $0.extra ?? .init(); extra[keyPath: key] = on; $0.extra = extra } }
    }

    private func change(_ action: @escaping (inout CoreSettings) -> Void) {
        busy = true
        Task { await session.edit(action); busy = false }
    }
}

/// The pages of one kind.
private struct CategoryView: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    let category: MorePage

    var body: some View {
        List {
            Section {
                ForEach(category.pages, id: \.self) { page in
                    NavigationLink(value: page) { page.label.badge(count(page)) }
                }
            }
        }
            .surface()
            .toolbar(.hidden, for: .tabBar)
            .navigationTitle(category.title).navigationBarTitleDisplayMode(.inline)
    }
    private func count(_ page: MorePage) -> Int { page == .requests ? store.connections.count : page == .rules ? store.rules.count : 0 }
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
