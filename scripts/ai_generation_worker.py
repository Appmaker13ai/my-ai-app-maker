import json
import os
import re
import sys
import time
from pathlib import Path
import requests
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from google import genai
from ai_pricing import price_usage
from appora_cloud_support import inject_appora_cloud_support

BASE = "https://gamffvewzbxexsdqwlda.supabase.co/functions/v1"
JOB_ID = os.environ["JOB_ID"]
RUN_ID = os.environ["RUN_ID"]
GH_TOKEN = os.environ["GH_TOKEN"]
GEMINI_API_KEY = os.environ["GEMINI_API_KEY"]
HEADERS = {"x-github-token": GH_TOKEN, "x-github-run-id": RUN_ID, "Content-Type": "application/json"}

def post(path, payload, timeout=90):
    response = requests.post(f"{BASE}/{path}", headers=HEADERS, json=payload, timeout=timeout)
    try:
        data = response.json()
    except Exception:
        data = {}
    if not response.ok:
        raise RuntimeError(f"{path} returned HTTP {response.status_code}: {data.get('error','request failed')}")
    return data

def extract_html(text):
    raw = str(text or "").strip()
    raw = re.sub(r"^\s*```(?:html)?\s*", "", raw, flags=re.IGNORECASE)
    raw = re.sub(r"\s*```\s*$", "", raw)
    match = re.search(r"<!DOCTYPE\s+html\b.*?</html\s*>", raw, re.IGNORECASE | re.DOTALL)
    if not match:
        raise RuntimeError("incomplete_html_response")
    html = match.group(0).strip()
    for pattern in (r"<head\b", r"<body\b", r"</body\s*>", r"</html\s*>\s*$"):
        if not re.search(pattern, html, re.IGNORECASE):
            raise RuntimeError("invalid_html_document")
    return html

def transient(error):
    code = getattr(error, "code", None) or getattr(error, "status_code", None)
    try:
        code = int(code)
    except (TypeError, ValueError):
        code = None
    message = str(error).lower()
    return code == 429 or (code is not None and 500 <= code <= 599) or any(
        x in message for x in ("429", "resource_exhausted", "rate limit", "quota", "503", "502", "500", "504", "deadline exceeded", "timed out", "timeout", "connection reset", "connection error", "temporarily unavailable", "service unavailable")
    )

def main():
    job = post("claim-ai-generation", {"job_id": JOB_ID})
    client = genai.Client(api_key=GEMINI_API_KEY)
    response = None
    for attempt in range(2):
        try:
            response = client.models.generate_content(
                model="gemini-3.8-flash",
                contents=job["prompt"],
                config={"max_output_tokens": 32768},
            )
            break
        except Exception as exc:
            if attempt == 0 and transient(exc):
                time.sleep(8)
                continue
            raise
    html = extract_html(getattr(response, "text", ""))
    html = inject_appora_cloud_support(
        html,
        job["appora_app_id"],
        job["app_name"],
        supabase_url=job["supabase_url"],
        publishable_key=job["supabase_publishable_key"],
    )
    usage = getattr(response, "usage_metadata", None)
    if usage is None:
        # Missing provider usage metadata: charge the original estimate (half of the 2x safety reserve),
        # rather than charging the customer for the unused safety buffer.
        actual = max(1, int(job["reserved_credits"]) // 2)
        details = {
            "model_id": "gemini-3.8-flash",
            "pricing_version": "usage-metadata-missing-full-reservation",
            "usage_metadata_missing": True,
        }
    else:
        prompt_tokens = int(getattr(usage, "prompt_token_count", 0) or 0)
        candidate_tokens = int(getattr(usage, "candidates_token_count", 0) or 0)
        thinking_tokens = int(getattr(usage, "thoughts_token_count", 0) or 0)
        quote = price_usage(prompt_tokens, candidate_tokens, thinking_tokens)
        actual = int(quote["credits_to_charge"])
        details = {
            "model_id": quote["model_id"],
            "pricing_version": quote["pricing_version"],
            "prompt_tokens": prompt_tokens,
            "candidate_tokens": candidate_tokens,
            "thinking_tokens": thinking_tokens,
            "provider_cost_usd": str(quote["provider_cost_usd"]),
            "provider_cost_inr": str(quote["provider_cost_inr"]),
            "gross_margin": str(quote["gross_margin"]),
        }
    if actual > int(job["reserved_credits"]):
        raise RuntimeError("actual_usage_exceeded_reservation")
    details.update({
        "user_id": job["user_id"],
        "appora_app_id": job["appora_app_id"],
        "operation_type": "generate",
    })
    result = post("complete-ai-generation", {
        "job_id": JOB_ID,
        "html_content": html,
        "actual_credits": actual,
        "usage_metadata": details,
    }, timeout=120)
    if not result.get("ok") or not result.get("app_id"):
        raise RuntimeError("atomic_app_save_or_credit_settlement_not_confirmed")
    print("APPORA AI generation completed and saved. Job status: succeeded.")

if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        # Send only a short technical code; never log the user's prompt or generated HTML.
        code = "provider_temporary_failure" if transient(exc) else str(exc).split(":", 1)[0][:80]
        try:
            post("fail-ai-generation", {"job_id": JOB_ID, "error_code": code}, timeout=60)
        except Exception:
            pass
        print(f"APPORA AI generation failed safely ({type(exc).__name__}).")
        sys.exit(1)
