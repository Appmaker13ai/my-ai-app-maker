# APPORA AI — Two-App Isolation PoC Test Plan

Date: 2026-12-15
Status: PREPARATION ONLY — no accounts created and no database changes made.

## Goal

Demonstrate that a customer authenticated for generated App A cannot read or modify App B data, even if the browser changes the requested app identifier. Separately prove whether the same email can have distinct passwords and independent password resets in two app-specific identity namespaces.

## Safety boundary

- Use only a disposable test project and synthetic test data.
- Do not use production customer accounts, production secrets, or real customer data.
- Do not run the experimental RLS SQL template against production.
- Do not enable Firebase Identity Platform billing or create paid infrastructure without explicit cost review and approval.
- Never store plaintext passwords or build a custom password database.
- Keep builder authentication unchanged throughout the PoC.

## Phase 1 — identity namespace proof (must pass before app integration)

Create two test tenants/namespaces, App A and App B, in a disposable identity environment.

Use a test email address controlled by the project owner:
1. Register the same email in App A with password A.
2. Register the same email in App B with password B.
3. Confirm both registrations succeed as separate identities.
4. Confirm password A authenticates only in App A.
5. Confirm password B authenticates only in App B.
6. Trigger App A password reset; confirm App B credentials remain unchanged.
7. Trigger App B password reset; confirm App A credentials remain unchanged.
8. Verify email delivery, expiry, rate limits, and generic error messages that avoid account enumeration.

Record provider settings, tenant identifiers, token issuer/audience, and verified tenant claim. Do not record passwords or OTPs.

PASS only if the provider genuinely isolates the two identities and reset flows. A shared email/password pool that rejects the second registration is a FAIL for this requirement.

## Phase 2 — trusted identity-to-app membership

Before database tests, design and review a server-controlled mapping from verified provider identity + tenant to an internal UUID and allowed app ID(s).

Requirements:
- Never trust browser-supplied app_id, user metadata, or an unverified token claim.
- Validate token signature, issuer, audience, expiry, and tenant claim on a trusted server boundary.
- Do not place a non-UUID Firebase UID directly into the existing UUID user_id column.
- Provision/revoke membership only through a trusted server-side path.
- Keep service-role credentials off the client.
- Ensure builder users and generated-app users cannot be confused.

## Phase 3 — RLS cross-app tests (disposable database only)

Seed synthetic rows for App A and App B with distinct internal user UUIDs and trusted membership rows.

For an App A token, verify:
- SELECT App A rows: allowed only as intended.
- SELECT App B rows: zero rows / denied.
- INSERT a row with App A membership: allowed only if intended.
- INSERT while forging App B app_id: denied.
- UPDATE App B row: denied.
- DELETE App B row: denied.
- Repeat with App B token against App A.
- Repeat requests after changing browser app_id and user metadata; authorization must not change.
- Test missing membership, revoked membership, expired token, wrong issuer/audience, and missing/wrong tenant claim.

Run tests through the same API path used by generated apps, not only as database owner. Confirm RLS is actually exercised; privileged service-role paths require their own authorization checks.

## Phase 4 — compatibility and release gate

- Confirm APPORA builder login, signup, and password reset still work.
- Confirm generated App A and B sessions remain separate.
- Confirm logout/session expiry/recovery behavior.
- Review provider pricing, quotas, email deliverability, and operational limits.
- Review schema, migrations, rollback, and monitoring before any production proposal.

## Acceptance criteria

All Phase 1–4 tests must pass with evidence before a production implementation is proposed. Any cross-app read/write, reset crossover, builder-login regression, unverified tenant claim, or unexpected billing requirement is a NO-GO.

## Current result

No identity tenants, test users, database schema, RLS policies, production settings, or customer records were changed by preparing this document. The existing production audit remains NO-GO until the PoC is run in a disposable environment.
