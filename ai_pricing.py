"""APPORA AI token-cost pricing policy.

This module calculates the customer credit price from verified Gemini Developer
API token usage. It deliberately does not debit credits; billing must call this
only from a trusted server-side settlement flow after successful app generation
or edit.
"""
from __future__ import annotations

from datetime import date
from decimal import Decimal, ROUND_CEILING
from typing import Any

MODEL_ID = "gemini-3.8-flash"
PRICING_VERSION = "gemini-3.8-flash-standard-paid-2026-12"
GROSS_MARGIN = Decimal("0.66")
COST_SHARE = Decimal("0.34")

# Conservative internal conversion buffer; this is not represented as a live FX quote.
USD_TO_INR_BILLING_RATE = Decimal("100.00")

# Lowest effective credit realization across the currently published plans:
# Yearly Business: ₹3,999 / (24,000 regular + 100 bonus) = about ₹0.1659.
# Round down to ₹0.16 so AI pricing remains conservative for every credit pack/plan.
CREDIT_VALUE_INR = Decimal("0.16")

# Gemini Developer API Standard, Paid tier. Output pricing includes thinking tokens.
# Google's published introductory rates end 2026-12-31; standard rates double 2027-01-01.
RATE_SCHEDULE = (
    {
        "starts": date(2026, 1, 1),
        "ends": date(2026, 12, 31),
        "input_usd_per_million": Decimal("0.75"),
        "output_usd_per_million": Decimal("3.75"),
        "version": "gemini-3.8-flash-standard-paid-intro",
    },
    {
        "starts": date(2027, 1, 1),
        "ends": None,
        "input_usd_per_million": Decimal("1.50"),
        "output_usd_per_million": Decimal("7.50"),
        "version": "gemini-3.8-flash-standard-paid-2027",
    },
)


def get_model_rates(on_date: date | None = None) -> dict[str, Any]:
    """Return the effective Standard Paid tier rate schedule for a date."""
    effective_date = on_date or date.today()
    for row in RATE_SCHEDULE:
        if effective_date >= row["starts"] and (
            row["ends"] is None or effective_date <= row["ends"]
        ):
            return row
    raise ValueError(f"No Gemini pricing schedule for {effective_date.isoformat()}")


def price_usage(
    prompt_tokens: int,
    candidate_tokens: int,
    thinking_tokens: int = 0,
    *,
    on_date: date | None = None,
) -> dict[str, Any]:
    """Calculate provider cost, target revenue, and whole Credits.

    Gemini bills output tokens at one output rate, including thinking tokens.
    The API metadata reports candidate and thinking counts separately, so they
    are added once to form billable output tokens.
    """
    values = (prompt_tokens, candidate_tokens, thinking_tokens)
    if any(isinstance(value, bool) or not isinstance(value, int) or value < 0 for value in values):
        raise ValueError("Token counts must be non-negative integers")

    rates = get_model_rates(on_date)
    million = Decimal("1000000")
    input_cost_usd = Decimal(prompt_tokens) * rates["input_usd_per_million"] / million
    output_tokens = candidate_tokens + thinking_tokens
    output_cost_usd = Decimal(output_tokens) * rates["output_usd_per_million"] / million
    provider_cost_usd = input_cost_usd + output_cost_usd
    provider_cost_inr = provider_cost_usd * USD_TO_INR_BILLING_RATE
    target_revenue_inr = provider_cost_inr / COST_SHARE
    credits = int((target_revenue_inr / CREDIT_VALUE_INR).to_integral_value(rounding=ROUND_CEILING))
    credits = max(1, credits) if provider_cost_usd > 0 else 0
    actual_credit_revenue_inr = Decimal(credits) * CREDIT_VALUE_INR
    gross_margin = (
        (actual_credit_revenue_inr - provider_cost_inr) / actual_credit_revenue_inr
        if actual_credit_revenue_inr > 0
        else Decimal("0")
    )

    return {
        "model_id": MODEL_ID,
        "pricing_version": rates["version"],
        "prompt_tokens": prompt_tokens,
        "candidate_tokens": candidate_tokens,
        "thinking_tokens": thinking_tokens,
        "billable_output_tokens": output_tokens,
        "provider_cost_usd": provider_cost_usd,
        "fx_rate_inr_per_usd": USD_TO_INR_BILLING_RATE,
        "provider_cost_inr": provider_cost_inr,
        "target_revenue_inr": target_revenue_inr,
        "credit_value_inr": CREDIT_VALUE_INR,
        "credits_to_charge": credits,
        "actual_credit_revenue_inr": actual_credit_revenue_inr,
        "gross_margin": gross_margin,
    }
