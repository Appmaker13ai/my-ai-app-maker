# APPORA AI: Unified Offline + Online and Credits Policy

**Status:** Approved product policy; implementation is in a feature branch and is not live on the public site. The local-first runtime and private credit-ledger migration are foundations only; billing and credit enforcement are not yet live.

## 1. One product, one policy

Do not create separate Offline and Online editions, app variants, subscriptions, or feature rules. Every generated app, whether downloaded as HTML or packaged as an Android APK, follows the same policy and supports both modes wherever technically possible.

- **Offline/local capabilities:** remain available without an internet connection and never consume APPORA credits.
- **Online/server capabilities:** require connectivity and available entitlement/credits. Examples include AI requests, cloud sync, cloud backup, and other server-dependent operations.
- When credits are exhausted or a paid plan ends, disable only credit-gated Online capabilities. Keep the app usable offline and preserve all locally stored data.
- Do not delete, lock, or remotely wipe local business data because of an expired plan or exhausted balance.
- When a valid plan or credit balance is restored, Online capabilities can resume after the server verifies entitlement.
- HTML and APK are delivery formats, not different product tiers.

## 2. Approved customer pricing

### One-time per-app download
| Item | Price |
|---|---:|
| Offline-capable HTML app download | ₹49 once per app |
| Offline-capable Android APK app download | ₹149 once per app |

The word “Offline-capable” describes local operation; it does not mean an offline-only edition. The same app can also use eligible Online features.

### Repeat-download entitlement (approved 2026-12-16)

A successful one-time payment grants a permanent repeat-download entitlement for that specific app and purchased format:

- After paying ₹49 for an app's HTML download, the customer may download that same app in HTML again without paying again, as many times as needed.
- After paying ₹149 for an app's Android APK, the customer may download that same app's APK again without paying again, as many times as needed.
- The entitlement remains attached to the customer's account and app, so it is available after changing or replacing a device, reinstalling, or deleting the local copy.
- HTML and APK are separate format entitlements. Paying for HTML does not unlock APK generation/download; paying for APK does not unlock HTML unless that format has also been purchased.
- Re-downloading an already purchased format must not create a new charge. A new app or a different format requires its own applicable one-time purchase.
- The entitlement must be checked server-side against a verified, successful payment record. Never trust a client-side “paid” flag.

**Implementation status:** This is an approved product rule, not yet enforced by the payment system. Until Razorpay order creation, server-side payment verification, and per-app/per-format entitlement storage are implemented and tested, do not claim that paid entitlements are live.

### Paid app edits (approved 2026-12-16)

Each customer-requested AI modification to an existing app is a separately chargeable edit:

| App format being edited | Price per edit request |
|---|---:|
| HTML app | ₹19 |
| Android APK app | ₹49 |

- Charge applies to each submitted edit request for the selected app format.
- After a verified HTML edit payment (₹19), the customer can download the updated HTML version of that app. After a verified APK edit payment (₹49), the customer can download the updated APK version of that app.
- An edit payment unlocks only the format that was edited and paid for. An HTML edit payment does not unlock an APK download, and an APK edit payment does not unlock an HTML download. The other format requires its own applicable purchase.
- The updated paid format can be downloaded again without another charge, as many times as needed. This repeat-download entitlement remains attached to the customer's account and app.
- A successful edit does not remove the customer's existing repeat-download entitlement for the purchased format.
- Editing an HTML app and editing an APK app are priced according to the format being edited.
- Do not charge for simply re-downloading an unchanged previously purchased version.
- The edit payment must be verified server-side before the AI modification starts; do not trust a client-side payment-success flag. The updated file must not be released as a paid deliverable until the matching edit payment is verified.

**Implementation status:** Prices are approved product policy, but edit-payment collection and enforcement are not yet implemented or live.

### One-time credit top-ups (approved 2026-12-16)
| Pack | Credits | Price |
|---|---:|---:|
| Mini | 20 | ₹9 |
| Starter | 50 | ₹19 |
| Smart | 100 | ₹49 |

Top-up packs cost no more than ₹49. Their expiry is calculated separately for each successfully paid grant using the trusted server timestamp:

- If the customer has an active **monthly** subscription, the top-up expires at the later of the verified current monthly-period end or 7 days after the top-up grant.
- If there is no active monthly subscription, the top-up expires 7 days after the grant.
- Formula with an active monthly subscription: `max(monthly_period_end, topup_granted_at + 7 days)`.
- Example: 2 days left on the monthly plan means the top-up remains valid for 7 days; 30 days left means it remains valid until the monthly period ends.
- Store the resulting absolute UTC `expires_at` on that individual credit grant. Derive the subscription end from verified payment-provider state, never from the client.
- This approved rule explicitly covers monthly subscriptions. Yearly-subscription top-up expiry remains undecided and must not be inferred.

