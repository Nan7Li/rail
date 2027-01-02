import SwiftUI

enum MorePage: String, Hashable, CaseIterable {
    case requests, rules, logs, dns, decrypt, modules, capture, test, probe, diagnostics, sets, automation, mode, resolver, ip, system, routes, tailscale, lists, backup, delay, udp, tls, traffic, ruling, connecting, rewriting, checking, appearance, addressing

    var title: String {
        switch self {
        case .requests: L("請求"); case .rules: L("規則"); case .logs: L("日誌"); case .dns: L("DNS 記錄")
        case .decrypt: L("HTTPS 解密"); case .modules: L("模組"); case .capture: L("抓包")
        case .test: L("網絡測試"); case .probe: L("分流探測"); case .diagnostics: L("網絡診斷")
        case .sets: L("規則集"); case .automation: L("自動切換"); case .mode: L("代理模式"); case .resolver: "DNS"; case .ip: "IPv6"; case .system: L("路由系統服務"); case .routes: L("VPN 路由"); case .tailscale: "Tailscale"; case .udp: "UDP"; case .tls: L("TLS 指紋")
        case .lists: L("地理資料庫"); case .backup: L("備份與還原"); case .delay: L("延遲測試")
        case .traffic: L("流量記錄"); case .ruling: L("規則與分流"); case .connecting: L("連接方式"); case .rewriting: L("抓包與改寫"); case .checking: L("檢查網絡"); case .appearance: L("外觀"); case .addressing: L("DNS 與路由")
        }
    }
    /// What this page is for, in words a first visit can use.
    var purpose: String {
        switch self {
        case .tailscale: L("一邊用代理，一邊連到自己的裝置。")
        case .connecting: L("怎樣接上 VPN，要不要自動連接。")
        case .addressing: L("域名怎樣查詢，哪些地址不經過 VPN。")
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
        case .traffic: "chart.bar.xaxis"; case .ruling: "signpost.right.and.left"; case .connecting: "network"; case .rewriting: "wand.and.stars"; case .checking: "stethoscope"; case .appearance: "paintbrush"; case .addressing: "globe.asia.australia"
        }
    }
    /// What is inside a page that only leads to others.
    var pages: [MorePage] {
        switch self {
        case .traffic: [.requests, .dns, .logs]
        case .ruling: [.rules, .sets, .probe, .lists]
        case .connecting: [.mode, .automation, .udp, .tls]
        case .addressing: [.resolver, .ip, .routes, .system]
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
    /// What an engineer may type to find it. These are names from configurations, so they are the same in every language.
    private var terms: String {
        switch self {
        case .mode: "TUN HTTP proxy port mixed-port 7890"; case .automation: "failover fallback SSID Wi-Fi"; case .udp: "QUIC STUN WebRTC"; case .tls: "uTLS client-fingerprint REALITY"
        case .resolver: "fake-ip DoH DoT nameserver hosts hijack"; case .ip: "AAAA"; case .routes: "bypass CIDR route-exclude"; case .system: "includeAllNetworks APNs VoLTE"
        case .rules: "rule"; case .sets: "rule-provider mrs yaml"; case .lists: "GeoIP GeoSite ASN mmdb"; case .decrypt: "MITM CA"; case .requests: "connections"; case .logs: "log debug"
        case .delay: "url-test unified-delay timeout"; case .connecting: "on-demand allow-lan"; case .addressing: "sniffer SNI"; case .traffic: "log-level"
        default: ""
        }
    }
    /// Settings that are a part of a page, so that the search leads to them too.
    private var parts: [String] {
        switch self {
        case .connecting: [L("自動連接"), L("模式"), L("允許區域網連接"), L("切換節點時關閉連線")]
        case .addressing: [L("識別連線的域名（SNI）")]
        case .traffic: [L("日誌級別")]
        case .mode: [L("本機端口")]
        case .resolver: [L("返回真實 IP"), L("真實 IP 的域名"), L("域名映射"), L("DNS 劫持")]
        case .udp: [L("直連時丟棄 STUN"), L("UDP 回落策略"), L("阻擋 QUIC")]
        case .routes: [L("繞過路由"), L("隱藏 VPN 圖標")]
        case .delay: [L("統一延遲")]
        default: []
        }
    }
    /// What to show under a page that was found: the setting inside it, or else what the page is for. Nil when nothing fits.
    func found(_ text: String) -> String? {
        if let part = parts.first(where: { $0.localizedCaseInsensitiveContains(text) }) { return part }
        return [title, purpose, terms].contains { $0.localizedCaseInsensitiveContains(text) } ? purpose : nil
    }
    /// A number that is live, or a setting that is not as it came. What is as usual stays quiet.
    @MainActor func value(_ session: Session, _ store: Store) -> String? {
        let settings = session.settings
        switch self {
        case .requests: return store.connections.isEmpty ? nil : "\(store.connections.count)"
        case .rules: return store.rules.isEmpty ? nil : "\(store.rules.count)"
        case .mode: return settings.httpProxy == true ? L("HTTP 代理 + TUN") : "TUN"
        case .automation: return session.automation.failover.on || !session.automation.scenes.isEmpty ? L("開啟") : nil
        case .udp: return settings.udpFallback?.rawValue.uppercased()
        case .tls: return settings.fingerprint.map { FingerprintView.name($0) }
        case .resolver: return settings.usedDNS == nil ? nil : L("自己的")
        case .ip: return settings.ipv6.map { IPView.name($0) }
        case .routes: return settings.routes.flatMap { $0.bypass.isEmpty ? nil : L("繞過 \($0.bypass.count) 項") }
        case .system: return settings.routes?.system == true ? L("開啟") : nil
        case .tailscale: return settings.tailscaleOn == true ? L("已開啟") : L("關閉")
        case .appearance: return Tones.title(Paint.shared.accent)
        default: return nil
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
        case .connecting: ConnectingView(); case .addressing: ConnectingView(page: .addressing); case .appearance: AppearanceView()
        case .traffic, .ruling, .rewriting, .checking: CategoryView(category: self)
        }
    }
}

/// Every box says in plain words what it is for, and leads to a page that explains its settings.
/// The ovals in it go straight to one of them, by its exact name and with its value.
struct MoreView: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    @State private var search = ""

    var body: some View {
        @Bindable var session = session
        NavigationStack(path: $session.morePath) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.gap) {
                    if search.isEmpty { boxes } else { results }
                }
                .padding(.horizontal, Space.page).padding(.top, 8).padding(.bottom, 24)
            }
            .controlBar()
            .background(Style.page.ignoresSafeArea())
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: L("搜尋設定，例如 DNS 或端口")).autocorrectionDisabled().textInputAutocapitalization(.never)
            .navigationTitle(L("更多"))
            .navigationDestination(for: MorePage.self) { $0.view.toolbar(.hidden, for: .tabBar) }
        }
    }

    @ViewBuilder private var boxes: some View {
        header(L("日常使用"))
        ForEach([MorePage.ruling, .traffic, .checking], id: \.self) { CategoryBox(category: $0) }
        header(L("設定"), L("預設就能用，不確定就不用改。"))
        ForEach([MorePage.connecting, .addressing, .rewriting, .tailscale], id: \.self) { CategoryBox(category: $0) }
        header("App")
        VStack(spacing: 0) {
            link(.appearance)
            Divider()
            link(.backup)
            Divider()
            Toggle(isOn: Binding { session.isDemo } set: { session.setDemo($0) }) { Label { Text(L("示範模式")) } icon: { Image(systemName: "theatermasks").foregroundStyle(Style.icon) } }
                .tint(Style.toggle).frame(minHeight: 50)
        }
        .padding(.horizontal, Space.page).card(Radius.widget)
        note(L("示範模式用虛構的資料試用介面，不會連接 VPN。"))
        header(L("關於"))
        VStack(spacing: 0) {
            LabeledContent(L("版本"), value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—").frame(minHeight: 50)
            Divider()
            LabeledContent(L("內核"), value: store.version.isEmpty ? "Concord" : "Concord " + store.version).frame(minHeight: 50)
            Divider()
            Link(L("原始碼"), destination: URL(string: "https://github.com/Nan7Li/rail")!).frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
        }
        .padding(.horizontal, Space.page).card(Radius.widget)
        note(L("Rail 和它的內核 Concord 都以 GPL-3.0 授權。"))
    }

    @ViewBuilder private var results: some View {
        let text = search.trimmingCharacters(in: .whitespaces)
        let found = MorePage.allCases.compactMap { page in page.found(text).map { (page: page, text: $0) } }
        if found.isEmpty { Text(L("找不到這個設定")).font(.subheadline).foregroundStyle(Style.quiet).padding(.horizontal, Space.page) }
        ForEach(found, id: \.page) { item in
            NavigationLink(value: item.page) { PageRow(page: item.page, text: item.text, value: item.page.value(session, store)).padding(Space.card).card(Radius.widget) }.buttonStyle(.plain)
        }
    }

    private func header(_ title: String, _ hint: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.headline).foregroundStyle(Style.text).accessibilityAddTraits(.isHeader)
            if let hint { Text(hint).font(.footnote).foregroundStyle(Style.quiet) }
        }
        .padding(.horizontal, Space.page).padding(.top, 10)
    }
    private func note(_ text: String) -> some View { Text(text).font(.footnote).foregroundStyle(Style.quiet).padding(.horizontal, Space.page) }
    private func link(_ page: MorePage) -> some View {
        NavigationLink(value: page) {
            HStack {
                page.label
                Spacer(minLength: 8)
                if let value = page.value(session, store) { Text(value).foregroundStyle(Style.quiet) }
                Chevron()
            }
            .frame(minHeight: 50).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

private struct Chevron: View {
    var body: some View { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Style.faint).accessibilityHidden(true) }
}

/// A page with its sign, what it is for and what is set.
private struct PageRow: View {
    let page: MorePage
    let text: String
    var value: String?
    /// A list draws its own.
    var chevron = true
    var body: some View {
        HStack(spacing: 14) {
            page.label.labelStyle(.iconOnly).font(.body.weight(.semibold)).frame(width: 38, height: 38).background(Style.iconFill.opacity(0.13), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(page.title).font(.body.weight(.medium)).foregroundStyle(Style.text)
                if !text.isEmpty { Text(text).font(.footnote).foregroundStyle(Style.quiet).lineLimit(2).multilineTextAlignment(.leading) }
            }
            Spacer(minLength: 8)
            if let value { Text(value).font(.subheadline).foregroundStyle(Style.quiet).lineLimit(1) }
            if chevron { Chevron() }
        }
        .contentShape(.rect).accessibilityElement(children: .combine)
    }
}

private struct CategoryBox: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    let category: MorePage
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            NavigationLink(value: category) { PageRow(page: category, text: category.purpose, value: category.value(session, store)) }.buttonStyle(.plain)
            if !category.pages.isEmpty {
                Flow { ForEach(category.pages, id: \.self) { page in chip(page) } }
            }
        }
        .padding(Space.page).frame(maxWidth: .infinity, alignment: .leading).card(Radius.widget)
    }
    private func chip(_ page: MorePage) -> some View {
        NavigationLink(value: page) {
            HStack(spacing: 5) {
                Text(page.title).foregroundStyle(Style.text)
                if let value = page.value(session, store) { Text(value).foregroundStyle(Style.accent).monospacedDigit() }
            }
            .font(.subheadline).lineLimit(1).padding(.horizontal, 13).frame(height: 38).background(Style.tile, in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.plain).accessibilityElement(children: .combine)
    }
}

