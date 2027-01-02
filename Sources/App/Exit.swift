import Foundation

/// How one way out looks from the internet.
struct Exit: Sendable {
    var v4: String?
    var v6: String?
    var place: String?
    var owner: String?
    var edge: String?

    static func look(_ api: any Controlling, _ node: String) async -> Exit {
        async let v4 = try? api.fetch("https://api.ipify.org", via: node)
        async let v6 = try? api.fetch("https://api6.ipify.org", via: node)
        async let info = try? api.fetch("https://ipinfo.io/json", via: node)
        async let trace = try? api.fetch("https://www.cloudflare.com/cdn-cgi/trace", via: node)
        struct Info: Decodable { var ip: String?; var city: String?; var country: String?; var org: String? }
        let found = await info.flatMap { try? JSONDecoder().decode(Info.self, from: Data($0.body.utf8)) }
        let edge = await trace?.body.split(separator: "\n").first { $0.hasPrefix("colo=") }.map { String($0.dropFirst(5)) }
        func address(_ reply: Fetched?) -> String? { reply.flatMap { $0.status == 200 && $0.body.count < 46 ? $0.body : nil } }
        let place = [found?.country.flatMap { Locale.current.localizedString(forRegionCode: $0) }, found?.city].compactMap { $0 }.joined(separator: " · ")
        return Exit(v4: address(await v4) ?? found?.ip, v6: address(await v6), place: place.isEmpty ? nil : place, owner: found?.org, edge: edge)
    }
}
