import SwiftUI

/// One widget. Each kind is a view of its own, so that new data only draws the widgets that show it.
struct WidgetView: View {
    static let corner = Radius.widget
    @Environment(Session.self) private var session
    let widget: HomeWidget
    /// Opens the nodes of a group.
    let pick: (String) -> Void

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background { if widget.kind == .power { LinearGradient(colors: [Style.fill.opacity(0.18), Style.fill.opacity(0.02)], startPoint: .topTrailing, endPoint: .bottomLeading).opacity(session.isOn ? 1 : 0) } }
            .clipShape(.rect(cornerRadius: Self.corner, style: .continuous))
            .card(Self.corner)
    }

    @ViewBuilder private var content: some View {
        switch widget.kind {
        case .power: PowerWidget(size: widget.size).padding(Space.page)
        case .route: RouteWidget(size: widget.size).padding(Space.page)
        case .speed: SpeedWidget(size: widget.size)
        case .mode: ModeWidget(size: widget.size).padding(Space.page)
        case .group: GroupWidget(name: widget.group, size: widget.size, pick: pick).padding(Space.page)
        case .delay: DelayWidget(size: widget.size).padding(Space.page)
        case .requests: RequestsWidget(size: widget.size).padding(Space.page)
        case .core: CoreWidget(size: widget.size).padding(Space.page)
        case .exit: ExitWidget(size: widget.size).padding(Space.page)
        case .usage: UsageWidget(size: widget.size).padding(Space.page)
        case .dns: DNSWidget(size: widget.size).padding(Space.page)
        case .nodes: NodesWidget(names: widget.nodes, size: widget.size).padding(Space.page)
        case .tailscale: TailscaleWidget(size: widget.size).padding(Space.page)
        case .profile: ProfileWidget(size: widget.size).padding(Space.page)
        case .tools: ToolsWidget().padding(Space.page)
        }
    }
}

private extension Store {
    /// The group that catches everything no other rule matched.
    var mainGroup: Proxy? {
        let groups = snapshot.visibleGroups(mode: config?.runMode), last = rules.last { $0.type == "Match" }?.proxy
        return groups.first { $0.name == last } ?? groups.first
    }
    var mainNode: String? { mainGroup.flatMap { snapshot.route(from: $0.name).last } }
}

// MARK: Parts

private struct Title: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.subheadline.weight(.medium)).foregroundStyle(Style.quiet).lineLimit(1) }
}

private struct Number: View {
    let value: String
    var unit = ""
    var font = Font.title
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value).font(font.weight(.semibold).monospacedDigit()).foregroundStyle(Style.text).lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText())
            if !unit.isEmpty { Text(unit).font(.footnote).foregroundStyle(Style.quiet) }
        }
    }
}

/// Three quarters of a ring that fills with its value.
private struct Gauge: View {
    let share: Double
    let color: Color
    var width: CGFloat = 8
    var body: some View {
        ZStack {
            Circle().trim(from: 0, to: 0.75).stroke(Color(.tertiarySystemFill), style: StrokeStyle(lineWidth: width, lineCap: .round))
            Circle().trim(from: 0, to: 0.75 * min(1, max(0.001, share))).stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round)).opacity(share > 0 ? 1 : 0)
        }
        .rotationEffect(.degrees(135)).padding(width / 2).animation(.smooth(duration: 0.5), value: share).accessibilityHidden(true)
    }
}

/// One bar made of several parts.
private struct ShareBar: View {
    let parts: [(count: Int, color: Color)]
    var body: some View {
        let sum = max(1, parts.reduce(0) { $0 + $1.count }), shown = parts.filter { $0.count > 0 }
        GeometryReader { box in
            HStack(spacing: 2) {
                ForEach(Array(shown.enumerated()), id: \.offset) { _, part in
                    Capsule().fill(part.color).frame(width: max(4, (box.size.width - CGFloat(shown.count - 1) * 2) * CGFloat(part.count) / CGFloat(sum)))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).clipShape(.capsule)
        }
        .frame(height: 8).background(Color(.tertiarySystemFill), in: .capsule).accessibilityHidden(true)
    }
}

private struct Key: View {
    let color: Color
    let text: String
    var body: some View { HStack(spacing: 5) { Circle().fill(color).frame(width: 7, height: 7); Text(text).lineLimit(1) }.font(.caption).foregroundStyle(Style.quiet) }
}

// MARK: Connection

private struct PowerWidget: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    @Environment(Library.self) private var library
    let size: HomeWidget.Size

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                if size != .small { words }
                if size != .small { Spacer(minLength: Space.gap) }
                button
            }
            Spacer(minLength: 8)
            if size == .small { words } else { ModeBar() }
        }
        .sensoryFeedback(.impact, trigger: session.isOn)
        .animation(.smooth(duration: 0.3), value: session.isOn)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(size == .small ? .headline : .title2.weight(.semibold)).foregroundStyle(Style.text).lineLimit(1).contentTransition(.opacity)
            Text(subtitle).font(size == .small ? .footnote : .subheadline).foregroundStyle(Style.quiet).lineLimit(size == .small ? 1 : 2)
        }
    }
    private var button: some View {
        let side: CGFloat = size == .small ? 52 : 64
        return Button { Task { await session.toggle() } } label: {
            Group { if session.isWorking || session.vpn.isBusy { ProgressView() } else { Image(systemName: "power").font(.title2.weight(.medium)) } }
                .foregroundStyle(session.isOn ? Color.white : Style.quiet).frame(width: side, height: side)
                .background(session.isOn ? Style.accentDeep : Color(.tertiarySystemFill), in: .circle)
        }
        .buttonStyle(.plain).disabled(session.isWorking).accessibilityLabel(session.isOn ? L("斷開") : L("連接"))
    }
    private var title: String {
        if session.isWorking || session.vpn.isBusy { return L("處理中") }
        guard session.isOn else { return L("未連接") }
        if case .offline = store.status { return L("內核沒有回應") }
        return session.isDemo ? L("示範模式") : L("已連接")
    }
    private var subtitle: String {
        if case .offline(let reason) = store.status { return reason }
        if store.isOnline, let node = store.mainNode, size != .small { return [library.selected?.name, node].compactMap { $0 }.joined(separator: " · ") }
        return library.selected?.name ?? L("先到「配置」加入訂閱")
    }
}

