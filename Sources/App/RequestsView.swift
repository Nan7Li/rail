import SwiftUI

struct RequestsView: View {
    enum Order: String, CaseIterable {
        case newest, speed, traffic
        var title: String { switch self { case .newest: L("最新"); case .speed: L("速度"); case .traffic: L("流量") } }
    }
    @Environment(Store.self) private var store
    @State private var ended = false
    @State private var outbound: Outbound?
    @State private var search = ""
    @State private var open: Connection?
    @State private var asking = false
    @AppStorage("requestOrder") private var order = Order.newest

    private var shown: [Connection] {
        let all = (ended ? store.closed : store.connections).filter { (outbound == nil || $0.outbound == outbound) && $0.matches(search) }
        if ended { return all }
        return switch order {
        case .newest: all.sorted { ($0.start ?? "", $0.id) > ($1.start ?? "", $1.id) }
        case .speed: all.sorted { ($0.downRate + $0.upRate, $0.id) > ($1.downRate + $1.upRate, $1.id) }
        case .traffic: all.sorted { ($0.download + $0.upload, $0.id) > ($1.download + $1.upload, $1.id) }
        }
    }

    var body: some View {
        let list = shown
        List {
            Section {
                ForEach(list) { item in
                    Button { open = item } label: { RequestRow(item: item) }
                        .swipeActions { if !ended { Button(L("中斷"), role: .destructive) { Task { await store.close(item) } } } }
                        .contextMenu { Button(L("複製網站"), systemImage: "doc.on.doc") { copy(item.target) } }
                }
                if list.isEmpty { Text(ended ? L("沒有已結束的請求") : L("沒有進行中的請求")).font(.subheadline).foregroundStyle(Style.quiet) }
            } header: {
                Picker(L("狀態"), selection: $ended) { Text(L("進行中 \(store.connections.count)")).tag(false); Text(L("已結束 \(store.closed.count)")).tag(true) }
                    .pickerStyle(.segmented).textCase(nil).listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 12, trailing: 0))
            }
        }
        .surface()
        .searchable(text: $search, prompt: L("搜尋網站、IP 或規則")).autocorrectionDisabled()
        .navigationTitle(MorePage.requests.title).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { store.connectionsPaused.toggle() } label: { Image(systemName: store.connectionsPaused ? "play.fill" : "pause.fill") }.accessibilityLabel(store.connectionsPaused ? L("繼續") : L("暫停"))
                Menu {
                    Picker(L("排序"), selection: $order) { ForEach(Order.allCases, id: \.self) { Text($0.title) } }
                    Picker(L("出口"), selection: $outbound) {
                        Text(L("全部")).tag(Outbound?.none)
                        ForEach(Outbound.allCases, id: \.self) { Text($0.title).tag(Outbound?.some($0)) }
                    }
                    if ended { Button(L("清空記錄"), systemImage: "trash") { store.clearClosed() } }
                    else { Button(L("全部中斷"), systemImage: "xmark", role: .destructive) { asking = true }.disabled(store.connections.isEmpty) }
                } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel(L("更多操作"))
            }
        }
        .onAppear { store.watchConnections(true) }.onDisappear { store.watchConnections(false); store.connectionsPaused = false }
        .confirmationDialog(L("中斷全部 \(store.connections.count) 個請求？"), isPresented: $asking, titleVisibility: .visible) {
            Button(L("全部中斷"), role: .destructive) { Task { await store.closeAll() } }
        } message: { Text(L("正在進行的下載和通話會中斷。")) }
        .sheet(item: $open) { RequestDetail(shown: $0) }
    }
}

private struct RequestRow: View {
    let item: Connection
    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(item.outbound.color).frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.target).font(.subheadline.weight(.medium)).foregroundStyle(Style.text).lineLimit(1).truncationMode(.middle)
                Text(item.route.joined(separator: " → ")).font(.caption).foregroundStyle(Style.quiet).lineLimit(1)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 3) {
                Text("↓ " + bytes(item.download).text).foregroundStyle(Style.good)
                Text("↑ " + bytes(item.upload).text).foregroundStyle(Style.info)
            }
            .font(.caption2.monospacedDigit()).fixedSize()
        }
        .contentShape(.rect).accessibilityElement(children: .combine)
    }
}

