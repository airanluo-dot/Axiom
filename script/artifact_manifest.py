#!/usr/bin/env python3
"""Describe the real signed product and both installers without assuming acceptance."""
import json
from pathlib import Path
import platform
import subprocess

from bundle_formula_model import verify_bundle
from distribution import (CHECKSUMS, MANIFEST, bundle_tree, checksum, checksum_text, git_head,
                          read_json, records, require, validate_source)
from installed_docs import verify as verify_guides
from release_gate import source_fingerprint
from version import ROOT, version


def signature_state(app):
    subprocess.run(['codesign', '--verify', '--deep', '--strict', str(app)], check=True, timeout=150)
    details = subprocess.run(['codesign', '-d', '--verbose=4', str(app)], check=True,
                             capture_output=True, text=True, timeout=60).stderr
    if 'Signature=adhoc' in details:
        kind = 'ad-hoc'
    elif 'Authority=Developer ID Application:' in details:
        kind = 'developer-id'
    else:
        kind = 'other-verified-signature'
    # A false result means no validated local ticket. It does not imply that
    # an external service was consulted or rejected this build.
    validation = subprocess.run(['xcrun', 'stapler', 'validate', str(app)],
                                capture_output=True, text=True, timeout=120)
    return kind, validation.returncode == 0


def verify_libraries(app):
    third_party = app / 'Contents/Resources/ThirdParty'
    receipt = read_json(third_party / 'BundledMathReceipt.json')
    lock = read_json(ROOT / 'ThirdParty/native-math.lock.json')
    require(read_json(third_party / 'native-math.lock.json') == lock,
            'Native dependency versions differ from the checked-in lock')
    libraries = receipt['libraries']
    expected = [item['name'] for item in lock['libraries'] if item['linkage'] == 'shared']
    require(receipt['architecture'] == 'arm64' and len(libraries) == len(expected),
            'Unexpected native library inventory')
    found = set()
    for row in libraries:
        relative = Path(row['path'])
        require(relative.parent.as_posix() == 'Contents/Frameworks' and relative.suffix == '.dylib'
                and relative.name not in found, 'Invalid or duplicate bundled library path')
        found.add(relative.name)
        require(checksum(app / relative) == row['sha256'], 'Bundled library changed: ' + relative.name)
    for name in expected:
        require(sum(file.startswith('lib' + name + '.') for file in found) == 1,
                'Missing or duplicated native library: ' + name)
    for item in lock['libraries']:
        require(checksum(third_party / 'Sources' / item['archive']) == item['sha256'],
                'Bundled corresponding source changed: ' + item['name'])
    return receipt


def main():
    require(platform.system() == 'Darwin' and platform.machine() == 'arm64',
            'A native ARM64 Mac build is required')
    v = version()
    directory = ROOT / 'dist'
    app = directory / 'Axiom.app'
    items = records(directory, v)
    require((directory / CHECKSUMS).read_bytes() == checksum_text(items).encode('ascii'),
            'Installer SHA-256 mismatch at packaging')
    signature, notarized = signature_state(app)
    resources = app / 'Contents/Resources'
    guides = verify_guides(resources)
    native_receipt = verify_libraries(app)
    capabilities = json.loads(subprocess.check_output([str(app / 'Contents/Helpers/axiom'), 'capabilities'],
                                                    text=True, timeout=60))
    require(capabilities['version'] == v['semver'], 'Packaged helper and source versions differ')
    formula_lock = read_json(ROOT / 'ThirdParty/formula-model-probe.lock.json')
    formula_receipt = verify_bundle(resources / 'FormulaRecognition', formula_lock)
    data = {
        'schemaVersion': 2, 'target': v['tag'], 'title': v['title'], 'channel': v['channel'],
        'release': v['semver'], 'build': v['build'], 'architecture': platform.machine(),
        'commit': git_head(), 'sourceFingerprint': source_fingerprint(),
        'sdk': subprocess.check_output(['xcrun', '--sdk', 'macosx', '--show-sdk-version'], text=True).strip(),
        'swift': subprocess.check_output(['swift', '--version'], text=True).strip(),
        'applicationTree': bundle_tree(app), 'offlineGuides': guides,
        'nativeMath': capabilities['nativeMath'], 'nativeDependencies': native_receipt,
        'offlineFormulaModel': formula_receipt, 'signature': signature, 'notarized': notarized,
        'notarizationCheck': 'validated-staple' if notarized else 'no-verified-staple',
        'physicalMacAcceptance': 'not-established-by-this-script', 'files': items
    }
    validate_source(data, v, git_head(), source_fingerprint())
    (directory / MANIFEST).write_text(json.dumps(data, indent=2) + '\n')


if __name__ == '__main__':
    main()
