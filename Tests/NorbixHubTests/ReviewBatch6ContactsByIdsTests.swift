import XCTest
@testable import NorbixHub
import NorbixCore

/// Review batch 6: the contacts list looks contacts up by exact ids — contact ids (`ct_…`) or
/// login ids (`usr_…`), at most 200 — so a screen can name the `usr_…` ids it shows in one call.
/// Each id is its own query entry. Checked on the mock executor, never a real gateway.
final class HubReviewBatch6ContactsByIdsTests: XCTestCase {
    func testGetAllContactsSendsEachIdAsItsOwnQueryEntry() async throws {
        let mock = MockHTTPExecutor()
        mock.responseBody = Data(#"{"items":[]}"#.utf8)
        let client = try NorbixHubClient(projectId: "proj", bearerToken: "token", executor: mock)
        let ids = ["ct_3dmq99Q8Qqk93jitChgNGW", "usr_2R5So1Lbfc7MNr5lkY522S"]

        _ = try await client.membership.getAllContacts(["ids": ids, "pageSize": 2])

        XCTAssertEqual(mock.lastRequest?.httpMethod, "GET")
        XCTAssertEqual(mock.lastRequest?.url?.path, "/v3/membership/users")
        let url = try XCTUnwrap(mock.lastRequest?.url)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.filter { $0.name == "ids" }.map(\.value), ids)
        XCTAssertEqual(items.first { $0.name == "pageSize" }?.value, "2")
    }
}