private struct ModeBar: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    var body: some View {
        SegmentBar(items: [RunMode.rule, .global, .direct].map { (value: $0, title: $0.title) }, chosen: store.config?.runMode ?? session.settings.mode) { mode in Task { await session.set(.mode(mode)) } }
            .disabled(session.isWorking).accessibilityLabel(L("模式"))
    }
}

private struct ModeWidget: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    let size: HomeWidget.Size
    private static let modes: [(RunMode, String)] = [(.rule, "arrow.triangle.branch"), (.global, "globe"), (.direct, "arrow.right")]
    var body: some View {
        let now = store.config?.runMode ?? session.settings.mode
        let layout = size == .small ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: Space.tile))
        layout {
            ForEach(Self.modes, id: \.0) { mode, symbol in
                let on = now == mode
                Button { Task { await session.set(.mode(mode)) } } label: {
                    Label(mode.title, systemImage: symbol).font(.subheadline.weight(on ? .semibold : .regular)).lineLimit(1).frame(maxWidth: .infinity, maxHeight: .infinity)
                        .foregroundStyle(on ? Style.accent : Style.text).background(on ? Style.fill.opacity(0.14) : Style.tile, in: .rect(cornerRadius: Radius.tile, style: .continuous))
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .animation(.smooth(duration: 0.25), value: now)
    }
}

private struct RouteWidget: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    let size: HomeWidget.Size
    var body: some View {
        Button { session.tab = .proxies } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text(L("目前路線")).font(.headline).foregroundStyle(Style.text)
                    Spacer()
                    if size == .large { if !store.moving.isEmpty { Pill(text: L("有流量"), color: Style.good).transition(.opacity) } }
                    else if let node = store.mainNode, store.isOnline { DelayLabel(delay: store.delay(of: node), busy: store.testing.contains(node)) }
                }
                if size == .large { GroupYard().padding(.top, 10) } else {
                    Spacer(minLength: 8)
                    GroupRoute(group: store.isOnline ? store.mainGroup?.name : nil)
                    Spacer(minLength: 0)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// The main groups side by side, each with the node it uses now.
private struct GroupYard: View {
    static let most = 5
    @Environment(Store.self) private var store
    var body: some View {
        let all = store.snapshot.visibleGroups(mode: store.config?.runMode).filter { !GroupLook.isRegion($0.name) }
        let groups = store.isOnline ? Array(([store.mainGroup].compactMap { $0 } + all.filter { $0.name != store.mainGroup?.name }).prefix(Self.most)) : []
        RailYard(lines: groups.map(line), off: !store.isOnline) { group in
            if let group = store.snapshot.nodes[group] { GroupState(group: group) }
        }
        .overlay { if groups.isEmpty { Text(store.isOnline ? L("現在是直連模式") : L("連接後會在這裡顯示。")).font(.footnote).foregroundStyle(Style.quiet) } }
    }
    private func line(_ group: Proxy) -> RailYard.Line {
        let node = store.snapshot.route(from: group.name).last ?? group.name
        let busy = store.testing.contains(node), dead = !busy && store.delay(of: node).tier == .failed && store.snapshot.nodes[node]?.isBuiltIn == false
        return .init(group: group.name, node: node == group.name ? group.type : node, motion: busy ? .testing : store.moving.contains(group.name) ? .moving : .idle, failed: dead)
    }
}

// MARK: Traffic

private struct SpeedWidget: View {
    @Environment(Store.self) private var store
    @Environment(\.isShown) private var shown
    let size: HomeWidget.Size
    var body: some View {
        // Nothing is read, and so nothing drawn, while another page is in front.
        let now = shown ? store.traffic : nil
        VStack(alignment: .leading, spacing: 0) {
            let layout = size == .small ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 0))
            layout {
                value(L("下載"), "arrow.down", now?.down, Style.fill)
                value(L("上傳"), "arrow.up", now?.up, Style.info)
            }
            .padding([.horizontal, .top], Space.page)
            if store.isOnline {
                if !shown { Spacer() } else if size == .small { SpeedDots().padding([.horizontal, .bottom], Space.page).padding(.top, 12) } else { SpeedCurves(both: true).padding(.top, 8) }
                if size == .large, let total = store.total {
                    HStack { Text(L("本次下載 \(bytes(total.down).text)")); Spacer(); Text(L("本次上傳 \(bytes(total.up).text)")) }
                        .font(.footnote.monospacedDigit()).foregroundStyle(Style.quiet).padding(.horizontal, Space.page).padding(.vertical, Space.gap)
                }
            } else {
                // The empty line of a chart, with a word on why it is empty.
                Spacer(minLength: 0)
                Rectangle().fill(.clear).frame(height: 1).overlay { Line().stroke(Style.faint, style: StrokeStyle(lineWidth: 1, dash: [3, 4])) }
                Text(L("連接後顯示流量曲線")).font(.caption).foregroundStyle(Style.quiet).lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, Space.page).padding(.vertical, Space.gap)
            }
        }
    }
    private func value(_ title: String, _ symbol: String, _ count: Int?, _ color: Color) -> some View {
        let text = rate(count ?? 0)
        return VStack(alignment: .leading, spacing: 1) {
            if size != .small { Label(title, systemImage: symbol).font(.caption.weight(.medium)).labelStyle(Tight()).foregroundStyle(color) }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if size == .small { Image(systemName: symbol).font(.caption.weight(.semibold)).foregroundStyle(color) }
                Number(value: count == nil ? "—" : text.number, unit: count == nil ? "" : text.unit, font: size == .small ? .title3 : .title)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .ignore).accessibilityLabel("\(title) \(text.text)")
    }
    private struct Tight: LabelStyle { func makeBody(configuration: Configuration) -> some View { HStack(spacing: 4) { configuration.icon; configuration.title } } }
    private struct Line: Shape { func path(in box: CGRect) -> Path { Path { $0.move(to: CGPoint(x: 0, y: box.midY)); $0.addLine(to: CGPoint(x: box.maxX, y: box.midY)) } } }
}

