import Foundation

/// Receives realtime events over Server-Sent Events: what a workflow
/// `sse.publish` step or a trigger's SSE action sends to the signed-in user.
///
/// ```swift
/// let realtime = norbix.realtime()            // the signed-in user's own events
/// realtime.on("picture.progress") { event in
///     print(event.data["percent"]?.stringValue ?? "")
/// }
/// try await realtime.connect()                // returns once the stream is open
/// // …
/// realtime.close()
/// ```
///
/// Or as an `AsyncStream`:
///
/// ```swift
/// for await event in realtime.events() where event.name == "picture.progress" { … }
/// ```
///
/// - Events for one user (`ToCurrentUser`, `ToSpecifiedUsers`) need no
///   channel: the gateway routes them by the user's login. Add
///   `NorbixRealtimeChannel.inApp(projectId)` to also get `ToAll` events.
/// - The client keeps the subscription alive (the gateway drops one that
///   sends no heartbeat for 30 s) and reconnects with backoff when the stream
///   drops. A 401 / 403 / 404 on connect is final: status `refused`, `connect()`
///   throws a `NorbixError` with the gateway's code, no retry.
/// - There is no replay: an event sent while the app was offline is not sent
///   again. Read the current state once the stream is open (status `open`).
public final class NorbixRealtimeClient: @unchecked Sendable {
    public typealias Handler = @Sendable (NorbixRealtimeEvent) -> Void

    /// Builds a request for a realtime route from the client's current config.
    public typealias RequestFactory = @Sendable (_ path: String, _ method: String, _ query: [(String, String)]) throws -> URLRequest

    private static let defaultHeartbeat: TimeInterval = 5

    private let makeRequest: RequestFactory
    private let connector: SseConnecting
    private let channels: [String]
    private let reconnect: NorbixRealtimeReconnect
    private let sleep: @Sendable (TimeInterval) async throws -> Void
    private let random: @Sendable (ClosedRange<Double>) -> Double

    private let lock = NSLock()
    private var handlers: [Handler] = []
    private var named: [String: [Handler]] = [:]
    private var statusHandlers: [@Sendable (NorbixRealtimeStatus) -> Void] = []
    private var errorHandlers: [@Sendable (Error) -> Void] = []
    private var streams: [UUID: AsyncStream<NorbixRealtimeEvent>.Continuation] = [:]

    private var loop: Task<Void, Never>?
    private var closed = true
    private var attempt = 0
    private var lastEventId: String?
    private var subscriptionId: String?
    private var heartbeat: Task<Void, Never>?
    private var current: SseOpenedStream?
    private var firstOpen: CheckedContinuation<Void, Error>?
    private var firstOpenResult: Result<Void, Error>?
    private var _status: NorbixRealtimeStatus = .closed

