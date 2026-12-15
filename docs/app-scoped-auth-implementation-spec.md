# APPORA Generated-App Authentication: Implementation Contract

## Status and safety boundary

Planning/specification only. This document does not change the live APPORA app, Supabase schema, Firebase configuration, customer accounts, or generated-app HTML. Do not merge or deploy an authentication implementation until the proof-of-concept gates below pass and the owner explicitly approves the rollout.

## Required behavior

- Every generated app has a stable APPORA app ID and its own authentication namespace.
- The same real email can register in two different generated apps with different passwords.
- Signup, sign-in, sign-out, email verification, and password recovery are scoped to the selected app.
- A password reset in App A must not change credentials in App B or the APPORA builder account.
- Existing builder authentication remains on its current independent path.
- Each generated-app user can access only records belonging to that user and that app.
- Login screens may use app-specific name, logo, and colors, but branding is never an authorization signal.

## Trust boundaries

1. The generated HTML is untrusted. Treat app IDs, user metadata, local storage, query parameters, and browser-supplied ownership fields as attacker-controlled.
2. A verified identity-provider token is the only authentication input accepted by the data API.
3. The server/database must derive the authenticated subject and app tenant from verified token claims and a trusted app-to-tenant mapping.
4. Every read, insert, update, and delete must enforce both app membership and user ownership. Hiding another app's rows in the UI is not security.
5. Never embed Supabase service-role keys, Firebase Admin credentials, signing secrets, or other privileged credentials in generated HTML.
6. Never store or log plaintext passwords, OTPs, recovery tokens, or full bearer tokens.

## Candidate Firebase Identity Platform contract

Firebase Authentication with Identity Platform multi-tenancy is the candidate to validate, not an approved production dependency.

- Resolve the generated APPORA app ID to a tenant ID using trusted server-side configuration.
- Select that tenant before signup/sign-in and before requesting password recovery.
- On the server, verify the Firebase ID token signature, issuer, audience, expiry, subject, and tenant claim.
- Require the verified tenant claim to match the trusted tenant assigned to the requested APPORA app.
- Reject missing, malformed, unknown, or mismatched tenant claims.
- Confirm the exact firebase.tenant claim is preserved and usable in the intended Supabase JWT/RLS integration before designing production policies.
- Do not accept a tenant ID merely because the browser sent it.

## Database identity mapping

The current APPORA tables use UUID user IDs. Firebase UIDs are opaque strings and are not guaranteed to be UUIDs.

Before production implementation, choose and test one reviewed mapping:
- a dedicated identity-mapping table keyed by provider + tenant ID + Firebase subject, linked to an internal UUID; or
- a carefully reviewed schema migration that supports the provider subject without weakening existing ownership constraints.

Do not cast Firebase UIDs to UUID, overload auth.uid() with an assumed value, or rewrite existing customer IDs without a migration and rollback plan.

## Minimum authorization matrix

| Request | Expected result |
|---|---|
| App A token reads App A user's own row | Allow |
| App A token reads another App A user's row | Deny |
| App A token reads App B row | Deny |
| App A token changes browser-supplied app ID to App B | Deny |
| App B token reads App A row | Deny |
| Token with missing/unknown tenant claim | Deny |
| Expired, invalid, or wrong-audience token | Deny |
| Builder token accesses generated-app data | Deny unless explicitly authorized by a separate reviewed admin path |

Apply equivalent checks to insert, update, and delete. Tests must run against database policies/API behavior, not only client-side code.

## Proof-of-concept gates

Use disposable Firebase/Identity Platform tenants, a disposable Supabase project, and test-only data.

1. Register the same test email in App A and App B with different passwords.
2. Confirm A credentials fail in B and B credentials fail in A.
3. Reset A's password; verify B and builder credentials remain unchanged. Repeat for B.
4. Verify real recovery/verification emails arrive and links resolve to the correct app tenant.
5. Verify the token's issuer, audience, subject, expiry, and tenant claim.
6. Run the authorization matrix above, including tampering with app IDs and user IDs.
7. Demonstrate the UUID mapping without changing production records.
8. Confirm builder sign-in and builder password recovery are unaffected.
9. Review billing, quotas, email deliverability, abuse/rate limits, and regional requirements.

A failed gate blocks production rollout.

## Rollout sequence after approval

1. Complete and record all proof-of-concept results.
2. Review the identity mapping, app-to-tenant registry, database policies, and threat model.
3. Add automated tests for signup, login, recovery, tenant isolation, ownership isolation, and regression of builder auth.
4. Prepare a backward-compatible migration and a tested rollback plan.
5. Pilot with one newly generated test app and test accounts only.
6. Obtain explicit owner approval before production migration, customer migration, merge, or deployment.

## Explicitly out of scope for this phase

- Changing the live Supabase Auth provider or production JWT settings.
- Creating production Firebase tenants or enabling paid services.
- Migrating existing users or customer data.
- Changing the APPORA builder login or password-reset flow.
- Claiming per-app independent passwords are live before the end-to-end proof passes.