/// Each column is a second, the last one is now.
private struct SpeedDots: View {
    @Environment(Store.self) private var store
    private let columns = 16, rows = 6
    var body: some View {
        let past = Array(store.history.suffix(columns).map(\.down)), top = max(past.max() ?? 0, 1024)
        Canvas { context, size in
            let wide = size.width / CGFloat(columns), high = size.height / CGFloat(rows), side = min(4.5, wide * 0.7, high * 0.7)
            for column in 0..<columns {
                let index = column - (columns - past.count), value = index >= 0 ? past[index] : 0
                let lit = value > 0 ? max(1, Int((Double(value) / Double(top) * Double(rows)).rounded(.up))) : 0
                for row in 0..<rows {
                    let dot = CGRect(x: (CGFloat(column) + 0.5) * wide - side / 2, y: size.height - (CGFloat(row) + 0.5) * high - side / 2, width: side, height: side)
                    context.fill(Path(ellipseIn: dot), with: .color(row < lit ? Style.fill.opacity(column == columns - 1 ? 1 : 0.55) : Color(.tertiarySystemFill)))
                }
            }
        }
        .frame(maxHeight: .infinity).accessibilityHidden(true)
    }
}

private struct SpeedCurves: View {
    @Environment(Store.self) private var store
    let both: Bool
    var body: some View {
        let top = max(store.history.map { max($0.down, $0.up) }.max() ?? 0, 1024)
        ZStack {
            Curve(values: store.history.map(\.down), tick: store.tick, top: top, color: Style.fill, filled: true)
            if both { Curve(values: store.history.map(\.up), tick: store.tick, top: top, color: Style.info, filled: false) }
        }
        .frame(maxHeight: .infinity).accessibilityHidden(true)
    }
}

