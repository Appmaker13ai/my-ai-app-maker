# New Production secrets and workflow cutover checklist

This checklist is for the future, explicitly approved New Production setup. It contains **names only**; no secret values are stored here.

## Supabase Edge Function secrets

Configure new Production values where required by the deployed function source:

| Secret name | Used for |
|---|---|
| `APPORA_INTERNAL_BILLING_SECRET` | Signed internal billing health / billing operations; must match the Streamlit deployment secret exactly. |
| `RAZORPAY_KEY_ID` | Razorpay Live key identifier. |
| `RAZORPAY_KEY_SECRET` | Razorpay Live API secret. |
| `RAZORPAY_WEBHOOK_SECRET` | Razorpay Live webhook signature verification. |
| `GITHUB_TOKEN` | Dispatching the production GitHub Actions workers; use a dedicated token with only the repository permissions required to dispatch workflows. |

The function source also reads Supabase-managed environment variables such as `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`, `SUPABASE_PUBLISHABLE_KEY`, `SUPABASE_PUBLISHABLE_KEYS`, and `SUPABASE_SECRET_KEYS`. Obtain the corresponding values from the new Supabase project where the platform does not inject them automatically; never copy Staging keys.

## GitHub Actions secrets

- `GEMINI_API_KEY` is required by the AI generation and AI Edit worker workflows.
- The workflows use GitHub's `github.token` for runner callbacks; this is not a separately copied Supabase secret.
- Production workers must use a dedicated production workflow path and the new Production project URL/ref. Do not change the existing Staging workflows.

If a future GitHub Actions workflow is selected to run Supabase CLI migrations/deployments, it will additionally need a dedicated `SUPABASE_ACCESS_TOKEN` and the New Production `SUPABASE_DB_PASSWORD`. These are deployment credentials, not required by the current Staging worker workflows. Do not add them until a reviewed, manually gated Production deployment workflow exists.

## Streamlit deployment secrets

The current `app.py` reads:

- `SUPABASE_URL`
- `SUPABASE_PUBLISHABLE_KEY`
- `APPORA_INTERNAL_BILLING_SECRET`
- `GEMINI_API_KEY`

At cutover, update the Streamlit deployment to the New Production URL and publishable key, and set the same internal billing secret used by New Production Edge Functions. Keep the Staging Streamlit environment separate.

## Current workflow status

The existing workflows are Staging-only:

- `ai-generation-staging.yml`
- `customer-ai-edit.yml`
- `customer-apk-build-staging.yml`
- `customer-apk-build.yml` (despite its filename, its workflow name and steps are the Staging AI generation worker)
- `appora-python-checks.yml`
- `customer-apk-icon-check.yml`

The worker workflows check out `staging/appora-staging` and/or call the Staging project URL. No workflow should be repointed to New Production. Add separate Production workflows after the production branch, GitHub token scope, and cutover plan are approved.

## Payment go-live gate

Staging Razorpay Test Mode values must not be reused. Razorpay Live credentials, webhook setup, account live-payment enablement, and settlement readiness are separate go-live checks; they are not confirmed by the Staging Test Mode payment test.
