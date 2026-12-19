# APPORA AI — New Production preparation

This folder is a **separate, data-free preparation package** for the new Supabase project `APPORA-AI-Production`. It is deliberately outside `supabase/migrations/`, so it will not be picked up by the existing Staging migration chain.

## Release-branch migration chain

This branch has exactly one active Supabase CLI migration: `supabase/migrations/20261219140000_appora_clean_production_baseline.sql`. The 41 legacy Staging migration files are preserved under `supabase/staging-migrations-archive/`, outside the CLI migration scan path. The Staging branch itself is unchanged. This creates a clean migration history for New Production while preserving the legacy SQL for audit. The release branch is a candidate only; it has not been deployed to any hosted project.

## What is included

- `01_schema_baseline.sql`: catalog-derived schema baseline from Staging as verified on 19 Dec 2026.
- `02_post_apply_checks.sql`: read-only object-count, RLS, Storage-bucket, and private-schema permission checks.
- `03_production_secrets_and_workflows.md`: required secret names and the separate Production workflow plan.
- `04_optional_product_roadmap_seed.sql`: optional non-customer product content, not included in the schema baseline and not applied.
- `05_staging_audit_report.md`: consolidated findings, validation evidence, and remaining release gates.
- 19 application tables across `public` and `appora_private`.
- 49 PostgreSQL functions, 92 constraints, 59 indexes, 26 RLS policies, and 5 application/auth triggers.
- The private `customer-apps` Storage bucket configuration and its existing Storage object policies.
- No customer rows, test rows, Auth users, payment orders, Credit balances, generated apps, or Storage objects.

The baseline intentionally uses least-privilege customer table grants while retaining the existing row-level security policies. In particular, anonymous table privileges that were broader than the corresponding RLS policies require are not carried into New Production. Only the published roadmap remains anonymously readable.


## Optional product content

The eight public `product_roadmap` entries in Old Production and Staging were compared read-only and match exactly. They are product configuration, not customer records. An optional idempotent seed file is included separately; it is not part of the baseline and has not been applied. Review the roadmap statuses/descriptions before deciding whether to seed them into New Production.

## Credit-policy preservation check

The schema snapshot was also checked against the approved APPORA credit rules:

- New registration welcome grant: 100 Credits.
- Paid subscription: approved plan Credits plus 100 Bonus Credits.
- The seven-day renewal carry-forward applies only to eligible subscription/bonus grants.
- Top-up Credits remain separate: expiry is the active subscription end when one exists, otherwise 24 hours after purchase. The subscription seven-day grace does not extend or carry Top-up Credits.
- Current plan and top-up pack amounts are embedded in the payment fulfillment function and were checked against the approved launch schedule.

## Important safety rules

1. **Do not apply this file yet.** New Production must first be resumed and explicitly approved for schema setup.
2. Apply only to the empty new project `lotlymyfygupqbfjfwby`, never to Old Production `emanhokulamwlkxfhkka` or Staging `gamffvewzbxexsdqwlda`.
3. Do not copy any customer or test data from either existing project. This package contains schema and the empty Storage bucket definition only.
4. Do not run `supabase db push` against the current migration directory as a substitute. Staging has 55 applied migration records, while the branch has 41 SQL files and 18 applied-history names without direct filename matches. Three of those have semantically corresponding source files; the remaining history needs reconciliation. The existing directory is not yet a clean replayable production history.
5. This is a schema baseline, not a full Supabase project export. Supabase-managed schemas/roles and Auth configuration are expected to exist in a fresh Supabase project. Edge Functions, secrets, GitHub Actions, Streamlit deployment settings, Auth settings, and webhook configuration are separate setup steps.
6. This file has **not** been applied to New Production and has not been live-tested against an empty database. Review it before any execution.

The additional database catalog review found no custom enums/domains, application views, scheduled `pg_cron` jobs, or tables registered in `supabase_realtime`. No extra cron or Realtime table-registration migration is required by the current Staging state.

A disposable local Supabase run also confirmed the legacy migration directory cannot be replayed as-is: local startup stopped at the second `002` migration because the migration version already existed. The baseline-validation workflow now temporarily isolates that legacy folder in its disposable runner and tests the clean baseline independently. No hosted project was involved.

## Local migration validation result