/// Moves on evenly between two samples. The line is drawn once for each sample and then only shifted.
private struct Curve: View {
    @Environment(\.accessibilityReduceMotion) private var still
    let values: [Int]
    let tick: Int
    let top: Int
    let color: Color
    let filled: Bool
    var body: some View {
        GeometryReader { box in
            let step = box.size.width / CGFloat(Store.samples - 2)
            Canvas { context, size in
                guard values.count > 1 else { return }
                let heights = values.map { 3 + (size.height - 5) * (1 - Double($0) / (Double(top) * 1.08)) }, bends = slopes(heights)
                func x(_ index: Int) -> CGFloat { size.width - CGFloat(values.count - 1 - index) * step }
                var line = Path()
                line.move(to: CGPoint(x: x(0), y: heights[0]))
                for index in 1..<values.count {
                    line.addCurve(to: CGPoint(x: x(index), y: heights[index]), control1: CGPoint(x: x(index - 1) + step / 3, y: heights[index - 1] + bends[index - 1] / 3), control2: CGPoint(x: x(index) - step / 3, y: heights[index] - bends[index] / 3))
                }
                if filled {
                    var area = line
                    area.addLine(to: CGPoint(x: x(values.count - 1), y: size.height)); area.addLine(to: CGPoint(x: x(0), y: size.height)); area.closeSubpath()
                    context.fill(area, with: .linearGradient(Gradient(colors: [color.opacity(0.28), color.opacity(0.02)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                }
                context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: filled ? 2 : 1.5, lineCap: .round, lineJoin: .round))
            }
            .frame(width: box.size.width + step)
            .keyframeAnimator(initialValue: 1.0, trigger: still ? 0 : tick) { view, part in view.offset(x: -step * part) } keyframes: { _ in
                KeyframeTrack { MoveKeyframe(0.0); LinearKeyframe(1.0, duration: 1) }
            }
        }
        .clipped()
    }
}

private struct UsageWidget: View {
    @Environment(Store.self) private var store
    @Environment(\.isShown) private var shown
    @Environment(Library.self) private var library
    /// The last answer stays readable while the VPN is off.
    @AppStorage("usage") private var saved = Data()
    @State private var usage: Usage?
    let size: HomeWidget.Size
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let usage {
                let today = bytes(usage.today.total)
                if size == .small {
                    Title(L("今日流量")); Spacer(minLength: 4)
                    Number(value: today.number, unit: today.unit)
                    Text(L("本月 \(bytes(usage.month.total).text)")).font(.footnote.monospacedDigit()).foregroundStyle(Style.quiet).lineLimit(1)
                    if let left { Text(L("剩餘 \(left)")).font(.footnote.monospacedDigit()).foregroundStyle(Style.quiet).lineLimit(1) }
                    split(usage.today).padding(.top, 10)
                } else {
                    HStack(alignment: .top) { column(L("今日"), usage.today, .title); column(L("本月"), usage.month, .title3); column(L("累計"), usage.all, .title3) }
                    Spacer(minLength: 8)
                    split(usage.month)
                    HStack(spacing: 14) { Key(color: Style.fill, text: L("代理")); Key(color: Style.good, text: L("直連")); Spacer(); Text(left.map { L("剩餘 \($0)") } ?? L("本月")).font(.caption.monospacedDigit()).foregroundStyle(Style.quiet) }.padding(.top, 9)
                }
            } else {
                Title(L("流量統計")); Spacer(minLength: 4)
                Text(L("連接後開始統計")).font(.footnote).foregroundStyle(Style.quiet)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).accessibilityElement(children: .combine)
        .onAppear { if usage == nil { usage = try? JSONDecoder().decode(Usage.self, from: saved) } }
        .task(id: store.isOnline && shown) {
            while store.isOnline, shown, !Task.isCancelled {
                if let new = try? await store.api.usage() { usage = new; if !(store.api is Demo) { saved = (try? JSONEncoder().encode(new)) ?? saved } }
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }
    /// Only some subscriptions say how much there is.
    private var left: String? { library.selected?.usage.flatMap { $0.total > 0 ? bytes(max(0, $0.total - $0.used)).text : nil } }
    private func split(_ sum: Usage.Sum) -> some View { ShareBar(parts: [(sum.total - sum.direct, Style.fill), (sum.direct, Style.good)]) }
    private func column(_ title: String, _ sum: Usage.Sum, _ font: Font) -> some View {
        let text = bytes(sum.total)
        return VStack(alignment: .leading, spacing: 2) { Title(title); Number(value: text.number, unit: text.unit, font: font) }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: Quality

private struct DelayWidget: View {
    @Environment(Store.self) private var store
    let size: HomeWidget.Size
    var body: some View {
        let node = store.isOnline ? store.mainNode : nil, delay = node.map { store.delay(of: $0) } ?? Delay.untested, busy = node.map { store.testing.contains($0) } ?? false
        Button { if let node { store.test([node]) } } label: {
            if size == .small { compact(node, delay, busy) } else { HStack(spacing: Space.page) {
                VStack(spacing: 2) {
                    ZStack {
                        Gauge(share: share(delay), color: Style.color(delay))
                        if busy { ProgressView() } else if case .measured(let ms) = delay {
                            VStack(spacing: -2) { Number(value: "\(ms)", font: .title2); Text("ms").font(.caption).foregroundStyle(Style.quiet) }
                        } else { Text(node == nil ? "—" : delay.label).font(.footnote.weight(.medium)).foregroundStyle(Style.color(delay)).multilineTextAlignment(.center).padding(.horizontal, 14) }
                    }
                    Text(node ?? L("未連接")).font(.footnote).foregroundStyle(Style.quiet).lineLimit(1).truncationMode(.middle)
                }
                .aspectRatio(0.95, contentMode: .fit)
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("節點延遲")).font(.headline).foregroundStyle(Style.text)
                    trend(node)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(.rect) }
        }
        .buttonStyle(.plain).disabled(node == nil || store.progress != nil).accessibilityElement(children: .combine).accessibilityHint(L("測速"))
    }
    private func compact(_ node: String?, _ delay: Delay, _ busy: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack { Title(L("延遲")); Spacer(minLength: 4); if busy { ProgressView().controlSize(.small) } else if node != nil { Pill(text: delay.word, color: Style.color(delay)) } }
            Spacer(minLength: 4)
            HStack(alignment: .bottom) {
                if case .measured(let ms) = delay { Number(value: "\(ms)", unit: "ms") } else { Number(value: "—") }
                Spacer(minLength: 4)
                SignalBars(lit: delay.bars, color: Style.color(delay))
            }
            Text(node ?? L("未連接")).font(.footnote).foregroundStyle(Style.quiet).lineLimit(1).truncationMode(.middle).padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).contentShape(.rect)
    }
    /// A full ring is a quick answer; it is empty where delays begin to count as high.
    private func share(_ delay: Delay) -> Double { if case .measured(let ms) = delay { max(0.06, 1 - Double(ms) / Double(Delay.highFrom)) } else { 0 } }

    @ViewBuilder private func trend(_ node: String?) -> some View {
        let past = node.flatMap { store.snapshot.nodes[$0]?.history }?.suffix(12).map(\.delay) ?? []
        if past.count < 2 { Text(L("多測幾次後，這裡會顯示變化。")).font(.footnote).foregroundStyle(Style.quiet) } else {
            let top = Double(max(past.max() ?? 1, 1))
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(Array(past.enumerated()), id: \.offset) { _, ms in
                    GeometryReader { box in
                        Capsule().fill(Style.color(Delay(milliseconds: ms)).opacity(0.75)).frame(height: ms > 0 ? max(5, box.size.height * Double(ms) / top) : 5).frame(maxHeight: .infinity, alignment: .bottom)
                    }
                    .frame(maxWidth: 12)
                }
            }
            Text(L("最近 \(past.count) 次")).font(.caption).foregroundStyle(Style.quiet)
        }
    }
}

private struct SignalBars: View {
    let lit: Int
    let color: Color
    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(1...5, id: \.self) { bar in Capsule().fill(bar <= lit ? color : Color(.tertiarySystemFill)).frame(width: 5, height: 6 + CGFloat(bar) * 4.5) }
        }
        .animation(.smooth(duration: 0.3), value: lit).padding(.bottom, 5).accessibilityHidden(true)
    }
}

struct NodesWidget: View {
    static let most = 12
    @Environment(Store.self) private var store
    let names: [String]?
    let size: HomeWidget.Size
    @State private var looking: Node?
    private struct Node: Identifiable { let id: String }
    private let columns = Array(repeating: GridItem(.flexible(), spacing: Space.tile), count: 3)
    var body: some View {
        // Until the user chooses, the first ones of the configuration.
        let shown = Array((names.flatMap { $0.isEmpty ? nil : $0 } ?? Array(store.allTestable.prefix(Self.most))).prefix(size == .large ? Self.most : 6))
        let up = store.isOnline ? shown.filter { if case .measured = store.delay(of: $0) { true } else { false } }.count : 0
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(L("節點監控")).font(.headline).foregroundStyle(Style.text)
                if up > 0 { Pill(text: L("\(up)/\(shown.count) 可用"), color: Style.good) }
                Spacer()
                Button { store.test(shown.filter { store.snapshot.nodes[$0] != nil }) } label: { Image(systemName: "bolt").font(.subheadline.weight(.medium)).foregroundStyle(Style.accent).frame(width: 32, height: 28).contentShape(.rect) }
                    .buttonStyle(.plain).disabled(!store.isOnline || store.progress != nil || shown.isEmpty).accessibilityLabel(L("測速"))
            }
            if shown.isEmpty { Spacer(); Text(L("連接後會在這裡顯示。")).font(.footnote).foregroundStyle(Style.quiet); Spacer() } else {
                // Rows share the height, whatever the number of nodes.
                let rows = size == .large ? 4 : 2
                Grid(horizontalSpacing: Space.tile, verticalSpacing: Space.tile) {
                    ForEach(0..<rows, id: \.self) { row in
                        GridRow { ForEach(0..<3, id: \.self) { column in
                            let index = row * 3 + column
                            if index < shown.count { cell(shown[index]) } else { Color.clear }
                        } }
                    }
                }
            }
        }
        .sheet(item: $looking) { NodeSheet(name: $0.id).presentationDetents([.medium]).presentationBackground(Style.page) }
    }
    private func cell(_ name: String) -> some View {
        let used = store.isOnline && name == store.mainNode
        let delay: Delay = !store.isOnline ? .untested : store.snapshot.nodes[name] == nil ? .missing : store.delay(of: name)
        return Button { looking = Node(id: name) } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.footnote.weight(.medium)).foregroundStyle(used ? Style.accent : Style.text).lineLimit(1).truncationMode(.middle)
                HStack(spacing: 4) {
                    Circle().fill(Style.color(delay)).frame(width: 6, height: 6)
                    Text(store.testing.contains(name) ? "···" : delay.label).font(.caption.monospacedDigit()).foregroundStyle(Style.quiet).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .padding(.horizontal, 9).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(used ? Style.fill.opacity(0.12) : Style.tile, in: .rect(cornerRadius: Radius.tile, style: .continuous))
            .overlay { if used { RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).strokeBorder(Style.fill.opacity(0.6), lineWidth: 1) } }
            .contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityElement(children: .combine)
    }
}

