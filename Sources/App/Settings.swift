import SwiftUI
import UniformTypeIdentifiers

extension View {
    func settings(_ title: String) -> some View {
        surface().navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
    func code() -> some View { font(.footnote.monospaced()).textInputAutocapitalization(.never).autocorrectionDisabled() }
}
func words(_ text: String) -> [String] { text.split(whereSeparator: { $0.isWhitespace || $0 == "," }).map(String.init) }

// MARK: Rule sets

struct RuleSetsView: View {
    @Environment(Session.self) private var session
    @Environment(Library.self) private var library
    @State private var editing: RuleSet?

    var body: some View {
        List {
            Section {
                ForEach(library.sets) { set in
                    HStack {
                        Button { editing = set } label: {
                            VStack(alignment: .leading, spacing: 4) { Text(set.name); Tag(text: set.target, color: Outbound(target: set.target).color) }
                                .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        Toggle(set.name, isOn: Binding { set.on } set: { on in var new = set; new.on = on; save(new) }).labelsHidden()
                    }
                }
                .onDelete { rows in var sets = library.sets; sets.remove(atOffsets: rows); store(sets) }
                .onMove { from, to in var sets = library.sets; sets.move(fromOffsets: from, toOffset: to); store(sets) }
                if library.sets.isEmpty { Text(L("還沒有加入規則集")).foregroundStyle(Style.quiet) }
            } header: { Text(L("使用中")) } footer: { Text(L("對所有配置有效，優先於訂閱自己的規則，排在上面的先比對。目標代理組不在某個配置裡時會略過。")) }
            Section(L("目錄")) {
                ForEach(RuleSet.catalog.filter { item in !library.sets.contains { $0.id == item.id } }) { item in
                    Button { var new = item; if new.target.isEmpty { new.target = targets.first ?? "DIRECT" }; editing = new } label: {
                        HStack { Text(item.name); Spacer(); Image(systemName: "plus.circle").foregroundStyle(Style.accent) }.contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                Button(L("自訂規則集"), systemImage: "square.and.pencil") { editing = RuleSet(id: String(UUID().uuidString.prefix(8)).lowercased(), name: "", behavior: .classical, format: "yaml", payload: "", target: targets.first ?? "DIRECT") }
            }
        }
        .settings(L("規則集"))
        .toolbar { EditButton() }
        .sheet(item: $editing) { set in RuleSetEditor(set: set, targets: targets) { save($0) } }
    }

    private var targets: [String] { session.store.snapshot.visibleGroups(mode: .rule).map(\.name) + ["DIRECT", "REJECT"] }
    private func save(_ set: RuleSet) {
        var sets = library.sets
        if let index = sets.firstIndex(where: { $0.id == set.id }) { sets[index] = set } else { sets.append(set) }
        store(sets)
    }
    private func store(_ sets: [RuleSet]) { Task { await session.change { try library.setSets(sets) } } }
}

private struct RuleSetEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var set: RuleSet
    let targets: [String]
    let save: (RuleSet) -> Void
    @State private var online = false

    var body: some View {
        let known = RuleSet.catalog.contains { $0.id == set.id }
        NavigationStack {
            SheetForm {
                Section {
                    if known { LabeledContent(L("名稱"), value: set.name) } else { TextField(L("名稱"), text: $set.name) }
                    Picker(L("出口"), selection: $set.target) { ForEach(targets.contains(set.target) ? targets : [set.target] + targets, id: \.self) { Text($0) } }
                } footer: { if targets.count <= 2 { Text(L("連接後才能選代理組。")) } }
                if !known {
                    Section {
                        Picker(L("來源"), selection: $online) { Text(L("自己寫")).tag(false); Text(L("網址")).tag(true) }
                        Picker(L("類型"), selection: $set.behavior) { Text("domain").tag(RuleSet.Behavior.domain); Text("ipcidr").tag(RuleSet.Behavior.ipcidr); Text("classical").tag(RuleSet.Behavior.classical) }
                        if online {
                            TextField("https://", text: Binding { set.url ?? "" } set: { set.url = $0 }, axis: .vertical).keyboardType(.URL).code()
                            Picker(L("格式"), selection: $set.format) { ForEach(set.behavior == .classical ? ["yaml", "text"] : ["mrs", "yaml", "text"], id: \.self) { Text($0) } }
                        } else {
                            TextEditor(text: Binding { set.payload ?? "" } set: { set.payload = $0 }).code().frame(minHeight: 140).accessibilityLabel(L("規則內容"))
                        }
                    } footer: {
                        if !online {
                            Text(verbatim: set.behavior == .domain ? "+.example.com\nwww.example.org" : set.behavior == .ipcidr ? "192.0.2.0/24" : "DOMAIN-SUFFIX,example.com\nIP-CIDR,192.0.2.0/24,no-resolve").font(.caption.monospaced())
                        }
                    }
                }
            }
            .navigationTitle(L("規則集")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("取消")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("儲存")) {
                        if !known { if online { set.payload = nil } else { set.url = nil } }
                        save(set); dismiss()
                    }
                    .disabled(set.name.isEmpty || (!known && (online ? URL(string: set.url ?? "")?.host() == nil : (set.payload ?? "").isEmpty)))
                }
            }
            .onAppear { online = set.url != nil }
            .onChange(of: set.behavior) { if set.behavior == .classical, set.format == "mrs" { set.format = "yaml" } }
        }
    }
}

// MARK: Automation

struct AutomationView: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    @State private var draft = Automation()
    @State private var status: AutomationStatus?
    @State private var wifi = ""

