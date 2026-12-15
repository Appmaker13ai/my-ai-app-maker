from pathlib import Path
import re
import subprocess
import tempfile

source = Path('app.py').read_text(encoding='utf-8')
match = re.search(r'support_script = """(.*?)"""\.replace\("__APPORA_CONFIG__", config\)', source, re.S)
assert match, 'APPORA injected support script was not found'
script_match = re.search(r'<script>(.*?)</script>', match.group(1), re.S)
assert script_match, 'APPORA inline JavaScript was not found'
javascript = script_match.group(1).replace('__APPORA_CONFIG__', '{}')

required_contract = [
    'indexedDB.open(DB_NAME, DB_VERSION)',
    'const OUTBOX = "outbox"',
    'async function syncPending(userId)',
    'data: {',
    'save: async (recordKey, recordData)',
    'remove: async (recordKey)',
    'getSession()',
    'status: async () =>',
    'sync: async () =>',
]
for item in required_contract:
    assert item in source or item in javascript, f'Missing offline-first contract: {item}'

with tempfile.NamedTemporaryFile('w', suffix='.js', encoding='utf-8', delete=False) as handle:
    handle.write(javascript)
    temp_path = handle.name
try:
    subprocess.run(['node', '--check', temp_path], check=True)
finally:
    Path(temp_path).unlink(missing_ok=True)

print('APPORA offline-first runtime JavaScript syntax and contract checks passed.')
# Gemini usage metering contract: measurement only, never credit debit.
assert 'def record_gemini_usage(response, user_id, operation_type, appora_app_id=None):' in source
assert 'getattr(response, "usage_metadata", None)' in source
assert '"prompt_tokens"' in source
assert '"output_tokens"' in source
assert '"thinking_tokens"' in source
assert '"total_tokens"' in source
assert 'record_gemini_usage(' in source
assert 'consume_credits(' not in source
print('APPORA Gemini usage measurement contract checks passed.')
