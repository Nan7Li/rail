import SwiftUI

/// The way traffic takes, drawn as a railway: nodes are stations, and a group is a switch between lines.
/// The train only runs while something real happens.
struct RailRoute: View {
    struct Stop: Equatable { var name: String; var isSwitch = false }
    enum Motion: Equatable { case off, idle, moving, testing }
    let stops: [Stop]
    var motion = Motion.idle
    /// The station that is known not to answer.
    var failed: Int?

    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.isShown) private var shown
    private let height: CGFloat = 38

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { box in
                let first = center(0, box.size.width), last = center(stops.count - 1, box.size.width)
                ZStack(alignment: .topLeading) {
                    if still { RailTrack(stops: stops, off: motion == .off, failed: failed, swing: 0) } else {
                        // Another choice moves the points: the branch lights up and falls back.
                        KeyframeAnimator(initialValue: 0.0, trigger: stops) { swing in RailTrack(stops: stops, off: motion == .off, failed: failed, swing: swing) } keyframes: { _ in
                            KeyframeTrack { CubicKeyframe(1.0, duration: 0.22); CubicKeyframe(1.0, duration: 0.12); CubicKeyframe(0.0, duration: 0.4) }
                        }
                    }
                    if shown, !still, motion == .moving || motion == .testing {
                        // A test goes there and back, like the packet it times.
                        Train(from: first, to: last, returns: motion == .testing).id("\(motion) \(Int(last)) \(stops.count)").transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.3), value: motion)
            }
            .frame(height: height)
            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(stops.enumerated()), id: \.offset) { index, stop in
                    let end = index == 0 || index == stops.count - 1
                    Text(stop.name).font(.caption.weight(end ? .regular : .medium)).foregroundStyle(failed == index ? Style.bad : end || motion == .off ? Style.quiet : Style.text)
                        .lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.85).truncationMode(.middle)
                        .padding(.horizontal, 3).frame(maxWidth: .infinity).contentTransition(.opacity)
                }
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(stops.map(\.name).joined(separator: " → ") + (failed.map { L("，\(stops[$0].name) 連不上") } ?? ""))
    }
    private func center(_ index: Int, _ width: CGFloat) -> CGFloat { width * (CGFloat(index) + 0.5) / CGFloat(max(1, stops.count)) }
}

/// Rails, sleepers, stations and points.
private struct RailTrack: View {
    let stops: [RailRoute.Stop]
    let off: Bool
    let failed: Int?
    let swing: Double

