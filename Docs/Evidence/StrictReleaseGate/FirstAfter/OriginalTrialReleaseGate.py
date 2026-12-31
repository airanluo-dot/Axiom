#!/usr/bin/env python3
"""Verify the publication policy, source-bound installers and version history."""
import argparse
import hashlib
import json
import re
import pathlib
import sys
sys.path.insert(0, str(pathlib.Path(__file__).parent))
from version import ROOT, version
from installed_docs import source_files as guide_sources
from distribution import (MANIFEST, CHECKSUMS, check_inspection, checksum, git_head,
                          read_json, regular, require, validate_source, verify_payload)
from coverage_validation import CoverageValidationError, validate_coverage
from release_history import ReleaseHistoryError, canonical_tag, inspect_repository_history, validate_notes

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

ACCEPTANCE_CATEGORIES = ('nativeBuild', 'mathematicalTests', 'interfaces', 'physicalMac',
                         'accessibility', 'performance', 'shortcutsDiscovery', 'offline')


def check_attachment(item, root):
    require(isinstance(item, dict), 'An acceptance attachment must be an object')
    name, digest = item.get('record'), item.get('sha256')
    require(isinstance(name, str) and name and not pathlib.Path(name).is_absolute()
            and '..' not in pathlib.Path(name).parts, 'Expected a local acceptance record')
    require(isinstance(digest, str) and re.fullmatch('[0-9a-f]{64}', digest), 'Missing evidence digest: ' + name)
    file = regular(root / name)
    require(file.resolve(strict=True).is_relative_to(root.resolve()) and file.stat().st_size > 0
            and checksum(file) == digest, 'Missing or changed acceptance record: ' + name)


def check_acceptance(evidence, candidate, fingerprint, root):
    require(evidence.get('sourceFingerprint') == fingerprint, 'Evidence belongs to different source')
    require(evidence.get('target') == candidate['tag'] and type(evidence.get('build')) is int
            and evidence['build'] == candidate['build'], 'Evidence version mismatch')
    verified = set()
    for category in ACCEPTANCE_CATEGORIES:
        section = evidence.get(category)
        require(isinstance(section, dict) and section.get('status') == 'passed',
                'Missing passing acceptance: ' + category)
        records = section.get('evidence')
        require(isinstance(records, list) and records, 'Missing evidence: ' + category)
        for record in records:
            key = json.dumps(record, sort_keys=True)
            if key not in verified:
                check_attachment(record, root)
                verified.add(key)
    machine = evidence['physicalMac'].get('environment')
    require(isinstance(machine, dict) and machine.get('architecture') == 'arm64'
            and isinstance(machine.get('model'), str) and machine['model'].strip()
            and 'virtual' not in machine['model'].casefold()
            and str(machine.get('macOS', '')).split('.')[0] == '27'
            and machine.get('physicalHardware') is True,
            'The physical acceptance record requires a real ARM64 Mac running macOS 27')


def check_feature_records(coverage, candidate, fingerprint, root):
    require(coverage.get('target') == candidate['tag']
            and coverage.get('developmentCheckpoint', {}).get('build') == candidate['build'],
            'Coverage belongs to a different version or build')
    # Retain old diagnostics, but do not accept an old failure or unrelated
    # passing screenshot as the only evidence for a new release.
    checked = set()
    for row in coverage['requirements']:
        records = [item for item in row['evidence'] if isinstance(item, dict)
                   and item.get('acceptance') == 'passed' and item.get('sourceFingerprint') == fingerprint
                   and type(item.get('build')) is int and item['build'] == candidate['build']
                   and isinstance(item.get('scope'), str) and item['scope'].strip()]
        require(records, 'Missing final source-specific acceptance: ' + row['id'])
        for item in records:
            key = json.dumps([item.get('record'), item.get('sha256')])
            if key not in checked:
                check_attachment(item, root)
                checked.add(key)


def check_distribution(directory, receipt_path, candidate, commit, fingerprint):
    manifest = read_json(directory / MANIFEST)
    validate_source(manifest, candidate, commit, fingerprint)
    verify_payload(directory, candidate, manifest)
    report = read_json(receipt_path)
    check_inspection(report, manifest, directory / MANIFEST, directory / CHECKSUMS)
    return manifest


