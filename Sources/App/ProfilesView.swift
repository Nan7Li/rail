import SwiftUI

/// Subscriptions, and the nodes that were added by hand.
struct ProfilesView: View {
    @Environment(Library.self) private var library
    @Environment(Session.self) private var session
    @State private var adding = false
    @State private var scanning = UserDefaults.standard.bool(forKey: "scan")
    @State private var removing: Profile?
    @State private var editing: PoolNode?
    @State private var newNode = UserDefaults.standard.bool(forKey: "form")

    var body: some View {
        @Bindable var session = session
        NavigationStack {
            List {
                Section(L("訂閱")) {
                    ForEach(library.profiles) { row($0) }
                    if library.profiles.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(L("還沒有訂閱")).font(.headline).foregroundStyle(Style.text)
                            Text(L("加入訂閱連結，或掃描二維碼。")).font(.subheadline).foregroundStyle(Style.quiet)
                            HStack(spacing: 10) {
                                Button(L("新增訂閱")) { adding = true }.buttonStyle(PillStyle(height: 38, wide: false))
                                Button(L("掃描二維碼")) { scanning = true }.buttonStyle(PillStyle(kind: .tinted, height: 38, wide: false))
                            }
                        }
                        .padding(.vertical, 6)
                    }
                }
                Section {
                    ForEach(library.manualNodes, id: \.name) { node in
                        Button { editing = node } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(node.name).font(.body.weight(.medium)).foregroundStyle(Style.text)
                                Text("\(node.type) · \(node.address)").font(.caption).foregroundStyle(Style.quiet).lineLimit(1).truncationMode(.middle)
                            }
                        }
                        .swipeActions { Button(L("刪除"), role: .destructive) { Task { await session.change { try library.removeNode(node.name) } } } }
                    }
                    Button(L("新增節點"), systemImage: "plus") { newNode = true }
                    Button(L("掃描二維碼"), systemImage: "qrcode.viewfinder") { scanning = true }
                    if !library.manualNodes.isEmpty {
                        Button(L("用這些節點建立配置"), systemImage: "point.topleft.down.to.point.bottomright.curvepath") {
                            Task { await session.change { try await library.compose(Recipe(items: library.manualNodes.map { .init(node: $0, name: $0.name) }), name: L("我的節點")) } }
                        }
                    }
                    NavigationLink(L("挑選節點組合配置")) { PoolView() }
                } header: { Text(L("我的節點")) }
                if !library.profiles.isEmpty {
                    Section { NavigationLink(L("全局覆寫")) { LayerView(title: L("全局覆寫"), profile: nil) }.badge(library.global.count) } footer: { Text(L("對所有配置有效的修改，用 YAML 或 JavaScript 寫。")) }
                }
            }
            .surface().controlBar()
            .contentMargins(.bottom, 76, for: .scrollContent)
            .navigationTitle(L("配置"))
            .refreshable { for profile in library.profiles where profile.url != nil { await session.change { try await library.update(profile.id) } } }
            .navigationDestination(for: UUID.self) { ProfileDetail(id: $0) }
            .confirmationDialog(L("刪除這個配置？"), isPresented: Binding { removing != nil } set: { if !$0 { removing = nil } }, titleVisibility: .visible, presenting: removing) { profile in
                Button(L("刪除"), role: .destructive) { Task { await session.change { try library.remove(profile.id) } } }
            } message: { Text(L("「\($0.name)」的覆寫和腳本也會一起刪除。")) }
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { scanning = true } label: { Image(systemName: "qrcode.viewfinder") }.accessibilityLabel(L("掃描二維碼"))
                    Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel(L("新增訂閱"))
                }
            }
            .background { Color.clear.scanner($scanning) }
            .sheet(isPresented: $adding) { AddProfile() }
            .sheet(isPresented: $newNode) { NodeForm() }
            .sheet(item: Binding { editing.map(Editing.init) } set: { editing = $0?.node }) { NodeForm($0.node) }
            .sheet(item: $session.incoming) { AddProfile(name: $0.name, text: $0.url) }
        }
    }
    private struct Editing: Identifiable { let node: PoolNode; var id: String { node.name } }

    private func row(_ profile: Profile) -> some View {
        let on = library.selected?.id == profile.id
        return HStack(spacing: 4) {
        Button { if !on { Task { await session.change { try library.select(profile.id) } } } } label: {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Style.accent : Style.quiet)
                VStack(alignment: .leading, spacing: 4) {
                    Text(profile.name).font(.body.weight(.medium)).foregroundStyle(Style.text).lineLimit(1)
                    Text(L("\(profile.nodes) 個節點 · \(ago(profile.updated))更新")).font(.caption).foregroundStyle(Style.quiet)
                    if let usage = profile.usage, usage.total > 0 {
                        ProgressView(value: min(1, Double(usage.used) / Double(usage.total))).tint(Style.fill)
                        Text("\(bytes(usage.used).text) / \(bytes(usage.total).text)").font(.caption2.monospacedDigit()).foregroundStyle(Style.quiet)
                    }
                }
                Spacer(minLength: 0)
                if library.busy.contains(profile.id) { ProgressView() }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
        NavigationLink(value: profile.id) { EmptyView() }.frame(width: 24).accessibilityLabel(L("編輯"))
        }
        .swipeActions {
            Button(L("刪除")) { removing = profile }.tint(Style.bad)
            if profile.url != nil { Button(L("更新")) { Task { await session.change { try await library.update(profile.id) } } }.tint(Style.accent) }
        }
    }
}

struct AddProfile: View {
    @Environment(Library.self) private var library
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State var name = ""
    @State var text = ""
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            SheetForm {
                Section {
                    TextField(L("名稱（選填）"), text: $name)
                    TextField(L("訂閱連結、節點連結或配置內容"), text: $text, axis: .vertical).lineLimit(3...8)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                } footer: { if let error { Text(error).foregroundStyle(Style.bad) } }
            }
            .navigationTitle(L("新增訂閱")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("取消")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { if busy { ProgressView() } else { Button(L("新增"), action: add).disabled(text.isEmpty) } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func add() {
        busy = true
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            defer { busy = false }
            do {
                let skipped: Int
                if text.lowercased().hasPrefix("http"), !text.contains("\n"), let host = URL(string: text)?.host() {
                    skipped = try await library.add(name: name.isEmpty ? host : name, url: text)
                } else { skipped = try await library.add(name: name, text: text) }
                dismiss()
                if skipped > 0 { session.store.problem = L("配置已加入，但有 \(skipped) 個節點連結看不懂，已略過。") }
                if library.needsApply { await session.apply() }
            } catch { self.error = error.localizedDescription }
        }
    }
}
