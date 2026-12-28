import XCTest
import os
@testable import LifeDashboardCompanion

/// Home Assistant answers an empty 200 to a webhook that is not registered, as while it starts.
/// Where the Life Dashboard integration has answered before, that is not a delivery.
final class IntegrationSilenceTests: XCTestCase {
    private static let secret = "test-secret"
    private static let body = Data(#"{"records":1}"#.utf8)

    private var suite = ""
    private var secrets = InMemorySecretStore()
    private var prefs: PreferencesManager!
    private var webhooks: WebhookManager!

    override func setUp() {
        super.setUp()
        suite = "IntegrationSilenceTests-\(UUID().uuidString)"
        secrets = InMemorySecretStore()
        prefs = PreferencesManager(defaults: UserDefaults(suiteName: suite)!, secrets: secrets)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AnswerStub.self]
        webhooks = WebhookManager(configuration: configuration, prefs: prefs)
    }

    override func tearDown() {
        UserDefaults().removePersistentDomain(forName: suite)
        super.tearDown()
    }

    // MARK: - The rule

    func testAnEmpty200IsNotADeliveryWhereTheIntegrationAnsweredBefore() async throws {
        let url = add()
        AnswerStub.answer(url, with: [.integration, .empty(200)])
        let first = await post([url])
        XCTAssertEqual(first.outcome, .delivered)
        XCTAssertTrue(prefs.knowsIntegration(try destination(url)))

        let second = await post([url])
        XCTAssertEqual(second.outcome, .failed, "kept in the queue, like a 503")
        XCTAssertEqual(second.statusCode, 200)
        XCTAssertEqual(second.error, AppDiagnostic.integrationSilent.rawValue)
        XCTAssertTrue(second.receiverAnswered, "so a week-old payload is dropped, as for any answer that is an error")
        XCTAssertEqual(AnswerStub.count(url), 1 + WebhookRetryPolicy.maxAttempts)
    }

    func testAnyEmpty2xxStaysADeliveryWhereTheIntegrationNeverAnswered() async {
        for status in [200, 201, 202, 204] {
            let url = add()
            AnswerStub.answer(url, with: [.empty(status)])
            for _ in 1...2 {
                let delivery = await post([url])
                XCTAssertEqual(delivery.outcome, .delivered, "\(status)")
            }
            XCTAssertEqual(AnswerStub.count(url), 2, "one request each")
        }
        // Without a secret nothing can prove itself.
        let open = add(secret: "")
        AnswerStub.answer(open, with: [.integration, .empty(200)])
        _ = await post([open])
        let delivery = await post([open])
        XCTAssertEqual(delivery.outcome, .delivered)
    }

