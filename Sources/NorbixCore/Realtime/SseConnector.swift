import Foundation

/// An open stream: its HTTP status, and (when 2xx) the body as it arrives.
public struct SseOpenedStream: Sendable {
    public let status: Int
    /// The body chunks. For a non-2xx status: the whole error body, then the end.
    public let body: AsyncThrowingStream<Data, Error>
    /// Stops the request.
    public let cancel: @Sendable () -> Void

    public init(status: Int, body: AsyncThrowingStream<Data, Error>, cancel: @escaping @Sendable () -> Void) {
        self.status = status
        self.body = body
        self.cancel = cancel
    }
}

/// The network seam of `NorbixRealtimeClient`: opens the event stream and
/// sends the small heartbeat / unregister calls. Tests replace it.
public protocol SseConnecting: Sendable {
    /// Opens `request` and returns once the response headers arrived.
    func open(_ request: URLRequest) async throws -> SseOpenedStream
    /// A short call (heartbeat, unregister); returns the HTTP status.
    func send(_ request: URLRequest) async throws -> Int
}

/// `URLSession` implementation. Uses a data delegate rather than
/// `URLSession.bytes(for:)`, so it runs on every OS the package supports
/// (iOS 14, macOS 12, tvOS 14, watchOS 7, visionOS 1). No timeout applies to
/// the open stream: the gateway sends a keep-alive and the client reconnects.
public final class URLSessionSseConnector: NSObject, SseConnecting, @unchecked Sendable {
    private let configuration: URLSessionConfiguration
    private let shortCalls: URLSession

    public init(configuration: URLSessionConfiguration = .default) {
        let streaming = configuration.copy() as! URLSessionConfiguration
        streaming.timeoutIntervalForRequest = 24 * 60 * 60
        streaming.timeoutIntervalForResource = 7 * 24 * 60 * 60
        streaming.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.configuration = streaming
        self.shortCalls = URLSession(configuration: configuration)
        super.init()
    }

    public func open(_ request: URLRequest) async throws -> SseOpenedStream {
        let delegate = StreamDelegate()
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        let task = session.dataTask(with: request)
        let cancel: @Sendable () -> Void = {
            task.cancel()
            session.invalidateAndCancel()
        }
        return try await withTaskCancellationHandler {
            let status = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Int, Error>) in
                delegate.start(onResponse: continuation)
                task.resume()
            }
            return SseOpenedStream(status: status, body: delegate.body, cancel: cancel)
        } onCancel: {
            cancel()
        }
    }

    public func send(_ request: URLRequest) async throws -> Int {
        let (_, response) = try await shortCalls.data(for: request)
        return (response as? HTTPURLResponse)?.statusCode ?? 0
    }

    private final class StreamDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private let lock = NSLock()
        private var onResponse: CheckedContinuation<Int, Error>?
        private var continuation: AsyncThrowingStream<Data, Error>.Continuation?
        let body: AsyncThrowingStream<Data, Error>

        override init() {
            var c: AsyncThrowingStream<Data, Error>.Continuation?
            body = AsyncThrowingStream(bufferingPolicy: .unbounded) { c = $0 }
            continuation = c
            super.init()
        }

        func start(onResponse: CheckedContinuation<Int, Error>) {
            lock.lock(); self.onResponse = onResponse; lock.unlock()
        }

        private func takeResponse() -> CheckedContinuation<Int, Error>? {
            lock.lock(); defer { lock.unlock() }
            let r = onResponse
            onResponse = nil
            return r
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            completionHandler(.allow)
            takeResponse()?.resume(returning: (response as? HTTPURLResponse)?.statusCode ?? 0)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            continuation?.yield(data)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            if let error {
                takeResponse()?.resume(throwing: error)
                continuation?.finish(throwing: error)
            } else {
                takeResponse()?.resume(returning: (task.response as? HTTPURLResponse)?.statusCode ?? 0)
                continuation?.finish()
            }
            session.finishTasksAndInvalidate()
        }
    }
}
