import SwiftUI

/// The groups as cards. `PickerLayer` shows the nodes of one.
struct GroupsView: View {
    enum Kind: CaseIterable {
        case service, region, nodes
        var title: String { switch self { case .service: L("服務"); case .region: L("地區"); case .nodes: L("全部節點") } }
    }

    @Environment(Store.self) private var store
    @Environment(Session.self) private var session
    @Environment(Library.self) private var library
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var kind = Kind.service
    @State private var asked: String?
    @State private var search = ""
    @State private var adding = false
    @State private var scanning = false
    private let columns = [GridItem(.flexible(), spacing: Space.gap), GridItem(.flexible(), spacing: Space.gap)]

    var body: some View {
        let groups = store.snapshot.visibleGroups(mode: store.config?.runMode)
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if store.config?.runMode == .global, let global = groups.first { GlobalView(global: global, asked: $asked) } else {
                        SegmentBar(items: Kind.allCases.map { (value: $0, title: $0.title) }, chosen: kind) { kind = $0 }.accessibilityLabel(L("分類"))
                        if groups.isEmpty { empty } else if kind == .nodes { nodes } else { cards(groups) }
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
                .animation(still ? nil : .smooth(duration: 0.25), value: kind)
            }
            .controlBar()
            .background(Style.page.ignoresSafeArea())
            .navigationTitle(L("代理"))
            .toolbar {
                TestAllButton()
            }
            .refreshable { await store.refresh() }
            .sheet(isPresented: $adding) { AddProfile() }
            .background { Color.clear.scanner($scanning) }
        }
        .accessibilityHidden(session.picking != nil)
        .nodeMenu($asked)
        .task { if let group = FrameMeter.group { await measure(group) } }
    }

    private func measure(_ group: String) async {
        let meter = FrameMeter()
        try? await Task.sleep(for: .seconds(4))
        await meter.run("idle") {}
        for _ in 0..<3 {
            await meter.run("open") { show(group) }
            await meter.run("choose") { Task { await store.select(store.snapshot.nodes[group]?.all?.prefix(12).randomElement() ?? "", in: group) } }
            await meter.run("close") { show(nil) }
        }
        show(group)
        try? await Task.sleep(for: .seconds(1))
        await meter.run("test", seconds: 3) { store.test(store.allTestable) }
        store.stopTesting()
        print("FRAMES done"); fflush(stdout)
    }

    private func show(_ name: String?) {
        // About where a card is, so the measured movement is the real one.
        if name != nil { session.pickedFrom = CGRect(x: 16, y: 240, width: 175, height: 110) }
        session.picking = name
    }

    @ViewBuilder private var empty: some View {
        if library.selected == nil { StartCard { adding = true } scan: { scanning = true } } else {
            VStack(alignment: .leading, spacing: 6) {
                Text(L("還沒有代理組")).font(.title2.weight(.semibold)).foregroundStyle(Style.text)
                Text(L("連接後會在這裡顯示。")).font(.subheadline).foregroundStyle(Style.quiet)
            }
            .padding(20).frame(maxWidth: .infinity, alignment: .leading).card(Radius.widget)
        }
    }

    private func cards(_ groups: [Proxy]) -> some View {
        let shown = groups.filter { GroupLook.isRegion($0.name) == (kind == .region) }
        return LazyVGrid(columns: columns, spacing: Space.gap) {
            ForEach(shown) { group in
                PickerButton(group: group.name) { GroupCard(group: group) }
            }
        }
        .overlay { if shown.isEmpty { Text(L("這個分類沒有代理組")).font(.subheadline).foregroundStyle(Style.quiet).padding(.top, 80) } }
    }

    private var nodes: some View {
        let all = store.allTestable.filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }
        return VStack(spacing: 12) {
            TextField(L("搜尋節點"), text: $search).autocorrectionDisabled().textInputAutocapitalization(.never)
                .padding(.horizontal, Space.card).frame(height: 42).card(Radius.tile)
            LazyVGrid(columns: columns, spacing: Space.gap) {
                ForEach(all, id: \.self) { name in
                    NodeTile(store: store, name: name, chosen: false, onPage: true).equatable().frame(height: 64)
                        .onTapGesture { if store.progress == nil { store.test([name]) } }.onLongPressGesture { asked = name }
                        .accessibilityHint(L("測速")).accessibilityAction(named: L("更多操作")) { asked = name }
                }
            }
        }
    }
}

/// On its own, so that the progress of a test does not draw the page again.
private struct TestAllButton: View {
    @Environment(Store.self) private var store
    var body: some View {
        Button { store.progress == nil ? store.test(store.allTestable) : store.stopTesting() } label: {
            if let progress = store.progress { Text("\(progress.done)/\(progress.total)").monospacedDigit() } else { Image(systemName: "bolt") }
        }
        .disabled(!store.isOnline).accessibilityLabel(store.progress == nil ? L("測速全部") : L("停止測速"))
    }
}

private struct GroupCard: View {
    let group: Proxy

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 6) {
                GroupIcon(group: group)
                Spacer(minLength: 0)
                GroupState(group: group)
            }
            Spacer(minLength: 10)
            Text(group.name).font(.title3.weight(.semibold)).foregroundStyle(Style.text).lineLimit(1).truncationMode(.tail).minimumScaleFactor(0.85)
            Text(group.now ?? L("\(group.all?.count ?? 0) 個節點")).font(.subheadline).foregroundStyle(Style.quiet).lineLimit(1).truncationMode(.middle).padding(.top, 1)
        }
        .padding(Space.card).frame(maxWidth: .infinity, minHeight: 100, alignment: .leading)
        .card()
        .contentShape(.rect(cornerRadius: Radius.card))
        .accessibilityElement(children: .combine)
    }
}

/// The delay, or a word for groups that do not use a node now.
struct GroupState: View {
    @Environment(Store.self) private var store
    let group: Proxy
    var body: some View {
        let last = store.snapshot.route(from: group.name).last ?? group.name
        switch store.snapshot.nodes[last]?.type {
        case "Direct": StateDot(text: L("直連"), color: Style.info)
        case "Reject", "RejectDrop": StateDot(text: L("攔截"), color: Style.faint)
        default: DelayLabel(delay: store.delay(of: group.name), busy: store.testing.contains(last))
        }
    }
}

/// The group's own picture as it is, or a symbol in the brand's colour.
struct GroupIcon: View {
    let group: Proxy
    var size: CGFloat = 32
    @State private var picture: UIImage?
    var body: some View {
        let url = group.icon.flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil }
        Group {
            if let image = picture ?? url.flatMap(Icons.known) { Image(uiImage: image).resizable().scaledToFit().clipShape(.rect(cornerRadius: 7, style: .continuous)) } else { symbol }
        }
        .frame(width: size, height: size).accessibilityHidden(true)
        .task(id: url) { if let url { picture = await Icons.load(url) } }
    }
    private var symbol: some View {
        Image(systemName: GroupLook.symbol(group.name)).font(.system(size: size * 0.47, weight: .medium)).foregroundStyle(Style.icon)
            .frame(width: size, height: size).background(Style.iconFill.opacity(0.12), in: .rect(cornerRadius: size * 0.28, style: .continuous))
    }
}
