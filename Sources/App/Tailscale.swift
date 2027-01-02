import SwiftUI

extension TailscaleStatus {
    var title: String {
        switch state {
        case "running": L("已連接"); case "needsLogin": L("需要登入"); case "starting": L("正在連接"); case "needsApproval": L("等待管理員批准")
        default: state
        }
    }
}

struct TailscaleView: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var draft = CoreSettings.Tailscale()
    @State private var subnets = ""
    @State private var busy = false
    @State private var leaving = false
    @State private var status: TailscaleStatus?
    @State private var problem: String?
    @State private var since = Date.now
    @State private var slow = false

    private var on: Bool { session.isDemo || session.settings.tailscaleOn == true }

    var body: some View {
        Form {
            Section {
                Toggle(L("加入 Tailscale 網絡"), isOn: Binding { on } set: { new in save { $0.tailscaleOn = new; if $0.tailscale == nil { $0.tailscale = .init() } } }).disabled(busy)
            } footer: { Text(L("iPhone 同時只能開一個 VPN。用這個功能，可以一邊用代理，一邊連到 Tailscale 裡的裝置，不需要官方 App。")) }
            if on {
                state
                if let status, status.state == "running" { exit(status); devices(status) }
            }
            options
            if on, status != nil, status?.state != "needsLogin" {
                Section { Button(L("登出"), role: .destructive) { leaving = true } } footer: { Text(L("登出後，這部手機會離開 Tailscale 網絡，下次要重新登入。")) }
            }
        }
        .settings("Tailscale")
        .animation(.smooth(duration: 0.25), value: on)
        .toolbar { ToolbarItem(placement: .confirmationAction) { if busy { ProgressView() } else { Button(L("儲存")) { save { $0.tailscale = form } }.disabled(form == (session.settings.tailscale ?? .init())) } } }
        .confirmationDialog(L("登出 Tailscale？"), isPresented: $leaving, titleVisibility: .visible) {
            Button(L("登出"), role: .destructive) { run { try await store.api.tailscaleLogout() } }
        }
        .onAppear { draft = session.settings.tailscale ?? .init(); subnets = draft.subnets.joined(separator: "\n") }
        .task(id: on) {
            while !Task.isCancelled, on { await read(); try? await Task.sleep(for: .seconds(4)) }
            status = nil
        }
    }

    @ViewBuilder private var state: some View {
        Section(L("狀態")) {
            if !store.isOnline { Text(L("先連接 VPN。")) }
            else if let status {
                LabeledContent(L("狀態")) { HStack(spacing: 6) { Circle().fill(status.state == "running" ? Style.good : Style.slow).frame(width: 7, height: 7); Text(status.title) } }
                if let text = [status.error, status.login.error].compactMap({ $0 }).first(where: { !$0.isEmpty }) { Text(text).font(.footnote).foregroundStyle(Style.bad) }
                if status.state == "running" {
                    if let name = status.name, !name.isEmpty { LabeledContent(L("所屬網絡"), value: name) }
                    if let own = status.own {
                        LabeledContent(L("這部手機的名稱"), value: own.name)
                        ForEach(own.addrs, id: \.self) { ip in Button { copy(ip) } label: { LabeledContent { Image(systemName: "doc.on.doc") } label: { Text(ip).font(.footnote.monospaced()).foregroundStyle(Style.text) } } }
                    }
                } else if status.state == "starting", slow {
                    Text(proxied ? L("連得比較久。請確認現在用的節點能上網，或換一個節點再試。") : L("連得比較久。請打開下面的「透過代理連接」再試。")).font(.footnote).foregroundStyle(Style.slow)
                } else if let url = status.login.url.flatMap(URL.init) {
                    Button(L("在瀏覽器登入"), systemImage: "person.badge.key") { openURL(url) }
                } else if status.state == "needsLogin" {
                    Button(L("重新登入"), systemImage: "person.badge.key") { run { try await store.api.tailscaleLogin(byKey: !(session.settings.tailscale?.authKey ?? "").isEmpty) } }
                }
            } else if let problem { Text(problem).font(.footnote).foregroundStyle(Style.bad) } else { ProgressView() }
        }
    }

    private func exit(_ status: TailscaleStatus) -> some View {
        let choices = status.peers.filter(\.exitOption), now = session.settings.tailscale?.exitNode ?? ""
        return Section {
            Picker(L("出口節點"), selection: Binding { now } set: { setExit($0) }) {
                Text(L("不使用")).tag("")
                ForEach(choices) { Text($0.name).tag($0.addrs.first ?? $0.id) }
                if !now.isEmpty, !choices.contains(where: { $0.addrs.first == now }) { Text(now).tag(now) }
            }
            .disabled(busy)
            Toggle(L("使用裝置分享的子網"), isOn: Binding { accepts } set: { new in save { $0.tailscale?.acceptRoutes = new }; draft.acceptRoutes = new }).disabled(busy)
        } footer: { Text(choices.isEmpty ? L("網絡裡還沒有裝置可以當出口節點。") : L("選了出口節點後，可以在規則和代理組使用 TAILSCALE。")) }
    }

    private func devices(_ status: TailscaleStatus) -> some View {
        Section(L("裝置 \(status.peers.filter(\.online).count)/\(status.peers.count)")) {
            ForEach(status.peers.sorted { ($0.online ? 0 : 1, $0.name) < ($1.online ? 0 : 1, $1.name) }) { device in
                NavigationLink { DeviceView(device: device, isExit: session.settings.tailscale?.exitNode == device.addrs.first) { setExit($0) } } label: {
                    HStack(spacing: 12) {
                        Image(systemName: device.symbol).foregroundStyle(device.online ? Style.accent : Style.quiet).frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) { Text(device.name).lineLimit(1); Text(device.addrs.first ?? "").font(.caption.monospaced()).foregroundStyle(Style.quiet) }
                        Spacer(minLength: 0)
                        if device.exitOption { Tag(text: L("出口節點"), color: Style.accent) }
                        Circle().fill(device.online ? Style.good : Style.quiet.opacity(0.4)).frame(width: 8, height: 8).accessibilityLabel(device.online ? L("在線") : L("離線"))
                    }
                }
            }
        }
    }

    @ViewBuilder private var options: some View {
        Section {
            Toggle(L("透過代理連接"), isOn: Binding { proxied } set: { new in save { $0.tailscale = $0.tailscale ?? .init(); $0.tailscale?.proxied = new }; draft.proxied = new }).disabled(busy)
        } footer: { Text(L("用主要的代理組連接 Tailscale 的伺服器。有些網絡不能直接連接它，會一直停在「正在連接」。")) }
        Section {
            LabeledContent(L("這部手機的名稱")) { TextField("rail-iphone", text: $draft.hostname).multilineTextAlignment(.trailing) }
            SecureField("Auth Key", text: Binding { draft.authKey ?? "" } set: { draft.authKey = $0 })
            TextField(L("自架伺服器網址"), text: Binding { draft.controlURL ?? "" } set: { draft.controlURL = $0 }).keyboardType(.URL)
        } header: { Text(L("登入方式")) } footer: { Text(L("兩項都可以不填，直接在瀏覽器登入。Auth Key 可以免去瀏覽器登入。用 Headscale 時才要填伺服器網址。")) }
        .textInputAutocapitalization(.never).autocorrectionDisabled()
        Section {
            TextField(L("子網，例如 192.168.1.0/24"), text: $subnets, axis: .vertical).code()
        } header: { Text(L("固定經過 Tailscale 的子網")) } footer: { Text(L("一般不用填。子網沒有自動出現時，才在這裡加入，一行一個。")) }
    }

    private var accepts: Bool { session.settings.tailscale?.acceptRoutes ?? !(session.settings.tailscale?.subnets ?? []).isEmpty }
    private var proxied: Bool { session.settings.tailscale?.proxied ?? (session.settings.tailscale?.controlURL ?? "").isEmpty }
    private var form: CoreSettings.Tailscale {
        func clean(_ text: String?) -> String? { let text = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""; return text.isEmpty ? nil : text }
        var new = session.settings.tailscale ?? .init()
        (new.hostname, new.authKey, new.controlURL, new.subnets) = (clean(draft.hostname) ?? "rail-iphone", clean(draft.authKey), clean(draft.controlURL), words(subnets))
        return new
    }
    private func setExit(_ address: String) { save { $0.tailscale?.exitNode = address } }
    private func save(_ edit: (inout CoreSettings) -> Void) {
        var next = session.settings
        edit(&next)
        busy = true
        Task { _ = await session.setSettings(next); busy = false }
    }
    private func run(_ action: @escaping () async throws -> Void) {
        busy = true
        Task {
            do { try await action() } catch { store.problem = error.localizedDescription }
            await read()
            busy = false
        }
    }
    private func read() async {
        guard store.isOnline else { return }
        do {
            // Only what changed draws the page again.
            let new = try await store.api.tailscale()
            if new.state != status?.state { since = .now }
            if new != status { status = new }
            let late = new.state == "starting" && since.timeIntervalSinceNow < -15
            if late != slow { slow = late }
            problem = nil
        } catch { if status == nil { problem = error.localizedDescription } }
    }
}

