import Foundation
import XCTest
@testable import SuperMacaw

private let key = "smpk_" + String(repeating: "a", count: 48)
private let domain = "links.example.org"
private let base = "https://\(domain)/sm/\(key)"
private let click = UUID().uuidString.lowercased()
private let installation = UUID().uuidString.lowercased()

private actor Recorder: EventTransport {
    var requests: [Data] = []
    var statuses: [Int]

    init(_ statuses: [Int] = []) { self.statuses = statuses }

    func post(_ body: Data, key: String) async throws -> (Int, Data) {
        requests.append(body)
        let status = statuses.isEmpty ? 200 : statuses.removeFirst()
        if status == 0 { throw URLError(.timedOut) }
        if status == 204 { return (204, Data()) }
        let event = try JSONSerialization.jsonObject(with: body) as! [String: Any]
        let data: [String: Any] = [
            "installId": installation, "attributed": event["clickId"] != nil || event["ref"] != nil,
            "clickId": event["clickId"] ?? NSNull(), "firstOpen": requests.count == 1,
            "verified": false
        ]
        return (status, try JSONSerialization.data(withJSONObject: data))
    }
}

private func client(_ sink: Recorder, test: Bool = true, permitted: Bool = true) throws -> SuperMacaw {
    try SuperMacaw(key: key, host: domain, test: test, transport: sink,
                   load: { _ in installation }, authorized: { permitted })
}

final class AttributionTests: XCTestCase {
    func testConstructorRejectsInvalidKeyOrDomain() throws {
        XCTAssertThrowsError(try SuperMacaw(publishableKey: "secret"))
        XCTAssertThrowsError(try SuperMacaw(publishableKey: key, linkHost: "https://links.example.org"))
        XCTAssertThrowsError(try SuperMacaw(publishableKey: key, linkHost: "*.example.org"))
        XCTAssertNoThrow(try SuperMacaw(publishableKey: key))
    }

    func testAppScopedPersistenceAndFailClosedRead() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let id = try Installation.load("test-" + key, in: directory)
        XCTAssertEqual(try Installation.load("test-" + key, in: directory), id)
        XCTAssertNotEqual(try Installation.load("live-" + key, in: directory), id)
        let file = directory.appendingPathComponent("SuperMacaw/test-\(key).uuid")
        try Data("corrupt".utf8).write(to: file)
        XCTAssertThrowsError(try Installation.load("test-" + key, in: directory))
    }

    func testUntrustedAndAmbiguousRoutesAreIgnored() async throws {
        let recorder = Recorder()
        let sdk = try client(recorder, test: false)
        for value in [
            "http://\(domain)/sm/\(key)?ref=river",
            "https://\(domain).invalid/sm/\(key)?ref=river",
            "https://user@\(domain)/sm/\(key)?ref=river",
            "https://\(domain):443/sm/\(key)?ref=river",
            base + "other?ref=river", base + "?ref=r&ref=river", base + "?ref=river&sm_click=\(click)",
            base + "?sm_click=bad", base + "?ref=%0D", base + "?ref=alice%40example.org",
            "https://api.supermacaw.com/api/mobile/r/\(key)?ref=smtest_fixture"
        ] {
            let receipt = try await sdk.handleURL(XCTUnwrap(URL(string: value)))
            XCTAssertNil(receipt, value)
        }
        let requests = await recorder.requests
        XCTAssertTrue(requests.isEmpty)
    }

    func testOpenIsCoalescedAndScoped() async throws {
        let recorder = Recorder()
        let sdk = try client(recorder)
        let url = URL(string: base + "?ref=river&utm_source=unused&email=unused#discarded")
        async let first = sdk.start(url: url)
        async let second = sdk.start(url: url)
        let (a, b) = try await (first, second)
        XCTAssertEqual(a, b)
        XCTAssertTrue(a.attributed)
        let data = await recorder.requests
        XCTAssertEqual(data.count, 1)
        let json = try JSONSerialization.jsonObject(with: data[0]) as! [String: Any]
        XCTAssertEqual(json["ref"] as? String, "river")
        XCTAssertEqual(json["platform"] as? String, "ios")
        XCTAssertEqual(json["test"] as? Bool, true)
        XCTAssertFalse(String(decoding: data[0], as: UTF8.self).contains("unused"))
    }

    func testCompleteJourneyAndHandoff() async throws {
        let recorder = Recorder()
        let sdk = try client(recorder)
        let first = try await sdk.start()
        XCTAssertFalse(first.attributed)
        let link = URL(string: "https://api.supermacaw.com/api/mobile/r/\(key)?ref=smtest_fixture")!
        let testLink = try await sdk.handleURL(link)
        XCTAssertEqual(testLink?.attributed, true)
        let handoff = try await sdk.redeem(click)
        XCTAssertEqual(handoff.clickId, click)
        try await sdk.redeem(" river ")
        try await sdk.identify("acct_42")
        try await sdk.signup("acct_42")
        try await sdk.track("tutorial.done")
        let data = await recorder.requests
        let events = try data.map { try JSONSerialization.jsonObject(with: $0) as! [String: Any] }
        XCTAssertEqual(events.compactMap { $0["type"] as? String },
                       ["open", "open", "open", "open", "identify", "signup", "event"])
        XCTAssertEqual(Set(events.compactMap { $0["installId"] as? String }), Set([installation]))
        XCTAssertEqual(Set(events.compactMap { $0["eventId"] as? String }).count, data.count)
        XCTAssertEqual(events[3]["ref"] as? String, "river")
        XCTAssertEqual(events[4]["customerId"] as? String, "acct_42")
        XCTAssertNil(events[6]["customerId"])
        XCTAssertEqual(events[6]["name"] as? String, "tutorial.done")
    }

    func testDeniedConsentAndInvalidInputDoNotSend() async throws {
        let recorder = Recorder()
        let blocked = try client(recorder, permitted: false)
        do { _ = try await blocked.start(); XCTFail("Expected consent rejection") }
        catch { XCTAssertEqual(error as? AttributionError, .consent) }
        let sdk = try client(recorder)
        do { try await sdk.signup("email@example.org"); XCTFail("Expected ID rejection") }
        catch { XCTAssertEqual(error as? AttributionError, .input) }
        do { try await sdk.track("invalid name"); XCTFail("Expected name rejection") }
        catch { XCTAssertEqual(error as? AttributionError, .input) }
        do { try await sdk.redeem("bad?"); XCTFail("Expected code rejection") }
        catch { XCTAssertEqual(error as? AttributionError, .input) }
        let requests = await recorder.requests
        XCTAssertTrue(requests.isEmpty)
    }

    func testTransientRetryKeepsExactlyTheSameEvent() async throws {
        for status in [0, 503] {
            let recorder = Recorder([status, 200])
            let sdk = try client(recorder)
            _ = try await sdk.start()
            let data = await recorder.requests
            XCTAssertEqual(data.count, 2)
            XCTAssertEqual(data.first, data.last)
        }
    }

    func testRejectionAndMalformedReceiptDoNotPoisonStartup() async throws {
        let recorder = Recorder([409, 204, 200])
        let sdk = try client(recorder)
        do { _ = try await sdk.start(); XCTFail("Expected conflict") }
        catch { XCTAssertEqual(error as? AttributionError, .rejected(status: 409)) }
        do { _ = try await sdk.start(); XCTFail("Expected malformed response") }
        catch { XCTAssertEqual(error as? AttributionError, .response) }
        let result = try await sdk.start()
        XCTAssertEqual(result.installId, installation)
    }
}
