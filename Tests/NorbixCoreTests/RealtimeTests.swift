import XCTest
@testable import NorbixCore

/// The frames the gateway sends. The event line is the frame a real host sent in the gateway test
/// `SseUserChannelIsolationTests.A_Workflow_Event_Reaches_The_App_User_As_These_Frames`
/// (support case sup_3N1h97M7pWrRNZL4bHWw73); the onConnect line uses the keys and the timing
/// values (as text) that test captured. Ids and URLs are stand-ins. The same lines are the fixture of
/// the Kotlin and Dart SDK tests.
enum GoldenFrames {
    static let onConnect = #"data: cmd.onConnect {"id":"sub-1","userId":"usr_anna","isAuthenticated":"true","heartbeatIntervalMs":"5000","idleTimeoutMs":"30000","heartbeatUrl":"https://h/event-heartbeat?id=sub-1","unRegisterUrl":"https://h/event-unregister?id=sub-1"}"#
    static let workflowEvent = #"data: cmd.picture.progress {"channel":"inapp","eventName":"picture.progress","projectId":"pr_5XvmrTA6JVggZdmEE5bGdm","notificationId":null,"createdAtUtc":"2026-12-17T10:00:00.0000000Z","payload":{"type":"event","data":{"workflowId":"wf_5eyZVuvhi5ZqvIFuiSdW4","runId":"wfr_3dKA0KTahjevstCtUfs9Hw","stepId":"progress","pictureId":"pic-7","percent":"40"}}}"#
    static let otherEvent = #"data: cmd.order.paid {"channel":"inapp","eventName":"order.paid","projectId":"pr_5XvmrTA6JVggZdmEE5bGdm","notificationId":"ntf_1","createdAtUtc":"2026-12-17T10:00:01.0000000Z","payload":{"type":"event","data":{"sourceEvent":"OrderPaid","orderId":"o-1"}}}"#
}

/// A scripted network: each `open` takes the next script; `send` answers from a queue.
final class FakeConnector: SseConnecting, @unchecked Sendable {
    enum Script {
        case fail(Error)
        case status(Int, body: String)
        /// 200, then these chunks; the stream stays open until cancelled when `end` is false.
        case open([String], end: Bool)
    }

    private let lock = NSLock()
    private var scripts: [Script]
    private var sendStatuses: [Int]
    private(set) var opened: [URLRequest] = []
    private(set) var sent: [URLRequest] = []
    private var cancels: [@Sendable () -> Void] = []

    init(_ scripts: [Script], sendStatuses: [Int] = []) {
        self.scripts = scripts
        self.sendStatuses = sendStatuses
    }

    var openCount: Int { lock.sync { opened.count } }
    var sentRequests: [URLRequest] { lock.sync { sent } }

    func open(_ request: URLRequest) async throws -> SseOpenedStream {
        let script: Script = lock.sync {
            opened.append(request)
            return scripts.isEmpty ? .open([], end: false) : scripts.removeFirst()
        }
        switch script {
        case .fail(let error):
            throw error
        case .status(let code, let body):
            return SseOpenedStream(status: code, body: AsyncThrowingStream { c in c.yield(Data(body.utf8)); c.finish() }, cancel: {})
        case .open(let chunks, let end):
            var cont: AsyncThrowingStream<Data, Error>.Continuation!
            let stream = AsyncThrowingStream<Data, Error> { cont = $0 }
            for chunk in chunks { cont.yield(Data(chunk.utf8)) }
            if end { cont.finish() }
            let c = cont!
            return SseOpenedStream(status: 200, body: stream, cancel: { c.finish(throwing: CancellationError()) })
        }
    }

    func send(_ request: URLRequest) async throws -> Int {
        lock.sync {
            sent.append(request)
            return sendStatuses.isEmpty ? 200 : sendStatuses.removeFirst()
        }
    }
}

final class Recorder<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [T] = []
    func add(_ item: T) { lock.sync { items.append(item) } }
    var all: [T] { lock.sync { items } }
}

private func request(_ path: String, _ method: String, _ query: [(String, String)]) throws -> URLRequest {
    var c = URLComponents(string: "https://pr-x.api.norbix.ai" + path)!
    if !query.isEmpty { c.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) } }
    var r = URLRequest(url: c.url!)
    r.httpMethod = method
    r.setValue("Bearer token-1", forHTTPHeaderField: "Authorization")
    return r
}

private func waitUntil(_ timeout: TimeInterval = 3, _ condition: () -> Bool) async {
    let end = Date().addingTimeInterval(timeout)
    while !condition() && Date() < end { try? await Task.sleep(nanoseconds: 5_000_000) }
}

