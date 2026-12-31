#!/usr/bin/env python3
"""Preserve actual reports for this CI run after a native test process traps.

This is build-time evidence collection, never an Axiom product dependency.
The original reports are copied unchanged. Missing reports are not a pass.
"""
import argparse
import datetime
import hashlib
import json
import pathlib


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--since', type=pathlib.Path, required=True,
                        help='File whose modification time records this job start')
    parser.add_argument('--output', type=pathlib.Path, default=pathlib.Path('artifacts/native-crashes'))
    args = parser.parse_args()
    started = args.since.stat().st_mtime
    args.output.mkdir(parents=True, exist_ok=True)
    roots = [pathlib.Path.home() / 'Library/Logs/DiagnosticReports',
             pathlib.Path('/Library/Logs/DiagnosticReports')]
    records = []
    errors = []
    for root_index, root in enumerate(roots):
        if not root.exists():
            continue
        try:
            candidates = sorted(root.glob('*')) + sorted((root / 'Retired').glob('*'))
        except OSError as error:
            errors.append({'directory': str(root), 'error': str(error)})
            continue
        for source in candidates:
            if not source.name.lower().startswith(('axiom', 'swiftpm-testing-helper')):
                continue
            if source.suffix not in ('.ips', '.crash', '.diag'):
                continue
            try:
                if not source.is_file() or source.stat().st_mtime < started:
                    continue
                data = source.read_bytes()
                destination = args.output / (str(root_index) + '-' + source.name)
                destination.write_bytes(data)
                records.append({'source': str(source), 'saved': destination.name,
                                'bytes': len(data), 'sha256': hashlib.sha256(data).hexdigest()})
            except OSError as error:
                errors.append({'source': str(source), 'error': str(error)})
    receipt = {'schemaVersion': 1, 'jobStartUnix': started,
               'collectedAtUTC': datetime.datetime.now(datetime.timezone.utc).isoformat(),
               'status': 'reports-preserved' if records else 'no-matching-report-available',
               'reports': records, 'collectionErrors': errors,
               'scope': 'Actual crash diagnostics only. Does not change test outcomes or establish acceptance.'}
    (args.output / 'ReportManifest.json').write_text(json.dumps(receipt, indent=2) + '\n')
    print('Native crash reports preserved:', len(records), '; collection errors:', len(errors))


if __name__ == '__main__':
    main()
