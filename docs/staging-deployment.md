# APPORA Staging Deployment (Streamlit Community Cloud)

This staging app must be deployed as a **separate Streamlit app** from the production app.

## Git source

- Repository: `apporaai/appora-ai`
- Branch: `staging/appora-staging`
- Main file: `app.py`
- Supabase project: `APPORA-Staging` (`gamffvewzbxexsdqwlda`)

## Streamlit secrets

In the new staging app's **Settings → Secrets**, add the following TOML. The publishable key below belongs only to the staging Supabase project. Add your existing Gemini API key privately; do not commit it to GitHub.

```toml
SUPABASE_URL = "https://gamffvewzbxexsdqwlda.supabase.co"
SUPABASE_PUBLISHABLE_KEY = "sb_publishable_QtnSkW-pcHe0xKA9JNuyEw_CuAHDl2X"
GEMINI_API_KEY = "PASTE_YOUR_GEMINI_API_KEY_HERE"
```

Do **not** add a Supabase `service_role` key to Streamlit secrets. The app uses the publishable key plus the signed-in user's session.

## Create the separate app

1. Open https://share.streamlit.io/ and sign in with the account that owns the existing APPORA deployment.
2. Select **Create app**.
3. Choose repository `apporaai/appora-ai`.
4. Select branch `staging/appora-staging`.
5. Set main file path to `app.py`.
6. Create the app. Streamlit will assign a separate staging URL.
7. Open the new app's **Settings → Secrets**, paste the TOML above, replace the Gemini placeholder with the real key, and save.
8. Reboot the staging app if prompted.

## Safety rules

- Do not change the existing production app's repository branch or secrets.
- Do not use the production Supabase URL/key in staging.
- Do not copy production customer records into staging.
- Do not add API keys, passwords, or service-role secrets to repository files.
- Keep the feature PR in Draft until staging tests pass.

## Smoke tests after deployment

- Confirm the app loads and the Supabase URL shown in its runtime configuration is the staging project.
- Test sign-up/login with a dedicated test account only.
- Generate and edit a small test app, then verify a row appears in `public.ai_usage_events`.
- Test wallet RPCs only through a trusted server-side path; the browser/client must never receive a service-role key.
- Verify the customer can access only their own profile, apps, app data, and support messages.