/// More about one node of the widget.
private struct NodeSheet: View {
    @Environment(Store.self) private var store
    let name: String
    @State private var reason: String?
    @State private var busy = false
    var body: some View {
        let info = store.snapshot.nodes[name], past = info?.history?.suffix(8).map { Delay(milliseconds: $0.delay).label } ?? []
        NavigationStack {
            List {
                LabeledContent(L("延遲")) { DelayLabel(delay: store.delay(of: name), busy: store.testing.contains(name)) }
                if let type = info?.type { LabeledContent(L("協議"), value: type) }
                if past.count > 1 { LabeledContent(L("最近 \(past.count) 次")) { Text(past.joined(separator: "  ")).font(.footnote.monospacedDigit()) } }
                Button(L("測速"), systemImage: "bolt") { store.test([name]) }.disabled(!store.isOnline || store.progress != nil || info == nil)
                if info != nil, info?.provider == nil {
                    Button { busy = true; Task { reason = await store.reason(name); busy = false } } label: { LabeledContent { if busy { ProgressView() } } label: { Label(L("查看失敗原因"), systemImage: "questionmark.circle") } }.disabled(!store.isOnline || busy)
                    if let reason { Text(reason).font(.footnote).foregroundStyle(Style.quiet) }
                }
            }
            .settings(name)
        }
    }
}

