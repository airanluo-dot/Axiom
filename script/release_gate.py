#!/usr/bin/env python3
"""Verify the publication policy, source-bound installers and version history."""
import argparse
import hashlib
import json
import pathlib
import sys
sys.path.insert(0, str(pathlib.Path(__file__).parent))
from version import ROOT, version
from installed_docs import source_files as guide_sources
from distribution import (MANIFEST, CHECKSUMS, check_inspection, checksum, git_head,
                          read_json, regular, require, validate_source, verify_payload)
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

def check_distribution(directory, receipt_path, candidate, commit, fingerprint):
    manifest = read_json(directory / MANIFEST)
    validate_source(manifest, candidate, commit, fingerprint)
    verify_payload(directory, candidate, manifest)
    report = read_json(receipt_path)
    check_inspection(report, manifest, directory / MANIFEST, directory / CHECKSUMS)
    return manifest


def release_policy(candidate):
    """Both channels use the same package and identity checks."""
    tag = canonical_tag(candidate)
    require(candidate['tag'] == tag and candidate['semver'] == tag[1:]
            and candidate['channel'] == ('beta' if candidate['prerelease'] else 'stable'),
            'Release identity does not match the canonical version')
    return 'distribution'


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
        policy = release_policy(v)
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
                   fullReleaseGatePassed=False,
                   featureAndPhysicalAcceptanceRequired=False,
                   releaseNotes=str(notes.relative_to(ROOT)), releaseNotesSHA256=checksum(notes),
                   sourceFingerprint=fingerprint, manifestSHA256=checksum(ROOT / 'dist' / MANIFEST),
                   scope='Version history, source-bound ARM64 packages, checksums, signing disclosures and notes.')
    (ROOT / 'artifacts').mkdir(exist_ok=True)
    (ROOT / 'artifacts/ReleaseHistoryValidation.json').write_text(json.dumps(history, indent=2) + '\n')
    print('Publication checks passed for ' + v['tag'] + ' (' + policy + ')')


if __name__ == '__main__':
    main()
