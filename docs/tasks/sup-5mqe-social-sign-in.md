# sup_5mQE — Swift SDK: social sign-in on iOS and macOS
This file: /Users/djovaisas/Projects/norbix/worktrees/norbix-swift/sup-5mqe-social/docs/tasks/sup-5mqe-social-sign-in.md (branch sup-5mqe-social)
Spec: side-session note `sup-5mQE-social-sign-in-platform-spec.md` (gateway `refactoringV2` at `dc515d1ba`).

## Goal
The Swift SDK builds the social sign-in start on the project's own API host, and gives iOS / macOS apps a native pair (begin → URL + PKCE verifier, complete → token / link code / error) plus an `ASWebAuthenticationSession` helper and docs.
Not in scope: native "Sign in with Apple" / Google id-token sign-in (the gateway has no id-token exchange, spec §4); running the flow on a device or simulator.

## Plan
1. [done] fix(membership): `Transport.navigationUrl` builds the link on the project host (`projectApiBaseUrl(...).project`), not the shared host; `ProjectHostTests` expectations; README + `docs/api/membership.md` no longer say the shared-host start is "redirected once" (wrong: CM-ERRORS-PROJECTS-040 for a project in another region)
2. [done] feat(membership): native pair `beginNativeSocialSignIn(_:mode:env:)` → `NativeSocialSignInStart(url, codeVerifier, provider, env)` and `completeNativeSocialSignIn(callbackUrl:codeVerifier:env:)` → `SocialSignInResult` (`.signedIn` / `.linkCode` / `.failed`); `SocialSignInReturn.parse(_:)`; `socialSignInUrl(env:)`; names match the Kotlin SDK's plan for the same case; unit tests
3. [done] feat(membership): `signInWithSocialProvider` on `ASWebAuthenticationSession`, only `#if canImport(AuthenticationServices) && (os(iOS) || os(macOS) || os(visionOS))` (the package also targets tvOS / watchOS, where `presentationContextProvider` does not exist); completion handler `@Sendable` so Swift 6 never traps on an off-main callback; checked with `xcodebuild build -scheme NorbixApi -destination generic/platform=iOS|tvOS|watchOS|visionOS` (all four compile)
4. [todo] types: `PublicSocialSignInDto.startUrl/callbackUrl`, `MembershipIntegrationDto.callbackUrl` — see decision below
5. [todo] docs(membership): iOS flow (ASWebAuthenticationSession, `mode=ios` with the app-scheme Callback URL, PKCE, the redirect URI per env, Apple Domains and Subdomains, errors), not supported (native id token), "not run on a device"
6. [todo] build + test, ship with `nbx-ship`

## Changes
| file | what changed | plan step # |
|------|--------------|-------------|
| Sources/NorbixCore/Transport.swift | `navigationUrl` on the project host; optional `env` override; comments | 1 |
| Sources/NorbixCore/NorbixConfig.swift · Sources/NorbixApi/NorbixApiClient.swift | comments: the link no longer uses `shared` | 1 |
| Tests/NorbixApiTests/ProjectHostTests.swift | 5 link expectations now the project host | 1 |
| README.md · docs/api/membership.md | host rule corrected | 1 |
| Sources/NorbixApi/Modules/MembershipModule.swift | `socialSignInUrl(env:)` | 2 |
| Sources/NorbixApi/Modules/MembershipModule+NativeSocialSignIn.swift | new: `NativeSocialSignInStart`, `SocialSignInReturn`, `SocialSignInResult`, `beginNativeSocialSignIn`, `completeNativeSocialSignIn` (reads `expiresAt`, which `AuthResponse` names `expiration`) | 2 |
| Tests/NorbixApiTests/NativeSocialSignInTests.swift | new: 11 tests (begin host / mode / challenge / env, parse, complete: sign-in, start overload, error, link, no code, no provider, refusal) | 2 |
| Sources/NorbixApi/Modules/MembershipModule+AuthenticationSession.swift | new: `signInWithSocialProvider` on `ASWebAuthenticationSession` (iOS, macOS, visionOS only) | 3 |

## Findings
- The main checkout `sdks/norbix-swift` is behind `origin/main` (its `Package.swift` still says tools 5.9; `origin/main` says 6.0). Not touched (rule: never touch the main checkout). Open.

## Rejected / moved out

## Needs you
- [ ] Run the iOS flow once on a device or simulator (ASWebAuthenticationSession → app scheme → `completeNativeSocialSignIn`). It was NOT run here; only the macOS unit tests ran.

## Open questions
