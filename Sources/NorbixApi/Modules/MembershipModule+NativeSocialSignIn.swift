import Foundation
import NorbixCore
#if canImport(CryptoKit)
import CryptoKit
#endif

// MARK: - Social sign-in for native apps (iOS, macOS, …): the begin / complete pair

/// What `beginNativeSocialSignIn` gives: the start URL to open in the system
/// browser auth session (`ASWebAuthenticationSession`, never a `WKWebView`)
/// and the PKCE verifier to keep in memory until `completeNativeSocialSignIn`.
public struct NativeSocialSignInStart: Sendable, Equatable {
    /// The start on the project's own API host:
    /// `…/v3/membership/auth/social/{provider}?projectId=…[&env=…]&returnUrl=…&codeChallenge=…`.
    public let url: URL
    /// The PKCE (S256) verifier. Keep it in memory, never in a URL or on disk.
    public let codeVerifier: String
    /// The provider the start was built for (google, apple, microsoft, github,
    /// facebook, x or okta).
    public let provider: String
    /// The app link given to `beginNativeSocialSignIn`: the gateway sends the
    /// user back here.
    public let returnUrl: String
    /// The environment given to `beginNativeSocialSignIn` (`nil`: the client's).
    public let env: String?

    public init(url: URL, codeVerifier: String, provider: String, returnUrl: String, env: String? = nil) {
        self.url = url
        self.codeVerifier = codeVerifier
        self.provider = provider
        self.returnUrl = returnUrl
        self.env = env
    }
}

/// The values the gateway puts on the app's `returnUrl` when it sends the
/// user back: `?code=…&provider=…` after a sign-in, `&intent=link` after a
/// link start, `?error=merge_required&provider=…&ticket=…&email=…` for the
/// merge step, or `?error=…`.
public struct SocialSignInReturn: Sendable, Equatable {
    public let code: String?
    public let provider: String?
    public let intent: String?
    /// `access_denied` (or another provider error), `merge_required` (with
    /// `ticket`), `email_in_use`, `invite_only`, `user_blocked`,
    /// `state_mismatch`, `return_url_not_allowed`, `provider_not_available`,
    /// `integration_not_configured`, `provider_error`, `account_not_ready`,
    /// `no_users_database`, `sign_in_refused` or `no_code`.
    public let error: String?
    /// The merge ticket of a `merge_required` return (5 minutes, 5 password
    /// tries): ask for the existing account's password and call
    /// `mergeSocialSignIn`. `nil` for every other return.
    public let ticket: String?
    /// The existing account's e-mail, masked (`o***@example.com`), on a
    /// `merge_required` return: shown to the person, never the full address.
    public let email: String?

    /// True when the code is a link code (`intent=link`): finish it with
    /// `linkIdentity`, not with the sign-in exchange.
    public var isLink: Bool { intent == "link" }

    /// True when the gateway asks for the merge step (`error=merge_required`
    /// with a `ticket` and a `provider`): the provider proved an e-mail that a
    /// password account of the project has but never verified.
    public var isMergeRequired: Bool { error == "merge_required" && ticket != nil && provider != nil }

    public init(
        code: String? = nil, provider: String? = nil, intent: String? = nil, error: String? = nil,
        ticket: String? = nil, email: String? = nil
    ) {
        self.code = code
        self.provider = provider
        self.intent = intent
        self.error = error
        self.ticket = ticket
        self.email = email
    }

