import Foundation

/// All errors thrown by the Norbix SDK.
///
/// `code` is a stable string id (e.g. `NORBIX_NOT_AUTHENTICATED`) that you can
/// pattern-match on. `status` is the HTTP status when the error came from the
/// server (0 otherwise). `details` carries the parsed server payload as
/// stringified key/value pairs (so the type stays `Sendable` and `Equatable`),
/// and `rawBody` carries the raw response body for callers who need the full
/// JSON.
public struct NorbixError: Error, LocalizedError, Sendable, Equatable {
    public let message: String
    public let status: Int
    public let code: String
    public let details: [String: String]
    public let rawBody: String?
    /// Every error the gateway sent, in the order it sent them.
    public let errors: [NorbixErrorItem]
    /// Seconds to wait before sending again, from the answer's `Retry-After`
    /// header: the number itself, or the seconds until the HTTP date it names
    /// (never below 0). `nil` when the header is absent or unreadable. A 429
    /// `CM-ERRORS-LOGGING-003` from `writeLogs` carries it.
    public let retryAfterSeconds: Int?
    /// The values of the answer's `responseStatus.meta`, as text. Empty when
    /// the answer has none. A "sign-in code needed" answer carries `method`
    /// and `sentTo` here (see `signInCode`).
    public let meta: [String: String]

    public init(
        message: String,
        status: Int = 0,
        code: String = "NORBIX_ERROR",
        details: [String: String] = [:],
        rawBody: String? = nil,
        errors: [NorbixErrorItem] = [],
        retryAfterSeconds: Int? = nil,
        meta: [String: String] = [:]
    ) {
        self.message = message
        self.status = status
        self.code = code
        self.details = details
        self.rawBody = rawBody
        self.errors = errors
        self.retryAfterSeconds = retryAfterSeconds
        self.meta = meta
    }

    /// Same value as `status`. The name every Norbix SDK uses for it.
    public var httpStatus: Int { status }

    /// Same value as `code`. The name every Norbix SDK uses for it.
    public var errorCode: String { code }

    /// Same value as `rawBody` — the answer exactly as it arrived.
    public var body: String? { rawBody }

    public var errorDescription: String? {
        "\(code) (\(status)): \(message)"
    }

    /// Build the error a gateway answer describes.
    ///
    /// The gateway puts its message and its error code inside
    /// `responseStatus.errors[]`, not at the top of the block, so that list is
    /// read first: the first entry gives `message` and `code`, and every entry
    /// is kept in `errors`. Only when the body has no `responseStatus` are the
    /// top-level `message` and `errorCode` read. `Request failed (HTTP N)` is
    /// the last fallback, used when the body says nothing at all — a 500 page
    /// that is not JSON, say.
    ///
    /// Top-level JSON values are flattened into `String` so the resulting
    /// error stays `Sendable` / `Equatable`. `retryAfterSeconds` is the
    /// answer's `Retry-After`, read with `retryAfterSeconds(from:now:)`.
    public static func fromHTTPResponse(
        status: Int,
        data: Data,
        retryAfterSeconds: Int? = nil
    ) -> NorbixError {
        let rawBody = String(data: data, encoding: .utf8)
        guard
            let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else {
            return NorbixError(
                message: "Request failed (HTTP \(status))",
                status: status,
                code: "HTTP_\(status)",
                rawBody: rawBody,
                retryAfterSeconds: retryAfterSeconds
            )
        }

        var flat: [String: String] = [:]
        for (key, value) in parsed {
            flat[key] = stringify(value)
        }

        // `source` is responseStatus when the body has one, the body itself
        // when it has none — so the top-level fields are read only then.
        let source = responseStatus(of: parsed) ?? parsed
        let items = errorItems(from: source["errors"])
        let first = items.first { $0.message != nil || $0.errorCode != nil }

        return NorbixError(
            message: first?.message
                ?? text(source["message"])
                ?? "Request failed (HTTP \(status))",
            status: status,
            // Callers pattern-match on `code`, so it is never left empty; the
            // gateway's own code wins whenever the gateway sent one.
            code: first?.errorCode ?? text(source["errorCode"]) ?? "HTTP_\(status)",
            details: flat,
            rawBody: rawBody,
            errors: items,
            retryAfterSeconds: retryAfterSeconds,
            meta: textValues(of: source["meta"])
        )
    }

