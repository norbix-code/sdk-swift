import Foundation

/// A JSON value that is `Sendable` and `Equatable`, used for the data of a
/// realtime event (`NorbixRealtimeEvent.data`).
///
/// ```swift
/// if case .string(let percent)? = event.data["percent"] { … }
/// let percent = event.data["percent"]?.stringValue
/// ```
public enum NorbixJSON: Sendable, Equatable, Hashable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: NorbixJSON])
    case array([NorbixJSON])
    case null

    /// The text of a `.string`, a number or bool written as text, else `nil`.
    public var stringValue: String? {
        switch self {
        case .string(let s): return s
        case .number(let n): return n.rounded() == n && abs(n) < 1e15 ? String(Int64(n)) : String(n)
        case .bool(let b): return b ? "true" : "false"
        default: return nil
        }
    }

    /// The number of a `.number`, or of a `.string` that holds one.
    public var doubleValue: Double? {
        switch self {
        case .number(let n): return n
        case .string(let s): return Double(s)
        default: return nil
        }
    }

    public var objectValue: [String: NorbixJSON]? {
        if case .object(let o) = self { return o }
        return nil
    }

    public var arrayValue: [NorbixJSON]? {
        if case .array(let a) = self { return a }
        return nil
    }

    public subscript(key: String) -> NorbixJSON? { objectValue?[key] }

    /// Converts the output of `JSONSerialization` into a `NorbixJSON`.
    public init(any value: Any?) {
        switch value {
        case nil, is NSNull:
            self = .null
        case let n as NSNumber:
            // JSONSerialization gives booleans as NSNumber too.
            if CFGetTypeID(n) == CFBooleanGetTypeID() {
                self = .bool(n.boolValue)
            } else {
                self = .number(n.doubleValue)
            }
        case let s as String:
            self = .string(s)
        case let a as [Any]:
            self = .array(a.map { NorbixJSON(any: $0) })
        case let o as [String: Any]:
            self = .object(o.mapValues { NorbixJSON(any: $0) })
        default:
            self = .string(String(describing: value!))
        }
    }

    /// The value as `JSONSerialization` would give it.
    public var anyValue: Any {
        switch self {
        case .string(let s): return s
        case .number(let n): return n
        case .bool(let b): return b
        case .object(let o): return o.mapValues { $0.anyValue }
        case .array(let a): return a.map { $0.anyValue }
        case .null: return NSNull()
        }
    }
}
