import Foundation

/// One widget of the home page. The user picks, sizes and orders them.
struct HomeWidget: Codable, Equatable, Identifiable, Sendable {
    /// A small one is half a row wide, a large one two rows high.
    enum Size: String, Codable, CaseIterable, Sendable { case small, medium, large }
    enum Kind: String, Codable, CaseIterable, Sendable {
        case power, route, speed, mode, group, delay, requests, tailscale, profile, memory, tools
        var sizes: [Size] {
            switch self {
            case .power, .mode, .tailscale, .profile: [.small, .medium]
            case .route, .tools: [.medium]
            case .speed, .group, .requests: [.small, .medium, .large]
            case .delay, .memory: [.small]
            }
        }
    }
    var id = UUID()
    var kind: Kind
    var size: Size
    /// Which group it shows; nil is the one that catches everything else.
    var group: String?

    static var standard: [HomeWidget] {
        [.init(kind: .power, size: .medium), .init(kind: .route, size: .medium), .init(kind: .speed, size: .small), .init(kind: .group, size: .small),
         .init(kind: .mode, size: .medium), .init(kind: .delay, size: .small), .init(kind: .requests, size: .small), .init(kind: .tools, size: .medium)]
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