### Monthly credit plans
| Plan | Monthly price | Regular credits | Bonus credits |
|---|---:|---:|---:|
| Basic | ₹99 | 300 | 20 |
| Pro | ₹199 | 800 | 50 |
| Business | ₹399 | 2,000 | 100 |

Monthly bonus credits are granted only after successful payment and plan activation, including each successful monthly renewal.

### Yearly credit plans
| Plan | Yearly price | Regular credits | Bonus credits |
|---|---:|---:|---:|
| Basic | ₹999 | 3,600 | 100 |
| Pro | ₹1,999 | 9,600 | 100 |
| Business | ₹3,999 | 24,000 | 100 |

Yearly bonus credits are granted once after successful yearly plan activation.

No free-registration bonus has been approved. Do not grant paid-plan bonus credits before payment is verified.

## 3. Required offline-first data behavior

The current generated-app integration is cloud-first. Do not claim existing apps are already offline-first.

The target design for newly generated and subsequently upgraded apps is:

1. Write business records to durable on-device storage first (IndexedDB for HTML/WebView-compatible apps), not just a JavaScript variable.
2. Show a successful local save only after the local transaction succeeds.
3. Maintain a sync queue/outbox for changes that have not reached the server.
4. When online and entitled, synchronize pending changes to the user's cloud records with stable record IDs, conflict handling, and retry-safe operations.
5. When offline or not entitled, keep local create/read/update/delete working; pause cloud sync and show a clear sync status.
6. On sign-in, app reload, or restored connectivity, reconcile cloud and local changes without silently overwriting newer data.
7. Sign-out must not expose one account's private records to another account on a shared device. Define a safe account-scoped local database/lock and an explicit local-data retention/export flow.
8. Never erase local records or pending changes merely because cloud sync is unavailable, credits are zero, or a subscription expires.
9. Keep the same generated app HTML/API contract for both HTML downloads and APK WebViews.

## 4. Server-side credit enforcement

Credits are a server-side entitlement, not a client-side counter. Never trust a balance sent by an app/browser.

- Keep an auditable credit ledger with immutable grant/debit/refund events, user ownership, source, timestamps, and idempotency keys.
- Grant plan and bonus credits only after the payment provider confirms a successful payment/renewal through a verified server-side webhook.
- Gate every paid Online operation on the server. Check entitlement and debit credits atomically so concurrent requests cannot overspend.
- Reject the Online operation when the balance is insufficient; do not block local/offline functionality.
- Do not let a browser, generated app, or APK call privileged database operations or hold service-role/secret keys.
- A failed AI/cloud request should follow an explicit refund/reversal policy; do not silently charge twice on retries.
- Preserve customer data when an entitlement lapses. Cloud data retention and account deletion must be governed by a separate, clearly disclosed policy.

## 5. Decisions required before production billing

The approved prices and grant amounts are fixed product decisions, but these operational details still need to be finalized and tested before enabling live payments:

- Exact credit cost for each AI action and each metered Online service.
- Whether monthly/yearly plan credits are granted all at once or periodically.
- Whether unused subscription credits roll over or expire at the plan-period boundary.
- Whether bonus credits expire separately from regular credits.
- Priority/consumption order when a user has both top-up and subscription credits.
- Refund, chargeback, cancellation, grace-period, and failed-renewal behavior.
- Payment provider, webhook signature verification, tax/invoice handling, and real Gemini/cloud unit economics.
- Conflict resolution, local storage quota, export/restore, and shared-device account-switch behavior.

Do not invent these rules in code. Keep live payment activation disabled until the decisions above are approved and end-to-end tests pass.

## 6. Implementation phases and acceptance checks

### Phase A — Offline-first runtime foundation
- Implement one shared APPORA data layer for local persistence plus queued cloud synchronization.
- Preserve the existing cloud schema and RLS protections; add migration(s) only after review.
- Test HTML download and Android APK WebView independently, while keeping the same product behavior.

### Phase B — Credits and entitlement backend
- Add secure credit ledger, server-side atomic debit/grant operations, and entitlement checks.
- Add verified payment webhook processing and idempotency.
- Keep all Online endpoints gated; leave local operations independent.

### Phase C — Existing app compatibility and customer UI
- Provide a safe upgrade path for existing cloud-first apps and do not discard their cloud records.
- Show balance, plan, sync state, and clear messages for paused Online features.
- Publish pricing and purchase UI only after backend enforcement is verified.