    var body: some View {
        Form {
            Section {
                Toggle(L("節點故障時自動切換"), isOn: $draft.failover.on)
                if draft.failover.on {
                    Picker(L("代理組"), selection: $draft.failover.group) {
                        Text(L("跟隨主要代理組")).tag("")
                        ForEach(names(draft.failover.group), id: \.self) { Text($0).tag($0) }
                    }
                    Stepper(L("連續失敗 \(draft.failover.threshold) 次後切換"), value: $draft.failover.threshold, in: 2...10)
                    Picker(L("檢查間隔"), selection: $draft.failover.interval) { ForEach([30, 60, 120, 300], id: \.self) { Text(L("\($0) 秒")).tag($0) } }
                    Picker(L("切換後至少保留"), selection: $draft.failover.cooldown) { ForEach([60, 300, 900, 3600], id: \.self) { Text(L("\($0 / 60) 分鐘")).tag($0) } }
                }
            } header: { Text(L("智能故障轉移")) } footer: { Text(L("App 關閉時也會運作。目前節點連不上時，會測試同組其他節點，換到最快的一個。檢查越頻繁越耗電。")) }
            if let events = status?.events, !events.isEmpty {
                Section(L("切換記錄")) {
                    ForEach(events) { event in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(event.previous) → \(event.selected)").font(.subheadline)
                                Text("\(event.group) · \(Date(timeIntervalSince1970: Double(event.time)).formatted(date: .numeric, time: .shortened))").font(.caption).foregroundStyle(Style.quiet)
                            }
                            Spacer()
                            if event.reverted { Tag(text: L("已還原")) } else { Button(L("還原")) { revert(event) }.buttonStyle(.borderless).font(.subheadline) }
                        }
                    }
                }
            }
            scene(.wifi, L("切換到 Wi-Fi 時"))
            scene(.cellular, L("切換到行動網絡時"))
            if let problem = status?.sceneProblem, !problem.isEmpty { Text(problem).font(.footnote).foregroundStyle(Style.bad) }
            Section {
                TextEditor(text: $wifi).font(.body).frame(minHeight: 70).textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityLabel(L("信任的 Wi-Fi"))
            } header: { Text(L("信任的 Wi-Fi")) } footer: { Text(L("一行一個名稱，大小寫要一樣。連上這些 Wi-Fi 時系統會斷開 VPN，離開後重新連接。需要在「更多」開啟「自動連接」。")) }
        }
        .settings(L("自動切換"))
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("儲存")) { Task { await save() } }.disabled(draft == session.automation && networks == session.trustedWiFi) } }
        .onAppear { draft = session.automation; wifi = session.trustedWiFi.joined(separator: "\n") }
        .task { while !Task.isCancelled { if store.isOnline { status = try? await store.api.automation() }; try? await Task.sleep(for: .seconds(5)) } }
    }

    private var networks: [String] { wifi.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    private func names(_ current: String) -> [String] {
        let names = store.snapshot.visibleGroups(mode: .rule).filter { $0.type == "Selector" }.map(\.name)
        return current.isEmpty || names.contains(current) ? names : [current] + names
    }

    private func scene(_ network: Automation.Scene.Network, _ title: String) -> some View {
        let item = Binding { draft.scenes.first { $0.network == network } ?? .init(network: network) } set: { (new: Automation.Scene) in
            draft.scenes = draft.scenes.filter { $0.network != network } + (new.isEmpty && new.group.isEmpty ? [] : [new])
        }
        let nodes = store.snapshot.nodes[item.wrappedValue.group]?.all ?? []
        return Section(title) {
            Picker(L("模式"), selection: item.mode) { Text(L("不變")).tag(""); ForEach(RunMode.allCases, id: \.self) { Text($0.title).tag($0.rawValue) } }
            Picker(L("代理組"), selection: item.group) { Text(L("不變")).tag(""); ForEach(names(item.wrappedValue.group), id: \.self) { Text($0).tag($0) } }
            if !item.wrappedValue.group.isEmpty {
                Picker(L("節點"), selection: item.node) {
                    Text(L("不變")).tag("")
                    ForEach(nodes.contains(item.wrappedValue.node) || item.wrappedValue.node.isEmpty ? nodes : [item.wrappedValue.node] + nodes, id: \.self) { Text($0).tag($0) }
                }
            }
        }
    }

    private func save() async {
        if draft != session.automation { await session.setAutomation(draft) }
        if networks != session.trustedWiFi { await session.setTrustedWiFi(networks) }
    }
    private func revert(_ event: AutomationStatus.Event) {
        Task {
            do { try await store.api.revert(event.id); status = try await store.api.automation(); await store.refresh() } catch { store.problem = error.localizedDescription }
        }
    }
}

