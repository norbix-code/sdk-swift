import Foundation

/// Pluggable HTTP layer. Default implementation is `URLSessionHTTPExecutor`;
/// tests can substitute a mock that records requests. Conforming types must be
/// `Sendable` because the SDK is safe to call from multiple threads.
public protocol HTTPExecuting: Sendable {
    func execute(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public final class URLSessionHTTPExecutor: HTTPExecuting {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func execute(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw NorbixError(message: "Invalid HTTP response", code: "NORBIX_NETWORK_ERROR")
        }
        return (data, http)
    }
}

public struct LoginCredentials: Sendable {
    public let userName: String
    public let password: String
    public let provider: String
    /// "Remember me". `true`: the session lives a sliding 30 days; `false`
    /// (the default): a sliding 12 hours. Never more than 90 days from
    /// sign-in. The server renews a token in use (see
    /// `NorbixConfig.onSessionToken`).
    public let rememberMe: Bool
    /// The 6-digit code of the second sign-in step, for a project that asks
    /// for an e-mailed code after the password. The first call (no code)
    /// throws a `NorbixError` whose `signInCode?.kind` is `.codeNeeded`; send
    /// the same user name and password again with the code. Sent as
    /// `meta.signInCode`; `nil` or empty sends nothing.
    public let signInCode: String?

    public init(
        userName: String,
        password: String,
        provider: String = "credentials",
        rememberMe: Bool = false,
        signInCode: String? = nil
    ) {
        self.userName = userName
        self.password = password
        self.provider = provider
        self.rememberMe = rememberMe
        self.signInCode = signInCode
    }

    /// The `POST /auth` body. Without a code it is the same four fields as
    /// before; with one, the code travels in `meta`.
    package var requestBody: [String: Any] {
        var body: [String: Any] = [
            "userName": userName,
            "password": password,
            "provider": provider,
            "rememberMe": rememberMe
        ]
        if let signInCode, !signInCode.isEmpty {
            body["meta"] = ["signInCode": signInCode]
        }
        return body
    }
}

/// The response header that carries a renewed bearer token (sessions, D18).
public let norbixSessionTokenHeader = "norbix-session-token"

/// Internal HTTP transport used by every module.
///
/// Each Norbix client (API or Hub) owns one `Transport` configured with a single
/// `baseUrl`. Modules call `send(...)` to dispatch a request — they don't pick
/// a target.
///
/// `Transport` is thread-safe: all access to its mutable `config` goes through
/// an internal lock. The public API stays synchronous (we deliberately did not
/// convert `Transport` into an `actor`, because that would force every client
/// setter — `setApiKey`, `setBearerToken`, etc. — to become `async`. The
/// lock-based approach matches what URLSession, Stripe-iOS, and Firebase do
/// internally.) The `@unchecked Sendable` conformance is correct because
/// access to `_config` is fully synchronized.
public final class Transport: @unchecked Sendable {
    private let lock = NSLock()
    private var _config: NorbixConfig
    private let executor: HTTPExecuting
    private let logger: NorbixLogger
    /// True for an API client: every call goes to the host
    /// `NorbixDefaults.projectApiBaseUrl` picks from `config.baseUrl` and the
    /// project id of that call (the project's own host wherever the address
    /// serves one, otherwise the address as given). Browser links (the social
    /// sign-in start) use the same host. False for the Hub, whose address is
    /// used as given.
    private let usesProjectHost: Bool

    /// Thread-safe snapshot/replacement of the active config.
    public var config: NorbixConfig {
        get {
            lock.lock(); defer { lock.unlock() }
            return _config
        }
        set {
            lock.lock(); defer { lock.unlock() }
            _config = newValue
        }
    }

    /// Atomically read-modify-write the config. Use this when you need to
    /// change one field without racing against another writer.
    public func updateConfig(_ mutate: (inout NorbixConfig) -> Void) {
        lock.lock(); defer { lock.unlock() }
        mutate(&_config)
    }

