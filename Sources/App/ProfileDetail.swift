import SwiftUI

extension Layer {
    var count: Int { (overrideOn ? 1 : 0) + (scriptOn ? 1 : 0) }
}

struct ProfileDetail: View {
    @Environment(Session.self) private var session
    @Environment(Library.self) private var library
    let id: UUID
    @State private var name = ""
    @State private var url = ""
    @State private var composing = false

    var body: some View {
        if let profile = library.profiles.first(where: { $0.id == id }) {
            Form {
                Section(L("名稱")) { TextField(L("名稱"), text: $name).onSubmit(save) }
                if profile.url != nil {
                    Section {
                        TextField("https://", text: $url, axis: .vertical).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button(L("立即更新"), systemImage: "arrow.clockwise") { save(); Task { await session.change { try await library.update(id) } } }.disabled(library.busy.contains(id))
                    } header: { Text(L("訂閱連結")) } footer: {
                        if let hours = profile.interval { Text(L("每 \(hours) 小時更新一次，在打開 App 時進行。")) }
                    }
                }
                Section {
                    if profile.recipe != nil { Button(L("修改組合"), systemImage: "square.stack.3d.up") { composing = true } }
                    NavigationLink(L("覆寫與腳本")) { LayerView(title: L("覆寫與腳本"), profile: id) }.badge(profile.layer.count)
                    NavigationLink(L("原始內容")) { SourceView(id: id) }
                    NavigationLink(L("最終配置")) { ResultView(id: id) }
                }
                Section {
                    ForEach(profile.pins, id: \.self) { Text($0).font(.footnote.monospaced()) }
                        .onDelete { rows in Task { await session.change { try library.change(id) { $0.pins.remove(atOffsets: rows) } } } }
                    if profile.pins.isEmpty { Text(L("沒有固定的分流")).foregroundStyle(Style.quiet) }
                } header: { Text(L("固定分流")) } footer: { Text(L("在連線詳情裡可以把一個網站固定到指定出口，優先於其他規則。左滑刪除。")) }
            }
            .surface()
            .navigationTitle(profile.name).navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $composing, onDismiss: { name = library.profiles.first { $0.id == id }?.name ?? name }) {
                if let recipe = profile.recipe { ComposeView(recipe: recipe, id: id, name: profile.name) }
            }
            .onAppear { name = profile.name; url = profile.url ?? "" }
            .onDisappear(perform: save)
        }
    }

    private func save() {
        guard let now = library.profiles.first(where: { $0.id == id }) else { return }
        let (name, url) = (name.trimmingCharacters(in: .whitespaces), url.trimmingCharacters(in: .whitespacesAndNewlines))
        guard (!name.isEmpty && name != now.name) || (now.url != nil && !url.isEmpty && url != now.url) else { return }
        try? library.change(id) { if !name.isEmpty { $0.name = name }; if $0.url != nil, !url.isEmpty { $0.url = url } }
    }
}

/// Overrides and a script, for one profile or for all.
struct LayerView: View {
    @Environment(Session.self) private var session
    @Environment(Library.self) private var library
    let title: String
    let profile: UUID?
    @State private var layer = Layer()
    @State private var loaded = false
    @State private var result: (good: Bool, text: String)?
    @State private var checking = false

    private var saved: Layer { profile.flatMap { id in library.profiles.first { $0.id == id }?.layer } ?? library.global }

    var body: some View {
        Form {
            Section {
                Toggle(L("啟用覆寫"), isOn: $layer.overrideOn)
                editor($layer.override, L("覆寫內容"))
            } header: { Text(L("覆寫（YAML）")) } footer: { Text(L("直接寫要改的欄位，或用桌面版 Verge 的 version: 1 步驟格式。prepend-rules 加在最前面，append-rules 加在 MATCH 之前。")) }
            Section {
                Toggle(L("啟用腳本"), isOn: $layer.scriptOn)
                editor($layer.script, L("腳本內容"))
            } header: { Text(L("腳本（JavaScript）")) } footer: { Text(verbatim: "function main(config, profileName, context) { return config }") }
            Section {
                Button(L("檢查")) { Task { await check() } }.disabled(checking || library.selected == nil)
                if let result { Text(result.text).font(.footnote.monospaced()).foregroundStyle(result.good ? Style.good : Style.bad).textSelection(.enabled) }
            }
        }
        .surface()
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("儲存")) { Task { await save() } }.disabled(layer == saved || checking) } }
        .onAppear { if !loaded { layer = saved; loaded = true } }
        .onChange(of: layer) { result = nil }
    }

    private func editor(_ text: Binding<String>, _ label: String) -> some View {
        TextEditor(text: text).font(.footnote.monospaced()).frame(minHeight: 140)
            .textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityLabel(label)
    }

    private func check() async {
        guard let id = profile ?? library.selected?.id else { return }
        checking = true
        defer { checking = false }
        do {
            let done = try await library.compile(id, layer: profile == nil ? nil : layer, global: profile == nil ? layer : nil)
            result = (true, ([L("可以使用：\(done.nodes) 個節點，\(done.groups) 個代理組，\(done.rules) 條規則")] + done.warnings + done.log).joined(separator: "\n"))
        } catch { result = (false, error.localizedDescription) }
    }

    private func save() async {
        // A layer that does not work is not saved, so the next connection cannot fail because of it.
        if library.selected != nil || profile != nil { await check(); guard result?.good == true else { return } }
        let layer = layer
        await session.change { if let profile { try library.change(profile) { $0.layer = layer } } else { try library.setGlobal(layer) } }
    }
}

private struct SourceView: View {
    @Environment(Session.self) private var session
    @Environment(Library.self) private var library
    let id: UUID
    @State private var text = ""
    @State private var saved = ""
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let error { Text(error).font(.footnote).foregroundStyle(Style.bad).padding(12) }
            TextEditor(text: $text).font(.caption.monospaced()).textInputAutocapitalization(.never).autocorrectionDisabled()
                .scrollContentBackground(.hidden).accessibilityLabel(L("原始內容"))
        }
        .background(Style.page.ignoresSafeArea()).navigationTitle(L("原始內容")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(L("儲存")) {
                    Task {
                        do { try await library.edit(id, source: text); saved = text; error = nil } catch { self.error = error.localizedDescription; return }
                        if library.needsApply { await session.apply() }
                    }
                }
                .disabled(text == saved)
            }
        }
        .onAppear { if saved.isEmpty { saved = (try? library.source(id)) ?? ""; text = saved } }
    }
}

private struct ResultView: View {
    @Environment(Session.self) private var session
    @Environment(Library.self) private var library
    let id: UUID
    @State private var text = ""
    @State private var error: String?

    var body: some View {
        ScrollView {
            Text(error ?? text).font(.caption.monospaced()).foregroundStyle(error == nil ? Style.text : Style.bad)
                .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(16)
        }
        .overlay { if text.isEmpty, error == nil { ProgressView() } }
        .background(Style.page.ignoresSafeArea()).navigationTitle(L("最終配置")).navigationBarTitleDisplayMode(.inline)
        .toolbar { ShareLink(item: text).disabled(text.isEmpty) }
        .task { do { text = try await library.compile(id, settings: session.settings).yaml } catch { self.error = error.localizedDescription } }
    }
}
