import CoreImage
import CoreImage.CIFilterBuiltins
import XCTest
@testable import RailCore

final class CoreTests: XCTestCase {
    func testServerIsDifferentEveryTime() {
        let (a, b) = (Server.random(), Server.random())
        XCTAssertNotEqual(a.secret, b.secret); XCTAssertGreaterThan(a.secret.count, 24)
        XCTAssertEqual(Server(port: 1234, secret: "").url?.absoluteString, "http://127.0.0.1:1234")
    }

    func testScannedCodes() throws {
        func web(_ name: String) -> ScannedCode { .subscription(name: name, url: "https://s.test/a?b=1") }
        let base = Data("https://s.test/a?b=1".utf8).base64EncodedString()
        XCTAssertEqual(ScannedCode(" https://s.test/a?b=1\n"), web(""))
        XCTAssertEqual(ScannedCode("clash://install-config?url=https%3A%2F%2Fs.test%2Fa%3Fb%3D1&name=Me"), web("Me"))
        XCTAssertEqual(ScannedCode("sing-box://import-remote-profile?url=https%3A%2F%2Fs.test%2Fa%3Fb%3D1#Me"), web("Me"))
        XCTAssertEqual(ScannedCode("sub://\(base)#Me"), web("Me")); XCTAssertEqual(ScannedCode("shadowrocket://add/sub://\(base)#Me"), web("Me"))
        let node = "vless://id@h.test:443?encryption=none#A"
        XCTAssertEqual(ScannedCode(node), .nodes(node)); XCTAssertEqual(ScannedCode("[Interface]\nPrivateKey = a"), .nodes("[Interface]\nPrivateKey = a"))
        let coded = Data(node.utf8).base64EncodedString(); XCTAssertEqual(ScannedCode(coded), .nodes(coded))
        for other in ["", "hello", "WIFI:S:home;;", "weixin://a", "otpauth://totp/x?secret=1", "clash://install-config?url=file%3A%2F%2Fa"] { XCTAssertNil(ScannedCode(other), other) }
        XCTAssertEqual(ScannedCode.first(of: ["hello", node, "trojan://p@h.test:1"]), .nodes(node + "\ntrojan://p@h.test:1"))
        XCTAssertEqual(ScannedCode.first(of: [node, "https://s.test/a?b=1"]), web(""))
    }

    func testPicturesWithCodes() throws {
        let context = CIContext()
        // The second is as long as a node with a post-quantum key.
        for text in ["trojan://p@h.test:443#A", "vless://id@h.test:443?encryption=" + String(repeating: "aZ3_", count: 450)] {
            let filter = CIFilter.qrCodeGenerator(); filter.message = Data(text.utf8); filter.correctionLevel = "L"
            let code = try XCTUnwrap(filter.outputImage).transformed(by: .init(scaleX: 8, y: 8)), page = code.extent.insetBy(dx: -80, dy: -80)
            let light = code.composited(over: CIImage(color: .white).cropped(to: page))
            for image in [light, light.applyingFilter("CIColorInvert")] {
                let png = try XCTUnwrap(context.pngRepresentation(of: image, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!))
                XCTAssertEqual(ScannedCode.texts(in: png), [text])
            }
        }
        XCTAssertEqual(ScannedCode.texts(in: Data("no picture".utf8)), [])
    }

    func testOwnColoursCanBeRead() {
        XCTAssertEqual(Tone("#4a7fd6")?.text, "#4a7fd6"); XCTAssertNil(Tone("ink")); XCTAssertNil(Tone("#12345")); XCTAssertEqual(Tone(1, 0, 0).hex, 0xff0000)
        XCTAssertEqual(Tone(0).contrast(Tone(0xffffff)), 21, accuracy: 0.01)
        for hex: UInt32 in [0xffee00, 0xffffff, 0, 0x808080, 0x0000ff] { for ground: UInt32 in [0xffffff, 0x1c1c1e] { XCTAssertGreaterThanOrEqual(Tone(hex).readable(on: Tone(ground)).contrast(Tone(ground)), 4.5) } }
        XCTAssertEqual(Tone(0x17171a).readable(on: Tone(0xffffff)).hex, 0x17171a)
    }

