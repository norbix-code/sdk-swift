import XCTest
@testable import NorbixApi
import NorbixCore

/// The native social sign-in pair (sup_5mQE, spec §7): `beginNativeSocialSignIn`
/// builds the start on the project's own host with the app's `returnUrl` and a PKCE challenge (no `mode`);
/// `completeNativeSocialSignIn` reads the app's callback URL and trades the code
/// only for a sign-in (never for an error, a link code or a missing code).
final class NativeSocialSignInTests: XCTestCase {
    private let germany = "pr_3vlTD52e9VK8lXzdv0SmWG"
    private let germanyHost = "pr-184336d00e2141c3be5138e8dcf52e81.api.norbix.ai"

    private func makeClient(_ mock: MockHTTPExecutor, env: String = "PROD", bearerToken: String? = nil) throws -> NorbixApiClient {
        if let bearerToken {
            return try NorbixApiClient(projectId: germany, bearerToken: bearerToken, env: env, region: "nb-eu-germany", executor: mock)
        }
        return try NorbixApiClient(projectId: germany, env: env, region: "nb-eu-germany", executor: mock)
    }

    private func query(_ url: URL) -> [String: String] {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }

    // MARK: - begin

    func testBeginBuildsTheStartOnTheProjectHostWithReturnUrlAndChallenge() throws {
        let mock = MockHTTPExecutor()
        let start = try makeClient(mock).membership.beginNativeSocialSignIn("google", returnUrl: "com.example.app://auth/callback")

        XCTAssertEqual(start.url.scheme, "https")
        XCTAssertEqual(start.url.host, germanyHost, "never the shared or regional host (CM-ERRORS-PROJECTS-040)")
        XCTAssertEqual(start.url.path, "/v3/membership/auth/social/google")
        XCTAssertEqual(query(start.url), [
            "projectId": germany,
            "returnUrl": "com.example.app://auth/callback",
            "codeChallenge": try PkcePair.challenge(of: start.codeVerifier),
        ])
        XCTAssertEqual(start.codeVerifier.count, 43)
        XCTAssertEqual(start.provider, "google")
        XCTAssertEqual(start.returnUrl, "com.example.app://auth/callback")
        XCTAssertNil(start.env)
        XCTAssertNil(mock.lastRequest, "begin builds a URL; it calls nothing")
    }

    func testBeginPutsTheGivenEnvInTheQueryOverTheClientsEnv() throws {
        let client = try makeClient(MockHTTPExecutor(), env: "PROD")
        let start = try client.membership.beginNativeSocialSignIn("apple", returnUrl: "com.example.app://auth/callback", env: "TEST")
        XCTAssertEqual(query(start.url)["env"], "TEST")
        XCTAssertEqual(start.env, "TEST")

        let fromClient = try makeClient(MockHTTPExecutor(), env: "STAGE").membership
            .beginNativeSocialSignIn("apple", returnUrl: "com.example.app://auth/callback")
        XCTAssertEqual(query(fromClient.url)["env"], "STAGE")
    }

    func testEachBeginHasItsOwnVerifier() throws {
        let membership = try makeClient(MockHTTPExecutor()).membership
        let a = try membership.beginNativeSocialSignIn("google", returnUrl: "com.example.app://auth/callback")
        let b = try membership.beginNativeSocialSignIn("google", returnUrl: "com.example.app://auth/callback")
        XCTAssertNotEqual(a.codeVerifier, b.codeVerifier)
    }

    // MARK: - parse

    func testParseReadsTheAppSchemeCallback() throws {
        let url = try XCTUnwrap(URL(string: "com.example.app://auth/callback?code=one%2Dtime&provider=google&intent=link"))
        XCTAssertEqual(
            SocialSignInReturn.parse(url),
            SocialSignInReturn(code: "one-time", provider: "google", intent: "link", error: nil)
        )
        XCTAssertTrue(SocialSignInReturn.parse(url).isLink)
        let empty = try XCTUnwrap(URL(string: "com.example.app://auth/callback?code=&error=state_mismatch"))
        XCTAssertEqual(SocialSignInReturn.parse(empty), SocialSignInReturn(error: "state_mismatch"))
    }

