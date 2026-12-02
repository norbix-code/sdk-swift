# API · Membership

| Method | Verb | Path | Scope |
| --- | --- | --- | --- |
| `blockUser` | `PATCH` | `/{version}/membership/users/block` | `project` |
| `saveSystemUserWithPermissions` | `POST` | `/{version}/membership/users/register/service` | `project` |
| `saveGuestUser` | `POST` | `/{version}/membership/users/register/guest` | `project` |
| `saveUserNameUser` | `POST` | `/{version}/membership/users/register/user-name` | `project` |
| `saveEmailUser` | `POST` | `/{version}/membership/users/register/email` | `project` |
| `savePhoneUser` | `POST` | `/{version}/membership/users/register/phone` | `project` |
| `savePhoneUserNameWithPermissions` | `POST` | `/{version}/membership/users/register/phone-with-permissions` | `project` |
| `saveEmailUserNameWithPermissions` | `POST` | `/{version}/membership/users/register/email-with-permissions` | `project` |
| `saveUserNameWithPermissions` | `POST` | `/{version}/membership/users/register/user-name-with-permissions` | `project` |
| `deleteUser` | `DELETE` | `/{version}/membership/users` | `project` |
| `getUser` | `GET` | `/{version}/membership/users/{id}` | `project` |
| `getUsers` | `GET` | `/{version}/membership/users` | `project` |
| `getUserPreferences` | `GET` | `/{version}/membership/users/{id}/preferences` | `project` |
| `inviteUser` | `POST` | `/{version}/membership/users/invite` | `project` |
| `assignRolePermissions` | `PUT` | `/{version}/membership/users/assign-roles` | `project` |
| `unblockUser` | `PATCH` | `/{version}/membership/users/unblock` | `project` |
| `updateUser` | `PUT` | `/{version}/membership/users` | `project` |
| `updateUserPreferences` | `PUT` | `/{version}/membership/users/{id}/preferences` | `project` |
| `getUserAiPlan` | `GET` | `/{version}/membership/users/{userId}/ai-plan` | `project` |
| `startLinkIdentity` | `POST` | `/{version}/membership/auth/{UserId}/link-identity/start` | `project` |
| `linkIdentity` | `POST` | `/{version}/membership/auth/{UserId}/link-identity` | `project` |
| `exchangeSocialSignInCode` | `POST` | `/{version}/membership/auth/social/{Provider}/exchange` | `unauthenticated` |
| `socialSignInUrl` | — | builds `GET /{version}/membership/auth/social/{provider}?projectId=…` (a URL, not a call) | — |
| `beginNativeSocialSignIn` | — | builds the start with `mode` and a PKCE challenge; answers `url` + `codeVerifier` (not a call) | — |
| `completeNativeSocialSignIn` | `POST` | reads the callback URL; for a sign-in code calls `/{version}/membership/auth/social/{Provider}/exchange` | `unauthenticated` |
| `signInWithSocialProvider` | — | iOS / macOS / visionOS: begin → `ASWebAuthenticationSession` → complete | — |
| `verifyEmailAddress(token:)` | `POST` | `/{version}/membership/userauth/email-verification/confirm` | `optional` |
| `resendEmailAddressVerification(email:)` | `POST` | `/{version}/membership/userauth/email-verification/resend` | `optional` |

## Social sign-in and link identity

Project users can sign in with Google, Apple, Microsoft, GitHub, Facebook, X or
Okta. The project's enabled providers are in the public config
(`publicProjects.getPublicProjectConfig` → `auth.socialSignIn`: `provider`,
`displayName`, `startPath`, `startUrl`, `callbackUrl`).

The flow on every platform: the browser opens the **start** on the project's
own API host → the provider → the gateway's **callback** (same host) → your
app's page or scheme URL with `?code=…&provider=…` (a link: `&intent=link`) or
`?error=…` → your app trades the code with one **exchange** call (2 minutes,
once).

### iOS, macOS and visionOS (native apps)

> These flows were checked by unit tests and by compiling for iOS, macOS,
> tvOS, watchOS and visionOS. They have **not** been run on a device or a
> simulator yet.

A link alone is not enough in an app. Open the start in the **system browser
auth session** (`ASWebAuthenticationSession`), never in a `WKWebView`: Google
refuses embedded web views, and the start's cookie must stay in one browser.

**1. Set up the integration (Cloud, once per app).** Give the social
integration an OAuth **mode** for the app, for example `ios`, whose
**Callback URL** is your app's scheme URL (`com.example.app://auth/callback`)
or a universal link (https). Do not use `returnUrl` in an app: it must be
https on an allowed origin, so an app scheme is refused. Register the scheme
in the app's `Info.plist` (`CFBundleURLTypes`).

**2. Register the redirect URI at the provider.** It is the gateway's
callback, not your app's URL:
`https://pr-<32 hex>.api.<domain>/v3/membership/auth/social/<provider>/callback/<projectId>/<ENV>`.
Copy it from Cloud, from `auth.socialSignIn[].callbackUrl`, or from the
integration's `callbackUrl` (`hub.membership.getMembershipIntegration`). Register
one per environment that signs users in. An environment without its own copy
of the integration uses the PROD copy, so the PROD OAuth client must list that
environment's URI too. **Apple:** add the URI to the Services ID's "Return
URLs" and the project host (`pr-<32 hex>.api.<domain>`) under "Domains and
Subdomains".

