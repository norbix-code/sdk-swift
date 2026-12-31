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
| `beginNativeSocialSignIn` | — | builds the start with the app's `returnUrl` and a PKCE challenge; answers `url` + `codeVerifier` (not a call) | — |
| `completeNativeSocialSignIn` | `POST` | reads the callback URL; for a sign-in code calls `/{version}/membership/auth/social/{Provider}/exchange` | `unauthenticated` |
| `signInWithSocialProvider` | — | iOS / macOS / visionOS: begin → `ASWebAuthenticationSession` → complete | — |
| `signInWithIdToken` | `POST` | `/{version}/membership/auth/social/{Provider}/id-token` | `unauthenticated` |
| `signInWithApple` | `POST` | iOS / macOS / visionOS: Apple sheet → `/{version}/membership/auth/social/apple/id-token` | `unauthenticated` |
| `mergeSocialSignIn` | `POST` | `/{version}/membership/auth/social/{Provider}/merge` — the merge step after `merge_required` | `unauthenticated` |
| `verifyEmailAddress(token:)` | `POST` | `/{version}/membership/userauth/email-verification/confirm` | `optional` |
| `resendEmailAddressVerification(email:)` | `POST` | `/{version}/membership/userauth/email-verification/resend` | `optional` |

## Sign-up and marketing

