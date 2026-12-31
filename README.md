
# sdk-swift
# NorbixSwift

[![CI](https://github.com/norbix-code/sdk-swift/actions/workflows/ci.yml/badge.svg)](https://github.com/norbix-code/sdk-swift/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/norbix-code/sdk-swift)](https://github.com/norbix-code/sdk-swift/releases)
[![Swift](https://img.shields.io/badge/swift-6.0+-orange.svg)](https://swift.org)
[![License](https://img.shields.io/badge/license-MIT-blue.svg)](./LICENSE)

Official Swift SDK for [Norbix](https://norbix.ai). The SDK ships as **two
separate libraries** that mirror the two Norbix planes:

- **`NorbixApi`** — project-scoped data operations (default `https://api.norbix.ai`)
- **`NorbixHub`** — project / account configuration operations (default `https://hub.norbix.ai`)

A small shared `NorbixCore` module holds the transport, config, and error types
both clients use.

| Client | Modules |
| --- | --- |
| `NorbixApiClient` | `accessToken`, `ai`, `apiKeys`, `auth`, `code`, `database`, `echo`, `files`, `logs`, `membership`, `payments`, `publicProjects` |
| `NorbixHubClient` | `accessToken`, `account`, `ai`, `apiKeys`, `auth`, `code`, `database`, `echo`, `email`, `environments`, `files`, `integrations`, `logs`, `membership`, `notifications`, `payments`, `regions`, `scheduler`, `webhooks` |

Built for Apple platforms (iOS, macOS, tvOS, watchOS, visionOS) with standard
Swift tooling: **Swift Package Manager**, **XCTest**, GitHub Actions CI, and
semantic-release based tagging.

## Install (Swift Package Manager)

Needs the Swift 6 toolchain (Xcode 16 or newer). Swift 5 toolchains are not supported.

In Xcode:

1. **File -> Add Packages...**
2. Use URL: `https://github.com/norbix-code/sdk-swift`
3. Pick a version rule (recommended: Up to Next Major)
4. Add **`NorbixApi`** and/or **`NorbixHub`** to your target — only the planes
   you need.

Or in `Package.swift`:

```swift
.package(url: "https://github.com/norbix-code/sdk-swift.git", from: "1.0.0")
```

```swift
.target(
    name: "MyApp",
    dependencies: [
        .product(name: "NorbixApi", package: "sdk-swift"),
        // .product(name: "NorbixHub", package: "sdk-swift"),
    ]
)
```

## Quickstart — API

```swift
import NorbixApi

let client = try NorbixApiClient(projectId: "proj_123", apiKey: "sk_live_xxx")
let _ = try await client.database.getDatabaseSchemas()
let me = try await client.membership.getCurrentUser()
```

Login flow:

```swift
import NorbixApi
import NorbixCore

let client = try NorbixApiClient(projectId: "proj_123")
let _ = try await client.login(.init(userName: "alice@team.io", password: "secret"))
let me = try await client.membership.getCurrentUser()
```

Sign-up takes the person's marketing choice: `saveEmailUser`, `saveUserNameUser`
and `savePhoneUser` take `marketingOptIn` (`true` = the person agreed to news and
offers). Leave it out and the person starts with marketing off. Transactional
e-mails always go.

```swift
_ = try await client.membership.saveEmailUser(
    ["email": "ada@example.com", "password": "secret1"],
    marketingOptIn: true
)
```

## Quickstart — Hub

```swift
import NorbixHub

let hub = try NorbixHubClient(
    projectId: "proj_123",
    apiKey: "sk_live_xxx"
)
let account = try await hub.account.getAccountProfile() // no accountId needed
let integrations = try await hub.files.getFilesIntegrations()

// Sign-up, invitation, regions and verify need no token and no accountId:
let anon = try NorbixHubClient(projectId: "proj_123") // no apiKey, no bearerToken
let regions = try await anon.account.getAccountRegions()
```

### Logs — write your own lines, read them on the Hub

```swift
_ = try await client.logs.writeLogs(["entries": [[
    "level": "error",                    // information (default) | warning | error
    "title": "Payment failed",           // 1–200 characters
    "eventCode": "order:payment_failed", // stored as app:order:payment_failed
    "correlationId": "checkout-42",
    "meta": ["orderId": "ord_1"]
]]])                                     // { accepted } — queued, returns at once

let page = try await hub.logs.getLogs(["level": "Error", "pageSize": 20])
```

A 429 `CM-ERRORS-LOGGING-003` means the project's per-minute log quota is used
up; wait `NorbixError.retryAfterSeconds` (from the gateway's `Retry-After`
header) before sending again. After saving a logging integration, call
`hub.logs.testLoggingIntegration` — nothing is delivered to it until its last
test passed. Details: [`docs/api/logs.md`](docs/api/logs.md),
[`docs/hub/logs.md`](docs/hub/logs.md).

## Keyless cloud connections

The AWS (S3, SES, Lambda) and Azure (Blob, Communication Services, Functions)
save requests take `authMode`: `Keyless` (the gateway default when left out) or
`AccessKey`. Keyless stores no secret: ask for the setup, run the script it
returns in the cloud account, then save with the same integration id and the
role ARN (AWS) or tenant + client id (Azure). A key mode needs
`acceptKeyRisk: true`, or the save is refused (`CM-ERRORS-INTEGRATIONS-034`).

```swift
let setup = try await hub.integrations.getKeylessIntegrationSetup(["module": "files", "cloud": "aws"]) as? [String: Any]
// setup?["available"], setup?["unavailableReason"], setup?["subject"],
// setup?["audience"], setup?["script"], setup?["integrationId"],
// setup?["templates"] — templates: ready CloudFormation / Bicep / Terraform files for this integration
```

## Workflow start event (beta)

`hub.code.setCodeWorkflowStartEvent(["id": "wf_…", "start": ["source": "database", "event":
"database.record.inserted", "schema": "moto_listings", "condition": "return New.status == \"review\";"]])`
sets the event that starts a workflow and saves it as a draft; `publishCodeWorkflow` then writes
the trigger, linked to the workflow (`managedByWorkflowId`). The condition reads `Old`, `New` and
`Event`, like a trigger's activation code. A different start answers `CM-ERRORS-WORKFLOWS-054`.
`hub.code.testCodeWorkflow` starts a real run with a test record, user or manual payload;
`hub.code.saveCodeWorkflowCanvas` saves the visual builder layout.

## Saved secrets of an integration

`try await hub.integrations.getIntegrationSecrets("int_…", env: "TEST")` lists which secrets of an
integration of any module are saved (`isSet`) and which may be removed (`isOptional`) — never a
value. Remove optional ones with
`try await hub.integrations.removeIntegrationSecrets("int_…", keys: ["webhookSigningSecret"])`; a
needed key answers `CM-ERRORS-SECRETS-012` and nothing changes.

## Composio listings and discovery

Composio toolkits (Gmail, HubSpot, Jira and many more) are Code Marketplace
listings with `source` `Composio`. Find them by capability with
`hub.code.getMarketplaceCategories()` and
`hub.code.discoverMarketplace(["category": "email", "pageSize": 20])`
(groups `ready` / `onConnection` / `notConnected`, paged with `startingAfter`),
browse them with `getMarketplaceListings(["sources": ["Composio"]])`, and enable
one with your own key (`composioApiKey`, write-only; `composioIntegrationName`).
The tool catalog of a connection pages with `pageSize` / `startingAfter` /
`prefix`; before connecting, `getMarketplaceListingTools(["listingViewId": …])`
pages a listing's tools the same way (`tools`, `total`, `hasMore`). Details: [docs/hub/code.md](docs/hub/code.md#composio-listings-and-discovery).

## Custom base URL

Both clients accept a `baseUrl` parameter. Use it for a custom domain or
local development:

```swift
// Custom company domain
let client = try NorbixApiClient(
    projectId: "proj_123",
    apiKey: "sk_live_xxx",
    baseUrl: "https://api.norbix.isidos.lt"
)

// Local development
let hub = try NorbixHubClient(
    projectId: "proj_123",
    apiKey: "sk_live_xxx",
    baseUrl: "http://localhost:5000"
)
```

If you do not pass `baseUrl`, the SDK uses Norbix' production endpoints:
`https://api.norbix.ai` and `https://hub.norbix.ai`.

## Multi-region support

Norbix projects can live in more than one region. The SDK targets a region
by sending its code (e.g. `nb-eu-germany`) in the `nb-region` header.
There is **no default region**: when no region is configured, no header is
sent and the backend picks its own default.

### Selecting a region

Pass `region` when constructing either client:

```swift
let client = try NorbixApiClient(
    projectId: "proj_123",
    apiKey: "sk_live_xxx",
    region: "nb-eu-germany"
)

let hub = try NorbixHubClient(
    projectId: "proj_123",
    apiKey: "sk_live_xxx",
    region: "nb-eu-germany"
)
```

Or set the `NORBIX_REGION` environment variable — the convenience
initializers and `NorbixConfig.fromEnvironment` fall back to it when no
`region` argument is given:

```bash
NORBIX_REGION=nb-eu-germany
NORBIX_LANGUAGE="lt-LT, en;q=0.8"   # optional: sent as Accept-Language
```

### Switching at runtime

Both clients expose `setRegion(_:)` and a `region` getter:

```swift
hub.setRegion("nb-eu-germany")
print(hub.region ?? "unset") // "nb-eu-germany"

hub.setRegion(nil)           // unset: no nb-region header is sent again
print(hub.region ?? "unset") // "unset"
```

Passing `nil` (or an empty string) unsets the region. Unlike `setEnv`
there is no value that means "the default region" — unset simply omits the
header.

### Per-call override

The `hub.regions` methods accept a `region:` argument that overrides the
client's region for that single request. The override affects the
`nb-region` header **only** — it never changes the request URL:

```swift
let regions = try await hub.regions.getAccountRegions([:], region: "nb-us-east")
```

### Regional base URLs

When a client uses an SDK-default base URL, configuring a region (at init
or via `setRegion`) also composes the regional endpoint by prefixing the
region code as a subdomain:

- Hub: `https://hub.norbix.ai` → `https://nb-eu-germany.hub.norbix.ai`
- API: calls of a Norbix project go to the project's own host, which has
  **no region label** (see [Project host](#project-host)) — the project's
  DNS record already points at its region. Only a project id that is not a
  Norbix id (a test id like `p1`) uses `https://nb-eu-germany.api.norbix.ai`.
  The social sign-in link is on the project's own host too.

`setRegion(nil)` restores the default URL. A custom `baseUrl` (custom domain
/ local development) never gets a region label: the `nb-region` header is
still sent. Which host its API calls use is the
[Project host](#project-host) rule; a custom Hub URL is used as given.

### Managing a project's regions (Hub)

`hub.regions` wraps the regions endpoints. `getAccountRegions` needs no token
and no `accountId` (the gateway route is anonymous); `updateProjectRegions`
works with a token only (the client needs no `accountId`):

```swift
// GET /v2/account/regions — regions available to the account.
// Response carries "items"; each item has "id" (the region code,
// e.g. "nb-eu-germany"), "continent", and "name".
let available = try await hub.regions.getAccountRegions([:])

// PATCH /v2/account/projects/{projectId}/settings/regions
// Pass nil to leave a field unchanged. Empty response on success.
_ = try await hub.regions.updateProjectRegions(
    projectId: "proj_123",
    primaryRegion: "nb-eu-germany",
    additionalRegions: ["nb-us-east"]
)
```

The SDK is untyped on the wire, so region fields on other endpoints pass
straight through — for example, creating a project with a primary region:

```swift
_ = try await hub.account.createProject([
    "primaryRegion": "nb-eu-germany"
    // ...other project fields
])
```

## Project host

A project's API calls go to the project's own host wherever the address
serves one — on the built-in address (`https://api.norbix.ai`) that is:

```
https://pr-<32 hex>.api.norbix.ai
```

The label is the project id written as hex (`pr_5XvmrTA6JVggZdmEE5bGdm` →
`pr-022c4aca9f9e4df787ab0a20c83c44b6`); the SDK builds it locally, with no
extra call. `NorbixDefaults.projectHostLabel(_:)` returns it (or `nil`).

Which address a project's API calls use, from the API base URL the client has
(argument, config or `NORBIX_API_URL`):

| base URL | calls go to |
| --- | --- |
| none (the default), `https://api.norbix.ai`, `https://nb-eu-germany.api.norbix.ai` | `https://pr-<hex>.api.norbix.ai` |
| a template, `https://{projectHostLabel}.api.example.com` | `https://pr-<hex>.api.example.com` |
| a project's host already, `https://pr-<hex>.api.example.com` | the same, with the current project's label |
| anything else (`https://api.example.com`, staging, localhost, `http://api.norbix.ai`) | as given |

An install on its own domain gives its template in `GET /v3/echo` →
`apiUrlTemplate` when it serves project hosts; pass that as `baseUrl` (or
`NORBIX_API_URL`). Without it the install's plain address is used as given.

```swift
NorbixDefaults.projectApiBaseUrl(
    "https://{projectHostLabel}.api.example.com",
    projectId: "pr_5XvmrTA6JVggZdmEE5bGdm"
)
// (project: "https://pr-022c….api.example.com", shared: "https://api.example.com")
NorbixDefaults.projectHostLabelPlaceholder // "{projectHostLabel}"
```

What changes:

- Data, files, membership, login (`/auth`), payments, code, logs and AI
  calls, and the social sign-in link, use the project host. With a region
  set the host is the same — no region label — and the `nb-region` header is
  still sent.
- `setScope(projectId:)` moves the calls to the new project's host; host and
  `norbix-project-id` header always name the same project.

What does not change:

- The `norbix-project-id` header is still sent.
- `NorbixHubClient` stays on `https://hub.norbix.ai` (or
  `https://<region>.hub.norbix.ai`, or your own Hub URL).
- A project id that is not a Norbix id (for example `p1`) keeps the shared
  host (a template loses its label: `https://api.example.com`).

The link from `membership.socialSignInUrl` (and `beginNativeSocialSignIn`)
is on the project's own host too, like the calls. It must be: the provider's
callback and the start's cookie belong to that host, and the shared host
(`https://api.norbix.ai`) is one region — it refuses a project processed in
another region with `400 CM-ERRORS-PROJECTS-040` before the start runs (see
[docs/api/membership.md](docs/api/membership.md#social-sign-in-and-link-identity)).

If your network restricts outgoing traffic, allow `*.api.norbix.ai` (not only
`api.norbix.ai`).

## Language

The gateway picks the response language from the standard `Accept-Language`
header only (q-values are honoured; the project's default language applies
when nothing matches) and names the language it used in the
`Content-Language` response header. There is **no default language**: when
none is configured, no header is sent.

Pass `language` when constructing either client — a single tag or a full
q-value list, sent verbatim:

```swift
let client = try NorbixApiClient(
    projectId: "proj_123",
    apiKey: "sk_live_xxx",
    language: "lt"
)

let hub = try NorbixHubClient(
    projectId: "proj_123",
    apiKey: "sk_live_xxx",
    language: "lt-LT, en;q=0.8"
)
```

Or set the `NORBIX_LANGUAGE` environment variable — the convenience
initializers and `NorbixConfig.fromEnvironment` fall back to it when no
`language` argument is given:

```bash
NORBIX_LANGUAGE="lt-LT, en;q=0.8"
```

Switch at runtime with `setLanguage(_:)` and read it back with `language`;
`nil` (or an empty string) unsets it, so no header is sent again:

```swift
hub.setLanguage("en")
print(hub.language ?? "unset") // "en"
hub.setLanguage(nil)           // unset: no Accept-Language header
```

Wherever a per-call `region:` exists (the `hub.regions` methods and the
`Transport.send` / `downloadData` calls) a per-call `language:` overrides the
client's language for that single request:

```swift
let regions = try await hub.regions.getAccountRegions([:], language: "en")
```

The old `cultureCode` request field and the `CultureCode` /
`norbix-language` headers are no longer read by the gateway; use `language`.

## Real-world examples

### 1) Fetch recent orders (API)

```swift
import NorbixApi
import NorbixCore

let client = try NorbixApiClient(projectId: "proj_123", apiKey: "sk_live_xxx")

do {
    let response = try await client.database.find([
        "collectionName": "orders",
        "take": 20,
        "skip": 0,
    ])
    if let payload = response as? [String: Any] {
        print("orders response:", payload)
    }
} catch let error as NorbixError {
    print(error.code, error.status, error.message)
}
```

### 2) Login then call user endpoint (API)

```swift
import NorbixApi

let client = try NorbixApiClient(projectId: "proj_123")
let auth = try await client.login(.init(userName: "alice@team.io", password: "secret"))
print("logged in:", auth.bearerToken, "credential version:", auth.credentialVersion ?? "-")

let me = try await client.membership.getCurrentUser()
print(me)
```

### 3) Account Hub call (token only)

Account calls take the account from the signed-in token, so the client needs
no `accountId`.

Four account calls need no token at all (scope `.unauthenticated`, no
`Authorization` header): `createAccount` (sign-up),
`createTeamMemberFromInvitation`, `getAccountRegions` (also
`hub.regions.getAccountRegions`) and `verifyAccount`. `verifyAccount` takes the
account id once, in the request: pass `accountId` and `token` from the
verification email link; they go in the query.

```swift
import NorbixHub

let hub = try NorbixHubClient(
    projectId: "proj_123",
    apiKey: "sk_live_xxx"
)

let account = try await hub.account.getAccountProfile()
print(account)

// No token, no accountId:
let anon = try NorbixHubClient(projectId: "proj_123")
_ = try await anon.account.verifyAccount(["accountId": "acc_456", "token": codeFromEmail])
```

### 4) Linked records with a typed answer (API)

A record read with `expandReferences: true` answers every reference (a user,
a role, a taxonomy term, a record of another collection, a file) as
`{ id, display }`. Declare the field as `ExpandedReference` from `NorbixCore`:

```swift
import NorbixApi
import NorbixCore

struct Post: Codable, Sendable {
    let title: String
    let author: ExpandedReference
    let tags: [ExpandedReference]
}

let page: Page<Post> = try await client.database.find(
    collection: "posts", expandReferences: true, as: Post.self
)
print(page.items[0].author.displayText() ?? "?")   // Jane Doe
```

More in [API · Database → Linked records](./docs/api/database.md#linked-records--expandreferences)
and [Files by id](./docs/api/files.md#files-by-id).

## Authentication

- API key mode: `apiKey` or `NORBIX_API_KEY`
- Bearer mode: `bearerToken`, `NORBIX_BEARER_TOKEN`, or `client.login(...)`
- If both set, **bearer token wins**
- If none set, the SDK throws `NORBIX_NOT_AUTHENTICATED` on the first
  authenticated call
- Anonymous calls send no `Authorization` header, even when the client has a
  token: `hub.account.createAccount`, `createTeamMemberFromInvitation`,
  `getAccountRegions`, `verifyAccount`, and `hub.regions.getAccountRegions`

### Sessions

A project user's sign-in lives a **sliding 12 hours**, or a **sliding 30 days**
with `rememberMe: true`, and never more than **90 days** from the sign-in.
"Sliding" means each use moves the end. A social sign-in counts as remembered.

- **`rememberMe`.** `client.login(.init(userName:password:rememberMe:))` takes
  `rememberMe` (default `false`) and sends it. With the raw
  `client.auth.authenticate([...])`, put `"rememberMe": true` in the dictionary.
- **Sign-in code (a code by e-mail after the password).** See
  [Sign-in code](#sign-in-code) below.
- **The token is renewed for you.** When less than half of a token's time is
  left, an answer carries a fresh token in the `norbix-session-token` header.
  If the request carried the client's stored bearer token (from `bearerToken`,
  `login` or `setBearerToken`), the client uses the new token from then on and
  calls `onSessionToken`, so you can save it. The old token keeps working until
  it expires. An API key, a per-call `bearerToken` and an empty header never
  swap anything.

```swift
let client = try NorbixApiClient(
    projectId: "proj_123",
    bearerToken: savedToken,
    onSessionToken: { token in Keychain.save(token, for: "norbix-token") }
)
try await client.login(.init(userName: "alice@team.io", password: "secret", rememberMe: true))
```

### Preview a notification with its signed link (no sign-in)

The push, email and SMS preview routes open with the signed link (`hash`)
alone — no API key or bearer token needed. When the client does have a
token it is still sent (scope `.optional`).

```swift
let hub = try NorbixHubClient(projectId: "proj_123") // no apiKey, no bearerToken
let preview = try await hub.notifications.previewEmailNotification(["hash": signedLink])
// also: previewPushNotification(...), previewSmsNotification(...)
```

A signed-in member can pass `projectId` + `notificationId` instead of `hash`.
A bad or expired link throws a `NorbixError` with status 401.

### SMS campaigns to account users

An SMS campaign can go to the account's own people — the owner and team
members (`deliveryType: "AccountUsers"`). A member without a phone number is
skipped; each member saves their own number with `updateMyAccountUserPhone`.
The SMS template content has a `body` only (no `subject` — the sender is the
integration), and `getSmsCampaigns` takes an optional `campaignId` filter.

```swift
let hub = try NorbixHubClient(projectId: "proj_123", bearerToken: token) // no accountId needed
_ = try await hub.notifications.createSmsCampaign([
    "templateId": "tmpl_1",
    "integrationId": "nbin_1",
    "deliveryType": "AccountUsers",
    "accountUsers": [
        "recipientsSourceType": "AccountUsers",
        "recipients": ["usr_owner", "usr_member"],
        "campaignTime": 1767225600, // unix seconds, UTC
    ],
])

// Your own team-member record (not the organisation profile) and your own phone.
let me = try await hub.account.getMyAccountUserProfile()            // GET /{version}/account/me
_ = try await hub.account.updateMyAccountUserPhone(["phone": "+37060000000"]) // PUT /{version}/account/me/phone; "" clears it
_ = try await hub.account.updateMyEmailPreferences(["newsAndOffers": false]) // PUT /{version}/account/me/email-preferences; a field left out keeps its value
```

The one-message calls `getSmsCampaignMessage` and `getEmailCampaignMessage`
(`GET …/campaigns/{campaignId}/messages/{id}`) are gone: the gateway no longer
serves that route. Use `getSmsCampaignMessages` / `getEmailCampaignMessages`
(the list), or the batch notification calls.

### Retry a campaign's failed recipients

`retryFailedEmailNotifications`, `retryFailedSmsNotifications` and
`retryFailedPushNotifications` (`POST …/campaigns/{Id}/retry-failed`, gateway
2.3.9) send the rows in the `Failed` state again. `idempotencyKey` (yours, at
most 64 characters) is required: the same key again replays the first answer
and sends nothing. The recipient rows now carry `state`, `attempts[]`,
`deliveryEvents[]` and `deliveryOutcome`; details and the optional selectors
(`notificationIds`, `categories`, `includeAmbiguous` — may send a duplicate) in
[`docs/hub/notifications.md`](./docs/hub/notifications.md#retrying-failed-recipients-gateway-239).

```swift
let answer = try await hub.notifications.retryFailedSmsNotifications([
    "Id": "cmp_1",
    "idempotencyKey": "retry-2026-10-26-1",
]) as? [String: Any]
print(answer?["selected"] ?? 0, "queued;", answer?["skipped"] ?? [:])
```

### Triggers: order and break on failure

When several triggers fire for the same event they run as a queue. Two
optional fields on `trigger` (every save: schema, membership, files and
payments triggers) shape it: `order` — a whole number, 0 or more; lower runs
earlier, a trigger without an order runs after the numbered ones, equal places
run by name — and `breakOnError` — `true` stops the later triggers of the same
event when this trigger's action fails (default `false`). Both come back on the
get and list calls; a negative `order` fails with `CM-ERRORS-TRIGGERS-008`.

```swift
_ = try await hub.membership.saveMembershipTrigger([
    "trigger": [
        "type": "Membership",
        "name": "welcome first",
        "when": "OnRegistered",
        "isEnabled": true,
        "order": 1,
        "breakOnError": true,
        "action": ["type": "WebhookCall"],
    ],
])
```

A Membership trigger's Email, Push or SMS action can send to the person the
event is about — the new user, the invited address, the deleted login — one
recipient per firing. Send only `recipientsSourceType`: the subject fields
(`subjectAuthId`, `subjectEmail`, `subjectPhone`, `subjectLanguage`) are filled
by the gateway on the campaign the trigger starts and ignored on a save. Any
other trigger type or a workflow step fails with `CM-ERRORS-TRIGGERS-020`. With
no address, phone or device for the channel nothing is sent and the trigger is
marked as needing attention.

```swift
_ = try await hub.membership.saveMembershipTrigger([
    "trigger": [
        "type": "Membership",
        "name": "welcome the new user",
        "when": "OnRegistered",
        "isEnabled": true,
        "action": [
            "type": "Email",
            "integrationId": "int_email",
            "templateId": "tpl_123",
            "deliverySettings": ["recipientsSourceType": "TriggerSubject"],
        ],
    ],
])
```

### Trigger runs and execution identities

A trigger save and a scheduler task save take `executionIdentityId`: an id from
`hub.membership.getExecutionIdentities()`, or nothing for the environment's default
identity. `hub.membership.createExecutionIdentity(["name": ..., "roleIds": ...])`
makes one, and `hub.triggers.checkTriggerExecutionIdentity(...)` answers what an identity
lacks for an action without saving. A Code or Marketplace action no longer takes
`runAsUserId`. `hub.triggers.getTriggerRuns(["triggerType": ..., "triggerId": ...])`
lists one trigger's runs for 30 days; `getTriggerRun(["id": ..., "triggerType": ...])`
reads one, and the type is required. Template updates answer `id` and `warnings`.

### Code — cloud functions

Norbix does not host code: a trigger's `Code` action, a scheduler task or a
manual call runs a function in **your** cloud (AWS Lambda, Azure Functions,
Google Cloud Functions) through a Code integration. `hub.code` covers every
Code Hub endpoint (70, with the 26 Workflows Beta routes); the five cloud-function routes list the functions an
integration may call, their aliases and versions, invoke one by hand, give a
sample envelope for a local run and the last runs of a trigger or task —
`getCodeFunctions`, `getCodeFunctionQualifiers`, `invokeCodeFunction`,
`getCodeFunctionEventSample`, `getCodeFunctionRuns`.

```swift
let functions = try await hub.code.getCodeFunctions(["integrationId": "int_1", "prefix": "orders-"])
let result = try await hub.code.invokeCodeFunction([
    "functionRef": ["integrationId": "int_1", "functionId": "orders-on-update", "qualifier": "prod"],
    "payload": ["orderId": "6ac54a59212c29912eaddd81", "dryRun": true],
    "invocationType": "Sync",
])
```

Details and the envelope the function receives: [docs/hub/code.md](./docs/hub/code.md).

Workflows (beta; bugs may occur): `hub.code` has the 26 `code/workflows` routes
(definitions, drafts and versions, runs, logs, resume); `client.code` on the Api
client has the four end-user routes — `getCodeWorkflowWaitingRuns`,
`resumeCodeWorkflowRun` and the two signed resume links, which need no session.

A marketplace function, called directly by the signed-in user (Google Translate's
`translate.text`, for one): `client.code.invokeMarketplaceFunction(["functionViewId": "func_…",
"payload": [...]])` answers in the same request — see [docs/api/code.md](./docs/api/code.md).

## Environment configuration

```bash
NORBIX_PROJECT_ID=proj_123
NORBIX_API_KEY=sk_live_...
NORBIX_BEARER_TOKEN=...
NORBIX_ACCOUNT_ID=acc_456   # optional: no call needs it
NORBIX_API_URL=https://api.norbix.ai
NORBIX_HUB_URL=https://hub.norbix.ai
NORBIX_API_VERSION=v3
NORBIX_HUB_VERSION=v3
NORBIX_REGION=nb-eu-germany
```

You can also build a config explicitly:

```swift
import NorbixCore
import NorbixApi

let cfg = try NorbixConfig.fromEnvironment(target: .api)
let client = NorbixApiClient(config: cfg)
```

### Sign-in code

A project can ask every password sign-in for a 6-digit code sent to the login's
e-mail address (project setting `RequireSignInEmailCode`, switched on in Cloud
or with the Hub's `PUT /{version}/membership/authorization`). There are no
extra routes. The first `client.login` (right password, no code)
throws a `NorbixError` whose `signInCode?.kind` is `.codeNeeded`: nobody is
signed in, a code is in the mailbox, and `sentTo` is the masked address to
show. Send the same user name and password again with `signInCode`. The same
call without a code sends a new one (nothing new is sent within 30 seconds). A
login with no e-mail address is not asked. The SDK never keeps the password:
hold it in memory only while the code screen is open.

```swift
let userName = "tom.baker@bookclub.example"
do {
    try await client.login(.init(userName: userName, password: password))
} catch let error as NorbixError {
    guard let step = error.signInCode else { throw error }
    // step.kind: .codeNeeded, .wrongCode, .locked, .tooManyCodes, .cannotSend
    if step.kind == .codeNeeded { showCodeScreen(sentTo: step.sentTo) } // "to•••@bookclub.example"
}
// later, with the code the user typed:
try await client.login(.init(userName: userName, password: password, signInCode: "123456"))
```

The error is still a plain `NorbixError` (HTTP 401), so older `catch` blocks
keep working; `error.isSignInCodeError` and `NorbixError.isSignInCodeError(error)`
say whether it is one of these answers. With the raw
`client.auth.authenticate([...])`, put the code in
`"meta": ["signInCode": "123456"]`.

| `kind`          | gateway code (HTTP 401)          | constant on `NorbixError`       | what to do                                                                          |
| --------------- | -------------------------------- | ------------------------------- | ----------------------------------------------------------------------------------- |
| `.codeNeeded`   | `CM-ERRORS-MEMBERSHIP-USERS-055` | `signInCodeNeededErrorCode`     | ask for the code; `method` is `EmailCode`, `sentTo` the masked address              |
| `.wrongCode`    | `…-056`                          | `signInCodeWrongErrorCode`      | wrong, used or older than 10 minutes: let the user type again or ask for a new code |
| `.locked`       | `…-057`                          | `signInCodeLockedErrorCode`     | five wrong codes: code sign-in is locked for 30 minutes                             |
| `.tooManyCodes` | `…-058`                          | `signInCodeTooManyErrorCode`    | five codes sent within 30 minutes: wait before asking for another                   |
| `.cannotSend`   | `…-059`                          | `signInCodeCannotSendErrorCode` | the project cannot send the e-mail right now                                        |

## Errors

Every failure is a `NorbixError` from `NorbixCore`:

```swift
import NorbixCore

do {
    _ = try await client.database.find(["collectionName": "orders"])
} catch let error as NorbixError {
    switch error.code {
    case "NORBIX_NOT_AUTHENTICATED":      /* re-login */ break
    case "NORBIX_ACCOUNT_SCOPE_REQUIRED": /* set accountId (no built-in call needs it) */ break
    case "NORBIX_NETWORK_ERROR":          /* retry */ break
    default:                              print(error.localizedDescription)
    }

    // httpStatus / errorCode are the names every Norbix SDK uses.
    // status / code are the same values, kept for older code.
    print(error.httpStatus, error.errorCode, error.message)
    for item in error.errors {
        print(item.errorCode ?? "", item.fieldName ?? "", item.message ?? "")
    }
    print(error.body ?? "") // the answer exactly as it arrived
}
```

`message` and `errorCode` are the gateway's own. The gateway puts them inside
`responseStatus.errors[]`, so the SDK reads that list first, takes the first
entry for the message and the code, and keeps every entry in `errors`. Only
when the body has no `responseStatus` are the top-level `message` and
`errorCode` read. `Request failed (HTTP N)` with the code `HTTP_<status>` is
the last fallback, used when the body says nothing — a 500 page that is not
JSON, say.

`retryAfterSeconds` (`Int?`) is the answer's `Retry-After` header in whole
seconds — the number itself, or the seconds until the HTTP date it names (never
below 0); `nil` when the header is absent or unreadable. A 429 carries it, for
example `CM-ERRORS-LOGGING-003` from `client.logs.writeLogs` when the project's
per-minute log quota is used up:

```swift
do {
    _ = try await client.logs.writeLogs(["entries": entries])
} catch let error as NorbixError where error.httpStatus == 429 {
    try await Task.sleep(nanoseconds: UInt64(error.retryAfterSeconds ?? 60) * 1_000_000_000)
    // then send the entries again
}
```

A 401 `CM-ERRORS-MEMBERSHIP-USERS-050` means the login's credentials changed
(password changed or reset) after this session signed in: call `login` again.
The sign-in answer carries the new `credentialVersion` (see
[`docs/api/membership.md`](./docs/api/membership.md#credential-version-gateway-239)).

The Database calls follow rules the gateway checks (bulk writes with an empty
filter need `"allRecords": true`, `$` operators in an update body are refused,
one schema-trigger copy per env) — the rules and each refusal's error code are
in [`docs/database-rules.md`](./docs/database-rules.md).

### Breaking change — a refused call now throws

The gateway answers a business refusal (an unknown id, a rule that says no)
with **HTTP 200** and `responseStatus.isSuccess = false`. The SDK used to hand
that answer back as a normal value, so code carried on as if the call had
worked. It now throws a `NorbixError` with `httpStatus` 200 and the gateway's
message and error code.

If your code checked the `responseStatus` of the answer itself, move that check
into a `catch`. `downloadData` (file download, the public file link) answers
with raw bytes rather than a document, is not JSON, and is unchanged.

## SDK maintenance

API/Hub wrappers, tests, and module docs are generated by the SDK maintenance
workflow.

## Development

```bash
swift test
swift build
```

## Versioning

The major version is frozen at **v1** until the public launch.

- A breaking change is released as a **minor** (for example v1.2.0 → v1.3.0), never as a new major.
- Write it as `feat(<scope>): <what>` and add a line `Breaking: <what changed and what callers must do>` in plain words, in the pull-request body and in the commit message.
- Never mark it the conventional-commits way: no `!` in the title (`feat!:`), no BREAKING CHANGE footer. The `PR title` check fails a pull request that does.
- As a safety net, the release config (`.releaserc.json` → `releaseRules`) maps breaking commits to a minor, so one that slips through still does not bump the major.

## Release model

Push to `main`, `next`, or `beta`:

- run CI
- semantic-release calculates version from commits
- create git tag + GitHub release

Swift Package Manager consumers get new versions from git tags/releases.

## Realtime events

`client.realtime()` receives, live, the events a workflow `sse.publish` step
or a trigger's SSE action sends to the signed-in user — no polling. It opens
`/event-stream` on the project's API host with the user's token (read again at
every connect, so a renewed token is used), keeps the subscription alive with
heartbeats, and reconnects with backoff when the connection drops.

```swift
import NorbixApi
import NorbixCore

_ = try await norbix.login(.init(userName: "olivia@example.com", password: "…"))

let realtime = norbix.realtime()                 // this user's own events
realtime.on("picture.progress") { event in
    // event.data: the step's mapped tokens + workflowId, runId, stepId
    let percent = event.data["percent"]?.stringValue ?? "0"
    Task { @MainActor in progress = Double(percent) ?? 0 }
}
realtime.onStatus { status in print("realtime:", status) }  // connecting, open, reconnecting, refused, closed
try await realtime.connect()                     // returns once the stream is open
// …
realtime.close()
```

Or as an `AsyncStream` (SwiftUI `.task { }`):

```swift
.task {
    let realtime = norbix.realtime()
    let events = realtime.events()          // take the stream first: no event is missed
    defer { realtime.close() }              // the view went away (the task is cancelled)
    do { try await realtime.connect() } catch { return }
    for await event in events where event.name == "picture.progress" {
        if Task.isCancelled { break }
        progress = event.data["percent"]?.doubleValue ?? 0
    }
}
```

- `event.name` is the step's `eventName` (default `workflow.step.{stepId}`),
  `event.data` the payload's `data`, `event.decode(MyType.self)` decodes it.
  `event.notificationId` is set when the step had `persist: true`.
- Events sent to one user (`ToCurrentUser`, `ToSpecifiedUsers`) need no
  channel. To also receive `ToAll` events:
  `norbix.realtime(channels: [NorbixRealtimeChannel.inApp(projectId)])`.
- A 401 / 403 / 404 on connect is final: `connect()` throws a `NorbixError`
  (the gateway's `code`), the status is `refused`, there is no retry.
- There is no replay: an event sent while the app was offline or in the
  background is not sent again. When the status becomes `open`, read the
  current state once (e.g. the record the workflow updates).
- iOS suspends network connections in the background; call `close()` when the
  app leaves the foreground and `connect()` again when it returns.
- `NorbixRealtimeClient` keeps running until `close()`: keep a reference and
  close it when the screen goes away.

## End-user AI chat and project AI settings

`client.ai` (NorbixApi) is the end-user AI chat for a signed-in project user:
availability, sessions, entries, feedback, attachments, memory and
`startEndUserChatTurn`, which answers at once with a `turnId`. The answer
streams over the gateway's SSE endpoint on the user's own channel
`ai-chat:{projectId}:{authId}` (events `ai.chat.turn.*`, `ai.chat.session.*`);
a subscription to another user's channel is refused with 403 and
`responseStatus.errorCode = "AiChatChannelRefused"` before the stream starts —
do not retry it. This SDK has no SSE client. Path tokens are read from the
request dictionary.

```swift
let turn = try await api.ai.startEndUserChatTurn(["sessionId": sessionId, "message": "What can you do?"])
let entries = try await api.ai.getEndUserChatEntries(["SessionId": sessionId])
```

**Held actions.** A tool that changes something (sends, pays, creates,
deletes) is not run by the assistant: it lands in the chat as an
`action.pending` entry with the tool and its exact arguments, and runs only on
the signed-in user's own decision — never on the model's word.
`decideEndUserChatAction` with `"decision": "apply"` runs it once, as the user;
`"dismiss"` runs nothing. The answer's `status` is `applied`, `failed` or
`skipped`; a second decision is refused with 409.

```swift
_ = try await api.ai.decideEndUserChatAction(["SessionId": sessionId, "EntryId": entryId, "decision": "apply"])
```

Project owners configure the assistant on the Hub: `hub.account`
(`getProjectAiSettings`, `updateProjectAiSettings`, `createProjectAiAssistant`,
`updateProjectAiAssistant`, `deleteProjectAiAssistant`, `getProjectAiUsage`)
and `hub.ai` (`getEmbeddingIntegrations`,
`saveEmbeddingIntegration`, `getEmbeddingIntegration`,
`deleteEmbeddingIntegration`, `testEmbeddingIntegration`,
`setLlmIntegrationAsDefault`). Tables: `docs/api/ai.md`, `docs/hub/ai.md`,
`docs/hub/account.md`.

## Social sign-in and link identity

Google, Apple, Microsoft, GitHub, Facebook, X and Okta for project users.
On a phone, sign in **natively** first; the browser way works for every
provider.

- **Sign in with Apple (built in):** `client.membership.signInWithApple(presentationAnchor:)`
  on iOS, macOS and visionOS. It uses AuthenticationServices (a system
  framework, no new dependency), makes a nonce, and sends Apple's ID token to
  Norbix. Add the **Sign in with Apple** capability in Xcode; your app's
  bundle id must be the Apple integration's **App Bundle Identifier**.
- **Google Sign-In SDK → ID token:** `signInWithIdToken(provider: "google", idToken: user.idToken.tokenString)`.
  Add your iOS client id to the Google integration's native client ids.
- **Facebook Limited Login → ID token:** `signInWithIdToken(provider: "facebook", idToken:rawNonce:)`.
- `NorbixNonce.make()` → `(raw, sha256Hex)` for apps that run the provider's
  SDK themselves.
- **Browser way:** `signInWithSocialProvider(_:returnUrl:presentationContextProvider:)`
  runs `ASWebAuthenticationSession`; `returnUrl` is your app link
  (`com.example.app://auth/callback`), saved in the project's Membership →
  app return addresses; the callback scheme is taken from it. The pair
  `beginNativeSocialSignIn(_:returnUrl:env:)` /
  `completeNativeSocialSignIn(callbackUrl:codeVerifier:env:)` does the same
  with your own session code (and with a universal link). PKCE is built in.
- **Web:** `socialSignInUrl(_:returnUrl:codeChallenge:env:)` (or the public
  config's `startUrl`), then `exchangeSocialSignInCode` on the return page.
- **Link:** `startLinkIdentity` and `linkIdentity`.
- **The merge step:** when the provider's e-mail belongs to a password account
  that never verified it, the sign-in answers `merge_required` instead of a
  dead end — a 409 whose `error.socialMergeRequired` carries the ticket and
  the masked e-mail (native), or `.mergeRequired(provider:ticket:email:codeVerifier:)`
  (browser). Ask for that account's password once and call
  `mergeSocialSignIn(provider, ticket:, password:, codeVerifier:)`: the e-mail
  is verified, the provider linked, the person signed in. Wrong password →
  `error.socialMergeAttemptsLeft` (5 tries, 5 minutes).
- OAuth modes are gone: no `mode` parameter any more.
- Not run on a device or simulator yet; checked by unit tests and by
  compiling for every Apple platform.

See [docs/api/membership.md](docs/api/membership.md#social-sign-in-and-link-identity).

## Project settings, public config, MCP endpoint and AI service users

- `hub.account`: `updateProjectAdminUrl`, `getAdminPortalStructure`,
  `assignAdminPortalServiceUser`. The brand and the sign-in settings are
  always public.
- `api.publicProjects`: `getPublicProjectConfig` — no sign-in; sent with no
  `Authorization` header.
- `hub.account`, AI service users: `createAiServiceUser`, `listAiServiceUsers`,
  `rotateAiServiceUserKey`, `revokeAiServiceUserKey`, `deleteAiServiceUser`.
- `hub.account`, developer MCP endpoint: `sendMcpMessage`, `openMcpStream`,
  `endMcpSession`. They return an `McpResponse` that carries the session id
  from the `Mcp-Session-Id` answer header.

```swift
let config = try await api.publicProjects.getPublicProjectConfig(projectId: projectId)
```

Tables and the MCP example: `docs/hub/account.md`, `docs/api/public_projects.md`.

