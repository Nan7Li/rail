import SwiftUI

/// One value of a node. `path` is its place in the configuration, for example `reality-opts.public-key`.
struct NodeField: Identifiable {
    enum Kind { case text, secret, number, flag, list, choice([String]) }
    var path: String
    var title: String
    var kind = Kind.text
    var required = false
    var id: String { path }
}

/// What the form holds. Values it does not know stay as they were.
struct NodeDraft {
    static let types = ["vless", "vmess", "trojan", "ss", "hysteria2", "tuic", "anytls", "socks5", "http"]
    enum Security: String, CaseIterable { case none, tls, reality }
    private var original: [String: Any] = [:]
    var values: [String: String] = [:]
    var type = "vless"
    var security = Security.tls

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
        let own: [NodeField] = switch type {
        case "vless": [uuid, .init(path: "flow", title: L("流控"), kind: .choice(["xtls-rprx-vision"])), .init(path: "encryption", title: L("加密")), .init(path: "packet-encoding", title: L("UDP 編碼"), kind: .choice(["xudp", "packetaddr"]))]
        case "vmess": [uuid, .init(path: "alterId", title: "Alter ID", kind: .number), .init(path: "cipher", title: L("加密"), kind: .choice(["auto", "aes-128-gcm", "chacha20-poly1305", "none"]), required: true)]
        case "ss": [.init(path: "cipher", title: L("加密"), kind: .choice(["aes-128-gcm", "aes-256-gcm", "chacha20-ietf-poly1305", "2022-blake3-aes-128-gcm", "2022-blake3-aes-256-gcm", "2022-blake3-chacha20-poly1305"]), required: true), password]
        case "tuic": [uuid, password, .init(path: "congestion-controller", title: L("擁塞控制"), kind: .choice(["bbr", "cubic", "new_reno"]))]
        case "hysteria2": [password, .init(path: "ports", title: L("跳躍埠號")), .init(path: "obfs", title: L("混淆"), kind: .choice(["salamander"])), .init(path: "obfs-password", title: L("混淆密碼"), kind: .secret)]
        case "trojan", "anytls": [password]
        default: login
        }
        result.append((type.uppercased(), own))
        if hasTLS {
            result.append(("TLS", [
                .init(path: ["vless", "vmess"].contains(type) ? "servername" : "sni", title: L("伺服器名稱")),
                .init(path: "client-fingerprint", title: L("TLS 指紋"), kind: .choice(["chrome", "firefox", "safari", "ios", "random"])),
                .init(path: "alpn", title: "ALPN", kind: .list),
                .init(path: "skip-cert-verify", title: L("不檢查證書"), kind: .flag),
            ]))
        }
        if choosesSecurity, security == .reality {
            result.append(("REALITY", [.init(path: "reality-opts.public-key", title: L("公鑰"), required: true), .init(path: "reality-opts.short-id", title: "Short ID")]))
        }
        if ["vless", "vmess", "trojan"].contains(type) {
            var transport = [NodeField(path: "network", title: L("傳輸方式"), kind: .choice(type == "vless" ? ["ws", "grpc", "h2", "xhttp"] : type == "vmess" ? ["ws", "grpc", "h2"] : ["ws", "grpc"]))]
            switch values["network"] {
            case "ws": transport += [.init(path: "ws-opts.path", title: L("路徑")), .init(path: "ws-opts.headers.Host", title: "Host")]
            case "grpc": transport += [.init(path: "grpc-opts.grpc-service-name", title: L("服務名稱"))]
            case "h2": transport += [.init(path: "h2-opts.path", title: L("路徑")), .init(path: "h2-opts.host", title: "Host", kind: .list)]
            case "xhttp": transport += [.init(path: "xhttp-opts.path", title: L("路徑")), .init(path: "xhttp-opts.host", title: "Host")]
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
        return (1...65535).contains(Int(text("port")) ?? 0) ? nil : L("埠號要在 1 到 65535 之間")
    }

    /// The node as a configuration that the engine can read.
    func configuration() throws -> String {
        var node = original["type"] as? String == type ? original : [:]
        node["name"] = text("name"); node["type"] = type
        let fields = sections.flatMap(\.fields)
        for field in fields {
            let value = text(field.path)
            let new: Any? = switch field.kind {
            case .flag: value == "true" ? true : node[field.path] == nil ? nil : false
            case .number: Int(value)
            case .list: value.isEmpty ? nil : value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            default: value.isEmpty ? nil : value
            }
            Self.set(new, at: field.path.split(separator: ".").map(String.init)[...], in: &node)
        }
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
    private let old: PoolNode?

    init(_ node: PoolNode? = nil) { old = node; _draft = State(initialValue: node.map(NodeDraft.init) ?? NodeDraft()) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    row(.init(path: "name", title: L("名稱"), required: true))
                    Picker(L("協定"), selection: $draft.type) {
                        ForEach(NodeDraft.types.contains(draft.type) ? NodeDraft.types : NodeDraft.types + [draft.type], id: \.self) { Text($0) }
                    }
                    if draft.choosesSecurity {
                        Picker(L("安全層"), selection: $draft.security) {
                            Text(L("無")).tag(NodeDraft.Security.none); Text("TLS").tag(NodeDraft.Security.tls)
                            if draft.type == "vless" { Text("REALITY").tag(NodeDraft.Security.reality) }
                        }
                    }
                } footer: { if let error { Text(error).foregroundStyle(Style.bad) } }
                ForEach(draft.sections, id: \.title) { section in Section(section.title) { ForEach(section.fields) { row($0) } } }
                Section {
                    PasteButton(payloadType: String.self) { texts in if let text = texts.first { Task { @MainActor in await fill(text) } } }
                } header: { Text(L("從連結填寫")) } footer: { Text(L("先複製節點連結，再按貼上，表單會自動填好。")) }
            }
            .scrollContentBackground(.hidden).background(Style.page.ignoresSafeArea())
            .navigationTitle(old == nil ? L("新增節點") : L("編輯節點")).navigationBarTitleDisplayMode(.inline)
            .onChange(of: draft.type) { _, type in if type != "vless", draft.security == .reality { draft.security = .tls } }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("取消")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("儲存"), action: save).disabled(busy) }
            }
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
