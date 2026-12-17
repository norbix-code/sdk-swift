import Foundation
import NorbixCore

/// Client for the Norbix **API** plane (project-scoped data operations).
///
/// Modules are exposed as flat properties — there is no `client.api.database`
/// indirection because this whole package *is* the API plane:
///
/// ```swift
/// import NorbixApi
///
/// let client = try NorbixApiClient(projectId: "proj_123", apiKey: "sk_live_xxx")
/// let orders = try await client.database.find(["collectionName": "orders"])
/// let me = try await client.membership.getCurrentUser()
/// ```
///
/// A custom domain or a local instance overrides `baseUrl`. An install on
/// its own domain that serves project hosts gives a template
/// (`GET /v3/echo` → `apiUrlTemplate`), filled with the project's label:
///
/// ```swift
/// let client = try NorbixApiClient(
///     projectId: "proj_123",
///     apiKey: "sk_live_xxx",
///     baseUrl: "https://{projectHostLabel}.api.customer.com"
/// )
/// ```
///
/// Which host a call uses is `NorbixDefaults.projectApiBaseUrl(_:projectId:)`.
public final class NorbixApiClient: Sendable {
    private let transport: Transport
    /// True when the client owns the base URL (the SDK default) and may
    /// compose a regional variant of it. A user-supplied base URL never gets
    /// a region label; which host its calls use is the project host rule.
    private let managedBaseUrl: Bool

    // Modules — flat, no nested .api namespace.
    public let accessToken: AccessTokenModule
    public let ai: AiModule
    public let apiKeys: ApiKeysModule
    public let auth: AuthModule
    public let code: CodeModule
    public let database: DatabaseModule
    public let echo: EchoModule
    public let files: FilesModule
    public let logs: LogsModule
    public let membership: MembershipModule
    public let payments: PaymentsModule
    public let publicProjects: PublicProjectsModule

    /// Build a client from an existing `NorbixConfig`.
    public init(
        config: NorbixConfig,
        executor: HTTPExecuting = URLSessionHTTPExecutor(),
        logger: NorbixLogger = OSLogger()
    ) {
        // `config.baseUrl` is the address the client has: the SDK default
        // (with the region composed) or the user's value as given. Per call
        // the transport picks the host from it and the current project id
        // (`NorbixDefaults.projectApiBaseUrl`): the project's own host
        // wherever the address serves one (norbix.ai, a `{projectHostLabel}`
        // template, a pasted project host), otherwise the address as given.
        // Browser links (the social sign-in start) use the same host.
        var config = config
        let managed = config.baseUrl == NorbixDefaults.apiBaseUrl
        self.managedBaseUrl = managed
        if managed {
            config.baseUrl = NorbixDefaults.regionalBaseUrl(config.baseUrl, region: config.region)
        }
        let transport = Transport(
            config: config,
            executor: executor,
            logger: logger,
            usesProjectHost: true
        )
        self.transport = transport
        self.accessToken = AccessTokenModule(transport: transport)
        self.ai = AiModule(transport: transport)
        self.apiKeys = ApiKeysModule(transport: transport)
        self.auth = AuthModule(transport: transport)
        self.code = CodeModule(transport: transport)
        self.database = DatabaseModule(transport: transport)
        self.echo = EchoModule(transport: transport)
        self.files = FilesModule(transport: transport)
        self.logs = LogsModule(transport: transport)
        self.membership = MembershipModule(transport: transport)
        self.payments = PaymentsModule(transport: transport)
        self.publicProjects = PublicProjectsModule(transport: transport)
    }

    /// Convenience initializer that mirrors the most common shape.
    /// Reads any unset value from the environment (see `NorbixConfig.fromEnvironment`).
    public convenience init(
        projectId: String? = nil,
        apiKey: String? = nil,
        bearerToken: String? = nil,
        accountId: String? = nil,
        env: String? = nil,
        region: String? = nil,
        language: String? = nil,
        baseUrl: String? = nil,
        version: String? = nil,
        timeout: TimeInterval = NorbixDefaults.timeout,
        defaultHeaders: [String: String] = [:],
        verbose: Bool = false,
        onSessionToken: (@Sendable (String) -> Void)? = nil,
        executor: HTTPExecuting = URLSessionHTTPExecutor(),
        logger: NorbixLogger = OSLogger()
    ) throws {
        let processEnv = ProcessInfo.processInfo.environment

        guard let resolvedProjectId = projectId ?? processEnv["NORBIX_PROJECT_ID"], !resolvedProjectId.isEmpty else {
            throw NorbixError(
                message: "projectId is required (pass it directly or set NORBIX_PROJECT_ID).",
                code: "NORBIX_CONFIG_INVALID"
            )
        }

        let auth: NorbixAuth
        if let token = bearerToken ?? processEnv["NORBIX_BEARER_TOKEN"], !token.isEmpty {
            auth = .bearerToken(token)
        } else if let key = apiKey ?? processEnv["NORBIX_API_KEY"], !key.isEmpty {
            auth = .apiKey(key)
        } else {
            auth = .unauthenticated
        }

        let envVerbose: Bool = {
            guard let raw = processEnv["NORBIX_VERBOSE"]?.lowercased() else { return false }
            return raw == "1" || raw == "true" || raw == "yes"
        }()

        let config = try NorbixConfig(
            projectId: resolvedProjectId,
            accountId: accountId ?? processEnv["NORBIX_ACCOUNT_ID"],
            env: env ?? processEnv["NORBIX_ENV"] ?? "PROD",
            region: region ?? processEnv["NORBIX_REGION"],
            language: language ?? processEnv["NORBIX_LANGUAGE"],
            auth: auth,
            baseUrl: baseUrl ?? processEnv["NORBIX_API_URL"] ?? NorbixDefaults.apiBaseUrl,
            version: version ?? processEnv["NORBIX_API_VERSION"] ?? NorbixDefaults.apiVersion,
            timeout: timeout,
            defaultHeaders: defaultHeaders,
            verbose: verbose || envVerbose,
            onSessionToken: onSessionToken
        )

        self.init(config: config, executor: executor, logger: logger)
    }