**PASS** GitHub Actions run [50495823511](https://github.com/apporaai/appora-ai/actions/runs/50495823511) validated the `release/new-production` branch using a disposable local Supabase stack. The single CLI migration applied successfully; all expected object-count assertions passed; the optional roadmap seed was applied twice and remained at eight rows; and the local stack was stopped successfully. No hosted Supabase project was changed.

## Verified Staging source status

All 23 deployed Staging Edge Function `index.ts` files were compared byte-for-byte with the corresponding files on `staging/appora-staging`; all 23 matched after the three earlier billing-source reconciliations.

## Production secret names to configure later

Do not copy Staging Test Mode credentials. When Production setup is approved, configure new Production values for:

- Supabase Edge Functions: `RAZORPAY_KEY_ID`, `RAZORPAY_KEY_SECRET`, `RAZORPAY_WEBHOOK_SECRET`, `GITHUB_TOKEN`, and `APPORA_INTERNAL_BILLING_SECRET`.
- GitHub Actions: `GEMINI_API_KEY` (and any additional worker secrets discovered during final workflow review).
- Streamlit deployment secrets: `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, `APPORA_INTERNAL_BILLING_SECRET`, and `GEMINI_API_KEY` if still used by the deployed app.

Supabase-provided project keys such as the service-role and publishable/anon keys must be obtained from the new project; never reuse Staging keys. Razorpay Live credentials and webhook configuration are a separate go-live gate and must not be assumed ready.

## GitHub default-branch release warning

The repository default branch `main` is currently behind the Staging release candidate: its tree has only five Edge Function source folders (the APK flow), and its `app.py` does not contain the current AI billing endpoint reference. The Staging branch has 23 deployed/matching Edge Function sources and the current billing/AI flow. Do not deploy `main` to New Production as-is. Before cutover, choose an explicit reviewed release branch/merge strategy based on the completed Staging branch; keep the Staging workflows pinned to Staging.

## Old Production-only object review

The current `app.py` reads/writes `public.user_apps` and calls `stage-customer-app-for-apk`. It does not call `prepare-customer-apk-upload` or query a database table named `my_apps`; its `my_apps` references are Streamlit session-state variables. Therefore the old Production-only empty `my_apps` table and the old-only `prepare-customer-apk-upload` function are not included in the New Production baseline. This decision is based on current source references and should be revisited only if the app flow changes.

## Supabase Free-plan activation gate

At the last live check, Old Production and Staging were `ACTIVE_HEALTHY`, while New Production was `INACTIVE`/paused. The organization is on the Free plan, which currently permits only two active projects. No project was paused, resumed, or otherwise changed. Before applying the baseline, the user must explicitly choose an activation path: upgrade the organization plan, or approve pausing Staging after its tests are complete while keeping Old Production active. Do not pause Old Production or Staging, and do not resume New Production, without that explicit approval.

## Auth password-protection plan limitation

The Staging security advisor reports leaked-password protection disabled. Supabase's current password-security documentation says this feature is available on Pro Plan and above: https://supabase.com/docs/guides/auth/password-security. The APPORA Supabase organization is currently on the Free plan, so this is a plan limitation rather than a missing SQL migration or a setting this workflow can safely toggle. Do not mark the Auth security warning resolved unless the plan changes and the setting is enabled and rechecked.

The notification mark-as-read path is also aligned at source/database level: `app.py` updates only `read_at` for the signed-in user's own notification; Staging confirms `authenticated` has no table-wide UPDATE and no UPDATE on other columns, but does have UPDATE on `read_at`. The final customer-side button click remains unconfirmed.

## Remaining gates before Production setup

- Finish reconciliation of the 15 applied Staging migration changes that do not have a directly matching source migration file.
- Validate this baseline's SQL syntax and behavior against a disposable empty Supabase database before using it on New Production.
- Finish final review of Edge Function environment requirements and the production-specific GitHub workflow path. Existing GitHub workflows remain Staging-only and must not be repointed.
- Enable Supabase Auth leaked-password protection; the Staging advisor currently reports this as one security warning and no in-chat Auth settings API is available.
- Complete customer-side test of the notification “Mark as read” action; database permissions are present, but the UI click has not yet been confirmed.
- Recheck all project statuses and backups immediately before any approved Production change.