    var body: some View {
        Canvas { context, size in
            guard stops.count > 1 else { return }
            let part = size.width / CGFloat(stops.count), y: CGFloat = 20, gauge: CGFloat = 2.5
            func x(_ index: Int) -> CGFloat { part * (CGFloat(index) + 0.5) }
            let rail = off ? Style.faint : Style.fill, tie = Style.quiet.opacity(off ? 0.22 : 0.32)

            // Two rails that leave the line behind a station and fade out: the other ways a group could send traffic.
            for (index, stop) in stops.enumerated() where stop.isSwitch && index < stops.count - 1 {
                let start = CGPoint(x: x(index) + 9, y: y), reach = min(part * 0.62, 54), drop: CGFloat = 13
                func bend(_ shift: CGFloat) -> Path {
                    Path { $0.move(to: CGPoint(x: start.x, y: start.y + shift)); $0.addCurve(to: CGPoint(x: start.x + reach, y: y + drop + shift), control1: CGPoint(x: start.x + reach * 0.45, y: y + shift), control2: CGPoint(x: start.x + reach * 0.55, y: y + drop + shift)) }
                }
                let color = off ? Style.faint : Style.fill.opacity(0.45 + 0.55 * swing)
                let fade = GraphicsContext.Shading.linearGradient(Gradient(colors: [color, color.opacity(swing * 0.8)]), startPoint: start, endPoint: CGPoint(x: start.x + reach, y: y))
                for shift in [-gauge, gauge] { context.stroke(bend(shift), with: fade, style: StrokeStyle(lineWidth: 1.25, lineCap: .round)) }
            }
            var ties = Path()
            for at in stride(from: x(0) + 4, to: x(stops.count - 1), by: 6) { ties.move(to: CGPoint(x: at, y: y - 5)); ties.addLine(to: CGPoint(x: at, y: y + 5)) }
            context.stroke(ties, with: .color(tie), lineWidth: 1.5)
            for index in 0..<stops.count - 1 {
                let color = stops[index].isSwitch ? rail.opacity(1 - 0.55 * swing) : rail
                for shift in [-gauge, gauge] {
                    context.stroke(Path { $0.move(to: CGPoint(x: x(index), y: y + shift)); $0.addLine(to: CGPoint(x: x(index + 1), y: y + shift)) }, with: .color(color), lineWidth: 1.5)
                }
            }
            for index in stops.indices {
                let end = index == 0 || index == stops.count - 1, radius: CGFloat = end ? 5 : 6.5
                let circle = Path(ellipseIn: CGRect(x: x(index) - radius, y: y - radius, width: radius * 2, height: radius * 2))
                let color = failed == index ? Style.bad : rail
                context.fill(circle, with: .color(Style.card))
                if end { context.fill(circle, with: .color(color)) } else { context.stroke(circle, with: .color(color), lineWidth: 2.5) }
                if failed == index {
                    let arm: CGFloat = 2.3
                    context.stroke(Path { $0.move(to: CGPoint(x: x(index) - arm, y: y - arm)); $0.addLine(to: CGPoint(x: x(index) + arm, y: y + arm)); $0.move(to: CGPoint(x: x(index) + arm, y: y - arm)); $0.addLine(to: CGPoint(x: x(index) - arm, y: y + arm)) },
                                   with: .color(color), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                }
            }
        }
    }
}

/// Moved by the system's own animation, so the app does nothing for each frame.
private struct Train: View {
    let from: CGFloat
    let to: CGFloat
    let returns: Bool
    @State private var there = false
    private let width: CGFloat = 24
    var body: some View {
        TrainShape().fill(Style.text, style: FillStyle(eoFill: true)).frame(width: width, height: 9)
            .offset(x: (there ? to : from) - width / 2, y: 6)
            .onAppear { withAnimation((returns ? Animation.easeInOut(duration: 0.9) : .linear(duration: 2.8)).repeatForever(autoreverses: returns)) { there = true } }
            .accessibilityHidden(true)
    }
}

private struct TrainShape: Shape {
    func path(in box: CGRect) -> Path {
        let w = box.width, h = box.height
        var path = Path()
        path.move(to: CGPoint(x: 2, y: 0)); path.addLine(to: CGPoint(x: w * 0.68, y: 0))
        path.addQuadCurve(to: CGPoint(x: w, y: h * 0.8), control: CGPoint(x: w * 0.92, y: 0))
        path.addQuadCurve(to: CGPoint(x: w - 2, y: h), control: CGPoint(x: w, y: h))
        path.addLine(to: CGPoint(x: 2, y: h)); path.addQuadCurve(to: CGPoint(x: 0, y: h - 2), control: CGPoint(x: 0, y: h))
        path.addLine(to: CGPoint(x: 0, y: 2)); path.addQuadCurve(to: CGPoint(x: 2, y: 0), control: .zero)
        for at in [0.12, 0.36, 0.6] { path.addRoundedRect(in: CGRect(x: w * at, y: h * 0.25, width: w * 0.15, height: h * 0.3), cornerSize: CGSize(width: 1, height: 1)) }
        return path
    }
}

/// The route of one group with what is known about it now.
struct GroupRoute: View {
    @Environment(Store.self) private var store
    let group: String?

    var body: some View {
        let names = group.map { store.snapshot.route(from: $0) } ?? [], leaf = names.last
        let stops = [RailRoute.Stop(name: "iPhone")] + names.map { .init(name: $0, isSwitch: store.snapshot.nodes[$0]?.isGroup == true) } + [.init(name: L("網站"))]
        let busy = leaf.map { store.testing.contains($0) } ?? false
        let moves = group.map { store.moving.contains($0) } ?? false
        let dead = !busy && leaf.map { store.delay(of: $0).tier == .failed && store.snapshot.nodes[$0]?.isBuiltIn == false } ?? false
        RailRoute(stops: stops, motion: !store.isOnline ? .off : busy ? .testing : moves ? .moving : .idle, failed: store.isOnline && dead ? names.count : nil)
    }
}