    // MARK: - complete

    func testCompleteTradesTheCodeWithTheVerifierAndSignsTheClientIn() async throws {
        let mock = MockHTTPExecutor()
        mock.responseBody = Data(#"""
        {"bearerToken":"a.b.c","userId":"usr_1","displayName":"Ada",
         "expiresAt":"2026-12-03T10:00:00Z","meta":{"credentialVersion":"cv-7"},
         "responseStatus":{"isSuccess":true}}
        """#.utf8)
        let client = try makeClient(mock, bearerToken: "old-jwt")
        let callback = try XCTUnwrap(URL(string: "com.example.app://auth/callback?code=c-1&provider=google"))

        let result = try await client.membership.completeNativeSocialSignIn(
            callbackUrl: callback, codeVerifier: "v".padding(toLength: 43, withPad: "v", startingAt: 0), env: "TEST"
        )

        let request = try XCTUnwrap(mock.lastRequest)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://\(germanyHost)/v3/membership/auth/social/google/exchange")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: String])
        XCTAssertEqual(body, ["code": "c-1", "codeVerifier": String(repeating: "v", count: 43)])
        XCTAssertEqual(request.value(forHTTPHeaderField: "norbix-env"), "TEST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "norbix-project-id"), germany)
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"), "the exchange sends no old token")
        XCTAssertEqual(result, .signedIn(provider: "google", auth: AuthResponse(
            bearerToken: "a.b.c", userId: "usr_1", displayName: "Ada",
            expiration: ISO8601DateFormatter().date(from: "2026-12-03T10:00:00Z"),
            credentialVersion: "cv-7"
        )))

        _ = try await client.echo.echo([:])
        XCTAssertEqual(mock.lastRequest?.value(forHTTPHeaderField: "Authorization"), "Bearer a.b.c",
                       "the client uses the new token, as after login")
    }

    func testCompleteWithTheStartUsesItsVerifierAndEnv() async throws {
        let mock = MockHTTPExecutor()
        mock.responseBody = Data(#"{"bearerToken":"t"}"#.utf8)
        let membership = try makeClient(mock).membership
        let start = try membership.beginNativeSocialSignIn("github", returnUrl: "com.example.app://auth/callback", env: "TEST")
        let callback = try XCTUnwrap(URL(string: "com.example.app://auth/callback?code=c&provider=github"))

        let result = try await membership.completeNativeSocialSignIn(callbackUrl: callback, start: start)

        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(mock.lastRequest?.httpBody)) as? [String: String])
        XCTAssertEqual(body, ["code": "c", "codeVerifier": start.codeVerifier])
        XCTAssertEqual(mock.lastRequest?.value(forHTTPHeaderField: "norbix-env"), "TEST")
        XCTAssertEqual(result, .signedIn(provider: "github", auth: AuthResponse(bearerToken: "t")))
    }

    func testCompleteReturnsTheErrorAndCallsNothing() async throws {
        let mock = MockHTTPExecutor()
        let callback = try XCTUnwrap(URL(string: "com.example.app://auth/callback?error=email_in_use&provider=apple"))
        let result = try await makeClient(mock).membership.completeNativeSocialSignIn(callbackUrl: callback, codeVerifier: "x")
        XCTAssertEqual(result, .failed(error: "email_in_use", provider: "apple"))
        XCTAssertNil(mock.lastRequest)
    }

    func testCompleteReturnsALinkCodeAndCallsNothing() async throws {
        let mock = MockHTTPExecutor()
        let callback = try XCTUnwrap(URL(string: "https://app.example.com/auth?code=l-1&provider=github&intent=link"))
        let result = try await makeClient(mock).membership.completeNativeSocialSignIn(callbackUrl: callback, codeVerifier: "x")
        XCTAssertEqual(result, .linkCode(provider: "github", code: "l-1"))
        XCTAssertNil(mock.lastRequest)
    }

    func testCompleteWithoutACodeIsNoCodeAndCallsNothing() async throws {
        let mock = MockHTTPExecutor()
        let callback = try XCTUnwrap(URL(string: "com.example.app://auth/callback"))
        let result = try await makeClient(mock).membership.completeNativeSocialSignIn(callbackUrl: callback, codeVerifier: "x")
        XCTAssertEqual(result, .failed(error: "no_code", provider: nil))
        XCTAssertNil(mock.lastRequest)
    }

    func testCompleteWithACodeButNoProviderThrows() async throws {
        let mock = MockHTTPExecutor()
        let callback = try XCTUnwrap(URL(string: "com.example.app://auth/callback?code=c"))
        do {
            _ = try await makeClient(mock).membership.completeNativeSocialSignIn(callbackUrl: callback, codeVerifier: "x")
            XCTFail("expected NORBIX_SOCIAL_NO_PROVIDER")
        } catch let error as NorbixError {
            XCTAssertEqual(error.code, "NORBIX_SOCIAL_NO_PROVIDER")
        }
        XCTAssertNil(mock.lastRequest)
    }

    func testCompleteSurfacesAGatewayRefusal() async throws {
        let mock = MockHTTPExecutor()
        mock.responseStatus = 400
        mock.responseBody = Data(#"""
        {"responseStatus":{"errorCode":"CM-ERRORS-MEMBERSHIP-051","message":"The code is used, expired or unknown."}}
        """#.utf8)
        let client = try makeClient(mock, bearerToken: "kept")
        let callback = try XCTUnwrap(URL(string: "com.example.app://auth/callback?code=c&provider=google"))
        do {
            _ = try await client.membership.completeNativeSocialSignIn(callbackUrl: callback, codeVerifier: "x")
            XCTFail("expected the exchange to fail")
        } catch let error as NorbixError {
            XCTAssertEqual(error.errorCode, "CM-ERRORS-MEMBERSHIP-051")
        }
        _ = try? await client.echo.echo([:])
        XCTAssertEqual(mock.lastRequest?.value(forHTTPHeaderField: "Authorization"), "Bearer kept",
                       "a refused exchange keeps the client's token")
    }

    // MARK: - ID token (native provider sign-in)

    func testSignInWithIdTokenPostsTheTokenAndSignsTheClientIn() async throws {
        let mock = MockHTTPExecutor()
        mock.responseBody = Data(#"""
        {"bearerToken":"n.e.w","userId":"usr_9","displayName":"Grace",
         "expiresAt":"2026-12-03T10:00:00Z","meta":{"credentialVersion":"cv-1"}}
        """#.utf8)
        let client = try makeClient(mock, bearerToken: "old-jwt")

        let auth = try await client.membership.signInWithIdToken(
            provider: "apple", idToken: "h.p.s", rawNonce: "raw-1",
            givenName: "Grace", familyName: "Hopper", env: "TEST"
        )

        let request = try XCTUnwrap(mock.lastRequest)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://\(germanyHost)/v3/membership/auth/social/apple/id-token")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: String])
        XCTAssertEqual(body, ["idToken": "h.p.s", "rawNonce": "raw-1", "givenName": "Grace", "familyName": "Hopper"])
        XCTAssertEqual(request.value(forHTTPHeaderField: "norbix-env"), "TEST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "norbix-project-id"), germany)
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"), "the sign-in sends no old token")
        XCTAssertEqual(auth, AuthResponse(
            bearerToken: "n.e.w", userId: "usr_9", displayName: "Grace",
            expiration: ISO8601DateFormatter().date(from: "2026-12-03T10:00:00Z"),
            credentialVersion: "cv-1"
        ))

        _ = try await client.echo.echo([:])
        XCTAssertEqual(mock.lastRequest?.value(forHTTPHeaderField: "Authorization"), "Bearer n.e.w",
                       "the client uses the new token, as after login")
    }

    func testSignInWithIdTokenLeavesOutEmptyFields() async throws {
        let mock = MockHTTPExecutor()
        mock.responseBody = Data(#"{"bearerToken":"t"}"#.utf8)
        _ = try await makeClient(mock).membership.signInWithIdToken(
            provider: "facebook", accessToken: "fb-access", rawNonce: "", givenName: nil
        )
        XCTAssertEqual(mock.lastRequest?.url?.path, "/v3/membership/auth/social/facebook/id-token")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(mock.lastRequest?.httpBody)) as? [String: String])
        XCTAssertEqual(body, ["accessToken": "fb-access"])
        XCTAssertNil(mock.lastRequest?.value(forHTTPHeaderField: "norbix-env"), "PROD sends no env header")
    }

    func testSignInWithIdTokenSurfacesARefusalAndKeepsTheToken() async throws {
        let mock = MockHTTPExecutor()
        mock.responseStatus = 400
        mock.responseBody = Data(#"""
        {"responseStatus":{"errorCode":"CM-ERRORS-MEMBERSHIP-063","message":"The ID token was refused."}}
        """#.utf8)
        let client = try makeClient(mock, bearerToken: "kept")
        do {
            _ = try await client.membership.signInWithIdToken(provider: "google", idToken: "bad")
            XCTFail("expected the sign-in to fail")
        } catch let error as NorbixError {
            XCTAssertEqual(error.errorCode, "CM-ERRORS-MEMBERSHIP-063")
        }
        _ = try? await client.echo.echo([:])
        XCTAssertEqual(mock.lastRequest?.value(forHTTPHeaderField: "Authorization"), "Bearer kept")
    }

    // MARK: - nonce

    func testNonceSha256HexMatchesTheKnownVector() {
        XCTAssertEqual(
            NorbixNonce.sha256Hex(of: "abc"),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
    }

    func testNonceMakeGivesAFreshRawValueAndItsHash() {
        let a = NorbixNonce.make()
        let b = NorbixNonce.make()
        XCTAssertEqual(a.raw.count, 43)
        XCTAssertNil(a.raw.rangeOfCharacter(from: CharacterSet(charactersIn: "+/=")), "base64url, no padding")
        XCTAssertEqual(a.sha256Hex, NorbixNonce.sha256Hex(of: a.raw))
        XCTAssertEqual(a.sha256Hex.count, 64)
        XCTAssertNotEqual(a.raw, b.raw)
    }

    // MARK: - Apple credential pieces and the callback scheme

    func testApplePiecesReadTheTokenAndTheName() throws {
        var name = PersonNameComponents()
        name.givenName = " Grace "
        name.familyName = ""
        let pieces = try AppleSignInPieces.from(identityToken: Data("h.p.s".utf8), fullName: name, rawNonce: "raw")
        XCTAssertEqual(pieces, AppleSignInPieces(idToken: "h.p.s", rawNonce: "raw", givenName: "Grace", familyName: nil))

        let later = try AppleSignInPieces.from(identityToken: Data("t".utf8), fullName: nil, rawNonce: "r")
        XCTAssertEqual(later, AppleSignInPieces(idToken: "t", rawNonce: "r", givenName: nil, familyName: nil))
    }

    func testApplePiecesWithoutATokenThrow() {
        for token in [nil, Data(), Data([0xFF, 0xFE])] as [Data?] {
            XCTAssertThrowsError(try AppleSignInPieces.from(identityToken: token, fullName: nil, rawNonce: "r")) {
                XCTAssertEqual(($0 as? NorbixError)?.code, "NORBIX_APPLE_NO_TOKEN")
            }
        }
    }

    func testCallbackSchemeComesFromTheReturnUrl() throws {
        XCTAssertEqual(try SocialCallbackScheme.of(returnUrl: "com.example.app://auth/callback"), "com.example.app")
        XCTAssertEqual(try SocialCallbackScheme.of(returnUrl: "classfund://auth/callback"), "classfund")
        for bad in ["https://app.example.com/auth", "HTTP://x", "no-scheme"] {
            XCTAssertThrowsError(try SocialCallbackScheme.of(returnUrl: bad), bad) {
                XCTAssertEqual(($0 as? NorbixError)?.code, "NORBIX_SOCIAL_RETURN_URL")
            }
        }
    }
}
