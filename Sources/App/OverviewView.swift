import SwiftUI

struct OverviewView: View {
    @Environment(Store.self) private var store
    @Environment(Session.self) private var session
    @Environment(Library.self) private var library

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    connection
                    if let main { route(main) }
                    speed
                    HStack(spacing: 12) {
                        Button { session.open(.requests) } label: { number(L("請求"), "\(store.connections.count)", "") }.buttonStyle(.plain)
                        let memory = store.memory.map(bytes)
                        number(L("內核記憶體"), memory?.number ?? "—", memory?.unit ?? "")
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            }
            .background(Style.page.ignoresSafeArea())
            .navigationTitle("Rail")
        }
    }

    /// The group that catches everything no other rule matched.
    private var main: Proxy? {
        let groups = store.snapshot.visibleGroups(mode: store.config?.runMode)
        let last = store.rules.last { $0.type == "Match" }?.proxy
        return groups.first { $0.name == last } ?? groups.first
    }

    private var connection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.title2.weight(.semibold)).foregroundStyle(Style.text)
                    Text(subtitle).font(.subheadline).foregroundStyle(Style.quiet).lineLimit(2)
                }
                Spacer(minLength: 8)
                Button { Task { await session.toggle() } } label: {
                    Group { if session.isWorking || session.vpn.isBusy { ProgressView() } else { Image(systemName: "power").font(.title2.weight(.semibold)) } }
                        .foregroundStyle(session.isOn ? Style.card : Style.accent).frame(width: 60, height: 60)
                        .background(session.isOn ? Style.fill : Style.tile, in: .circle)
                }
                .buttonStyle(.plain).disabled(session.isWorking).accessibilityLabel(session.isOn ? L("斷開") : L("連接"))
            }
            Picker(L("模式"), selection: Binding { store.config?.runMode ?? .rule } set: { mode in Task { await session.set(.mode(mode)) } }) {
                Text(L("規則")).tag(RunMode.rule); Text(L("全局")).tag(RunMode.global); Text(L("直連")).tag(RunMode.direct)
            }
            .pickerStyle(.segmented).disabled(!store.isOnline)
        }
        .panel()
        .sensoryFeedback(.impact, trigger: session.isOn)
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

    private func route(_ group: Proxy) -> some View {
        Button { session.tab = .proxies } label: {
            VStack(alignment: .leading, spacing: 14) {
                Text(L("目前路線")).font(.subheadline).foregroundStyle(Style.quiet)
                RouteLine(stops: ["iPhone"] + store.snapshot.route(from: group.name) + [L("網站")], color: Style.fill)
            }
            .panel()
        }
        .buttonStyle(.plain)
    }

    private var speed: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 24) { value(L("下載"), store.traffic?.down, Style.good); value(L("上傳"), store.traffic?.up, Style.line(2)) }
            ZStack { Curve(values: store.history.map(\.down), color: Style.good, filled: true); Curve(values: store.history.map(\.up), color: Style.line(2), filled: false) }
                .frame(height: 84).accessibilityHidden(true)
        }
        .panel()
    }
    private func value(_ title: String, _ count: Int?, _ color: Color) -> some View {
        let text = rate(count ?? 0)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) { Circle().fill(color).frame(width: 7, height: 7); Text(title).font(.caption).foregroundStyle(Style.quiet) }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(text.number).font(.title2.weight(.semibold).monospacedDigit()).foregroundStyle(Style.text)
                Text(text.unit).font(.caption).foregroundStyle(Style.quiet)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
    private func number(_ title: String, _ value: String, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(Style.quiet)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.title2.weight(.semibold).monospacedDigit()).foregroundStyle(Style.text)
                Text(unit).font(.caption).foregroundStyle(Style.quiet)
            }
        }
        .panel().accessibilityElement(children: .combine)
    }
}

private struct Curve: View {
    @Environment(Store.self) private var store
    let values: [Int]
    let color: Color
    let filled: Bool
    var body: some View {
        Canvas { context, size in
            guard values.count > 1 else { return }
            let top = CGFloat(max(store.peak.down, store.peak.up, 1024)) * 1.1, step = size.width / CGFloat(values.count - 1)
            let points = values.enumerated().map { CGPoint(x: CGFloat($0.offset) * step, y: size.height * (1 - CGFloat($0.element) / top)) }
            var line = Path(); line.addLines(points)
            if filled {
                var area = line
                area.addLine(to: CGPoint(x: size.width, y: size.height)); area.addLine(to: CGPoint(x: 0, y: size.height)); area.closeSubpath()
                context.fill(area, with: .color(color.opacity(0.14)))
            }
            context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
    }
}