// MARK: Connecting

/// Everything about the connection on one page. A row shows what is set, so that nothing has to be opened just to look.
struct ConnectingView: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    @State private var busy = false

    var body: some View {
        List {
            Section {
                Toggle(L("自動連接"), isOn: Binding { session.vpn.onDemand } set: { on in Task { await session.setOnDemand(on) } }).disabled(session.isDemo || session.vpn.status == .invalid)
                row(.automation, session.automation.failover.on || !session.automation.scenes.isEmpty ? L("開啟") : L("關閉"))
            } footer: { Text(L("自動連接會在有網絡時接上 VPN，要先手動連接過一次才能開啟。")) }
            Section {
                // Also here, because the home page may be without it, and direct mode hides the proxy page.
                Picker(L("模式"), selection: Binding { session.mode } set: { mode in Task { await session.set(.mode(mode)) } }) { ForEach(RunMode.allCases, id: \.self) { Text($0.title).tag($0) } }.disabled(session.isWorking)
            } footer: { Text(L("直連時不需要選節點，「代理」頁會先收起來。")) }
            Section {
                row(.mode, session.settings.httpProxy == true ? L("HTTP 代理 + TUN") : "TUN")
                row(.udp, session.settings.udpFallback?.rawValue.uppercased() ?? "")
                row(.tls, FingerprintView.name(session.settings.fingerprint))
            } header: { Text(L("代理")) }
            Section {
                row(.resolver, session.settings.usedDNS == nil ? L("跟隨訂閱") : L("自己的"))
                row(.ip, IPView.name(session.settings.ipv6))
            } header: { Text(L("域名與地址")) }
            Section {
                row(.routes, session.settings.routes.map { $0.bypass.isEmpty ? "" : L("繞過 \($0.bypass.count) 項") } ?? "")
                row(.system, session.settings.routes?.system == true ? L("開啟") : L("關閉"))
            } header: { Text(L("路由")) }
            Section { Toggle(L("識別連線的域名（SNI）"), isOn: extra(\.sniff)).disabled(busy) } footer: { Text(L("只有 IP 的連線，也能按域名規則分流。")) }
            Section { Toggle(L("切換節點時關閉連線"), isOn: extra(\.closeOnSwitch)).disabled(busy) } footer: { Text(L("經過這個代理組的舊連線會立即改用新節點。")) }
            Section {
                Toggle(L("允許區域網連接"), isOn: Binding { (store.isOnline ? store.config?.allowLan : session.settings.allowLan) ?? false } set: { on in
                    Task { await session.set(.allowLan(on, port: session.settings.localPort, stays: session.settings.httpProxy == true)) }
                })
            } footer: { Text(L("同一個網絡裡的其他裝置，可以經過這部手機上網。")) }
            Section {
                Picker(L("日誌級別"), selection: Binding { session.settings.logLevel } set: { new in change { $0.logLevel = new } }) {
                    Text(L("跟隨訂閱")).tag(String?.none)
                    ForEach(["silent", "error", "warning", "info", "debug"], id: \.self) { Text($0).tag(String?.some($0)) }
                }
                .disabled(busy)
            }
        }
        .listSectionSpacing(14)
        .settings(MorePage.connecting.title)
    }

    private func row(_ page: MorePage, _ value: String) -> some View {
        NavigationLink(value: page) { LabeledContent { Text(value).lineLimit(1) } label: { page.label } }
    }
    private func extra(_ key: WritableKeyPath<CoreSettings.Extra, Bool>) -> Binding<Bool> {
        Binding { session.settings.extra?[keyPath: key] ?? false } set: { on in change { var extra = $0.extra ?? .init(); extra[keyPath: key] = on; $0.extra = extra } }
    }
    private func change(_ action: @escaping (inout CoreSettings) -> Void) { busy = true; Task { await session.edit(action); busy = false } }
}

