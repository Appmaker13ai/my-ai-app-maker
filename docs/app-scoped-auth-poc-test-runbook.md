# APPORA App-Scoped Authentication: Proof-of-Concept Test Runbook

## Purpose and safety boundary

Use this runbook only with disposable test accounts and a disposable Firebase Identity Platform tenant setup plus a disposable Supabase project. Do not use real customer accounts or production data. Do not enable billing, change production Auth settings, run migrations against production, or merge/deploy implementation code as part of this test.

This runbook is a validation checklist, not evidence that the feature is already implemented.

## Test fixtures

Prepare:
- One disposable Firebase/Identity Platform project with Identity Platform multi-tenancy enabled, after reviewing any billing prompt.
- Two tenants: `appora-test-app-a` and `appora-test-app-b`.
- One real test mailbox that the project owner controls.
- One disposable Supabase project configured only for the proof of concept.
- Two app namespace records mapped to the two tenant IDs.

Never paste service-account credentials, private keys, Supabase service-role keys, or email OTPs into GitHub, generated HTML, or chat.

## Gate 1 — Separate account namespaces

| Test | Action | Expected result |
|---|---|---|
| A1 | In tenant A, sign up with the test mailbox and password A | Account is created in tenant A |
| A2 | In tenant B, sign up with the same mailbox and a different password B | A separate account is created in tenant B |
| A3 | Sign in to tenant A using password A | Success |
| A4 | Sign in to tenant A using password B | Rejected |
| A5 | Sign in to tenant B using password B | Success |
| A6 | Sign in to tenant B using password A | Rejected |

**Gate 1 passes only if** the same email can exist independently in both tenants and credentials never authenticate across tenants.

## Gate 2 — Recovery isolation and email delivery

| Test | Action | Expected result |
|---|---|---|
| B1 | Request password reset while tenant A is selected | Recovery email arrives at the real mailbox |
| B2 | Open the recovery link | Link resolves to tenant A / App A context |
| B3 | Change password A | New password works in A; old password fails in A |
| B4 | Sign in to tenant B with password B | Still succeeds; B was not changed |
| B5 | Repeat reset for tenant B | Only B changes; A remains unchanged |
| B6 | Request reset for an unknown email | Response does not reveal whether an account exists |

Record delivery, spam-folder status, link destination, expiry behavior, and any provider limits. Do not treat a successful API response alone as proof that email delivery works.

## Gate 3 — Token and database isolation

Use only the disposable Supabase project. For each test token, record verified issuer, audience, subject, role, and tenant claim from the validated token. Do not trust decoded-but-unverified JWT contents.

| Test | Action | Expected result |
|---|---|---|
| C1 | Use a valid App A token to read App A test rows | Allowed |
| C2 | Use a valid App A token to read App B rows | Denied by database policy |
| C3 | Use a valid App A token to insert/update App B rows while changing client-supplied app_id | Denied by database policy |
| C4 | Repeat C1–C3 with an App B token | Mirror results |
| C5 | Omit tenant claim or use an unknown tenant mapping | Denied |
| C6 | Use an expired, malformed, wrong-issuer, or wrong-audience token | Denied |

Database authorization must derive the app namespace from verified identity claims and a trusted server/database mapping. A client-supplied app ID or editable user metadata must never grant access.

## Gate 4 — Identity mapping and compatibility

- Confirm Firebase UID format is not assumed to be a UUID.
- Demonstrate a stable mapping from verified Firebase issuer + tenant ID + subject to an internal database identity.
- Ensure every generated-app data query is constrained by both authenticated identity and trusted app membership.
- Confirm no policy is weakened to make tests pass.
- Confirm APPORA builder login and its existing password-reset flow remain unchanged.
- Confirm existing UUID-based customer records are untouched.

## Go / no-go decision

**GO to implementation planning only when** Gates 1–4 pass, real recovery email delivery is verified, token claims are validated by the trusted backend/database, and the cost/quotas are understood.

**NO-GO** if duplicate-email accounts collide, reset links target the wrong tenant, App A can access App B data, claims are not verified, identity mapping is ambiguous, or the test requires production changes.

## Results log

Fill this in during the test:
- Test date:
- Firebase project (test only):
- Tenant A ID:
- Tenant B ID:
- Supabase project (test only):
- Gate 1: Not run / Pass / Fail
- Gate 2: Not run / Pass / Fail
- Gate 3: Not run / Pass / Fail
- Gate 4: Not run / Pass / Fail
- Notes / evidence links (no secrets or tokens):

## Current status

All tests are **Not run** until the disposable environments are configured and the owner executes or authorizes the required setup. This runbook does not enable app-scoped authentication and does not change production behavior.