    /// A `Retry-After` header value as whole seconds: the number itself, or
    /// the seconds from `now` until the HTTP date it names (never below 0).
    /// `nil` when the value is absent or unreadable.
    public static func retryAfterSeconds(from value: String?, now: Date = Date()) -> Int? {
        guard let text = value?.trimmingCharacters(in: .whitespaces), !text.isEmpty else {
            return nil
        }
        if let number = Double(text) {
            guard number.isFinite, number >= 0, number <= Double(Int32.max) else { return nil }
            return Int(number.rounded(.up))
        }
        guard let date = httpDateFormatter.date(from: text) else { return nil }
        return max(0, Int(date.timeIntervalSince(now).rounded(.up)))
    }

    /// IMF-fixdate (RFC 9110), the HTTP date form `Retry-After` may carry.
    private static var httpDateFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter
    }

    /// `true` when the body carries `responseStatus.isSuccess == false`.
    ///
    /// The gateway answers a business refusal — an unknown id, a rule that
    /// says no — with HTTP 200 and that flag. Without this check the SDK would
    /// hand such an answer back as a value and the caller would carry on as if
    /// the call had worked (10b-files, issue #67).
    public static func saysItFailed(data: Data) -> Bool {
        guard
            let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            let status = responseStatus(of: parsed)
        else { return false }
        for key in ["isSuccess", "IsSuccess"] {
            if let flag = status[key] as? Bool { return !flag }
            if let number = status[key] as? NSNumber { return !number.boolValue }
        }
        return false
    }

    /// The `responseStatus` block of a body, whatever the casing of the key.
    private static func responseStatus(of body: [String: Any]) -> [String: Any]? {
        for key in ["responseStatus", "ResponseStatus"] {
            if let value = body[key] as? [String: Any] { return value }
        }
        return nil
    }

    private static func errorItems(from value: Any?) -> [NorbixErrorItem] {
        guard let list = value as? [Any] else { return [] }
        return list.compactMap { entry in
            guard let map = entry as? [String: Any] else { return nil }
            var context: [String: String] = [:]
            if let raw = map["context"] as? [String: Any] {
                for (key, value) in raw { context[key] = stringify(value) }
            }
            return NorbixErrorItem(
                errorCode: text(map["errorCode"]),
                message: text(map["message"]),
                fieldName: text(map["fieldName"]),
                context: context
            )
        }
    }

    private static func textValues(of value: Any?) -> [String: String] {
        guard let map = value as? [String: Any] else { return [:] }
        return map.mapValues { stringify($0) }
    }

    private static func text(_ value: Any?) -> String? {
        guard let s = value as? String, !s.isEmpty else { return nil }
        return s
    }

    private static func stringify(_ value: Any) -> String {
        switch value {
        case let s as String: return s
        case let n as NSNumber: return n.stringValue
        case is NSNull: return ""
        default:
            if let data = try? JSONSerialization.data(withJSONObject: value),
               let s = String(data: data, encoding: .utf8) {
                return s
            }
            return String(describing: value)
        }
    }
}

extension NorbixError {
    /// The gateway's code for a password sign-in refused because the login's
    /// e-mail address is not verified yet, while the project blocks sign-in
    /// until it is (HTTP 401). Show "check your inbox" and offer
    /// `client.membership.resendEmailAddressVerification(email:)`.
    public static let emailNotVerifiedErrorCode = "CM-ERRORS-MEMBERSHIP-USERS-052"

    /// `true` when this is the "e-mail not verified" sign-in refusal
    /// (`emailNotVerifiedErrorCode`), as the error's own code or any entry of
    /// `errors`.
    public var isEmailNotVerified: Bool {
        code == Self.emailNotVerifiedErrorCode
            || errors.contains { $0.errorCode == Self.emailNotVerifiedErrorCode }
    }

    /// `true` when `error` is a `NorbixError` that `isEmailNotVerified`.
    public static func isEmailNotVerifiedError(_ error: Error) -> Bool {
        (error as? NorbixError)?.isEmailNotVerified ?? false
    }
}

/// What the second sign-in step said, for a project that asks for an e-mailed
/// code after the password (project setting `RequireSignInEmailCode`).
public enum SignInCodeKind: String, Sendable, Equatable, CaseIterable {
    /// The password was right, a 6-digit code was e-mailed, nobody is signed
    /// in yet. Ask for the code and send the same user name and password
    /// again with `signInCode`. The same request without a code sends a new
    /// one (not within 30 seconds of the last).
    case codeNeeded
    /// The code is wrong, used or older than 10 minutes. Let the user type again.
    case wrongCode
    /// Five wrong codes: code sign-in is locked for 30 minutes.
    case locked
    /// Five codes were sent within 30 minutes; wait before asking for another.
    case tooManyCodes
    /// The project cannot send the e-mail right now.
    case cannotSend
}

