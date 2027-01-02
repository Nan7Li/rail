import SwiftUI

/// Sends one site to a chosen exit, before all other rules.
struct PinView: View {
    @Environment(Session.self) private var session
    @Environment(Library.self) private var library
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var route: PinnedRoute

    var body: some View {
        NavigationStack {
            SheetForm {
                Section {
                    if route.kind != .address {
                        Picker(L("範圍"), selection: $route.kind) {
                            Text(L("只有這個域名")).tag(PinnedRoute.Kind.domain)
                            Text(L("包含子域名")).tag(PinnedRoute.Kind.suffix)
                        }
                    }
                    TextField(L("域名或 IP 段"), text: $route.value).font(.body.monospaced()).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Picker(L("出口"), selection: $route.target) {
                        ForEach(targets, id: \.self) { Text($0) }
                    }
                } footer: { Text(route.rule ?? L("內容不能用作規則")).font(.footnote.monospaced()) }
            }
            .navigationTitle(L("固定分流")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("取消")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("儲存"), action: save).disabled(route.rule == nil || library.selected == nil) }
            }
        }
        .presentationDetents([.medium])
    }

    private var targets: [String] {
        let names = store.snapshot.visibleGroups(mode: .rule).map(\.name) + ["DIRECT", "REJECT"]
        return names.contains(route.target) ? names : [route.target] + names
    }

    private func save() {
        guard let rule = route.rule, let id = library.selected?.id else { return }
        let subject = rule.split(separator: ",").prefix(2)
        dismiss()
        Task {
            await session.change {
                // A new choice for the same site replaces the old one.
                try library.change(id) { $0.pins = [rule] + $0.pins.filter { Array($0.split(separator: ",").prefix(2)) != Array(subject) } }
            }
        }
    }
}

struct ProbeView: View {
    @Environment(Store.self) private var store
    @State private var target = ""
    @State private var probe: RouteProbe?

    var body: some View {
        Form {
            Section {
                TextField(L("域名、網址或 IP"), text: $target).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().onSubmit(run)
                Button(L("探測"), action: run).disabled(target.trimmingCharacters(in: .whitespaces).isEmpty || store.rules.isEmpty)
            } footer: { if store.rules.isEmpty { Text(L("連接後才能讀到規則。")) } }
            if let probe {
                Section(L("結果")) {
                    if let rule = probe.rule, let index = probe.index {
                        LabeledContent(L("規則"), value: "#\(index + 1) \(rule.type) \(rule.payload)")
                        LabeledContent(L("出口"), value: store.snapshot.route(from: rule.proxy).joined(separator: " → "))
                    } else { Text(L("沒有規則符合")) }
                }
                if !probe.unknown.isEmpty {
                    Section {
                        ForEach(Array(probe.unknown.prefix(20).enumerated()), id: \.offset) { _, rule in LabeledContent("\(rule.type) \(rule.payload)", value: rule.proxy).font(.footnote) }
                    } header: { Text(L("可能更早符合")) } footer: { Text(L("這 \(probe.unknown.count) 條規則排在前面，但要由內核判斷，這裡不能確定。想看實際結果，打開網站後到「請求」查看。")) }
                }
            }
        }
        .surface()
        .navigationTitle(L("分流探測")).navigationBarTitleDisplayMode(.inline)
        .onChange(of: target) { probe = nil }
    }
    private func run() { probe = RouteProbe(rules: store.rules, target: target) }
}

struct DiagnosticsView: View {
    private enum Outcome { case good(String), bad(String) }
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    @State private var results: [(name: String, outcome: Outcome)] = []
    @State private var running = false

