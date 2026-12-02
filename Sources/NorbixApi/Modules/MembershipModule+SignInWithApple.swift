// Native Sign in with Apple (AuthenticationServices, a system framework — no
// new dependency). Same platforms as the browser helper: iOS, macOS, visionOS.
#if canImport(AuthenticationServices) && (os(iOS) || os(macOS) || os(visionOS))
import AuthenticationServices
import Foundation
import NorbixCore

public extension MembershipModule {
    /// Signs a user in with Sign in with Apple, natively (the Apple sheet, no
    /// browser), then signs the client in to Norbix with Apple's ID token.
    ///
    /// Makes a one-time nonce, asks Apple for the full name and email with
    /// `request.nonce` = its SHA-256 hex, then calls `signInWithIdToken` with
    /// `provider: "apple"`, the identity token, the raw nonce and the name
    /// (Apple gives the name only on the first sign-in).
    ///
    /// ```swift
    /// let auth = try await client.membership.signInWithApple(presentationAnchor: view.window!)
    /// ```
    ///
    /// Set up: add the "Sign in with Apple" capability in Xcode; your app's
    /// bundle id must be the Apple integration's App Bundle Identifier.
    ///
    /// - Parameters:
    ///   - presentationAnchor: the window the Apple sheet is shown over.
    ///   - env: the environment to sign in to (default: the client's).
    /// - Returns: the Norbix sign-in; the client now uses its token.
    /// - Throws: `ASAuthorizationError` (`.canceled` when the user closes the
    ///   sheet); `NorbixError` `NORBIX_APPLE_NO_TOKEN` when Apple gives no
    ///   identity token; the gateway's refusals from `signInWithIdToken`.
    @MainActor
    @discardableResult
    func signInWithApple(presentationAnchor: ASPresentationAnchor, env: String? = nil) async throws -> AuthResponse {
        let nonce = NorbixNonce.make()
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName, .email]
        request.nonce = nonce.sha256Hex
        let credential = try await NorbixAppleAuthorization.run(request: request, anchor: presentationAnchor)
        let piece = try AppleSignInPieces.from(
            identityToken: credential.identityToken, fullName: credential.fullName, rawNonce: nonce.raw
        )
        return try await signInWithIdToken(
            provider: "apple", idToken: piece.idToken, rawNonce: piece.rawNonce,
            givenName: piece.givenName, familyName: piece.familyName, env: env
        )
    }
}

/// Runs one `ASAuthorizationController` and answers the Apple ID credential.
/// The controller's delegate is weak, so `Delegate` keeps itself (and the
/// controller) alive until the answer comes, and resumes exactly once.
@MainActor
enum NorbixAppleAuthorization {
    private final class Delegate: NSObject, ASAuthorizationControllerDelegate,
        ASAuthorizationControllerPresentationContextProviding, @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<ASAuthorizationAppleIDCredential, Error>?
        private var keepAlive: (Delegate, ASAuthorizationController)?
        let anchor: ASPresentationAnchor

        init(anchor: ASPresentationAnchor, continuation: CheckedContinuation<ASAuthorizationAppleIDCredential, Error>) {
            self.anchor = anchor
            self.continuation = continuation
        }

        func hold(_ controller: ASAuthorizationController) {
            lock.lock(); defer { lock.unlock() }
            keepAlive = (self, controller)
        }

        private func finish(_ result: Result<ASAuthorizationAppleIDCredential, Error>) {
            lock.lock()
            let c = continuation
            continuation = nil
            keepAlive = nil
            lock.unlock()
            c?.resume(with: result)
        }

        func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
            if let credential = authorization.credential as? ASAuthorizationAppleIDCredential {
                finish(.success(credential))
            } else {
                finish(.failure(NorbixError(
                    message: "Sign in with Apple answered a credential that is not an Apple ID credential.",
                    code: "NORBIX_APPLE_NO_TOKEN"
                )))
            }
        }

        func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
            finish(.failure(error))
        }

        func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
            anchor
        }
    }

    static func run(request: ASAuthorizationAppleIDRequest, anchor: ASPresentationAnchor) async throws -> ASAuthorizationAppleIDCredential {
        try await withCheckedThrowingContinuation { continuation in
            let controller = ASAuthorizationController(authorizationRequests: [request])
            let delegate = Delegate(anchor: anchor, continuation: continuation)
            delegate.hold(controller)
            controller.delegate = delegate
            controller.presentationContextProvider = delegate
            controller.performRequests()
        }
    }
}
#endif

import Foundation
import NorbixCore

/// The parts of an Apple ID credential that go to `signInWithIdToken`: the
/// identity token as a UTF-8 string, the raw nonce, and the name when Apple
/// gave one (first sign-in only). Kept free of AuthenticationServices so it
/// is unit-tested on every platform.
struct AppleSignInPieces: Equatable {
    let idToken: String
    let rawNonce: String
    let givenName: String?
    let familyName: String?

    static func from(identityToken: Data?, fullName: PersonNameComponents?, rawNonce: String) throws -> AppleSignInPieces {
        guard let identityToken, let token = String(data: identityToken, encoding: .utf8), !token.isEmpty else {
            throw NorbixError(
                message: "Sign in with Apple gave no identity token.",
                code: "NORBIX_APPLE_NO_TOKEN"
            )
        }
        func clean(_ value: String?) -> String? {
            guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
            return value
        }
        return AppleSignInPieces(
            idToken: token, rawNonce: rawNonce,
            givenName: clean(fullName?.givenName), familyName: clean(fullName?.familyName)
        )
    }
}
