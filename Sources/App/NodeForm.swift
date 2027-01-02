import SwiftUI

/// One value of a node. `path` is its place in the configuration, for example `reality-opts.public-key`.
struct NodeField: Identifiable {
    enum Kind { case text, long, secret, number, flag, list, choice([String]) }
    var path: String
    var title: String
    var kind = Kind.text
    var required = false
    var id: String { path }
}

/// What the form holds. Values it does not know stay as they were.
struct NodeDraft {
    static let types = ["vless", "vmess", "trojan", "ss", "hysteria2", "tuic", "anytls", "socks5", "http", "snell", "wireguard", "ssh"]
    static func title(_ type: String) -> String {
        ["vless": "VLESS", "vmess": "VMess", "trojan": "Trojan", "ss": "Shadowsocks", "hysteria2": "Hysteria2", "tuic": "TUIC", "anytls": "AnyTLS", "socks5": "SOCKS5", "http": "HTTP", "snell": "Snell", "wireguard": "WireGuard", "ssh": "SSH"][type] ?? type
    }
    enum Security: String, CaseIterable { case none, tls, reality }
    private var original: [String: Any] = [:]
    var values: [String: String] = [:]
    var type = "vless"
    var security = Security.tls
    /// VLESS Encryption, nil without it.
    var encryption: VLESSEncryption?

    init() {}
    init(_ node: PoolNode) {
        original = (try? JSONSerialization.jsonObject(with: Data(node.definition.utf8))) as? [String: Any] ?? [:]
        type = node.type
        security = original["reality-opts"] != nil ? .reality : original["tls"] as? Bool == true ? .tls : .none
        func read(_ value: Any, _ path: String) {
            if let map = value as? [String: Any] { for (key, value) in map { read(value, path.isEmpty ? key : "\(path).\(key)") } }
            else if let list = value as? [Any] { values[path] = list.map { "\($0)" }.joined(separator: ", ") }
            else if let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() { values[path] = number.boolValue ? "true" : "" }
            else { values[path] = "\(value)" }
        }
        read(original, "")
        if let text = values["encryption"], !text.isEmpty, text != "none" {
            encryption = VLESSEncryption(text) ?? { var own = VLESSEncryption(); own.keys = text; return own }()
        }
    }

    /// Only these leave encryption to the user; the others always or never have it.
    var choosesSecurity: Bool { ["vless", "vmess", "http"].contains(type) }
    private var hasTLS: Bool { choosesSecurity ? security != .none : ["trojan", "hysteria2", "tuic", "anytls"].contains(type) }