/// One choice of a list, with a tick on the one in use.
struct ChoiceRow: View {
    let title: String
    let isOn: Bool
    let choose: () -> Void

    var body: some View {
        Button { if !isOn { choose() } } label: {
            HStack { Text(title).foregroundStyle(Style.text); Spacer(); if isOn { Image(systemName: "checkmark").foregroundStyle(Style.accent) } }.contentShape(.rect)
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: Proxy mode

struct ProxyModeView: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    @State private var busy = false
    /// The user wants the HTTP proxy, but its port could not be opened.
    @State private var failed = false
    @State private var port = ""
    @State private var around = ""

    var body: some View {
        Form {
            Section {
                ChoiceRow(title: "TUN", isOn: session.settings.httpProxy != true) { change { $0.httpProxy = nil } }
                ChoiceRow(title: L("HTTP 代理 + TUN"), isOn: session.settings.httpProxy == true) { change { $0.httpProxy = true } }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if failed { Text(L("端口 \(String(session.settings.localPort)) 打不開，可能被其他 App 佔用，現在只用 TUN。請在下面換一個端口。")).foregroundStyle(Style.bad) }
                    Text(L("TUN 接管所有流量。加上 HTTP 代理後，網頁等 HTTP 連線直接把域名交給 Rail，其他流量仍走 TUN；有些 App 看到代理會拒絕使用。"))
                }
            }
            if session.settings.httpProxy == true {
                Section { TextEditor(text: $around).code().frame(minHeight: 70).accessibilityLabel(L("繞過代理")) } header: { Text(L("繞過代理")) } footer: {
                    Text(L("這些域名不用 HTTP 代理，改走 TUN，仍然按規則分流。一行一個，例如 *.example.com。"))
                }
            }
            Section { LabeledContent(L("本機端口")) { TextField("7890", text: $port).keyboardType(.numberPad).multilineTextAlignment(.trailing) } } footer: { Text(L("端口只在開啟「允許區域網連接」或 HTTP 代理時使用。")) }
        }
        .disabled(busy)
        .settings(L("代理模式"))
        .toolbar { ToolbarItem(placement: .confirmationAction) { if busy { ProgressView() } else { Button(L("儲存")) { if let next { change { $0 = next } } }.disabled(next == nil || next == session.settings) } } }
        .onAppear { port = session.settings.port.map(String.init) ?? ""; around = (session.settings.proxyExceptions ?? []).joined(separator: "\n") }
        .task(id: store.status) { await check() }
    }

    /// Nil while the port cannot be used.
    private var next: CoreSettings? {
        var next = session.settings
        if port.isEmpty { next.port = nil } else { guard let number = Int(port), (1024...65535).contains(number) else { return nil }; next.port = number }
        let names = words(around)
        next.proxyExceptions = names.isEmpty ? nil : names
        return next
    }
    private func change(_ action: @escaping (inout CoreSettings) -> Void) { busy = true; Task { await session.edit(action); await check(); busy = false } }
    private func check() async {
        guard !session.isDemo, store.isOnline, session.settings.httpProxy == true else { failed = false; return }
        if let port = try? await store.api.httpProxy() { failed = port == 0 }
    }
}

// MARK: DNS

struct ResolverView: View {
    private enum Hijack: Hashable { case system, some, all }
    @Environment(Session.self) private var session
    @State private var on = false
    @State private var real = false
    @State private var servers = ""
    @State private var realIP = ""
    @State private var hosts = ""
    @State private var hijack = Hijack.system
    @State private var hijacked = ""
    @State private var busy = false

