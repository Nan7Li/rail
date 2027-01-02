import SwiftUI

/// The home page: one page of widgets, edited like the page left of the iPhone's home screen.
struct OverviewView: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    @Environment(Library.self) private var library
    @Environment(\.accessibilityReduceMotion) private var still
    @AppStorage("widgets") private var saved = Data()
    @State private var widgets: [HomeWidget] = []
    @State private var editing = UserDefaults.standard.bool(forKey: "edit")
    @State private var adding = UserDefaults.standard.bool(forKey: "gallery")
    @State private var dragged: UUID?
    @State private var watching: HomeWidget?
    @State private var resetting = false
    @State private var shown = true
    @State private var subscribing = false
    @State private var scanning = false

    /// No profile yet: the home page is a place to add one, not an empty route map.
    private var starting: Bool { library.selected == nil && !editing }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if starting {
                        if let power = widgets.first(where: { $0.kind == .power }) {
                            WidgetGrid { tile(power) }
                        }
                        startCard
                    } else {
                        WidgetGrid { ForEach(widgets) { tile($0) } }
                    }
                    Button(editing ? L("完成") : L("編輯")) { edit(!editing) }
                        .font(.subheadline.weight(.medium)).foregroundStyle(Style.text).buttonStyle(.plain)
                        .padding(.horizontal, 20).frame(height: 40).glass()
                }
                .padding(.horizontal, Space.page).padding(.top, 8).padding(.bottom, 24)
                .frame(maxWidth: .infinity)
                .background { Color.clear.contentShape(.rect).onLongPressGesture { edit(true) } }
            }
            .defaultScrollAnchor(UserDefaults.standard.bool(forKey: "end") ? .bottom : .top)
            .environment(\.isShown, shown)
            .onAppear { shown = true }
            .onDisappear { shown = false }
            .controlBar(hidden: editing)
            .background(Style.page.ignoresSafeArea())
            .sheet(isPresented: $subscribing) { AddProfile() }
            .background { Color.clear.scanner($scanning) }
            .navigationTitle("Rail")
            .toolbar {
                if editing {
                    ToolbarItem(placement: .topBarLeading) { Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel(L("加入小組件")) }
                    ToolbarItem(placement: .topBarLeading) { Button { resetting = true } label: { Image(systemName: "arrow.counterclockwise") }.accessibilityLabel(L("恢復預設佈局")) }
                    ToolbarItem(placement: .topBarTrailing) { Button(L("完成")) { edit(false) } }
                }
            }
            .sheet(isPresented: $adding) { WidgetGallery { new in withAnimation(.snappy) { widgets.insert(new, at: 0) } } }
            .confirmationDialog(L("恢復預設佈局？"), isPresented: $resetting, titleVisibility: .visible) {
                Button(L("恢復預設佈局"), role: .destructive) { withAnimation(.snappy) { widgets = HomeWidget.standard } }
            } message: { Text(L("你加入和移動過的小組件會換回原來的樣子。")) }
            .sheet(item: $watching) { widget in WatchChoice(chosen: widget.nodes ?? []) { nodes in change(widget.id) { $0.nodes = nodes } } }
            .sensoryFeedback(.impact, trigger: editing)
            .onAppear(perform: load)
            .onChange(of: saved) { load() }
            .onChange(of: widgets) { if let data = try? JSONEncoder().encode(widgets), widgets != stored { saved = data } }
        }
    }

    private var stored: [HomeWidget]? { try? JSONDecoder().decode([HomeWidget].self, from: saved) }
    private func load() {
        if let stored { if stored != widgets { widgets = stored } } else if widgets.isEmpty { widgets = HomeWidget.standard }
    }
    private var startCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L("先加入訂閱")).font(.title2.weight(.semibold)).foregroundStyle(Style.text)
            Text(L("有了訂閱，這裡才會顯示路線、節點和流量。")).font(.subheadline).foregroundStyle(Style.quiet)
            Button { subscribing = true } label: {
                Text(L("新增訂閱")).font(.headline).foregroundStyle(Style.sign).frame(maxWidth: .infinity).frame(height: 50)
                    .background(Style.accentDeep, in: .capsule)
            }
            .buttonStyle(.plain)
            Button { scanning = true } label: {
                Label(L("掃描二維碼"), systemImage: "qrcode.viewfinder").font(.headline).foregroundStyle(Style.accent).frame(maxWidth: .infinity).frame(height: 50)
                    .background(Style.fill.opacity(0.14), in: .capsule)
            }
            .buttonStyle(.plain)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(WidgetView.corner)
    }

    private func edit(_ on: Bool) { withAnimation(.snappy) { editing = on } }
    private func remove(_ widget: HomeWidget) { withAnimation(.snappy) { widgets.removeAll { $0.id == widget.id } } }
    private func change(_ id: UUID, _ action: (inout HomeWidget) -> Void) {
        guard let index = widgets.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(.snappy) { action(&widgets[index]) }
    }

    private func tile(_ widget: HomeWidget) -> some View {
        WidgetView(widget: widget) { session.picking = $0 }
            // While editing, a touch moves the widget and does not use it.
            .overlay { if editing { Color.white.opacity(0.001) } }
            .contentShape(.rect(cornerRadius: WidgetView.corner))
            .contentShape(.dragPreview, .rect(cornerRadius: WidgetView.corner))
            .contentShape(.contextMenuPreview, .rect(cornerRadius: WidgetView.corner))
            .contextMenu {
                if !editing {
                    options(widget)
                    Button(L("編輯首頁"), systemImage: "apps.iphone") { edit(true) }
                    Button(L("移除小組件"), systemImage: "minus.circle", role: .destructive) { remove(widget) }
                }
            }
            .overlay(alignment: .topLeading) {
                if editing {
                    Button { remove(widget) } label: { badge("minus") }.buttonStyle(.plain).offset(x: -10, y: -10).accessibilityLabel(L("移除小組件")).transition(.scale)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if editing, widget.kind.sizes.count > 1 {
                    Menu { options(widget) } label: { badge("slider.horizontal.3") }.buttonStyle(.plain).padding(4).accessibilityLabel(L("小組件選項")).transition(.scale)
                }
            }
            .modifier(Jiggle(on: editing && !still, seed: Double(abs(widget.id.hashValue % 100))))
            .onDrag { dragged = widget.id; if !editing { edit(true) }; return NSItemProvider(object: widget.id.uuidString as NSString) }
            .onDrop(of: [.text], delegate: Reorder(target: widget.id, widgets: $widgets, dragged: $dragged))
            .transition(.scale(scale: 0.7).combined(with: .opacity))
            // Last, because the grid only reads it from the outermost view.
            .layoutValue(key: WidgetGrid.SizeKey.self, value: widget.size)
    }

    private func badge(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.footnote.weight(.semibold)).foregroundStyle(Style.text).frame(width: 30, height: 30).glass(Circle()).padding(4).contentShape(.circle)
    }

    @ViewBuilder private func options(_ widget: HomeWidget) -> some View {
        if widget.kind.sizes.count > 1 {
            Picker(L("大小"), selection: Binding { widget.size } set: { size in change(widget.id) { $0.size = size } }) {
                ForEach(widget.kind.sizes, id: \.self) { Text($0.title).tag($0) }
            }
        }
        if widget.kind == .nodes { Button(L("選擇節點"), systemImage: "checklist") { watching = widget } }
        if widget.kind == .group {
            Picker(L("代理組"), selection: Binding { widget.group } set: { group in change(widget.id) { $0.group = group } }) {
                Text(L("默認")).tag(String?.none)
                ForEach(store.snapshot.visibleGroups(mode: .rule)) { Text($0.name).tag(String?.some($0.name)) }
            }
            .pickerStyle(.menu)
        }
    }
}

