# HUB · Code

Code integrations (the credentials of your own cloud: AWS Lambda, Azure
Functions, Google Cloud Functions), the marketplace, cloud functions and
workflows (beta).
Norbix does not host code: a trigger's `Code` action, a scheduler
`CodeFunctionalCall` task or `invokeCodeFunction` runs a function in your
cloud and sends it one event envelope (`CodeFunctionEventDto` in
the [API reference](https://docs.norbix.ai/api-reference/)). Path ids go in the request dictionary (keys are
matched to the `{…}` tokens case-insensitively); the other keys are the query
for `GET` / `DELETE` and the JSON body otherwise.

| Method | Verb | Path | Scope |
| --- | --- | --- | --- |
| `enableCode` | `PUT` | `/{version}/code/enable` | `project` |
| `disableCode` | `PUT` | `/{version}/code/disable` | `project` |
| `getCodeIntegrations` | `GET` | `/{version}/code/integrations` | `project` |
| `getCodeIntegration` | `GET` | `/{version}/code/integrations/{id}` | `project` |
| `saveCodeIntegration` | `POST` | `/{version}/code/integrations` | `project` |
| `testCodeIntegration` | `POST` | `/{version}/code/integrations/test` | `project` |
| `confirmCodeIntegrationHumanDelivery` | `POST` | `/{version}/code/integrations/confirm-human-delivery` | `project` |
| `deleteCodeIntegration` | `DELETE` | `/{version}/code/integrations/{Id}` | `project` |
| `enableCodeIntegration` | `PUT` | `/{version}/code/integrations/{Id}/enable` | `project` |
| `disableCodeIntegration` | `PUT` | `/{version}/code/integrations/{Id}/disable` | `project` |
| `getMarketplaceListings` | `GET` | `/{version}/code/marketplace/listings` | `project` |
| `getMarketplaceListing` | `GET` | `/{version}/code/marketplace/listings/{ListingViewId}` | `project` |
| `installMarketplaceWorkflow` | `POST` | `/{version}/code/marketplace/listings/{ListingViewId}/install-workflow` | `project` |
| `getMarketplaceListingFunctionTokens` | `GET` | `/{version}/code/marketplace/listings/{ListingViewId}/functions/{FunctionKey}/tokens` | `project` |
| `getMarketplaceListingTools` | `GET` | `/{version}/code/marketplace/listings/{ListingViewId}/tools` | `project` |
| `getMarketplaceIntegrations` | `GET` | `/{version}/code/marketplace/integrations` | `project` |
| `getMarketplaceIntegration` | `GET` | `/{version}/code/marketplace/integrations/{IntegrationViewId}` | `project` |
| `saveMarketplaceIntegration` | `POST` | `/{version}/code/marketplace/integrations` | `project` |
| `deleteMarketplaceIntegration` | `DELETE` | `/{version}/code/marketplace/integrations/{IntegrationViewId}` | `project` |
| `enableMarketplaceIntegration` | `POST` | `/{version}/code/marketplace/integrations/{IntegrationViewId}/enable` | `project` |
| `disableMarketplaceIntegration` | `POST` | `/{version}/code/marketplace/integrations/{IntegrationViewId}/disable` | `project` |
| `testMarketplaceIntegration` | `POST` | `/{version}/code/marketplace/integrations/{IntegrationViewId}/test` | `project` |
| `getMarketplaceIntegrationTools` | `GET` | `/{version}/code/marketplace/integrations/{IntegrationViewId}/tools` | `project` |
| `getMarketplaceIntegrationAccess` | `GET` | `/{version}/code/marketplace/integrations/{IntegrationViewId}/access` | `project` |
| `setMarketplaceIntegrationRoleAccess` | `PUT` | `/{version}/code/marketplace/integrations/{IntegrationViewId}/access/roles` | `project` |
| `saveMarketplaceIntegrationCustomAccess` | `POST` | `/{version}/code/marketplace/integrations/{IntegrationViewId}/access/roles/custom` | `project` |
| `startMarketplaceIntegrationSignIn` | `POST` | `/{version}/code/marketplace/integrations/{IntegrationViewId}/oauth/start` | `project` |
| `signOutMarketplaceIntegration` | `POST` | `/{version}/code/marketplace/integrations/{IntegrationViewId}/oauth/sign-out` | `project` |
| `replaceMarketplaceIntegrationSecrets` | `PUT` | `/{version}/code/marketplace/integrations/{IntegrationViewId}/secrets` | `project` |
| `revealMarketplaceIntegrationSecrets` | `POST` | `/{version}/code/marketplace/integrations/{IntegrationViewId}/secrets/reveal` | `project` |
| `setMarketplaceIntegrationTokenMappings` | `PUT` | `/{version}/code/marketplace/integrations/{IntegrationViewId}/token-mappings` | `project` |
| `getMarketplaceFunctionCatalog` | `GET` | `/{version}/code/marketplace/integrations/{IntegrationViewId}/catalog` | `project` |
| `getMarketplaceFunctions` | `GET` | `/{version}/code/marketplace/integrations/{IntegrationViewId}/functions` | `project` |
| `getMarketplaceFunction` | `GET` | `/{version}/code/marketplace/integrations/{IntegrationViewId}/functions/{FunctionViewId}` | `project` |
| `saveMarketplaceFunction` | `POST` | `/{version}/code/marketplace/integrations/{IntegrationViewId}/functions` | `project` |
| `deleteMarketplaceFunction` | `DELETE` | `/{version}/code/marketplace/integrations/{IntegrationViewId}/functions/{FunctionViewId}` | `project` |
| `enableMarketplaceFunction` | `POST` | `/{version}/code/marketplace/integrations/{IntegrationViewId}/functions/{FunctionViewId}/enable` | `project` |
| `disableMarketplaceFunction` | `POST` | `/{version}/code/marketplace/integrations/{IntegrationViewId}/functions/{FunctionViewId}/disable` | `project` |
| `getMarketplaceFunctionTokens` | `GET` | `/{version}/code/marketplace/integrations/{IntegrationViewId}/functions/{FunctionViewId}/tokens` | `project` |
| `invokeMarketplaceFunction` | `POST` | `/{version}/code/marketplace/functions/{FunctionViewId}/invoke` | `project` |
| `getMarketplaceFunctionRuns` | `GET` | `/{version}/code/marketplace/functions/runs` | `project` |
| `getMarketplaceCategories` | `GET` | `/{version}/code/marketplace/categories` | `project` |
| `discoverMarketplace` | `GET` | `/{version}/code/marketplace/discover` | `project` |
| `getCodeFunctions` | `GET` | `/{version}/code/functions` | `project` |
| `getCodeFunctionQualifiers` | `GET` | `/{version}/code/functions/qualifiers` | `project` |
| `invokeCodeFunction` | `POST` | `/{version}/code/functions/invoke` | `project` |
| `getCodeFunctionEventSample` | `GET` | `/{version}/code/functions/event-sample` | `project` |
| `getCodeFunctionRuns` | `GET` | `/{version}/code/functions/runs` | `project` |
| `getCodeWorkflows` | `GET` | `/{version}/code/workflows` | `project` |
| `saveCodeWorkflow` | `PUT` | `/{version}/code/workflows` | `project` |
| `getCodeWorkflow` | `GET` | `/{version}/code/workflows/{Id}` | `project` |
| `deleteCodeWorkflow` | `DELETE` | `/{version}/code/workflows/{Id}` | `project` |
| `getCodeWorkflowDraft` | `GET` | `/{version}/code/workflows/{Id}/draft` | `project` |
| `discardCodeWorkflowDraft` | `DELETE` | `/{version}/code/workflows/{Id}/draft` | `project` |
| `publishCodeWorkflow` | `POST` | `/{version}/code/workflows/{Id}/publish` | `project` |
| `getCodeWorkflowVersions` | `GET` | `/{version}/code/workflows/{Id}/versions` | `project` |
| `getCodeWorkflowVersionDiff` | `GET` | `/{version}/code/workflows/{Id}/versions/diff` | `project` |
| `enableCodeWorkflow` | `PUT` | `/{version}/code/workflows/{Id}/enable` | `project` |
| `disableCodeWorkflow` | `PUT` | `/{version}/code/workflows/{Id}/disable` | `project` |
| `invokeCodeWorkflow` | `POST` | `/{version}/code/workflows/{Id}/invoke` | `project` |
| `getCodeWorkflowRuns` | `GET` | `/{version}/code/workflows/{Id}/runs` | `project` |
| `resumeCodeWorkflowRunByKey` | `POST` | `/{version}/code/workflows/{Id}/resume` | `project` |
| `validateCodeWorkflow` | `POST` | `/{version}/code/workflows/validate` | `project` |
| `getCodeWorkflowSchema` | `GET` | `/{version}/code/workflows/schema` | `project` |
| `enableCodeWorkflows` | `PUT` | `/{version}/code/workflows/enable` | `project` |
| `disableCodeWorkflows` (deprecated: refused since 2026-11-17 with `CM-ERRORS-WORKFLOWS-045`, workflows cannot be switched off) | `PUT` | `/{version}/code/workflows/disable` | `project` |
| `getCodeWorkflowWaitingRuns` | `GET` | `/{version}/code/workflows/runs` | `project` |
| `getCodeWorkflowRun` | `GET` | `/{version}/code/workflows/runs/{RunId}` | `project` |
| `getCodeWorkflowRunLogs` | `GET` | `/{version}/code/workflows/runs/{RunId}/logs` | `project` |
| `resumeCodeWorkflowRun` | `POST` | `/{version}/code/workflows/runs/{RunId}/resume` | `project` |
| `retryCodeWorkflowRunStep` | `POST` | `/{version}/code/workflows/runs/{RunId}/retry` | `project` |
| `cancelCodeWorkflowRun` | `POST` | `/{version}/code/workflows/runs/{RunId}/cancel` | `project` |
| `openCodeWorkflowResumeLink` | `GET` | `/{version}/code/workflows/resume/{Token}` | `optional` |
| `useCodeWorkflowResumeLink` | `POST` | `/{version}/code/workflows/resume/{Token}` | `optional` |


## Composio listings and discovery

Composio toolkits are Code Marketplace listings too: a listing carries `source`
(`Norbix`, `Mcp` or `Composio`) and `sourceRef` (`toolkit`, `version`,
`toolsCount`). Browse only them with the `sources` filter:

```swift
let composio = try await hub.code.getMarketplaceListings(["sources": ["Composio"]])
```

Find a tool by what it does, not by name. `getMarketplaceCategories` lists the
capability categories with their listing counts (`totalListings`, `categories`);
`discoverMarketplace` takes exactly one of `category` or `vendor` and answers
three groups — `ready` (call it now), `onConnection` (enable or add a function
first) and `notConnected` — plus `hasMore`. Page with `pageSize` and the
`startingAfter` token of the last answer:

```swift
let categories = try await hub.code.getMarketplaceCategories()
let page = try await hub.code.discoverMarketplace(["category": "email", "pageSize": 20])
```

Enable a Composio listing with your own Composio key. `composioApiKey` is
write-only (never read back); `composioIntegrationName` names the Code
integration created from it (default `Composio`). The listing goes inside
`integration`; the key fields sit next to it. Later connections reuse that
integration (`integration.config.composioIntegrationId`) instead of a new key:

```swift
_ = try await hub.code.saveMarketplaceIntegration([
    "integration": ["listingViewId": "ml_composio_gmail_v1"],
    "composioApiKey": "<your Composio key>",
    "composioIntegrationName": "Composio",
])
```

A Composio connection has one function per tool. The tool catalog is paged —
`getMarketplaceFunctionCatalog` takes `pageSize`, `startingAfter` and a
`prefix` (for example `GMAIL_`) and answers `hasMore`. A Code integration with
provider `Composio` (`saveCodeIntegration`, a secret `apiKey`) can also be
created on its own.

Before any connection exists, `getMarketplaceListingTools(["listingViewId": …])`
lists a listing's tools the same way (`pageSize`, `startingAfter`, `prefix`) and
answers `tools`, `total` and `hasMore`.

## Marketplace function runs

Each call of a marketplace function is one run row: an invoke (user, API key,
AI), a trigger run or a scheduler fire. `getMarketplaceFunctionRuns` takes
exactly one of `functionId` (every source, newest first, up to 50),
`triggerId` or `taskId`, plus `limit` (1–50, default 20):

```swift
let runs = try await hub.code.getMarketplaceFunctionRuns(["functionId": "func_…", "limit": 10])
```

A row carries `status` (`ok` / `failed` / `skipped`, nil on rows written before
the field existed), `durationMs`, `source`, `event`, `correlationId` and
`hasDetails`. The input, steps and response of a run are written to the
project log under the row's `correlationId`, only while the environment's
Norbix Logging is on — then `hasDetails` is true. The gateway serves them at
`GET /{version}/logs/audit?targetCorrelationId={correlationId}`; this SDK has
no method for that logs route yet (`hub.logs` covers the logging settings and
integrations only), so read the details from another Norbix SDK or the CLI.

## Cloud functions

The five `code/functions` routes of the gateway contract `Code.Functions.md`
(§3.3, §3.4, §5.1); every route of the module is asserted (verb, path; the
five also query / body) in `Tests/NorbixHubTests/CodeModuleTests.swift`.

| Method | Parameters |
| --- | --- |
| `getCodeFunctions` | query: `integrationId` (required), `prefix`, `tag` (`key` or `key=value`), `pageSize`, `startingAfter`, `endingBefore` — a live listing from the provider |
| `getCodeFunctionQualifiers` | query: `integrationId`, `functionId` — the aliases and versions |
| `invokeCodeFunction` | body: `functionRef` `{integrationId, functionId, qualifier?}`, `payload?`, `invocationType` (`Sync` / `Async`), `runAsUserId?`, `config?` → `{statusCode, output, durationMs, requestId?, logs?}` |
| `getCodeFunctionEventSample` | query: `source` (`database` · `membership` · `files` · `payments` · `ai` · `scheduler` · `manual`, any case), `event?`, `schemaId?` — a sample envelope for a local run |
| `getCodeFunctionRuns` | query: exactly one of `triggerId` / `taskId`, `limit` (1–50, default 20) — the last runs, newest first; each run carries `input` — the scrubbed envelope a Fake-provider run received |

```swift
let functions = try await hub.code.getCodeFunctions(["integrationId": "int_1", "prefix": "orders-"])
let result = try await hub.code.invokeCodeFunction([
    "functionRef": ["integrationId": "int_1", "functionId": "orders-on-update", "qualifier": "prod"],
    "payload": ["orderId": "6ac54a59212c29912eaddd81", "dryRun": true],
    "invocationType": "Sync",
])
let runs = try await hub.code.getCodeFunctionRuns(["triggerId": "trg_1", "limit": 5])
```

The envelope the function receives: `event`, `source`, `context`
(`projectId`, `environment`, `hubUrl`, `apiUrl`, `runAs.accessToken` — a
15-minute token for the run-as user) and `data` with one slot per source
(`database`, `user`, `file`, `payment`, `ai`, `task`, `payload`).

## Workflows (beta)

Workflows are in beta; bugs may occur. The 26 `code/workflows` routes of the
gateway contract `Code.Workflows.md` §7 are in the table above; each one is
asserted (verb, path, path / query / body) in
`Tests/NorbixHubTests/CodeWorkflowsTests.swift`. The two signed resume-link
routes (`openCodeWorkflowResumeLink`, `useCodeWorkflowResumeLink`) use the
`optional` scope: the token in the link is the key, and auth is sent only when
the client has one. The Api client has the four end-user routes
([api/code.md](../api/code.md)).

```swift
let saved = try await hub.code.saveCodeWorkflow(["definition": definition])
_ = try await hub.code.publishCodeWorkflow(["id": "wf_1"])
let run = try await hub.code.invokeCodeWorkflow(["id": "wf_1", "payload": ["orderId": "ord_1"], "waitSeconds": 10])
let waiting = try await hub.code.getCodeWorkflowWaitingRuns(["assignee": "me"])
_ = try await hub.code.resumeCodeWorkflowRun(["runId": "run_1", "decision": "approved"])
```

## Workflow listings (beta)

`getMarketplaceListings` takes `kind`: `Connector` (the default, so a call that sends nothing sees
what it always saw) or `Workflow`. A workflow listing's `workflow.references` names what to fill.
`installMarketplaceWorkflow` takes `listingViewId` and `references` (a value for every declared
key), plus `name` and `executionIdentityId`, and saves a new workflow's **draft**: nothing runs and
nothing is published. The env is the client's. A connector listing is `CM-ERRORS-MARKETPLACE-035`;
a reference missing or undeclared is `CM-ERRORS-MARKETPLACE-036`, one error per key.