### Release acceptance checks
- App works offline after first successful load, including reload/restart.
- Local add/edit/delete succeeds without internet and consumes zero credits.
- When Online entitlement is absent, local operations still work and cloud/AI operations are rejected server-side.
- With entitlement restored, queued records sync exactly once and data remains consistent.
- HTML and APK versions behave the same.
- Expiry, zero balance, failed payment, retry, sign-out/sign-in, and shared-device scenarios pass without data loss or cross-account leakage.
- No production payment is enabled until all metering, expiry, refund, and pricing-margin decisions are approved.

## 7. Current feature-branch implementation status

The current feature branch adds the first runtime and database foundations:

- Generated-app data writes now commit to account-scoped IndexedDB first, then queue a retryable cloud upsert/delete.
- The existing `window.APPORA.data.list/save/remove` API is retained so generated app interfaces do not need a separate Offline/Online edition.
- A cached Supabase session can identify the previously signed-in account while offline; online cloud synchronization still verifies the user with Supabase Auth.
- Pending sync count and a manual sync method are exposed through `window.APPORA.status()` and `window.APPORA.sync()`.
- New generated and edited app prompts are updated to use the same local-first API.
- Migration 006 defines a private credit-grant/ledger foundation and atomic server-only grant/debit RPCs. It has not been applied to the live database, and no payment webhook or customer-facing wallet endpoint has been deployed.

### Known limits before public release

- The first successful load and sign-in still require internet access. The current Supabase JavaScript library is loaded from a CDN; a fully self-contained offline HTML package / offline cold-start path still needs a bundled client and dedicated tests.
- Existing saved apps are cloud-first until customers open/save an upgraded version generated with the new runtime. Existing cloud rows are not automatically copied to devices by this branch.
- The current sync layer is not yet credit-gated. It must not be represented as the final paid Online entitlement system until server-side entitlement checks and approved per-action credit costs are connected.
- The current cloud merge strategy protects pending local writes but does not yet implement full multi-device conflict resolution, tombstone retention, or an explicit account-switch/export experience.
- The migration and IndexedDB runtime require integration tests against a disposable Supabase environment and real HTML + Android WebView devices before merge/deployment.


## 8. Gemini generation cost measurement (before setting credit rates)

The current app uses `gemini-3.8-flash` for both first-time app generation and app edits. The current code reads `response.text` but does not record or persist the response usage metadata, so APPORA does not yet have measured per-operation token costs. Do not convert an assumed average into a customer credit charge.

For the Google Gemini 3.8 Flash Standard tier, the published reference rates are:
- Through 2026-12-31: USD $0.75 per 1 million input tokens and USD $3.75 per 1 million output tokens.
- Starting 2027-01-01: USD $1.50 per 1 million input tokens and USD $7.50 per 1 million output tokens.

These are model reference rates, not a verified statement of the billing tier or effective rate on APPORA's actual API project. Confirm the account's tier, region, discounts, taxes, and billed usage in Google AI Studio / Cloud billing before launch.

Before approving a fixed credit cost:
1. Capture the provider's usage metadata for each successful generation/edit: input/prompt tokens, output/candidate tokens, and thinking tokens if separately reported.
2. Store usage records server-side with operation type, model ID, timestamp, provider request ID where available, and user/app IDs. Never trust client-reported token counts.
3. Measure a representative sample of real shop, salon, restaurant, and service-business app prompts and edits. Report median, 90th percentile, and maximum observed token usage separately for generation and edit.
4. Convert actual USD spend to INR using the actual billing conversion and include taxes, hosting, retries, failed-response behavior, and a safety margin.
5. Set separate credit rates for generation and editing only after this measurement. Keep cloud sync/backup metering separate from Gemini token costs.

Until this measurement and server-side debit integration exist, no AI generation/edit credit rate is approved and no paid credit deduction should be enabled.


## 9. Token usage instrumentation added on the feature branch

The feature branch now includes:
- A new `public.ai_usage_events` migration (007) with row-level security. Customers can insert/read only their own usage rows; the configured APPORA admin email can read all rows.
- The Streamlit server records provider-reported prompt, output/candidate, thinking, and total token counts after successful Gemini generation and edit calls.
- Only model/operation/token counts and user/app identifiers are stored. Prompt text, generated HTML, API keys, and passwords are not stored in this metering table.
- Metering persistence failure is surfaced as a warning and does not discard a successfully generated app.
- This is measurement only. It does not grant, debit, or enforce credits.

Migration 007 is committed to the feature branch only and has not been applied to Supabase. Do not use the measurements for pricing until the migration is safely applied in a test environment, provider metadata is verified against real responses, and a representative sample has been collected.
