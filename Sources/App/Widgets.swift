import SwiftUI

/// One widget. Each kind is a view of its own, so that new data only draws the widgets that show it.
struct WidgetView: View {
    static let corner: CGFloat = 24
    let widget: HomeWidget
    /// Opens the nodes of a group.
    let pick: (String) -> Void

    var body: some View {
        Group {
            switch widget.kind {
            case .power: PowerWidget(size: widget.size)
            case .route: RouteWidget()
            case .speed: SpeedWidget(size: widget.size)
            case .mode: ModeWidget(size: widget.size)
            case .group: GroupWidget(name: widget.group, size: widget.size, pick: pick)
            case .delay: DelayWidget()
            case .requests: RequestsWidget(size: widget.size)
            case .tailscale: TailscaleWidget(size: widget.size)
            case .profile: ProfileWidget(size: widget.size)
            case .memory: MemoryWidget()
            case .tools: ToolsWidget()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(16).background(Style.card, in: .rect(cornerRadius: Self.corner, style: .continuous))
        .clipShape(.rect(cornerRadius: Self.corner, style: .continuous))
    }
}

private extension Store {
    /// The group that catches everything no other rule matched.
    var mainGroup: Proxy? {
        let groups = snapshot.visibleGroups(mode: config?.runMode), last = rules.last { $0.type == "Match" }?.proxy
        return groups.first { $0.name == last } ?? groups.first
    }
}

private struct Head: View {
    let symbol: String
    let title: String
    var color = Style.accent
    var body: some View {
        HStack(spacing: 6) { Image(systemName: symbol).foregroundStyle(color); Text(title).foregroundStyle(Style.quiet).lineLimit(1) }.font(.footnote.weight(.semibold))
    }
}

private struct Number: View {
    let value: String
    var unit = ""
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value).font(.title.weight(.semibold).monospacedDigit()).foregroundStyle(Style.text).lineLimit(1).minimumScaleFactor(0.6)
            Text(unit).font(.footnote).foregroundStyle(Style.quiet)
        }
    }
}

private struct PowerWidget: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    @Environment(Library.self) private var library
    let size: HomeWidget.Size

    var body: some View {
        let layout = size == .small ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            if size == .small { button; Spacer(minLength: 0) }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(size == .small ? .headline : .title2.weight(.semibold)).foregroundStyle(Style.text).lineLimit(1)
                Text(subtitle).font(size == .small ? .caption : .subheadline).foregroundStyle(Style.quiet).lineLimit(size == .small ? 1 : 3)
            }
            if size != .small { Spacer(minLength: 0); button }
        }
        .frame(maxHeight: .infinity)
        .sensoryFeedback(.impact, trigger: session.isOn)
    }

    private var button: some View {
        let side: CGFloat = size == .small ? 58 : 76
        return Button { Task { await session.toggle() } } label: {
            Group { if session.isWorking || session.vpn.isBusy { ProgressView() } else { Image(systemName: "power").font(size == .small ? .title2.weight(.semibold) : .title.weight(.semibold)) } }
                .foregroundStyle(session.isOn ? Style.card : Style.accent).frame(width: side, height: side)
                .background(session.isOn ? Style.fill : Style.tile, in: .circle)
                .animation(.smooth(duration: 0.3), value: session.isOn)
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
        return session.isDemo ? L("畫面上的資料不是真的") : library.selected?.name ?? L("先到「配置」加入訂閱")
    }
}