    var body: some View {
        Form {
            Section {
                Toggle(L("使用自己的 DNS"), isOn: $on)
                if on {
                    TextEditor(text: $servers).code().frame(minHeight: 90).accessibilityLabel(L("DNS 伺服器"))
                    Toggle(L("返回真實 IP"), isOn: $real)
                }
            } footer: { Text(L("取代訂閱裡的 DNS 伺服器。一行一個，例如 https://dns.alidns.com/dns-query 或 tls://1.1.1.1。預設用虛擬 IP，按域名分流更準。")) }
            Section { TextEditor(text: $realIP).code().frame(minHeight: 70).accessibilityLabel(L("真實 IP 的域名")) } header: { Text(L("真實 IP 的域名")) } footer: {
                Text(L("虛擬 IP 模式下，這些域名仍然返回真實地址，適合遊戲和區域網裝置。一行一個，+.example.com 包含子域名。"))
            }
            Section { TextEditor(text: $hosts).code().frame(minHeight: 70).accessibilityLabel(L("域名映射")) } header: { Text(L("域名映射")) } footer: {
                Text(L("把域名指到固定的地址或另一個域名。一行一個，例如 nas.home 192.168.1.2。"))
            }
            Section {
                Picker(L("DNS 劫持"), selection: $hijack) { Text(L("只有系統的")).tag(Hijack.system); Text(L("指定的伺服器")).tag(Hijack.some); Text(L("全部")).tag(Hijack.all) }
                if hijack == .some { TextEditor(text: $hijacked).code().frame(minHeight: 70).accessibilityLabel(L("DNS 劫持")) }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if let wrong { Text(L("這個地址不對：\(wrong)")).foregroundStyle(Style.bad) }
                    Text(L("有些 App 自己查 8.8.8.8 之類的伺服器。劫持後由 Rail 回答，才能按域名分流。只對 53 端口有效，加密的 DNS 不受影響。一行一個 IP。"))
                    Text(L("更改劫持在下次連接 VPN 時生效。"))
                }
            }
        }
        .settings("DNS")
        .toolbar { ToolbarItem(placement: .confirmationAction) { if busy { ProgressView() } else { Button(L("儲存")) { Task { await save() } }.disabled(next == nil || next == session.settings) } } }
        .onAppear(perform: load)
    }

