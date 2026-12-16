# APPORA AI approved top-up pricing and expiry addendum

**Status:** Product decision approved on 2026-12-16. This addendum supersedes the older top-up prices and 12-month validity stated in earlier policy drafts. It is not a live payment implementation.

## Approved top-up packs

| Pack | Credits | Price |
|---|---:|---:|
| Mini | 20 | ₹9 |
| Starter | 50 | ₹19 |
| Smart | 100 | ₹49 |

All top-up packs have a maximum price of ₹49.

## Approved validity rule

At the time a top-up is successfully paid and granted, calculate its expiry using the trusted server timestamp:

- If the customer has an active **monthly** subscription, expiry is the later of:
  1. the monthly subscription's verified current-period end timestamp; or
  2. the top-up purchase/grant timestamp plus 7 days.
- If the customer has no active monthly subscription, expiry is the top-up purchase/grant timestamp plus 7 days.

In formula form:

`topup_expires_at = max(monthly_period_end, topup_granted_at + 7 days)`

when an active monthly subscription exists; otherwise:

`topup_expires_at = topup_granted_at + 7 days`

Examples:
- Monthly plan has 30 days remaining: top-up expires with the monthly period.
- Monthly plan has 2 days remaining: top-up remains valid for 7 days from purchase.
- No active monthly plan: top-up remains valid for 7 days from purchase.

Use a server-generated UTC timestamp and store the resulting absolute `expires_at` on the individual credit grant. Do not calculate expiry from a client clock. The normal credit-ledger expiry process should expire only the unused remainder of that top-up grant.

## Scope and safeguards

- This rule explicitly defines active **monthly** subscriptions. Do not assume yearly-plan behavior from this document; confirm it as a separate product decision before implementing yearly subscription interactions.
- A subscription period end must come from a verified payment-provider subscription record, not a client-supplied date.
- Payment must be verified before creating the credit grant.
- Each top-up grant must be idempotent so payment retries cannot grant credits twice.
- This is an expiry rule for top-up credits only. It does not by itself define subscription-credit expiry or rollover.
- Never delete customer app data when top-up credits expire.
- Keep Production payment activation disabled until the payment webhook, subscription state source, server-side grant path, and expiry tests are implemented and verified.

## Implementation status

The current APPORA wallet migration provides a private credit-grant table with an `expires_at` field and an expiry-aware debit routine. However, APPORA does not yet have a verified payment webhook / top-up purchase flow or an authoritative monthly-subscription period-end record connected to that grant path. Therefore these approved prices and expiry calculations are documented for the Staging implementation, but are **not yet active in the customer website or payment system**.