    public init(
        config: NorbixConfig,
        executor: HTTPExecuting = URLSessionHTTPExecutor(),
        logger: NorbixLogger = OSLogger(),
        usesProjectHost: Bool = false
    ) {
        self._config = config
        self.executor = executor
        self.logger = logger
        self.usesProjectHost = usesProjectHost
        // Always-on init line, even when verbose is off. Auth is never logged.
        logger.log(NorbixLogEvent(
            level: .info,
            message: "Norbix client initialized",
            metadata: [
                "baseUrl": config.baseUrl,
                "projectId": config.projectId,
                "accountId": config.accountId ?? "",
                "version": config.version,
                "verbose": String(config.verbose)
            ]
        ))
    }

    /// Untyped variant — returns the parsed JSON value (`[String: Any]`,
    /// `[Any]`, `Int`, etc.) or `nil` when the server returned an empty body.
    /// Useful as a fallback when the response shape is not known up front.
    public func send(
        path: String,
        method: String,
        request: [String: Any] = [:],
        scope: NorbixScope = .project,
        timeout: TimeInterval? = nil,
        bearerToken: String? = nil,
        env: String? = nil,
        region: String? = nil,
        language: String? = nil
    ) async throws -> Any? {
        let data = try await performRequest(
            path: path, method: method, request: request,
            scope: scope, timeout: timeout, bearerToken: bearerToken, env: env,
            region: region, language: language
        )
        if data.isEmpty { return nil }
        // A 2xx does not mean the call worked: the gateway answers a business
        // refusal with HTTP 200 and responseStatus.isSuccess = false, and that
        // is a failure the caller must see (10b-files, issue #67). File
        // content goes through downloadData, which never reaches this line.
        if NorbixError.saysItFailed(data: data) {
            throw NorbixError.fromHTTPResponse(status: 200, data: data)
        }
        return try? JSONSerialization.jsonObject(with: data)
    }

    /// Typed variant — decodes the response body into the supplied `Decodable`
    /// type. Use this for a typed UX:
    ///
    /// ```swift
    /// struct Order: Codable { let id: String; let total: Decimal }
    /// let page: Page<Order> = try await transport.send(
    ///     path: "/{version}/database/collections/{collectionName}",
    ///     method: "GET",
    ///     request: ["collectionName": "orders"],
    ///     as: Page<Order>.self
    /// )
    /// ```
    public func send<T: Decodable>(
        path: String,
        method: String,
        request: [String: Any] = [:],
        scope: NorbixScope = .project,
        timeout: TimeInterval? = nil,
        bearerToken: String? = nil,
        env: String? = nil,
        region: String? = nil,
        language: String? = nil,
        as type: T.Type,
        decoder: JSONDecoder = .norbixDefault
    ) async throws -> T {
        let data = try await performRequest(
            path: path, method: method, request: request,
            scope: scope, timeout: timeout, bearerToken: bearerToken, env: env,
            region: region, language: language
        )
        // Same rule as the untyped variant: a 200 the gateway marked as failed
        // is a failure, not a value to decode (10b-files, issue #67).
        if NorbixError.saysItFailed(data: data) {
            throw NorbixError.fromHTTPResponse(status: 200, data: data)
        }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw NorbixError(
                message: "Failed to decode \(T.self): \(error.localizedDescription)",
                code: "NORBIX_DECODE_ERROR",
                rawBody: String(data: data, encoding: .utf8)
            )
        }
    }

    /// Binary variant — returns the raw response body without parsing JSON.
    /// Use for file downloads and any other non-JSON payload.
    public func downloadData(
        path: String,
        method: String = "GET",
        request: [String: Any] = [:],
        scope: NorbixScope = .project,
        timeout: TimeInterval? = nil,
        bearerToken: String? = nil,
        env: String? = nil,
        region: String? = nil,
        language: String? = nil
    ) async throws -> Data {
        try await performRequest(
            path: path, method: method, request: request,
            scope: scope, timeout: timeout, bearerToken: bearerToken, env: env,
            region: region, language: language
        )
    }