private extension TailscaleStatus.Device {
    var symbol: String {
        switch (os ?? "").lowercased() {
        case "ios": "iphone"; case "android": "candybarphone"; case "macos": "laptopcomputer"; case "windows": "pc"; case "tvos": "appletv"; default: "server.rack"
        }
    }
}

private struct DeviceView: View {
    @Environment(Store.self) private var store
    let device: TailscaleStatus.Device
    @State var isExit: Bool
    let setExit: (String) -> Void
    @State private var ping: String?
    @State private var busy = false

    var body: some View {
        List {
            Section {
                LabeledContent(L("狀態"), value: device.online ? L("在線") : L("離線"))
                if !device.online, let seen = device.lastSeen, seen > 0 { LabeledContent(L("最後在線"), value: ago(Date(timeIntervalSince1970: Double(seen) / 1000))) }
                if let os = device.os, !os.isEmpty { LabeledContent(L("系統"), value: os) }
            }
            Section(L("地址")) {
                ForEach(device.addrs, id: \.self) { ip in Button { copy(ip) } label: { LabeledContent { Image(systemName: "doc.on.doc") } label: { Text(ip).font(.footnote.monospaced()).foregroundStyle(Style.text) } } }
            }
            Section {
                Button { test() } label: { LabeledContent { if busy { ProgressView() } else { Text(ping ?? "") } } label: { Label(L("測試延遲"), systemImage: "bolt") } }.disabled(busy || device.addrs.isEmpty)
                if device.exitOption, let address = device.addrs.first {
                    Toggle(L("用作出口節點"), isOn: Binding { isExit } set: { isExit = $0; setExit($0 ? address : "") })
                }
            }
            if let routes = device.routes, !routes.isEmpty { Section(L("分享的子網")) { ForEach(routes, id: \.self) { Text($0).font(.footnote.monospaced()) } } }
        }
        .settings(device.name)
    }
    private func test() {
        guard let address = device.addrs.first else { return }
        busy = true
        Task {
            do {
                let found = try await store.api.tailscalePing(address)
                ping = "\(max(1, found.latencyUs / 1000)) ms · " + (found.path == "direct" ? L("直接連接") : L("經過中繼"))
            } catch { ping = nil; store.problem = error.localizedDescription }
            busy = false
        }
    }
}