private struct Reorder: DropDelegate {
    let target: UUID
    @Binding var widgets: [HomeWidget]
    @Binding var dragged: UUID?
    func dropEntered(info: DropInfo) {
        guard let dragged, dragged != target, let from = widgets.firstIndex(where: { $0.id == dragged }), let to = widgets.firstIndex(where: { $0.id == target }) else { return }
        withAnimation(.snappy) { widgets.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to) }
    }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool { dragged = nil; return true }
}

/// Only turns the finished picture of the widget, so its content is not laid out again.
private struct Jiggle: ViewModifier {
    let on: Bool
    let seed: Double
    func body(content: Content) -> some View {
        TimelineView(.animation(paused: !on)) { time in
            content.rotationEffect(.degrees(on ? sin(time.date.timeIntervalSinceReferenceDate * 21 + seed) * 0.7 : 0))
        }
    }
}

/// Two squares to a row, like the widgets of the system.
struct WidgetGrid: Layout {
    struct SizeKey: LayoutValueKey { static let defaultValue = HomeWidget.Size.small }
    private let gap = Space.gap
    private func unit(_ width: CGFloat) -> CGFloat { max(0, (width - gap) / 2) }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width, rows = CGFloat(HomeWidget.places(subviews.map { $0[SizeKey.self] }).rows)
        return CGSize(width: width, height: max(0, rows * (unit(width) + gap) - gap))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let unit = unit(bounds.width), sizes = subviews.map { $0[SizeKey.self] }
        for (view, (size, place)) in zip(subviews, zip(sizes, HomeWidget.places(sizes).places)) {
            view.place(at: CGPoint(x: bounds.minX + CGFloat(place.column) * (unit + gap), y: bounds.minY + CGFloat(place.row) * (unit + gap)),
                       proposal: ProposedViewSize(width: size == .small ? unit : bounds.width, height: size == .large ? unit * 2 + gap : unit))
        }
    }
}

extension HomeWidget.Size {
    var title: String { switch self { case .small: L("小"); case .medium: L("中"); case .large: L("大") } }
}

