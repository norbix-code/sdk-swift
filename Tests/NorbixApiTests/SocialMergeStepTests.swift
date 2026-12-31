import XCTest
@testable import NorbixApi
import NorbixCore

/// The merge step of a social sign-in (gateway docs/tasks/social-merge-step.md,
/// owner 2026-12-31): a trusted provider proved an e-mail that a password
/// account has but never verified. The sign-in answers `merge_required` with a
/// ticket (409 `CM-ERRORS-MEMBERSHIP-068` natively, `?error=merge_required&ticket=…`
/// on the return page); `mergeSocialSignIn` posts the ticket and the password
/// to `…/social/{provider}/merge` with no credentials and signs the client in.
/// Every test uses the mock executor, so no real gateway is contacted.
final class SocialMergeStepTests: XCTestCase {
    private let germany = "pr_3vlTD52e9VK8lXzdv0SmWG"
    private let germanyHost = "pr-184336d00e2141c3be5138e8dcf52e81.api.norbix.ai"

    /// The gateway's 409 answer of the id-token route, as the surface snapshot shows it.
    private static let mergeRequiredBody = #"""
    {"responseStatus":{"errorCode":"CM-ERRORS-MEMBERSHIP-068","message":"This e-mail already has an account that signed up with a password and has not verified the e-mail. Enter that account's password to connect google to it.","errors":[{"errorCode":"CM-ERRORS-MEMBERSHIP-068","message":"This e-mail already has an account that signed up with a password and has not verified the e-mail. Enter that account's password to connect google to it.","context":{"Reason":"merge_required","NextStep":"Ask the person for the password of the existing account (o***@example.com), then call POST /v3/membership/auth/social/google/merge with { ticket, password } (and the codeVerifier when the sign-in started with a codeChallenge). The ticket lives 5 minutes and allows 5 password tries; the answer is the same as the exchange (bearerToken, userId, displayName).","Provider":"google","Email":"o***@example.com","Ticket":"tk-1"}}]}}
    """#

    private func makeClient(_ mock: MockHTTPExecutor, env: String = "PROD", bearerToken: String? = nil) throws -> NorbixApiClient {
        if let bearerToken {
            return try NorbixApiClient(projectId: germany, bearerToken: bearerToken, env: env, region: "nb-eu-germany", executor: mock)
        }
        return try NorbixApiClient(projectId: germany, env: env, region: "nb-eu-germany", executor: mock)
    }

    private func body(_ mock: MockHTTPExecutor) throws -> [String: String] {
        let data = try XCTUnwrap(mock.lastRequest?.httpBody)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
    }

    private func refusal(status: Int, code: String, message: String, context: String) -> (Int, Data) {
        (status, Data(#"{"responseStatus":{"errorCode":"\#(code)","message":"\#(message)","errors":[{"errorCode":"\#(code)","message":"\#(message)","context":\#(context)}]}}"#.utf8))
    }

    // MARK: - the return parser

    func testParseReadsAMergeRequiredReturnWithItsTicketAndMaskedEmail() throws {
        let url = try XCTUnwrap(URL(string: "com.example.app://auth/callback?error=merge_required&provider=google&ticket=tk-1&email=o%2A%2A%2A%40example.com"))
        let back = SocialSignInReturn.parse(url)
        XCTAssertEqual(back, SocialSignInReturn(
            provider: "google", error: "merge_required", ticket: "tk-1", email: "o***@example.com"
        ))
        XCTAssertTrue(back.isMergeRequired)
        XCTAssertFalse(back.isLink)
        XCTAssertNil(back.code, "a merge_required return carries no code")
    }

    func testParseWithoutATicketIsAPlainError() throws {
        let noTicket = try XCTUnwrap(URL(string: "com.example.app://auth/callback?error=merge_required&provider=google"))
        XCTAssertFalse(SocialSignInReturn.parse(noTicket).isMergeRequired)
        let emptyTicket = try XCTUnwrap(URL(string: "com.example.app://auth/callback?error=merge_required&provider=google&ticket="))
        XCTAssertFalse(SocialSignInReturn.parse(emptyTicket).isMergeRequired)
        let otherError = try XCTUnwrap(URL(string: "com.example.app://auth/callback?error=email_in_use&provider=google&ticket=tk-1"))
        XCTAssertFalse(SocialSignInReturn.parse(otherError).isMergeRequired)
        let ok = try XCTUnwrap(URL(string: "com.example.app://auth/callback?code=c-1&provider=google"))
        XCTAssertEqual(SocialSignInReturn.parse(ok), SocialSignInReturn(code: "c-1", provider: "google"))
        XCTAssertNil(SocialSignInReturn.parse(ok).ticket)
    }

    // MARK: - complete hands the verifier back

    func testCompleteAnswersMergeRequiredWithTheStartsVerifierAndCallsNothing() async throws {
        let mock = MockHTTPExecutor()
        let membership = try makeClient(mock, bearerToken: "kept").membership
        let start = try membership.beginNativeSocialSignIn("google", returnUrl: "com.example.app://auth/callback", env: "TEST")
        let callback = try XCTUnwrap(URL(string: "com.example.app://auth/callback?error=merge_required&provider=google&ticket=tk-1&email=o%2A%2A%2A%40example.com"))

        let result = try await membership.completeNativeSocialSignIn(callbackUrl: callback, start: start)

        XCTAssertEqual(result, .mergeRequired(
            provider: "google", ticket: "tk-1", email: "o***@example.com", codeVerifier: start.codeVerifier
        ))
        XCTAssertNil(mock.lastRequest, "the merge step calls nothing until the password is typed")
    }

    func testCompleteWithoutAnEmailStillAnswersMergeRequired() async throws {
        let mock = MockHTTPExecutor()
        let callback = try XCTUnwrap(URL(string: "https://app.example.com/auth?error=merge_required&provider=apple&ticket=tk-2"))
        let result = try await makeClient(mock).membership.completeNativeSocialSignIn(callbackUrl: callback, codeVerifier: "v-1")
        XCTAssertEqual(result, .mergeRequired(provider: "apple", ticket: "tk-2", email: nil, codeVerifier: "v-1"))
        XCTAssertNil(mock.lastRequest)
    }

    func testCompleteWithMergeRequiredButNoProviderIsAFailure() async throws {
        let mock = MockHTTPExecutor()
        let callback = try XCTUnwrap(URL(string: "com.example.app://auth/callback?error=merge_required&ticket=tk-1"))
        let result = try await makeClient(mock).membership.completeNativeSocialSignIn(callbackUrl: callback, codeVerifier: "v-1")
        XCTAssertEqual(result, .failed(error: "merge_required", provider: nil))
        XCTAssertNil(mock.lastRequest)
    }

    // MARK: - the merge call

    func testMergePostsTheTicketPasswordAndVerifierWithNoCredentialsAndSignsTheClientIn() async throws {
        let mock = MockHTTPExecutor()
        mock.responseBody = Data(#"""
        {"bearerToken":"m.e.rged","sessionId":"s-1","userId":"usr_1","displayName":"Owner Person",
         "expiresAt":"2026-12-31T10:00:00Z","meta":{"credentialVersion":"cv-3"},
         "responseStatus":{"isSuccess":true}}
        """#.utf8)
        let client = try makeClient(mock, bearerToken: "old-jwt")

        let auth = try await client.membership.mergeSocialSignIn(
            "google", ticket: "tk-1", password: "secret1", codeVerifier: String(repeating: "v", count: 43), env: "TEST"
        )

        let request = try XCTUnwrap(mock.lastRequest)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://\(germanyHost)/v3/membership/auth/social/google/merge")
        XCTAssertEqual(try body(mock), [
            "ticket": "tk-1", "password": "secret1", "codeVerifier": String(repeating: "v", count: 43),
        ])
        XCTAssertEqual(request.value(forHTTPHeaderField: "norbix-env"), "TEST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "norbix-project-id"), germany)
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"), "the merge sends no old token")
        XCTAssertEqual(auth, AuthResponse(
            bearerToken: "m.e.rged", userId: "usr_1", displayName: "Owner Person",
            expiration: ISO8601DateFormatter().date(from: "2026-12-31T10:00:00Z"),
            credentialVersion: "cv-3"
        ))

        _ = try await client.echo.echo([:])
        XCTAssertEqual(mock.lastRequest?.value(forHTTPHeaderField: "Authorization"), "Bearer m.e.rged",
                       "the client uses the new token, as after login")
    }

    func testMergeAfterANativeSignInLeavesTheVerifierOutAndSendsNoApiKey() async throws {
        let mock = MockHTTPExecutor()
        mock.responseBody = Data(#"{"bearerToken":"t"}"#.utf8)
        let client = try NorbixApiClient(projectId: "pr_1", apiKey: "ak-1", baseUrl: "https://api.test", executor: mock)

        _ = try await client.membership.mergeSocialSignIn("apple", ticket: "tk-2", password: "pw", codeVerifier: "")

        XCTAssertEqual(mock.lastRequest?.url?.absoluteString, "https://api.test/v3/membership/auth/social/apple/merge")
        XCTAssertEqual(try body(mock), ["ticket": "tk-2", "password": "pw"])
        XCTAssertNil(mock.lastRequest?.value(forHTTPHeaderField: "Authorization"), "an API key on the client must not be sent")
        XCTAssertNil(mock.lastRequest?.value(forHTTPHeaderField: "norbix-env"), "PROD sends no env header")
        XCTAssertNil(mock.lastRequest?.value(forHTTPHeaderField: "mode"))
    }

    func testMergeUsesTheVerifierTheCompleteStepHandedBack() async throws {
        let mock = MockHTTPExecutor()
        mock.responseBody = Data(#"{"bearerToken":"t"}"#.utf8)
        let membership = try makeClient(mock).membership
        let start = try membership.beginNativeSocialSignIn("github", returnUrl: "com.example.app://auth/callback")
        let callback = try XCTUnwrap(URL(string: "com.example.app://auth/callback?error=merge_required&provider=github&ticket=tk-3"))

        guard case let .mergeRequired(provider, ticket, _, codeVerifier) =
            try await membership.completeNativeSocialSignIn(callbackUrl: callback, start: start)
        else { return XCTFail("expected .mergeRequired") }
        _ = try await membership.mergeSocialSignIn(provider, ticket: ticket, password: "pw", codeVerifier: codeVerifier, env: start.env)

        XCTAssertEqual(mock.lastRequest?.url?.path, "/v3/membership/auth/social/github/merge")
        XCTAssertEqual(try body(mock), ["ticket": "tk-3", "password": "pw", "codeVerifier": start.codeVerifier])
    }

    // MARK: - the merge route's refusals

    func testWrongPasswordSurfacesAttemptsLeftAndKeepsTheToken() async throws {
        let mock = MockHTTPExecutor()
        (mock.responseStatus, mock.responseBody) = refusal(
            status: 401, code: "CM-ERRORS-MEMBERSHIP-069", message: "The password is wrong. 4 tries left.",
            context: #"{"Reason":"wrong_password","NextStep":"Ask for the password again and call the merge route with the same ticket.","AttemptsLeft":"4"}"#
        )
        let client = try makeClient(mock, bearerToken: "kept")
        do {
            _ = try await client.membership.mergeSocialSignIn("google", ticket: "tk-1", password: "nope")
            XCTFail("expected the merge to fail")
        } catch let error as NorbixError {
            XCTAssertEqual(error.httpStatus, 401)
            XCTAssertEqual(error.errorCode, NorbixError.socialMergeWrongPasswordErrorCode)
            XCTAssertEqual(error.errors.first?.context["Reason"], "wrong_password")
            XCTAssertEqual(error.errors.first?.context["AttemptsLeft"], "4")
            XCTAssertEqual(error.socialMergeAttemptsLeft, 4)
            XCTAssertNil(error.socialMergeRequired, "a wrong password is not a merge_required answer")
        }
        _ = try? await client.echo.echo([:])
        XCTAssertEqual(mock.lastRequest?.value(forHTTPHeaderField: "Authorization"), "Bearer kept",
                       "a refused merge keeps the client's token")
    }

    func testTheLastWrongPasswordSpendsTheTicket() async throws {
        let mock = MockHTTPExecutor()
        (mock.responseStatus, mock.responseBody) = refusal(
            status: 401, code: "CM-ERRORS-MEMBERSHIP-069", message: "The password is wrong and the ticket is used up. Start the sign-in again.",
            context: #"{"Reason":"wrong_password","NextStep":"Start the social sign-in again; a new merge_required answer gives a new ticket.","AttemptsLeft":"0"}"#
        )
        do {
            _ = try await makeClient(mock).membership.mergeSocialSignIn("google", ticket: "tk-1", password: "nope")
            XCTFail("expected the merge to fail")
        } catch let error as NorbixError {
            XCTAssertEqual(error.socialMergeAttemptsLeft, 0)
            XCTAssertEqual(error.errors.first?.context["NextStep"], "Start the social sign-in again; a new merge_required answer gives a new ticket.")
        }
    }

    func testAnInvalidTicketIsASurfacedRefusal() async throws {
        let mock = MockHTTPExecutor()
        (mock.responseStatus, mock.responseBody) = refusal(
            status: 400, code: "CM-ERRORS-MEMBERSHIP-070", message: "The merge ticket cannot be used: expired. Start the sign-in again.",
            context: #"{"Reason":"ticket_invalid","NextStep":"Start the social sign-in again; a new merge_required answer gives a new ticket.","Detail":"expired"}"#
        )
        do {
            _ = try await makeClient(mock).membership.mergeSocialSignIn("google", ticket: "tk-old", password: "pw", codeVerifier: "v")
            XCTFail("expected the merge to fail")
        } catch let error as NorbixError {
            XCTAssertEqual(error.httpStatus, 400)
            XCTAssertEqual(error.errorCode, NorbixError.socialMergeTicketInvalidErrorCode)
            XCTAssertEqual(error.errors.first?.context["Reason"], "ticket_invalid")
            XCTAssertNil(error.socialMergeAttemptsLeft)
            XCTAssertNil(error.socialMergeRequired)
        }
    }

    // MARK: - the error helper (native sign-in answers merge_required as a 409)

    func testSignInWithIdTokenSurfacesMergeRequiredThroughTheErrorHelper() async throws {
        let mock = MockHTTPExecutor()
        mock.responseStatus = 409
        mock.responseBody = Data(Self.mergeRequiredBody.utf8)
        let client = try makeClient(mock, bearerToken: "kept")
        do {
            _ = try await client.membership.signInWithIdToken(provider: "google", idToken: "h.p.s")
            XCTFail("expected merge_required")
        } catch let error as NorbixError {
            XCTAssertEqual(error.httpStatus, 409)
            XCTAssertEqual(error.errorCode, NorbixError.socialMergeRequiredErrorCode)
            XCTAssertTrue(error.isSocialMergeRequired)
            let merge = try XCTUnwrap(error.socialMergeRequired)
            XCTAssertEqual(merge.provider, "google")
            XCTAssertEqual(merge.ticket, "tk-1")
            XCTAssertEqual(merge.email, "o***@example.com")
            XCTAssertEqual(merge.message, "This e-mail already has an account that signed up with a password and has not verified the e-mail. Enter that account's password to connect google to it.")
            XCTAssertEqual(merge.nextStep?.hasPrefix("Ask the person for the password of the existing account (o***@example.com)"), true)
            XCTAssertEqual(NorbixError.socialMergeRequired(error as Error), merge)
            XCTAssertNil(error.socialMergeAttemptsLeft)
        }
        _ = try? await client.echo.echo([:])
        XCTAssertEqual(mock.lastRequest?.value(forHTTPHeaderField: "Authorization"), "Bearer kept",
                       "merge_required keeps the client's token until the merge signs it in")
    }

    func testTheErrorHelperReadsTheValuesFromResponseStatusMetaToo() {
        let error = NorbixError.fromHTTPResponse(status: 409, data: Data(#"""
        {"responseStatus":{"errorCode":"CM-ERRORS-MEMBERSHIP-068","message":"Enter the password.",
         "meta":{"Reason":"merge_required","Provider":"apple","Email":"a***@example.com","Ticket":"tk-9","NextStep":"Ask."}}}
        """#.utf8))
        XCTAssertEqual(error.socialMergeRequired, SocialMergeRequired(
            provider: "apple", ticket: "tk-9", email: "a***@example.com", message: "Enter the password.", nextStep: "Ask."
        ))
    }

    func testTheErrorHelperIsNilForOtherErrorsAndForAnAnswerWithoutATicket() {
        let emailInUse = NorbixError.fromHTTPResponse(status: 400, data: Data(#"""
        {"responseStatus":{"errorCode":"CM-ERRORS-MEMBERSHIP-054","message":"Refused.","errors":[{"errorCode":"CM-ERRORS-MEMBERSHIP-054","message":"Refused.","context":{"Reason":"email_in_use","Ticket":"never"}}]}}
        """#.utf8))
        XCTAssertNil(emailInUse.socialMergeRequired)
        XCTAssertFalse(emailInUse.isSocialMergeRequired)

        let noTicket = NorbixError.fromHTTPResponse(status: 409, data: Data(#"""
        {"responseStatus":{"errorCode":"CM-ERRORS-MEMBERSHIP-068","message":"Odd.","errors":[{"errorCode":"CM-ERRORS-MEMBERSHIP-068","message":"Odd.","context":{"Reason":"merge_required","Provider":"google"}}]}}
        """#.utf8))
        XCTAssertNil(noTicket.socialMergeRequired, "without a ticket there is nothing to merge with")

        XCTAssertNil(NorbixError.socialMergeRequired(URLError(.notConnectedToInternet)))
        XCTAssertNil(NorbixError(message: "plain").socialMergeRequired)
        XCTAssertNil(NorbixError(message: "plain").socialMergeAttemptsLeft)
    }

    func testTheHelperFindsTheMergeEntryAmongSeveralErrors() {
        let error = NorbixError.fromHTTPResponse(status: 409, data: Data(#"""
        {"responseStatus":{"errorCode":"CM-ERRORS-MEMBERSHIP-001","message":"First.","errors":[
          {"errorCode":"CM-ERRORS-MEMBERSHIP-001","message":"First.","context":{"Provider":"x","Ticket":"wrong-entry"}},
          {"errorCode":"CM-ERRORS-MEMBERSHIP-068","message":"Merge.","context":{"Reason":"merge_required","Provider":"github","Ticket":"tk-4","Email":"g***@example.com"}}
        ]}}
        """#.utf8))
        XCTAssertEqual(error.socialMergeRequired, SocialMergeRequired(
            provider: "github", ticket: "tk-4", email: "g***@example.com", message: "Merge.", nextStep: nil
        ))
    }
}