    var body: some View {
        List {
            Section {
                ForEach(results, id: \.name) { item in
                    HStack(alignment: .top, spacing: 10) {
                        switch item.outcome {
                        case .good(let text): line(item.name, text, "checkmark.circle.fill", Style.good)
                        case .bad(let text): line(item.name, text, "xmark.circle.fill", Style.bad)
                        }
                    }
                }
                if running { ProgressView().frame(maxWidth: .infinity) }
            } footer: { Text(L("會查詢 www.apple.com 的 DNS、用「延遲測試」的網址測試幾個節點，並向 api.ipify.org 詢問目前的出口 IP。")) }
        }
        .surface()
        .navigationTitle(L("網絡診斷")).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(L("開始")) { Task { await run() } }.disabled(running) } }
    }

    private func line(_ name: String, _ text: String, _ icon: String, _ color: Color) -> some View {
        Label { VStack(alignment: .leading, spacing: 2) { Text(name); Text(text).font(.caption).foregroundStyle(Style.quiet).textSelection(.enabled) } } icon: { Image(systemName: icon).foregroundStyle(color) }
    }

    private func run() async {
        running = true
        results = []
        defer { running = false }
        guard session.isOn else { return results = [(L("VPN"), .bad(L("沒有連接，請先連接 VPN。")))] }
        results.append((L("VPN"), .good(L("已連接"))))
        let api = store.api
        do { results.append((L("內核"), .good("Concord " + (try await api.version())))) } catch { return results.append((L("內核"), .bad(error.localizedDescription))) }
        do {
            let found = try await api.resolve("www.apple.com")
            results.append(("DNS", found.isEmpty ? .bad(L("沒有查到結果，DNS 伺服器可能連不上")) : .good(found.joined(separator: ", "))))
        } catch { results.append(("DNS", .bad(error.localizedDescription))) }
        let exit = store.snapshot.visibleGroups(mode: store.config?.runMode).first?.name
        for (title, name) in [(L("直連"), "DIRECT"), (L("代理"), exit)] {
            guard let name else { continue }
            let delay = try? await api.delay(of: name, provider: nil, url: name == "DIRECT" ? store.tests.direct : store.tests.proxy, timeout: 8000)
            if case .measured(let ms)? = delay { results.append((title, .good("\(name) · \(ms) ms"))) } else {
                results.append((title, .bad("\(name) · \((delay ?? .failed).label)\n" + (await store.reason(name)))))
            }
        }
        // The same way as the test on the page of nodes, which may fail where a single test does not.
        let nodes = Array(store.allTestable.filter { store.snapshot.nodes[$0]?.isBuiltIn == false }.prefix(5))
        if !nodes.isEmpty {
            var lines: [String] = [], good = 0
            for name in nodes {
                let delay = (try? await store.probe(name, store.snapshot.nodes[name])) ?? .failed
                if case .measured = delay { good += 1; lines.append("\(name) · \(delay.label)") } else { lines.append("\(name) · \(delay.label)：\(await store.reason(name))") }
            }
            let text = lines.joined(separator: "\n")
            results.append((L("節點測速"), good > 0 ? .good(text) : .bad(text)))
        }
        if session.isDemo { return }
        var request = URLRequest(url: URL(string: "https://api.ipify.org")!)
        request.timeoutInterval = 10
        if let (data, _) = try? await URLSession(configuration: .ephemeral).data(for: request), data.count < 64 { results.append((L("出口 IP"), .good(String(decoding: data, as: UTF8.self)))) }
        else { results.append((L("出口 IP"), .bad(L("查不到")))) }
    }
}

/// Shows who the two ways out look like, and opens well-known sites through one of them.
struct TestView: View {
    private struct Exit { var v4: String?; var v6: String?; var place: String?; var owner: String?; var edge: String? }
    private static let sites = [
        ("Cloudflare", "https://www.cloudflare.com/cdn-cgi/trace"), ("GitHub", "https://github.com"), ("Google", "https://www.google.com/generate_204"),
        ("YouTube", "https://www.youtube.com/generate_204"), ("Apple", "https://captive.apple.com/hotspot-detect.html"), ("ChatGPT", "https://chatgpt.com/favicon.ico"),
        ("Claude", "https://claude.ai/favicon.ico"), ("Meta", "https://www.meta.com"), ("Telegram", "https://web.telegram.org"),
        ("Netflix", "https://www.netflix.com/favicon.ico"), ("Bilibili", "https://www.bilibili.com/favicon.ico"),
    ]
    @Environment(Store.self) private var store
    @AppStorage("sites") private var custom = ""
    @State private var exit = "DIRECT"
    @State private var exits: [String: Exit] = [:]
    @State private var results: [String: Delay] = [:]
    @State private var waiting: Set<String> = []
    @State private var looking = false
    @State private var run = 0
    @State private var new = ""

    private var mine: [String] { custom.split(separator: "\n").map(String.init) }
    private var all: [(String, String)] { Self.sites + mine.map { (URL(string: $0)?.host() ?? $0, $0) } }

