import SwiftUI

/// The nodes of a group, over the whole app. The card grows out of what was tapped and shrinks back into it.
/// It is laid out first, while nobody sees it, because that can take longer than the whole movement;
/// after that it only moves, scales and fades.
struct PickerLayer: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var shown: String?
    @State private var open = false
    @State private var card = CGRect.zero

    var body: some View {
        let from = session.pickedFrom, moves = !open && !still
        ZStack {
            if let group = shown.flatMap({ store.snapshot.nodes[$0] }) {
                Color.black.opacity(open ? 0.35 : 0).ignoresSafeArea().onTapGesture(perform: close).accessibilityHidden(true)
                NodePicker(group: group, close: close)
                    // Not zero, so that it is really drawn before it moves.
                    .opacity(open ? 1 : 0.01).animation(.easeOut(duration: still ? 0.15 : 0.2), value: open)
                    .scaleEffect(moves ? from.map { card.width > 0 ? $0.width / card.width : 0.9 } ?? 0.9 : 1)
                    .offset(x: moves ? from.map { $0.midX - card.midX } ?? 0 : 0, y: moves ? from.map { $0.midY - card.midY } ?? 0 : 0)
                    // Outside of the movement, so this is where the card ends up.
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { card = $0 }
                    .padding(.horizontal, Space.page).padding(.vertical, 24)
            }
        }
        .allowsHitTesting(open)
        .onChange(of: session.picking, initial: true) { _, name in
            guard let name else {
                withAnimation(still ? .linear(duration: 0.15) : .smooth(duration: 0.28)) { open = false } completion: {
                    if session.picking == nil { shown = nil; session.pickedFrom = nil }
                }
                return
            }
            shown = name
            Task {
                // Comes back after the frame in which the card was laid out.
                try? await Task.sleep(for: .milliseconds(20))
                guard session.picking == name else { return }
                withAnimation(still ? .linear(duration: 0.15) : .spring(duration: 0.38, bounce: 0.14)) { open = true }
            }
        }
    }
    private func close() { session.picking = nil }
}

/// A card that opens the nodes of a group from where it is.
struct PickerButton<Content: View>: View {
    /// Not a state, because it changes with every step of scrolling and nothing is drawn from it.
    private final class Place { var frame: CGRect? }
    @Environment(Session.self) private var session
    @State private var place = Place()
    let group: String
    @ViewBuilder let content: Content

    var body: some View {
        Button { session.pickedFrom = place.frame; session.picking = group } label: { content }
            .buttonStyle(PressStyle())
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { [place] in place.frame = $0 }
    }
}

private struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.96 : 1).animation(.smooth(duration: 0.18), value: configuration.isPressed)
    }
}

struct NodePicker: View {
    @Environment(Store.self) private var store
    let group: Proxy
    let close: () -> Void
    @State private var changed = 0
    /// Shown as chosen at once, before the core has answered.
    @State private var picked: String?
    @State private var asked: String?
    private static let row: CGFloat = 60
    private static let columns = [GridItem(.flexible(), spacing: Space.tile), GridItem(.flexible(), spacing: Space.tile)]

    var body: some View {
        let names = names, rows = CGFloat((names.count + 1) / 2), now = picked ?? group.now
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                GroupIcon(group: group, size: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text(group.name).font(.title3.weight(.semibold)).foregroundStyle(Style.text).lineLimit(1)
                    Text(now ?? group.type).font(.subheadline).foregroundStyle(Style.quiet).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 0)
                TestButton(group: group)
                RoundButton(symbol: "xmark", title: L("關閉"), action: close)
            }
            GroupRoute(group: group.name)
            ScrollView {
                // Every row has the same height, so the size of the card is known without measuring the nodes.
                LazyVGrid(columns: Self.columns, spacing: Space.tile) {
                    ForEach(names, id: \.self) { name in
                        NodeTile(store: store, name: name, chosen: now == name).equatable().frame(height: Self.row)
                            .onTapGesture { if group.isSelectable { pick(name) } }.onLongPressGesture { asked = name }
                            .accessibilityAction(named: L("更多操作")) { asked = name }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: max(0, rows * (Self.row + Space.tile) - Space.tile))
            .clipShape(.rect(cornerRadius: Radius.tile, style: .continuous))
        }
        .padding(Space.page)
        .background(Style.card, in: .rect(cornerRadius: Radius.sheet, style: .continuous))
        .nodeMenu($asked)
        .accessibilityAddTraits(.isModal).accessibilityAction(.escape, close)
        .sensoryFeedback(.success, trigger: changed)
    }

    private var names: [String] { var seen: Set<String> = []; return (group.all ?? []).filter { seen.insert($0).inserted } }
    private func pick(_ name: String) {
        guard name != picked ?? group.now else { return }
        picked = name
        Task {
            if await store.select(name, in: group.name) { changed += 1 }
            if picked == name { picked = nil }
        }
    }
}

