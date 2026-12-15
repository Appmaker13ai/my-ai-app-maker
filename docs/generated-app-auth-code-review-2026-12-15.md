# Generated-App Authentication Code Review (2026-12-15)

Branch: `feature/app-scoped-auth-foundation`
Scope: static review of `app.py` only. No runtime tests, database changes, billing changes, deployments, or customer-account changes were performed.

## Findings

### 1. Generated-app login and signup
The injected browser-side APPORA support exposes:
- email/password signup via the shared Supabase Auth project;
- email/password login;
- sign-out, get-user, and auth-state listener.

The generated-app signup currently accepts a password of at least 6 characters. It adds `account_type` and `appora_app_id` to user metadata. That metadata is client-supplied and editable, so it must not be used as proof that a user belongs to an app or as an authorization boundary.

### 2. Generated-app password reset is missing
The built-in generated-app login gate contains Login and Create Account forms, but no Forgot Password / recovery-code / new-password flow. A customer who forgets the password for a generated app has no reset path in that generated app UI.

### 3. Shared email namespace does not meet per-app identity requirement
All generated apps use the same Supabase Auth project. Supabase Auth email identities are therefore in one shared namespace; the current code cannot create separate independent accounts for the same email address in App A and App B. Adding an app ID to user metadata does not create a separate identity namespace.

### 4. APPORA builder password reset exists, but its delivery format needs live verification
The builder UI calls `reset_password_for_email`, then asks for an 8-character OTP and verifies it with `verify_otp(type="recovery")` before updating the password. The code path is present. Static inspection cannot prove that the configured Supabase email template actually sends an 8-digit recovery token, that delivery works, or that verification succeeds end-to-end. Those require a controlled test account and inbox.

### 5. Password policy is inconsistent
The builder signup accepts passwords of 6 or more characters, while the builder reset UI requires at least 8. The generated-app signup also accepts 6. A single consistent minimum policy should be chosen and enforced in both signup and reset flows.

### 6. Existing data isolation remains a separate release blocker
The current generated-app data helpers filter by app ID and user ID in browser code. The prior read-only audit found the existing RLS policies check user ID but do not independently enforce trusted app membership for the requested app ID. Client-side filters and user-editable metadata are not sufficient isolation controls.

## Recommended safe implementation order

1. Decide and prove the identity architecture for same-email, separate-password accounts across different generated apps. Do not implement synthetic email aliases or trust browser-supplied app IDs as a shortcut.
2. Provision trusted app membership server-side and enforce it in database RLS. Treat this as a separate security prerequisite from UI work.
3. Add generated-app recovery UI using Supabase's supported recovery flow, but only after the identity architecture is chosen. Ensure recovery is scoped to the intended identity/app and cannot reset another app's account.
4. Align password minimums, confirmation UX, email-confirmation states, generic recovery responses, and rate-limiting/abuse controls.
5. Test with two isolated test apps and controlled test identities: signup, email confirmation, login, logout, recovery, cross-app access denial, and data CRUD. Do not call this production-ready until all tests pass.

## Explicit non-actions
- No source code was modified in this review.
- No SQL or production Supabase settings were changed.
- No Firebase billing or paid development branch was enabled or created.
- No customers were migrated and no deployment or merge was performed.

## Verification status
Static code review only. End-to-end authentication, email delivery, duplicate-email behavior, and cross-app RLS isolation remain unverified.
