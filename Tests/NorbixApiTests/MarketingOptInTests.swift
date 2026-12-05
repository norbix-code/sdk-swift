import XCTest
@testable import NorbixApi
import NorbixCore

/// Sign-up with e-mail, user name and phone takes `marketingOptIn`. true or
/// false goes out as given; left out, the key is not sent and the person
/// starts with marketing off.
final class MarketingOptInTests: XCTestCase {

    private func makeClient(_ mock: MockHTTPExecutor) throws -> NorbixApiClient {
        let config = try NorbixConfig(
            projectId: "proj_signup",
            auth: .apiKey("sk_test"),
            baseUrl: "https://gateway.example.test",
            version: "v2"
        )
        return NorbixApiClient(config: config, executor: mock)
    }

    private typealias SignUp = (NorbixApiClient, [String: Any], Bool?) async throws -> Any?

    private func sentBody(_ mock: MockHTTPExecutor) throws -> [String: Any] {
        let body = try XCTUnwrap(mock.lastRequest?.httpBody)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
    }

    private func check(path: String, request: [String: String], call: SignUp) async throws {
        for choice in [true, false] {
            let mock = MockHTTPExecutor()
            _ = try await call(try makeClient(mock), request, choice)
            let sent = try XCTUnwrap(mock.lastRequest)
            XCTAssertEqual(sent.httpMethod, "POST")
            XCTAssertEqual(sent.url?.absoluteString, "https://gateway.example.test\(path)")
            let json = try sentBody(mock)
            XCTAssertEqual(json["marketingOptIn"] as? Bool, choice)
            for (key, value) in request { XCTAssertEqual(json[key] as? String, value) }
            XCTAssertEqual(json.count, request.count + 1)
        }

        let mock = MockHTTPExecutor()
        _ = try await call(try makeClient(mock), request, nil)
        let sent = try XCTUnwrap(mock.lastRequest)
        XCTAssertEqual(sent.httpMethod, "POST")
        XCTAssertEqual(sent.url?.absoluteString, "https://gateway.example.test\(path)")
        let json = try sentBody(mock)
        XCTAssertNil(json["marketingOptIn"], "left out, marketingOptIn must not be sent")
        XCTAssertEqual(json as? [String: String], request)
    }

    func testSaveEmailUserSendsMarketingOptInOnlyWhenGiven() async throws {
        try await check(path: "/v2/membership/auth/register/email",
                        request: ["email": "ada@example.test", "password": "secret1"]) { client, request, choice in
            try await client.membership.saveEmailUser(request, marketingOptIn: choice)
        }
    }

    func testSaveUserNameUserSendsMarketingOptInOnlyWhenGiven() async throws {
        try await check(path: "/v2/membership/auth/register/user-name",
                        request: ["userName": "ada", "password": "secret1"]) { client, request, choice in
            try await client.membership.saveUserNameUser(request, marketingOptIn: choice)
        }
    }

    func testSavePhoneUserSendsMarketingOptInOnlyWhenGiven() async throws {
        try await check(path: "/v2/membership/auth/register/phone",
                        request: ["phone": "+14155550100", "password": "secret1"]) { client, request, choice in
            try await client.membership.savePhoneUser(request, marketingOptIn: choice)
        }
    }

    func testTheParameterWinsOverTheRequestAndLeftOutKeepsIt() async throws {
        let mock = MockHTTPExecutor()
        let client = try makeClient(mock)

        _ = try await client.membership.saveEmailUser(["email": "ada@example.test", "marketingOptIn": true], marketingOptIn: false)
        XCTAssertEqual(try sentBody(mock)["marketingOptIn"] as? Bool, false)

        _ = try await client.membership.saveEmailUser(["email": "ada@example.test", "marketingOptIn": true])
        XCTAssertEqual(try sentBody(mock)["marketingOptIn"] as? Bool, true)
    }
}