TRIAL_TAG = 'v0.1.0-beta.1'


def release_policy(candidate):
    """Only the first public trial has advisory feature and physical sign-off."""
    tag = canonical_tag(candidate)
    require(candidate['tag'] == tag and candidate['semver'] == tag[1:]
            and candidate['channel'] == ('beta' if candidate['prerelease'] else 'stable'),
            'Release identity does not match the canonical version')
    return 'beta-trial' if tag == TRIAL_TAG else 'full-acceptance'


def check_scope(candidate, fingerprint, root):
    policy = release_policy(candidate)
    if policy == 'beta-trial':
        return policy
    coverage = json.loads((root / 'Docs/Coverage.json').read_text())
    try:
        validate_coverage(coverage, json.loads((root / 'Docs/CoverageBaseline.json').read_text()))
    except CoverageValidationError as error:
        raise ValueError('Invalid coverage: ' + str(error)) from error
    incomplete = [row['id'] for row in coverage['requirements']
                  if row['implementation'] != 'complete' or row['acceptance'] != 'passed' or not row['evidence']]
    require(not incomplete, 'Full scope lacks acceptance evidence: ' + ', '.join(incomplete))
    evidence = root / 'Docs/AcceptanceEvidence.json'
    require(evidence.is_file(), 'No native/physical acceptance evidence')
    check_acceptance(read_json(evidence), candidate, fingerprint, root)
    check_feature_records(coverage, candidate, fingerprint, root)
    return policy


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--fingerprint', action='store_true')
    mode.add_argument('--policy', action='store_true', help='Print the canonical release policy without certifying a build')
    parser.add_argument('--release-history', type=pathlib.Path)
    args = parser.parse_args()
    if args.fingerprint:
        print(source_fingerprint())
        return
    v = version()
    if args.policy:
        print(release_policy(v))
        return
    try:
        fingerprint = source_fingerprint()
        commit = git_head()
        policy = check_scope(v, fingerprint, ROOT)
        manifest = check_distribution(ROOT / 'dist', ROOT / 'artifacts/distribution/Inspection.json',
                                      v, commit, fingerprint)
        notes = regular(ROOT / 'Docs/ReleaseNotes' / (v['tag'] + '.md'))
        body = notes.read_text()
        require(len(body.strip()) > 100 and 'UNRELEASED' not in body.upper(), 'Missing or draft release notes')
        require(v['title'] in body and v['title'] in (ROOT / 'CHANGELOG.md').read_text(),
                'Changelog and release notes must identify this release')
        require(manifest['signature'] in body and manifest['notarizationCheck'] in body,
                'Release notes must disclose the measured signature and ticket status')
    except (OSError, ValueError, KeyError, TypeError) as error:
        raise SystemExit('Release blocked: ' + str(error))
    try:
        history = inspect_repository_history(args.release_history or ROOT / 'artifacts/release-history.json',
                                             candidate=v)
        validate_notes(body, history)
    except (ReleaseHistoryError, OSError, ValueError) as error:
        raise SystemExit('Release blocked: invalid version history or note baseline: ' + str(error))
    history.update(releaseGatePassed=True, policy=policy,
                   fullReleaseGatePassed=policy == 'full-acceptance',
                   featureAndPhysicalAcceptanceRequired=policy == 'full-acceptance',
                   releaseNotes=str(notes.relative_to(ROOT)), releaseNotesSHA256=checksum(notes),
                   sourceFingerprint=fingerprint, manifestSHA256=checksum(ROOT / 'dist' / MANIFEST),
                   scope=('Version history, source-bound ARM64 installers, checksums, signing disclosures and notes. '
                          + ('Feature and physical acceptance remain separate from the trial.'
                             if policy == 'beta-trial' else 'Full source-specific acceptance records checked.')))
    (ROOT / 'artifacts').mkdir(exist_ok=True)
    (ROOT / 'artifacts/ReleaseHistoryValidation.json').write_text(json.dumps(history, indent=2) + '\n')
    print('Publication checks passed for ' + v['tag'] + ' (' + policy + ')')


if __name__ == '__main__':
    main()
