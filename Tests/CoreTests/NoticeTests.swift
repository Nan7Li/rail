import XCTest
@testable import RailCore

final class NoticeTests: XCTestCase {
    private let begin = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ seconds: Double) -> Date { begin.addingTimeInterval(seconds) }
    private func flip(_ group: String, _ node: String, _ seconds: Double) -> Notice { Notice(.switched, name: group, from: "A", to: node, at: at(seconds)) }

    func testSilencedOnesAreWrittenDownToo() {
        var book = NoticeBook()
        XCTAssertEqual(book.add([Notice(.network, to: "cellular", at: begin)], on: [.group]), [])
        XCTAssertEqual(book.add([flip("Auto", "B", 1)], on: [.group]).map(\.text), ["A → B"])
        XCTAssertEqual(book.entries.map(\.told), [true, false]); XCTAssertEqual(book.entries.map(\.event), [.switched, .network])
    }

    func testAFlappingGroupInterruptsOnce() {
        var book = NoticeBook(), alerts = 0
        for step in 0..<100 { alerts += book.add([flip("Auto", step % 2 == 0 ? "B" : "A", Double(step) * 10)], on: [.group]).count }
        XCTAssertEqual(alerts, 1); XCTAssertEqual(book.entries.count, 1); XCTAssertEqual(book.entries[0].count, 100); XCTAssertEqual(book.entries[0].to, "A")
        _ = book.add([Notice(.switched, name: "Auto", from: "A", to: "C", at: at(1000))], on: []); XCTAssertEqual(book.entries[0].detail, "A → C")
        // Much later it is news again.
        XCTAssertEqual(book.add([flip("Auto", "B", 2000)], on: [.group]).count, 1); XCTAssertEqual(book.entries.count, 2)
    }

    func testManyAtOnceBecomeOne() {
        var book = NoticeBook()
        let alerts = book.add(["HK", "JP", "US"].map { flip($0, "B", 0) }, on: [.group])
        XCTAssertEqual(alerts.count, 1); XCTAssertEqual(alerts[0].notices.count, 3); XCTAssertEqual(book.entries.count, 3); XCTAssertTrue(book.entries.allSatisfy(\.told))
        book.tell(alerts[0].notices, false); XCTAssertFalse(book.entries.contains(where: \.told))
    }

    func testATalkativeScriptIsBounded() {
        var book = NoticeBook(), alerts = 0
        _ = book.add([flip("Auto", "B", 0)], on: [])
        for step in 0..<300 { alerts += book.add([Notice(.script, name: "S", text: "message \(step)", at: at(Double(step) / 10))], on: [.script]).count }
        XCTAssertEqual(alerts, NoticeBook.most); XCTAssertEqual(book.entries.filter { $0.kind == .script }.count, NoticeBook.limit)
        XCTAssertEqual(book.entries.filter { $0.kind == .group }.count, 1)
        XCTAssertEqual(book.entries.first?.text, "message 299")
    }

    func testSecretsAreTakenOut() {
        let secret = "s3cretValue"
        for text in ["GET https://user:\(secret)@sub.example.com/link/\(secret)?token=\(secret) failed", "vless://\(secret)@1.2.3.4:443?pbk=\(secret)#HK", "token=\(secret)", "password: \(secret), again", "拿到Cookie: a=\(secret); b=\(secret)", "Authorization: Bearer \(secret)", "got bearer \(secret)", #"{"access_token":"\#(secret)"}"#, "id \(secret)0123456789abcdefABCDEF"] {
            let clean = Notice.clean(text, 200)
            XCTAssertFalse(clean.contains(secret), clean)
        }
        XCTAssertEqual(Notice.clean("GET https://sub.example.com/a/b?c=d failed", 200), "GET sub.example.com failed")
        for text in ["今天已經簽到，獲得 5 點。", "error: connect timeout", "HK 01 → JP 02"] { XCTAssertEqual(Notice.clean(text, 200), text) }
        XCTAssertEqual(Notice.clean(String(repeating: "字", count: 9000), 200).count, 200)
    }

    @MainActor
    func testTheAppKeepsWhatTheTunnelHad() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let log = NoticeLog(folder: folder)
        var first = flip("Auto", "B", 0)
        log.merge([first]); XCTAssertEqual(log.add(Notice(.failed, name: "Mine", resource: .subscription, at: at(5)), on: [.resource]).count, 1)
        (first.to, first.count, first.time) = ("C", 2, at(9).timeIntervalSince1970)
        log.merge([first]); log.merge([])
        XCTAssertEqual(log.entries.map(\.name), ["Auto", "Mine"]); XCTAssertEqual(log.entries[0].count, 2)
        XCTAssertEqual(NoticeLog(folder: folder).entries, log.entries)
        // The tunnel was off while it was cleared and still has the old ones.
        log.clear()
        log.merge([Notice(.network, to: "wifi", at: .distantPast)]); XCTAssertEqual(log.entries, [])
        log.merge([Notice(.network, to: "wifi", at: .now.addingTimeInterval(1))]); XCTAssertEqual(NoticeLog(folder: folder).entries.count, 1)
    }
}
