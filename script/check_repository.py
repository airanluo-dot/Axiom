#!/usr/bin/env python3
import json
import pathlib
import re
import sys
sys.path.insert(0, str(pathlib.Path(__file__).parent))
from version import ROOT, version
from installed_docs import materialize as offline_library
from sync_schemas import synchronize
from verify_swiftmath import verify as verify_swiftmath
from coverage_validation import CoverageValidationError, validate_coverage

v = version()
synchronize(check=True)
verify_swiftmath()
offline_library()
required = ['Package.swift', 'AGENTS.md', 'Schema/workspace.schema.json', 'Schema/function-plugin.schema.json', 'Docs/ProductRequirements.md', 'Docs/Coverage.json', 'Docs/CoverageBaseline.json', 'Docs/AgentAPI.md', 'Docs/Acceptance.md', 'Docs/DevelopmentProgress.md', 'ThirdParty/native-math.lock.json']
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
try:
    validate_coverage(coverage, json.loads((ROOT / 'Docs/CoverageBaseline.json').read_text()))
except CoverageValidationError as error:
    raise SystemExit('Invalid coverage: ' + str(error))
ids = [item['id'] for item in coverage['requirements']]
if coverage.get('target') != v['tag']:
    raise SystemExit('Coverage target differs from the canonical version')
build = coverage.get('developmentCheckpoint', {}).get('build')
if type(build) is not int or build != v['build']:
    raise SystemExit('Continuation coverage build differs from the canonical version')
print(f"Repository metadata valid; {len(ids)} requirements recorded for {v['tag']}. This is not functional acceptance.")

