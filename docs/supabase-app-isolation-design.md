# Supabase App Isolation: Safe Design and Decision

## Decision summary

Do not replace the current authentication flow with a home-grown password system. A single Supabase Auth project has one global email namespace, so it cannot create two independent password accounts for the same email address in App A and App B.

The current project can still be hardened at the data-authorization layer, but that is a separate problem from independent credentials. The safe path is:

1. Keep APPORA builder authentication unchanged.
2. Prove an app-scoped identity provider in a disposable environment (Firebase Identity Platform tenants remain a candidate; billing must be reviewed first).
3. Introduce a trusted app-membership record and enforce it in RLS.
4. Resolve external-provider subject IDs to internal database UUIDs through a server-controlled mapping.
5. Only then integrate with generated-app runtime and migrate existing accounts.

## What was inspected

The live Supabase schema was read-only inspected. These tables exist:

- public.user_apps: id, user_id, app_name, app_idea, html_content, created_at, updated_at, appora_app_id.
- public.appora_app_data: id, app_id, user_id, record_key, record_data, created_at, updated_at.
- public.customer_profiles: user_id, full_name, email, phone, created_at.

The current appora_app_data policies authorize rows using only auth.uid() = user_id. They do not verify that the authenticated identity has a server-established membership for the row's app_id. The current browser-side app_id filter is not a security boundary.

No rows, policies, schema, Auth settings, users, or customer data were changed during this inspection.

## Two separate security requirements

### A. Independent login namespaces

The same real email must be able to register in two generated apps with different passwords, and each app must have independent password recovery. One shared Supabase Auth user pool cannot provide that behavior directly.

Do not:
- store plaintext passwords;
- implement custom password hashing or password verification;
- rely on editable user_metadata for tenant authorization;
- silently rewrite emails to synthetic aliases without proving real-mailbox verification, recovery, rate limits, anti-enumeration, and deliverability;
- create one Supabase project per app without a project-limit, cost, and operations review.

Candidate identity options:
- Firebase Identity Platform multi-tenancy, after explicit billing/pricing approval and a disposable proof of concept.
- Another mature identity provider that demonstrably supports independent app/tenant credential namespaces and tenant-scoped recovery.
- Separate auth projects only after a cost/operations decision.

Supabase third-party Auth can accept supported external JWT providers, including Firebase Auth. This integration alone does not create separate Firebase user namespaces; the upstream identity provider must provide the isolation.

### B. Database app isolation

Regardless of provider, every data request must prove both:
- the verified identity is the owner of the row; and
- the verified identity has a trusted membership in the exact app identified by app_id.

Membership must be created by a trusted server flow after validating the app context. It must not be created from arbitrary client-supplied app_id or editable user_metadata. Membership rows must not be writable by end-user clients.

A draft RLS policy template is in `supabase/experiments/appora_app_data_membership_rls.sql`. It assumes a separately designed, server-managed membership table and is deliberately not a migration. Do not run it until membership issuance and identity mapping are implemented and tested.

## Required trusted membership model

Proposed logical key:

- app_id: UUID referencing user_apps.appora_app_id
- user_id: internal UUID mapped to a verified identity-provider subject
- provider: identity provider identifier
- provider_subject: immutable subject/UID from that provider
- created_at: timestamp

The unique key should prevent duplicate membership for the same app and internal user. The provider subject mapping must be server-controlled. The database must reject membership creation when the app is unknown or the identity token is invalid. End-user roles must not receive INSERT/UPDATE/DELETE privileges on this table.

Do not assume Firebase UID is a UUID. Preserve an internal UUID for existing foreign keys and map the external subject to it through a trusted server-side table or equivalent verified mapping.

## Test plan before any production rollout

Use disposable test identities and a disposable database/project only.

1. Register the same test email in App A and App B with different passwords.
2. Verify A credentials fail in B and B credentials fail in A.
3. Reset A password; verify B password still works and is unchanged. Repeat in reverse.
4. Confirm both recovery emails arrive at the real mailbox and each link returns to the correct app namespace.
5. Obtain an App A token and attempt SELECT/INSERT/UPDATE/DELETE against App B rows, including by manually changing app_id. All must be denied.
6. Obtain an App B token and repeat against App A rows. All must be denied.
7. Attempt to forge app_id in user metadata or signup payload. It must not create a membership without trusted server validation.
8. Attempt direct client INSERT/UPDATE/DELETE on membership records. All must be denied.
9. Verify unknown app IDs and unmapped provider subjects fail closed.
10. Verify APPORA builder login, password reset, customer profiles, admin dashboard, and existing generated app data remain unchanged.

## Go / no-go

GO only after all identity namespace, password recovery, token isolation, RLS, forged-app-id, and builder-compatibility tests pass, and recurring costs are approved.

NO-GO if the implementation relies only on browser filters, editable metadata, unverified JWT claims, client-created memberships, a shared email namespace, or custom password storage.

## Change boundary

This is a design and test-preparation artifact on a feature branch. It is not deployed. Do not merge, run SQL in the production project, change Auth providers, or migrate users without explicit approval.