/// What happened to one request, station by station.
private struct RequestDetail: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let shown: Connection
    @State private var pinning = false
    @State private var moved: String?

    var body: some View {
        // Keeps counting while the sheet is open.
        let live = store.connections.first { $0.id == shown.id }, item = live ?? shown
        let stops = [("iPhone", item.source)] + [(L("規則"), item.ruleText)] + item.route.map { (store.snapshot.nodes[$0]?.isGroup == true ? L("代理組") : L("節點"), $0) } + [(L("網站"), item.target)]
        NavigationStack {
            SheetForm {
                Section {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(stops.enumerated()), id: \.offset) { index, stop in
                            HStack(alignment: .top, spacing: 14) {
                                VStack(spacing: 0) {
                                    Circle().strokeBorder(Style.fill, lineWidth: 3).frame(width: 15, height: 15)
                                    Rectangle().fill(index == stops.count - 1 ? .clear : Style.fill).frame(width: 3, height: 38)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(stop.0).font(.caption).foregroundStyle(Style.quiet)
                                    Text(stop.1.isEmpty ? "—" : stop.1).font(.subheadline.weight(.medium)).foregroundStyle(Style.text).textSelection(.enabled)
                                }
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(.vertical, 8)
                }
                Section {
                    // Only a group that the user chooses for can be changed.
                    if let group = item.route.lazy.compactMap({ store.snapshot.nodes[$0] }).first(where: \.isSelectable) {
                        Picker(L("\(group.name) 改走"), selection: Binding { store.snapshot.nodes[group.name]?.now ?? "" } set: { move(group.name, to: $0) }) {
                            ForEach(group.all ?? [], id: \.self) { Text($0).tag($0) }
                        }
                    }
                    if item.host != "—" { Button(L("固定這個網站的出口"), systemImage: "pin") { pinning = true } }
                } footer: { if let moved { Text(L("已改走 \(moved)，新的請求會用它。")).foregroundStyle(Style.good) } }
                Section(L("流量")) {
                    LabeledContent(L("下載"), value: "\(bytes(item.download).text) · \(rate(item.downRate).text)")
                    LabeledContent(L("上傳"), value: "\(bytes(item.upload).text) · \(rate(item.upRate).text)")
                    LabeledContent(L("協定"), value: [item.metadata.network?.uppercased(), item.metadata.type].compactMap { $0 }.joined(separator: " · "))
                    if let ip = item.metadata.destinationIP, !ip.isEmpty { LabeledContent(L("目標 IP"), value: ip) }
                    if let start = item.startDate { LabeledContent(L("開始時間"), value: start.formatted(date: .omitted, time: .standard)) }
                }
                if live != nil { Button(L("中斷連線"), role: .destructive) { Task { await store.close(item); dismiss() } } }
            }
            .navigationTitle(L("請求詳情")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("完成")) { dismiss() } } }
            .sheet(isPresented: $pinning) { PinView(route: PinnedRoute(item)) }
        }
        .presentationDetents([.medium, .large])
    }
    private func move(_ group: String, to node: String) { Task { if await store.select(node, in: group) { moved = node } } }
}

struct RulesView: View {
    @Environment(Store.self) private var store
    @State private var search = ""
    @State private var lists = false

    var body: some View {
        List {
            Section {
                if lists { providers } else { rules }
            } header: {
                Picker(L("分類"), selection: $lists) { Text(L("規則 \(store.rules.count)")).tag(false); Text(L("規則集 \(store.providers.count)")).tag(true) }
                    .pickerStyle(.segmented).textCase(nil).listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 12, trailing: 0))
            }
        }
        .surface()
        .searchable(text: $search, prompt: L("搜尋規則")).autocorrectionDisabled()
        .navigationTitle(MorePage.rules.title).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if lists {
                Button(L("全部更新")) { Task { for item in store.providers where item.vehicleType != "Inline" { await store.update(item) } } }
                    .disabled(!store.updating.isEmpty || !store.isOnline)
            }
        }
    }

    @ViewBuilder private var rules: some View {
        let shown = store.rules.enumerated().filter { _, rule in search.isEmpty || "\(rule.type) \(rule.payload) \(rule.proxy)".localizedCaseInsensitiveContains(search) }
        ForEach(shown, id: \.offset) { index, rule in
            HStack(spacing: 10) {
                Text("\(index + 1)").font(.caption2.monospacedDigit()).foregroundStyle(Style.quiet).frame(minWidth: 22, alignment: .trailing)
                VStack(alignment: .leading, spacing: 3) {
                    Text(rule.payload.isEmpty ? L("其他所有流量") : rule.payload).font(.subheadline.weight(.medium)).foregroundStyle(Style.text).lineLimit(1).truncationMode(.middle)
                    Text([rule.type, rule.extra?.hitCount.flatMap { $0 > 0 ? L("命中 \($0) 次") : nil }].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(Style.quiet)
                }
                Spacer(minLength: 0)
                Tag(text: rule.proxy, color: Outbound(target: rule.proxy).color)
            }
            .accessibilityElement(children: .combine)
            .contextMenu { Button(L("複製規則"), systemImage: "doc.on.doc") { copy([rule.type, rule.payload, rule.proxy].filter { !$0.isEmpty }.joined(separator: ",")) } }
        }
        if shown.isEmpty { Text(store.rules.isEmpty ? L("連接後才能讀到規則。") : L("沒有符合的規則")).font(.subheadline).foregroundStyle(Style.quiet) }
    }

    @ViewBuilder private var providers: some View {
        let shown = store.providers.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
        ForEach(shown) { item in
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name).font(.subheadline.weight(.medium)).foregroundStyle(Style.text).lineLimit(1)
                    Text([item.behavior, item.ruleCount.map { L("\($0) 條") }, item.updatedAt.flatMap(parseDate).map(ago)].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(Style.quiet)
                }
                Spacer()
                if store.updating.contains(item.name) { ProgressView() }
                else if item.vehicleType != "Inline" {
                    Button { Task { await store.update(item) } } label: { Image(systemName: "arrow.clockwise").frame(width: 44, height: 32) }
                        .buttonStyle(.borderless).disabled(!store.isOnline).accessibilityLabel(L("更新 \(item.name)"))
                }
            }
        }
        if shown.isEmpty { Text(L("沒有規則集")).font(.subheadline).foregroundStyle(Style.quiet) }
    }
}

