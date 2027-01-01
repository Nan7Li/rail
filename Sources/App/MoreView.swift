import SwiftUI

enum MorePage: String, Hashable { case requests, rules }

struct MoreView: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    @AppStorage("look") private var look = Look.system

    var body: some View {
        @Bindable var session = session
        NavigationStack(path: $session.morePath) {
            List {
                Section {
                    NavigationLink(value: MorePage.requests) { LabeledContent { Text("\(store.connections.count)") } label: { Label(L("請求"), systemImage: "arrow.left.arrow.right") } }
                    NavigationLink(value: MorePage.rules) { LabeledContent { Text("\(store.rules.count)") } label: { Label(L("規則"), systemImage: "list.bullet") } }
                }
                Section { Picker(L("外觀"), selection: $look) { ForEach(Look.allCases, id: \.self) { Text($0.title) } } }
                Section {
                    Toggle(L("示範模式"), isOn: Binding { session.isDemo } set: { session.setDemo($0) })
                } footer: { Text(L("用虛構的資料試用介面，不會連接 VPN。")) }
                Section { LabeledContent(L("內核"), value: store.version.isEmpty ? "Concord" : store.version) } footer: {
                    Text(L("內核是 Concord，以 GPL-3.0 授權。"))
                }
            }
            .scrollContentBackground(.hidden).background(Style.page.ignoresSafeArea())
            .navigationTitle(L("更多"))
            .navigationDestination(for: MorePage.self) { page in
                switch page { case .requests: RequestsView(); case .rules: RulesView() }
            }
        }
    }
}

private struct RequestsView: View {
    @Environment(Store.self) private var store
    @State private var search = ""
    @State private var open: Connection?
    var body: some View {
        List(store.connections.filter { $0.matches(search) }) { item in
            Button { open = item } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.target).font(.subheadline.weight(.medium)).foregroundStyle(Style.text).lineLimit(1).truncationMode(.middle)
                        Text(item.route.joined(separator: " → ")).font(.caption).foregroundStyle(Style.quiet).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Text(bytes(item.download).text).font(.caption.monospacedDigit()).foregroundStyle(Style.good)
                }
            }
        }
        .scrollContentBackground(.hidden).background(Style.page.ignoresSafeArea())
        .searchable(text: $search, prompt: L("搜尋請求")).autocorrectionDisabled()
        .navigationTitle(L("請求")).navigationBarTitleDisplayMode(.inline)
        .onAppear { store.watchConnections(true) }.onDisappear { store.watchConnections(false) }
        .sheet(item: $open) { RequestDetail(item: $0) }
    }
}

/// What happened to one request, station by station.
private struct RequestDetail: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let item: Connection
    var body: some View {
        let stops = [("iPhone", item.source)] + [(L("規則"), item.ruleText)] + item.route.map { (store.snapshot.nodes[$0]?.isGroup == true ? L("代理組") : L("節點"), $0) } + [(L("網站"), item.target)]
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(stops.enumerated()), id: \.offset) { index, stop in
                        HStack(alignment: .top, spacing: 14) {
                            VStack(spacing: 0) {
                                Circle().strokeBorder(Style.accent, lineWidth: 3).frame(width: 15, height: 15)
                                Rectangle().fill(index == stops.count - 1 ? .clear : Style.accent).frame(width: 3, height: 42)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(stop.0).font(.caption).foregroundStyle(Style.quiet)
                                Text(stop.1.isEmpty ? "—" : stop.1).font(.subheadline.weight(.medium)).foregroundStyle(Style.text).textSelection(.enabled)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .panel().padding(16)
            }
            .background(Style.page.ignoresSafeArea())
            .navigationTitle(L("請求詳情")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("關閉")) { dismiss() } }
                ToolbarItem(placement: .destructiveAction) { Button(L("中斷連線"), role: .destructive) { Task { await store.close(item); dismiss() } } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct RulesView: View {
    @Environment(Store.self) private var store
    @State private var search = ""
    var body: some View {
        let rules = store.rules.enumerated().filter { _, rule in search.isEmpty || "\(rule.type) \(rule.payload) \(rule.proxy)".localizedCaseInsensitiveContains(search) }
        List(rules, id: \.offset) { _, rule in
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(rule.payload.isEmpty ? L("其他所有流量") : rule.payload).font(.subheadline.weight(.medium)).foregroundStyle(Style.text).lineLimit(1)
                    Text(rule.type).font(.caption).foregroundStyle(Style.quiet)
                }
                Spacer()
                Text(rule.proxy).font(.subheadline).foregroundStyle(Style.accent).lineLimit(1)
            }
            .accessibilityElement(children: .combine)
        }
        .scrollContentBackground(.hidden).background(Style.page.ignoresSafeArea())
        .searchable(text: $search, prompt: L("搜尋規則")).autocorrectionDisabled()
        .navigationTitle(L("規則")).navigationBarTitleDisplayMode(.inline)
    }
}
