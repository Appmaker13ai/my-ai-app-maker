# APPORA AI password reset setup

The APPORA login screen includes an email-code password reset flow. Supabase must send a one-time code in the **Reset Password** email.

## Configure the Supabase recovery email

1. Open Supabase Dashboard → Authentication → Email Templates.
2. Open **Reset Password** (also called Recovery).
3. Keep the subject as `Reset your APPORA AI password` or similar.
4. Replace the email body with:

```html
<h2>Reset your APPORA AI password</h2>
<p>We received a request to reset the password for your APPORA AI account.</p>
<p>Enter this one-time code in the APPORA AI login screen:</p>
<p style="font-size:28px;font-weight:bold;letter-spacing:6px;">{{ .Token }}</p>
<p>This code is valid for a limited time and can only be used once.</p>
<p>If you did not request a password reset, you can ignore this email.</p>
```

5. Save the template.

The app calls Supabase `reset_password_for_email()`, verifies the code with OTP type `recovery`, then changes the password using the authenticated recovery session. No service-role or secret key is used.

## Customer flow

1. Customer selects **Forgot Password?** on the Login tab.
2. Customer enters their registered email and requests a reset code.
3. Customer enters the six-digit code, new password, and confirmation.
4. Supabase verifies the code and updates the password.

The app intentionally uses a generic send-code confirmation so it does not disclose whether an email address has an account.
