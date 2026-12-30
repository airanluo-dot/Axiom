#!/usr/bin/env python3
"""Describe actual artifacts; do not infer notarization or manual acceptance."""
import hashlib
import json
import pathlib
import subprocess
import sys
sys.path.insert(0, str(pathlib.Path(__file__).parent))
from version import ROOT, version
from release_gate import source_fingerprint
from bundle_formula_model import verify_bundle

v = version()
files = []
prefix = f"Axiom-{v['semver']}-macos-arm64"
for extension in ('.dmg', '.zip'):
    path = ROOT / 'dist' / (prefix + extension)
    files.append({"name": path.name, "bytes": path.stat().st_size, "sha256": hashlib.sha256(path.read_bytes()).hexdigest()})
app = ROOT / 'dist/Axiom.app'
subprocess.run(['codesign', '--verify', '--deep', '--strict', str(app)], check=True)
signature_details = subprocess.run(['codesign', '-d', '--verbose=4', str(app)], check=True, capture_output=True, text=True).stderr
signature = 'ad-hoc' if 'Signature=adhoc' in signature_details else ('developer-id' if 'Authority=Developer ID Application:' in signature_details else 'other-verified-signature')
notarized = subprocess.run(['xcrun', 'stapler', 'validate', str(app)], capture_output=True, text=True).returncode == 0
native_receipt = json.loads((app/'Contents/Resources/ThirdParty/BundledMathReceipt.json').read_text())
for library in native_receipt['libraries']:
    assert hashlib.sha256((app/library['path']).read_bytes()).hexdigest() == library['sha256'], 'Bundled native library changed after relocation receipt'
capabilities = json.loads(subprocess.check_output([str(app/'Contents/Helpers/axiom'), 'capabilities'], text=True))
formula_lock = json.loads((ROOT/'ThirdParty/formula-model-probe.lock.json').read_text())
formula_receipt = verify_bundle(app/'Contents/Resources/FormulaRecognition', formula_lock)
data = {
    "release": v["semver"], "build": v["build"],
    "commit": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip(),
    "sdk": subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-version"], text=True).strip(),
    "swift": subprocess.check_output(["swift", "--version"], text=True).strip(),
    "sourceFingerprint": source_fingerprint(),
    "nativeMath": capabilities['nativeMath'],
    "nativeDependencies": native_receipt,
    "offlineFormulaModel": formula_receipt,
    "signature": signature,
    "notarized": notarized,
    "physicalMacAcceptance": "not-established-by-this-script", "files": files
}
(ROOT / "dist/BuildManifest.json").write_text(json.dumps(data, indent=2) + "\n")