    /// Reads `code`, `provider`, `intent`, `error`, `ticket` and `email` from
    /// the query of the callback URL (an app scheme such as
    /// `com.example.app://auth/callback?…` or a universal link). Empty values
    /// count as missing. Never throws.
    public static func parse(_ callbackUrl: URL) -> SocialSignInReturn {
        let items = URLComponents(url: callbackUrl, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? {
            guard let v = items.first(where: { $0.name == name })?.value, !v.isEmpty else { return nil }
            return v
        }
        return SocialSignInReturn(
            code: value("code"), provider: value("provider"), intent: value("intent"), error: value("error"),
            ticket: value("ticket"), email: value("email")
        )
    }
}

/// What `completeNativeSocialSignIn` answers.
public enum SocialSignInResult: Sendable, Equatable {
    /// The code was traded: the client now uses `auth.bearerToken` (as after
    /// `login`). `auth.expiration` is the exchange's `expiresAt`.
    case signedIn(provider: String, auth: AuthResponse)
    /// The callback carried a link code (`intent=link`). Nothing was called:
    /// finish it with `linkIdentity(["userId": …, "code": code, "codeVerifier": …])`
    /// as the same signed-in user.
    case linkCode(provider: String, code: String)
    /// The merge step (`error=merge_required`): the provider proved an e-mail
    /// that a password account of the project has but never verified. Nothing
    /// was called. Ask for that account's password (`email` is masked) and
    /// call `mergeSocialSignIn(provider, ticket:, password:, codeVerifier:)`
    /// with the `codeVerifier` handed back here — it is the start's PKCE
    /// verifier, and the gateway needs it. The ticket lives 5 minutes and
    /// allows 5 password tries.
    case mergeRequired(provider: String, ticket: String, email: String?, codeVerifier: String)
    /// The callback carried `error=…` (or no code: `no_code`). Nothing was called.
    case failed(error: String, provider: String?)
}

/// The exchange answer (`SocialSignInTokenResponse`): `expiresAt`, not the
/// `expiration` of the password sign-in, so it is read here and mapped to
/// `AuthResponse`. A date that does not parse is left out, never a failure.
/// The code exchange and the ID-token sign-in answer the same shape.
struct SocialSignInTokenAnswer: Decodable {
    let bearerToken: String
    let userId: String?
    let displayName: String?
    let expiresAt: Date?
    let credentialVersion: String?

    enum CodingKeys: String, CodingKey { case bearerToken, userId, displayName, expiresAt, meta }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bearerToken = try c.decode(String.self, forKey: .bearerToken)
        userId = try c.decodeIfPresent(String.self, forKey: .userId)
        displayName = try c.decodeIfPresent(String.self, forKey: .displayName)
        expiresAt = (try? c.decodeIfPresent(Date.self, forKey: .expiresAt)) ?? nil
        let meta = (try? c.decodeIfPresent([String: String].self, forKey: .meta)) ?? nil
        credentialVersion = meta?["credentialVersion"]
    }
}

public extension MembershipModule {
    /// Begins a social sign-in for a native app in the browser (no platform
    /// dependency).
    ///
    /// Makes a PKCE pair and builds the start URL on the project's own API host
    /// with `returnUrl` and `codeChallenge`. Open `url` in the system browser
    /// auth session (`ASWebAuthenticationSession`; see
    /// `signInWithSocialProvider` on iOS / macOS), keep `codeVerifier` in
    /// memory, then call `completeNativeSocialSignIn` with the callback URL.
    ///
    /// - Parameters:
    ///   - provider: google, apple, microsoft, github, facebook, x or okta.
    ///   - returnUrl: your app link, for example
    ///     `com.example.app://auth/callback` or a universal link. The project
    ///     must list it in Membership → app return addresses (exact match),
    ///     or the gateway refuses it.
    ///   - env: the environment to sign in to (default: the client's). Pass the
    ///     same value to `completeNativeSocialSignIn`.
    /// - Throws: `NorbixError` (`NORBIX_SOCIAL_START_URL`) when the client's
    ///   address does not make a valid URL.
    func beginNativeSocialSignIn(_ provider: String, returnUrl: String, env: String? = nil) throws -> NativeSocialSignInStart {
        let pkce = PkcePair.create()
        let link = socialSignInUrl(provider, returnUrl: returnUrl, codeChallenge: pkce.codeChallenge, env: env)
        guard let url = URL(string: link) else {
            throw NorbixError(
                message: "The social sign-in start is not a valid URL: \(link)",
                code: "NORBIX_SOCIAL_START_URL"
            )
        }
        return NativeSocialSignInStart(
            url: url, codeVerifier: pkce.codeVerifier, provider: provider, returnUrl: returnUrl, env: env
        )
    }