private struct RouteWidget: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    var body: some View {
        Button { session.tab = .proxies } label: {
            VStack(alignment: .leading, spacing: 0) {
                Head(symbol: "point.topleft.down.to.point.bottomright.curvepath", title: L("目前路線"))
                Spacer(minLength: 8)
                RouteLine(stops: ["iPhone"] + (store.mainGroup.map { store.snapshot.route(from: $0.name) } ?? []) + [L("網站")], color: Style.fill)
                Spacer(minLength: 8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

private struct SpeedWidget: View {
    @Environment(Store.self) private var store
    let size: HomeWidget.Size
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if size == .small {
                value(L("下載"), store.traffic?.down, Style.good)
                value(L("上傳"), store.traffic?.up, Style.line(2))
            } else {
                HStack { value(L("下載"), store.traffic?.down, Style.good); value(L("上傳"), store.traffic?.up, Style.line(2)) }
            }
            curves
            if size == .large, let total = store.total {
                HStack {
                    Text(L("本次下載 \(bytes(total.down).text)")); Spacer(); Text(L("本次上傳 \(bytes(total.up).text)"))
                }
                .font(.caption.monospacedDigit()).foregroundStyle(Style.quiet)
            }
        }
    }
    private var curves: some View {
        let top = max(store.peak.down, store.peak.up, 1024)
        return ZStack {
            Curve(values: store.history.map(\.down), tick: store.tick, top: top, color: Style.good, filled: true)
            if size != .small { Curve(values: store.history.map(\.up), tick: store.tick, top: top, color: Style.line(2), filled: false) }
        }
        .frame(maxHeight: .infinity).accessibilityHidden(true)
    }
    private func value(_ title: String, _ count: Int?, _ color: Color) -> some View {
        let text = rate(count ?? 0)
        return VStack(alignment: .leading, spacing: 0) {
            if size != .small { HStack(spacing: 5) { Circle().fill(color).frame(width: 7, height: 7); Text(title).font(.caption).foregroundStyle(Style.quiet) } }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                if size == .small { Image(systemName: title == L("下載") ? "arrow.down" : "arrow.up").font(.caption.weight(.bold)).foregroundStyle(color) }
                Text(text.number).font((size == .small ? Font.title3 : .title2).weight(.semibold).monospacedDigit()).foregroundStyle(Style.text)
                Text(text.unit).font(.caption).foregroundStyle(Style.quiet)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .ignore).accessibilityLabel("\(title) \(text.text)")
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
                let points = values.enumerated().map { CGPoint(x: size.width - CGFloat(values.count - 1 - $0.offset) * step, y: 2 + (size.height - 4) * (1 - CGFloat($0.element) / (CGFloat(top) * 1.1))) }
                var line = Path(); line.addLines(points)
                if filled {
                    var area = line
                    area.addLine(to: CGPoint(x: points[points.count - 1].x, y: size.height)); area.addLine(to: CGPoint(x: points[0].x, y: size.height)); area.closeSubpath()
                    context.fill(area, with: .color(color.opacity(0.14)))
                }
                context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            .frame(width: box.size.width + step)
            .keyframeAnimator(initialValue: 1.0, trigger: still ? 0 : tick) { view, part in view.offset(x: -step * part) } keyframes: { _ in
                KeyframeTrack { MoveKeyframe(0.0); LinearKeyframe(1.0, duration: 1) }
            }
        }
        .clipped()
    }
}

private struct ModeWidget: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    let size: HomeWidget.Size
    private let modes: [(RunMode, String)] = [(.rule, "arrow.triangle.branch"), (.global, "globe"), (.direct, "arrow.right")]
    var body: some View {
        let now = store.config?.runMode ?? session.settings.mode
        VStack(alignment: .leading, spacing: 10) {
            if size != .small { Head(symbol: "arrow.triangle.branch", title: L("模式")) }
            let layout = size == .small ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                ForEach(modes, id: \.0) { mode, symbol in
                    Button { Task { await session.set(.mode(mode)) } } label: {
                        Label(mode.title, systemImage: symbol).font(.subheadline.weight(.medium)).lineLimit(1).frame(maxWidth: .infinity, maxHeight: .infinity)
                            .foregroundStyle(now == mode ? Style.card : Style.text).background(now == mode ? Style.accent : Style.tile, in: .rect(cornerRadius: 13))
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(now == mode ? .isSelected : [])
                }
            }
            .disabled(!store.isOnline)
        }
        .animation(.smooth(duration: 0.25), value: now)
    }
}

private struct GroupWidget: View {
    @Environment(Store.self) private var store
    let name: String?
    let size: HomeWidget.Size
    let pick: (String) -> Void
    var body: some View {
        if let group = name.flatMap({ store.snapshot.nodes[$0] }) ?? (name == nil ? store.mainGroup : nil) {
            VStack(alignment: .leading, spacing: 10) {
                Button { pick(group.name) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .top) { GroupIcon(group: group, color: Style.fill); Spacer(minLength: 0); DelayLabel(delay: store.delay(of: group.name)) }
                        if size == .small { Spacer(minLength: 4) }
                        Text(group.name).font(.headline).foregroundStyle(Style.text).lineLimit(1)
                        Text(group.now ?? group.type).font(.caption).foregroundStyle(Style.quiet).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, maxHeight: size == .small ? .infinity : nil, alignment: .leading).contentShape(.rect)
                }
                .buttonStyle(.plain)
                if size == .medium { nodes(group, 2) } else if size == .large { nodes(group, 8) }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) { Head(symbol: "square.grid.2x2.fill", title: name ?? L("代理組")); Text(L("連接後會在這裡顯示。")).font(.caption).foregroundStyle(Style.quiet) }
        }
    }
    private func nodes(_ group: Proxy, _ count: Int) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(Array((group.all ?? []).prefix(count).enumerated()), id: \.offset) { _, node in
                Button { Task { await store.select(node, in: group.name) } } label: {
                    HStack { Text(node).lineLimit(1); Spacer(minLength: 0) }.font(.footnote.weight(.medium)).foregroundStyle(node == group.now ? Style.accent : Style.text)
                        .padding(.horizontal, 10).frame(height: 40).background(node == group.now ? Style.fill.opacity(0.15) : Style.tile, in: .rect(cornerRadius: 12))
                }
                .buttonStyle(.plain).disabled(!group.isSelectable)
            }
        }
    }
}

