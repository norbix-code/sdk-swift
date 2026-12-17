import XCTest
@testable import NorbixApi
@testable import NorbixCore

/// `NorbixApiClient.realtime()` opens the stream on the project's own API host
/// with the signed-in user's token and the same project / env / region headers
/// as every call, read at connect time (a renewed token is used next time).
final class RealtimeRequestTests: XCTestCase {
    func testTheStreamUsesTheProjectHostAndTheCurrentSession() throws {
        let config = try NorbixConfig(
            projectId: "pr_5XvmrTA6JVggZdmEE5bGdm",
            env: "TEST",
            region: "nb-eu-germany",
            auth: .bearerToken("old-token"),
            baseUrl: NorbixDefaults.apiBaseUrl,
            version: "v3"
        )
        let transport = Transport(config: config, executor: MockHTTPExecutor(), usesProjectHost: true)
        transport.config.auth = .bearerToken("renewed-token")

        let request = try transport.realtimeRequest(path: "/event-stream", query: [("channels", "project:pr_x:inapp")])
        XCTAssertEqual(request.url?.host, "pr-022c4aca9f9e4df787ab0a20c83c44b6.api.norbix.ai")
        XCTAssertEqual(request.url?.path, "/event-stream")
        XCTAssertEqual(request.url?.query, "channels=project:pr_x:inapp")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer renewed-token")
        XCTAssertEqual(request.value(forHTTPHeaderField: "norbix-project-id"), "pr_5XvmrTA6JVggZdmEE5bGdm")
        XCTAssertEqual(request.value(forHTTPHeaderField: "norbix-env"), "TEST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "nb-region"), "nb-eu-germany")
    }

    func testNoSessionNoStream() throws {
        let client = NorbixApiClient(
            config: try NorbixConfig(projectId: "pr_5XvmrTA6JVggZdmEE5bGdm", baseUrl: NorbixDefaults.apiBaseUrl, version: "v3"),
            executor: MockHTTPExecutor()
        )
        _ = client.realtime() // building it needs no session
        let transport = Transport(
            config: try NorbixConfig(projectId: "pr_5XvmrTA6JVggZdmEE5bGdm", baseUrl: NorbixDefaults.apiBaseUrl, version: "v3"),
            executor: MockHTTPExecutor(),
            usesProjectHost: true
        )
        XCTAssertThrowsError(try transport.realtimeRequest(path: "/event-stream")) { error in
            XCTAssertEqual((error as? NorbixError)?.code, "NORBIX_NOT_AUTHENTICATED")
        }
    }

    func testNoSessionIsFinalNotRetried() async throws {
        let client = NorbixApiClient(
            config: try NorbixConfig(projectId: "pr_5XvmrTA6JVggZdmEE5bGdm", baseUrl: NorbixDefaults.apiBaseUrl, version: "v3"),
            executor: MockHTTPExecutor()
        )
        let realtime = client.realtime()
        do {
            try await realtime.connect()
            XCTFail("connect must throw")
        } catch let error as NorbixError {
            XCTAssertEqual(error.code, "NORBIX_NOT_AUTHENTICATED")
        }
        XCTAssertEqual(realtime.status, .refused)
    }
}
