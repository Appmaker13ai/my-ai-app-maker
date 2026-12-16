# Staging Razorpay webhook setup

This guide applies only to Supabase Staging project `gamffvewzbxexsdqwlda`.
Do not use the Production Supabase project or live Razorpay credentials.

## Endpoint

`https://gamffvewzbxexsdqwlda.supabase.co/functions/v1/razorpay-webhook`

## Required secret

Create a webhook secret in Razorpay Test Mode. Store the exact same value as the Supabase Edge Function secret:

- Name: `RAZORPAY_WEBHOOK_SECRET`
- Project: Staging only
- Function: `razorpay-webhook`

Do not commit this value, put it in app.py, or send it in chat.

The Supabase function also uses its server-side Supabase service key from the project's managed Edge Function environment. No service key should be copied into source code.

## Razorpay Test Mode webhook configuration

In the Razorpay Dashboard, switch to Test Mode, create a webhook using the endpoint above, and use the same secret value. Subscribe to `payment.captured` only for the initial fulfillment test. Do not enable Live Mode.

Razorpay sends the signature in `X-Razorpay-Signature` and event identifier in `X-Razorpay-Event-Id`. The function verifies the HMAC SHA-256 signature against the unmodified raw request body before parsing JSON.

## Safety behavior

- Only `payment.captured` events are considered for fulfillment.
- Amount, INR currency, Razorpay order ID, payment ID, and the Staging payment-order record must match.
- Legacy orders with `fulfillment_enabled=false` are ignored.
- Duplicate event IDs are idempotent.
- Fulfillment uses the existing server-side `public.fulfill_payment_order` RPC.
- The webhook never creates a Razorpay order and never initiates a payment.
- Do not use the earlier ₹9 test orders for a new fulfillment test.

## Verification

After setting the secret and webhook, use Razorpay's Test Mode webhook test delivery or a fresh authorized Staging Test Mode payment only after the owner explicitly approves that test. Check the `appora_private.razorpay_webhook_events` row and the matching `public.payment_orders` fulfillment status. A successful delivery should return HTTP 200 and show event status `processed`; duplicate delivery should return HTTP 200 with `duplicate=true`.

Never paste webhook secrets or API keys into GitHub issues, chat, or screenshots.