    private var wrong: String? { hijack == .some ? words(hijacked).first { $0.contains("/") || Routes.Range($0) == nil } : nil }
    private func load() {
        let now = session.settings
        on = now.dnsOn ?? false
        real = now.dns?.realIP ?? false
        servers = (now.dns?.servers ?? ["https://dns.alidns.com/dns-query", "https://doh.pub/dns-query"]).joined(separator: "\n")
        realIP = (now.extra?.realIP ?? []).joined(separator: "\n")
        hosts = (now.extra?.hosts ?? []).joined(separator: "\n")
        hijack = now.routes?.hijack.map { $0.isEmpty ? .all : .some } ?? .system
        hijacked = (now.routes?.hijack ?? []).joined(separator: "\n")
    }
    /// Nil while something in the form cannot be used.
    private var next: CoreSettings? {
        var next = session.settings
        if on != (next.dnsOn ?? false) { next.dnsOn = on }
        if on {
            let list = words(servers)
            guard !list.isEmpty else { return nil }
            next.dns = .init(servers: list, realIP: real)
        }
        let names = words(realIP), lines = hosts.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if next.extra != nil || !names.isEmpty || !lines.isEmpty { var extra = next.extra ?? .init(); (extra.realIP, extra.hosts) = (names, lines); next.extra = extra }
        let list = words(hijacked)
        if hijack == .some, list.isEmpty || wrong != nil { return nil }
        let wanted: [String]? = hijack == .system ? nil : hijack == .all ? [] : list
        if wanted != next.routes?.hijack { var routes = next.routes ?? .init(); routes.hijack = wanted; next.routes = routes }
        return next
    }
    private func save() async { guard let next else { return }; busy = true; _ = await session.setSettings(next); busy = false }
}

// MARK: IPv6

struct IPView: View {
    @Environment(Session.self) private var session
    @State private var busy = false
    static func name(_ value: Bool?) -> String { value.map { $0 ? L("開啟") : L("關閉") } ?? L("跟隨訂閱") }

    var body: some View {
        Form {
            Section {
                ForEach([nil, true, false] as [Bool?], id: \.self) { value in
                    ChoiceRow(title: Self.name(value), isOn: session.settings.ipv6 == value) { change { $0.ipv6 = value } }
                }
            } header: { Text(L("查詢 IPv6 地址")) } footer: { Text(L("開啟後會同時查詢 IPv4 和 IPv6 地址。節點或網絡不支援 IPv6 時，關閉比較穩定。")) }
            Section {
                ChoiceRow(title: L("交給 Rail"), isOn: !refuses) { refuse(false) }
                ChoiceRow(title: L("拒絕"), isOn: refuses) { refuse(true) }
            } header: { Text(L("App 直接發出的 IPv6")) } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("拒絕後，App 會馬上改用 IPv4。兩種做法都不會讓 IPv6 繞過 VPN。"))
                    Text(L("更改在下次連接 VPN 時生效。"))
                }
            }
        }
        .disabled(busy)
        .settings("IPv6")
    }
    private var refuses: Bool { session.settings.routes?.refuseV6 == true }
    private func refuse(_ on: Bool) { change { var routes = $0.routes ?? .init(); routes.refuseV6 = on ? true : nil; $0.routes = routes } }
    private func change(_ action: @escaping (inout CoreSettings) -> Void) { busy = true; Task { await session.edit(action); busy = false } }
}

// MARK: UDP

struct UDPView: View {
    @Environment(Session.self) private var session
    @State private var busy = false

    /// Every switch counts at once; one that the core refuses jumps back.
    private func change(_ action: (inout CoreSettings) -> Void) {
        var next = session.settings
        action(&next)
        busy = true
        Task { _ = await session.setSettings(next); busy = false }
    }

    var body: some View {
        Form {
            Group {
                Section {
                    Toggle(L("直連時丟棄 STUN"), isOn: Binding { session.settings.dropSTUN ?? false } set: { on in change { $0.dropSTUN = on ? true : nil } })
                } footer: { Text(L("網頁的 WebRTC 用 STUN 查你的真實 IP。開啟後，直連的 STUN 不會發出去；走直連的語音和視訊通話可能因此接不通。")) }
                Section {
                    Picker(L("UDP 回落策略"), selection: Binding { session.settings.udpFallback } set: { new in change { $0.udpFallback = new } }) {
                        Text(L("繼續匹配規則")).tag(CoreSettings.UDPFallback?.none)
                        Text("REJECT").tag(CoreSettings.UDPFallback?.some(.reject))
                        Text("DIRECT").tag(CoreSettings.UDPFallback?.some(.direct))
                    }
                } footer: { Text(L("規則選中的節點不支援 UDP 時怎麼辦。繼續匹配規則時，後面都沒有合適的規則就會直連，對方會看到你的真實 IP；不想這樣就選 REJECT。")) }
                Section {
                    Toggle(L("阻擋 QUIC"), isOn: Binding { session.settings.extra?.blockQUIC ?? false } set: { on in change { var extra = $0.extra ?? .init(); extra.blockQUIC = on; $0.extra = extra } })
                } footer: { Text(L("App 會改用 TCP。節點的 UDP 不穩定時可以開啟。")) }
            }
            .disabled(busy)
        }
        .settings("UDP")
    }
}

