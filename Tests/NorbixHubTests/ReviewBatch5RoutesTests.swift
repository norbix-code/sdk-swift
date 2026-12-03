import XCTest
@testable import NorbixHub
import NorbixCore

/// Review batch 5 account routes — current month costs and the signed-in team member's own email
/// choices — with a token only (no `accountId`), checked on the mock executor (verb, resolved
/// path, auth header, body). Never a real gateway.
final class HubReviewBatch5RoutesTests: XCTestCase {
    private func makeClient(_ mock: MockHTTPExecutor) throws -> NorbixHubClient {
        mock.responseBody = Data(#"{"responseStatus":{}}"#.utf8)
        return try NorbixHubClient(projectId: "proj", bearerToken: "token", executor: mock)
    }

    func testGetAccountCurrentMonthCosts() async throws {
        let mock = MockHTTPExecutor()
        let client = try makeClient(mock)

        _ = try await client.account.getAccountCurrentMonthCosts()

        XCTAssertEqual(mock.lastRequest?.httpMethod, "GET")
        XCTAssertEqual(mock.lastRequest?.url?.path, "/v3/account/costs/current-month")
        XCTAssertEqual(mock.lastRequest?.value(forHTTPHeaderField: "Authorization"), "Bearer token")
    }

    func testGetMyEmailPreferences() async throws {
        let mock = MockHTTPExecutor()
        let client = try makeClient(mock)

        _ = try await client.account.getMyEmailPreferences()

        XCTAssertEqual(mock.lastRequest?.httpMethod, "GET")
        XCTAssertEqual(mock.lastRequest?.url?.path, "/v3/account/me/email-preferences")
        XCTAssertEqual(mock.lastRequest?.value(forHTTPHeaderField: "Authorization"), "Bearer token")
    }

    func testUpdateMyEmailPreferencesSendsOnlyTheGivenFields() async throws {
        let mock = MockHTTPExecutor()
        let client = try makeClient(mock)

        _ = try await client.account.updateMyEmailPreferences(["newsAndOffers": false])

        XCTAssertEqual(mock.lastRequest?.httpMethod, "PUT")
        XCTAssertEqual(mock.lastRequest?.url?.path, "/v3/account/me/email-preferences")
        XCTAssertEqual(mock.lastRequest?.value(forHTTPHeaderField: "Authorization"), "Bearer token")
        let data = try XCTUnwrap(mock.lastRequest?.httpBody)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(body["newsAndOffers"] as? Bool, false)
        XCTAssertNil(body["gettingStartedTips"])
    }
}