    // MARK: - Auth helpers

    /// Logs in with credentials and stores the returned bearer token on the client.
    /// Returns a typed `AuthResponse`.
    /// Sends `rememberMe` (default `false`): the token lives a sliding 12 hours, or 30 days
    /// with `rememberMe: true`, never more than 90 days from sign-in. The server renews a token
    /// in use; the client swaps it in and calls `onSessionToken`.
    ///
    /// A project that asks for an e-mailed code after the password answers the first call
    /// with a `NorbixError` whose `signInCode?.kind` is `.codeNeeded` (`sentTo` is the masked
    /// address): nobody is signed in yet. Call again with the same user name and password
    /// plus `signInCode`. The same call without a code sends a new one. The client never
    /// keeps the password.
    @discardableResult
    public func login(_ credentials: LoginCredentials) async throws -> AuthResponse {
        let auth: AuthResponse = try await transport.send(
            path: "/auth",
            method: "POST",
            request: credentials.requestBody,
            scope: .unauthenticated,
            as: AuthResponse.self
        )
        transport.config.auth = .bearerToken(auth.bearerToken)
        return auth
    }

    public func logout() {
        transport.config.auth = .unauthenticated
    }

    /// A realtime client for the signed-in user: it receives the events a
    /// workflow `sse.publish` step or a trigger's SSE action sends to this
    /// user (and, with `NorbixRealtimeChannel.inApp(projectId)` in
    /// `channels`, the ones sent to everyone). It uses this client's host and
    /// credentials as they are at each connect, so sign the user in first.
    ///
    /// ```swift
    /// let realtime = norbix.realtime()
    /// realtime.on("picture.progress") { event in
    ///     print(event.data["percent"]?.stringValue ?? "")
    /// }
    /// try await realtime.connect()
    /// ```
    public func realtime(
        channels: [String] = [],
        reconnect: NorbixRealtimeReconnect = .standard,
        connector: SseConnecting = URLSessionSseConnector()
    ) -> NorbixRealtimeClient {
        let transport = self.transport
        return NorbixRealtimeClient(
            makeRequest: { path, method, query in try transport.realtimeRequest(path: path, method: method, query: query) },
            channels: channels,
            reconnect: reconnect,
            connector: connector
        )
    }

    public func setBearerToken(_ token: String?) {
        if let token, !token.isEmpty {
            transport.config.auth = .bearerToken(token)
        } else {
            transport.config.auth = .unauthenticated
        }
    }

    public func setApiKey(_ apiKey: String?) {
        if let apiKey, !apiKey.isEmpty {
            transport.config.auth = .apiKey(apiKey)
        } else {
            transport.config.auth = .unauthenticated
        }
    }

    /// Switch the project (and account) for subsequent requests. Wherever
    /// the base URL serves project hosts the calls move to the new project's
    /// own host too: host and `norbix-project-id` header always name the
    /// same project.
    public func setScope(projectId: String, accountId: String? = nil) {
        transport.updateConfig { config in
            config.projectId = projectId
            config.accountId = accountId
        }
    }

    /// Switch the project environment for subsequent requests (`norbix-env`
    /// header). Pass `"PROD"` (or `nil`) to return to production.
    public func setEnv(_ env: String?) {
        transport.config.env = (env?.isEmpty == false) ? env! : "PROD"
    }

    /// Current project environment the client targets (defaults to `"PROD"`).
    public var env: String {
        transport.config.env
    }

    /// Switch the Norbix region for subsequent requests (`nb-region` header,
    /// e.g. `"nb-eu-germany"`). Pass `nil` (or an empty string) to unset —
    /// unlike `setEnv` there is no default region, so no header is sent when
    /// unset. When the client still points at the SDK default base URL, the
    /// regional base URL (`https://{region}.api.norbix.ai`) is (re)composed
    /// under the same rule as construction; a custom base URL gets no region
    /// label. The regional address serves a project id that does not decode
    /// and browser links only: calls of a Norbix project stay on the
    /// project's own host, which has no region label.
    public func setRegion(_ region: String?) {
        let resolved = (region?.isEmpty == false) ? region : nil
        let managed = managedBaseUrl
        transport.updateConfig { config in
            config.region = resolved
            if managed {
                config.baseUrl = NorbixDefaults.regionalBaseUrl(
                    NorbixDefaults.apiBaseUrl,
                    region: resolved
                )
            }
        }
    }

    /// Current Norbix region the client targets, or `nil` when unset.
    public var region: String? {
        transport.config.region
    }

    /// Switch the language for subsequent requests (`Accept-Language`
    /// header, e.g. `"lt"` or `"lt-LT, en;q=0.8"`; sent verbatim). Pass
    /// `nil` (or an empty string) to unset — there is no default language,
    /// so no header is sent when unset and the gateway answers in the
    /// project's default language.
    public func setLanguage(_ language: String?) {
        let resolved = (language?.isEmpty == false) ? language : nil
        transport.updateConfig { config in
            config.language = resolved
        }
    }

    /// Current language (`Accept-Language` value) the client sends, or `nil`
    /// when unset.
    public var language: String? {
        transport.config.language
    }

    public var isAuthenticated: Bool {
        switch transport.config.auth {
        case .apiKey, .bearerToken: return true
        case .unauthenticated: return false
        }
    }
}
