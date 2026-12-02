# Sign in with Apple and provider ID tokens, no OAuth modes (Swift SDK)
This file: /Users/djovaisas/Projects/norbix/worktrees/sdks/norbix-swift-social-native/docs/tasks/social-portal-native.md (branch feat/social-native-id-token)

## Goal
The Swift SDK follows the gateway's new social sign-in contract: no OAuth `mode`, the app link goes in `returnUrl`, and phones can sign in natively with a provider ID token (Sign in with Apple built in).
Not in scope: the Hub calls for app return addresses (`PUT /v3/membership/authentication/app-return-urls`) and the Google integration's `nativeClientIds`; a release (the gateway is not released, so the pull request stays open).

Contract: gateway branch feat/social-portal-native, docs/tasks/social-portal-native.md "Wire contract for clients".

## Plan
1. [done] feat(sdk-swift:membership): `socialSignInUrl`, `beginNativeSocialSignIn` and `signInWithSocialProvider` take `returnUrl` instead of `mode`; the auth session's callback scheme comes from `returnUrl`
2. [done] feat(sdk-swift:membership): `signInWithIdToken(provider:idToken:accessToken:rawNonce:givenName:familyName:env:)` → `POST …/social/{provider}/id-token`, answers `AuthResponse` and signs the client in
3. [done] feat(sdk-swift:membership): `signInWithApple(presentationAnchor:env:)` on iOS / macOS / visionOS with `ASAuthorizationAppleIDProvider`; public `NorbixNonce.make()` / `sha256Hex(of:)`
4. [done] test(sdk-swift:membership): URL without mode, id-token route and body, empty fields left out, refusal keeps the token, nonce vector, Apple credential pieces, callback scheme
5. [done] docs(sdk-swift:membership): README and docs/api/membership.md — native first, then the browser way with `returnUrl`

## Changes
| file (absolute, branch feat/social-native-id-token) | what changed | step |
|------|--------------|------|
| /Users/djovaisas/Projects/norbix/worktrees/sdks/norbix-swift-social-native/Sources/NorbixApi/Modules/MembershipModule.swift | `socialSignInUrl` without `mode`; link-start doc | 1 |
| /Users/djovaisas/Projects/norbix/worktrees/sdks/norbix-swift-social-native/Sources/NorbixApi/Modules/MembershipModule+NativeSocialSignIn.swift | begin with `returnUrl`; `signInWithIdToken`; `NorbixNonce`; `SocialCallbackScheme`; shared answer mapping | 1, 2, 3 |
| /Users/djovaisas/Projects/norbix/worktrees/sdks/norbix-swift-social-native/Sources/NorbixApi/Modules/MembershipModule+AuthenticationSession.swift | `signInWithSocialProvider(_:returnUrl:…)` | 1 |
| /Users/djovaisas/Projects/norbix/worktrees/sdks/norbix-swift-social-native/Sources/NorbixApi/Modules/MembershipModule+SignInWithApple.swift | new: `signInWithApple`, `AppleSignInPieces` | 3 |
| /Users/djovaisas/Projects/norbix/worktrees/sdks/norbix-swift-social-native/Tests/NorbixApiTests/NativeSocialSignInTests.swift | id-token, nonce, Apple pieces, scheme tests | 4 |
| /Users/djovaisas/Projects/norbix/worktrees/sdks/norbix-swift-social-native/Tests/NorbixApiTests/MembershipSocialTests.swift | URL tests without mode | 4 |
| /Users/djovaisas/Projects/norbix/worktrees/sdks/norbix-swift-social-native/README.md, docs/api/membership.md | social section rewritten | 5 |

## Findings
- decision(sdk-swift:membership): `signInWithIdToken` answers a typed `AuthResponse` and stores the token (like `completeNativeSocialSignIn`), not the untyped `Any?` of `exchangeSocialSignInCode`; the wire answer is the same — done
- chore(sdk-swift:package): `PkcePair` and `AuthResponse` live in the internal `NorbixCore` target with no re-export, although Package.swift says shared types are re-exported; `NorbixNonce` was put in `NorbixApi` so `import NorbixApi` sees it — open
- chore(sdk-swift:generator): the social code in `MembershipModule.swift` is hand-written; the dev-only `scripts/generate_endpoints.py` would drop it on a regenerate (already noted in sup-5mqe-social-sign-in.md) — open
- decision(sdk-swift:membership): `signInWithSocialProvider` refuses an https `returnUrl` (`NORBIX_SOCIAL_RETURN_URL`): a universal link cannot be a `callbackURLScheme` on iOS 14; use the begin / complete pair — done

## Rejected / moved out
- decision(sdk-swift:hub): `app-return-urls` PUT and `nativeClientIds` on the Hub client — not asked in this round

## Needs you
- [ ] blocked(sdk-swift:membership): Sign in with Apple, Google Sign-In and Facebook Limited Login were not run on a device or simulator — needs you · action: try them in a test app once the gateway branch is deployed

## Open questions
- none
