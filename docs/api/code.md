# API · Code

A marketplace function called directly by a signed-in project user — the answer comes in the same request — and the
end-user side of workflows. Workflows are in beta; bugs may occur. The end-user side of workflows: the runs
waiting on the caller and the resume by run id, plus the signed resume links
(`optional` scope — the token in the link is the key, auth is sent only when the
client has one). Asserted in `Tests/NorbixApiTests/CodeModuleTests.swift`.

| Method | Verb | Path | Scope |
| --- | --- | --- | --- |
| `invokeMarketplaceFunction` | `POST` | `/{version}/code/marketplace/functions/{FunctionViewId}/invoke` | `project` |
| `getCodeWorkflowWaitingRuns` | `GET` | `/{version}/code/workflows/runs` | `project` |
| `resumeCodeWorkflowRun` | `POST` | `/{version}/code/workflows/runs/{RunId}/resume` | `project` |
| `openCodeWorkflowResumeLink` | `GET` | `/{version}/code/workflows/resume/{Token}` | `optional` |
| `useCodeWorkflowResumeLink` | `POST` | `/{version}/code/workflows/resume/{Token}` | `optional` |


## invokeMarketplaceFunction

Calls an installed marketplace function by its `func_…` id. The signed-in user needs `marketplace:execute` on the
function or its connection (for example the connection's "Functions only" package, given to the role users register
with). The answer: `isSuccess`, `output` (the function's own answer), `vendorRequestId`.

```swift
do {
    let answer = try await client.code.invokeMarketplaceFunction([
        "functionViewId": "func_…",            // the function's id in this environment
        "payload": ["text": "house", "target": "lt"],
    ]) as? [String: Any]
    let output = answer?["output"] as? [String: Any]
    // output["translatedText"] == "namas", output["detectedSourceLanguage"] == "en"
} catch let error as NorbixError where error.code == "CM-ERRORS-MARKETPLACE-055" {
    // this user's limit (HTTP 429): error.retryAfterSeconds says when to try again
}
```

Other answers an app tells apart by `error.code`: no session → HTTP 401; the user's roles do not allow the function →
403 `CM-ERRORS-MEMBERSHIP-039`; Google Translate failed → 502 `CM-ERRORS-MARKETPLACE-056` (the reason word is in
`error.errors.first?.context["Reason"]`: `keyRefused`, `quota`, `unavailable`, `error`); a bad input → 400
`CM-ERRORS-MARKETPLACE-057`. The limit's details are there too: `context["Limit"]` (`perMinute` / `perDay`),
`context["Max"]`.
The SDK does not resend a POST, so a call that failed is not paid twice.
