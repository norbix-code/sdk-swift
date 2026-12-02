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
    /// `completeNativeSocialSignIn`.
    ///
    /// ```swift
    /// let result = try await client.membership.signInWithSocialProvider(
    ///     "google", mode: "ios", callbackURLScheme: "com.example.app",
    ///     presentationContextProvider: self
    /// )
    /// ```
    ///
    /// - Parameters:
    ///   - provider: google, apple, microsoft, github, facebook, x or okta.
    ///   - mode: the integration's OAuth mode whose Callback URL is your app's
    ///     scheme URL, for example `ios` with `com.example.app://auth/callback`.
    ///   - callbackURLScheme: your app's scheme without `://` (`com.example.app`).
    ///   - presentationContextProvider: gives the window the session is shown
    ///     over.
    ///   - prefersEphemeralWebBrowserSession: `true` shares no cookies with
    ///     the user's browser (no "signed in already" at the provider).
    ///   - env: the environment to sign in to (default: the client's).
    /// - Returns: `.signedIn` (the client now uses the token), `.linkCode`
    ///   or `.failed(error:)` — see `completeNativeSocialSignIn`.
    /// - Throws: `ASWebAuthenticationSessionError.canceledLogin` when the user
    ///   closes the sheet; `NorbixError` when the session cannot start
    ///   (`NORBIX_SOCIAL_SESSION_START`) or the exchange is refused.
    @MainActor
    func signInWithSocialProvider(
        _ provider: String,
        mode: String,
        callbackURLScheme: String,
        presentationContextProvider: any ASWebAuthenticationPresentationContextProviding,
        prefersEphemeralWebBrowserSession: Bool = false,
        env: String? = nil
    ) async throws -> SocialSignInResult {
        let start = try beginNativeSocialSignIn(provider, mode: mode, env: env)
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