    var sections: [(title: String, fields: [NodeField])] {
        var result: [(title: String, fields: [NodeField])] = [
            (L("伺服器"), [.init(path: "server", title: L("地址"), required: true), .init(path: "port", title: L("埠號"), kind: .number, required: true)]),
        ]
        let password = NodeField(path: "password", title: L("密碼"), kind: .secret, required: true)
        let uuid = NodeField(path: "uuid", title: "UUID", kind: .secret, required: true)
        let login = [NodeField(path: "username", title: L("使用者名稱")), NodeField(path: "password", title: L("密碼"), kind: .secret)]
        // Snell 6 shapes its traffic itself. Its mode has to be that of the server.
        let snell: [NodeField] = values["version"] == "6"
            ? [NodeField(path: "mode", title: L("模式"), kind: .choice(["unshaped", "unsafe-raw"])), NodeField(path: "userkey", title: L("使用者密鑰"), kind: .secret)]
            : [NodeField(path: "obfs-opts.mode", title: L("混淆"), kind: .choice(["http", "tls"])), NodeField(path: "obfs-opts.host", title: L("混淆域名"))]
        let own: [NodeField] = switch type {
        case "vless": [uuid, .init(path: "flow", title: L("流控"), kind: .choice(["xtls-rprx-vision"])), .init(path: "packet-encoding", title: L("UDP 編碼"), kind: .choice(["xudp", "packetaddr"]))]
        case "vmess": [uuid, .init(path: "alterId", title: "Alter ID", kind: .number), .init(path: "cipher", title: L("加密"), kind: .choice(["auto", "aes-128-gcm", "chacha20-poly1305", "none"]), required: true)]
        case "ss": [.init(path: "cipher", title: L("加密"), kind: .choice(["aes-128-gcm", "aes-256-gcm", "chacha20-ietf-poly1305", "2022-blake3-aes-128-gcm", "2022-blake3-aes-256-gcm", "2022-blake3-chacha20-poly1305"]), required: true), password, .init(path: "udp-over-tcp", title: "UDP over TCP", kind: .flag)]
        case "tuic": [uuid, password, .init(path: "congestion-controller", title: L("擁塞控制"), kind: .choice(["bbr", "cubic", "new_reno"])), .init(path: "udp-relay-mode", title: L("UDP 轉發方式"), kind: .choice(["native", "quic"]))]
        case "hysteria2": [password, .init(path: "ports", title: L("跳躍埠號")), .init(path: "hop-interval", title: L("跳躍間隔（秒）")), .init(path: "up", title: L("上傳頻寬（Mbps）")), .init(path: "down", title: L("下載頻寬（Mbps）")), .init(path: "obfs", title: L("混淆"), kind: .choice(["salamander"])), .init(path: "obfs-password", title: L("混淆密碼"), kind: .secret)]
        case "trojan", "anytls": [password]
        case "snell": [.init(path: "psk", title: "PSK", kind: .secret, required: true), .init(path: "version", title: L("版本"), kind: .choice(["1", "2", "3", "4", "5", "6"]), required: true), .init(path: "reuse", title: L("重用連線"), kind: .flag)] + snell
        case "wireguard": [.init(path: "private-key", title: L("私鑰"), kind: .secret, required: true), .init(path: "public-key", title: L("對方的公鑰"), required: true), .init(path: "pre-shared-key", title: L("預共享密鑰"), kind: .secret),
                           .init(path: "ip", title: L("本機 IPv4"), required: true), .init(path: "ipv6", title: L("本機 IPv6")), .init(path: "mtu", title: "MTU", kind: .number), .init(path: "persistent-keepalive", title: L("保持連線（秒）"), kind: .number)]
        case "ssh": [.init(path: "username", title: L("使用者名稱"), required: true), .init(path: "password", title: L("密碼"), kind: .secret), .init(path: "private-key", title: L("私鑰"), kind: .long), .init(path: "private-key-passphrase", title: L("私鑰的密碼"), kind: .secret), .init(path: "host-key", title: L("伺服器公鑰"), kind: .list)]
        default: login
        }
        result.append((Self.title(type), own))
        if type == "ss" {
            var plugin = [NodeField(path: "plugin", title: L("插件"), kind: .choice(["obfs", "v2ray-plugin", "shadow-tls"]))]
            switch values["plugin"] {
            case "obfs": plugin += [.init(path: "plugin-opts.mode", title: L("模式"), kind: .choice(["http", "tls"]), required: true), .init(path: "plugin-opts.host", title: "Host")]
            case "v2ray-plugin": plugin += [.init(path: "plugin-opts.host", title: "Host"), .init(path: "plugin-opts.path", title: L("路徑")), .init(path: "plugin-opts.tls", title: "TLS", kind: .flag), .init(path: "plugin-opts.skip-cert-verify", title: L("不檢查證書"), kind: .flag)]
            case "shadow-tls": plugin += [.init(path: "plugin-opts.host", title: L("伺服器名稱"), required: true), .init(path: "plugin-opts.password", title: L("密碼"), kind: .secret), .init(path: "plugin-opts.version", title: L("版本"), kind: .choice(["1", "2", "3"]), required: true)]
            default: break
            }
            result.append((L("插件"), plugin))
        }
        if hasTLS {
            var tls: [NodeField] = [
                .init(path: ["vless", "vmess"].contains(type) ? "servername" : "sni", title: L("伺服器名稱")),
                .init(path: "client-fingerprint", title: L("TLS 指紋"), kind: .choice(["chrome", "firefox", "safari", "ios", "random"])),
                .init(path: "alpn", title: "ALPN", kind: .list),
                .init(path: "skip-cert-verify", title: L("不檢查證書"), kind: .flag),
            ]
            if type != "http", !(choosesSecurity && security == .reality) {
                tls.append(.init(path: "ech-opts.enable", title: "ECH", kind: .flag))
                if values["ech-opts.enable"] == "true" { tls.append(.init(path: "ech-opts.config", title: L("ECH 設定"), kind: .long)) }
            }
            result.append(("TLS", tls))
        }
        if choosesSecurity, security == .reality {
            result.append(("REALITY", [.init(path: "reality-opts.public-key", title: L("公鑰"), required: true), .init(path: "reality-opts.short-id", title: "Short ID"), .init(path: "reality-opts.support-x25519mlkem768", title: "X25519MLKEM768", kind: .flag)]))
        }
        if ["vless", "vmess", "trojan"].contains(type) {
            var transport = [NodeField(path: "network", title: L("傳輸方式"), kind: .choice(type == "vless" ? ["ws", "grpc", "h2", "xhttp"] : type == "vmess" ? ["ws", "grpc", "h2"] : ["ws", "grpc"]))]
            switch values["network"] {
            case "ws": transport += [.init(path: "ws-opts.path", title: L("路徑")), .init(path: "ws-opts.headers.Host", title: "Host"), .init(path: "ws-opts.v2ray-http-upgrade", title: "HTTPUpgrade", kind: .flag), .init(path: "ws-opts.max-early-data", title: "Early Data", kind: .number)]
            case "grpc": transport += [.init(path: "grpc-opts.grpc-service-name", title: L("服務名稱"))]
            case "h2": transport += [.init(path: "h2-opts.path", title: L("路徑")), .init(path: "h2-opts.host", title: "Host", kind: .list)]
            case "xhttp": transport += [.init(path: "xhttp-opts.path", title: L("路徑")), .init(path: "xhttp-opts.host", title: "Host"), .init(path: "xhttp-opts.mode", title: L("模式"), kind: .choice(["auto", "packet-up", "stream-up", "stream-one"])),
                                           .init(path: "xhttp-opts.x-padding-bytes", title: L("填充長度")), .init(path: "xhttp-opts.no-grpc-header", title: L("不帶 gRPC 標頭"), kind: .flag)]
            default: break
            }
            result.append((L("傳輸"), transport))
        }
        result.append((L("進階設定"), [.init(path: "udp", title: "UDP", kind: .flag), .init(path: "tfo", title: "TCP Fast Open", kind: .flag)]))
        return result
    }