/// The second sign-in step, read from a `NorbixError` (`error.signInCode`).
public struct SignInCodeStep: Sendable, Equatable {
    public let kind: SignInCodeKind
    /// How the code travels. `EmailCode` today. Set for `.codeNeeded`.
    public let method: String?
    /// The masked address the code went to (`to•••@example.com`). Set for `.codeNeeded`.
    public let sentTo: String?

    public init(kind: SignInCodeKind, method: String? = nil, sentTo: String? = nil) {
        self.kind = kind
        self.method = method
        self.sentTo = sentTo
    }
}

extension NorbixError {
    /// The gateway's codes for a password sign-in that stopped at the second
    /// step (all HTTP 401): a code was e-mailed and is needed, …
    public static let signInCodeNeededErrorCode = "CM-ERRORS-MEMBERSHIP-USERS-055"
    /// … the code is wrong, used or older than 10 minutes, …
    public static let signInCodeWrongErrorCode = "CM-ERRORS-MEMBERSHIP-USERS-056"
    /// … five wrong codes locked code sign-in for 30 minutes, …
    public static let signInCodeLockedErrorCode = "CM-ERRORS-MEMBERSHIP-USERS-057"
    /// … five codes were sent within 30 minutes, …
    public static let signInCodeTooManyErrorCode = "CM-ERRORS-MEMBERSHIP-USERS-058"
    /// … or the project cannot send the e-mail right now.
    public static let signInCodeCannotSendErrorCode = "CM-ERRORS-MEMBERSHIP-USERS-059"

    private static let signInCodeKinds: [String: SignInCodeKind] = [
        signInCodeNeededErrorCode: .codeNeeded,
        signInCodeWrongErrorCode: .wrongCode,
        signInCodeLockedErrorCode: .locked,
        signInCodeTooManyErrorCode: .tooManyCodes,
        signInCodeCannotSendErrorCode: .cannotSend,
    ]

    /// The second sign-in step, when this error is one of its answers (HTTP
    /// 401 with one of the five codes, as the error's own code or any entry
    /// of `errors`); `nil` for every other error. The error stays a plain
    /// `NorbixError`, so older `catch` blocks keep working. For `.codeNeeded`,
    /// `method` and `sentTo` come from the answer's `responseStatus.meta`.
    ///
    /// The SDK never keeps the password: the app holds it in memory until the
    /// code is typed.
    public var signInCode: SignInCodeStep? {
        guard status == 401 else { return nil }
        let codes = [code] + errors.compactMap(\.errorCode)
        guard let kind = codes.lazy.compactMap({ Self.signInCodeKinds[$0] }).first else { return nil }
        // An error's own `context` is read too; `responseStatus.meta` wins.
        let context = errors.first { !$0.context.isEmpty }?.context ?? [:]
        func value(_ key: String) -> String? {
            let text = meta[key] ?? context[key]
            return text?.isEmpty == false ? text : nil
        }
        return SignInCodeStep(kind: kind, method: value("method"), sentTo: value("sentTo"))
    }

    /// `true` when this is an answer of the second sign-in step (`signInCode`).
    public var isSignInCodeError: Bool { signInCode != nil }

    /// `true` when `error` is a `NorbixError` that `isSignInCodeError`.
    public static func isSignInCodeError(_ error: Error) -> Bool {
        (error as? NorbixError)?.isSignInCodeError ?? false
    }
}

/// The merge step of a social sign-in, read from a `NorbixError`
/// (`error.socialMergeRequired`): a trusted provider (Google, Apple, Facebook,
/// GitHub) proved an e-mail that a password account of the project has but
/// never verified. Show one password step for that account (`email` is
/// masked, `o***@example.com`) and call
/// `membership.mergeSocialSignIn(provider, ticket:, password:, codeVerifier:)`.
/// The ticket lives 5 minutes and allows 5 password tries.
public struct SocialMergeRequired: Sendable, Equatable {
    /// The provider of the answer: google, apple, facebook or github.
    public let provider: String
    /// The one-time merge ticket.
    public let ticket: String
    /// The existing account's e-mail, masked. `nil` from a gateway that did not send it.
    public let email: String?
    /// The gateway's explanation, for the person.
    public let message: String?
    /// What the app does now, in words (`context.NextStep`).
    public let nextStep: String?