/// Lays out from left to right and goes on in the next row when one is full.
private struct Flow: Layout {
    private let gap: CGFloat = 8
    private func places(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, wide: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + size.width > width { x = 0; y += row + gap; row = 0 }
            points.append(CGPoint(x: x, y: y))
            x += size.width + gap; row = max(row, size.height); wide = max(wide, x - gap)
        }
        return (points, CGSize(width: wide, height: y + row))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { places(proposal.width ?? .infinity, subviews).size }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, point) in zip(subviews, places(bounds.width, subviews).points) {
            view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }
}

/// The pages of one kind, each with what it is for.
private struct CategoryView: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    @State private var busy = false
    let category: MorePage

    var body: some View {
        List {
            Section {
                ForEach(category.pages, id: \.self) { page in
                    NavigationLink(value: page) { PageRow(page: page, text: page.hint, value: page.value(session, store), chevron: false) }
                }
            } footer: { Text(category.purpose) }
            if category == .traffic {
                Section {
                    Picker(L("日誌級別"), selection: Binding { session.settings.logLevel } set: { new in busy = true; Task { await session.edit { $0.logLevel = new }; busy = false } }) {
                        Text(L("跟隨訂閱")).tag(String?.none)
                        ForEach(["silent", "error", "warning", "info", "debug"], id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                    .disabled(busy)
                }
            }
        }
        .surface()
        .toolbar(.hidden, for: .tabBar)
        .navigationTitle(category.title).navigationBarTitleDisplayMode(.inline)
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
