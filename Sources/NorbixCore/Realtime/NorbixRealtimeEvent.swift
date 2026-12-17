import Foundation

/// One realtime event, as the gateway sends it to an app user (the gateway's
/// `RealtimeEnvelope`). A workflow `sse.publish` step sends:
///
/// ```json
/// { "channel": "inapp", "eventName": "picture.progress", "projectId": "pr_…",
///   "notificationId": null, "createdAtUtc": "2026-12-17T10:00:00.0000000Z",
///   "payload": { "type": "event",
///                "data": { "workflowId": "wf_…", "runId": "wfr_…", "stepId": "progress",
///                          "pictureId": "pic-7", "percent": "40" } } }
/// ```
public struct NorbixRealtimeEvent: Sendable, Equatable {
    /// The event name (`eventName`), e.g. `picture.progress`. A workflow step
    /// with no event name sends `workflow.step.{stepId}`.
    public let name: String
    /// The channel family: `inapp` for events sent to a user or to everyone.
    public let channel: String
    public let projectId: String
    /// Set when the event was also stored in the user's inbox (`persist`).
    public let notificationId: String?
    /// When the gateway sent it, as ISO-8601 text.
    public let createdAt: String
    /// `payload.type` (`event` unless the sender set `payloadType`).
    public let type: String?
    /// The values: `payload.data` (workflow / trigger events: the mapped
    /// tokens, plus `workflowId`, `runId`, `stepId` or `sourceEvent`), or the
    /// payload's own fields for typed payloads that have no `data`.
    public let data: [String: NorbixJSON]
    /// The whole payload as sent.
    public let payload: NorbixJSON?

    public init(
        name: String,
        channel: String = "inapp",
        projectId: String = "",
        notificationId: String? = nil,
        createdAt: String = "",
        type: String? = nil,
        data: [String: NorbixJSON] = [:],
        payload: NorbixJSON? = nil
    ) {
        self.name = name
        self.channel = channel
        self.projectId = projectId
        self.notificationId = notificationId
        self.createdAt = createdAt
        self.type = type
        self.data = data
        self.payload = payload
    }

    /// Reads an envelope; `nil` when it has no `eventName`.
    public init?(envelope: NorbixJSON) {
        guard case .object(let o) = envelope, case .string(let name)? = o["eventName"] else { return nil }
        let payload = o["payload"].flatMap { $0 == .null ? nil : $0 }
        var data: [String: NorbixJSON] = [:]
        if case .object(let p)? = payload {
            if case .object(let d)? = p["data"] {
                data = d
            } else {
                data = p.filter { $0.key != "type" }
            }
        }
        self.init(
            name: name,
            channel: o["channel"]?.stringValue ?? "",
            projectId: o["projectId"]?.stringValue ?? "",
            notificationId: o["notificationId"]?.stringValue,
            createdAt: o["createdAtUtc"]?.stringValue ?? "",
            type: payload?["type"]?.stringValue,
            data: data,
            payload: payload
        )
    }

    /// Decodes `data` into your own type.
    ///
    /// ```swift
    /// struct Progress: Decodable { let pictureId: String; let percent: String }
    /// let progress = try event.decode(Progress.self)
    /// ```
    public func decode<T: Decodable>(_ type: T.Type, decoder: JSONDecoder = JSONDecoder()) throws -> T {
        let json = try JSONSerialization.data(withJSONObject: data.mapValues { $0.anyValue })
        return try decoder.decode(T.self, from: json)
    }
}

/// Connection state, reported through `NorbixRealtimeClient.onStatus`.
public enum NorbixRealtimeStatus: String, Sendable, Equatable {
    case connecting
    case open
    case reconnecting
    /// The gateway answered 401 / 403 / 404 on connect. The client stops and
    /// does not reconnect.
    case refused
    case closed
}

/// Channel names the gateway authorizes (`project:{projectId}:{family}`).
public enum NorbixRealtimeChannel {
    /// `project:{projectId}:inapp` — events a workflow or trigger sends to
    /// everyone (`ToAll`). Events for one user need no channel.
    public static func inApp(_ projectId: String) -> String { "project:\(projectId):inapp" }
    /// `project:{projectId}:{family}`.
    public static func project(_ projectId: String, family: String) -> String { "project:\(projectId):\(family)" }
    /// `ai-chat:{projectId}:{authId}` — the signed-in user's own AI chat channel.
    public static func aiChat(_ projectId: String, authId: String) -> String { "ai-chat:\(projectId):\(authId)" }
}

/// Reconnect backoff: exponential with full jitter.
public struct NorbixRealtimeReconnect: Sendable, Equatable {
    public var enabled: Bool
    public var baseDelay: TimeInterval
    public var maxDelay: TimeInterval

    public init(enabled: Bool = true, baseDelay: TimeInterval = 0.5, maxDelay: TimeInterval = 10) {
        self.enabled = enabled
        self.baseDelay = baseDelay
        self.maxDelay = maxDelay
    }

    public static let standard = NorbixRealtimeReconnect()

    /// The longest wait before attempt `attempt` (0-based).
    public func ceiling(attempt: Int) -> TimeInterval {
        min(maxDelay, baseDelay * pow(2, Double(min(attempt, 30))))
    }
}
