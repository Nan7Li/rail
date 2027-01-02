import SwiftUI

/// The home page: one page of widgets, edited like the page left of the iPhone's home screen.
struct OverviewView: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    @Environment(\.accessibilityReduceMotion) private var still
    @AppStorage("widgets") private var saved = Data()
    @State private var widgets: [HomeWidget] = []
    @State private var editing = UserDefaults.standard.bool(forKey: "edit")
    @State private var adding = UserDefaults.standard.bool(forKey: "gallery")
    @State private var dragged: UUID?
    @State private var picking: Picking?
    private struct Picking: Identifiable { let id: String }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    WidgetGrid { ForEach(widgets) { tile($0) } }
                    Button(editing ? L("完成") : L("編輯")) { edit(!editing) }
                        .font(.subheadline.weight(.medium)).foregroundStyle(Style.text).buttonStyle(.plain)
                        .padding(.horizontal, 20).frame(height: 40).glass()
                }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 24)
                .frame(maxWidth: .infinity)
                .background { Color.clear.contentShape(.rect).onLongPressGesture { edit(true) } }
            }
            .controlBar(hidden: editing)
            .background(Style.page.ignoresSafeArea())
            .navigationTitle("Rail")
            .toolbar {
                if editing {
                    ToolbarItem(placement: .topBarLeading) { Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel(L("加入小組件")) }
                    ToolbarItem(placement: .topBarTrailing) { Button(L("完成")) { edit(false) } }
                }
            }
            .sheet(isPresented: $adding) { WidgetGallery { new in withAnimation(.snappy) { widgets.insert(new, at: 0) } } }
            .sheet(item: $picking) { item in
                if let group = store.snapshot.nodes[item.id] {
                    NodePicker(group: group, color: Style.fill) { picking = nil }.padding(.top, 8).presentationDetents([.medium, .large]).presentationBackground(Style.card)
                }
            }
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
    private func edit(_ on: Bool) { withAnimation(.snappy) { editing = on } }
    private func remove(_ widget: HomeWidget) { withAnimation(.snappy) { widgets.removeAll { $0.id == widget.id } } }
    private func change(_ id: UUID, _ action: (inout HomeWidget) -> Void) {
        guard let index = widgets.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(.snappy) { action(&widgets[index]) }
    }

    private func tile(_ widget: HomeWidget) -> some View {
        WidgetView(widget: widget) { picking = Picking(id: $0) }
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
                if editing, widget.kind.sizes.count > 1 || widget.kind == .group {
                    Menu { options(widget) } label: { badge("slider.horizontal.3") }.buttonStyle(.plain).padding(4).accessibilityLabel(L("小組件選項")).transition(.scale)
                }
            }
            .modifier(Jiggle(on: editing && !still, seed: Double(abs(widget.id.hashValue % 100))))
            .layoutValue(key: WidgetGrid.SizeKey.self, value: widget.size)
            .onDrag { dragged = widget.id; if !editing { edit(true) }; return NSItemProvider(object: widget.id.uuidString as NSString) }
            .onDrop(of: [.text], delegate: Reorder(target: widget.id, widgets: $widgets, dragged: $dragged))
            .transition(.scale(scale: 0.7).combined(with: .opacity))
    }

    private func badge(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.footnote.weight(.bold)).foregroundStyle(Style.text).frame(width: 30, height: 30).glass(Circle()).padding(4).contentShape(.circle)
    }

    @ViewBuilder private func options(_ widget: HomeWidget) -> some View {
        if widget.kind.sizes.count > 1 {
            Picker(L("大小"), selection: Binding { widget.size } set: { size in change(widget.id) { $0.size = size } }) {
                ForEach(widget.kind.sizes, id: \.self) { Text($0.title).tag($0) }
            }
        }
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
    private let gap: CGFloat = 14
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
        case .requests: L("請求"); case .tailscale: "Tailscale"; case .profile: L("配置"); case .memory: L("內核記憶體"); case .tools: L("常用工具")
        }
    }
    var hint: String {
        switch self {
        case .power: L("連接或斷開 VPN。"); case .route: L("流量經過哪個代理組和節點。"); case .speed: L("即時的下載和上傳速度。"); case .mode: L("切換規則、全局和直連。")
        case .group: L("查看和切換一個代理組的節點，可以加入多個。"); case .delay: L("目前節點的延遲，點一下重新測速。"); case .requests: L("最近的連線。")
        case .tailscale: L("在線的裝置。"); case .profile: L("正在使用的配置和剩餘流量。"); case .memory: L("內核用了多少記憶體。"); case .tools: L("直接打開抓包、診斷、測試和日誌。")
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
                        let unit = (box.size.width - 14) / 2
                        WidgetView(widget: .init(kind: kind, size: size)) { _ in }.allowsHitTesting(false)
                            .frame(width: size == .small ? unit : box.size.width, height: size == .large ? unit * 2 + 14 : unit)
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