final class SseParserTests: XCTestCase {
    func testGoldenFramesParseIntoAWorkflowEvent() throws {
        var parser = SseLineParser()
        let messages = parser.feed(Data((GoldenFrames.onConnect + "\n\n" + GoldenFrames.workflowEvent + "\n\n").utf8))
        XCTAssertEqual(messages.count, 2)

        let connect = try XCTUnwrap(parseSseFrame(messages[0]))
        XCTAssertEqual(connect.command, "onConnect")
        XCTAssertEqual(connect.body["heartbeatIntervalMs"]?.doubleValue, 5000)

        let frame = try XCTUnwrap(parseSseFrame(messages[1]))
        XCTAssertEqual(frame.command, "picture.progress")
        let event = try XCTUnwrap(NorbixRealtimeEvent(envelope: frame.body))
        XCTAssertEqual(event.name, "picture.progress")
        XCTAssertEqual(event.channel, "inapp")
        XCTAssertEqual(event.type, "event")
        XCTAssertNil(event.notificationId)
        XCTAssertEqual(event.data["percent"], .string("40"))
        XCTAssertEqual(event.data["workflowId"]?.stringValue, "wf_5eyZVuvhi5ZqvIFuiSdW4")
        XCTAssertEqual(event.data["stepId"]?.stringValue, "progress")

        struct Progress: Decodable { let pictureId: String; let percent: String }
        let progress = try event.decode(Progress.self)
        XCTAssertEqual(progress.pictureId, "pic-7")
        XCTAssertEqual(progress.percent, "40")
    }

    func testCrlfSplitAcrossChunksCommentsAndMultiLineData() {
        var parser = SseLineParser()
        var out: [SseMessage] = []
        out += parser.feed(Data(": keep-alive\r".utf8))
        out += parser.feed(Data("\nid: 7\r\ndata: line one\r".utf8))
        out += parser.feed(Data("\ndata: line two\r\n\r\n".utf8))
        XCTAssertEqual(out, [SseMessage(event: "message", data: "line one\nline two", id: "7")])
    }