    func testVLESSEncryption() throws {
        let x = String(repeating: "A", count: 43), pq = String(repeating: "B", count: 1579 - 1) + "A"
        let whole = "mlkem768x25519plus.xorpub.1rtt.100-111-1111.75-0-111.\(x).\(pq)"
        let own = try XCTUnwrap(VLESSEncryption(" " + whole + "\n"))
        XCTAssertEqual([own.look, own.trip, own.padding, own.keys], ["xorpub", "1rtt", "100-111-1111.75-0-111", x + "." + pq])
        XCTAssertEqual(own.text, whole); XCTAssertNil(own.problem)
        XCTAssertNil(VLESSEncryption(x)); XCTAssertNil(VLESSEncryption("none"))
        var new = VLESSEncryption(); XCTAssertEqual(new.problem, .noKey)
        new.keys = String(x.dropLast(3)); XCTAssertEqual(new.problem, .wrongKey)
        new.keys = x; XCTAssertEqual(new.text, "mlkem768x25519plus.native.0rtt." + x)
        XCTAssertEqual(VLESSEncryption("mlkem768x25519plus.native.600s." + x)?.problem, .server)
        XCTAssertEqual(VLESSEncryption("mlkem768x25519plus.native.0rtt." + String(repeating: "A", count: 86))?.problem, .server)
    }

    func testDelayTiersMatchRail() {
        XCTAssertEqual([0, 1, 199, 200, 799, 800].map { Delay(milliseconds: $0).tier }, [.failed, .low, .low, .slow, .slow, .high])
        XCTAssertEqual(Delay.untested.tier, .untested)
    }

    func testNumbers() {
        XCTAssertEqual(bytes(0).text, "0 B")
        XCTAssertEqual(bytes(1023).text, "1.0 KB")
        XCTAssertEqual(bytes(1_288_490_188).text, "1.2 GB")
        XCTAssertEqual(rate(2_516_582).text, "2.4 MB/s")
    }

    func testChartScaleCoversThePeak() {
        for peak in [0, 1, 1500, 999_999, 23_488_102, 5_000_000_000] {
            let scale = ChartScale(peak: peak)
            XCTAssertGreaterThanOrEqual(scale.top * scale.divisor, Double(peak))
            XCTAssertEqual(scale.labels.count, 5)
            XCTAssertEqual(scale.labels[0], "0")
        }
    }

    func testCurveStaysFlatAtPeaks() {
        XCTAssertEqual(slopes([0, 5, 0]), [0, 0, 0])
        XCTAssertEqual(slopes([0, 1, 2])[1], 1)
        XCTAssertEqual(slopes([3]), [0])
    }

    func testDates() {
        XCTAssertNotNil(parseDate("2027-01-02T00:42:14.5956707+08:00"))
        XCTAssertNil(parseDate("1970-01-01T08:00:00+08:00"))
        XCTAssertNil(parseDate("0001-01-01T00:00:00Z"))
    }

    func testRouteStopsAtALoop() {
        let snapshot = ProxySnapshot(proxies: ["A": Proxy(name: "A", type: "Selector", now: "B", all: ["B"]), "B": Proxy(name: "B", type: "Selector", now: "A", all: ["A"])], providers: [])
        XCTAssertEqual(snapshot.route(from: "A"), ["A", "B"])
    }