    /// - Parameters:
    ///   - makeRequest: builds the request for a route (credentials, host, headers).
    ///     `NorbixApiClient.realtime()` passes its own.
    ///   - channels: channels to join (`NorbixRealtimeChannel`); none = only the user's own events.
    ///   - connector: the network (tests pass a fake).
    public init(
        makeRequest: @escaping RequestFactory,
        channels: [String] = [],
        reconnect: NorbixRealtimeReconnect = .standard,
        connector: SseConnecting = URLSessionSseConnector(),
        sleep: @escaping @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(nanoseconds: UInt64(max(0, $0) * 1_000_000_000)) },
        random: @escaping @Sendable (ClosedRange<Double>) -> Double = { Double.random(in: $0) }
    ) {
        self.makeRequest = makeRequest
        self.channels = channels
        self.reconnect = reconnect
        self.connector = connector
        self.sleep = sleep
        self.random = random
    }

    deinit {
        loop?.cancel()
        heartbeat?.cancel()
        current?.cancel()
    }

    // MARK: handlers

    /// Every event, whatever its name.
    @discardableResult
    public func onMessage(_ handler: @escaping Handler) -> Self {
        lock.sync { handlers.append(handler) }
        return self
    }

    /// Events with one name, e.g. `picture.progress`.
    @discardableResult
    public func on(_ eventName: String, _ handler: @escaping Handler) -> Self {
        lock.sync { named[eventName, default: []].append(handler) }
        return self
    }

    /// Events of the `inapp` channel family (everything a workflow or trigger sends).
    @discardableResult
    public func onInApp(_ handler: @escaping Handler) -> Self {
        onMessage { event in if event.channel == "inapp" { handler(event) } }
    }

    /// Connection state changes.
    @discardableResult
    public func onStatus(_ handler: @escaping @Sendable (NorbixRealtimeStatus) -> Void) -> Self {
        lock.sync { statusHandlers.append(handler) }
        return self
    }

    /// Each failed attempt (before a reconnect) and a refusal.
    @discardableResult
    public func onError(_ handler: @escaping @Sendable (Error) -> Void) -> Self {
        lock.sync { errorHandlers.append(handler) }
        return self
    }

    /// The events as an `AsyncStream`. It ends when the client is closed or refused.
    public func events() -> AsyncStream<NorbixRealtimeEvent> {
        let id = UUID()
        return AsyncStream { continuation in
            let finished: Bool = lock.sync {
                if closed && loop != nil { return true }
                streams[id] = continuation
                return false
            }
            if finished { continuation.finish(); return }
            continuation.onTermination = { [weak self] _ in
                self?.lock.sync { _ = self?.streams.removeValue(forKey: id) }
            }
        }
    }

    /// The current connection state.
    public var status: NorbixRealtimeStatus { lock.sync { _status } }

    // MARK: lifecycle

    /// Opens the stream. Returns once it is open; it then keeps running (and
    /// reconnecting) in the background until `close()`. Throws, without retry,
    /// when the gateway refuses the subscription (401 / 403 / 404) before it
    /// opened, and with the first error when reconnect is off. `close()`
    /// before the stream opened makes it return.
    public func connect() async throws {
        let start: Bool = lock.sync {
            if loop != nil && !closed { return false }
            closed = false
            attempt = 0
            firstOpenResult = nil
            return true
        }
        if start {
            let task = Task { [weak self] in guard let self else { return }; await self.runLoop() }
            lock.sync { loop = task }
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let settled: Result<Void, Error>? = lock.sync {
                if let r = firstOpenResult { return r }
                if !start && _status == .open { return .success(()) }
                firstOpen = continuation
                return nil
            }
            if let settled { continuation.resume(with: settled) }
        }
    }

    /// Stops the stream for good (no reconnect) and tells the gateway.
    public func close() {
        let (task, stream, hb, conts, unregister): (Task<Void, Never>?, SseOpenedStream?, Task<Void, Never>?, [AsyncStream<NorbixRealtimeEvent>.Continuation], String?) = lock.sync {
            closed = true
            let r = (loop, current, heartbeat, Array(streams.values), subscriptionId)
            heartbeat = nil
            current = nil
            subscriptionId = nil
            streams = [:]
            return r
        }
        hb?.cancel()
        stream?.cancel()
        task?.cancel()
        if let unregister { sendQuietly(path: "/event-unregister", id: unregister) }
        setStatus(.closed)
        settleFirstOpen(.success(()))
        conts.forEach { $0.finish() }
    }

    // MARK: loop

    private var isClosed: Bool { lock.sync { closed } }

    private func runLoop() async {
        while !isClosed {
            setStatus(lock.sync { attempt } == 0 ? .connecting : .reconnecting)
            do {
                try await readOnce()
                // Ended cleanly (server closed): reconnect unless closed.
            } catch {
                if isClosed { break }
                if !(error is CancellationError) { report(error) }
                if let refusal = error as? NorbixError,
                   [401, 403, 404].contains(refusal.status) || refusal.code == "NORBIX_NOT_AUTHENTICATED" {
                    // The gateway said no before the stream started (or there is no session to send); a retry repeats it.
                    let conts: [AsyncStream<NorbixRealtimeEvent>.Continuation] = lock.sync {
                        closed = true
                        let c = Array(streams.values)
                        streams = [:]
                        return c
                    }
                    stopHeartbeat()
                    setStatus(.refused)
                    settleFirstOpen(.failure(refusal))
                    conts.forEach { $0.finish() }
                    return
                }
                if !reconnect.enabled { settleFirstOpen(.failure(error)) }
            }
            stopHeartbeat()
            lock.sync { subscriptionId = nil; current = nil }

            if isClosed { break }
            if !reconnect.enabled {
                let conts: [AsyncStream<NorbixRealtimeEvent>.Continuation] = lock.sync {
                    closed = true
                    let c = Array(streams.values)
                    streams = [:]
                    return c
                }
                setStatus(.closed)
                settleFirstOpen(.failure(NorbixError(message: "The realtime stream ended before it opened.", code: "NORBIX_REALTIME_ENDED")))
                conts.forEach { $0.finish() }
                break
            }
            let wait = random(0...reconnect.ceiling(attempt: lock.sync { attempt }))
            do { try await sleep(wait) } catch { break }
            lock.sync { attempt += 1 }
        }
    }

    private func readOnce() async throws {
        var query: [(String, String)] = []
        if !channels.isEmpty { query.append(("channels", channels.joined(separator: ","))) }
        var request = try makeRequest("/event-stream", "GET", query)
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        if let last = lock.sync({ lastEventId }) { request.setValue(last, forHTTPHeaderField: "Last-Event-Id") }

        let opened = try await connector.open(request)
        let keep: Bool = lock.sync {
            if closed { return false }
            current = opened
            return true
        }
        if !keep { opened.cancel(); return }

        guard (200..<300).contains(opened.status) else {
            var body = Data()
            do { for try await chunk in opened.body { body.append(chunk) } } catch {}
            opened.cancel()
            throw NorbixError.fromHTTPResponse(status: opened.status, data: body)
        }

        lock.sync { attempt = 0 }
        setStatus(.open)
        settleFirstOpen(.success(()))

        var parser = SseLineParser()
        for try await chunk in opened.body {
            for message in parser.feed(chunk) { dispatch(message) }
        }
        for message in parser.finish() { dispatch(message) }
    }

    func dispatch(_ message: SseMessage) {
        if let id = message.id { lock.sync { lastEventId = id } }
        guard let frame = parseSseFrame(message) else { return }
        if frame.command == "onConnect" {
            startHeartbeat(frame.body)
            return
        }
        guard let event = NorbixRealtimeEvent(envelope: frame.body) else { return }
        let (all, byName, conts) = lock.sync { (handlers, named[event.name] ?? [], Array(streams.values)) }
        all.forEach { $0(event) }
        byName.forEach { $0(event) }
        conts.forEach { $0.yield(event) }
    }

    // MARK: heartbeat

    private func startHeartbeat(_ connectArgs: NorbixJSON) {
        stopHeartbeat()
        guard let id = connectArgs["id"]?.stringValue, !id.isEmpty else { return }
        let asked = connectArgs["heartbeatIntervalMs"]?.doubleValue ?? 0
        let interval = asked > 0 ? asked / 1000 : Self.defaultHeartbeat
        let task = Task { [weak self] in
            while !Task.isCancelled {
                do { try await self?.sleep(interval) } catch { return }
                guard let self, !Task.isCancelled else { return }
                do {
                    let request = try self.makeRequest("/event-heartbeat", "POST", [("id", id)])
                    let status = try await self.connector.send(request)
                    if !(200..<300).contains(status) {
                        // The gateway no longer knows this subscription: open a new one.
                        let stream = self.lock.sync { self.current }
                        stream?.cancel()
                        return
                    }
                } catch {
                    // A missed heartbeat is retried at the next tick.
                }
            }
        }
        lock.sync {
            subscriptionId = id
            heartbeat = task
        }
    }

    private func stopHeartbeat() {
        let task = lock.sync { () -> Task<Void, Never>? in
            let t = heartbeat
            heartbeat = nil
            return t
        }
        task?.cancel()
    }

    private func sendQuietly(path: String, id: String) {
        guard let request = try? makeRequest(path, "POST", [("id", id)]) else { return }
        let connector = self.connector
        Task { _ = try? await connector.send(request) }
    }

    // MARK: notifications

    private func setStatus(_ s: NorbixRealtimeStatus) {
        let list: [@Sendable (NorbixRealtimeStatus) -> Void] = lock.sync {
            _status = s
            return statusHandlers
        }
        list.forEach { $0(s) }
    }

    private func report(_ error: Error) {
        lock.sync { errorHandlers }.forEach { $0(error) }
    }

    private func settleFirstOpen(_ result: Result<Void, Error>) {
        let waiting: CheckedContinuation<Void, Error>? = lock.sync {
            if firstOpenResult == nil { firstOpenResult = result }
            let w = firstOpen
            firstOpen = nil
            return w
        }
        waiting?.resume(with: result)
    }
}

extension NSLock {
    /// `NSLocking.withLock` needs iOS 16 / macOS 13; this package supports older.
    @inline(__always)
    func sync<T>(_ body: () throws -> T) rethrows -> T {
        lock(); defer { unlock() }
        return try body()
    }
}
