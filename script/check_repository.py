#!/usr/bin/env python3
import json
import pathlib
import re
import sys
sys.path.insert(0, str(pathlib.Path(__file__).parent))
from version import ROOT, version
from sync_schemas import synchronize
from verify_swiftmath import verify as verify_swiftmath

v = version()
synchronize(check=True)
verify_swiftmath()
required = ['Package.swift', 'AGENTS.md', 'Schema/workspace.schema.json', 'Schema/function-plugin.schema.json', 'Docs/ProductRequirements.md', 'Docs/Coverage.json', 'Docs/AgentAPI.md', 'Docs/Acceptance.md', 'Docs/DevelopmentProgress.md', 'ThirdParty/native-math.lock.json']
for name in required:
    if not (ROOT / name).is_file(): raise SystemExit('Required project file missing: ' + name)
products = re.findall(r'\.executable\(name:\s*"([^"]+)"', (ROOT / 'Package.swift').read_text())
if len({name.casefold() for name in products}) != len(products):
    raise SystemExit('SwiftPM executable product names collide on a case-insensitive macOS filesystem')
for file in (ROOT / 'Sources').rglob('*.swift'):
    text = file.read_text()
    if re.search(r'\b(import\s+(?:WebKit|Electron)|WKWebView|UIWebView)\b', text):
        raise SystemExit('Non-native UI dependency: ' + str(file))
for file in (ROOT / 'Schema').glob('*.json'): json.loads(file.read_text())
coverage = json.loads((ROOT / 'Docs/Coverage.json').read_text())
ids = [item['id'] for item in coverage['requirements']]
assert len(ids) == len(set(ids)) and len(ids) > 100
assert coverage['target'] == v['tag']
assert coverage['developmentCheckpoint']['build'] == v['build'], 'Continuation coverage build differs from the canonical version'
assert all(item['acceptance'] in ['pending', 'passed', 'failed'] for item in coverage['requirements'])
assert not any(item['acceptance'] == 'passed' and not item['evidence'] for item in coverage['requirements'])
print(f"Repository metadata valid; {len(ids)} requirements recorded for {v['tag']}. This is not functional acceptance.")