**3a. One call (iOS, macOS, visionOS)** — for a Callback URL on an app
scheme. With a universal link (https) as the Callback URL, the session's
`callbackURLScheme` does not apply: use the pair (3b) and pass the URL your
app's link handler receives to `completeNativeSocialSignIn`.

```swift
import AuthenticationServices
import NorbixApi

final class SignInController: UIViewController, ASWebAuthenticationPresentationContextProviding {
    let client: NorbixApiClient = …

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        view.window!
    }

    @MainActor
    func signInWithGoogle() async {
        do {
            let result = try await client.membership.signInWithSocialProvider(
                "google",
                mode: "ios",                         // the mode whose Callback URL is your scheme
                callbackURLScheme: "com.example.app", // without "://"
                presentationContextProvider: self
            )
            switch result {
            case .signedIn(_, let auth):  // the client now uses auth.bearerToken
                print(auth.userId ?? "", auth.expiration as Any)
            case .linkCode(let provider, let code):
                break // only after a link start: finish with linkIdentity
            case .failed(let error, _):
                print("sign-in failed:", error) // see "Errors" below
            }
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            // the user closed the sheet
        } catch {
            // NorbixError: the exchange was refused (CM-ERRORS-MEMBERSHIP-051, -058, …)
        }
    }
}
```

**3b. The same with your own session code** (the pair has no platform
dependency; use it on any platform or with another browser session):

```swift
// begin: the start URL (project host, mode, PKCE challenge) and the verifier.
let start = try client.membership.beginNativeSocialSignIn("google", mode: "ios") // env: "TEST" optional

let session = ASWebAuthenticationSession(url: start.url, callbackURLScheme: "com.example.app") { callbackUrl, error in
    guard let callbackUrl else { return } // error: ASWebAuthenticationSessionError.canceledLogin, …
    Task {
        // complete: reads code / provider / intent / error and trades the code with the verifier.
        let result = try await client.membership.completeNativeSocialSignIn(callbackUrl: callbackUrl, start: start)
        // .signedIn(provider:auth:) · .linkCode(provider:code:) · .failed(error:provider:)
    }
}
session.presentationContextProvider = self      // required
session.prefersEphemeralWebBrowserSession = false // true: no cookies shared with Safari
session.start()                                 // keep a strong reference to `session` until it ends
```

- **PKCE is required in practice for an app.** `beginNativeSocialSignIn`
  makes the verifier and sends only the challenge; keep `start.codeVerifier`
  in memory (never in a URL or on disk). Another app that registered the same
  scheme cannot use an intercepted code without it.
- `completeNativeSocialSignIn(callbackUrl:codeVerifier:env:)` calls the
  gateway only for a sign-in code. An `error=…`, a link code
  (`intent=link`) or a callback with no code answer at once, with no call.
  `SocialSignInReturn.parse(url)` reads the callback values on their own.
- Pass the same `env` to begin and complete (`complete…(callbackUrl:start:)`
  does it for you): the start puts it in the query, the exchange sends it as
  `norbix-env`.
- On success the client stores the token, as `login` does; `auth.expiration`
  is the exchange's `expiresAt`.

**Not supported:** native "Sign in with Apple"
(`ASAuthorizationAppleIDProvider`) and the Google Sign-In SDK produce an
**id token**, and the gateway has no id-token exchange. Apps use the browser
flow above, also for Apple.

### Web (a page in a browser)