extension HomeWidget.Kind {
    var title: String {
        switch self {
        case .power: L("連接"); case .route: L("目前路線"); case .speed: L("網速"); case .mode: L("模式"); case .group: L("代理組"); case .delay: L("節點延遲")
        case .requests: L("請求"); case .tailscale: "Tailscale"; case .profile: L("配置"); case .core: L("內核狀態"); case .exit: L("出口與純淨度"); case .usage: L("流量統計"); case .dns: L("DNS 監控"); case .nodes: L("節點監控"); case .tools: L("常用工具")
        }
    }
    var hint: String {
        switch self {
        case .power: L("連接或斷開 VPN，切換規則、全局和直連。"); case .route: L("流量經過哪些代理組和節點。有流量時，列車才會開動。"); case .speed: L("即時的下載和上傳速度。"); case .mode: L("切換規則、全局和直連。")
        case .group: L("查看和切換一個代理組的節點，可以加入多個。"); case .delay: L("目前節點的延遲，點一下重新測速。"); case .requests: L("目前的連線，以及代理、直連和攔截各佔多少。")
        case .tailscale: L("在線的裝置。"); case .profile: L("正在使用的配置和剩餘流量。"); case .core: L("內核的記憶體、運行時間和狀態。"); case .exit: L("網站看到的 IP：家寬還是機房，有多純淨。分流用到的每個出口各一行，點一下看全部。會向 ip.net.coffee 查詢。"); case .usage: L("今日、本月和累計用了多少流量。")
        case .dns: L("DNS 查詢、緩存命中和響應時間，只計算首頁打開時的查詢。"); case .nodes: L("你選擇的幾個節點的延遲和狀態。"); case .tools: L("直接打開抓包、診斷、測試和日誌。")
        }
    }
}

/// Which nodes a widget watches.
private struct WatchChoice: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var chosen: [String]
    let done: ([String]) -> Void
    @State private var search = ""

    var body: some View {
        NavigationStack {
            List(store.allTestable.filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }, id: \.self) { name in
                let on = chosen.contains(name)
                Button { if on { chosen.removeAll { $0 == name } } else if chosen.count < NodesWidget.most { chosen.append(name) } } label: {
                    HStack { Text(name).foregroundStyle(Style.text).lineLimit(1); Spacer(); if on { Image(systemName: "checkmark").foregroundStyle(Style.accent) } }
                }
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            .surface()
            .overlay { if store.allTestable.isEmpty { Text(L("連接後才能選擇節點。")).foregroundStyle(Style.quiet) } }
            .navigationTitle(L("選擇節點 \(chosen.count)/\(NodesWidget.most)")).navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, prompt: L("搜尋節點"))
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("完成")) { done(chosen); dismiss() } } }
        }
    }
}

/// Everything that can be added, first as a list and then in each size.
private struct WidgetGallery: View {
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    let add: (HomeWidget) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                WidgetGrid {
                    ForEach(HomeWidget.Kind.allCases.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }, id: \.self) { kind in
                        NavigationLink(value: kind) { WidgetView(widget: .init(kind: kind, size: kind.sizes[0])) { _ in }.allowsHitTesting(false).contentShape(.rect) }
                            .buttonStyle(.plain).accessibilityLabel(kind.title)
                            .layoutValue(key: WidgetGrid.SizeKey.self, value: kind.sizes[0])
                    }
                }
                .padding(16)
            }
            .background(Style.page.ignoresSafeArea())
            .navigationTitle(L("加入小組件")).navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: L("搜尋小組件"))
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("取消")) { dismiss() } } }
            .navigationDestination(for: HomeWidget.Kind.self) { kind in SizeChoice(kind: kind) { add($0); dismiss() } }
        }
    }
}

private struct SizeChoice: View {
    let kind: HomeWidget.Kind
    let add: (HomeWidget) -> Void
    @State private var size = HomeWidget.Size.medium
    var body: some View {
        VStack(spacing: 16) {
            Text(kind.hint).font(.subheadline).foregroundStyle(Style.quiet).multilineTextAlignment(.center)
            TabView(selection: $size) {
                ForEach(kind.sizes, id: \.self) { size in
                    GeometryReader { box in
                        let unit = (box.size.width - Space.gap) / 2
                        WidgetView(widget: .init(kind: kind, size: size)) { _ in }.allowsHitTesting(false)
                            .frame(width: size == .small ? unit : box.size.width, height: size == .large ? unit * 2 + Space.gap : unit)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .padding(.horizontal, 24).tag(size)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            if kind.sizes.count > 1 {
                Picker(L("大小"), selection: $size.animation(.smooth)) { ForEach(kind.sizes, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented).padding(.horizontal, 24)
            }
            Button { add(HomeWidget(kind: kind, size: size)) } label: {
                Label(L("加入小組件"), systemImage: "plus").font(.headline).foregroundStyle(Style.accent).frame(maxWidth: .infinity).frame(height: 52).contentShape(.capsule).glass()
            }
            .buttonStyle(.plain).padding(.horizontal, 24).padding(.bottom, 16)
        }
        .padding(.top, 8).background(Style.page.ignoresSafeArea())
        .navigationTitle(kind.title).navigationBarTitleDisplayMode(.inline)
        .onAppear { size = kind.sizes[0] }
    }
}
