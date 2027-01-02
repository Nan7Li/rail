import SwiftUI

extension TailscaleStatus {
    var title: String {
        switch state {
        case "running": L("已連接"); case "needsLogin": L("需要登入"); case "starting": L("正在連接"); case "needsApproval": L("等待管理員批准")
        default: state
        }
    }
}

/// Until the network is up, one step with one button. Then its devices. What is rarely changed has a page of its own.
struct TailscaleView: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var status: TailscaleStatus?
    @State private var busy = false
    /// The user asked to log in and the link is not there yet.
    @State private var wanted = false
    @State private var slow = false
    @State private var leaving = false

    private enum Step: Equatable { case off, noVPN, connecting, login, approval, failed(String), running }
    private var on: Bool { session.isDemo || session.settings.tailscaleOn == true }
    private var step: Step {
        guard on else { return .off }
        guard session.isOn else { return .noVPN }
        switch status?.state {
        case "running": return .running
        case "needsLogin": return .login
        case "needsApproval": return .approval
        case "failed": return .failed(status?.error ?? "")
        default: return .connecting
        }
    }

    var body: some View {
        Group {
            if step == .running, let status { network(status) } else { prompt }
        }
        .settings("Tailscale")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { NavigationLink { TailscaleSettings(live: on && session.isOn) } label: { Image(systemName: "gearshape") }.accessibilityLabel(L("設定")) } }
        // Coming back from the browser the app connects to the core again; what was known stays on the page until then.
        .task(id: "\(on) \(session.isOn)") {
            guard on, session.isOn else { status = nil; return }
            await store.followTailscale { new in
                status = new
                if wanted, let url = new.login.url.flatMap(URL.init) { wanted = false; openURL(url) }
                if new.state == "running" || !(new.login.error ?? "").isEmpty { wanted = false }
            }
        }
        // Each step gets its own time before the page says that it takes long.
        .task(id: "\(step) \(wanted)") {
            slow = false
            guard step == .connecting || wanted else { return }
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled else { return }
            slow = true
            if wanted { try? await Task.sleep(for: .seconds(20)); if !Task.isCancelled { wanted = false } }
        }
    }

    // MARK: One step

    private var prompt: some View {
        let (symbol, color, title, text) = words
        return ScrollView {
            VStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 34, weight: .regular)).foregroundStyle(color).frame(width: 84, height: 84).background(color.opacity(0.12), in: .circle).padding(.bottom, 8).accessibilityHidden(true)
                Text(title).font(.title3.weight(.semibold)).foregroundStyle(Style.text)
                Text(text).font(.subheadline).foregroundStyle(Style.quiet)
                if slow { Text(L("連得比較久。請確認目前的節點能上網，也可以在右上角的設定換一個代理組。")).font(.subheadline).foregroundStyle(Style.slow) }
                action.padding(.top, 12)
            }
            .multilineTextAlignment(.center).frame(maxWidth: 340).frame(maxWidth: .infinity).padding(.horizontal, 24).padding(.top, 72)
            .animation(.smooth(duration: 0.25), value: step).animation(.smooth(duration: 0.25), value: slow)
        }
        .background(Style.page.ignoresSafeArea())
    }
    private var words: (String, Color, String, String) {
        switch step {
        case .off: ("point.3.connected.trianglepath.dotted", Style.accent, "Tailscale", L("iPhone 同時只能開一個 VPN。用這個功能，可以一邊用代理，一邊連到 Tailscale 裡的裝置，不需要官方 App。"))
        case .noVPN: ("power", Style.quiet, L("先連接 VPN"), L("Tailscale 在 Rail 的 VPN 裡運行。"))
        case .connecting, .running: ("point.3.connected.trianglepath.dotted", Style.accent, L("正在連接"), L("正在聯絡 Tailscale 的伺服器。"))
        case .login:
            if let error = status?.login.error, !error.isEmpty { ("exclamationmark.triangle", Style.bad, L("登入沒有成功"), error) }
            else { ("person.badge.key", Style.accent, L("需要登入"), L("會打開瀏覽器。登入後回到 Rail，裝置會自動出現。")) }
        case .approval: ("hourglass", Style.slow, L("等待管理員批准"), L("請在 Tailscale 的管理頁面批准這部手機。"))
        case .failed(let error): ("exclamationmark.triangle", Style.bad, L("Tailscale 沒有啟動"), error)
        }
    }
    @ViewBuilder private var action: some View {
        switch step {
        case .off: button(L("開啟")) { save { $0.tailscaleOn = true; if $0.tailscale == nil { $0.tailscale = .init() } } }
        case .noVPN: button(L("連接 VPN")) { run { await session.toggle() } }
        case .login:
            button(L("登入"), waits: wanted) { login() }
            if !(session.settings.tailscale?.authKey ?? "").isEmpty, !wanted { Button(L("用 Auth Key 登入")) { run { try await store.api.tailscaleLogin(byKey: true) } }.font(.subheadline).disabled(busy) }
        case .connecting: ProgressView().controlSize(.large)
        default: EmptyView()
        }
    }
    private func button(_ title: String, waits: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack { Text(title).opacity(busy || waits ? 0 : 1); if busy || waits { ProgressView().tint(Style.sign) } }
                .font(.headline).foregroundStyle(Style.sign).frame(maxWidth: 240).frame(height: 50).background(Style.accentDeep, in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.plain).disabled(busy || waits || session.isWorking)
    }
    /// One press: the link that is there, or a new one that opens as soon as it comes.
    private func login() {
        if let url = status?.login.url.flatMap(URL.init) { openURL(url); return }
        wanted = true
        guard status?.login.state != "fetching" else { return }
        Task { do { try await store.api.tailscaleLogin(byKey: false) } catch { wanted = false; store.problem = error.localizedDescription } }
    }

    // MARK: The network

    private func network(_ status: TailscaleStatus) -> some View {
        List {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "iphone").font(.title2).foregroundStyle(Style.accent).frame(width: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(status.own?.name ?? "—").font(.headline)
                        if let name = status.name, !name.isEmpty { Text(name).font(.footnote).foregroundStyle(Style.quiet).lineLimit(1) }
                    }
                    Spacer(minLength: 4)
                    Pill(text: L("已連接"), color: Style.good)
                }
                ForEach(status.own?.addrs ?? [], id: \.self) { ip in Button { copy(ip) } label: { LabeledContent { Image(systemName: "doc.on.doc") } label: { Text(ip).font(.footnote.monospaced()).foregroundStyle(Style.text) } } }
            }
            exit(status)
            devices(status)
            Section {
                Button(L("登出"), role: .destructive) { leaving = true }.disabled(busy)
                Button(L("關閉 Tailscale")) { save { $0.tailscaleOn = false } }.disabled(busy || session.isDemo)
            } footer: { Text(L("關閉會保留登入，下次打開就能用。登出後要重新登入。")) }
        }
        .confirmationDialog(L("登出 Tailscale？"), isPresented: $leaving, titleVisibility: .visible) {
            Button(L("登出"), role: .destructive) { run { try await store.api.tailscaleLogout() } }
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

    private func setExit(_ address: String) { save { $0.tailscale = $0.tailscale ?? .init(); $0.tailscale?.exitNode = address } }
    private func save(_ edit: (inout CoreSettings) -> Void) {
        var next = session.settings
        edit(&next)
        run { _ = await session.setSettings(next) }
    }
    private func run(_ action: @escaping () async throws -> Void) {
        busy = true
        Task {
            do { try await action() } catch { store.problem = error.localizedDescription }
            busy = false
        }
    }
}