    /// Completes a native social sign-in from the callback URL the auth
    /// session returned (no platform dependency).
    ///
    /// - `error=merge_required&ticket=…&provider=…` →
    ///   `.mergeRequired(provider:ticket:email:codeVerifier:)`, no call: ask
    ///   for the existing account's password and call `mergeSocialSignIn`
    ///   with the verifier handed back.
    /// - `error=…` → `.failed(error:provider:)`, no call.
    /// - `intent=link` → `.linkCode(provider:code:)`, no call (finish with
    ///   `linkIdentity` and the same verifier).
    /// - no code → `.failed(error: "no_code", …)`, no call.
    /// - otherwise trades the code (`POST …/social/{provider}/exchange` with
    ///   `code` and `codeVerifier`, no credentials, `norbix-env` = `env`),
    ///   stores the token on the client as `login` does, and answers
    ///   `.signedIn(provider:auth:)`.
    ///
    /// The code works once and lasts 2 minutes. Refusals throw `NorbixError`:
    /// `CM-ERRORS-MEMBERSHIP-051` (code used, expired or unknown), `-058`
    /// (wrong or missing verifier; start again).
    func completeNativeSocialSignIn(
        callbackUrl: URL, codeVerifier: String, env: String? = nil
    ) async throws -> SocialSignInResult {
        let back = SocialSignInReturn.parse(callbackUrl)
        if back.isMergeRequired, let provider = back.provider, let ticket = back.ticket {
            return .mergeRequired(provider: provider, ticket: ticket, email: back.email, codeVerifier: codeVerifier)
        }
        if let error = back.error {
            return .failed(error: error, provider: back.provider)
        }
        guard let code = back.code else {
            return .failed(error: "no_code", provider: back.provider)
        }
        guard let provider = back.provider else {
            throw NorbixError(
                message: "The social sign-in callback has a code but no provider.",
                code: "NORBIX_SOCIAL_NO_PROVIDER"
            )
        }
        if back.isLink {
            return .linkCode(provider: provider, code: code)
        }
        let auth = try await sendSocialSignIn(
            path: "/{version}/membership/auth/social/{Provider}/exchange",
            request: ["provider": provider, "code": code, "codeVerifier": codeVerifier],
            env: env
        )
        return .signedIn(provider: provider, auth: auth)
    }

    /// `completeNativeSocialSignIn` with the verifier and env of `start`.
    func completeNativeSocialSignIn(
        callbackUrl: URL, start: NativeSocialSignInStart
    ) async throws -> SocialSignInResult {
        try await completeNativeSocialSignIn(callbackUrl: callbackUrl, codeVerifier: start.codeVerifier, env: start.env)
    }