    func testOnlyAVerifiedAnswerToThisRequestCounts() async throws {
        let answers: [(String, AnswerStub.Answer)] = [
            ("unsigned, as through Home Assistant Cloud", .signed(header: false)),
            ("another secret", .signed(secret: "other")),
            ("an answer to another request", .signed(inReplyTo: "sha256=00")),
            ("the Life Dashboard Stack", .signed(announced: #"{"receiver":"life-dashboard-stack","version":"1.9.0"}"#)),
            ("another JSON answer", .text(#"{"status":"ok"}"#))
        ]
        for (name, answer) in answers {
            let url = add()
            AnswerStub.answer(url, with: [answer, .empty(200)])
            _ = await post([url])
            XCTAssertFalse(prefs.knowsIntegration(try destination(url)), name)
            let delivery = await post([url])
            XCTAssertEqual(delivery.outcome, .delivered, name)
        }
    }

    func testAnAnswerWithTextStaysADeliveryWhereTheIntegrationAnsweredBefore() async {
        let url = add()
        AnswerStub.answer(url, with: [.integration, .text("ok")])
        _ = await post([url])
        let delivery = await post([url])
        XCTAssertEqual(delivery.outcome, .delivered)
    }

    func testTheNextAttemptCanStillDeliver() async {
        let url = add()
        AnswerStub.answer(url, with: [.integration, .empty(200), .integration])
        _ = await post([url])
        let delivery = await post([url])
        XCTAssertEqual(delivery.outcome, .delivered)
        XCTAssertEqual(AnswerStub.count(url), 3)
    }

    // MARK: - Home Assistant Cloud, which drops the header

    func testATestPingMakesACloudAddressKnown() async throws {
        let url = add()
        AnswerStub.answer(url, with: [.signedInBody])
        let ping = try XCTUnwrap(TestPing.body())
        _ = await post([url], body: ping)
        XCTAssertTrue(prefs.knowsIntegration(try destination(url)))
    }

    func testThePairingCheckMakesTheAddressKnown() async throws {
        let url = add()
        AnswerStub.answer(url, with: [.signedInBody])
        let ping = try XCTUnwrap(TestPing.body())
        let outcome = await webhooks.probe(body: ping, url: url, secret: Self.secret)
        XCTAssertEqual(outcome, .confirmed)
        XCTAssertTrue(prefs.knowsIntegration(try destination(url)))
        removeLogs([url])
    }

    // MARK: - Several destinations and the queue

    func testAnotherAddressIsNotHeldToIt() async {
        let home = add()
        let other = add()
        AnswerStub.answer(home, with: [.integration, .empty(200)])
        AnswerStub.answer(other, with: [.empty(200)])
        let first = await post([home, other])
        XCTAssertEqual(first.missedUrls, [])
        let second = await post([home, other])
        XCTAssertEqual(second.outcome, .delivered, "one address took it, as for any other failure")
        XCTAssertEqual(second.missedUrls, [home])
    }

    func testTheQueueKeepsItsOrderUntilTheIntegrationAnswers() async {
        let url = add()
        AnswerStub.answer(url, with: [.integration, .empty(200), .empty(200), .empty(200), .integration])
        _ = await post([url])

        var events: [String] = []
        let drain = QueueDrain(
            now: Date(),
            urls: { [url] },
            post: { item, urls in await self.post(urls, body: item.payload) },
            remove: { events.append("removed \($0.id)") },
            attempt: { item, _ in events.append("failed \(item.id)") },
            delivered: { _, _ in },
            dropped: { item, _ in events.append("dropped \(item.id)") }
        )
        await drain.run([item("a"), item("b")])
        XCTAssertEqual(events, ["failed a"], "b waits behind it")
        await drain.run([item("a"), item("b")])
        XCTAssertEqual(events, ["failed a", "removed a", "removed b"])
    }

    // MARK: - What is remembered

    func testItIsRememberedAfterARelaunch() async throws {
        let url = await known()
        let relaunched = PreferencesManager(defaults: UserDefaults(suiteName: suite)!, secrets: secrets)
        XCTAssertTrue(relaunched.knowsIntegration(try destination(url)))
    }

    @MainActor
    func testEditingADestinationForgetsOnlyThatOne() async throws {
        let edited = await known()
        let other = await known()
        var destination = try destination(edited)

        prefs.updateDestination(destination)
        XCTAssertTrue(prefs.knowsIntegration(destination), "saved without a change")

        destination.headers = ["X-Key": "1"]
        prefs.updateDestination(destination)
        XCTAssertFalse(prefs.knowsIntegration(destination))
        XCTAssertTrue(prefs.knowsIntegration(try self.destination(other)))

        AnswerStub.answer(edited, with: [.integration])
        _ = await post([edited])
        XCTAssertTrue(prefs.knowsIntegration(destination), "the next answer brings it back")

        destination.secret = "new-secret"
        prefs.updateDestination(destination)
        XCTAssertFalse(prefs.knowsIntegration(destination))
    }

    @MainActor
    func testRemovingAndAddingTheSameAddressForgetsIt() async throws {
        let url = await known()
        prefs.healthWebhookUrls.removeAll { $0 == url }
        prefs.addTypedHealthWebhookUrl(url)
        var added = try destination(url)
        added.secret = Self.secret
        prefs.updateDestination(added)
        XCTAssertFalse(prefs.knowsIntegration(added))

        AnswerStub.answer(url, with: [.empty(200)])
        let delivery = await post([url])
        XCTAssertEqual(delivery.outcome, .delivered)
    }

    func testAnAnswerForADestinationEditedMeanwhileIsNotRemembered() throws {
        let url = add()
        let sent = try destination(url)
        prefs.healthDestinations[0].secret = "new-secret"
        prefs.rememberIntegration(sent)
        XCTAssertFalse(prefs.knowsIntegration(try destination(url)))
    }

    // MARK: - Helpers

    private func add(secret: String = IntegrationSilenceTests.secret) -> String {
        let url = "https://\(UUID().uuidString.lowercased()).answer-stub/api/webhook/abc"
        prefs.healthWebhookUrls.append(url)
        prefs.healthDestinations[prefs.healthDestinations.count - 1].secret = secret
        return url
    }

    /// An address the integration has answered on.
    private func known() async -> String {
        let url = add()
        AnswerStub.answer(url, with: [.integration])
        _ = await post([url])
        return url
    }

    private func destination(_ url: String) throws -> WebhookDestination {
        try XCTUnwrap(prefs.storedHealthDestinations.first { $0.url == url })
    }

    private func post(_ urls: [String], body: Data = IntegrationSilenceTests.body) async -> WebhookManager.Delivery {
        let delivery = await webhooks.post(
            body: body, urls: urls, logType: .healthConnect, dataType: "health_connect", recordCount: 1
        )
        removeLogs(urls)
        return delivery
    }

    private func removeLogs(_ urls: [String]) {
        for row in LogStore.shared.load() where urls.contains(row.url) { LogStore.shared.delete(id: row.id) }
    }

    private func item(_ id: String) -> PendingSyncItem {
        PendingSyncItem(
            id: id, createdAt: Date(), payload: Data("{\"id\":\"\(id)\"}".utf8), urls: [],
            logType: LogType.healthConnect.rawValue, dataType: "health_connect", recordCount: 1, attemptCount: 0
        )
    }
}

/// Answers the requests to a URL with the answers set for it, in order, the last one repeated.
private final class AnswerStub: URLProtocol {
    enum Answer: Sendable {
        case empty(Int)
        case text(String)
        /// The integration's answer to the request, signed in the X-Signature header.
        case signed(secret: String = "test-secret", inReplyTo: String? = nil,
                    announced: String = #"{"version":"1.11.0","writeback":1,"signed_body":1}"#, header: Bool = true)
        /// The same with the signature in the body and no header.
        case signedInBody

        static let integration = Answer.signed()
    }

    private struct State {
        var answers: [String: [Answer]] = [:]
        var counts: [String: Int] = [:]
    }

    private static let state = OSAllocatedUnfairLock(initialState: State())

    static func answer(_ url: String, with answers: [Answer]) {
        state.withLock { $0.answers[url] = answers }
    }

    static func count(_ url: String) -> Int {
        state.withLock { $0.counts[url] ?? 0 }
    }

    override static func canInit(with request: URLRequest) -> Bool {
        request.url?.host?.hasSuffix(".answer-stub") == true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url!
        let answer = Self.state.withLock { state -> Answer in
            state.counts[url.absoluteString, default: 0] += 1
            let left = state.answers[url.absoluteString] ?? []
            if left.count > 1 { state.answers[url.absoluteString] = Array(left.dropFirst()) }
            return left.first ?? .empty(500)
        }
        let signature = request.value(forHTTPHeaderField: "X-Signature") ?? ""
        var status = 200
        var body = Data()
        var fields: [String: String] = [:]
        switch answer {
        case .empty(let code):
            status = code
        case .text(let text):
            body = Data(text.utf8)
        case .signed(let secret, let inReplyTo, let announced, let header):
            body = Self.body(announced: announced, inReplyTo: inReplyTo ?? signature)
            if header { fields["X-Signature"] = WebhookSigner.responseSignature(for: body, secret: secret) }
        case .signedInBody:
            let text = Self.body(announced: #"{"version":"1.11.0","writeback":1,"signed_body":1}"#, inReplyTo: signature)
            body = (try? JSONSerialization.data(withJSONObject: [
                "life_dashboard_signed": 1,
                "answer": String(bytes: text, encoding: .utf8)!,
                "signature": WebhookSigner.responseSignature(for: text, secret: "test-secret")
            ])) ?? Data()
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: fields)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func body(announced: String, inReplyTo: String) -> Data {
        Data("{\"life_dashboard\":\(announced),\"writeback\":{\"in_reply_to\":\"\(inReplyTo)\",\"configured\":[]}}".utf8)
    }
}
