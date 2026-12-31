#!/usr/bin/env python3
"""A release cannot be created from incomplete scope or unverified artifacts."""
import argparse
import hashlib
import json
import pathlib
import sys
sys.path.insert(0, str(pathlib.Path(__file__).parent))
from version import ROOT, version
from installed_docs import source_files as guide_sources
from coverage_validation import CoverageValidationError, validate_coverage
from release_history import ReleaseHistoryError, inspect_repository_history, validate_notes

def source_fingerprint():
    digest = hashlib.sha256()
    files = [ROOT/'Package.swift', ROOT/'Package.resolved', ROOT/'Docs/CoverageBaseline.json']
    files.extend(guide_sources(ROOT))
    for directory in ['Sources', 'Tests', 'Axiom.xcodeproj', 'script', 'Schema',
                      'ThirdParty', 'Vendor', '.github/workflows', 'Docs/ValidationCases']:
        files.extend(file for file in (ROOT/directory).rglob('*') if file.is_file() and '__pycache__' not in file.parts)
    files = sorted(set(files))
    for file in files:
        if file.is_file(): digest.update(str(file.relative_to(ROOT)).encode()+b'\0'+file.read_bytes()+b'\0')
    return digest.hexdigest()

def main():
    p=argparse.ArgumentParser();p.add_argument('--fingerprint',action='store_true');p.add_argument('--release-history',type=pathlib.Path);args=p.parse_args()
    if args.fingerprint: print(source_fingerprint()); return
    v=version(); coverage=json.loads((ROOT/'Docs/Coverage.json').read_text())
    try:
        validate_coverage(coverage, json.loads((ROOT/'Docs/CoverageBaseline.json').read_text()))
    except CoverageValidationError as error:
        raise SystemExit('Release blocked: invalid coverage: ' + str(error))
    incomplete=[x['id'] for x in coverage['requirements'] if x['implementation']!='complete' or x['acceptance']!='passed' or not x['evidence']]
    if incomplete: raise SystemExit('Release blocked: full scope lacks acceptance evidence: '+', '.join(incomplete))
    evidence_file=ROOT/'Docs/AcceptanceEvidence.json'
    if not evidence_file.exists():raise SystemExit('Release blocked: no native/physical acceptance evidence')
    evidence=json.loads(evidence_file.read_text())
    assert evidence['sourceFingerprint']==source_fingerprint(), 'Evidence belongs to different source'
    assert evidence['target']==v['tag'], 'Evidence version mismatch'
    for key in ['nativeBuild','mathematicalTests','interfaces','physicalMac','accessibility','performance','shortcutsDiscovery','offline']:
        assert evidence[key]['status']=='passed' and evidence[key]['evidence'], 'Missing evidence: '+key
    manifest=json.loads((ROOT/'dist/BuildManifest.json').read_text())
    assert manifest['release']==v['semver'] and manifest['build']==v['build']
    assert {pathlib.Path(x['name']).suffix for x in manifest['files']} >= {'.dmg','.zip'}
    for artifact in manifest['files']:
        path=ROOT/'dist'/artifact['name'];assert path.stat().st_size==artifact['bytes']
        assert hashlib.sha256(path.read_bytes()).hexdigest()==artifact['sha256']
    notes=ROOT/'Docs/ReleaseNotes'/f"{v['tag']}.md"
    assert notes.is_file() and len(notes.read_text().strip())>100, 'Missing accurate release notes'
    assert 'UNRELEASED' not in notes.read_text(), 'Release notes remain a draft'
    try:
        history=inspect_repository_history(args.release_history or ROOT/'artifacts/release-history.json',candidate=v)
        validate_notes(notes.read_text(),history)
    except (ReleaseHistoryError,OSError,ValueError) as error:
        raise SystemExit('Release blocked: invalid version history or note baseline: '+str(error))
    history.update(fullReleaseGatePassed=True,releaseNotes=str(notes.relative_to(ROOT)),
                   scope='Full existing release gates plus history and note-baseline checks; native/physical execution remains in its separate source-bound evidence.')
    (ROOT/'artifacts').mkdir(exist_ok=True)
    (ROOT/'artifacts/ReleaseHistoryValidation.json').write_text(json.dumps(history,indent=2)+'\n')
    print('Full acceptance and artifact gate passed for '+v['tag'])

if __name__=='__main__':main()

