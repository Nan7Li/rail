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

// MARK: Network

struct NetworkView: View {
    @Environment(Session.self) private var session
    @State private var draft = CoreSettings()
    @State private var servers = ""
    @State private var port = ""
    @State private var realIP = ""
    @State private var hosts = ""
    @State private var busy = false

    private func extra(_ key: WritableKeyPath<CoreSettings.Extra, Bool>) -> Binding<Bool> {
        Binding { draft.extra?[keyPath: key] ?? false } set: { on in var extra = draft.extra ?? .init(); extra[keyPath: key] = on; draft.extra = extra }
    }

    var body: some View {
        Form {
            Section {
                Toggle(L("使用自己的 DNS"), isOn: Binding { draft.dnsOn ?? false } set: { draft.dnsOn = $0 })
                if draft.dnsOn == true {
                    TextEditor(text: $servers).code().frame(minHeight: 90).accessibilityLabel(L("DNS 伺服器"))
                    Toggle(L("返回真實 IP"), isOn: Binding { draft.dns?.realIP ?? false } set: { draft.dns = .init(servers: draft.dns?.servers ?? [], realIP: $0) })
                }
            } header: { Text("DNS") } footer: { Text(L("取代訂閱裡的 DNS 伺服器。一行一個，例如 https://dns.alidns.com/dns-query 或 tls://1.1.1.1。預設用虛擬 IP，按域名分流更準。")) }
            Section {
                TextEditor(text: $realIP).code().frame(minHeight: 70).accessibilityLabel(L("真實 IP 的域名"))
            } header: { Text(L("真實 IP 的域名")) } footer: { Text(L("虛擬 IP 模式下，這些域名仍然返回真實地址，適合遊戲和區域網裝置。一行一個，+.example.com 包含子域名。")) }
            Section {
                TextEditor(text: $hosts).code().frame(minHeight: 70).accessibilityLabel(L("域名映射"))
            } header: { Text(L("域名映射")) } footer: { Text(L("把域名指到固定的地址或另一個域名。一行一個，例如 nas.home 192.168.1.2。")) }
            Section { Toggle(L("識別連線的域名（SNI）"), isOn: extra(\.sniff)) } footer: { Text(L("只有 IP 的連線，也能按域名規則分流。")) }
            Section { Toggle(L("切換節點時關閉連線"), isOn: extra(\.closeOnSwitch)) } footer: { Text(L("經過這個代理組的舊連線會立即改用新節點。")) }
            Section {
                Picker("IPv6", selection: $draft.ipv6) { Text(L("跟隨訂閱")).tag(Bool?.none); Text(L("開啟")).tag(Bool?.some(true)); Text(L("關閉")).tag(Bool?.some(false)) }
                LabeledContent(L("本機端口")) { TextField("7890", text: $port).keyboardType(.numberPad).multilineTextAlignment(.trailing) }
            } footer: { Text(L("端口只在開啟「允許區域網連接」或 HTTP 代理時使用。")) }
            Section {
                Picker(L("日誌級別"), selection: $draft.logLevel) {
                    Text(L("跟隨訂閱")).tag(String?.none)
                    ForEach(["silent", "error", "warning", "info", "debug"], id: \.self) { Text($0).tag(String?.some($0)) }
                }
                Picker(L("統一延遲"), selection: $draft.unifiedDelay) { Text(L("跟隨訂閱")).tag(Bool?.none); Text(L("開啟")).tag(Bool?.some(true)); Text(L("關閉")).tag(Bool?.some(false)) }
            } footer: { Text(L("統一延遲會去掉建立連線的時間，讓不同協議的延遲可以互相比較。")) }
        }
        .settings(L("網絡設定"))
        .toolbar { ToolbarItem(placement: .confirmationAction) { if busy { ProgressView() } else { Button(L("儲存")) { Task { await save() } }.disabled(next == nil || next == session.settings) } } }
        .onAppear(perform: load)
    }

    private func load() {
        draft = session.settings
        servers = (draft.dns?.servers ?? ["https://dns.alidns.com/dns-query", "https://doh.pub/dns-query"]).joined(separator: "\n")
        port = draft.port.map(String.init) ?? ""
        realIP = (draft.extra?.realIP ?? []).joined(separator: "\n")
        hosts = (draft.extra?.hosts ?? []).joined(separator: "\n")
    }
    /// Nil while something in the form cannot be used.
    private var next: CoreSettings? {
        var next = draft
        if next.dnsOn == true {
            let list = words(servers)
            guard !list.isEmpty else { return nil }
            next.dns = .init(servers: list, realIP: draft.dns?.realIP ?? false)
        }
        if port.isEmpty { next.port = nil } else { guard let number = Int(port), (1024...65535).contains(number) else { return nil }; next.port = number }
        let names = words(realIP), lines = hosts.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if next.extra != nil || !names.isEmpty || !lines.isEmpty { var extra = next.extra ?? .init(); (extra.realIP, extra.hosts) = (names, lines); next.extra = extra }
        // These two may have changed on the overview meanwhile.
        (next.mode, next.allowLan) = (session.settings.mode, session.settings.allowLan)
        return next
    }
    private func save() async { guard let next else { return }; busy = true; _ = await session.setSettings(next); busy = false }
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

    private func row(_ value: String?, _ title: String) -> some View {
        let isOn = session.settings.fingerprint == value
        return Button {
            guard !isOn else { return }
            var next = session.settings
            next.fingerprint = value
            busy = true
            Task { _ = await session.setSettings(next); busy = false }
        } label: {
            HStack { Text(title).foregroundStyle(Style.text); Spacer(); if isOn { Image(systemName: "checkmark").foregroundStyle(Style.accent) } }.contentShape(.rect)
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: Lists

struct ListsView: View {
    private static let key = "listsUpdated-" + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
    @Environment(Store.self) private var store
    // A new version of the app brings its own lists.
    @AppStorage(key) private var updated = 0.0
    @State private var busy = false
    @State private var done = false

    var body: some View {
        Form {
            Section {
                LabeledContent(L("上次更新"), value: updated > 0 ? Date(timeIntervalSince1970: updated).formatted(date: .numeric, time: .shortened) : L("隨 App 附帶"))
                Button { Task { await update() } } label: { HStack { Text(L("立即更新")); Spacer(); if busy { ProgressView() } else if done { Image(systemName: "checkmark").foregroundStyle(Style.good) } } }
                    .disabled(busy || !store.isOnline)
            } footer: { Text(store.isOnline ? L("GEOIP 和 GEOSITE 規則用的國家與網站清單，來自 MetaCubeX/meta-rules-dat。") : L("先連接 VPN。")) }
        }
        .settings(L("地理資料庫"))
    }

    private func update() async {
        (busy, done) = (true, false)
        defer { busy = false }
        do {
            try await store.api.updateLists()
            updated = Date.now.timeIntervalSince1970
            done = true
        } catch { store.problem = error.localizedDescription }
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