    func testChannelSelectorBareJsonAndNonJson() {
        let channel = parseSseFrame(SseMessage(data: #"project:pr_x:inapp@cmd.order.new {"eventName":"order.new"}"#))
        XCTAssertEqual(channel?.command, "order.new")
        let bare = parseSseFrame(SseMessage(event: "cmd.x", data: #"{"eventName":"x"}"#))
        XCTAssertEqual(bare?.command, "x")
        XCTAssertNil(parseSseFrame(SseMessage(data: "cmd.onHeartbeat not-json")))
    }

    func testBackoffCeilingDoublesUpToTheMax() {
        let r = NorbixRealtimeReconnect(baseDelay: 0.5, maxDelay: 10)
        XCTAssertEqual((0..<7).map { r.ceiling(attempt: $0) }, [0.5, 1, 2, 4, 8, 10, 10])
    }
}

final class NorbixRealtimeClientTests: XCTestCase {
    private func client(_ connector: FakeConnector, channels: [String] = [], sleeps: Recorder<TimeInterval> = Recorder(), reconnect: NorbixRealtimeReconnect = .standard) -> NorbixRealtimeClient {
        NorbixRealtimeClient(
            makeRequest: request,
            channels: channels,
            reconnect: reconnect,
            connector: connector,
            sleep: { seconds in sleeps.add(seconds); try await Task.sleep(nanoseconds: 2_000_000) },
            random: { $0.upperBound }
        )
    }

    func testRoutesEventsByNameToHandlersAndTheAsyncStream() async throws {
        let connector = FakeConnector([.open([GoldenFrames.onConnect + "\n\n", GoldenFrames.workflowEvent + "\n\n" + GoldenFrames.otherEvent + "\n\n"], end: false)])
        let realtime = client(connector)
        let progress = Recorder<String>()
        let all = Recorder<String>()
        realtime.on("picture.progress") { progress.add($0.data["percent"]?.stringValue ?? "?") }
        realtime.onMessage { all.add($0.name) }
        let stream = realtime.events()

        try await realtime.connect()
        var iterator = stream.makeAsyncIterator()
        let first = await iterator.next()
        let second = await iterator.next()
        realtime.close()

        XCTAssertEqual(first?.name, "picture.progress")
        XCTAssertEqual(second?.name, "order.paid")
        XCTAssertEqual(second?.notificationId, "ntf_1")
        XCTAssertEqual(progress.all, ["40"])
        XCTAssertEqual(all.all, ["picture.progress", "order.paid"])
        XCTAssertEqual(realtime.status, .closed)
        let next = await iterator.next()
        XCTAssertNil(next, "the stream ends on close")
    }

    func testReconnectsWithBackoffAfterANetworkErrorAndA5xx() async throws {
        let connector = FakeConnector([
            .fail(URLError(.networkConnectionLost)),
            .status(502, body: "bad gateway"),
            .open([GoldenFrames.workflowEvent + "\n\n"], end: false),
        ])
        let sleeps = Recorder<TimeInterval>()
        let statuses = Recorder<NorbixRealtimeStatus>()
        let errors = Recorder<String>()
        let realtime = client(connector, sleeps: sleeps)
        realtime.onStatus { statuses.add($0) }
        realtime.onError { errors.add(($0 as? NorbixError)?.code ?? "network") }

        try await realtime.connect()
        realtime.close()

        XCTAssertEqual(connector.openCount, 3)
        XCTAssertEqual(statuses.all, [.connecting, .reconnecting, .reconnecting, .open, .closed])
        XCTAssertEqual(errors.all, ["network", "HTTP_502"])
        XCTAssertEqual(Array(sleeps.all.prefix(2)), [0.5, 1.0], "full jitter up to base × 2^attempt")
    }

    func testARefusalIsFinalAndCarriesTheGatewayCode() async {
        let body = #"{"responseStatus":{"errorCode":"AiChatChannelRefused","message":"Not your channel."}}"#
        let connector = FakeConnector([.status(403, body: body)])
        let statuses = Recorder<NorbixRealtimeStatus>()
        let realtime = client(connector, channels: ["ai-chat:pr_x:usr_other"])
        realtime.onStatus { statuses.add($0) }

        do {
            try await realtime.connect()
            XCTFail("connect must throw")
        } catch let error as NorbixError {
            XCTAssertEqual(error.status, 403)
            XCTAssertEqual(error.code, "AiChatChannelRefused")
        } catch {
            XCTFail("unexpected \(error)")
        }
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(connector.openCount, 1, "never retried")
        XCTAssertEqual(statuses.all, [.connecting, .refused])
        XCTAssertEqual(connector.opened.first?.url?.query, "channels=ai-chat:pr_x:usr_other")
    }

    func testHeartbeatsAtTheAskedIntervalAndReopensWhenTheGatewayForgetsTheSubscription() async throws {
        let connector = FakeConnector(
            [.open([GoldenFrames.onConnect + "\n\n"], end: false), .open([], end: false)],
            sendStatuses: [200, 404]
        )
        let sleeps = Recorder<TimeInterval>()
        let realtime = client(connector, sleeps: sleeps)
        try await realtime.connect()
        await waitUntil { connector.openCount == 2 }
        realtime.close()

        let beats = connector.sentRequests.filter { $0.url?.path == "/event-heartbeat" }
        XCTAssertGreaterThanOrEqual(beats.count, 2)
        XCTAssertEqual(beats.first?.httpMethod, "POST")
        XCTAssertEqual(beats.first?.url?.query, "id=sub-1")
        XCTAssertTrue(sleeps.all.contains(5.0), "heartbeatIntervalMs 5000 → every 5 s")
        XCTAssertEqual(connector.openCount, 2, "a 404 heartbeat opens a new stream")
    }

    func testCloseUnregistersTheSubscription() async throws {
        let connector = FakeConnector([.open([GoldenFrames.onConnect + "\n\n"], end: false)])
        let realtime = client(connector)
        try await realtime.connect()
        await waitUntil { realtime.status == .open }
        try? await Task.sleep(nanoseconds: 20_000_000)
        realtime.close()
        await waitUntil { connector.sentRequests.contains { $0.url?.path == "/event-unregister" } }
        let unregister = connector.sentRequests.first { $0.url?.path == "/event-unregister" }
        XCTAssertEqual(unregister?.url?.query, "id=sub-1")
    }

    func testStreamRequestCarriesTheSessionAndAsksForEvents() async throws {
        let connector = FakeConnector([.open([], end: false)])
        let realtime = client(connector, channels: [NorbixRealtimeChannel.inApp("pr_x")])
        try await realtime.connect()
        realtime.close()
        let sent = try XCTUnwrap(connector.opened.first)
        XCTAssertEqual(sent.url?.path, "/event-stream")
        XCTAssertEqual(sent.url?.query, "channels=project:pr_x:inapp")
        XCTAssertEqual(sent.value(forHTTPHeaderField: "Accept"), "text/event-stream")
        XCTAssertEqual(sent.value(forHTTPHeaderField: "Authorization"), "Bearer token-1")
    }
}