private struct DelayWidget: View {
    @Environment(Store.self) private var store
    var body: some View {
        let node = store.mainGroup.flatMap { store.snapshot.route(from: $0.name).last }, delay = node.map { store.delay(of: $0) } ?? Delay.untested
        Button { if let node { store.test([node]) } } label: {
            VStack(alignment: .leading, spacing: 2) {
                Head(symbol: "bolt.fill", title: L("節點延遲"))
                Spacer(minLength: 4)
                if let node, store.testing.contains(node) { ProgressView() } else if case .measured(let ms) = delay { Number(value: "\(ms)", unit: "ms") } else { Text(delay.label).font(.title3.weight(.semibold)).foregroundStyle(Style.color(delay)) }
                Text(node ?? "—").font(.caption).foregroundStyle(Style.quiet).lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).contentShape(.rect)
        }
        .buttonStyle(.plain).disabled(!store.isOnline || store.progress != nil)
    }
}

private struct RequestsWidget: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    let size: HomeWidget.Size
    var body: some View {
        Button { session.open(.requests) } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack { Head(symbol: "arrow.left.arrow.right", title: L("請求")); Spacer(); if size != .small { Text("\(store.connections.count)").font(.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(Style.text) } }
                if size == .small { Spacer(minLength: 0); Number(value: "\(store.connections.count)"); Text(L("目前連線")).font(.caption).foregroundStyle(Style.quiet) } else {
                    ForEach(store.connections.prefix(size == .medium ? 4 : 11)) { item in
                        HStack { Text(item.host).lineLimit(1).truncationMode(.middle).foregroundStyle(Style.text); Spacer(minLength: 8); Text(item.chains.first ?? "").lineLimit(1).foregroundStyle(Style.quiet) }.font(.caption)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

private struct TailscaleWidget: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    @State private var status: TailscaleStatus?
    let size: HomeWidget.Size
    private var on: Bool { session.isDemo || session.settings.tailscaleOn == true }
    var body: some View {
        Button { session.open(.tailscale) } label: {
            VStack(alignment: .leading, spacing: 6) {
                Head(symbol: "circle.grid.3x3", title: "Tailscale")
                if size == .small { Spacer(minLength: 0) }
                if !on { Text(L("未開啟")).font(.headline).foregroundStyle(Style.text) }
                else if let status, status.state == "running" {
                    let online = status.peers.filter(\.online)
                    if size == .small { Number(value: "\(online.count)"); Text(L("部裝置在線")).font(.caption).foregroundStyle(Style.quiet) } else {
                        ForEach(online.prefix(4)) { device in HStack { Text(device.name).foregroundStyle(Style.text); Spacer(); Text(device.addrs.first ?? "").foregroundStyle(Style.quiet) }.font(.caption).lineLimit(1) }
                    }
                } else { Text(status?.title ?? L("未連接")).font(.headline).foregroundStyle(Style.text) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .task(id: on && store.isOnline) {
            status = nil
            while on, store.isOnline, !Task.isCancelled { status = (try? await store.api.tailscale()) ?? status; try? await Task.sleep(for: .seconds(15)) }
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
                Head(symbol: "doc.text.fill", title: L("配置"))
                Spacer(minLength: 0)
                Text(library.selected?.name ?? L("先到「配置」加入訂閱")).font(.headline).foregroundStyle(Style.text).lineLimit(size == .small ? 2 : 1)
                if let usage = library.selected?.usage, usage.total > 0 {
                    ProgressView(value: min(1, Double(usage.used) / Double(usage.total))).tint(Style.fill)
                    Text("\(bytes(usage.used).text) / \(bytes(usage.total).text)").font(.caption.monospacedDigit()).foregroundStyle(Style.quiet).lineLimit(1).minimumScaleFactor(0.7)
                } else if let profile = library.selected { Text(L("\(profile.nodes) 個節點")).font(.caption).foregroundStyle(Style.quiet) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

private struct MemoryWidget: View {
    @Environment(Store.self) private var store
    var body: some View {
        let memory = store.memory.map(bytes)
        VStack(alignment: .leading, spacing: 2) { Head(symbol: "memorychip", title: L("內核記憶體")); Spacer(minLength: 0); Number(value: memory?.number ?? "—", unit: memory?.unit ?? "") }
            .accessibilityElement(children: .combine)
    }
}

private struct ToolsWidget: View {
    @Environment(Session.self) private var session
    var body: some View {
        HStack(spacing: 4) {
            ForEach([MorePage.capture, .diagnostics, .test, .logs], id: \.self) { page in
                Button { session.open(page) } label: {
                    VStack(spacing: 8) {
                        page.label.labelStyle(.iconOnly).font(.title3.weight(.medium)).foregroundStyle(Style.accent).frame(width: 54, height: 54).background(Style.tile, in: .circle)
                        Text(page.title).font(.caption).foregroundStyle(Style.text).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }
}
