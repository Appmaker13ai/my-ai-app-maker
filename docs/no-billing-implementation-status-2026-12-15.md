# APPORA AI — No-Billing Implementation Status

Date: 2026-12-15
Branch: `feature/app-scoped-auth-foundation`
Status: SAFE PREPARATION COMPLETE; production implementation remains blocked by identity and authorization prerequisites.

## Owner decision

Proceed only with work that does not require enabling billing or creating paid infrastructure. Do not enable Firebase billing, create a paid Supabase Development Branch, change production Auth settings, run experimental SQL in production, deploy, or migrate customer accounts.

## What is already prepared on this branch

- Read-only audit of the current Supabase project and its generated-app data policies.
- Static review of the generated-app authentication and cloud-data code in `app.py`.
- App-scoped authentication architecture and trust-boundary design.
- Experimental RLS membership-policy template (review only; not a migration).
- Two-app identity and cross-app isolation proof-of-concept test plan.
- No-cost security review checklist.
- Generated-app authentication code review.

## Confirmed current limitations

1. Generated apps use the same Supabase Auth project and therefore share one email identity namespace. The same email cannot currently register as two independent Supabase Auth users with different passwords in two generated apps.
2. Signup stores `account_type` and `appora_app_id` in editable user metadata. These values must not be used as proof of app authorization.
3. Generated-app data queries filter by `app_id` in browser code, but browser filters are not a security boundary.
4. Current `appora_app_data` RLS policies check `auth.uid() = user_id`; they do not prove trusted membership in the exact app.
5. Generated-app login UI has no password recovery flow. Adding a normal shared-pool reset button before app-scoped identities exist would not meet the independent-password requirement and could reset the wrong shared identity.
6. Existing `user_id` columns are UUIDs. An external provider UID must not be inserted there without a trusted mapping to an internal UUID.

## Work that can safely proceed without billing

- Keep the architecture, threat model, test plan, and code review on the feature branch.
- Build and review a trusted membership and external-subject-to-internal-UUID design before changing policies.
- Prepare automated static checks and disposable-environment test scripts.
- Evaluate no-cost identity options against the exact requirements: duplicate real email across apps, distinct passwords, separate recovery, real mailbox verification, and tenant-bound tokens.
- Preserve the existing builder login, builder password reset, admin dashboard, and APK delivery behavior.

## Work deliberately not done

- No Firebase billing or Identity Platform upgrade.
- No paid Supabase Development Branch.
- No production database, schema, RLS, Auth provider, secrets, or customer data changes.
- No generated-app password reset UI added to the shared Auth pool.
- No client-side or custom password storage workaround.
- No merge to `main`, deployment, or customer migration.

## Release blockers

A production-safe release requires both:
- an identity provider/architecture that proves independent app-specific credentials and password recovery for the same real email; and
- server-controlled app membership, verified identity mapping, and RLS that checks both user ownership and membership in the exact app.

The two-app tests must demonstrate that App A credentials and tokens cannot read or change App B data, and vice versa. Password reset in one app must not affect the other. Builder login and existing features must also pass regression tests.

## Current decision

**NO-GO for production authentication rollout.** This is a security boundary, not a cosmetic feature. No free/no-billing implementation has yet been proven to satisfy every requirement. Continue only with reversible, no-cost preparation until a genuinely suitable architecture is proven.