/// All of it together is saved at once, because each change makes the core join the network again.
private struct TailscaleSettings: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let live: Bool
    @State private var draft = CoreSettings.Tailscale()
    @State private var subnets = ""
    @State private var busy = false
    @State private var asking = false

    var body: some View {
        Form {
            Section {
                Picker(L("連接 Tailscale 時使用"), selection: $draft.via) {
                    Text(L("自動")).tag(String?.none)
                    Text(L("直接連接")).tag(String?.some("DIRECT"))
                    ForEach(groups, id: \.self) { Text($0).tag(String?.some($0)) }
                }
            } footer: { Text(L("自動會使用主要代理組；填了自架伺服器時會直接連接。有些網絡不能直接連接 Tailscale，會一直停在「正在連接」。")) }
            Section {
                LabeledContent(L("這部手機的名稱")) { TextField("rail-iphone", text: $draft.hostname).multilineTextAlignment(.trailing) }
                Toggle(L("使用裝置分享的子網"), isOn: Binding { draft.acceptRoutes ?? !draft.subnets.isEmpty } set: { draft.acceptRoutes = $0 })
            }
            Section {
                SecureField("Auth Key", text: Binding { draft.authKey ?? "" } set: { draft.authKey = $0 })
                TextField(L("自架伺服器網址"), text: Binding { draft.controlURL ?? "" } set: { draft.controlURL = $0 }).keyboardType(.URL)
            } header: { Text(L("登入方式")) } footer: { Text(L("兩項都可以不填，直接在瀏覽器登入。Auth Key 可以免去瀏覽器登入。用 Headscale 時才要填伺服器網址。")) }
            Section {
                TextField(L("子網，例如 192.168.1.0/24"), text: $subnets, axis: .vertical).code()
            } header: { Text(L("固定經過 Tailscale 的子網")) } footer: { Text(L("一般不用填。子網沒有自動出現時，才在這裡加入，一行一個。")) }
        }
        .textInputAutocapitalization(.never).autocorrectionDisabled()
        .settings(L("Tailscale 設定"))
        .toolbar { ToolbarItem(placement: .confirmationAction) { if busy { ProgressView() } else { Button(L("儲存")) { if live { asking = true } else { save() } }.disabled(form == old) } } }
        .confirmationDialog(L("儲存並重新連接 Tailscale？"), isPresented: $asking, titleVisibility: .visible) { Button(L("儲存並重新連接")) { save() } } message: { Text(L("連到 Tailscale 裝置的連線會中斷一下。如果正在登入，要重新打開登入頁。")) }
        .onAppear { draft = old; subnets = old.subnets.joined(separator: "\n") }
    }

    private var old: CoreSettings.Tailscale { session.settings.tailscale ?? .init() }
    private var groups: [String] {
        let names = store.snapshot.visibleGroups(mode: .rule).map(\.name)
        if let via = draft.via, via != "DIRECT", !names.contains(via) { return [via] + names }
        return names
    }
    private var form: CoreSettings.Tailscale {
        func clean(_ text: String?) -> String? { let text = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""; return text.isEmpty ? nil : text }
        var new = draft
        // The exit node is chosen on the other page.
        new.exitNode = old.exitNode
        (new.hostname, new.authKey, new.controlURL, new.subnets) = (clean(draft.hostname) ?? "rail-iphone", clean(draft.authKey), clean(draft.controlURL), words(subnets))
        return new
    }
    private func save() {
        var next = session.settings
        next.tailscale = form
        busy = true
        Task { if await session.setSettings(next) { dismiss() }; busy = false }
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
