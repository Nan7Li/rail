import SwiftUI

/// The groups as cards. A card grows in place to choose a node.
struct GroupsView: View {
    enum Kind: CaseIterable {
        case service, region, nodes
        var title: String { switch self { case .service: L("服務"); case .region: L("地區"); case .nodes: L("全部節點") } }
    }

    @Environment(Store.self) private var store
    @Environment(Session.self) private var session
    @Environment(\.accessibilityReduceMotion) private var still
    @Namespace private var space
    @State private var kind = Kind.service
    @State private var open = UserDefaults.standard.string(forKey: "group")
    @State private var search = ""
    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        let groups = store.snapshot.visibleGroups(mode: store.config?.runMode)
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Picker(L("分類"), selection: $kind) { ForEach(Kind.allCases, id: \.self) { Text($0.title) } }.pickerStyle(.segmented)
                    if groups.isEmpty { empty } else if kind == .nodes { nodes } else { cards(groups) }
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
                .animation(still ? nil : .smooth(duration: 0.25), value: kind)
            }
            .controlBar()
            .background(Style.page.ignoresSafeArea())
            .navigationTitle(L("代理"))
            .toolbar {
                Button { store.progress == nil ? store.test(store.allTestable) : store.stopTesting() } label: {
                    if let progress = store.progress { Text("\(progress.done)/\(progress.total)").monospacedDigit() } else { Image(systemName: "bolt") }
                }
                .disabled(!store.isOnline).accessibilityLabel(store.progress == nil ? L("測速全部") : L("停止測速"))
            }
            .refreshable { await store.refresh() }
        }
        .accessibilityHidden(open != nil)
        .overlay {
            if let index = groups.firstIndex(where: { $0.name == open }) {
                ZStack {
                    Color.black.opacity(0.35).ignoresSafeArea().onTapGesture { show(nil) }.accessibilityHidden(true)
                    NodePicker(group: groups[index], color: Style.line(index)) { show(nil) }
                        .matchedGeometryEffect(id: groups[index].name, in: space)
                        .padding(.horizontal, 16).padding(.vertical, 24)
                }
                .transition(.opacity)
            }
        }
        .toolbar(open == nil ? .visible : .hidden, for: .tabBar)
    }

    private func show(_ name: String?) { withAnimation(still ? nil : .spring(duration: 0.35, bounce: 0.15)) { open = name } }

    @ViewBuilder private var empty: some View {
        if store.config?.runMode == .direct {
            ContentUnavailableView(L("現在是直連模式"), systemImage: "arrow.right", description: Text(L("所有連線都不經過節點。")))
        } else {
            ContentUnavailableView(L("還沒有代理組"), systemImage: "point.topleft.down.to.point.bottomright.curvepath", description: Text(L("連接後會在這裡顯示。")))
        }
    }

    private func cards(_ groups: [Proxy]) -> some View {
        let shown = groups.enumerated().filter { GroupLook.isRegion($0.element.name) == (kind == .region) }
        return LazyVGrid(columns: columns, spacing: 12) {
            ForEach(shown, id: \.element.name) { index, group in
                Button { show(group.name) } label: { GroupCard(group: group, color: Style.line(index)) }
                    .buttonStyle(.plain)
                    .matchedGeometryEffect(id: group.name, in: space, isSource: open != group.name)
                    .opacity(open == group.name ? 0 : 1)
            }
        }
        .overlay { if shown.isEmpty { Text(L("這個分類沒有代理組")).font(.subheadline).foregroundStyle(Style.quiet).padding(.top, 80) } }
    }

    private var nodes: some View {
        let all = store.allTestable.filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }
        return VStack(spacing: 12) {
            TextField(L("搜尋節點"), text: $search).autocorrectionDisabled().textInputAutocapitalization(.never)
                .padding(12).background(Style.card, in: .rect(cornerRadius: 12))
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(all, id: \.self) { name in
                    Button { store.test([name]) } label: { NodeTile(name: name, chosen: false, color: Style.accent, fill: Style.card) }
                        .buttonStyle(.plain).disabled(store.progress != nil).accessibilityHint(L("測速"))
                }
            }
        }
    }
}

private struct GroupCard: View {
    @Environment(Store.self) private var store
    let group: Proxy
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                GroupIcon(group: group, color: color)
                Spacer(minLength: 4)
                GroupState(group: group)
            }
            Spacer(minLength: 16)
            Text(group.name).font(.title3.weight(.semibold)).foregroundStyle(Style.text).lineLimit(1).minimumScaleFactor(0.75)
            Text(group.now ?? L("\(group.all?.count ?? 0) 個節點")).font(.footnote).foregroundStyle(Style.quiet).lineLimit(1).padding(.top, 2)
        }
        .padding(14).frame(maxWidth: .infinity, minHeight: 124, alignment: .leading)
        .background(Style.card, in: .rect(cornerRadius: 20))
        .contentShape(.rect(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }
}