A button can be a plain link to `auth.socialSignIn[].startUrl` (or
`socialSignInUrl`) with `&returnUrl=<https page>`. `returnUrl` must be absolute
https (http only on localhost) and its origin in the project's allowed origins
(or the project's hosted Admin Portal). Without it the mode's Callback URL is
used. The return page still needs one exchange call:

```swift
let pkce = PkcePair.create() // optional on the web, recommended
let start = client.membership.socialSignInUrl(
    "google", returnUrl: "https://app.example.com/oauth/callback", codeChallenge: pkce.codeChallenge
)
// The return page gets ?code=…&provider=google (or ?error=…). Trade the code within 2 minutes:
let token = try await client.membership.exchangeSocialSignInCode(
    ["provider": "google", "code": code, "codeVerifier": pkce.codeVerifier]
) as? [String: Any]
// token?["bearerToken"]: the project JWT (no refresh token; renewed through onSessionToken)
```

### Link another provider to the signed-in user (yourself only)

```swift
let linkPkce = PkcePair.create()
let link = try await client.membership.startLinkIdentity([
    "userId": "usr_…", "provider": "github", "mode": "ios",
    "codeChallenge": linkPkce.codeChallenge,
]) as? [String: Any]
// open link?["authorizeUrl"] in the auth session; it comes back with ?intent=link&code=…
// completeNativeSocialSignIn answers .linkCode(provider:code:) for it (no call); then:
_ = try await client.membership.linkIdentity(["userId": "usr_…", "code": linkCode, "codeVerifier": linkPkce.codeVerifier])
```

### Notes

- **The host.** The start runs on the project's own API host, the host the
  SDK's calls use (`https://pr-<32 hex>.api.<domain>`), and `socialSignInUrl`
  / `beginNativeSocialSignIn` build the link there.
  `auth.socialSignIn[].startUrl` is the same absolute start. The shared host
  (`https://api.norbix.ai`) does not redirect it: it is one region and refuses
  a project processed in another region with `400 CM-ERRORS-PROJECTS-040`
  before the start runs. Before this fix the SDK built the link on the shared
  host, so a project outside that region could not sign in with a provider.
- `socialSignInUrl(_:mode:returnUrl:codeChallenge:env:)` puts the project id
  and a non-PROD env in the query, because a navigation sends no headers. The
  start and the provider callback have no call method.
- The redirect URI to register (`callbackUrl`) is not your `returnUrl` or your
  app's Callback URL, which is where your app gets the code.
- `exchangeSocialSignInCode` sends no credentials, even when the client has a
  key or a JWT: the gateway refuses an old token on any route, and the
  exchange is how a user signs in again.
- `linkIdentity` takes `userId` and `code` (the link code).
- PKCE (S256): `PkcePair.create()` gives `codeVerifier` and `codeChallenge`
  (32 random bytes, base64url; CryptoKit SHA-256). A code started with a
  challenge needs its verifier; a verifier for a code started without one is
  refused too.

### Errors

On the app page or scheme URL (`error=…`, `.failed(error:)`): `access_denied`
(or another provider error), `email_in_use`, `invite_only`, `user_blocked`,
`state_mismatch` (the callback came back in another browser, or the cookie
was lost), `return_url_not_allowed`, `provider_not_available`,
`integration_not_configured`, `provider_error`, `account_not_ready`,
`no_users_database`, `sign_in_refused`, `no_code`.

As JSON at the start (the auth session shows it as a page): `CM-ERRORS-MEMBERSHIP-050`
(mode not found), `-052` (`returnUrl` refused and the mode has no failure
page), a PKCE challenge that is not valid (400).

From the exchange and link calls (`NorbixError`): `CM-ERRORS-MEMBERSHIP-051`
(code used, expired or unknown), `-055` (409, the provider account belongs to
another user), `-056` (403, not yourself), `-058` (PKCE: `context.Reason`
`verifier_missing`, `verifier_wrong` or `challenge_missing`; the code is used
up — start again), `-059` (the challenge is not a 43-character S256).

## E-mail verification for password sign-up

When the project has e-mail verification on, a new e-mail + password user gets
a link to the project's verification callback; Norbix adds `#token=…` to it.
Both calls are public: no token is needed, one is sent when the client has it.

```swift
// The callback page reads the token from the URL fragment:
let verified = try await client.membership.verifyEmailAddress(token: token)
// verified.authId, verified.verifiedAtUtc

// While the project blocks sign-in until the address is verified, a password
// sign-in is refused with HTTP 401 CM-ERRORS-MEMBERSHIP-USERS-052:
do {
    _ = try await client.login(.init(userName: email, password: password))
} catch let error as NorbixError where error.isEmailNotVerified {
    // "Check your inbox" — and offer a new link (always answers OK):
    try await client.membership.resendEmailAddressVerification(email: email)
}
```

- `NorbixError.emailNotVerifiedErrorCode` is `CM-ERRORS-MEMBERSHIP-USERS-052`;
  `error.isEmailNotVerified` (or `NorbixError.isEmailNotVerifiedError(error)`
  for any `Error`) checks the code and every entry of `errors`.
- `verifyEmailAddress` refusals: `CM-ERRORS-MEMBERSHIP-USERS-051` (the link is
  invalid, expired, used or replaced by a newer one), `-049` (the link is for
  another environment).
- Both take an optional `databaseIntegrationId` for a project database that is
  not the environment's default.

## Credential version (gateway 2.3.9)

Every login carries a `credentialVersion`. It changes only when the password
is changed or reset, never on sign-in or a profile edit:

- `client.login(...)` answers it as `AuthResponse.credentialVersion` (read from
  `meta.credentialVersion` on the sign-in answer; `nil` from an older gateway).
- `changePassword` and `confirmPasswordReset` answer `{ authId, credentialVersion }`.
- A user read (`getUser`, `getUsers`, `getCurrentUser`) carries `credentialVersion`.

A session signed in before the password changed is refused with HTTP 401 and
the code `CM-ERRORS-MEMBERSHIP-USERS-050` ("credentials changed, sign in
again"). The SDK surfaces it as a `NorbixError` like every other gateway code —
check `error.errorCode` and sign in again:

```swift
do {
    _ = try await client.membership.getCurrentUser()
} catch let error as NorbixError where error.errorCode == "CM-ERRORS-MEMBERSHIP-USERS-050" {
    let auth = try await client.login(.init(userName: "alice@team.io", password: newPassword))
    print("signed in again, version", auth.credentialVersion ?? "-")
}
```
