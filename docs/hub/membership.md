# HUB · Membership

| Method | Verb | Path | Scope |
| --- | --- | --- | --- |
| `deleteMembershipTrigger` | `DELETE` | `/{version}/membership/triggers/{triggerId}` | `project` |
| `disableMembershipTrigger` | `PATCH` | `/{version}/membership/triggers/{triggerId}/disable` | `project` |
| `enableMembershipTrigger` | `PATCH` | `/{version}/membership/triggers/{triggerId}/enable` | `project` |
| `getMembershipTrigger` | `GET` | `/{version}/membership/triggers/{id}` | `project` |
| `getMembershipTriggers` | `GET` | `/{version}/membership/triggers` | `project` |
| `getMembershipTriggerEventValues` | `GET` | `/{version}/membership/triggers/event-values` | `project` |
| `getMembershipEmailBindings` | `GET` | `/{version}/membership/settings/email-bindings` | `project` |
| `saveMembershipTrigger` | `POST` | `/{version}/membership/triggers` | `project` |
| `createRole` | `POST` | `/{version}/membership/roles` | `project` |
| `deleteRole` | `DELETE` | `/{version}/membership/roles` | `project` |
| `getRole` | `GET` | `/{version}/membership/roles/{Id}` | `project` |
| `getRoles` | `GET` | `/{version}/membership/roles` | `project` |
| `updateRolePolicies` | `PATCH` | `/{version}/membership/roles` | `project` |
| `createPolicy` | `POST` | `/{version}/membership/policies` | `project` |
| `deletePolicy` | `DELETE` | `/{version}/membership/policies` | `project` |
| `getPolicy` | `GET` | `/{version}/membership/policies/{Id}` | `project` |
| `getPolicies` | `GET` | `/{version}/membership/policies` | `project` |
| `updatePolicy` | `PUT` | `/{version}/membership/policies` | `project` |
| `deleteMembershipIntegration` | `DELETE` | `/{version}/membership/integrations/{Id}` | `project` |
| `disableMembershipIntegration` | `PUT` | `/{version}/membership/integrations/{Id}/disable` | `project` |
| `enableMembershipIntegration` | `PUT` | `/{version}/membership/integrations/{Id}/enable` | `project` |
| `getMembershipIntegration` | `GET` | `/{version}/membership/integrations/{id}` | `project` |
| `getMembershipIntegrations` | `GET` | `/{version}/membership/integrations` | `project` |
| `saveMembershipIntegration` | `POST` | `/{version}/membership/integrations` | `project` |
| `getUserAiPlan` | `GET` | `/{version}/membership/users/{userId}/ai-plan` | `project` |

## Social sign-in: the redirect URI to register

`getMembershipIntegration(["id": …])` answers the integration
(`MembershipIntegrationDto`, untyped `[String: Any]`). For a social provider,
`item.callbackUrl` is the redirect URI to register at the provider, for the
environment asked for:
`https://pr-<32 hex>.api.<domain>/v3/membership/auth/social/<provider>/callback/<projectId>/<ENV>`.
Register one per environment that signs users in; an environment without its
own copy of the integration uses the PROD copy, so the PROD OAuth client must
list that environment's URI too. See
[../api/membership.md](../api/membership.md#social-sign-in-and-link-identity).