    var body: some View {
        List {
            Section {
                Picker(L("經過"), selection: $exit) {
                    ForEach(store.snapshot.visibleGroups(mode: .rule)) { Text($0.name).tag($0.name) }
                    Text("DIRECT").tag("DIRECT")
                }
            }
            card(L("直連"), "DIRECT")
            if exit != "DIRECT" { card(L("代理"), exit) }
            Section {
                ForEach(all, id: \.1) { name, url in
                    HStack { Text(name).lineLimit(1); Spacer(); DelayLabel(delay: results[url] ?? .untested, busy: waiting.contains(url)) }
                        .swipeActions { if mine.contains(url) { Button(L("刪除"), role: .destructive) { custom = mine.filter { $0 != url }.joined(separator: "\n") } } }
                }
                HStack {
                    TextField(L("加入網站，例如 example.com"), text: $new).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().onSubmit(add)
                    Button(L("新增"), action: add).disabled(new.isEmpty)
                }
            } header: { Text(L("網站")) } footer: { Text(L("能連上不代表服務在該地區可用。出口資料來自 ipify.org、ipinfo.io 和 Cloudflare。")) }
        }
        .surface()
        .navigationTitle(L("網絡測試")).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(L("開始")) { run += 1 }.disabled(!waiting.isEmpty || looking || !store.isOnline) } }
        .onAppear { if exit == "DIRECT", let first = store.snapshot.visibleGroups(mode: .rule).first { exit = first.name } }
        .onChange(of: exit) { results = [:]; exits = exits.filter { $0.key == "DIRECT" } }
        .task(id: run) { if run > 0 { async let a: Void = test(); async let b: Void = look(); _ = await (a, b) } }
    }

    private func card(_ title: String, _ node: String) -> some View {
        Section(title) {
            let info = exits[node]
            LabeledContent("IPv4") { if looking, info == nil { ProgressView() } else { Text(info?.v4 ?? "—").monospaced().textSelection(.enabled) } }
            LabeledContent("IPv6") { Text(info?.v6 ?? "—").monospaced().lineLimit(1).minimumScaleFactor(0.6).textSelection(.enabled) }
            if let place = info?.place { LabeledContent(L("位置"), value: place) }
            if let owner = info?.owner { LabeledContent(L("網絡營運商"), value: owner) }
            if let edge = info?.edge { LabeledContent(L("Cloudflare 節點"), value: edge) }
        }
    }

    private func add() {
        var url = new.trimmingCharacters(in: .whitespaces)
        if !url.contains("://") { url = "https://" + url }
        guard let host = URL(string: url)?.host(), !host.isEmpty else { return }
        if !all.contains(where: { $0.1 == url }) { custom = (mine + [url]).joined(separator: "\n") }
        new = ""
    }

    private func look() async {
        looking = true
        defer { looking = false }
        exits = [:]
        let api = store.api
        await withTaskGroup(of: (String, Exit).self) { group in
            for node in Set(["DIRECT", exit]) {
                group.addTask {
                    async let v4 = try? api.fetch("https://api.ipify.org", via: node)
                    async let v6 = try? api.fetch("https://api6.ipify.org", via: node)
                    async let info = try? api.fetch("https://ipinfo.io/json", via: node)
                    async let trace = try? api.fetch("https://www.cloudflare.com/cdn-cgi/trace", via: node)
                    struct Info: Decodable { var ip: String?; var city: String?; var country: String?; var org: String? }
                    let found = await info.flatMap { try? JSONDecoder().decode(Info.self, from: Data($0.body.utf8)) }
                    let edge = await trace?.body.split(separator: "\n").first { $0.hasPrefix("colo=") }.map { String($0.dropFirst(5)) }
                    func address(_ reply: Fetched?) -> String? { reply.flatMap { $0.status == 200 && $0.body.count < 46 ? $0.body : nil } }
                    let place = [found?.country.flatMap { Locale.current.localizedString(forRegionCode: $0) }, found?.city].compactMap { $0 }.joined(separator: " · ")
                    return (node, Exit(v4: address(await v4), v6: address(await v6), place: place.isEmpty ? nil : place, owner: found?.org, edge: edge))
                }
            }
            for await (node, info) in group { exits[node] = info }
        }
    }

    private func test() async {
        results = [:]
        waiting = Set(all.map(\.1))
        defer { waiting = [] }
        let (api, exit) = (store.api, exit)
        await withTaskGroup(of: (String, Delay?).self) { group in
            for (_, url) in all { group.addTask { (url, try? await api.delay(of: exit, provider: nil, url: url, timeout: 8000)) } }
            for await (url, delay) in group {
                // The result belongs to another exit if the choice changed meanwhile.
                if exit == self.exit { results[url] = delay }
                waiting.remove(url)
            }
        }
    }
}
