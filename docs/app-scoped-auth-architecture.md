# APPORA App-Scoped Authentication: Architecture Foundation

## Status

Design foundation only. This document does not enable a new authentication flow, change Supabase, alter existing accounts, or migrate customer data.

## Product requirements

- APPORA builder accounts remain independent from generated-app end-user accounts.
- Each generated app has its own account namespace.
- The same email address may register separately in App A and App B with different passwords.
- Resetting a password in one app must not change credentials in another app or APPORA builder login.
- Generated apps may have app-specific login branding (app name, logo, colors, copy).
- Database authorization must enforce both the authenticated identity and the app namespace. Client-supplied app IDs alone are not authorization.
- Existing users and records must be preserved during any eventual migration.

## Current implementation and limitations

The current generated-app support in `app.py` uses the same Supabase Auth project as APPORA builder accounts. Signup, login, and password reset are ordinary Supabase email/password flows. The browser also stores `appora_app_id` in user metadata, but user metadata is user-editable and must never be trusted for authorization.

The current `appora_app_data` RLS policies check `auth.uid() = user_id`, but do not independently prove that the identity belongs to the requested app. The browser filters by both `app_id` and `user_id`; that is useful client behavior but is not a database security boundary.

A single Supabase Auth project has a globally unique email identity namespace. Therefore, it cannot directly provide two separate email/password identities for the same email in two generated apps.

## Architecture constraints

- Do not store plaintext passwords, implement custom password hashing, or place privileged keys in generated HTML.
- Do not use `raw_user_meta_data` / user metadata for authorization.
- Do not trust a client-provided `app_id` without server/database membership validation.
- Do not allow an App A session/token to authorize App B requests.
- Do not send recovery messages to synthetic/internal email addresses.
- Do not enable a tenant-scoped synthetic-email approach until email delivery, verification, recovery, anti-enumeration, rate limiting, and token isolation are proven end-to-end.
- Do not create one Supabase project per app without an explicit cost and operations decision.
- Do not make schema changes or migrate existing accounts as part of this design-only phase.

## Options to validate

### Option A: Firebase Authentication with Identity Platform multi-tenancy

This is now the leading proof-of-concept candidate, not yet an approved production design.

Official Google documentation says Identity Platform tenants have separate user sets and authentication configurations. Email/password is supported, and the web SDK selects the tenant before signup/sign-in. This is the right underlying identity model to test for the requirement that the same email can hold separate accounts in two apps.

Supabase officially supports Firebase Auth as a third-party authentication provider. Firebase ID tokens include the tenant identifier under the `firebase.tenant` claim; Supabase RLS can inspect verified JWT claims. A proof of concept must confirm that the exact Firebase tenant claim reaches Supabase as expected and that all policies enforce the tenant-to-APPORA-app mapping.

Important integration issue: the existing APPORA data schema uses UUID `user_id` values and current policies use `auth.uid()`. Firebase UIDs are not guaranteed to be UUIDs. Do not simply pass Firebase UIDs into the current UUID column or assume `auth.uid()` is suitable. Test a safe server/database identity mapping (or a reviewed schema design) before changing production code or policies.

Firebase's built-in email templates and password reset flow can use the default Firebase-hosted domain; an APPORA-owned domain is optional for the initial test. A custom sender/domain can be configured later. Email deliverability, default sending limits, account verification, tenant-specific reset links, and real-user delivery still require end-to-end testing.

Identity Platform pricing is usage-based for most sign-in methods. The current public pricing page lists a free tier for the first 50,000 monthly active users for Tier 1 providers such as email/password, with charges above that threshold; phone/SMS and other provider types have separate pricing. Confirm current regional billing and Google Cloud project requirements before enabling anything that may incur cost.

### Option B: Tenant-aware authentication broker

A trusted server-side service accepts an app identifier plus the user's email/password, delegates password handling to a mature identity system, and issues a session scoped to that app. It must support duplicate email addresses across app namespaces and send signup/recovery email to the real address. Authorization must be verified server-side and enforced by database policies.

This remains a fallback direction if the Firebase/Supabase proof of concept fails. Do not build a custom password store or custom password hashing system.

### Option C: Separate Auth project per generated app

This naturally separates identity namespaces, but introduces project provisioning, project limits, operational overhead, migrations, and potentially significant recurring costs. It is not the default recommendation without a cost/scale review.

### Option D: One shared generated-user Auth pool

This is close to the current implementation and cannot meet the requirement that the same email have different passwords in different apps. Do not present it as satisfying app-independent credentials.

## Email delivery without an APPORA-owned domain

A custom APPORA domain is not required for the Firebase proof of concept because Firebase can use its default hosted domain and built-in account emails. A branded sender/domain can be added later. Before production, validate sending limits, spam/deliverability, email verification, tenant-aware password recovery, and any custom SMTP/provider cost. Never silently fall back to sending recovery codes to an internal synthetic address.

## Required proof-of-concept checks

1. Create two disposable Identity Platform tenants representing App A and App B.
2. Register the same test email in both tenants with different passwords.
3. Verify App A credentials fail in App B and vice versa.
4. Trigger password reset in App A and confirm App B credentials remain unchanged; repeat in reverse.
5. Confirm reset and verification emails arrive at the real test mailbox and links resolve to the correct tenant.
6. Pass Firebase ID tokens to a disposable Supabase test project and verify issuer, audience, subject, role, and `firebase.tenant` claim.
7. Verify that an App A token cannot read/write App B rows even when the client manually changes `app_id`.
8. Resolve Firebase UID-to-database identity mapping without weakening RLS or breaking existing UUID-based data.
9. Confirm APPORA builder login and its existing forgot-password flow remain untouched.
10. Review pricing, quotas, and operational limits before any production enablement.

## Implementation sequence

1. Complete the provider/tenant/session proof of concept without touching production data.
2. Demonstrate duplicate-email accounts, recovery email delivery, and token isolation in a disposable environment.
3. Design app membership and Firebase UID mapping, then test restrictive RLS policies.
4. Add per-app login branding configuration separately from authentication authorization.
5. Plan a backward-compatible migration for existing generated-app users and records.
6. Add automated tests and a rollout/rollback plan.
7. Open a reviewable pull request. Merge and deploy only after explicit user approval.

## Current scope of this branch

This branch records the requirements, current limitations, candidate provider, and validation plan only. No production Supabase settings, schema, user accounts, generated apps, or customer records have been changed.
