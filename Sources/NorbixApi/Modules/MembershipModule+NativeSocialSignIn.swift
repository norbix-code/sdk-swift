import Foundation
import NorbixCore

// MARK: - Social sign-in for native apps (iOS, macOS, …): the begin / complete pair

/// What `beginNativeSocialSignIn` gives: the start URL to open in the system
/// browser auth session (`ASWebAuthenticationSession`, never a `WKWebView`)
/// and the PKCE verifier to keep in memory until `completeNativeSocialSignIn`.
public struct NativeSocialSignInStart: Sendable, Equatable {
    /// The start on the project's own API host:
    /// `…/v3/membership/auth/social/{provider}?projectId=…[&env=…]&mode=…&codeChallenge=…`.
    public let url: URL
    /// The PKCE (S256) verifier. Keep it in memory, never in a URL or on disk.
    public let codeVerifier: String
    /// The provider the start was built for (google, apple, microsoft, github,
    /// facebook, x or okta).
    public let provider: String
    /// The environment given to `beginNativeSocialSignIn` (`nil`: the client's).
    public let env: String?

    public init(url: URL, codeVerifier: String, provider: String, env: String? = nil) {
        self.url = url
        self.codeVerifier = codeVerifier
        self.provider = provider
        self.env = env
    }
}

/// The values the gateway puts on the app's callback URL (the mode's Callback
/// URL): `?code=…&provider=…` after a sign-in, `&intent=link` after a link
/// start, or `?error=…`.
public struct SocialSignInReturn: Sendable, Equatable {
    public let code: String?
    public let provider: String?
    public let intent: String?
    /// `access_denied` (or another provider error), `email_in_use`,
    /// `invite_only`, `user_blocked`, `state_mismatch`,
    /// `return_url_not_allowed`, `provider_not_available`,
    /// `integration_not_configured`, `provider_error`, `account_not_ready`,
    /// `no_users_database`, `sign_in_refused` or `no_code`.
    public let error: String?

    /// True when the code is a link code (`intent=link`): finish it with
    /// `linkIdentity`, not with the sign-in exchange.
    public var isLink: Bool { intent == "link" }

    public init(code: String? = nil, provider: String? = nil, intent: String? = nil, error: String? = nil) {
        self.code = code
        self.provider = provider
        self.intent = intent
        self.error = error
    }

    /// Reads `code`, `provider`, `intent` and `error` from the query of the
    /// callback URL (an app scheme such as `com.example.app://auth/callback?…`
    /// or a universal link). Empty values count as missing. Never throws.
    public static func parse(_ callbackUrl: URL) -> SocialSignInReturn {
        let items = URLComponents(url: callbackUrl, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? {
            guard let v = items.first(where: { $0.name == name })?.value, !v.isEmpty else { return nil }
            return v
        }
        return SocialSignInReturn(
            code: value("code"), provider: value("provider"), intent: value("intent"), error: value("error")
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
    /// The callback carried `error=…` (or no code: `no_code`). Nothing was called.
    case failed(error: String, provider: String?)
}

/// The exchange answer (`SocialSignInTokenResponse`): `expiresAt`, not the
/// `expiration` of the password sign-in, so it is read here and mapped to
/// `AuthResponse`. A date that does not parse is left out, never a failure.
private struct SocialSignInTokenAnswer: Decodable {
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
    /// Begins a social sign-in for a native app (no platform dependency).
    ///
    /// Makes a PKCE pair and builds the start URL on the project's own API host
    /// with `mode` and `codeChallenge`. Open `url` in the system browser auth
    /// session (`ASWebAuthenticationSession` with `callbackURLScheme` = your
    /// app's scheme; see `signInWithSocialProvider` on iOS / macOS), keep
    /// `codeVerifier` in memory, then call `completeNativeSocialSignIn` with
    /// the callback URL.
    ///
    /// - Parameters:
    ///   - provider: google, apple, microsoft, github, facebook, x or okta.
    ///   - mode: the integration's OAuth mode whose Callback URL is your app's
    ///     scheme URL (`com.example.app://auth/callback`) or a universal link,
    ///     for example `ios`. A native app cannot use `returnUrl`: it must be
    ///     https on an allowed origin, so an app scheme is refused.
    ///   - env: the environment to sign in to (default: the client's). Pass the
    ///     same value to `completeNativeSocialSignIn`.
    /// - Throws: `NorbixError` (`NORBIX_SOCIAL_START_URL`) when the client's
    ///   address does not make a valid URL.
    func beginNativeSocialSignIn(_ provider: String, mode: String, env: String? = nil) throws -> NativeSocialSignInStart {
        let pkce = PkcePair.create()
        let link = socialSignInUrl(provider, mode: mode, codeChallenge: pkce.codeChallenge, env: env)
        guard let url = URL(string: link) else {
            throw NorbixError(
                message: "The social sign-in start is not a valid URL: \(link)",
                code: "NORBIX_SOCIAL_START_URL"
            )
        }
        return NativeSocialSignInStart(url: url, codeVerifier: pkce.codeVerifier, provider: provider, env: env)
    }

    /// Completes a native social sign-in from the callback URL the auth
    /// session returned (no platform dependency).
    ///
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
        let answer: SocialSignInTokenAnswer = try await transport.send(
            path: "/{version}/membership/auth/social/{Provider}/exchange",
            method: "POST",
            request: ["provider": provider, "code": code, "codeVerifier": codeVerifier],
            scope: .unauthenticated,
            env: env,
            as: SocialSignInTokenAnswer.self
        )
        transport.config.auth = .bearerToken(answer.bearerToken)
        return .signedIn(provider: provider, auth: AuthResponse(
            bearerToken: answer.bearerToken,
            userId: answer.userId,
            displayName: answer.displayName,
            expiration: answer.expiresAt,
            credentialVersion: answer.credentialVersion
        ))
    }

    /// `completeNativeSocialSignIn` with the verifier and env of `start`.
    func completeNativeSocialSignIn(
        callbackUrl: URL, start: NativeSocialSignInStart
    ) async throws -> SocialSignInResult {
        try await completeNativeSocialSignIn(callbackUrl: callbackUrl, codeVerifier: start.codeVerifier, env: start.env)
    }
}