/// The delay, or a word for groups that do not use a node now.
private struct GroupState: View {
    @Environment(Store.self) private var store
    let group: Proxy
    var body: some View {
        let last = store.snapshot.route(from: group.name).last ?? group.name
        switch store.snapshot.nodes[last]?.type {
        case "Direct": Text(L("直連")).font(.caption.weight(.medium)).foregroundStyle(Style.quiet)
        case "Reject", "RejectDrop": Text(L("攔截")).font(.caption.weight(.medium)).foregroundStyle(Style.bad)
        default: DelayLabel(delay: store.delay(of: group.name), busy: store.testing.contains(last))
        }
    }
}

struct GroupIcon: View {
    let group: Proxy
    let color: Color
    var body: some View {
        let symbol = Image(systemName: GroupLook.symbol(group.name)).font(.body.weight(.semibold)).foregroundStyle(color)
        Group {
            if let url = group.icon.flatMap(URL.init(string:)), url.scheme == "https" {
                AsyncImage(url: url) { $0.resizable().scaledToFit() } placeholder: { symbol }.frame(width: 26, height: 26)
            } else { symbol }
        }
        .frame(width: 38, height: 38).background(color.opacity(0.13), in: .circle).accessibilityHidden(true)
    }
}

private struct NodeTile: View {
    @Environment(Store.self) private var store
    let name: String
    let chosen: Bool
    let color: Color
    var fill = Style.tile
    @State private var reason: String?
    var body: some View {
        let info = store.snapshot.nodes[name]
        VStack(alignment: .leading, spacing: 6) {
            Text(name).font(.subheadline.weight(.medium)).foregroundStyle(chosen ? Style.word(color) : Style.text).lineLimit(1)
            HStack(spacing: 4) {
                Text(info?.now ?? info?.type ?? "").font(.caption2).foregroundStyle(Style.quiet).lineLimit(1)
                Spacer(minLength: 0)
                if info?.isBuiltIn != true || info?.type == "Direct" { DelayLabel(delay: store.delay(of: name), busy: store.testing.contains(name)) }
            }
        }
        .padding(11).frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
        .background(chosen ? color.opacity(0.15) : fill, in: .rect(cornerRadius: 13))
        .contentShape(.rect)
        .accessibilityElement(children: .combine).accessibilityAddTraits(chosen ? .isSelected : [])
        .contentShape(.contextMenuPreview, .rect(cornerRadius: 13))
        .contextMenu {
            if info?.isGroup == false, store.isOnline {
                Button(L("測速"), systemImage: "bolt") { store.test([name]) }.disabled(store.progress != nil)
                // The core knows nodes of a provider only inside it.
                if info?.provider == nil { Button(L("查看失敗原因"), systemImage: "questionmark.circle") { Task { reason = await store.reason(name) } } }
            }
        }
        .alert(name, isPresented: Binding { reason != nil } set: { if !$0 { reason = nil } }) { Button(L("好")) {} } message: { Text(reason ?? "") }
    }
}

/// A group's card after it has grown: the route on top, its nodes below.
struct NodePicker: View {
    @Environment(Store.self) private var store
    let group: Proxy
    let color: Color
    let close: () -> Void
    @State private var changed = 0
    /// How tall the nodes are, so that a small group gets a small card. Two to a row is a first guess.
    @State private var height: CGFloat?
    /// The nodes come when the card has grown: laying out hundreds of them in every frame made it stutter.
    @State private var grown = false

    var body: some View {
        let testable = store.snapshot.testable(in: group)
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                GroupIcon(group: group, color: color)
                VStack(alignment: .leading, spacing: 1) {
                    Text(group.name).font(.title3.weight(.semibold)).foregroundStyle(Style.text).lineLimit(1)
                    Text(group.now ?? group.type).font(.footnote).foregroundStyle(Style.quiet).lineLimit(1)
                }
                Spacer(minLength: 0)
                round("bolt.fill", L("測速本組")) { store.test(testable) }.disabled(testable.isEmpty || store.progress != nil || !store.isOnline)
                round("xmark", L("關閉"), action: close)
            }
            RouteLine(stops: ["iPhone"] + store.snapshot.route(from: group.name) + [L("網站")], color: color)
            ScrollView {
                if grown { LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(names, id: \.self) { name in
                        Button { pick(name) } label: { NodeTile(name: name, chosen: group.now == name, color: color) }
                            .buttonStyle(.plain).disabled(!group.isSelectable)
                    }
                }
                .background { GeometryReader { box in Color.clear.onChange(of: box.size.height, initial: true) { _, new in height = new } } }
                .transition(.opacity) }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: height ?? CGFloat((names.count + 1) / 2) * 74)
        }
        .padding(16)
        .background(Style.card, in: .rect(cornerRadius: 26))
        .clipShape(.rect(cornerRadius: 26))
        .accessibilityAddTraits(.isModal).accessibilityAction(.escape, close)
        .sensoryFeedback(.success, trigger: changed)
        .task { try? await Task.sleep(for: .milliseconds(280)); withAnimation(.easeOut(duration: 0.18)) { grown = true } }
    }

    private var names: [String] { var seen: Set<String> = []; return (group.all ?? []).filter { seen.insert($0).inserted } }
    private func pick(_ name: String) {
        guard name != group.now else { return }
        Task { if await store.select(name, in: group.name) { changed += 1 } }
    }
    private func round(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(Style.text).frame(width: 44, height: 44).contentShape(.circle).glass(Circle()) }
            .buttonStyle(.plain).accessibilityLabel(title)
    }
}