struct LogsView: View {
    @Environment(Store.self) private var store
    @State private var level: LogLine.Level?
    @State private var search = ""
    @State private var logging = false
    @State private var asking = false

    private func setLogging(_ on: Bool) {
        Task { do { try await store.api.setLogging(on); logging = on } catch { store.problem = error.localizedDescription } }
    }

    var body: some View {
        let lines = store.logs.reversed().filter { (level == nil || $0.level == level) && (search.isEmpty || $0.text.localizedCaseInsensitiveContains(search)) }
        List {
            ForEach(lines) { line in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Tag(text: line.level.rawValue.uppercased(), color: line.level == .error ? Style.bad : line.level == .warning ? Style.slow : line.level == .info ? Style.info : Style.quiet)
                        Text(line.time, format: .dateTime.hour().minute().second()).font(.caption2.monospacedDigit()).foregroundStyle(Style.quiet)
                    }
                    Text(line.text).font(.caption.monospaced()).foregroundStyle(Style.text).textSelection(.enabled)
                }
                .contextMenu { Button(L("複製"), systemImage: "doc.on.doc") { copy(line.text) } }
            }
            if lines.isEmpty { Text(L("沒有符合的日誌")).font(.subheadline).foregroundStyle(Style.quiet) }
        }
        .surface()
        .searchable(text: $search, prompt: L("搜尋日誌")).autocorrectionDisabled()
        .navigationTitle(MorePage.logs.title).navigationBarTitleDisplayMode(.inline)
        .task(id: store.isOnline) { logging = store.isOnline ? (try? await store.api.isLogging()) ?? false : false }
        .confirmationDialog(L("寫到系統日誌？"), isPresented: $asking, titleVisibility: .visible) { Button(L("開啟")) { setLogging(true) } } message: { Text(L("用 USB 連接並已信任的電腦，可以看到 Rail 連了哪些網站。斷開 VPN 後會自動關閉。")) }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { store.logsPaused.toggle() } label: { Image(systemName: store.logsPaused ? "play.fill" : "pause.fill") }.accessibilityLabel(store.logsPaused ? L("繼續") : L("暫停"))
                Menu {
                    Picker(L("只看"), selection: $level) {
                        Text(L("全部")).tag(LogLine.Level?.none)
                        ForEach(LogLine.Level.allCases, id: \.self) { Text($0.rawValue.uppercased()).tag(LogLine.Level?.some($0)) }
                    }
                    Picker(L("接收級別"), selection: Binding { store.logLevel } set: { store.setLogLevel($0) }) {
                        ForEach(LogLine.Level.allCases, id: \.self) { Text($0.rawValue.uppercased()).tag($0.rawValue) }
                    }
                    .pickerStyle(.menu)
                    Toggle(L("寫到系統日誌（USB 調試）"), isOn: Binding { logging } set: { if $0 { asking = true } else { setLogging(false) } }).disabled(!store.isOnline)
                    ShareLink(L("分享日誌"), item: lines.reversed().map { "\($0.time.formatted(.iso8601)) \($0.level.rawValue) \($0.text)" }.joined(separator: "\n"))
                    Button(L("清空日誌"), systemImage: "trash", role: .destructive) { store.clearLogs() }
                } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel(L("更多操作"))
            }
        }
    }
}