    /// Signs a user in with the provider's ID token that your app got from the
    /// provider's own sign-in on the phone (no browser).
    ///
    /// `POST /{version}/membership/auth/social/{provider}/id-token`, no
    /// credentials, `norbix-env` = `env`. The gateway checks the token's
    /// signature, issuer, expiry, audience (your app) and nonce, uses it
    /// once, and answers like the code exchange. The client then uses the new
    /// token, as after `login`.
    ///
    /// - Sign in with Apple: use `signInWithApple`, it calls this for you.
    /// - Google Sign-In for iOS: `idToken` = `result.user.idToken?.tokenString`.
    /// - Facebook Limited Login (iOS): `idToken` =
    ///   `AuthenticationToken.current?.tokenString`, `rawNonce` = the nonce you
    ///   gave the login configuration.
    ///
    /// - Parameters:
    ///   - provider: google, apple, microsoft, okta or facebook (GitHub and X
    ///     have no ID token → `CM-ERRORS-MEMBERSHIP-063`).
    ///   - idToken: the provider's ID token (a JWT).
    ///   - accessToken: Facebook on Android only, instead of `idToken`.
    ///   - rawNonce: the random string you made before asking the provider
    ///     (`NorbixNonce.make().raw`). Needed when the token carries a nonce.
    ///   - givenName / familyName: Apple only — the name Apple gives your app
    ///     on the first sign-in (never in the token).
    ///   - env: the environment to sign in to (default: the client's).
    /// - Throws: `NorbixError`: `CM-ERRORS-MEMBERSHIP-063` (token refused,
    ///   `meta.Reason`), `-049` (provider not offered), `-054` (sign-in
    ///   refused: `email_in_use`, `invite_only`, …), `-068` (409, the merge
    ///   step: `error.socialMergeRequired` carries the ticket and the masked
    ///   e-mail — ask for the existing account's password and call
    ///   `mergeSocialSignIn`).
    @discardableResult
    func signInWithIdToken(
        provider: String,
        idToken: String? = nil,
        accessToken: String? = nil,
        rawNonce: String? = nil,
        givenName: String? = nil,
        familyName: String? = nil,
        env: String? = nil
    ) async throws -> AuthResponse {
        try await sendSocialSignIn(
            path: "/{version}/membership/auth/social/{Provider}/id-token",
            request: SocialIdTokenRequest.body(
                provider: provider, idToken: idToken, accessToken: accessToken, rawNonce: rawNonce,
                givenName: givenName, familyName: familyName
            ),
            env: env
        )
    }

    /// The merge step of a social sign-in: joins the provider to the existing
    /// password account once the person typed that account's password.
    ///
    /// A trusted provider (Google, Apple, Facebook, GitHub) proved an e-mail
    /// that a password account of the project has but never verified. Instead
    /// of a dead end the sign-in answered `merge_required`: `signInWithIdToken`
    /// / `signInWithApple` threw a `NorbixError` whose `socialMergeRequired`
    /// carries the ticket, and the browser way answered
    /// `.mergeRequired(provider:ticket:email:codeVerifier:)`.
    ///
    /// `POST /{version}/membership/auth/social/{provider}/merge`, no
    /// credentials, `norbix-env` = `env`. The gateway checks the password,
    /// marks the e-mail verified, links the provider and answers like the code
    /// exchange. The client then uses the new token, as after `login`.
    ///
    /// - Parameters:
    ///   - provider: the provider of the `merge_required` answer (google,
    ///     apple, facebook or github).
    ///   - ticket: the ticket of the `merge_required` answer. It lives 5
    ///     minutes and allows 5 password tries.
    ///   - password: the existing account's password, typed by the person. The
    ///     SDK never keeps it.
    ///   - codeVerifier: the PKCE verifier of the browser start (the
    ///     `.mergeRequired` case hands it back). Required when the start had a
    ///     challenge; leave it out after a native ID-token sign-in.
    ///   - env: the environment of the sign-in (default: the client's).
    /// - Throws: `NorbixError`: `CM-ERRORS-MEMBERSHIP-069` (401, wrong
    ///   password; `socialMergeAttemptsLeft` says how many tries remain, 0 =
    ///   the ticket is spent), `-070` (400, the ticket is unknown, spent,
    ///   expired, of another provider, or the verifier is wrong or missing —
    ///   start the sign-in again), `-054` (`context.Reason` `account_locked`
    ///   or `user_blocked`). An older gateway answers 404.
    @discardableResult
    func mergeSocialSignIn(
        _ provider: String,
        ticket: String,
        password: String,
        codeVerifier: String? = nil,
        env: String? = nil
    ) async throws -> AuthResponse {
        try await sendSocialSignIn(
            path: "/{version}/membership/auth/social/{Provider}/merge",
            request: SocialMergeRequest.body(
                provider: provider, ticket: ticket, password: password, codeVerifier: codeVerifier
            ),
            env: env
        )
    }

