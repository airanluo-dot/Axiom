"""Optional integrity checks for historical evidence. Not imported by publication."""
import json
import pathlib
import re

from distribution import checksum, regular, require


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