/// On its own, because the progress of a test changes several times a second.
private struct TestButton: View {
    @Environment(Store.self) private var store
    let group: Proxy
    var body: some View {
        let names = store.snapshot.testable(in: group)
        RoundButton(symbol: "bolt.fill", title: L("測速本組")) { store.test(names) }.disabled(names.isEmpty || store.progress != nil || !store.isOnline)
    }
}

private struct RoundButton: View {
    @Environment(\.isEnabled) private var on
    let symbol: String
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.subheadline.weight(.medium)).foregroundStyle(on ? Style.text : Style.faint)
                .frame(width: 36, height: 36).background(Color(.tertiarySystemFill), in: .circle).frame(width: 44, height: 44).contentShape(.circle)
        }
        .buttonStyle(.plain).accessibilityLabel(title)
    }
}

/// Holds only what it shows, so a node that did not change is not drawn again.
struct NodeTile: View, Equatable {
    let name: String
    let detail: String
    let delay: Delay
    let tested: Bool
    let busy: Bool
    let chosen: Bool
    /// A card of its own on the page, and not a tile inside one.
    let onPage: Bool

    @MainActor init(store: Store, name: String, chosen: Bool, onPage: Bool = false) {
        let info = store.snapshot.nodes[name]
        self.name = name; self.chosen = chosen; self.onPage = onPage
        // The long names do not fit beside the delay.
        detail = info?.now ?? (info?.type).map { $0.replacingOccurrences(of: "Shadowsocks", with: "SS") } ?? ""
        delay = store.delay(of: name)
        tested = info?.isBuiltIn != true || info?.type == "Direct"
        busy = store.testing.contains(name)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(name).font(.subheadline.weight(.medium)).foregroundStyle(chosen ? Style.accent : Style.text).lineLimit(1).truncationMode(.middle)
            HStack(spacing: 4) {
                Text(detail).font(.caption).foregroundStyle(Style.quiet).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                if tested { Group { if onPage { DelayLabel(delay: delay, busy: busy) } else { DelayBadge(delay: delay, busy: busy) } }.layoutPriority(1) }
            }
        }
        .padding(.horizontal, 11).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .modifier(TileBack(chosen: chosen, onPage: onPage))
        .contentShape(.rect)
        .accessibilityElement(children: .combine).accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
    }
}

private struct TileBack: ViewModifier {
    let chosen: Bool
    let onPage: Bool
    func body(content: Content) -> some View {
        if onPage {
            content.card(Radius.tile).overlay { if chosen { RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).strokeBorder(Style.fill, lineWidth: 1.5).allowsHitTesting(false) } }
        } else { content.background(chosen ? Style.fill.opacity(0.14) : Style.tile, in: .rect(cornerRadius: Radius.tile, style: .continuous))
            .overlay { if chosen { RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).strokeBorder(Style.fill.opacity(0.7), lineWidth: 1).allowsHitTesting(false) } } }
    }
}

/// What a long press on a node offers. One for the whole page: a menu on each of hundreds of nodes takes long to set up.
private struct NodeMenu: ViewModifier {
    @Environment(Store.self) private var store
    @Binding var asked: String?
    @State private var reason: (name: String, text: String)?
    func body(content: Content) -> some View {
        content
            .confirmationDialog(asked ?? "", isPresented: Binding { asked != nil } set: { if !$0 { asked = nil } }, titleVisibility: .visible, presenting: asked) { name in
                let info = store.snapshot.nodes[name]
                if info?.isGroup == false, store.isOnline {
                    Button(L("測速")) { store.test([name]) }
                    // The core knows nodes of a provider only inside it.
                    if info?.provider == nil { Button(L("查看失敗原因")) { Task { reason = (name, await store.reason(name)) } } }
                }
            }
            .alert(reason?.name ?? "", isPresented: Binding { reason != nil } set: { if !$0 { reason = nil } }) { Button(L("好")) {} } message: { Text(reason?.text ?? "") }
            .sensoryFeedback(.impact, trigger: asked) { $1 != nil }
    }
}

extension View {
    func nodeMenu(_ asked: Binding<String?>) -> some View { modifier(NodeMenu(asked: asked)) }
}

/// The pictures of groups, small and ready to draw. Without this each card loads and unpacks the full picture every time it appears.
@MainActor
enum Icons {
    private static let kept = NSCache<NSURL, UIImage>()
    static func known(_ url: URL) -> UIImage? { kept.object(forKey: url as NSURL) }
    static func load(_ url: URL) async -> UIImage? {
        if let image = known(url) { return image }
        guard let (data, _) = try? await URLSession.shared.data(from: url), let whole = UIImage(data: data), whole.size.width > 0, whole.size.height > 0 else { return nil }
        let scale = min(1, 120 / max(whole.size.width, whole.size.height))
        guard let small = await whole.byPreparingThumbnail(ofSize: CGSize(width: whole.size.width * scale, height: whole.size.height * scale)) else { return nil }
        kept.setObject(small, forKey: url as NSURL)
        return small
    }
}