`saveEmailUser`, `saveUserNameUser` and `savePhoneUser` take `marketingOptIn`:
`true` when the person agreed to news and offers (the sign-up form's checkbox).
Leave it out and the person starts with marketing off. Transactional e-mails
always go. A person who is already a contact keeps their own choice.

```swift
_ = try await api.membership.saveEmailUser(
    ["email": "ada@example.com", "password": "secret1"],
    marketingOptIn: true
)
```

The same key can go in the request dictionary; the parameter wins when both are given.

## Social sign-in and link identity

Project users can sign in with Google, Apple, Microsoft, GitHub, Facebook, X or
Okta. The project's enabled providers are in the public config
(`publicProjects.getPublicProjectConfig` → `auth.socialSignIn`: `provider`,
`displayName`, `startPath`, `startUrl`, `callbackUrl`).

There are two ways:

- **Native (best on a phone).** The app signs in with the provider's own
  sheet or SDK and gets an **ID token**. It sends the token to Norbix with one
  call, `signInWithIdToken`. No browser. Sign in with Apple is built in
  (`signInWithApple`).
- **Browser.** The app opens the start in the system browser auth session.
  The user signs in at the provider and comes back to the app's `returnUrl`
  with a one-time code; the app trades the code with one call. Works for every
  provider, also GitHub and X (they have no ID token).

> All of this was checked by unit tests and by compiling for iOS, macOS,
> tvOS, watchOS and visionOS. It has **not** been run on a device or a
> simulator yet.

### Native sign-in (iOS, macOS, visionOS)

#### Sign in with Apple (built in)

```swift
import NorbixApi

@MainActor
func signInWithApple() async {
    do {
        let auth = try await client.membership.signInWithApple(presentationAnchor: view.window!)
        // the client now uses auth.bearerToken
        print(auth.userId ?? "", auth.expiration as Any)
    } catch let error as ASAuthorizationError where error.code == .canceled {
        // the user closed the Apple sheet
    } catch {
        // NorbixError: CM-ERRORS-MEMBERSHIP-063 (token refused), -049, -054, …
    }
}
```

What it does: it makes a one-time nonce (`NorbixNonce.make()`), asks Apple
for the name and e-mail with `request.nonce` = the nonce's SHA-256 hex, then
sends Apple's identity token, the raw nonce and the name to
`signInWithIdToken(provider: "apple", …)`. Apple gives the name only on the
first sign-in, so it is sent then.

Set up, once:

1. In Xcode, add the **Sign in with Apple** capability to your app target.
2. Your app's **bundle id** must be the Apple integration's **App Bundle
   Identifier** (Cloud → Membership → Apple). Norbix accepts a token only
   when its audience is that bundle id (or the Services ID).

#### Google Sign-In for iOS → ID token

Use Google's own SDK (`GoogleSignIn`), then hand the ID token to Norbix. The
token's audience is your **iOS client id**: add it to the Google integration's
native client ids in Cloud.

```swift
let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: self)
guard let idToken = result.user.idToken?.tokenString else { return }
let auth = try await client.membership.signInWithIdToken(provider: "google", idToken: idToken)
```

If you give Google a nonce, pass the same raw value as `rawNonce:`.

#### Facebook Limited Login → ID token

Use the Facebook SDK with Limited Login. It gives a JWT
(`AuthenticationToken.current?.tokenString`). Give the SDK the raw nonce and
pass the same value to Norbix.

```swift
let nonce = NorbixNonce.make()
// LoginConfiguration(permissions: ["email"], tracking: .limited, nonce: nonce.raw)
// … after the login:
let token = AuthenticationToken.current?.tokenString ?? ""
let auth = try await client.membership.signInWithIdToken(provider: "facebook", idToken: token, rawNonce: nonce.raw)
```

#### `signInWithIdToken` in short

`signInWithIdToken(provider:idToken:accessToken:rawNonce:givenName:familyName:env:)`
→ `POST /{version}/membership/auth/social/{provider}/id-token`, no
credentials. Providers: `google`, `apple`, `microsoft`, `okta`, `facebook`.
`accessToken` is for Facebook on Android only. Empty values are not sent.
The answer is the same as the code exchange (`bearerToken`, `userId`,
`displayName`, `expiresAt`, `meta.credentialVersion`); the SDK returns it as
`AuthResponse` and the client uses the new token, as after `login`. A token
with a nonce works once.

`NorbixNonce.make()` → `(raw, sha256Hex)`: 32 random bytes as base64url, and
the lower-case hex SHA-256 of it. Give `sha256Hex` to Apple, give `raw` to
Norbix.

### Browser sign-in with `returnUrl`

`returnUrl` says where the user lands. For an app it is your app link, for
example `com.example.app://auth/callback` (or a universal link). The project
must save it in **Cloud → Membership → app return addresses** (exact match),
or the gateway refuses it. Register your scheme in the app's `Info.plist`
(`CFBundleURLTypes`).

Open the start in the **system browser auth session**
(`ASWebAuthenticationSession`), never in a `WKWebView`: Google refuses
embedded web views, and the start's cookie must stay in one browser.

**One call (iOS, macOS, visionOS)** — the session's `callbackURLScheme` is
taken from `returnUrl` (`com.example.app`):

```swift
import AuthenticationServices
import NorbixApi

final class SignInController: UIViewController, ASWebAuthenticationPresentationContextProviding {
    let client: NorbixApiClient = …

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        view.window!
    }

    @MainActor
    func signInWithGitHub() async {
        do {
            let result = try await client.membership.signInWithSocialProvider(
                "github",
                returnUrl: "com.example.app://auth/callback", // saved in app return addresses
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
            // NorbixError: NORBIX_SOCIAL_RETURN_URL, or the exchange was refused (-051, -058, …)
        }
    }
}
```

A universal link (https) cannot end the session. Use the pair below and pass
the URL your app's link handler receives to `completeNativeSocialSignIn`.

**The same with your own session code** (the pair has no platform
dependency):

```swift
// begin: the start URL (project host, returnUrl, PKCE challenge) and the verifier.
let start = try client.membership.beginNativeSocialSignIn(
    "google", returnUrl: "com.example.app://auth/callback"
) // env: "TEST" optional

let session = ASWebAuthenticationSession(url: start.url, callbackURLScheme: "com.example.app") { callbackUrl, error in
    guard let callbackUrl else { return } // error: ASWebAuthenticationSessionError.canceledLogin, …
    Task {
        let result = try await client.membership.completeNativeSocialSignIn(callbackUrl: callbackUrl, start: start)
        // .signedIn(provider:auth:) · .linkCode(provider:code:) · .failed(error:provider:)
    }
}
session.presentationContextProvider = self      // required
session.start()                                 // keep a strong reference to `session` until it ends
```

- **PKCE is built in.** `beginNativeSocialSignIn` makes the verifier and
  sends only the challenge; keep `start.codeVerifier` in memory (never in a
  URL or on disk).
- `completeNativeSocialSignIn` calls the gateway only for a sign-in code. An
  `error=…`, a link code (`intent=link`) or a callback with no code answer at
  once, with no call. `SocialSignInReturn.parse(url)` reads the values alone.
- Pass the same `env` to begin and complete (`complete…(callbackUrl:start:)`
  does it for you).

**Register the redirect address at the provider** (browser way only). It is
not your `returnUrl`. When the environment has an Admin Portal address, it is
`https://<your portal>/auth/social/<provider>/callback`; else the project host
`https://pr-<32 hex>.api.<domain>/v3/membership/auth/social/<provider>/callback/<projectId>/<ENV>`.
Copy it from Cloud, from `auth.socialSignIn[].callbackUrl`, or from the
integration's `callbackUrl` (`hub.membership.getMembershipIntegration`).

### Web (a page in a browser)

A button can be a plain link to `auth.socialSignIn[].startUrl` (or
`socialSignInUrl`) with `&returnUrl=<https page>`. `returnUrl` must be absolute
https (http only on localhost) and its origin in the project's allowed
origins. Without it the user lands on the environment's Admin Portal
`/oauth/callback`; with no portal either, the start answers
`CM-ERRORS-MEMBERSHIP-052`. The return page still needs one exchange call:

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

### The merge step (`merge_required`)

A person signs up with e-mail + password in a project that does not verify
e-mails, then presses "Continue with Google" with the same e-mail. Joining on
the provider's word alone would hand the account to whoever pre-registered
with that address, so a trusted provider (Google, Apple, Facebook, GitHub)
answers **`merge_required`** with a short-lived ticket instead of the old dead
end (`email_in_use`). The app asks for the existing account's password once
and calls `mergeSocialSignIn`: the gateway checks the password, marks the
e-mail verified, links the provider and signs the person in. The ticket lives
5 minutes and allows 5 password tries (each also counts toward the account's
own lockout).

**Native (`signInWithIdToken` / `signInWithApple`)** — the answer is a 409
`CM-ERRORS-MEMBERSHIP-068`; `error.socialMergeRequired` reads it
(`provider`, `ticket`, `email` masked, `message`, `nextStep`):

```swift
do {
    try await client.membership.signInWithApple(presentationAnchor: view.window!)
} catch let error as NorbixError {
    if let merge = error.socialMergeRequired {
        // Ask for the password of merge.email (o***@example.com), then — no codeVerifier after a native sign-in:
        let auth = try await client.membership.mergeSocialSignIn(merge.provider, ticket: merge.ticket, password: typedPassword)
        // the client now uses auth.bearerToken; the e-mail is verified and Apple is linked
    }
}
```

**Browser (`signInWithSocialProvider`, `completeNativeSocialSignIn`)** — the
return page carries `?error=merge_required&provider=…&ticket=…&email=…` and
the result is `.mergeRequired(provider:ticket:email:codeVerifier:)`. It hands
the start's PKCE verifier back: pass it on, the gateway needs it.

```swift
switch try await client.membership.signInWithSocialProvider("google", returnUrl: returnUrl, presentationContextProvider: self) {
case .signedIn(_, let auth):
    break // the client now uses auth.bearerToken
case .mergeRequired(let provider, let ticket, let email, let codeVerifier):
    // Ask for the password of `email`, then:
    let auth = try await client.membership.mergeSocialSignIn(provider, ticket: ticket, password: typedPassword, codeVerifier: codeVerifier)
case .linkCode, .failed:
    break
}
```

`SocialSignInReturn.parse(url)` reads `ticket` and `email` too
(`isMergeRequired`). A wrong password throws `CM-ERRORS-MEMBERSHIP-069` (401):
`error.socialMergeAttemptsLeft` says how many tries remain; at `0` the ticket
is spent and the sign-in starts over. `-070` (400, `ticket_invalid`: unknown,
spent, expired, another provider, or a wrong / missing verifier) → start the
sign-in again. An older gateway does not know the route (404) and keeps
answering `email_in_use`. `mode` is not sent (the Swift SDK has no session
mode).

### Link another provider to the signed-in user (yourself only)

```swift
let linkPkce = PkcePair.create()
let link = try await client.membership.startLinkIdentity([
    "userId": "usr_…", "provider": "github", "returnUrl": "com.example.app://auth/callback",
    "codeChallenge": linkPkce.codeChallenge,
]) as? [String: Any]
// open link?["authorizeUrl"] in the auth session; it comes back with ?intent=link&code=…
// completeNativeSocialSignIn answers .linkCode(provider:code:) for it (no call); then:
_ = try await client.membership.linkIdentity(["userId": "usr_…", "code": linkCode, "codeVerifier": linkPkce.codeVerifier])
```

### Notes

- **The host.** The start runs on the project's own API host, the host the
  SDK's calls use (`https://pr-<32 hex>.api.<domain>`), and `socialSignInUrl`
  / `beginNativeSocialSignIn` build the link there. The shared host
  (`https://api.norbix.ai`) is one region and refuses a project processed in
  another region with `400 CM-ERRORS-PROJECTS-040`.
- `socialSignInUrl(_:returnUrl:codeChallenge:env:)` puts the project id and a
  non-PROD env in the query, because a navigation sends no headers. OAuth
  modes are gone: there is no `mode` parameter any more.
- New users get the project's registration roles and the provider's name as
  a tag (`google`, `apple`, …).
- `exchangeSocialSignInCode` and `signInWithIdToken` send no credentials, even
  when the client has a key or a JWT.
- PKCE (S256): `PkcePair.create()` gives `codeVerifier` and `codeChallenge`.
  A code started with a challenge needs its verifier.

### Errors

On the app page or scheme URL (`error=…`, `.failed(error:)`): `access_denied`
(or another provider error), `merge_required` (with `ticket` and `email` —
answered as `.mergeRequired`, see "The merge step"), `email_in_use`, `invite_only`, `user_blocked`,
`state_mismatch` (the callback came back in another browser, or the cookie
was lost), `return_url_not_allowed`, `provider_not_available`,
`integration_not_configured`, `provider_error`, `account_not_ready`,
`no_users_database`, `sign_in_refused`, `no_code`.

As JSON at the start (the auth session shows it as a page): `-052`
(`returnUrl` refused, or none and no Admin Portal), a PKCE challenge that is
not valid (400).

From `signInWithIdToken` / `signInWithApple` (`NorbixError`):
`CM-ERRORS-MEMBERSHIP-063` (the token was refused; `meta.Reason` says why —
bad signature, wrong audience, expired, nonce, used before; also GitHub / X),
`-049` (provider not offered), `-054` (sign-in refused: `email_in_use`,
`invite_only`, …), `-068` (409, the merge step: `error.socialMergeRequired`).
In the SDK: `NORBIX_APPLE_NO_TOKEN` (Apple gave no identity token).

From `mergeSocialSignIn` (`NorbixError`, every one with `context.Reason` and
`context.NextStep`): `CM-ERRORS-MEMBERSHIP-069` (401, `wrong_password`,
`context.AttemptsLeft` → `error.socialMergeAttemptsLeft`), `-070` (400,
`ticket_invalid`), `-054` (`account_locked` or `user_blocked`).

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
