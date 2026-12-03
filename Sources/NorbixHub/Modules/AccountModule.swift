import Foundation
import NorbixCore

public final class AccountModule: Sendable {
    let transport: Transport

    init(transport: Transport) {
        self.transport = transport
    }

    public func getAccountProfile(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/profile",
            method: "GET",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func updateAccountProfile(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/profile",
            method: "PUT",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// The signed-in team member's (or owner's) own record — not the organisation's
    /// profile (`getAccountProfile`). The answer carries `item`; `item.generalInfo.phone`
    /// is the number "Account users" SMS campaigns send to.
    public func getMyAccountUserProfile(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/me",
            method: "GET",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// Saves or clears the signed-in team member's own phone number: pass `["phone": "+37060000000"]`
    /// (E.164 — `+`, the country code, then digits); an empty or missing `phone` clears it. There is
    /// no user id: the user is always the caller. Members without a phone are skipped by
    /// "Account users" SMS campaigns.
    public func updateMyAccountUserPhone(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/me/phone",
            method: "PUT",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// The signed-in team member's own email choices. The answer carries `item` with
    /// `gettingStartedTips` and `newsAndOffers` (booleans) and `alwaysSent` (the kinds of email
    /// that are always sent and cannot be switched off). There is no user id: the user is always
    /// the caller.
    public func getMyEmailPreferences(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/me/email-preferences",
            method: "GET",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// Saves the signed-in team member's own email choices: pass `gettingStartedTips` and / or
    /// `newsAndOffers` (booleans), e.g. `["newsAndOffers": false]`. A field left out keeps its
    /// value. The answer is the same as `getMyEmailPreferences`.
    public func updateMyEmailPreferences(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/me/email-preferences",
            method: "PUT",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func resendAccountVerificationToken(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/verify/resend",
            method: "GET",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func getAccountStatus(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/status",
            method: "GET",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// Opens a Stripe checkout for a subscription. A Managed Service checkout needs both
    /// `bundle` (`Starter`, `Growth` or `Scale`) and `billingPeriod` (`Monthly` or `Annual`).
    /// An optional `discountCode` is checked first; a refused code fails the call with
    /// `CM-ERRORS-ACCOUNT-027` and no checkout is made. Optional `region`, `withoutTrial` (buy
    /// now, no trial) and `trialInvite` (the waiting-list invitation token) steer the trial; a
    /// trial checkout in a full region fails with `CM-ERRORS-ACCOUNT-040`, a bad invitation with
    /// `CM-ERRORS-ACCOUNT-042`.
    public func createStripeCheckoutSession(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/stripe/create-checkout-session",
            method: "POST",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func getStripeBillingPortalUrl(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/stripe/get-portal-url",
            method: "POST",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// The account's costs for the current month. The answer carries `item` with `period`,
    /// `plan` (`bundle`, `billingPeriod`, `isTrial`, `renewsOn`, `enabledProjects`, `projectCap`,
    /// `includedRegions`, `regions`), `extraUsage` (left out when there is none), `clusters` (each
    /// database cluster with its `databases`), `addOns` and `otherRegions` (each other region with
    /// its `projectCount` and `clusters`).
    public func getAccountCurrentMonthCosts(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/costs/current-month",
            method: "GET",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// Lists the three Managed Service bundles (`Starter`, `Growth`, `Scale`). The answer carries
    /// `bundles`, each with `bundle`, `projectCap` (how many enabled projects the bundle allows)
    /// and the `monthly` and `annual` prices: `amount` in minor units (cents) and a lower-case
    /// `currency`.
    public func getManagedServiceBundles(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/stripe/bundles",
            method: "GET",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// Moves the account to another bundle or billing period: pass
    /// `["bundle": "Growth", "billingPeriod": "Annual"]`. Refused with `CM-ERRORS-ACCOUNT-023`
    /// when the account has more enabled projects than the new bundle allows.
    public func changeManagedServiceBundle(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/stripe/change-bundle",
            method: "POST",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// Checks a bundle discount code without changing anything: pass `["code": "LAUNCH30"]`, and
    /// optionally `bundle` and `billingPeriod` for the plan about to be bought (left out, the
    /// current plan is used). The answer carries `discount` with `code`, `percentOff` or
    /// `amountOff` (minor units, with `currency`), `months` (null = forever) and `endsAt`.
    /// A refused code fails with `CM-ERRORS-ACCOUNT-027`; the reason (`not_found`, `expired`,
    /// `already_used`, ...) is in `NorbixError.errors.first?.context["reason"]`.
    public func checkBundleDiscount(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/stripe/discount/check",
            method: "POST",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// Puts a discount code on the account's running Managed Service subscription: pass
    /// `["code": "LAUNCH30"]`. The discount shows on `getAccountStatus` (`discount`) a moment
    /// later, through the Stripe webhook. Refused with `CM-ERRORS-ACCOUNT-027` (reason in the
    /// error context, `reason`) or `CM-ERRORS-PROJECTS-039` when there is no subscription.
    public func applyBundleDiscount(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/stripe/discount",
            method: "POST",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// Asks whether a free Managed Service trial can start in a region now, before opening a
    /// checkout: pass `["region": "nb-eu-germany"]` (sent in the query string). The answer carries
    /// `limitsOn` (false = this installation has no trial limits, start the trial as before),
    /// `region`, `trialsOpen` (false = the region's trials are full: offer buy now without a
    /// trial, a checkout with `withoutTrial` true, or the waiting list when `waitlistOpen` is
    /// true), `onWaitlist` (the owner email is already on the list) and `refusal` (why this
    /// account's trial was refused after checkout, `CardAlreadyHadTrial`, or empty). A trial
    /// checkout in a full region fails with `CM-ERRORS-ACCOUNT-040`; an invitation token from the
    /// waiting list goes in the checkout's `trialInvite` to start the trial once even when full.
    public func getTrialAvailability(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/trial-availability",
            method: "GET",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// Puts the account owner's email on the trial waiting list for a region: pass `region`,
    /// `consent` (must be true) and `consentVersion` (the consent text shown). When a slot frees,
    /// Norbix emails an invitation link valid a few days. The answer carries `status` (`added`,
    /// `alreadyListed` or `alreadyCustomer`: an email that already had a trial or pays is never
    /// added) and `message`, which can be shown as is. Fails with `CM-ERRORS-ACCOUNT-044` (list
    /// switched off), `CM-ERRORS-ACCOUNT-043` (unknown region) or a validation error when
    /// `consent` is not true.
    public func joinTrialWaitlist(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/trial-waitlist",
            method: "POST",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// Lists the account's Norbix-managed Atlas clusters. The answer carries `clusters` (each with
    /// `id`, `displayName`, `tierCode` `FLEX` … `M40`, `nextTierCode` (the next upgrade step,
    /// empty when there is none), `topTierCode` (the plan's highest tier), `status`, its
    /// `databases`, `usage` and `nearLimits`), `canCreateNew` and, when that is false, `cannotCreateReason`
    /// (`TrialOneCluster` or `ClusterLimitReached`).
    public func getFlexClusters(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/flex-clusters",
            method: "GET",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// Queues the upgrade of a cluster by one step on the ladder FLEX → M10 → M20 → M30 → M40,
    /// within the plan (trial: FLEX only, Starter: up to M20, Growth: up to M30, Scale: up to
    /// M40): pass `["flexClusterId": id, "tierCode": nextTierCode]` with the cluster's
    /// `nextTierCode` from `getFlexClusters`. The id goes in the path, `tierCode` in the body.
    public func upgradeFlexCluster(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/flex-clusters/{flexClusterId}/upgrade",
            method: "POST",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// Anonymous (`.unauthenticated`): accepts a team invitation with the invitation token in
    /// `request` — the invited person has no session yet. No token, no `accountId` needed.
    public func createTeamMemberFromInvitation(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/team/member",
            method: "POST",
            request: request,
            scope: .unauthenticated,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// Anonymous (`.unauthenticated`): the gateway route has no `[Authenticate]` and reads the
    /// account id and the code from the request (`accountId` + `token` from the verification
    /// email link), not from a session. Pass them in `request`; they go in the query. The
    /// client needs no token and no `accountId`.
    public func verifyAccount(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/verify",
            method: "GET",
            request: request,
            scope: .unauthenticated,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func deleteNotificationsGroup(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/notifications/settings/group",
            method: "DELETE",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func deleteNotificationsTag(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/notifications/settings/tag",
            method: "DELETE",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func removeTagFromNotificationsGroup(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/notifications/settings/group/tag",
            method: "DELETE",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func saveNotificationsGroup(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/notifications/settings/group",
            method: "POST",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func saveNotificationsTag(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/notifications/settings/tag",
            method: "POST",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func createProject(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects",
            method: "POST",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func deleteProject(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}",
            method: "DELETE",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func getProject(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}",
            method: "GET",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func getProjects(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects",
            method: "GET",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// Anonymous (`.unauthenticated`): the gateway route has no `[Authenticate]`. No token, no
    /// `accountId` needed.
    public func getAccountRegions(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/regions",
            method: "GET",
            request: request,
            scope: .unauthenticated,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func getProjectTokens(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/tokens",
            method: "GET",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func updateProjectAccentColor(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/settings/accent-color",
            method: "PATCH",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func updateProjectIcon(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/settings/icon",
            method: "PATCH",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func updateProjectLogo(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/settings/logo",
            method: "PATCH",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func updateProjectMainColor(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/settings/main-color",
            method: "PATCH",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func updateProjectAllowedOrigins(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/settings/origins",
            method: "PATCH",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func updateProjectDefaultLanguage(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/settings/default-language",
            method: "PATCH",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func updateProjectDescription(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/settings/description",
            method: "PATCH",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func disableProject(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/disable",
            method: "PATCH",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func enableProject(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/enable",
            method: "PATCH",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func updateProjectLanguages(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/settings/languages",
            method: "PATCH",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func updateProjectUrl(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/settings/url",
            method: "PATCH",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func updateProjectName(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/settings/name",
            method: "PATCH",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func updateProjectRegions(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/settings/regions",
            method: "PATCH",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// Anonymous (`.unauthenticated`): sign-up — there is no session yet. No token, no
    /// `accountId` needed.
    public func createAccount(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account",
            method: "POST",
            request: request,
            scope: .unauthenticated,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func getAccountCollaborators(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/collaborators",
            method: "GET",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func sendInviteToTeamMember(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/team/member/invite",
            method: "POST",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// One team member of the account: profile, phone, roles, projects and push devices
    /// (`TeamMemberDetailsDto` in `item`). Path: `memberId`. To change the member (now with
    /// `phone`) use the team member update call with a request dictionary.
    public func getTeamMember(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/team/member/{memberId}",
            method: "GET",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func getProjectAiSettings(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/ai/settings",
            method: "GET",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func updateProjectAiSettings(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/ai/settings",
            method: "PUT",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func createProjectAiAssistant(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/ai/assistants",
            method: "POST",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func updateProjectAiAssistant(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/ai/assistants/{assistantId}",
            method: "PUT",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func deleteProjectAiAssistant(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/ai/assistants/{assistantId}",
            method: "DELETE",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    public func getProjectAiUsage(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/ai/usage",
            method: "GET",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// `PATCH /{version}/account/projects/{projectId}/settings/admin-url`
    ///
    /// Set or clear the project's admin portal URL: `["projectId": id, "url": "https://admin.example.com"]` (`NSNull()` clears it).
    public func updateProjectAdminUrl(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/settings/admin-url",
            method: "PATCH",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// `PATCH /{version}/account/projects/{projectId}/settings/legal`
    ///
    /// Save the project's terms and privacy texts (Markdown): keys `termsMarkdown`, `privacyMarkdown`.
    public func updateProjectLegalDocuments(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/settings/legal",
            method: "PATCH",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// `GET /{version}/account/projects/{projectId}/admin-portal/structure`
    ///
    /// The admin portal's structure for the project.
    public func getAdminPortalStructure(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/admin-portal/structure",
            method: "GET",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// `PUT /{version}/account/projects/{projectId}/settings/admin-portal/service-user`
    ///
    /// Choose the AI service user the admin portal acts as: key `serviceUserId`.
    public func assignAdminPortalServiceUser(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/projects/{projectId}/settings/admin-portal/service-user",
            method: "PUT",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// `POST /{version}/account/ai/service-users`
    ///
    /// Create an AI service user (a scoped key for MCP and AI tools): keys `name`, `scope`. The answer holds the key once — store it.
    public func createAiServiceUser(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/ai/service-users",
            method: "POST",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// `GET /{version}/account/ai/service-users`
    ///
    /// List the account's AI service users and their keys (no secrets).
    public func listAiServiceUsers(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/ai/service-users",
            method: "GET",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// `POST /{version}/account/ai/service-users/{Id}/keys`
    ///
    /// Issue a new key for service user `Id`; optional `revokeKeyId` revokes an old key in the same call.
    public func rotateAiServiceUserKey(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/ai/service-users/{Id}/keys",
            method: "POST",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// `DELETE /{version}/account/ai/service-users/{Id}/keys/{KeyId}`
    ///
    /// Revoke key `KeyId` of service user `Id`.
    public func revokeAiServiceUserKey(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/ai/service-users/{Id}/keys/{KeyId}",
            method: "DELETE",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    /// `DELETE /{version}/account/ai/service-users/{Id}`
    ///
    /// Delete service user `Id` and all its keys.
    public func deleteAiServiceUser(_ request: [String: Any] = [:], timeout: TimeInterval? = nil, bearerToken: String? = nil) async throws -> Any? {
        try await transport.send(
            path: "/{version}/account/ai/service-users/{Id}",
            method: "DELETE",
            request: request,
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        )
    }

    // MARK: - Developer MCP endpoint

    /// `POST /{version}/account/mcp`
    ///
    /// Developer MCP endpoint (Streamable HTTP, MCP revision 2025-11-25): send
    /// one JSON-RPC 2.0 `message` (`initialize`, `tools/list`, `tools/call`, ...).
    /// The `initialize` answer carries the session id in
    /// `McpResponse.sessionId`; pass it as `sessionId` on every later call.
    /// The answer is JSON (`McpResponse.json`) or, for a `tools/call`, an SSE
    /// stream (`McpResponse.text`). `toolsets` filters `tools/list`, e.g.
    /// `ai:campaigns,ai:project-context`. An AI service user key (`nbsu_...`)
    /// as the client's key narrows the tools to that user's scope.
    public func sendMcpMessage(
        _ message: [String: Any],
        sessionId: String? = nil,
        protocolVersion: String? = nil,
        toolsets: String? = nil,
        timeout: TimeInterval? = nil,
        bearerToken: String? = nil
    ) async throws -> McpResponse {
        McpResponse(try await transport.sendRaw(
            path: "/{version}/account/mcp",
            method: "POST",
            body: try JSONSerialization.data(withJSONObject: message),
            query: toolsets.map { ["toolsets": $0] } ?? [:],
            headers: Self.mcpHeaders(sessionId: sessionId, protocolVersion: protocolVersion, lastEventId: nil),
            scope: .project,
            accept: "application/json, text/event-stream",
            timeout: timeout,
            bearerToken: bearerToken
        ))
    }

    /// `GET /{version}/account/mcp`
    ///
    /// Open the server-to-client SSE stream of the session `sessionId`;
    /// `lastEventId` resumes a dropped stream. This SDK has no SSE client: the
    /// call returns only when the server closes the stream, with the raw SSE
    /// text in `McpResponse.text`.
    public func openMcpStream(
        sessionId: String,
        lastEventId: String? = nil,
        timeout: TimeInterval? = nil,
        bearerToken: String? = nil
    ) async throws -> McpResponse {
        McpResponse(try await transport.sendRaw(
            path: "/{version}/account/mcp",
            method: "GET",
            headers: Self.mcpHeaders(sessionId: sessionId, protocolVersion: nil, lastEventId: lastEventId),
            scope: .project,
            accept: "text/event-stream",
            timeout: timeout,
            bearerToken: bearerToken
        ))
    }

    /// `DELETE /{version}/account/mcp`
    ///
    /// End the MCP session `sessionId`.
    public func endMcpSession(
        sessionId: String,
        timeout: TimeInterval? = nil,
        bearerToken: String? = nil
    ) async throws -> McpResponse {
        McpResponse(try await transport.sendRaw(
            path: "/{version}/account/mcp",
            method: "DELETE",
            headers: Self.mcpHeaders(sessionId: sessionId, protocolVersion: nil, lastEventId: nil),
            scope: .project,
            timeout: timeout,
            bearerToken: bearerToken
        ))
    }

    private static func mcpHeaders(sessionId: String?, protocolVersion: String?, lastEventId: String?) -> [String: String] {
        var out: [String: String] = [:]
        if let sessionId { out["Mcp-Session-Id"] = sessionId }
        if let protocolVersion { out["MCP-Protocol-Version"] = protocolVersion }
        if let lastEventId { out["Last-Event-ID"] = lastEventId }
        return out
    }
}