    func testProviderNodesAndOrder() throws {
        let proxies = [
            "GLOBAL": Proxy(name: "GLOBAL", type: "Selector", hidden: true, all: ["DIRECT", "REJECT", "Own", "Z", "B", "Hidden", "Own"]), "DIRECT": Proxy(name: "DIRECT", type: "Direct"), "REJECT": Proxy(name: "REJECT", type: "Reject"), "Own": Proxy(name: "Own", type: "Vless"), "Z": Proxy(name: "Z", type: "Selector", all: ["P", "Twice"]),
            "B": Proxy(name: "B", type: "Selector", all: ["P"]), "Hidden": Proxy(name: "Hidden", type: "Selector", hidden: true, all: []),
        ]
        func provider(_ name: String, _ nodes: [String]) -> ProxyProvider { ProxyProvider(name: name, vehicleType: "HTTP", proxies: nodes.map { Proxy(name: $0, type: "Vless") }) }
        let snapshot = ProxySnapshot(proxies: proxies, providers: [provider("one", ["P", "Twice"]), provider("two", ["Twice"])])
        XCTAssertEqual(snapshot.visibleGroups(mode: .rule).map(\.name), ["Z", "B"])
        // The core marks its own GLOBAL as hidden; global mode still needs it.
        let global = try XCTUnwrap(snapshot.visibleGroups(mode: .global).first)
        XCTAssertEqual(global.name, "GLOBAL"); XCTAssertEqual(snapshot.visibleGroups(mode: .direct), [])
        XCTAssertEqual(snapshot.members(of: global, groups: false), ["Own"]); XCTAssertEqual(snapshot.members(of: global, groups: true), ["Z", "B"])
        XCTAssertEqual(snapshot.nodes["P"]?.provider, "one")
        XCTAssertNil(snapshot.nodes["Twice"])
    }