    /// Raw variant — returns the whole answer: status, headers and the
    /// untouched body.
    ///
    /// Same credentials, environment and region headers as `send`, and the
    /// same `NorbixError` for any status of 400 or more, but nothing is
    /// parsed. Use it when a header of the answer matters — the
    /// `Mcp-Session-Id` the MCP endpoint issues on `initialize` — or when the
    /// body may be an SSE stream instead of JSON. `body` is sent as is
    /// (`application/json`); `query` fills path tokens and the query string;
    /// `headers` are set last and win.
    public func sendRaw(
        path: String,
        method: String,
        body: Data? = nil,
        query: [String: Any] = [:],
        headers: [String: String] = [:],
        scope: NorbixScope = .project,
        accept: String = "application/json",
        timeout: TimeInterval? = nil,
        bearerToken: String? = nil
    ) async throws -> NorbixRawResponse {
        let (data, response) = try await performRequestFull(
            path: path, method: method, request: query,
            scope: scope, timeout: timeout, bearerToken: bearerToken,
            accept: accept, extraHeaders: headers,
            rawBody: body ?? (method.uppercased() == "GET" || method.uppercased() == "DELETE" ? nil : Data())
        )
        var out: [String: String] = [:]
        for (k, v) in response.allHeaderFields {
            if let key = k as? String { out[key] = "\(v)" }
        }
        return NorbixRawResponse(statusCode: response.statusCode, headers: out, body: data)
    }

    /// Shared request pipeline — builds the URLRequest, runs it, and returns
    /// the raw response body on success or throws `NorbixError` on failure.
    private func performRequest(
        path: String,
        method: String,
        request: [String: Any],
        scope: NorbixScope,
        timeout: TimeInterval?,
        bearerToken: String?,
        env: String? = nil,
        region: String? = nil,
        language: String? = nil
    ) async throws -> Data {
        try await performRequestFull(
            path: path, method: method, request: request,
            scope: scope, timeout: timeout, bearerToken: bearerToken, env: env,
            region: region, language: language
        ).0
    }

