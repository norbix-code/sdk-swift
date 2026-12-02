# API · Public projects

No sign-in: both calls go out with no `Authorization` header, even when the
client has a key (like the public file link).

| Method | Verb | Path | Scope |
| --- | --- | --- | --- |
| `getPublicProjectConfig` | `GET` | `/{version}/public/projects/{ProjectId}/config` | `unauthenticated` |
| `getPublicProjectLegal` | `GET` | `/{version}/public/projects/{ProjectId}/legal/{Kind}` | `unauthenticated` |

```swift
let config = try await api.publicProjects.getPublicProjectConfig(projectId: "p1")
let terms = try await api.publicProjects.getPublicProjectLegal(projectId: "p1", kind: "terms") // or "privacy"
// ["kind": "terms", "title": ..., "body": <markdown>, "available": true]
```

`config["auth"]["socialSignIn"]` lists the project's social sign-in buttons
(`PublicSocialSignInDto`): `provider`, `displayName`, `startPath` (relative),
`startUrl` (the absolute start on the project's own API host, the same URL
`membership.socialSignInUrl` builds; `nil` when the install has no public
address) and `callbackUrl` (the redirect URI to register at the provider for
this environment). The SDK returns the answer untyped (`[String: Any]`); see
[membership.md](membership.md#social-sign-in-and-link-identity).