// MARK: TLS

struct FingerprintView: View {
    @Environment(Session.self) private var session
    @State private var busy = false

    var body: some View {
        Form {
            Section { row(nil, L("跟隨節點")); row("none", L("不模擬")) } footer: { Text(L("預設用每個節點自己的設定。")) }
            Section { row("chrome", "Chrome (X25519MLKEM768)"); row("chrome120", "Chrome 120") } header: { Text("Chrome") } footer: { Text(L("所有用 TLS 的節點都有效。")) }
            Section { row("safari", "Safari (X25519MLKEM768)"); row("ios", "Safari iOS"); row("firefox", "Firefox (X25519MLKEM768)") } header: { Text("REALITY") } footer: {
                Text(L("只有 REALITY 節點能完整模擬這幾種，其他 TLS 節點會改用 Chrome。由 proxy-providers 下載的節點不受這一頁影響。"))
            }
        }
        .disabled(busy)
        .settings(L("TLS 指紋"))
    }

    static func name(_ value: String?) -> String {
        switch value { case nil: L("跟隨節點"); case "none": L("不模擬"); case "chrome120": "Chrome 120"; case "ios": "Safari iOS"; case let name?: name.capitalized }
    }
    private func row(_ value: String?, _ title: String) -> some View {
        ChoiceRow(title: title, isOn: session.settings.fingerprint == value) { busy = true; Task { await session.edit { $0.fingerprint = value }; busy = false } }
    }
}

// MARK: Lists

