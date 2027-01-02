import SwiftUI

enum MorePage: String, Hashable, CaseIterable {
    case requests, rules, logs, dns, decrypt, modules, capture, test, probe, diagnostics, sets, automation, network, system, routes, tailscale, lists, backup, delay, udp, tls, traffic, ruling, connecting, rewriting, checking

    var title: String {
        switch self {
        case .requests: L("請求"); case .rules: L("規則"); case .logs: L("日誌"); case .dns: L("DNS 記錄")
        case .decrypt: L("HTTPS 解密"); case .modules: L("模組"); case .capture: L("抓包")
        case .test: L("網絡測試"); case .probe: L("分流探測"); case .diagnostics: L("網絡診斷")
        case .sets: L("規則集"); case .automation: L("自動切換"); case .network: L("網絡設定"); case .system: L("路由系統服務"); case .routes: L("VPN 路由"); case .tailscale: "Tailscale"; case .udp: "UDP"; case .tls: L("TLS 指紋")
        case .lists: L("地理資料庫"); case .backup: L("備份與還原"); case .delay: L("延遲測試")
        case .traffic: L("流量記錄"); case .ruling: L("規則與分流"); case .connecting: L("連接方式"); case .rewriting: L("抓包與改寫"); case .checking: L("檢查網絡")
        }
    }
    private var icon: String {
        switch self {
        case .requests: "arrow.left.arrow.right"; case .rules: "list.bullet"; case .logs: "text.alignleft"; case .dns: "text.magnifyingglass"
        case .decrypt: "lock.open"; case .modules: "puzzlepiece.extension"; case .capture: "dot.radiowaves.left.and.right"
        case .test: "bolt"; case .probe: "signpost.right"; case .diagnostics: "stethoscope"
        case .sets: "books.vertical"; case .automation: "arrow.triangle.2.circlepath"; case .network: "network"; case .system: "iphone"; case .routes: "arrow.triangle.branch"; case .tailscale: "circle.grid.3x3"; case .udp: "paperplane"; case .tls: "touchid"
        case .lists: "map"; case .backup: "externaldrive"; case .delay: "timer"
        case .traffic: "chart.bar.xaxis"; case .ruling: "signpost.right.and.left"; case .connecting: "network"; case .rewriting: "wand.and.stars"; case .checking: "stethoscope"
        }
    }
    /// What is inside a page that only leads to others.
    var pages: [MorePage] {
        switch self {
        case .traffic: [.requests, .dns, .logs]
        case .ruling: [.rules, .sets, .probe, .lists]
        case .connecting: [.automation, .network, .udp, .tls, .routes, .system]
        case .rewriting: [.capture, .decrypt, .modules]
        case .checking: [.diagnostics, .test, .delay]
        default: []
        }
    }
    var hint: String {
        switch self {
        case .requests: L("哪些連線正在使用，各走哪個節點。"); case .dns: L("查詢過的域名和結果。"); case .logs: L("內核的運行記錄。")
        case .rules: L("正在使用的規則和命中次數。"); case .sets: L("加入自己的規則集。"); case .probe: L("查一個網站會符合哪條規則。"); case .lists: L("按國家和網站分流用的資料。")
        case .automation: L("節點失效或換了網絡時，自動換節點。"); case .network: L("DNS、IPv6、端口和日誌級別。"); case .routes: L("哪些地址不經過 VPN。"); case .system: L("系統服務是否經過 VPN，一般不用改。")
        case .udp: L("QUIC、STUN，以及節點不支援 UDP 時怎麼辦。"); case .tls: L("節點的 TLS 連線看起來像哪個瀏覽器。")
        case .capture: L("查看 App 發出的請求。"); case .decrypt: L("安裝證書後才能看到 HTTPS 的內容。"); case .modules: L("用模組修改請求和網頁。")
        case .diagnostics: L("連不上網時，找出是哪一步出錯。"); case .test: L("查看出口 IP，測試常用網站。"); case .delay: L("測速用的網址和超時時間。")
        default: ""
        }
    }
    var label: some View { Label(title, systemImage: icon) }

