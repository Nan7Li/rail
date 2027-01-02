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
                    let switches = stops.map(\.isSwitch)
                    if still { RailTrack(switches: switches, off: motion == .off, failed: failed, swing: 0) } else {
                        // Another choice moves the points: the branch lights up and falls back. Two finished pictures are faded, so that no frame draws the rails again.
                        KeyframeAnimator(initialValue: 0.0, trigger: stops) { swing in
                            ZStack {
                                RailTrack(switches: switches, off: motion == .off, failed: failed, swing: 0).equatable().opacity(1 - swing)
                                RailTrack(switches: switches, off: motion == .off, failed: failed, swing: 1).equatable().opacity(swing)
                            }
                        } keyframes: { _ in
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
private struct RailTrack: View, Equatable {
    let switches: [Bool]
    let off: Bool
    let failed: Int?
    let swing: Double

    var body: some View {
        Canvas { context, size in
            guard switches.count > 1 else { return }
            let part = size.width / CGFloat(switches.count), y: CGFloat = 20, gauge: CGFloat = 2.5
            func x(_ index: Int) -> CGFloat { part * (CGFloat(index) + 0.5) }
            let rail = off ? Style.faint : Style.fill, tie = Style.quiet.opacity(off ? 0.22 : 0.32)

            // Two rails that leave the line behind a station and fade out: the other ways a group could send traffic.
            for (index, isSwitch) in switches.enumerated() where isSwitch && index < switches.count - 1 {
                let start = CGPoint(x: x(index) + 9, y: y), reach = min(part * 0.62, 54), drop: CGFloat = 13
                func bend(_ shift: CGFloat) -> Path {
                    Path { $0.move(to: CGPoint(x: start.x, y: start.y + shift)); $0.addCurve(to: CGPoint(x: start.x + reach, y: y + drop + shift), control1: CGPoint(x: start.x + reach * 0.45, y: y + shift), control2: CGPoint(x: start.x + reach * 0.55, y: y + drop + shift)) }
                }
                let color = off ? Style.faint : Style.fill.opacity(0.45 + 0.55 * swing)
                let fade = GraphicsContext.Shading.linearGradient(Gradient(colors: [color, color.opacity(swing * 0.8)]), startPoint: start, endPoint: CGPoint(x: start.x + reach, y: y))
                for shift in [-gauge, gauge] { context.stroke(bend(shift), with: fade, style: StrokeStyle(lineWidth: 1.25, lineCap: .round)) }
            }
            var ties = Path()
            for at in stride(from: x(0) + 4, to: x(switches.count - 1), by: 6) { ties.move(to: CGPoint(x: at, y: y - 5)); ties.addLine(to: CGPoint(x: at, y: y + 5)) }
            context.stroke(ties, with: .color(tie), lineWidth: 1.5)
            for index in 0..<switches.count - 1 {
                let color = switches[index] ? rail.opacity(1 - 0.55 * swing) : rail
                for shift in [-gauge, gauge] {
                    context.stroke(Path { $0.move(to: CGPoint(x: x(index), y: y + shift)); $0.addLine(to: CGPoint(x: x(index + 1), y: y + shift)) }, with: .color(color), lineWidth: 1.5)
                }
            }
            for index in switches.indices {
                let end = index == 0 || index == switches.count - 1, radius: CGFloat = end ? 5 : 6.5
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
        .id(Paint.shared.accent)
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
            // Only for the train: `withAnimation` would also carry away whatever else moves at that moment, for ever.
            .animation((returns ? Animation.easeInOut(duration: 0.9) : .linear(duration: 2.8)).repeatForever(autoreverses: returns), value: there)
            .onAppear { there = true }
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

struct YardLine: Equatable, Identifiable { var group: String; var node: String; var motion: RailRoute.Motion; var failed: Bool; var id: String { group } }

/// One line that splits at points: every branch is a group, and its station the node in use.
/// A train only runs on a branch that carries something, or that is being tested.
struct RailYard<Side: View>: View {
    let lines: [YardLine]
    let off: Bool
    /// Why there are no lines. Grey rails without names stand in for them.
    let empty: String
    @ViewBuilder let state: (String) -> Side

    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.isShown) private var shown

    var body: some View {
        GeometryReader { box in
            let track = Yard(size: box.size, count: lines.isEmpty ? off ? 3 : 1 : lines.count)
            ZStack(alignment: .topLeading) {
                YardTrack(track: track, lines: lines, off: off)
                if shown, !still {
                    ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                        if line.motion == .moving || line.motion == .testing {
                            YardTrain(points: track.points(index), returns: line.motion == .testing, wait: Double(index) * 0.52).id("\(line.motion) \(index) \(lines.count)").transition(.opacity)
                        }
                    }
                }
                Text("iPhone").font(.caption).foregroundStyle(Style.quiet).fixedSize().position(x: track.start.x + 12, y: track.start.y + 19)
                if lines.isEmpty {
                    Text(empty).font(.footnote).foregroundStyle(Style.quiet).frame(width: max(0, box.size.width - track.end - 14), height: box.size.height, alignment: .leading).offset(x: track.end + 14)
                }
                ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(line.group).font(.subheadline.weight(.medium)).foregroundStyle(Style.text).lineLimit(1)
                            Text(line.node).font(.footnote).foregroundStyle(line.failed ? Style.bad : Style.quiet).lineLimit(1).truncationMode(.middle).contentTransition(.opacity)
                        }
                        Spacer(minLength: 0)
                        // A steady width, so that the names are not cut anew with every delay.
                        state(line.group).frame(minWidth: 68, alignment: .trailing)
                    }
                    .frame(width: max(0, box.size.width - track.end - 14), height: track.row, alignment: .leading)
                    .offset(x: track.end + 14, y: track.row * CGFloat(index))
                    .accessibilityElement(children: .combine)
                }
            }
            .animation(.smooth(duration: 0.3), value: lines)
        }
    }
}

/// Where the rails lie.
private struct Yard: Equatable {
    let size: CGSize
    let count: Int
    var row: CGFloat { size.height / CGFloat(count) }
    var start: CGPoint { CGPoint(x: 7, y: size.height / 2) }
    var points: CGFloat { 34 }
    var end: CGFloat { min(122, size.width * 0.36) }
    func y(_ index: Int) -> CGFloat { row * (CGFloat(index) + 0.5) }
    /// The branch behind the points, without the common line.
    func branch(_ index: Int) -> Path {
        let bend = end - 18, middle = (points + bend) / 2
        return Path { path in
            path.move(to: CGPoint(x: points, y: start.y))
            path.addCurve(to: CGPoint(x: bend, y: y(index)), control1: CGPoint(x: middle, y: start.y), control2: CGPoint(x: middle, y: y(index)))
            path.addLine(to: CGPoint(x: end, y: y(index)))
        }
    }
    /// The whole way of a train in small steps.
    func points(_ index: Int) -> [CGPoint] {
        let path = branch(index)
        return [start] + (0...28).compactMap { path.trimmedPath(from: 0, to: max(0.001, CGFloat($0) / 28)).currentPoint }
    }
}

private struct YardTrack: View {
    let track: Yard
    let lines: [YardLine]
    let off: Bool
    var body: some View {
        Canvas { context, _ in
            let trunk = Path { $0.move(to: track.start); $0.addLine(to: CGPoint(x: track.points, y: track.start.y)) }
            func rails(_ path: Path, _ color: Color) {
                context.stroke(path, with: .color(Style.quiet.opacity(off ? 0.2 : 0.28)), style: StrokeStyle(lineWidth: 10, dash: [1.5, 4.5]))
                context.stroke(path, with: .color(color), lineWidth: 6)
                context.stroke(path, with: .color(Style.card), lineWidth: 3.2)
            }
            // Quiet branches first, so that the busy ones lie on top where they meet.
            for index in lines.indices.sorted(by: { busy($0) ? false : busy($1) }) { rails(track.branch(index), lines[index].failed ? Style.bad.opacity(0.6) : busy(index) ? Style.fill : Style.fill.opacity(0.4)) }
            if lines.isEmpty { for index in 0..<track.count { rails(track.branch(index), Style.faint) } }
            rails(trunk, off || lines.isEmpty ? Style.faint : Style.fill)
            station(context, track.start, off ? Style.faint : Style.fill, false)
            if lines.isEmpty { for index in 0..<track.count { station(context, CGPoint(x: track.end, y: track.y(index)), Style.faint, false) } }
            for index in lines.indices { station(context, CGPoint(x: track.end, y: track.y(index)), lines[index].failed ? Style.bad : Style.fill, lines[index].failed) }
        }
        .id(Paint.shared.accent)
        .accessibilityHidden(true)
    }
    private func busy(_ index: Int) -> Bool { lines[index].motion == .moving || lines[index].motion == .testing }
    private func station(_ context: GraphicsContext, _ at: CGPoint, _ color: Color, _ failed: Bool) {
        let circle = Path(ellipseIn: CGRect(x: at.x - 6, y: at.y - 6, width: 12, height: 12))
        context.fill(circle, with: .color(Style.card)); context.stroke(circle, with: .color(color), lineWidth: 2.5)
        guard failed else { return }
        context.stroke(Path { $0.move(to: CGPoint(x: at.x - 2.2, y: at.y - 2.2)); $0.addLine(to: CGPoint(x: at.x + 2.2, y: at.y + 2.2)); $0.move(to: CGPoint(x: at.x + 2.2, y: at.y - 2.2)); $0.addLine(to: CGPoint(x: at.x - 2.2, y: at.y + 2.2)) }, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
    }
}

private struct YardTrain: View {
    let points: [CGPoint]
    let returns: Bool
    /// Trains leave one after another, so that they do not lie on each other on the common line.
    let wait: Double
    @State private var there = false
    @State private var left = false
    var body: some View {
        TrainShape().fill(Style.text, style: FillStyle(eoFill: true)).frame(width: 20, height: 8)
            .modifier(Along(points: points, share: there ? 1 : 0))
            .animation((returns ? Animation.easeInOut(duration: 1) : .linear(duration: 2.6)).repeatForever(autoreverses: returns), value: there)
            .opacity(left ? 1 : 0)
            .task {
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled else { return }
                left = true
                there = true
            }
            .accessibilityHidden(true)
    }
}

/// Carries a small view along a line, turned the way the line goes.
private struct Along: GeometryEffect {
    let points: [CGPoint]
    var share: Double
    var animatableData: Double { get { share } set { share = newValue } }
    func effectValue(size: CGSize) -> ProjectionTransform {
        guard points.count > 1 else { return ProjectionTransform() }
        let at = min(max(share, 0), 1) * Double(points.count - 1), index = min(Int(at), points.count - 2), part = at - Double(index)
        let a = points[index], b = points[index + 1]
        return ProjectionTransform(CGAffineTransform(translationX: a.x + (b.x - a.x) * part, y: a.y + (b.y - a.y) * part).rotated(by: atan2(b.y - a.y, b.x - a.x)).translatedBy(x: -size.width / 2, y: -size.height / 2))
    }
}
