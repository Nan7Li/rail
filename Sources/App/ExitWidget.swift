import SwiftUI

extension Store {
    var exitWays: [ExitWay] { isOnline ? snapshot.exits(mode: config?.runMode, targets: ruleTargets, main: mainGroup?.name) : [] }
}

extension ExitReport.Kind {
    var title: String { switch self { case .home: L("家寬"); case .mobile: L("行動網絡"); case .center: L("機房"); case .unknown: L("未知") } }
    var symbol: String { switch self { case .home: "house.fill"; case .mobile: "antenna.radiowaves.left.and.right"; case .center: "server.rack"; case .unknown: "globe" } }
    var color: Color { switch self { case .home: Style.good; case .mobile, .center: Style.info; case .unknown: Style.quiet } }
}

extension ExitReport.Grade {
    var title: String { switch self { case .spotless: L("極度純淨"); case .clean: L("純淨"); case .fair: L("良好"); case .risky: L("有風險"); case .bad: L("高風險") } }
    var color: Color { switch self { case .spotless, .clean: Style.good; case .fair: Style.slow; case .risky, .bad: Style.bad } }
}

private extension ExitReport {
    var land: String? { country.map { Locale.current.localizedString(forRegionCode: $0) ?? $0 } }
    var place: String? { let parts = [land, city].compactMap { $0 }; return parts.isEmpty ? nil : parts.joined(separator: " · ") }
    var network: String? { let parts = [asn.map { "AS\($0)" }, owner].compactMap { $0 }; return parts.isEmpty ? nil : parts.joined(separator: " ") }
}

private extension ExitWay {
    var title: String { node == "DIRECT" ? L("直連") : groups.isEmpty ? node : groups.joined(separator: "、") }
}

/// How clean an address is: the fuller the ring, the cleaner.
private struct CleanRing: View {
    let report: ExitReport?
    var side: CGFloat = 34
    var body: some View {
        let color = report?.grade?.color ?? Style.faint, line = side / 11
        ZStack {
            Circle().stroke(Color(.tertiarySystemFill), lineWidth: line)
            if let score = report?.score { Circle().trim(from: 0, to: max(0.01, Double(score) / 100)).stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(-90)) }
            Text(report?.score.map(String.init) ?? "—").font(.system(size: side * 0.36, weight: .semibold).monospacedDigit()).foregroundStyle(report?.score == nil ? Style.faint : Style.text)
        }
        .padding(line / 2).frame(width: side, height: side)
        .accessibilityElement(children: .ignore).accessibilityLabel(report?.score.map { "\(L("純淨度")) \($0)" } ?? "")
    }
}

/// The addresses that sites see: one line for every node the rules lead to now.
struct ExitWidget: View {
    @Environment(Store.self) private var store
    @Environment(\.isShown) private var shown
    @State private var opened = UserDefaults.standard.bool(forKey: "exits")
    let size: HomeWidget.Size

    private struct Ask: Equatable { var nodes: [String]; var on: Bool }

    var body: some View {
        let all = store.exitWays, ways = Array(all.prefix(size == .small ? 1 : size == .medium ? 3 : 6))
        Button { opened = true } label: {
            Group {
                if ways.isEmpty { empty } else if size == .small { single(ways[0]) } else {
                    VStack(spacing: 0) {
                        if size == .large {
                            HStack { Text(L("出口")).font(.headline).foregroundStyle(Style.text); Spacer(); Text(ways.count < all.count ? "\(ways.count)/\(all.count)" : "\(all.count)").font(.footnote.monospacedDigit()).foregroundStyle(Style.quiet) }.padding(.bottom, 6)
                        }
                        ForEach(ways) { row($0).frame(maxHeight: size == .large ? 52 : .infinity) }
                        if size == .large { Spacer(minLength: 0) }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).contentShape(.rect)
        }
        .buttonStyle(.plain).disabled(ways.isEmpty)
        .task(id: Ask(nodes: ways.map(\.node), on: shown && store.isOnline)) { if shown { store.lookAtExits(ways.map(\.node)) } }
        .sheet(isPresented: $opened) { ExitSheet().presentationBackground(Style.page) }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: "globe.asia.australia.fill").font(.title2).foregroundStyle(Style.faint)
            Spacer(minLength: 0)
            Text(L("出口與純淨度")).font(.headline).foregroundStyle(Style.text).lineLimit(1).minimumScaleFactor(0.8)
            Text(L("連接後會在這裡顯示。")).font(.footnote).foregroundStyle(Style.quiet)
        }
    }

