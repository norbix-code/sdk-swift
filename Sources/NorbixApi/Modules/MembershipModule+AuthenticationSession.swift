// The browser part of a native social sign-in, for the platforms that have
// `ASWebAuthenticationSession` with a presentation context (iOS, macOS,
// visionOS). tvOS and watchOS also import AuthenticationServices but have no
// `presentationContextProvider`, so this file is left out there; use
// `beginNativeSocialSignIn` / `completeNativeSocialSignIn` directly.
#if canImport(AuthenticationServices) && (os(iOS) || os(macOS) || os(visionOS))
import AuthenticationServices
import Foundation
import NorbixCore

public extension MembershipModule {
    /// Signs a user in with a social provider in the system browser auth
    /// session: `beginNativeSocialSignIn` → `ASWebAuthenticationSession` →
    /// `completeNativeSocialSignIn`. For Apple, `signInWithApple` (native,
    /// no browser) is the better choice.
    ///
    /// ```swift
    /// let result = try await client.membership.signInWithSocialProvider(
    ///     "google", returnUrl: "com.example.app://auth/callback",
    ///     presentationContextProvider: self
    /// )
    /// ```
    ///
    /// - Parameters:
    ///   - provider: google, apple, microsoft, github, facebook, x or okta.
    ///   - returnUrl: your app link with your own scheme, for example
    ///     `com.example.app://auth/callback`, saved in the project's
    ///     Membership → app return addresses. The session's
    ///     `callbackURLScheme` is its scheme (`com.example.app`). A universal
    ///     link (https) cannot end the session: use the begin / complete pair.
    ///   - presentationContextProvider: gives the window the session is shown
    ///     over.
    ///   - prefersEphemeralWebBrowserSession: `true` shares no cookies with
    ///     the user's browser (no "signed in already" at the provider).
    ///   - env: the environment to sign in to (default: the client's).
    /// - Returns: `.signedIn` (the client now uses the token), `.linkCode`,
    ///   `.mergeRequired` (ask for the existing account's password, then
    ///   `mergeSocialSignIn`) or `.failed(error:)` — see
    ///   `completeNativeSocialSignIn`.
    /// - Throws: `ASWebAuthenticationSessionError.canceledLogin` when the user
    ///   closes the sheet; `NorbixError` when `returnUrl` has no app scheme
    ///   (`NORBIX_SOCIAL_RETURN_URL`), the session cannot start
    ///   (`NORBIX_SOCIAL_SESSION_START`) or the exchange is refused.
    @MainActor
    func signInWithSocialProvider(
        _ provider: String,
        returnUrl: String,
        presentationContextProvider: any ASWebAuthenticationPresentationContextProviding,
        prefersEphemeralWebBrowserSession: Bool = false,
        env: String? = nil
    ) async throws -> SocialSignInResult {
        let callbackURLScheme = try SocialCallbackScheme.of(returnUrl: returnUrl)
        let start = try beginNativeSocialSignIn(provider, returnUrl: returnUrl, env: env)
        let callback = try await NorbixAuthenticationSession.run(
            url: start.url,
            callbackURLScheme: callbackURLScheme,
            presentationContextProvider: presentationContextProvider,
            prefersEphemeralWebBrowserSession: prefersEphemeralWebBrowserSession
        )
        return try await completeNativeSocialSignIn(callbackUrl: callback, start: start)
    }
}

/// Runs one `ASWebAuthenticationSession` and answers the callback URL. The
/// session is kept alive by `Holder` until its completion handler runs.
@MainActor
enum NorbixAuthenticationSession {
    /// Keeps the session alive. The completion handler is `@Sendable` (not
    /// main-actor isolated: Swift 6 would trap if the system called it on
    /// another queue), so the one field is guarded by a lock.
    private final class Holder: @unchecked Sendable {
        private let lock = NSLock()
        private var value: ASWebAuthenticationSession?
        var session: ASWebAuthenticationSession? {
            get { lock.lock(); defer { lock.unlock() }; return value }
            set { lock.lock(); defer { lock.unlock() }; value = newValue }
        }
    }

    static func run(
        url: URL,
        callbackURLScheme: String,
        presentationContextProvider: any ASWebAuthenticationPresentationContextProviding,
        prefersEphemeralWebBrowserSession: Bool
    ) async throws -> URL {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
            let holder = Holder()
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackURLScheme) { @Sendable callbackUrl, error in
                holder.session = nil
                if let callbackUrl {
                    continuation.resume(returning: callbackUrl)
                } else {
                    continuation.resume(throwing: error ?? ASWebAuthenticationSessionError(.canceledLogin))
                }
            }
            session.presentationContextProvider = presentationContextProvider
            session.prefersEphemeralWebBrowserSession = prefersEphemeralWebBrowserSession
            holder.session = session
            if !session.start() {
                holder.session = nil
                continuation.resume(throwing: NorbixError(
                    message: "The web authentication session could not start (no presentation anchor, or another session is running).",
                    code: "NORBIX_SOCIAL_SESSION_START"
                ))
            }
        }
    }
}
#endif