private struct ExitWidget: View {
    @Environment(Store.self) private var store
    @Environment(\.isShown) private var shown
    @State private var exit: Exit?
    @State private var found: String?
    @State private var run = 0
    let size: HomeWidget.Size
    var body: some View {
        let node = store.isOnline ? store.mainNode : nil
        Button { found = nil; run += 1 } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack { Image(systemName: "globe.asia.australia.fill").font(.title2).foregroundStyle(node == nil ? Style.faint : Style.info); Spacer(); if node != nil, found != node { ProgressView().controlSize(.small) } }
                Spacer(minLength: 0)
                Text(exit?.place ?? (node == nil ? L("未連接") : found == node ? L("查不到") : L("正在查詢"))).font(size == .small ? .headline : .title3.weight(.semibold)).foregroundStyle(Style.text).lineLimit(1).minimumScaleFactor(0.8)
                Text(exit?.v4 ?? exit?.v6 ?? "—").font(.footnote.monospacedDigit()).foregroundStyle(Style.text).lineLimit(1).minimumScaleFactor(0.7)
                if size == .small { Text(exit?.owner ?? " ").font(.caption).foregroundStyle(Style.quiet).lineLimit(1) } else {
                    HStack { Text(exit?.owner ?? "—").lineLimit(1); Spacer(); Text(node.flatMap { store.snapshot.nodes[$0]?.type } ?? "") }.font(.footnote).foregroundStyle(Style.quiet)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain).disabled(node == nil).accessibilityElement(children: .combine)
        .task(id: "\(node ?? "") \(run) \(shown)") {
            guard shown else { return }
            guard let node else { exit = nil; found = nil; return }
            guard found != node else { return }
            let new = await Exit.look(store.api, node)
            if !Task.isCancelled { exit = new; found = node }
        }
    }
}

// MARK: Activity

private struct RequestsWidget: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    let size: HomeWidget.Size
    var body: some View {
        // Rejected ones close at once, so those that just ended count too.
        let counts = (store.connections + store.closed).reduce(into: [Outbound: Int]()) { $0[$1.outbound, default: 0] += 1 }
        Button { session.open(.requests) } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) { Number(value: "\(store.connections.count)", font: .largeTitle); if size != .small { Text(L("個連線")).font(.subheadline).foregroundStyle(Style.quiet); Spacer() } }
                if size == .small { Text(L("個連線")).font(.subheadline).foregroundStyle(Style.quiet) }
                Spacer(minLength: 6)
                if size != .small {
                    ForEach(store.connections.prefix(size == .medium ? 2 : 9)) { item in
                        HStack(spacing: 8) { Text(item.host).lineLimit(1).truncationMode(.middle).foregroundStyle(Style.text); Spacer(minLength: 8); Text(item.chains.first ?? "").lineLimit(1).foregroundStyle(item.outbound.color).layoutPriority(1) }
                            .font(.footnote).frame(maxHeight: .infinity)
                    }
                    Spacer(minLength: 6)
                }
                ShareBar(parts: Outbound.allCases.map { (counts[$0] ?? 0, $0.color) })
                HStack(spacing: size == .small ? 6 : 14) { ForEach(Outbound.allCases, id: \.self) { Key(color: $0.color, text: size == .small ? "\(counts[$0] ?? 0)" : "\($0.title) \(counts[$0] ?? 0)"); if size == .small, $0 != .reject { Spacer(minLength: 0) } } }
                    .monospacedDigit().padding(.top, 9)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityElement(children: .combine)
    }
}