    /// Sends a social sign-in call (exchange, ID token or merge) with no
    /// credentials, maps the answer to `AuthResponse` and signs the client in.
    private func sendSocialSignIn(path: String, request: [String: Any], env: String?) async throws -> AuthResponse {
        let answer: SocialSignInTokenAnswer = try await transport.send(
            path: path,
            method: "POST",
            request: request,
            scope: .unauthenticated,
            env: env,
            as: SocialSignInTokenAnswer.self
        )
        transport.config.auth = .bearerToken(answer.bearerToken)
        return AuthResponse(
            bearerToken: answer.bearerToken,
            userId: answer.userId,
            displayName: answer.displayName,
            expiration: answer.expiresAt,
            credentialVersion: answer.credentialVersion
        )
    }
}

/// Builds the request of `signInWithIdToken`. Empty values are left out, so
/// the gateway never sees `""` for a field the app did not have.
enum SocialIdTokenRequest {
    static func body(
        provider: String,
        idToken: String?,
        accessToken: String?,
        rawNonce: String?,
        givenName: String?,
        familyName: String?
    ) -> [String: Any] {
        var body: [String: Any] = ["provider": provider]
        func put(_ key: String, _ value: String?) {
            if let value, !value.isEmpty { body[key] = value }
        }
        put("idToken", idToken)
        put("accessToken", accessToken)
        put("rawNonce", rawNonce)
        put("givenName", givenName)
        put("familyName", familyName)
        return body
    }
}

/// Builds the request of `mergeSocialSignIn` (`MergeSocialSignInRequest`:
/// `ticket`, `password`, optional `codeVerifier`; `mode` is not sent — the
/// Swift SDK has no session mode). An empty verifier is left out, so the
/// gateway never sees `""` after a native ID-token sign-in.
enum SocialMergeRequest {
    static func body(provider: String, ticket: String, password: String, codeVerifier: String?) -> [String: Any] {
        var body: [String: Any] = ["provider": provider, "ticket": ticket, "password": password]
        if let codeVerifier, !codeVerifier.isEmpty { body["codeVerifier"] = codeVerifier }
        return body
    }
}

/// A one-time nonce for a native sign-in: `raw` goes to Norbix
/// (`signInWithIdToken(rawNonce:)`), `sha256Hex` goes to the provider when it
/// wants the hash (Apple: `request.nonce`). Google Sign-In and Facebook Limited
/// Login take `raw` as is — check your provider SDK.
public enum NorbixNonce {
    /// A fresh nonce: 32 random bytes from the system's secure source,
    /// base64url without padding (43 characters), and its SHA-256 hex.
    public static func make() -> (raw: String, sha256Hex: String) {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        let raw = Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return (raw, sha256Hex(of: raw))
    }

    /// Lower-case hex SHA-256 of the UTF-8 bytes — what Norbix compares with
    /// the token's `nonce`.
    public static func sha256Hex(of value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// The `callbackURLScheme` for `ASWebAuthenticationSession`, read from the
/// app's `returnUrl` (`com.example.app://auth/callback` → `com.example.app`).
/// An http(s) universal link cannot be a callback scheme: use
/// `beginNativeSocialSignIn` / `completeNativeSocialSignIn` and hand the
/// universal link to `completeNativeSocialSignIn` yourself.
enum SocialCallbackScheme {
    static func of(returnUrl: String) throws -> String {
        guard let scheme = URL(string: returnUrl)?.scheme, !scheme.isEmpty else {
            throw NorbixError(
                message: "The returnUrl has no scheme: \(returnUrl). Use your app link, for example com.example.app://auth/callback.",
                code: "NORBIX_SOCIAL_RETURN_URL"
            )
        }
        let lower = scheme.lowercased()
        guard lower != "http", lower != "https" else {
            throw NorbixError(
                message: "A universal link (\(returnUrl)) cannot end a web authentication session. Use an app scheme, or beginNativeSocialSignIn / completeNativeSocialSignIn with the universal link.",
                code: "NORBIX_SOCIAL_RETURN_URL"
            )
        }
        return scheme
    }
}
