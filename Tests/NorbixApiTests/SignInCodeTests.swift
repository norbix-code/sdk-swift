import XCTest
@testable import NorbixApi
import NorbixCore

/// The second sign-in step of a project that asks for an e-mailed code after
/// the password (gateway 912e68b30, project setting `RequireSignInEmailCode`).
/// A right password with no code answers 401 `CM-ERRORS-MEMBERSHIP-USERS-055`;
/// the same request with `meta.signInCode` signs the user in. Every test uses
/// the mock executor, so no real gateway is contacted.
final class SignInCodeTests: XCTestCase {

    private static let userName = "tom.baker@bookclub.example"

    /// The gateway's own answer, byte for byte.
    private static let codeNeededBody = #"""
    {"responseStatus":{"errorCode":"CM-ERRORS-MEMBERSHIP-USERS-055","message":"A sign-in code was sent to to•••@bookclub.example. Enter it to finish signing in.","stackTrace":"\n","meta":{"method":"EmailCode","sentTo":"to•••@bookclub.example"}}}
    """#

    private static let signedInBody = #"""
    {"userId":"u1","sessionId":"s1","userName":"tom.baker@bookclub.example","bearerToken":"jwt-1","responseStatus":{"isSuccess":true}}
    """#

    /// A client with a project id and no credentials, built from a config so
    /// `NORBIX_API_KEY` / `NORBIX_BEARER_TOKEN` in the environment cannot leak in.
    private func makeClient(_ mock: MockHTTPExecutor, auth: NorbixAuth = .unauthenticated) throws -> NorbixApiClient {
        let config = try NorbixConfig(
            projectId: "proj_bookclub",
            auth: auth,
            baseUrl: "https://gateway.example.test",
            version: "v3"
        )
        return NorbixApiClient(config: config, executor: mock)
    }

    private func body(of request: URLRequest?) throws -> [String: Any] {
        let data = try XCTUnwrap(request?.httpBody)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func refusal(code: String, message: String = "Refused.") -> String {
        #"{"responseStatus":{"errorCode":"\#(code)","message":"\#(message)","stackTrace":"\n"}}"#
    }

    /// Signs in against a mock that answers `status` + `body`, and hands back
    /// the error and the mock.
    private func failedLogin(
        status: Int = 401,
        body: String,
        credentials: LoginCredentials = LoginCredentials(userName: SignInCodeTests.userName, password: "secret1"),
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws -> (error: NorbixError, mock: MockHTTPExecutor, client: NorbixApiClient) {
        let mock = MockHTTPExecutor()
        mock.responseStatus = status
        mock.responseBody = Data(body.utf8)
        let client = try makeClient(mock)
        do {
            _ = try await client.login(credentials)
            XCTFail("expected the sign-in to fail", file: file, line: line)
            return (NorbixError(message: "no error"), mock, client)
        } catch {
            return (try XCTUnwrap(error as? NorbixError, file: file, line: line), mock, client)
        }
    }

    // MARK: - The answers

    func testCodeNeededCarriesKindMethodAndTheMaskedAddress() async throws {
        let (error, mock, client) = try await failedLogin(body: Self.codeNeededBody)

        XCTAssertEqual(
            error.signInCode,
            SignInCodeStep(kind: .codeNeeded, method: "EmailCode", sentTo: "to•••@bookclub.example")
        )
        XCTAssertTrue(error.isSignInCodeError)
        XCTAssertTrue(NorbixError.isSignInCodeError(error))
        XCTAssertEqual(error.errorCode, NorbixError.signInCodeNeededErrorCode)
        XCTAssertEqual(error.code, "CM-ERRORS-MEMBERSHIP-USERS-055")
        XCTAssertEqual(error.httpStatus, 401)
        XCTAssertEqual(
            error.message,
            "A sign-in code was sent to to•••@bookclub.example. Enter it to finish signing in."
        )
        XCTAssertEqual(error.meta, ["method": "EmailCode", "sentTo": "to•••@bookclub.example"])
        XCTAssertEqual(error.body, Self.codeNeededBody)

        // Nobody is signed in, and the 401 was not sent again: a second
        // request would e-mail a second code.
        XCTAssertEqual(mock.capturedRequests.count, 1)
        XCTAssertEqual(mock.lastRequest?.url?.path, "/auth")
        XCTAssertNil(mock.lastRequest?.value(forHTTPHeaderField: "Authorization"))
        mock.responseStatus = 200
        mock.responseBody = Data("{}".utf8)
        do {
            _ = try await client.auth.authenticate([:], bearerToken: nil)
        } catch {
            XCTFail("the raw call is unauthenticated and must still go out: \(error)")
        }
        XCTAssertNil(mock.lastRequest?.value(forHTTPHeaderField: "Authorization"))
    }

    func testTheOtherAnswersCarryTheirKind() async throws {
        let cases: [(String, SignInCodeKind)] = [
            (NorbixError.signInCodeWrongErrorCode, .wrongCode),
            (NorbixError.signInCodeLockedErrorCode, .locked),
            (NorbixError.signInCodeTooManyErrorCode, .tooManyCodes),
            (NorbixError.signInCodeCannotSendErrorCode, .cannotSend),
        ]
        for (code, kind) in cases {
            let (error, mock, _) = try await failedLogin(body: refusal(code: code))

            XCTAssertEqual(error.signInCode, SignInCodeStep(kind: kind), code)
            XCTAssertEqual(error.errorCode, code)
            XCTAssertEqual(error.httpStatus, 401)
            XCTAssertEqual(error.message, "Refused.")
            XCTAssertTrue(error.meta.isEmpty)
            XCTAssertEqual(mock.capturedRequests.count, 1, code)
        }
    }

    func testTheCodeConstants() {
        XCTAssertEqual(NorbixError.signInCodeNeededErrorCode, "CM-ERRORS-MEMBERSHIP-USERS-055")
        XCTAssertEqual(NorbixError.signInCodeWrongErrorCode, "CM-ERRORS-MEMBERSHIP-USERS-056")
        XCTAssertEqual(NorbixError.signInCodeLockedErrorCode, "CM-ERRORS-MEMBERSHIP-USERS-057")
        XCTAssertEqual(NorbixError.signInCodeTooManyErrorCode, "CM-ERRORS-MEMBERSHIP-USERS-058")
        XCTAssertEqual(NorbixError.signInCodeCannotSendErrorCode, "CM-ERRORS-MEMBERSHIP-USERS-059")
        XCTAssertEqual(
            SignInCodeKind.allCases.map(\.rawValue),
            ["codeNeeded", "wrongCode", "locked", "tooManyCodes", "cannotSend"]
        )
    }

    func testAWrongPasswordStaysThePlainError() async throws {
        let (error, mock, _) = try await failedLogin(
            body: refusal(code: "CM-ERRORS-MEMBERSHIP-USERS-001", message: "Invalid user name or password.")
        )

        XCTAssertNil(error.signInCode)
        XCTAssertFalse(error.isSignInCodeError)
        XCTAssertFalse(NorbixError.isSignInCodeError(error))
        XCTAssertEqual(error.errorCode, "CM-ERRORS-MEMBERSHIP-USERS-001")
        XCTAssertEqual(error.httpStatus, 401)
        XCTAssertEqual(mock.capturedRequests.count, 1)
    }

    func testTheHelperReadsOnlyA401WithOneOfTheCodes() {
        // The same code on another status is not the second step.
        XCTAssertNil(NorbixError(message: "x", status: 400, code: NorbixError.signInCodeNeededErrorCode).signInCode)
        // Found in the errors list, with method / sentTo from that entry.
        let listed = NorbixError(
            message: "x", status: 401, code: "HTTP_401",
            errors: [NorbixErrorItem(
                errorCode: NorbixError.signInCodeNeededErrorCode,
                context: ["method": "EmailCode", "sentTo": "an•••@bookclub.example"]
            )]
        )
        XCTAssertEqual(
            listed.signInCode,
            SignInCodeStep(kind: .codeNeeded, method: "EmailCode", sentTo: "an•••@bookclub.example")
        )
        XCTAssertFalse(NorbixError.isSignInCodeError(URLError(.notConnectedToInternet)))
    }

    // MARK: - The request

    func testNoCodeSendsTheSameBodyAsBefore() async throws {
        let mock = MockHTTPExecutor()
        mock.responseBody = Data(Self.signedInBody.utf8)
        let client = try makeClient(mock)

        _ = try await client.login(LoginCredentials(userName: Self.userName, password: "secret1"))

        let sent = try body(of: mock.lastRequest)
        XCTAssertEqual(Set(sent.keys), ["userName", "password", "provider", "rememberMe"])
        XCTAssertNil(sent["meta"])

        // An empty code is no code.
        _ = try await client.login(LoginCredentials(userName: Self.userName, password: "secret1", signInCode: ""))
        // (The key order of a Swift dictionary is not fixed, so the two
        // bodies are compared as values.)
        XCTAssertEqual(
            try body(of: mock.capturedRequests[1]) as NSDictionary,
            [
                "userName": Self.userName,
                "password": "secret1",
                "provider": "credentials",
                "rememberMe": false,
            ] as NSDictionary
        )
        XCTAssertEqual(sent as NSDictionary, try body(of: mock.capturedRequests[1]) as NSDictionary)
    }

    func testTheSecondRequestCarriesTheCodeInMeta() async throws {
        let mock = MockHTTPExecutor()
        mock.responseQueue = [
            (status: 401, body: Data(Self.codeNeededBody.utf8), headers: [:]),
            (status: 200, body: Data(Self.signedInBody.utf8), headers: [:]),
        ]
        let client = try makeClient(mock)

        do {
            _ = try await client.login(LoginCredentials(userName: Self.userName, password: "secret1", rememberMe: true))
            XCTFail("expected CM-ERRORS-MEMBERSHIP-USERS-055")
        } catch let error as NorbixError {
            XCTAssertEqual(error.signInCode?.kind, .codeNeeded)
        }
        let answer = try await client.login(
            LoginCredentials(userName: Self.userName, password: "secret1", rememberMe: true, signInCode: "123456")
        )

        XCTAssertEqual(answer.bearerToken, "jwt-1")
        XCTAssertEqual(mock.capturedRequests.count, 2)
        let first = try body(of: mock.capturedRequests[0])
        let second = try body(of: mock.capturedRequests[1])
        XCTAssertNil(first["meta"])
        XCTAssertEqual(second["meta"] as? [String: String], ["signInCode": "123456"])
        // Everything else is the same request again.
        XCTAssertEqual(second["userName"] as? String, Self.userName)
        XCTAssertEqual(second["password"] as? String, "secret1")
        XCTAssertEqual(second["provider"] as? String, "credentials")
        XCTAssertEqual(second["rememberMe"] as? Bool, true)
        XCTAssertEqual(Set(second.keys), Set(first.keys).union(["meta"]))
    }

    func testTheRawCallKeepsTheCallersOwnMeta() async throws {
        let mock = MockHTTPExecutor()
        mock.responseBody = Data(Self.signedInBody.utf8)
        let client = try makeClient(mock)

        _ = try await client.auth.authenticate([
            "provider": "credentials",
            "userName": Self.userName,
            "password": "secret1",
            "meta": ["device": "iPhone", "signInCode": "123456"],
        ])

        let sent = try body(of: mock.lastRequest)
        XCTAssertEqual(sent["meta"] as? [String: String], ["device": "iPhone", "signInCode": "123456"])
    }

    func testAStoredTokenIsNotSentAndNotDroppedByTheRefusal() async throws {
        let mock = MockHTTPExecutor()
        mock.responseStatus = 401
        mock.responseBody = Data(Self.codeNeededBody.utf8)
        let client = try makeClient(mock, auth: .bearerToken("old-token"))

        do {
            _ = try await client.login(LoginCredentials(userName: Self.userName, password: "secret1"))
            XCTFail("expected CM-ERRORS-MEMBERSHIP-USERS-055")
        } catch let error as NorbixError {
            XCTAssertEqual(error.signInCode?.kind, .codeNeeded)
        }

        XCTAssertEqual(mock.capturedRequests.count, 1)
        XCTAssertNil(mock.lastRequest?.value(forHTTPHeaderField: "Authorization"))
    }
}
