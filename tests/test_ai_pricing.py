from datetime import date
from decimal import Decimal
import unittest

from ai_pricing import get_model_rates, price_usage


class TestGeminiPricingSchedule(unittest.TestCase):
    def test_intro_rates_apply_through_2026(self):
        rates = get_model_rates(date(2026, 12, 31))
        self.assertEqual(rates["input_usd_per_million"], Decimal("0.75"))
        self.assertEqual(rates["output_usd_per_million"], Decimal("3.75"))
        self.assertEqual(rates["version"], "gemini-3.8-flash-standard-paid-intro")

    def test_2027_standard_paid_rates_are_double(self):
        rates = get_model_rates(date(2027, 1, 1))
        self.assertEqual(rates["input_usd_per_million"], Decimal("1.50"))
        self.assertEqual(rates["output_usd_per_million"], Decimal("7.50"))
        self.assertEqual(
            rates["input_usd_per_million"],
            get_model_rates(date(2026, 12, 31))["input_usd_per_million"] * 2,
        )
        self.assertEqual(
            rates["output_usd_per_million"],
            get_model_rates(date(2026, 12, 31))["output_usd_per_million"] * 2,
        )

    def test_same_tracker_usage_doubles_cost_and_recalculates_credits(self):
        usage = (995, 14613, 1314)
        old = price_usage(*usage, on_date=date(2026, 12, 31))
        new = price_usage(*usage, on_date=date(2027, 1, 1))
        self.assertEqual(old["provider_cost_inr"], Decimal("6.0472500"))
        self.assertEqual(new["provider_cost_inr"], Decimal("12.094500"))
        self.assertEqual(new["provider_cost_inr"], old["provider_cost_inr"] * 2)
        self.assertEqual(old["credits_to_charge"], 112)
        self.assertEqual(new["credits_to_charge"], 223)
        self.assertGreaterEqual(new["gross_margin"], Decimal("0.66"))

    def test_thinking_tokens_are_included_once_as_output(self):
        result = price_usage(100, 200, 50, on_date=date(2027, 1, 1))
        self.assertEqual(result["billable_output_tokens"], 250)

    def test_zero_usage_charges_zero_credits(self):
        result = price_usage(0, 0, 0, on_date=date(2027, 1, 1))
        self.assertEqual(result["credits_to_charge"], 0)

    def test_negative_tokens_are_rejected(self):
        with self.assertRaises(ValueError):
            price_usage(-1, 0, 0, on_date=date(2027, 1, 1))


if __name__ == "__main__":
    unittest.main()