    /// The pipeline itself. [extraHeaders] are set last and win; [rawBody],
    /// when given, is sent as is instead of a JSON body built from [request]
    /// (then [request] only fills the path and, for any verb, the query).
    private func performRequestFull(
        path: String,
        method: String,
        request: [String: Any],
        scope: NorbixScope,
        timeout: TimeInterval?,
        bearerToken: String?,
        env: String? = nil,
        region: String? = nil,
        language: String? = nil,
        accept: String = "application/json",
        extraHeaders: [String: String] = [:],
        rawBody: Data? = nil
    ) async throws -> (Data, HTTPURLResponse) {
        // Take one consistent snapshot of the config for this request — avoids
        // the request seeing a half-mutated state if another thread calls
        // setApiKey/setBearerToken concurrently.
        let snapshot = self.config

        if scope == .account && snapshot.accountId == nil {
            throw NorbixError(
                message: "This endpoint is account-scoped. Configure accountId on the client.",
                code: "NORBIX_ACCOUNT_SCOPE_REQUIRED"
            )
        }

        // The project's own host, from the same snapshot as the
        // `norbix-project-id` header below: host and header always name the
        // same project, also right after `setScope`. A project id that does
        // not decode keeps the shared address.
        let baseUrl = usesProjectHost
            ? NorbixDefaults.projectApiBaseUrl(snapshot.baseUrl, projectId: snapshot.projectId).project
            : snapshot.baseUrl

        let built = try buildUrlAndBody(
            baseUrl: baseUrl,
            path: path,
            // A raw body never comes from [request], so its leftovers go to
            // the query, as for a GET.
            method: rawBody == nil ? method : "GET",
            version: snapshot.version,
            request: request
        )

        guard let url = URL(string: built.url) else {
            throw NorbixError(message: "Invalid URL", code: "NORBIX_NETWORK_ERROR")
        }

        var httpRequest = URLRequest(url: url)
        httpRequest.httpMethod = method
        httpRequest.timeoutInterval = timeout ?? snapshot.timeout
        httpRequest.setValue(accept, forHTTPHeaderField: "Accept")
        for (k, v) in snapshot.defaultHeaders {
            httpRequest.setValue(v, forHTTPHeaderField: k)
        }

        // The stored bearer token, when this request carries it: the only
        // token a renewed one (`norbix-session-token`) may replace. Never an
        // API key and never a per-call token.
        var sentStoredToken: String?
        if scope != .unauthenticated, bearerToken == nil, case .bearerToken(let stored) = snapshot.auth {
            sentStoredToken = stored
        }

        if scope == .optional {
            // Auth is sent when the client has a token, never required — the
            // signed notification preview links open with the hash alone.
            if let token = bearerToken ?? Transport.token(from: snapshot.auth) {
                httpRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            }
        } else if scope != .unauthenticated {
            let token = bearerToken ?? Transport.token(from: snapshot.auth)
            guard let resolvedToken = token else {
                throw NorbixError(
                    message: "Not authenticated. Set apiKey or bearerToken.",
                    code: "NORBIX_NOT_AUTHENTICATED"
                )
            }
            httpRequest.setValue("Bearer \(resolvedToken)", forHTTPHeaderField: "Authorization")
        }

        // Project and account scope. The gateway reads the caller's project
        // id only from `norbix-project-id` and the account id only from
        // `norbix-account-id` (the old `X-CM-ProjectId` / `X-CM-AccountId`
        // names are not read), so each is sent under that name, and only
        // when set — like the TypeScript SDK.
        if !snapshot.projectId.isEmpty {
            httpRequest.setValue(snapshot.projectId, forHTTPHeaderField: "norbix-project-id")
        }
        if let accountId = snapshot.accountId, !accountId.isEmpty {
            httpRequest.setValue(accountId, forHTTPHeaderField: "norbix-account-id")
        }

        // Environment selector: per-call override wins over the client default.
        // "PROD" is the backend default, so the header is omitted for it.
        let resolvedEnv = env ?? snapshot.env
        if !resolvedEnv.isEmpty && resolvedEnv != "PROD" {
            httpRequest.setValue(resolvedEnv, forHTTPHeaderField: "norbix-env")
        }

        // Region selector: per-call override wins over the client default.
        // There is no default region, so the header is sent only when
        // resolved. A per-call region only sets the header — it never
        // changes the request URL (the regional base URL is composed at the
        // client level, and a project host carries no region label).
        let resolvedRegion = region ?? snapshot.region
        if let resolvedRegion, !resolvedRegion.isEmpty {
            httpRequest.setValue(resolvedRegion, forHTTPHeaderField: "nb-region")
        }

        // Language selector: per-call override wins over the client default.
        // There is no default language, so `Accept-Language` is sent only
        // when resolved, verbatim (q-values are honoured by the gateway; the
        // project default applies when nothing matches). The gateway's old
        // `cultureCode` field and `CultureCode` / `norbix-language` headers
        // are gone — this header is the only language input.
        let resolvedLanguage = language ?? snapshot.language
        if let resolvedLanguage, !resolvedLanguage.isEmpty {
            httpRequest.setValue(resolvedLanguage, forHTTPHeaderField: "Accept-Language")
        }

        if let body = built.body {
            httpRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
            httpRequest.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        if let rawBody {
            httpRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
            httpRequest.httpBody = rawBody
        }
        for (k, v) in extraHeaders {
            httpRequest.setValue(v, forHTTPHeaderField: k)
        }

        // An Idempotency-Key is sent only when the CALLER supplies one (per
        // call or in defaultHeaders); the SDK does not invent one. Only then
        // may a POST / PATCH be retried — the gateway de-duplicates by key on
        // the endpoints marked idempotent, and a random key per call protects
        // nothing on the others.
        let callerSuppliedIdempotencyKey =
            httpRequest.value(forHTTPHeaderField: "Idempotency-Key") != nil

        return try await runWithRetry(
            httpRequest: httpRequest,
            method: method,
            url: built.url,
            policy: snapshot.retryPolicy,
            callerSuppliedIdempotencyKey: callerSuppliedIdempotencyKey,
            verbose: snapshot.verbose,
            verboseBody: built.body,
            sentStoredToken: sentStoredToken
        )
    }

    /// Sessions (D18): an answer to a request that carried the stored bearer
    /// token may bring a renewed one in `norbix-session-token`. Swap it in
    /// and tell the app. Never for an API key, a per-call token, or a token
    /// that was replaced while the request was in flight; an empty value is
    /// ignored. The token is never logged.
    private func takeSessionToken(_ response: HTTPURLResponse, sentStoredToken: String?) {
        guard let sent = sentStoredToken,
              let renewed = response.value(forHTTPHeaderField: norbixSessionTokenHeader)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !renewed.isEmpty, renewed != sent else { return }
        var callback: (@Sendable (String) -> Void)?
        updateConfig { config in
            guard case .bearerToken(let current) = config.auth, current == sent else { return }
            config.auth = .bearerToken(renewed)
            callback = config.onSessionToken
        }
        // Outside the lock: the callback may call back into the client.
        callback?(renewed)
    }

    /// The retry loop. Pure function over a built `URLRequest`.
    private func runWithRetry(
        httpRequest: URLRequest,
        method: String,
        url: String,
        policy: RetryPolicy,
        callerSuppliedIdempotencyKey: Bool,
        verbose: Bool,
        verboseBody: [String: Any]?,
        sentStoredToken: String? = nil
    ) async throws -> (Data, HTTPURLResponse) {
        var attempt = 0
        while true {
            if verbose {
                logger.log(NorbixLogEvent(
                    level: .debug,
                    message: attempt == 0
                        ? "→ \(method) \(url)"
                        : "→ retry #\(attempt) \(method) \(url)",
                    metadata: verboseRequestMetadata(body: verboseBody)
                ))
            }

            let started = Date()
            do {
                let (data, response) = try await executor.execute(httpRequest)
                takeSessionToken(response, sentStoredToken: sentStoredToken)
                let durationMs = Int(Date().timeIntervalSince(started) * 1000)

                if response.statusCode >= 400 {
                    let retryAfterHeader = response.value(forHTTPHeaderField: "Retry-After")
                    let retryable = policy.isRetryable(
                        status: response.statusCode,
                        method: method,
                        callerSuppliedIdempotencyKey: callerSuppliedIdempotencyKey
                    )
                    if retryable, attempt < policy.maxRetries {
                        let retryAfter = parseRetryAfter(retryAfterHeader)
                        attempt += 1
                        let delay = policy.delay(forAttempt: attempt, retryAfter: retryAfter)
                        logger.log(NorbixLogEvent(
                            level: .warning,
                            message: "retrying \(method) \(url)",
                            metadata: [
                                "attempt": String(attempt),
                                "of": String(policy.maxRetries),
                                "afterMs": String(Int(delay * 1000)),
                                "status": String(response.statusCode)
                            ]
                        ))
                        try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                        continue
                    }
                    let error = NorbixError.fromHTTPResponse(
                        status: response.statusCode,
                        data: data,
                        retryAfterSeconds: NorbixError.retryAfterSeconds(from: retryAfterHeader)
                    )
                    logger.log(NorbixLogEvent(
                        level: .error,
                        message: "✗ \(method) \(url) failed",
                        metadata: [
                            "status": String(response.statusCode),
                            "code": error.code,
                            "durationMs": String(durationMs),
                            "attempts": String(attempt + 1)
                        ]
                    ))
                    throw error
                }

                if verbose {
                    logger.log(NorbixLogEvent(
                        level: .debug,
                        message: "← \(method) \(url)",
                        metadata: [
                            "status": String(response.statusCode),
                            "durationMs": String(durationMs),
                            "bytes": String(data.count),
                            "attempts": String(attempt + 1)
                        ]
                    ))
                }
                return (data, response)
            } catch let error as NorbixError {
                throw error
            } catch {
                // Network-level failure — retry if the method allows it.
                if attempt < policy.maxRetries,
                   policy.allowsRetry(
                       method: method,
                       callerSuppliedIdempotencyKey: callerSuppliedIdempotencyKey
                   ) {
                    attempt += 1
                    let delay = policy.delay(forAttempt: attempt)
                    logger.log(NorbixLogEvent(
                        level: .warning,
                        message: "retrying \(method) \(url) after network error",
                        metadata: [
                            "attempt": String(attempt),
                            "afterMs": String(Int(delay * 1000)),
                            "error": error.localizedDescription
                        ]
                    ))
                    try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                    continue
                }
                logger.log(NorbixLogEvent(
                    level: .error,
                    message: "✗ \(method) \(url) network error: \(error.localizedDescription)"
                ))
                throw NorbixError(message: error.localizedDescription, code: "NORBIX_NETWORK_ERROR")
            }
        }
    }

    /// Parse a `Retry-After` header value. Spec says it can be a number of
    /// seconds, or an HTTP-date. We only support the number-of-seconds form
    /// here — the HTTP-date form is rare in modern APIs.
    private func parseRetryAfter(_ raw: String?) -> TimeInterval? {
        guard let raw, let secs = Double(raw.trimmingCharacters(in: .whitespaces)) else {
            return nil
        }
        return secs
    }

    private func verboseRequestMetadata(body: [String: Any]?) -> [String: String] {
        var meta: [String: String] = [:]
        if let body {
            let redacted = NorbixLogRedaction.redactedBody(body)
            if let data = try? JSONSerialization.data(withJSONObject: redacted),
               let s = String(data: data, encoding: .utf8) {
                meta["body"] = s
            }
        }
        return meta
    }

    /// A request for one of the realtime routes (`/event-stream`,
    /// `/event-heartbeat`, `/event-unregister`). They are not versioned. The
    /// host, the credentials and the project / env / region headers come from
    /// the config as it is NOW, like every call, so a renewed token is used on
    /// the next connect and heartbeat.
    public func realtimeRequest(path: String, method: String = "GET", query: [(String, String)] = []) throws -> URLRequest {
        let snapshot = self.config
        let baseUrl = usesProjectHost
            ? NorbixDefaults.projectApiBaseUrl(snapshot.baseUrl, projectId: snapshot.projectId).project
            : snapshot.baseUrl
        let trimmed = baseUrl.hasSuffix("/") ? String(baseUrl.dropLast()) : baseUrl
        guard var components = URLComponents(string: trimmed + path) else {
            throw NorbixError(message: "Invalid URL", code: "NORBIX_NETWORK_ERROR")
        }
        if !query.isEmpty {
            components.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        }
        guard let url = components.url else {
            throw NorbixError(message: "Invalid URL", code: "NORBIX_NETWORK_ERROR")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        for (k, v) in snapshot.defaultHeaders {
            request.setValue(v, forHTTPHeaderField: k)
        }
        guard let token = Transport.token(from: snapshot.auth) else {
            throw NorbixError(
                message: "Not authenticated. Sign the user in (or set a bearer token) before opening the realtime stream.",
                code: "NORBIX_NOT_AUTHENTICATED"
            )
        }
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if !snapshot.projectId.isEmpty {
            request.setValue(snapshot.projectId, forHTTPHeaderField: "norbix-project-id")
        }
        if let accountId = snapshot.accountId, !accountId.isEmpty {
            request.setValue(accountId, forHTTPHeaderField: "norbix-account-id")
        }
        if !snapshot.env.isEmpty && snapshot.env != "PROD" {
            request.setValue(snapshot.env, forHTTPHeaderField: "norbix-env")
        }
        if let region = snapshot.region, !region.isEmpty {
            request.setValue(region, forHTTPHeaderField: "nb-region")
        }
        return request
    }

    /// Bearer token wins over API key when both are configured.
    private static func token(from auth: NorbixAuth) -> String? {
        switch auth {
        case .bearerToken(let token): return token
        case .apiKey(let key): return key
        case .unauthenticated: return nil
        }
    }

    /// The full URL of a `GET` route that a browser navigates to (a link or a
    /// redirect, not a call). It is on the same host as the API calls: the
    /// project's own host (`https://pr-<hex>.api.<domain>`) wherever the
    /// address serves one, otherwise the address as given. The social sign-in
    /// start must run there: the provider's callback and the start's cookie
    /// belong to that host, and the shared host (`api.norbix.ai`, one region)
    /// refuses a project processed in another region with
    /// `CM-ERRORS-PROJECTS-040` before the start runs.
    /// A navigation carries no headers, so the project
    /// id and a non-PROD env go into the query (`?projectId=…&env=…`), followed
    /// by `query` in order; `nil` values are left out. `env` overrides the
    /// client's env for this link. Path values and query values are
    /// percent-encoded (RFC 3986 unreserved characters stay).
    public func navigationUrl(
        path: String,
        pathParams: [String: String] = [:],
        query: [(String, String?)] = [],
        env: String? = nil
    ) -> String {
        let snapshot = config
        var normalizedPath = path.replacingOccurrences(of: "{version}", with: snapshot.version)
        for (key, value) in pathParams {
            normalizedPath = normalizedPath.replacingOccurrences(of: "{\(key)}", with: Self.percentEncode(value))
        }
        let base = usesProjectHost
            ? NorbixDefaults.projectApiBaseUrl(snapshot.baseUrl, projectId: snapshot.projectId).project
            : snapshot.baseUrl
        let root = base.hasSuffix("/") ? String(base.dropLast()) : base
        var items: [(String, String?)] = [("projectId", snapshot.projectId.isEmpty ? nil : snapshot.projectId)]
        let resolvedEnv = env ?? snapshot.env
        if !resolvedEnv.isEmpty && resolvedEnv != "PROD" { items.append(("env", resolvedEnv)) }
        items.append(contentsOf: query)
        let encoded = items
            .compactMap { key, value in value.map { "\(Self.percentEncode(key))=\(Self.percentEncode($0))" } }
            .joined(separator: "&")
        return encoded.isEmpty ? "\(root)\(normalizedPath)" : "\(root)\(normalizedPath)?\(encoded)"
    }

    private static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    private static func percentEncode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? value
    }

    private func buildUrlAndBody(
        baseUrl: String,
        path: String,
        method: String,
        version: String,
        request: [String: Any]
    ) throws -> (url: String, body: [String: Any]?) {
        var normalizedPath = path.replacingOccurrences(of: "{version}", with: version)
        var consumed = Set<String>()

        let tokenPattern = #"\{([^/\{\}]+)\}"#
        let regex = try NSRegularExpression(pattern: tokenPattern)
        let matches = regex.matches(in: normalizedPath, range: NSRange(normalizedPath.startIndex..., in: normalizedPath))
        for match in matches.reversed() {
            guard let tokenRange = Range(match.range(at: 1), in: normalizedPath) else { continue }
            let token = String(normalizedPath[tokenRange])
            let kv = lookupCaseInsensitive(request, key: token)
            guard let value = kv.value else {
                throw NorbixError(
                    message: "Missing path parameter '\(token)' for path \(path)",
                    code: "NORBIX_MISSING_PATH_PARAM"
                )
            }
            if let key = kv.key { consumed.insert(key) }
            guard let fullRange = Range(match.range(at: 0), in: normalizedPath) else { continue }
            normalizedPath.replaceSubrange(fullRange, with: "\(value)")
        }

        let remaining = request.filter { !consumed.contains($0.key) }
        let root = baseUrl.hasSuffix("/") ? String(baseUrl.dropLast()) : baseUrl
        let finalPath = normalizedPath.hasPrefix("/") ? normalizedPath : "/\(normalizedPath)"
        let url = "\(root)\(finalPath)"

        if method == "GET" || method == "DELETE" {
            // An empty queryItems array still makes URLComponents emit a bare
            // "?", so only build a query when there is something to send.
            guard !remaining.isEmpty else { return (url, nil) }
            var components = URLComponents(string: url)
            components?.queryItems = remaining.flatMap { key, value in
                if let array = value as? [Any] {
                    return array.map { URLQueryItem(name: key, value: "\($0)") }
                }
                return [URLQueryItem(name: key, value: "\(value)")]
            }
            return (components?.url?.absoluteString ?? url, nil)
        }
        return (url, remaining.isEmpty ? nil : remaining)
    }

    private func lookupCaseInsensitive(
        _ values: [String: Any],
        key: String
    ) -> (key: String?, value: Any?) {
        if let direct = values[key] { return (key, direct) }
        let lowered = key.lowercased()
        for (k, v) in values where k.lowercased() == lowered {
            return (k, v)
        }
        return (nil, nil)
    }
}

/// A whole HTTP answer, as `Transport.sendRaw` returns it.
public struct NorbixRawResponse: Sendable {
    public let statusCode: Int
    public let headers: [String: String]
    public let body: Data

    public init(statusCode: Int, headers: [String: String], body: Data) {
        self.statusCode = statusCode
        self.headers = headers
        self.body = body
    }

    /// A header of the answer, matched without regard to case.
    public func header(_ name: String) -> String? {
        headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }
}