    private func text(_ path: String) -> String { (values[path] ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    /// The title of the first value that is missing or wrong.
    var problem: String? {
        if text("name").isEmpty { return L("請填寫名稱") }
        for field in sections.flatMap(\.fields) {
            let value = text(field.path)
            if field.required, value.isEmpty { return L("請填寫\(field.title)") }
            if case .number = field.kind, !value.isEmpty, Int(value) == nil { return L("\(field.title)要填數字") }
        }
        if type == "vless", let problem = encryption?.problem {
            return switch problem {
            case .noKey: L("請填寫 VLESS Encryption 的公鑰")
            case .wrongKey: L("VLESS Encryption 的公鑰不完整，請重新複製")
            case .server: L("這是伺服器用的 decryption，這裡要填客戶端用的 encryption")
            }
        }
        if type == "snell", text("version") == "6", !(12...255).contains(text("psk").utf8.count) { return L("Snell v6 的 PSK 要有 12 到 255 個字元") }
        return (1...65535).contains(Int(text("port")) ?? 0) ? nil : L("埠號要在 1 到 65535 之間")
    }

    /// The node as a configuration that the engine can read.
    func configuration() throws -> String {
        var node = original["type"] as? String == type ? original : [:]
        node["name"] = text("name"); node["type"] = type
        let fields = sections.flatMap(\.fields)
        // The options of another plugin mean nothing to this one.
        if text("plugin") != original["plugin"] as? String ?? "" { node["plugin-opts"] = nil }
        for field in fields {
            let value = text(field.path)
            let new: Any? = switch field.kind {
            case .flag: value == "true" ? true : node[field.path] == nil ? nil : false
            case .number: Int(value)
            case .choice where field.path == "version" || field.path.hasSuffix(".version"): Int(value)
            case .list: value.isEmpty ? nil : value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            default: value.isEmpty ? nil : value
            }
            Self.set(new, at: field.path.split(separator: ".").map(String.init)[...], in: &node)
        }
        if type == "ss", text("plugin") == "v2ray-plugin" { Self.set("websocket", at: ["plugin-opts", "mode"], in: &node) }
        if type == "snell" {
            if text("version") != "6" { node["mode"] = nil; node["userkey"] = nil }
            // The engine refuses a node of version 6 with the old obfuscation.
            else if ["http", "tls"].contains(text("obfs-opts.mode")) { node["obfs-opts"] = nil }
        }
        if type == "vless" { node["encryption"] = encryption?.text }
        if choosesSecurity { node["tls"] = security != .none; if security != .reality { node["reality-opts"] = nil } }
        for (network, key) in [("ws", "ws-opts"), ("grpc", "grpc-opts"), ("h2", "h2-opts"), ("xhttp", "xhttp-opts")] where text("network") != network { node[key] = nil }
        return String(decoding: try JSONSerialization.data(withJSONObject: ["proxies": [node]]), as: UTF8.self)
    }

    private static func set(_ value: Any?, at path: ArraySlice<String>, in map: inout [String: Any]) {
        guard let key = path.first else { return }
        guard path.count > 1 else { map[key] = value; return }
        var inner = map[key] as? [String: Any] ?? [:]
        set(value, at: path.dropFirst(), in: &inner)
        map[key] = inner.isEmpty ? nil : inner
    }
}

struct NodeForm: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var draft: NodeDraft
    @State private var error: String?
    @State private var busy = false
    @State private var scanning = false
    private let old: PoolNode?

    init(_ node: PoolNode? = nil) { old = node; _draft = State(initialValue: node.map(NodeDraft.init) ?? NodeDraft()) }

    var body: some View {
        NavigationStack {
            SheetForm {
                Section {
                    row(.init(path: "name", title: L("名稱"), required: true))
                    Picker(L("協定"), selection: $draft.type) {
                        ForEach(NodeDraft.types.contains(draft.type) ? NodeDraft.types : NodeDraft.types + [draft.type], id: \.self) { Text(NodeDraft.title($0)) }
                    }
                    if draft.choosesSecurity {
                        Picker(L("安全層"), selection: $draft.security) {
                            Text(L("無")).tag(NodeDraft.Security.none); Text("TLS").tag(NodeDraft.Security.tls)
                            if draft.type == "vless" { Text("REALITY").tag(NodeDraft.Security.reality) }
                        }
                    }
                } footer: { if let error { Text(error).foregroundStyle(Style.bad) } }
                ForEach(draft.sections, id: \.title) { section in
                    Section(section.title) { ForEach(section.fields) { row($0) } }
                    if draft.type == "vless", section.title == NodeDraft.title("vless") { encryption }
                }
                Section {
                    PasteButton(payloadType: String.self) { texts in if let text = texts.first { Task { @MainActor in await fill(text) } } }
                    Button(L("掃描二維碼"), systemImage: "qrcode.viewfinder") { scanning = true }
                } header: { Text(L("從連結填寫")) } footer: { Text(L("先複製節點連結，再按貼上，表單會自動填好。")) }
            }
            .sheet(isPresented: $scanning) {
                ScanView { code in
                    switch code {
                    case .nodes(let text): Task { @MainActor in await fill(text) }
                    case .subscription: error = L("這是訂閱的二維碼，請到「配置」頁掃描。")
                    }
                }
            }
            .navigationTitle(old == nil ? L("新增節點") : L("編輯節點")).navigationBarTitleDisplayMode(.inline)
            .onChange(of: draft.type) { _, type in if type != "vless", draft.security == .reality { draft.security = .tls } }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("取消")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("儲存"), action: save).disabled(busy) }
            }
        }
    }

    private var encryption: some View {
        let own = Binding { draft.encryption ?? .init() } set: { draft.encryption = $0 }
        return Section {
            Toggle(L("開啟"), isOn: Binding { draft.encryption != nil } set: { draft.encryption = $0 ? .init() : nil })
            if draft.encryption != nil {
                // The whole text from the server's owner fills everything below.
                TextField(L("公鑰，或整串 encryption"), text: Binding { own.wrappedValue.keys } set: { text in
                    if let whole = VLESSEncryption(text) { own.wrappedValue = whole } else { own.wrappedValue.keys = text }
                }, axis: .vertical).lineLimit(2...6).code().accessibilityLabel(L("公鑰"))
                Picker(L("外觀"), selection: own.look) { ForEach(VLESSEncryption.looks, id: \.self) { Text($0) } }
                Picker(L("握手"), selection: own.trip) { Text("0-RTT").tag("0rtt"); Text("1-RTT").tag("1rtt"); if !VLESSEncryption.trips.contains(own.wrappedValue.trip) { Text(own.wrappedValue.trip).tag(own.wrappedValue.trip) } }
                LabeledContent(L("填充")) { TextField(L("選填"), text: own.padding).multilineTextAlignment(.trailing).keyboardType(.numbersAndPunctuation).autocorrectionDisabled() }
            }
        } header: { Text("VLESS Encryption") } footer: {
            Text(L("把 mlkem768x25519plus 開頭的整串貼到公鑰欄，其他欄位會自動填好。外觀要和伺服器一樣。"))
        }
    }

    @ViewBuilder private func row(_ field: NodeField) -> some View {
        let value = Binding { draft.values[field.path] ?? "" } set: { draft.values[field.path] = $0 }
        switch field.kind {
        case .flag: Toggle(field.title, isOn: Binding { value.wrappedValue == "true" } set: { value.wrappedValue = $0 ? "true" : "" })
        case .choice(let choices):
            Picker(field.title, selection: value) {
                Text(field.required ? L("請選擇") : L("預設")).tag("")
                ForEach(choices.contains(value.wrappedValue) || value.wrappedValue.isEmpty ? choices : choices + [value.wrappedValue], id: \.self) { Text($0) }
            }
        case .long:
            VStack(alignment: .leading, spacing: 6) {
                Text(field.title)
                TextField(field.required ? L("必填") : L("選填"), text: value, axis: .vertical).lineLimit(1...6).code().accessibilityLabel(field.title)
            }
        default:
            LabeledContent(field.title) {
                let hint = field.required ? L("必填") : L("選填")
                Group { if case .secret = field.kind { SecureField(hint, text: value) } else { TextField(hint, text: value) } }
                    .multilineTextAlignment(.trailing).autocorrectionDisabled().textInputAutocapitalization(.never)
                    .keyboardType({ if case .number = field.kind { .numberPad } else { .default } }()).accessibilityLabel(field.title)
            }
        }
    }

    @MainActor private func fill(_ text: String) async {
        do {
            guard let node = try await library.engine.nodes(in: text).first else { throw EngineError(message: L("裡面沒有節點")) }
            draft = NodeDraft(node); error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func save() {
        if let problem = draft.problem { error = problem; return }
        busy = true
        Task {
            defer { busy = false }
            do {
                try await library.addNodes(draft.configuration())
                if let old, old.name != draft.values["name"]?.trimmingCharacters(in: .whitespacesAndNewlines) { try library.removeNode(old.name) }
                dismiss()
            } catch { self.error = error.localizedDescription }
        }
    }
}