struct ListsView: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    @State private var files: [ListFile] = []
    @State private var draft = CoreSettings.Lists()
    @State private var updating: ListFile.Kind?
    @State private var failed: ListFile.Kind?
    @State private var busy = false

    var body: some View {
        Form {
            Section {
                Picker(L("自動更新"), selection: $draft.days) { Text(L("關閉")).tag(0); ForEach([1, 3, 7, 30], id: \.self) { Text(L("每 \($0) 天")).tag($0) } }
            } footer: { Text(L("連接 VPN 時在背景檢查，只更新規則用到的資料庫。")) }
            list(.geoip, "GEOIP", \.geoip, L("按國家分流用的 IP 資料，來自 MetaCubeX/meta-rules-dat。"))
            list(.geosite, "GEOSITE", \.geosite, L("按網站分流用的域名資料，來自 MetaCubeX/meta-rules-dat。"))
            list(.asn, "ASN", \.asn, L("IP-ASN 規則用的電訊商資料，來自 MaxMind 的 GeoLite2。約 9 MB，用到時才下載。"))
        }
        .settings(L("地理資料庫"))
        .toolbar { ToolbarItem(placement: .confirmationAction) { if busy { ProgressView() } else { Button(L("儲存")) { Task { await save() } }.disabled(!valid || draft == (session.settings.lists ?? .init())) } } }
        .onAppear { draft = session.settings.lists ?? .init() }
        .task(id: store.isOnline) { await read() }
    }

    private func list(_ kind: ListFile.Kind, _ title: String, _ key: WritableKeyPath<CoreSettings.Lists, String?>, _ hint: String) -> some View {
        let file = files.first { $0.kind == kind }
        return Section {
            Picker(L("來源"), selection: Binding { draft[keyPath: key] != nil } set: { draft[keyPath: key] = $0 ? "" : nil }) { Text(L("預設")).tag(false); Text(L("自訂")).tag(true) }
            if draft[keyPath: key] != nil {
                TextField("https://", text: Binding { draft[keyPath: key] ?? "" } set: { draft[keyPath: key] = $0.trimmingCharacters(in: .whitespacesAndNewlines) }, axis: .vertical).keyboardType(.URL).code().accessibilityLabel(L("網址"))
            }
            if let file {
                LabeledContent(L("資料日期"), value: Date(timeIntervalSince1970: file.date).formatted(date: .numeric, time: .shortened))
                LabeledContent(L("大小"), value: Int64(file.size).formatted(.byteCount(style: .file)))
            } else if store.isOnline { LabeledContent(L("資料日期"), value: L("還沒有下載")) }
            Button { Task { await update(kind) } } label: { HStack { Text(L("檢查更新")); Spacer(); if updating == kind { ProgressView() } } }
                .disabled(updating != nil || !store.isOnline || draft != (session.settings.lists ?? .init()))
        } header: { Text(title) } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if failed == kind { Text(L("沒有更新成功，原因在日誌裡。")).foregroundStyle(Style.bad) }
                Text(hint)
            }
        }
    }

    private var valid: Bool { [draft.geoip, draft.geosite, draft.asn].compactMap { $0 }.allSatisfy { ["http", "https"].contains(URL(string: $0)?.scheme?.lowercased() ?? "") && URL(string: $0)?.host() != nil } }
    private func read() async { if store.isOnline, let now = try? await store.api.lists() { files = now } }
    private func save() async { busy = true; await session.edit { $0.lists = draft == .init() ? nil : draft }; busy = false }
    /// The core downloads in the background, and the file gets a new date when that worked.
    private func update(_ kind: ListFile.Kind) async {
        (updating, failed) = (kind, nil)
        defer { updating = nil }
        let before = files.first { $0.kind == kind }?.date ?? 0
        do { try await store.api.updateList(kind) } catch { store.problem = error.localizedDescription; return }
        for _ in 0..<100 {
            await read()
            if (files.first { $0.kind == kind }?.date ?? 0) > before { return }
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
        }
        failed = kind
    }
}

// MARK: Backup

private struct BackupFile: FileDocument {
    static let readableContentTypes = [UTType.json]
    var data: Data
    init(_ data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct BackupView: View {
    @Environment(Session.self) private var session
    @State private var file: BackupFile?
    @State private var saving = false
    @State private var opening = false
    @State private var chosen: Data?
    @State private var done: String?

    var body: some View {
        Form {
            Section {
                Button(L("匯出備份"), systemImage: "square.and.arrow.up") {
                    do { file = BackupFile(try session.backup()); saving = true } catch { session.store.problem = error.localizedDescription }
                }
            } footer: { Text(L("包含所有配置、節點、規則集和設定。檔案沒有加密，裡面有節點密碼，請放在安全的地方。")) }
            Section {
                Button(L("從備份還原"), systemImage: "square.and.arrow.down") { opening = true }
            } footer: { Text(done ?? L("會取代現在的所有配置和設定。")).foregroundStyle(done == nil ? Style.quiet : Style.good) }
        }
        .settings(L("備份與還原"))
        .fileExporter(isPresented: $saving, document: file, contentType: .json, defaultFilename: "Rail-\(Date.now.formatted(.iso8601.year().month().day()))") { result in
            file = nil
            if case .success = result { done = L("備份已儲存") }
        }
        .fileImporter(isPresented: $opening, allowedContentTypes: [.json]) { result in
            guard case .success(let url) = result else { return }
            let open = url.startAccessingSecurityScopedResource()
            defer { if open { url.stopAccessingSecurityScopedResource() } }
            do { chosen = try Data(contentsOf: url) } catch { session.store.problem = error.localizedDescription }
        }
        .confirmationDialog(L("用備份取代現在的所有配置？"), isPresented: Binding { chosen != nil } set: { if !$0 { chosen = nil } }, titleVisibility: .visible, presenting: chosen) { data in
            Button(L("還原"), role: .destructive) { Task { do { try await session.restore(data); done = L("已還原") } catch { session.store.problem = error.localizedDescription } } }
        }
    }
}