    private func single(_ way: ExitWay) -> some View {
        let report = store.exits[way.node]
        return VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .top) { CleanRing(report: report, side: 46); Spacer(); if let report { Pill(text: report.kind.title, color: report.kind.color) } }
            Spacer(minLength: 0)
            Text(report?.land ?? (report == nil ? store.exitState(way.node) : L("未知"))).font(.headline).foregroundStyle(Style.text).lineLimit(1).minimumScaleFactor(0.8)
            Text(report?.ip ?? "—").font(.footnote.monospacedDigit()).foregroundStyle(Style.text).lineLimit(1).minimumScaleFactor(0.7).truncationMode(.middle)
            Text(report?.owner ?? way.title).font(.caption).foregroundStyle(Style.quiet).lineLimit(1)
        }
    }

    private func row(_ way: ExitWay) -> some View {
        let report = store.exits[way.node], kind = report?.kind ?? .unknown
        return HStack(spacing: 10) {
            Image(systemName: kind.symbol).font(.footnote.weight(.medium)).foregroundStyle(kind.color).frame(width: 32, height: 32).background(kind.color.opacity(0.12), in: .circle)
            VStack(alignment: .leading, spacing: 1) {
                Text(way.title).font(.subheadline.weight(.medium)).foregroundStyle(Style.text).lineLimit(1)
                Text(report.map { [$0.land, $0.ip].compactMap { $0 }.joined(separator: " · ") } ?? store.exitState(way.node)).font(.caption.monospacedDigit()).foregroundStyle(Style.quiet).lineLimit(1).minimumScaleFactor(0.8).truncationMode(.middle)
            }
            Spacer(minLength: 0)
            if let report { Text(report.kind.title).font(.caption.weight(.medium)).foregroundStyle(report.kind.color).lineLimit(1).fixedSize() }
            CleanRing(report: report)
        }
        .accessibilityElement(children: .combine)
    }
}

extension Store {
    /// Why there is no report yet.
    fileprivate func exitState(_ node: String) -> String { lookingAt.contains(node) || lookedAt[node] == nil ? L("正在查詢") : L("查不到") }
}

/// Every way out with all that is known about it.
private struct ExitSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let ways = store.exitWays
        NavigationStack {
            List {
                ForEach(ways) { way in
                    Section(way.title) { details(way) }
                }
                Section {} footer: { Text(L("只列出規則現在會用到的出口。資料來自 ip.net.coffee，由各個節點自己查詢，只供參考。純淨度滿分 100，越高越好。")) }
            }
            .surface()
            .overlay { if ways.isEmpty { Text(L("連接後會在這裡顯示。")).foregroundStyle(Style.quiet) } }
            .navigationTitle(L("出口與純淨度")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("重新查詢")) { store.lookAtExits(ways.map(\.node), again: true) }.disabled(ways.isEmpty || !store.lookingAt.isEmpty) }
                ToolbarItem(placement: .confirmationAction) { Button(L("完成")) { dismiss() } }
            }
            .task(id: ways.map(\.node)) { store.lookAtExits(ways.map(\.node)) }
        }
    }

    @ViewBuilder private func details(_ way: ExitWay) -> some View {
        let report = store.exits[way.node]
        HStack(spacing: 12) {
            CleanRing(report: report, side: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(report?.ip ?? store.exitState(way.node)).font(.body.weight(.medium).monospacedDigit()).foregroundStyle(Style.text).lineLimit(1).minimumScaleFactor(0.6).textSelection(.enabled)
                if let report { Text(report.grade?.title ?? L("查不到純淨度")).font(.footnote).foregroundStyle(report.grade?.color ?? Style.quiet) }
            }
            Spacer(minLength: 0)
            if store.lookingAt.contains(way.node) { ProgressView().controlSize(.small) } else if let report { Pill(text: report.kind.title, color: report.kind.color) }
        }
        if way.node != "DIRECT" { LabeledContent(L("節點"), value: way.node) }
        if let place = report?.place { LabeledContent(L("位置"), value: place) }
        if let network = report?.network { LabeledContent(L("網絡營運商"), value: network) }
        if let marks = report?.marks, !marks.isEmpty { LabeledContent(L("被標記為"), value: marks.joined(separator: "、")) }
    }
}