private struct DNSWidget: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    @Environment(\.isShown) private var shown
    @State private var asked = 0
    @State private var cached = 0
    @State private var failed = 0
    @State private var waited = 0
    let size: HomeWidget.Size
    var body: some View {
        let share = asked > 0 ? Double(cached) / Double(asked) : 0, sent = asked - cached
        Button { session.open(.dns) } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) { Text("DNS").font(.headline).foregroundStyle(Style.text); Text(L("\(asked) 次查詢")).font(.footnote.monospacedDigit()).foregroundStyle(Style.quiet).lineLimit(1) }
                    Spacer(minLength: 4)
                    ZStack { Gauge(share: share, color: Style.info, width: 5); Text(asked > 0 ? "\(Int(share * 100))%" : "—").font(.caption2.weight(.medium).monospacedDigit()).foregroundStyle(Style.text) }.frame(width: 46, height: 46)
                }
                Spacer(minLength: 6)
                let layout = size == .small ? AnyLayout(VStackLayout(spacing: 5)) : AnyLayout(HStackLayout(spacing: Space.page))
                layout {
                    fact(L("緩存命中"), "\(cached)"); fact(L("平均響應"), sent > 0 ? "\(waited / sent) ms" : "—")
                    if size != .small { fact(L("失敗"), "\(failed)") }
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityElement(children: .combine)
        .task(id: store.isOnline && shown) {
            guard store.isOnline, shown else { return }
            // Many questions come at once; they are counted first and shown once a second.
            var new = (asked: 0, cached: 0, failed: 0, waited: 0), last = ContinuousClock.now
            do {
                for try await entry in store.api.queries() {
                    new.asked += 1
                    if entry.cached == true { new.cached += 1 } else { new.waited += entry.delay }
                    if !(entry.error ?? "").isEmpty { new.failed += 1 }
                    guard last.duration(to: .now) > .seconds(1) else { continue }
                    (asked, cached, failed, waited) = (asked + new.asked, cached + new.cached, failed + new.failed, waited + new.waited)
                    (new, last) = ((0, 0, 0, 0), .now)
                }
            } catch {}
        }
    }
    private func fact(_ title: String, _ value: String) -> some View {
        HStack { Text(title).foregroundStyle(Style.quiet); Spacer(minLength: 4); Text(value).foregroundStyle(Style.text).monospacedDigit() }.font(.footnote).lineLimit(1).minimumScaleFactor(0.8)
    }
}

private struct CoreWidget: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    let size: HomeWidget.Size
    /// iOS ends a VPN extension that uses more.
    private let limit = 50 * 1_048_576
    var body: some View {
        let memory = store.memory.map(bytes)
        HStack(spacing: Space.page) {
            VStack(alignment: .leading, spacing: 0) {
                HStack { Title(L("內核")); Spacer(minLength: 4); Pill(text: state, color: color) }
                Spacer(minLength: 4)
                Number(value: memory?.number ?? "—", unit: memory?.unit ?? "")
                ProgressView(value: min(1, Double(store.memory ?? 0) / Double(limit))).tint(Style.info).padding(.top, 6)
                Text(L("記憶體，上限 50 MB")).font(.caption).foregroundStyle(Style.quiet).lineLimit(1).minimumScaleFactor(0.8).padding(.top, 6)
            }
            if size != .small {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) { Title(L("運行時間")); if let date = session.vpn.startedAt, !session.isDemo { Text(date, style: .timer).font(.headline.monospacedDigit()).foregroundStyle(Style.text) } else { Text("—").font(.headline).foregroundStyle(Style.text) } }
                    VStack(alignment: .leading, spacing: 2) { Title(L("版本")); Text(store.version.isEmpty ? "—" : "Concord " + store.version).font(.headline).foregroundStyle(Style.text).lineLimit(1).minimumScaleFactor(0.7) }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
    private var state: String {
        switch store.status { case .running: L("正常"); case .connecting: L("正在連接"); case .offline: L("沒有回應"); case .stopped: L("未運行") }
    }
    private var color: Color { switch store.status { case .running: Style.good; case .connecting: Style.slow; case .offline: Style.bad; case .stopped: Style.quiet } }
}

// MARK: Shortcuts

private struct GroupWidget: View {
    @Environment(Store.self) private var store
    let name: String?
    let size: HomeWidget.Size
    let pick: (String) -> Void
    var body: some View {
        if let group = name.flatMap({ store.snapshot.nodes[$0] }) ?? (name == nil ? store.mainGroup : nil) {
            VStack(alignment: .leading, spacing: 10) {
                Button { pick(group.name) } label: {
                    let words = VStack(alignment: .leading, spacing: 1) {
                        Text(group.name).font(.headline).foregroundStyle(Style.text).lineLimit(1)
                        Text(group.now ?? group.type).font(.footnote).foregroundStyle(Style.quiet).lineLimit(1).truncationMode(.middle)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: size == .small ? .top : .center, spacing: 10) { GroupIcon(group: group); if size != .small { words }; Spacer(minLength: 0); DelayLabel(delay: store.delay(of: group.name)) }
                        if size == .small { Spacer(minLength: 4); words }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                if size == .medium { nodes(group, 4) } else if size == .large { nodes(group, 12) }
            }
        } else {
            VStack(alignment: .leading) { Title(name ?? L("代理組")); Spacer(); Text(L("連接後會在這裡顯示。")).font(.footnote).foregroundStyle(Style.quiet) }
        }
    }
    private func nodes(_ group: Proxy, _ count: Int) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.tile), GridItem(.flexible(), spacing: Space.tile)], spacing: Space.tile) {
            ForEach(Array((group.all ?? []).prefix(count).enumerated()), id: \.offset) { _, node in
                let on = node == group.now
                Button { Task { await store.select(node, in: group.name) } } label: {
                    Text(node).lineLimit(1).truncationMode(.middle).font(.footnote.weight(on ? .medium : .regular)).foregroundStyle(on ? Style.accent : Style.text).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10).frame(height: 36).background(on ? Style.fill.opacity(0.14) : Style.tile, in: .rect(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain).disabled(!group.isSelectable)
            }
        }
    }
}

