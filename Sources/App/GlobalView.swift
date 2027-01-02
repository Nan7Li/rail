import SwiftUI

/// The proxy page in global mode: everything goes through one node, and it is chosen right here.
struct GlobalView: View {
    @Environment(Store.self) private var store
    let global: Proxy
    @Binding var asked: String?
    @State private var showsGroups = false
    @State private var search = ""
    /// Shown as chosen at once, before the core has answered.
    @State private var picked: String?
    @State private var changed = 0
    private let columns = [GridItem(.flexible(), spacing: Space.gap), GridItem(.flexible(), spacing: Space.gap)]

    var body: some View {
        let nodes = store.snapshot.members(of: global, groups: false), groups = store.snapshot.members(of: global, groups: true)
        // Nodes of a provider are only reached through a group.
        let onGroups = nodes.isEmpty || showsGroups && !groups.isEmpty, now = picked ?? global.now
        let shown = (onGroups ? groups : nodes).filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }
        VStack(spacing: 16) {
            header(now)
            if !nodes.isEmpty, !groups.isEmpty {
                SegmentBar(items: [(value: false, title: L("節點")), (value: true, title: L("代理組"))], chosen: onGroups) { showsGroups = $0 }.accessibilityLabel(L("分類"))
            }
            TextField(L("搜尋"), text: $search).autocorrectionDisabled().textInputAutocapitalization(.never)
                .padding(.horizontal, Space.card).frame(height: 42).card(Radius.tile)
            LazyVGrid(columns: columns, spacing: Space.gap) {
                ForEach(shown, id: \.self) { name in
                    NodeTile(store: store, name: name, chosen: now == name, onPage: true).equatable().frame(height: 64)
                        .onTapGesture { if global.isSelectable { pick(name) } }.onLongPressGesture { asked = name }
                        .accessibilityAction(named: L("更多操作")) { asked = name }
                }
            }
        }
        .sensoryFeedback(.success, trigger: changed)
    }

    private func header(_ now: String?) -> some View {
        let direct = now.flatMap { store.snapshot.route(from: $0).last }.flatMap { store.snapshot.nodes[$0]?.type } == "Direct"
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("全局節點")).font(.subheadline).foregroundStyle(Style.quiet)
                    Text(now ?? L("還沒有選擇")).font(.title3.weight(.semibold)).foregroundStyle(Style.text).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 8)
                if let now { DelayLabel(delay: store.delay(of: now), busy: store.testing.contains(store.snapshot.route(from: now).last ?? now)) }
            }
            GroupRoute(group: global.name)
            // The core starts with DIRECT, which is easy to miss.
            if direct { Label(L("現在全部直連，沒有經過節點。請在下面選一個。"), systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Style.slow) }
        }
        .panel()
    }

    private func pick(_ name: String) {
        guard name != picked ?? global.now else { return }
        picked = name
        Task {
            if await store.select(name, in: global.name) { changed += 1 }
            if picked == name { picked = nil }
        }
    }
}
