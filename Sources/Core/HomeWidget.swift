import Foundation

/// One widget of the home page. The user picks, sizes and orders them.
struct HomeWidget: Codable, Equatable, Identifiable, Sendable {
    /// A small one is half a row wide, a large one two rows high.
    enum Size: String, Codable, CaseIterable, Sendable { case small, medium, large }
    enum Kind: String, Codable, CaseIterable, Sendable {
        case power, route, speed, delay, requests, core, exit, usage, dns, nodes, group, mode, tailscale, profile, tools
        var sizes: [Size] {
            switch self {
            case .power, .delay, .core, .usage, .dns, .mode, .tailscale, .profile: [.small, .medium]
            case .tools: [.medium]
            case .speed, .group, .requests, .exit: [.small, .medium, .large]
            case .route, .nodes: [.medium, .large]
            }
        }
    }
    var id = UUID()
    var kind: Kind
    var size: Size
    /// Which group it shows; nil is the one that catches everything else.
    var group: String?
    /// Which nodes it watches.
    var nodes: [String]?

    static var standard: [HomeWidget] {
        [.init(kind: .power, size: .medium), .init(kind: .route, size: .large), .init(kind: .exit, size: .medium), .init(kind: .speed, size: .medium), .init(kind: .delay, size: .small),
         .init(kind: .requests, size: .small), .init(kind: .usage, size: .medium), .init(kind: .core, size: .small), .init(kind: .dns, size: .small)]
    }

    struct Place: Equatable { var row: Int; var column: Int }
    /// Fills half rows with the next small widget, so that only the last one can leave a gap.
    static func places(_ sizes: [Size]) -> (places: [Place], rows: Int) {
        var places: [Place] = [], rows = 0, half: Int?
        for size in sizes {
            switch size {
            case .small:
                if let row = half { places.append(.init(row: row, column: 1)); half = nil } else { places.append(.init(row: rows, column: 0)); half = rows; rows += 1 }
            case .medium: places.append(.init(row: rows, column: 0)); rows += 1
            case .large: places.append(.init(row: rows, column: 0)); rows += 2
            }
        }
        return (places, rows)
    }
}
