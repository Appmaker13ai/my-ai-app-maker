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