import Foundation

/// One Server-Sent Events message: the `event:` field ("message" when absent),
/// the joined `data:` lines and the last `id:` seen.
public struct SseMessage: Sendable, Equatable {
    public var event: String
    public var data: String
    public var id: String?

    public init(event: String = "message", data: String, id: String? = nil) {
        self.event = event
        self.data = data
        self.id = id
    }
}

/// Incremental SSE wire parser: feed it bytes as they arrive, it returns the
/// complete messages. Handles LF, CRLF and CR line ends (also a CRLF split
/// across two chunks), comment lines (`:` — the gateway's keep-alives),
/// multi-line `data:` (joined with "\n") and the one space after a colon.
/// `retry:` is ignored: the client owns its reconnect policy.
public struct SseLineParser: Sendable {
    private var buffer = Data()
    private var heldCr = false
    private var event = "message"
    private var dataLines: [String] = []
    private var lastId: String?

    public init() {}

    /// Feeds one chunk; returns the messages it completed.
    public mutating func feed(_ chunk: Data) -> [SseMessage] {
        var out: [SseMessage] = []
        for byte in chunk {
            if heldCr {
                heldCr = false
                // CRLF: the LF ends the line the CR already ended.
                if byte == 0x0A { continue }
            }
            switch byte {
            case 0x0A:
                line(&out)
            case 0x0D:
                line(&out)
                heldCr = true
            default:
                buffer.append(byte)
            }
        }
        return out
    }

    /// Ends the stream: a last line without a line end is still read.
    public mutating func finish() -> [SseMessage] {
        var out: [SseMessage] = []
        if !buffer.isEmpty { line(&out) }
        return out
    }

    private mutating func line(_ out: inout [SseMessage]) {
        let text = String(decoding: buffer, as: UTF8.self)
        buffer.removeAll(keepingCapacity: true)
        if text.isEmpty {
            dispatch(&out)
            return
        }
        if text.hasPrefix(":") { return } // comment / keep-alive
        let field: Substring
        var value: Substring
        if let colon = text.firstIndex(of: ":") {
            field = text[..<colon]
            value = text[text.index(after: colon)...]
            if value.hasPrefix(" ") { value = value.dropFirst() }
        } else {
            field = Substring(text)
            value = ""
        }
        switch field {
        case "event": event = String(value)
        case "data": dataLines.append(String(value))
        case "id": lastId = String(value)
        default: break
        }
    }

    private mutating func dispatch(_ out: inout [SseMessage]) {
        defer {
            event = "message"
            dataLines = []
        }
        if dataLines.isEmpty && event == "message" { return }
        out.append(SseMessage(event: event, data: dataLines.joined(separator: "\n"), id: lastId))
    }
}

/// One gateway frame read from an SSE message.
public struct SseFrame: Sendable, Equatable {
    /// `onConnect`, `picture.progress`, … — the name after `cmd.`; `nil` when
    /// the selector is not a command.
    public var command: String?
    /// The parsed JSON body.
    public var body: NorbixJSON
}

/// Reads one SSE message the way the gateway (ServiceStack server events)
/// writes it: `data: <selector> <json>`, where the selector is `cmd.<name>` or
/// `<channel>@cmd.<name>`. A bare JSON `data:` (selector in `event:`) is
/// accepted too. `nil` when the body is not JSON.
public func parseSseFrame(_ message: SseMessage) -> SseFrame? {
    let data = message.data.drop(while: { $0 == " " || $0 == "\t" })
    var selector = Substring(message.event)
    var json = data
    if !(data.hasPrefix("{") || data.hasPrefix("[")) {
        guard let space = data.firstIndex(of: " "), space != data.startIndex else { return nil }
        selector = data[..<space]
        json = data[data.index(after: space)...]
    }
    guard let parsed = try? JSONSerialization.jsonObject(with: Data(json.utf8), options: [.fragmentsAllowed]) else {
        return nil
    }
    let cmd = selector.lastIndex(of: "@").map { selector[selector.index(after: $0)...] } ?? selector
    let command = cmd.hasPrefix("cmd.") ? String(cmd.dropFirst(4)) : nil
    return SseFrame(command: command, body: NorbixJSON(any: parsed))
}
