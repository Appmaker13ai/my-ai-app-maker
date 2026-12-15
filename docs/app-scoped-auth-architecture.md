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

### Option A: Tenant-aware authentication broker

A trusted server-side service accepts an app identifier plus the user's email/password, delegates password handling to a mature identity system, and issues a session scoped to that app. It must support duplicate email addresses across app namespaces and send signup/recovery email to the real address. Authorization must be verified server-side and enforced by database policies.

This is the preferred direction to investigate for scale, but it is not yet approved as technically complete. The identity provider's tenant semantics, password recovery, email delivery, session format, token audience/claims, and Supabase RLS integration must be demonstrated before implementation.

### Option B: Separate Auth project per generated app

This naturally separates identity namespaces, but introduces project provisioning, project limits, operational overhead, migrations, and potentially significant recurring costs. It is not the default recommendation without a cost/scale review.

### Option C: One shared generated-user Auth pool

This is close to the current implementation and cannot meet the requirement that the same email have different passwords in different apps. Do not present it as satisfying app-independent credentials.

## Email delivery without an APPORA-owned domain

A custom domain is not required to design the system, but production email delivery and account recovery need a reliable sender/provider with verified sender identity and appropriate deliverability. The existing Supabase default sender may have rate/production limitations. Before enabling app-scoped recovery, validate an email provider and its sender-verification requirements. Never silently fall back to sending recovery codes to an internal synthetic address.

## Required acceptance tests before release

1. The same email can register in App A and App B with different passwords.
2. App A credentials fail in App B.
3. Resetting App A's password leaves App B and APPORA builder credentials unchanged.
4. Signup and recovery messages reach the real email address and are one-time, expiring, and rate-limited.
5. App A tokens cannot read or write App B data, including when requests are manually altered.
6. Database policies enforce app membership and user ownership; client-side filters are not the only control.
7. Existing generated-app users and records are preserved or migrated through a reviewed, reversible plan.
8. No admin interface exposes passwords or password-equivalent secrets.
9. APPORA builder login and its existing forgot-password flow continue to work.

## Implementation sequence

1. Complete a provider/tenant/session proof of concept without touching production data.
2. Demonstrate duplicate-email accounts, recovery email delivery, and token isolation in a disposable test environment.
3. Design app membership tables/claims and RLS policies; test cross-app denial.
4. Add per-app login branding configuration separately from authentication authorization.
5. Plan a backward-compatible migration for existing generated-app users and records.
6. Add automated tests and a rollout/rollback plan.
7. Open a reviewable pull request. Merge and deploy only after explicit user approval.

## Current scope of this branch

This branch records the requirements, current limitations, security constraints, and validation plan only. No production Supabase settings, schema, user accounts, generated apps, or customer records have been changed.
