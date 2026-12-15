# APPORA AI — No-Cost Security Review Checklist

Date: 2026-12-15
Status: SAFE PREPARATION — documentation only; no production changes.

## Purpose

Continue security work without creating a paid Supabase Development Branch. This checklist separates checks that can be done for free from tests that require an isolated database and disposable identities.

## Safety rules

- Do not run DDL, DML, migrations, policy changes, or seed inserts against the production project.
- Do not create test accounts in the live customer Auth project.
- Do not use real customer data or ask customers to participate.
- Do not put service-role/secret keys in browser code, generated HTML, GitHub, or chat.
- Keep all code/documentation work on `feature/app-scoped-auth-foundation`.
- A read-only inspection or static code review is not proof that cross-app RLS isolation works.

## Free checks possible now

1. Review generated HTML injection and confirm it uses only the publishable/anon client key.
2. Confirm every generated app operation includes its app identifier and authenticated user identifier as query filters. Treat these filters as convenience only, never as authorization.
3. Inspect database catalog metadata (not customer rows) to confirm RLS is enabled and list current policies.
4. Review grants to ensure anonymous clients cannot directly read protected app data.
5. Review all authorization decisions for unsafe reliance on user-editable `raw_user_meta_data`.
6. Check that builder authentication and generated-app authentication are not accidentally treated as the same account class.
7. Run static tests against source code and SQL files without connecting to production.

## Current known findings

- The generated app client filters `appora_app_data` by `app_id` and `user_id`.
- Current RLS policies check `auth.uid() = user_id`; they do not independently validate trusted membership for the requested `app_id`.
- The app identifier is embedded in generated HTML and therefore must be considered visible and modifiable by a user.
- `raw_user_meta_data` is user-editable and must not authorize app membership.
- The existing schema uses UUID user IDs. A Firebase UID must not be inserted directly into that UUID column without a verified server-side identity mapping.
- One Supabase Auth email/password namespace does not provide separate same-email identities and passwords per generated app.

## Static checks to record

| Check | Expected result | Status |
|---|---|---|
| Browser uses publishable key only | No service-role/secret key in generated HTML | Review required |
| Browser filters by app and user | Present, but not an authorization boundary | Present |
| RLS enabled on app data | Enabled | Previously observed |
| RLS checks trusted app membership | Required | FAIL / missing |
| Membership writes server-controlled | Required | Not implemented |
| Same email can register independently in App A and B | Required by product requirement | Not proven; shared pool limitation |
| App A token cannot CRUD App B rows | Required | Not tested in isolated environment |

## What cannot honestly be proven without isolated test infrastructure

- Actual App A and App B user sessions against RLS.
- Cross-app SELECT, INSERT, UPDATE, and DELETE denial using real JWTs.
- Duplicate-email registration and independent password-reset behavior across app-specific identity namespaces.
- Revocation, expired-token, wrong-tenant, and forged-claim behavior.

## Release gate

Do not mark the feature secure or enable it for customers until:
1. The identity namespace requirement passes.
2. A trusted server-side identity-to-app membership design is implemented.
3. RLS is tested through the same API path used by generated apps.
4. All cross-app read/write attempts are denied.
5. Builder login, reset, and existing customer workflows remain compatible.

## Outcome

This checklist is documentation only. It creates no test accounts, makes no database changes, changes no Firebase/Supabase settings, and incurs no new infrastructure cost.