    @MainActor
    func testConnectionRatesAndClosedList() throws {
        func snapshot(_ items: [(String, Int)]) throws -> ConnectionSnapshot {
            let list = items.map { #"{"id":"\#($0.0)","metadata":{"host":"a.test","destinationPort":"443"},"upload":0,"download":\#($0.1),"start":"2027-01-02T00:42:14.5+08:00","chains":["HK","Main"],"rule":"Match","rulePayload":""}"# }
            return try JSONDecoder().decode(ConnectionSnapshot.self, from: Data(#"{"downloadTotal":9,"uploadTotal":1,"connections":[\#(list.joined(separator: ","))]}"#.utf8))
        }
        let store = Store(api: Demo())
        store.add(try snapshot([("1", 100), ("2", 5)]))
        store.add(try snapshot([("1", 350)]))
        XCTAssertEqual(store.connections.map(\.downRate), [250])
        XCTAssertEqual(store.connections[0].route, ["Main", "HK"])
        XCTAssertEqual(store.closed.map(\.id), ["2"])
        store.connectionsPaused = true
        store.add(try JSONDecoder().decode(ConnectionSnapshot.self, from: Data(#"{"downloadTotal":0,"uploadTotal":0,"connections":null}"#.utf8)))
        XCTAssertEqual(store.connections.count, 1)
        store.connectionsPaused = false
        XCTAssertEqual(store.connections.count, 0)
    }
}

final class ProfileTests: XCTestCase {
    static let engine = try! Engine(directory: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Resources/Engine").standardizedFileURL)
    static let text = "proxies: [{name: HK, type: ss, server: a.test, port: 1, cipher: aes-128-gcm, password: \"0123\"}]\nproxy-groups: [{name: Main, type: select, proxies: [HK]}]\nrules: [\"MATCH,Main\"]\n"

    @MainActor
    func testLibrary() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = Library(folder: folder, engine: Self.engine)
        try await library.add(name: "One", text: Self.text)
        do { try await library.add(name: "Bad", text: "<html>login</html>"); XCTFail("accepted") } catch {}
        XCTAssertEqual(library.profiles.map(\.name), ["One"])
        let id = library.profiles[0].id
        XCTAssertEqual(library.selected?.id, id)
        XCTAssertTrue(library.needsApply)
        library.setApplied(at: .now)
        XCTAssertFalse(library.needsApply)
        try library.change(id) { $0.pins = ["DOMAIN,a.com,DIRECT"]; $0.layer.script = "function main(c){c.x=1;return c}"; $0.layer.scriptOn = true }
        XCTAssertTrue(library.needsApply)
        let again = Library(folder: folder, engine: Self.engine)
        XCTAssertEqual(again.profiles, library.profiles)
        let result = try await again.compile(id, settings: CoreSettings(mode: .global, allowLan: true))
        let config = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(result.payload.utf8)) as? [String: Any])
        XCTAssertEqual(config["rules"] as? [String], ["DOMAIN,a.com,DIRECT", "MATCH,Main"])
        XCTAssertEqual(config["x"] as? Int, 1); XCTAssertEqual(config["mixed-port"] as? Int, CoreSettings.lanPort); XCTAssertEqual(config["mode"] as? String, "global"); XCTAssertNil(config["ipv6"])
        // The phone's own HTTP proxy needs the port without the local network, and a subscription cannot ask for it.
        let plain = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(CoreSettings().keep.utf8)) as? [String: Any])
        XCTAssertTrue(plain["rail"] is NSNull); XCTAssertEqual(plain["mixed-port"] as? Int, 0)
        var own = CoreSettings(port: 7999)
        (own.httpProxy, own.dropSTUN, own.udpFallback) = (true, true, .reject)
        let kept = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(own.keep.utf8)) as? [String: Any]), rail = try XCTUnwrap(kept["rail"] as? [String: Any])
        XCTAssertEqual(kept["mixed-port"] as? Int, 7999); XCTAssertEqual(kept["allow-lan"] as? Bool, false)
        own.lists = .init(geosite: "https://a.test/b.dat", days: 7)
        let lists = try XCTUnwrap(((JSONSerialization.jsonObject(with: Data(own.keep.utf8)) as? [String: Any])?["rail"] as? [String: Any])?["lists"] as? [String: Any])
        XCTAssertEqual(lists["hours"] as? Int, 168); XCTAssertEqual(lists["geosite"] as? String, "https://a.test/b.dat"); XCTAssertNil(lists["mmdb"])
        // Settings from before these keys existed still open.
        let old = try JSONDecoder().decode(Routes.self, from: Data(#"{"system":false,"local":false,"push":false,"cellular":false,"split":false,"hideIcon":false,"bypass":[]}"#.utf8))
        XCTAssertEqual(old, Routes()); XCTAssertEqual(old.answered, [])
        XCTAssertEqual(Routes(hijack: []).answered, ["0.0.0.0"]); XCTAssertEqual(Routes(hijack: ["8.8.8.8", "x", "1.0.0.0/8"]).answered, ["8.8.8.8"])
        XCTAssertEqual(rail["httpProxy"] as? Int, 7999); XCTAssertEqual(rail["dropSTUN"] as? Bool, true); XCTAssertEqual(rail["udpFallback"] as? String, "reject")
        // A backup brings everything back, also on a phone that has other profiles.
        try again.setSets([RuleSet(id: "x", name: "X", payload: "a.test", target: "Main")])
        let backup = try again.backup(settings: ["look": Data([1])])
        let other = Library(folder: folder.appending(path: "other"), engine: Self.engine)
        try await other.add(name: "Two", text: Self.text)
        let gone = other.profiles[0].id
        XCTAssertThrowsError(try other.restore(Data("{}".utf8)))
        XCTAssertEqual(other.profiles.map(\.name), ["Two"])
        XCTAssertEqual(try other.restore(backup), ["look": Data([1])])
        XCTAssertEqual(other.profiles, again.profiles); XCTAssertEqual(other.sets, again.sets); XCTAssertTrue(other.needsApply)
        XCTAssertEqual(try other.source(id), try again.source(id)); XCTAssertThrowsError(try other.source(gone))
        try again.remove(id)
        XCTAssertNil(again.selected)
        XCTAssertThrowsError(try again.source(id))
    }

    @MainActor
    func testNodePool() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        // A file from 0.1.0, which knew no pool, is still read.
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(#"{"profiles":[],"global":{"override":"","script":"","overrideOn":true,"scriptOn":false},"changed":0,"applied":0}"#.utf8).write(to: folder.appending(path: "library.json"))
        let library = Library(folder: folder, engine: Self.engine)
        XCTAssertTrue(library.global.overrideOn)
        try await library.add(name: "One", text: Self.text)
        try await library.addNodes("socks5://1.2.3.4:5#Home")
        try await library.addNodes("socks5://1.2.3.4:6#Home")
        XCTAssertEqual(library.manualNodes.map(\.address), ["1.2.3.4:6"])
        let found = await library.profileNodes()
        XCTAssertEqual(found.map { $0.nodes.map(\.name) }, [["HK"]])
        let first = Recipe.Item(node: found[0].nodes[0], name: "")
        let recipe = Recipe(items: [first, .init(node: library.manualNodes[0], name: "Exit", dialer: first.id)], rules: .all)
        try await library.compose(recipe, name: "Mine")
        let made = library.profiles[1]
        XCTAssertEqual(made.recipe, recipe); XCTAssertEqual(made.nodes, 2)
        XCTAssertTrue(try library.source(made.id).contains("dialer-proxy: HK"))
        let again = await library.profileNodes()
        XCTAssertEqual(again.count, 1)
        try await library.compose(recipe, name: "Renamed", id: made.id)
        XCTAssertEqual(Library(folder: folder, engine: Self.engine).profiles.map(\.name), ["One", "Renamed"])
    }

    func testEndlessScriptIsGivenUp() async {
        do {
            _ = try await Self.engine.compile(.init(source: Self.text, name: "", id: "", scripts: ["function main(c){while(true){}}"]))
            XCTFail("finished")
        } catch { XCTAssertTrue(error is EngineError) }
    }

    func testSubscriptionHeaders() {
        let usage = Library.usage("upload=1; download=2; total=10; expire=1800000000")
        XCTAssertEqual(usage, .init(used: 3, total: 10, expires: Date(timeIntervalSince1970: 1_800_000_000)))
        XCTAssertNil(Library.usage("upload=1")); XCTAssertNil(Library.usage(nil))
        XCTAssertEqual(Library.fileName("attachment; filename*=UTF-8''%E9%A6%99%E6%B8%AF.yaml"), "香港")
        XCTAssertEqual(Library.fileName("attachment; filename=\"My Sub.yaml\""), "My Sub")
    }

    func testRouteProbe() {
        func rule(_ type: String, _ payload: String) -> Rule { Rule(type: type, payload: payload, proxy: "X") }
        let rules = [rule("RuleSet", "ads"), rule("DomainSuffix", "b.com"), rule("IPCIDR", "10.0.0.0/9"), rule("IPCIDR", "fd00::/8"), rule("Match", "")]
        func index(_ text: String) -> Int? { RouteProbe(rules: rules, target: text).index }
        XCTAssertEqual(index("https://a.B.com/path"), 1); XCTAssertEqual(index("b.com:443"), 1); XCTAssertEqual(index("ab.com"), 4)
        XCTAssertEqual(index("10.127.0.1"), 2); XCTAssertEqual(index("10.128.0.1"), 4); XCTAssertEqual(index("fd12::1"), 3)
        XCTAssertEqual(RouteProbe(rules: rules, target: "ab.com").unknown.count, 3)
        XCTAssertEqual(RouteProbe(rules: rules, target: "b.com").unknown.map(\.payload), ["ads"])
    }

    func testPinnedRoute() {
        func connection(_ host: String) -> Connection { Connection(id: "", metadata: .init(host: host), upload: 0, download: 0, chains: ["HK", "Main"], rule: "") }
        XCTAssertEqual(PinnedRoute(connection("A.com")).rule, "DOMAIN,a.com,Main")
        XCTAssertEqual(PinnedRoute(connection("1.2.3.4")).rule, "IP-CIDR,1.2.3.4/32,Main,no-resolve")
        XCTAssertEqual(PinnedRoute(connection("fd00::1")).rule, "IP-CIDR6,fd00::1/128,Main,no-resolve")
        var route = PinnedRoute(connection("a.com")); route.value = "a.com,DIRECT"
        XCTAssertNil(route.rule)
        route.kind = .address; route.value = "1.2.3.4/33"
        XCTAssertNil(route.rule)
    }
}

final class ExitTests: XCTestCase {
    private let home = #"{"ip": "168.95.1.1", "is_datacenter": false, "isResidential": true, "is_vpn": false, "is_proxy": true, "is_tor": false, "is_mobile": false, "company_name": "Other", "asn": 3462, "asOrganization": "A \"B\" \u4e2d, Ltd.", "countryCode": "tw", "city": "", "asn_kind": "residential", "trust_score": 81, "geo_sources": [{"city": "Tai"#
    func testAnswerThatIsCut() throws {
        let report = try XCTUnwrap(ExitReport(ip: "168.95.1.1", answer: home))
        XCTAssertEqual(report.kind, .home); XCTAssertEqual(report.score, 81); XCTAssertEqual(report.grade, .clean)
        XCTAssertEqual(report.owner, "A \"B\" 中, Ltd."); XCTAssertEqual(report.country, "TW"); XCTAssertEqual(report.asn, 3462); XCTAssertEqual(report.marks, ["Proxy"])
        XCTAssertNil(report.city)
    }
    func testKinds() {
        func kind(_ text: String) -> ExitReport.Kind? { ExitReport(ip: "1.1.1.1", answer: "{\(text), \"trust_score\": 50}")?.kind }
        XCTAssertEqual(kind(#""is_datacenter": true, "isResidential": false"#), .center); XCTAssertEqual(kind(#""is_datacenter": true, "isResidential": null"#), .center)
        XCTAssertEqual(kind(#""isResidential": true, "is_mobile": true"#), .mobile); XCTAssertEqual(kind(#""isResidential": null"#), .unknown)
        XCTAssertNil(ExitReport(ip: "1.1.1.1", answer: "<html>busy</html>"))
    }
    func testWays() {
        func group(_ name: String, _ now: String) -> Proxy { Proxy(name: name, type: "Selector", udp: true, now: now, all: [now]) }
        var all = Dictionary(uniqueKeysWithValues: [group("Main", "Auto"), group("Auto", "HK"), group("Video", "JP"), group("AI", "HK"), group("Home", "DIRECT"), group("Ads", "REJECT"), group("Unused", "US")].map { ($0.name, $0) })
        for (name, type) in [("HK", "Vless"), ("JP", "Trojan"), ("US", "Trojan"), ("DIRECT", "Direct"), ("REJECT", "Reject")] { all[name] = Proxy(name: name, type: type, udp: true) }
        let snapshot = ProxySnapshot(proxies: all, providers: []), targets = ["Ads", "Video", "AI", "Home", "JP", "Gone", "Main"]
        XCTAssertEqual(snapshot.exits(mode: .rule, targets: targets, main: "Main"), [.init(node: "HK", groups: ["Main", "AI"]), .init(node: "JP", groups: ["Video"]), .init(node: "DIRECT", groups: [])])
        XCTAssertEqual(snapshot.exits(mode: .global, targets: targets, main: "Main").map(\.node), ["HK"])
        XCTAssertEqual(snapshot.exits(mode: .global, targets: targets, main: "Home").map(\.node), ["DIRECT"])
        XCTAssertEqual(snapshot.exits(mode: .direct, targets: targets, main: nil).map(\.node), ["DIRECT"])
    }
    func testLooking() async throws {
        let report = await ExitReport.look(Demo(), "香港 01")
        XCTAssertEqual(report?.ip, "198.51.100.1"); XCTAssertEqual(report?.score, 90)
    }
}

final class HomeWidgetTests: XCTestCase {
    func testSmallWidgetsFillHalfRows() {
        let (places, rows) = HomeWidget.places([.small, .medium, .small, .large, .small])
        XCTAssertEqual(places, [.init(row: 0, column: 0), .init(row: 1, column: 0), .init(row: 0, column: 1), .init(row: 2, column: 0), .init(row: 4, column: 0)])
        XCTAssertEqual(rows, 5)
    }
    func testOldTailscaleSettingsStillOpen() throws {
        let old = try JSONDecoder().decode(CoreSettings.Tailscale.self, from: Data(#"{"hostname":"h","exitNode":"","subnets":[]}"#.utf8))
        XCTAssertNil(old.authKey)
    }
}