    @MainActor @ViewBuilder var view: some View {
        switch self {
        case .requests: RequestsView(); case .rules: RulesView(); case .logs: LogsView(); case .dns: DNSLogView()
        case .decrypt: DecryptView(); case .modules: ModulesView(); case .capture: CaptureView()
        case .test: TestView(); case .probe: ProbeView(); case .diagnostics: DiagnosticsView()
        case .sets: RuleSetsView(); case .automation: AutomationView(); case .network: NetworkView(); case .system: SystemRoutesView(); case .routes: RoutesView(); case .tailscale: TailscaleView(); case .udp: UDPView(); case .tls: FingerprintView()
        case .lists: ListsView(); case .backup: BackupView(); case .delay: DelaySettingsView()
        case .traffic, .ruling, .connecting, .rewriting, .checking: CategoryView(category: self)
        }
    }
}

struct MoreView: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    @AppStorage("look") private var look = Look.system

    var body: some View {
        @Bindable var session = session
        NavigationStack(path: $session.morePath) {
            List {
                Section {
                    NavigationLink(value: MorePage.tailscale) { row(.tailscale, session.settings.tailscaleOn == true ? L("已開啟") : L("一邊用代理，一邊連到自己的裝置")) }
                }
                Section {
                    ForEach([MorePage.traffic, .ruling, .connecting, .rewriting, .checking], id: \.self) { page in
                        NavigationLink(value: page) { row(page, page.pages.map(\.title).joined(separator: "、")) }
                    }
                }
                Section {
                    Picker(selection: $look) { ForEach(Look.allCases, id: \.self) { Text($0.title) } } label: { Label(L("外觀"), systemImage: "circle.lefthalf.filled") }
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
            .navigationTitle(L("更多"))
            .navigationDestination(for: MorePage.self) { $0.view }
        }
    }
    private func row(_ page: MorePage, _ hint: String) -> some View {
        HStack(spacing: 14) {
            page.label.labelStyle(.iconOnly).font(.body.weight(.semibold)).foregroundStyle(Style.accent).frame(width: 38, height: 38).background(Style.fill.opacity(0.13), in: .circle)
            VStack(alignment: .leading, spacing: 2) { Text(page.title).foregroundStyle(Style.text); Text(hint).font(.caption).foregroundStyle(Style.quiet).lineLimit(1) }
        }
        .padding(.vertical, 2).accessibilityElement(children: .combine)
    }
}

/// The pages of one kind.
private struct CategoryView: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    let category: MorePage
    @State private var busy = false
    /// The user wants the HTTP proxy, but its port could not be opened.
    @State private var failed = false

    var body: some View {
        List {
            if category == .connecting {
                Section {
                    Toggle(L("自動連接"), isOn: Binding { session.vpn.onDemand } set: { on in Task { await session.setOnDemand(on) } }).disabled(session.isDemo || session.vpn.status == .invalid)
                } footer: { Text(L("自動連接會在有網絡時接上 VPN，要先手動連接過一次才能開啟。")) }
                Section {
                    Picker(L("代理模式"), selection: Binding { session.settings.httpProxy ?? false } set: { on in
                        var next = session.settings
                        next.httpProxy = on ? true : nil
                        busy = true
                        Task { _ = await session.setSettings(next); await check(); busy = false }
                    }) { Text("TUN").tag(false); Text(L("HTTP 代理 + TUN")).tag(true) }
                    .disabled(busy)
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        if failed { Text(L("端口 \(String(session.settings.localPort)) 打不開，可能被其他 App 佔用，現在只用 TUN。可以在「網絡設定」換一個端口。")).foregroundStyle(Style.bad) }
                        Text(L("TUN 接管所有流量。加上 HTTP 代理後，網頁等 HTTP 連線直接把域名交給 Rail，其他流量仍走 TUN；有些 App 看到代理會拒絕使用。"))
                    }
                }
                Section {
                    Toggle(L("允許區域網連接"), isOn: Binding { (store.isOnline ? store.config?.allowLan : session.settings.allowLan) ?? false } set: { on in
                        Task { await session.set(.allowLan(on, port: session.settings.localPort, stays: session.settings.httpProxy == true)) }
                    })
                } footer: { Text(L("同一個網絡裡的其他裝置，可以經過這部手機上網。")) }
            }
            ForEach(category.pages, id: \.self) { page in
                Section { NavigationLink(value: page) { page.label.badge(count(page)) } } footer: { Text(page.hint) }
            }
        }
        .listSectionSpacing(14)
        .surface()
        .navigationTitle(category.title).navigationBarTitleDisplayMode(.inline)
        .task(id: store.status) { await check() }
    }
    private func check() async {
        guard category == .connecting, !session.isDemo, store.isOnline, session.settings.httpProxy == true else { failed = false; return }
        if let port = try? await store.api.httpProxy() { failed = port == 0 }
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
