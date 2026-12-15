# APPORA Generated-App Authentication: Current-State Security Review

## Scope

Read-only review of the current `main` branch files:
- `app.py` generated-app cloud support and injected login gate
- `supabase/migrations/001_user_apps.sql`
- `supabase/migrations/003_generated_app_cloud_data.sql`

This is a code review only. No production code, database, Auth settings, customer accounts, or data were changed.

## Findings

### Finding 1 — Generated apps share the APPORA Supabase Auth user pool

The generated HTML creates a Supabase client using the same project URL and publishable key as the APPORA builder. Its generated-app signup/login calls the same `client.auth.signUp` and `signInWithPassword` endpoints.

**Impact:** Supabase Auth email identities are project-wide, not isolated by the generated app's `appora_app_id` metadata. The same email cannot independently register as a different Auth user for App A and App B in this one shared user pool. The metadata field `appora_app_id` does not create a separate account namespace.

**Required direction:** Prove tenant-scoped identity behavior in a disposable Firebase Identity Platform multi-tenant setup before selecting the production identity architecture. Do not change the live builder Auth configuration as part of the proof of concept.

### Finding 2 — App data RLS checks user identity but not app membership

Migration 003 defines the `appora_app_data` policies using `auth.uid() = user_id`. The generated HTML also filters queries by `app_id`, but that filter is client-side and is not an authorization boundary.

**Impact:** A signed-in user can potentially change the `app_id` filter or submit a direct API request. The current policy does not independently verify that the authenticated identity is authorized for the requested app namespace. In particular, if the same Auth identity has access to multiple generated apps, the database policy does not separate those app namespaces.

**Required direction:** Future policies must derive app access from a trusted server/database mapping tied to verified identity and app membership. Never authorize using a client-supplied `app_id` or editable user metadata alone.

### Finding 3 — Generated-app signup metadata is not a trusted security claim

The generated app sets `account_type` and `appora_app_id` in user metadata during signup. User metadata is client-editable and must not be used as proof of tenant or app membership.

**Impact:** Any future authorization rule that trusts these metadata fields could be bypassed by a user changing their own metadata.

**Required direction:** Use verified token claims and a trusted mapping maintained outside user-editable metadata. Validate issuer, audience, subject, and tenant claim server-side/database-side before granting access.

### Finding 4 — Generated-app login gate has no visible password-reset flow

The reviewed injected login gate includes Login, Create Account, and Log out, but no password-reset action is present in the reviewed section.

**Impact:** Generated-app customers may not have an in-app recovery path in this gate. This must be addressed in the chosen tenant-aware identity design and tested with actual email delivery.

**Required direction:** Add recovery only after the identity provider and tenant routing are proven in the disposable PoC. A reset initiated for one app must not change credentials for another app or the APPORA builder account.

## Safe next steps

1. Keep the existing builder login and production Supabase project unchanged.
2. Complete the disposable Firebase/Identity Platform tenant setup only after reviewing any billing or pricing prompt.
3. Complete the runbook gates for duplicate-email separation, independent recovery, token validation, and cross-app database denial.
4. Design a trusted identity-to-app mapping and RLS policy changes against a disposable Supabase project.
5. Review migration and rollout/rollback plans before requesting approval for any production change.

## Explicit non-actions

- No migration was executed.
- No production RLS policy was changed.
- No Firebase project, tenant, billing setting, or Auth provider was changed.
- No production users, generated apps, or customer data were accessed or modified.
- This review does not mean app-scoped authentication is implemented or secure yet.