private struct TailscaleWidget: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    @Environment(\.isShown) private var shown
    @State private var status: TailscaleStatus?
    let size: HomeWidget.Size
    private var on: Bool { session.isDemo || session.settings.tailscaleOn == true }
    var body: some View {
        let online = status?.state == "running" ? status?.peers.filter(\.online) ?? [] : []
        Button { session.open(.tailscale) } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack { Text("Tailscale").font(.headline).foregroundStyle(Style.text).lineLimit(1).minimumScaleFactor(0.8); Spacer(minLength: 4); if size != .small, !online.isEmpty { Pill(text: L("\(online.count) 在線"), color: Style.good) } }
                if !on || status?.state != "running" {
                    Spacer(minLength: 0); Text(!on ? L("未開啟") : status?.title ?? L("未連接")).font(.subheadline).foregroundStyle(Style.quiet)
                } else if size == .small { Spacer(minLength: 0); Number(value: "\(online.count)"); Text(L("部裝置在線")).font(.footnote).foregroundStyle(Style.quiet) } else {
                    ForEach(online.prefix(4)) { device in HStack { Text(device.name).foregroundStyle(Style.text); Spacer(); Text(device.addrs.first ?? "").foregroundStyle(Style.quiet).monospacedDigit() }.font(.footnote).lineLimit(1) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .task(id: on && store.isOnline && shown) {
            if !on || !store.isOnline { status = nil }
            while on, store.isOnline, shown, !Task.isCancelled { if let new = try? await store.api.tailscale(), new != status { status = new }; try? await Task.sleep(for: .seconds(15)) }
        }
    }
}

private struct ProfileWidget: View {
    @Environment(Session.self) private var session
    @Environment(Library.self) private var library
    let size: HomeWidget.Size
    var body: some View {
        Button { session.tab = .profiles } label: {
            VStack(alignment: .leading, spacing: 5) {
                Title(L("配置"))
                Text(library.selected?.name ?? L("先到「配置」加入訂閱")).font(.headline).foregroundStyle(Style.text).lineLimit(size == .small ? 2 : 1)
                Spacer(minLength: 0)
                if let usage = library.selected?.usage, usage.total > 0 {
                    Text("\(bytes(usage.used).text) / \(bytes(usage.total).text)").font(.footnote.monospacedDigit()).foregroundStyle(Style.quiet).lineLimit(1).minimumScaleFactor(0.7)
                    ProgressView(value: min(1, Double(usage.used) / Double(usage.total))).tint(Style.fill)
                } else if let profile = library.selected { Text(L("\(profile.nodes) 個節點")).font(.footnote).foregroundStyle(Style.quiet) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

private struct ToolsWidget: View {
    @Environment(Session.self) private var session
    var body: some View {
        HStack(spacing: 4) {
            ForEach([MorePage.capture, .diagnostics, .test, .logs], id: \.self) { page in
                Button { session.open(page) } label: {
                    VStack(spacing: 8) {
                        page.label.labelStyle(.iconOnly).font(.title3).foregroundStyle(Style.accent).frame(width: 54, height: 54).background(Style.fill.opacity(0.12), in: .circle)
                        Text(page.title).font(.footnote).foregroundStyle(Style.text).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }
}