    public init(provider: String, ticket: String, email: String? = nil, message: String? = nil, nextStep: String? = nil) {
        self.provider = provider
        self.ticket = ticket
        self.email = email
        self.message = message
        self.nextStep = nextStep
    }
}

extension NorbixError {
    /// The gateway's code for the merge step of a social sign-in (HTTP 409):
    /// the provider proved an e-mail that a password account has but never
    /// verified. `context`: `Reason` `merge_required`, `NextStep`, `Provider`,
    /// `Email` (masked), `Ticket`. Read it with `socialMergeRequired`.
    public static let socialMergeRequiredErrorCode = "CM-ERRORS-MEMBERSHIP-068"
    /// The merge route's "wrong password" (HTTP 401): `context.AttemptsLeft`
    /// says how many tries remain on the ticket (`socialMergeAttemptsLeft`);
    /// at 0 the ticket is spent and the sign-in starts over.
    public static let socialMergeWrongPasswordErrorCode = "CM-ERRORS-MEMBERSHIP-069"
    /// The merge route's "ticket invalid" (HTTP 400): unknown, spent, expired,
    /// of another provider, or the PKCE verifier is wrong or missing. Start
    /// the sign-in again.
    public static let socialMergeTicketInvalidErrorCode = "CM-ERRORS-MEMBERSHIP-070"

    /// The merge step, when this error is the `merge_required` answer of a
    /// social sign-in (`socialMergeRequiredErrorCode`, as the error's own
    /// code or any entry of `errors`, with a `Ticket` and a `Provider` in
    /// that entry's `context`); `nil` for every other error. The error stays
    /// a plain `NorbixError`, so older `catch` blocks keep working.
    ///
    /// ```swift
    /// } catch let error as NorbixError {
    ///     if let merge = error.socialMergeRequired {
    ///         // ask for the password of merge.email, then:
    ///         try await client.membership.mergeSocialSignIn(merge.provider, ticket: merge.ticket, password: typed)
    ///     }
    /// }
    /// ```
    public var socialMergeRequired: SocialMergeRequired? {
        let item = errors.first { $0.errorCode == Self.socialMergeRequiredErrorCode }
        guard item != nil || code == Self.socialMergeRequiredErrorCode else { return nil }
        // The values travel in the error's own `context`; `responseStatus.meta` is read too.
        let context = item?.context ?? errors.first { !$0.context.isEmpty }?.context ?? [:]
        func value(_ key: String) -> String? {
            let text = context[key] ?? meta[key]
            return text?.isEmpty == false ? text : nil
        }
        guard let ticket = value("Ticket"), let provider = value("Provider") else { return nil }
        return SocialMergeRequired(
            provider: provider, ticket: ticket, email: value("Email"),
            message: item?.message ?? message, nextStep: value("NextStep")
        )
    }

    /// `true` when this is the `merge_required` answer of a social sign-in (`socialMergeRequired`).
    public var isSocialMergeRequired: Bool { socialMergeRequired != nil }

    /// The merge step, when `error` is a `NorbixError` that carries it.
    public static func socialMergeRequired(_ error: Error) -> SocialMergeRequired? {
        (error as? NorbixError)?.socialMergeRequired
    }

    /// How many password tries remain on the merge ticket, when this error is
    /// the merge route's "wrong password" (`socialMergeWrongPasswordErrorCode`,
    /// `context.AttemptsLeft`); `nil` for every other error. `0` means the
    /// ticket is spent: start the social sign-in again.
    public var socialMergeAttemptsLeft: Int? {
        let item = errors.first { $0.errorCode == Self.socialMergeWrongPasswordErrorCode }
        guard item != nil || code == Self.socialMergeWrongPasswordErrorCode else { return nil }
        let text = item?.context["AttemptsLeft"] ?? meta["AttemptsLeft"] ?? ""
        return Int(text)
    }
}

/// One error inside the gateway's `responseStatus.errors` list.
public struct NorbixErrorItem: Sendable, Equatable {
    /// The gateway's own code, e.g. `CM-ERRORS-FILES-016`.
    public let errorCode: String?
    /// The gateway's own text.
    public let message: String?
    /// The request field the error is about, when it is about one.
    public let fieldName: String?
    /// Extra values the gateway attached to this error.
    public let context: [String: String]

    public init(
        errorCode: String? = nil,
        message: String? = nil,
        fieldName: String? = nil,
        context: [String: String] = [:]
    ) {
        self.errorCode = errorCode
        self.message = message
        self.fieldName = fieldName
        self.context = context
    }
}
