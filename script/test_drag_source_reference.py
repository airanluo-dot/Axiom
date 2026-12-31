#!/usr/bin/env python3
"""Check decimal point sources and exact untouched coordinates after actual drag requests."""
import argparse
from fractions import Fraction
import json
import math
from pathlib import Path
import re
import struct
import subprocess

from release_gate import source_fingerprint
from test_formula_context_reference import ProtocolRunner, digest, git_metadata
from version import ROOT, version

# First two destinations are the observed pointer and keyboard inputs from
# 506b355. Additional fixed binary64 controls must survive the exact parser.
CASES = [
    ('mouse-coordinate', '(1,2)', 2.9999995410890516, 4.000000310611482),
    ('keyboard-coordinate', '(2.9999995410890516,4.000000310611482)', 3.1999995410890527, 4.000000310611482),
    ('next-representable', '(1,2)', math.nextafter(1.0, 2.0), math.nextafter(-1.0, -2.0)),
    ('small-and-large', '(0,0)', 1.25e-100, -9.875e100),
    ('smallest', '(0,0)', float.fromhex('0x0.0000000000001p-1022'), -float.fromhex('0x1.0p-1022')),
    ('third-stays-exact', '(0,1/3)', 0.875, 1/3),
    ('unchanged-precision', '(0.100000000000000000000000000001,0)', 0.1, -0.75),
]
DECIMAL = r'[-+]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?'


def compare_source(key, source, x, y):
    if key == 'third-stays-exact':
        if not re.fullmatch(r'\(\s*' + DECIMAL + r',\s*\(1 / 3\)\s*\)', source):
            return ['Horizontal movement lost the original 1/3 expression']
    elif key == 'unchanged-precision':
        match = re.fullmatch(r'\(\s*(?:\((\d+/\d+)\)|(' + DECIMAL + r'))\s*,\s*' + DECIMAL + r'\s*\)', source)
        if not match or Fraction(match.group(1) or match.group(2)) != Fraction('0.100000000000000000000000000001'):
            return ['Vertical movement rounded an unchanged exact coordinate']
    else:
        match = re.fullmatch(r'\(\s*(' + DECIMAL + r')\s*,\s*(' + DECIMAL + r')\s*\)', source)
        if not match:
            return ['A pointer-created scalar is no longer a single decimal literal']
        if [Fraction(value) for value in match.groups()] != [Fraction(str(x)), Fraction(str(y))]:
            return ['The decimal coordinate text does not preserve the source value']
    return []


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, default=ROOT / 'artifacts/drag-source/ReferenceResults.json')
    args = parser.parse_args()
    binary = ROOT / '.build/debug'
    actual = json.loads(subprocess.check_output([str(binary / 'axiom'), '--version']))
    if actual['version'] != version()['semver'] or actual['build'] != str(version()['build']):
        raise ValueError('The rebuilt helper version differs from the checkout')
    report = dict(sourceCommit=git_metadata('rev-parse', 'HEAD'), sourceFingerprint=source_fingerprint(),
                  worktreeChanges=git_metadata('status', '--porcelain').splitlines(), version=actual,
                  caseCount=len(CASES), protocols={}, verificationIssues=[], nativeUIExecuted=False,
                  helperSHA256={name: digest(binary / name) for name in ['axiom', 'axiom-mcp']})
    for protocol in ['CLI', 'MCP']:
        runner = ProtocolRunner(binary, protocol, actual)
        result = report['protocols'][protocol] = {'passedCases': 0}
        try:
            requests = {}
            for key, original, x, y in CASES:
                document = json.loads((ROOT / 'Examples/ParabolaAndLine.axiom').read_bytes())
                document['blocks'] = document['blocks'][:1]
                block = document['blocks'][0]
                block.update(source=original, title='交互点')
                requests[key] = dict(operation='plot.drag', arguments=dict(document=document, x=x, y=y,
                    blockID=block['id'], expectedRevision=document['revision']))
            edits = result['edits'] = runner.exchange(requests)
            queries = {}
            for key, entry in edits.items():
                if entry['issues']:
                    continue
                document = entry['value']
                original = requests[key]['arguments']['document']
                if (document['revision'] == original['revision'] or document['id'] != original['id'] or
                        document['blocks'][0]['id'] != original['blocks'][0]['id'] or document['settings'] != original['settings']):
                    entry['issues'].append('Point edit changed identity or viewport, or kept its revision')
                queries[key] = dict(operation='plot.interaction', arguments=dict(document=document,
                    blockID=document['blocks'][0]['id']))
            readbacks = result['readbacks'] = runner.exchange(queries)
            for key, _, x, y in CASES:
                if key not in readbacks or readbacks[key]['issues']:
                    continue
                member, = readbacks[key]['value']['members']
                point = member['point']
                if (member['dragAxes'] != ['x','y'] or member['path'] != [] or
                        struct.pack('>dd', point['x'], point['y']) != struct.pack('>dd', x, y)):
                    readbacks[key]['issues'].append('Binary64 readback or drag targets changed')
                source = edits[key]['value']['blocks'][0]['source']
                edits[key]['issues'].extend(compare_source(key, source, x, y))
                if not edits[key]['issues'] and not readbacks[key]['issues']:
                    result['passedCases'] += 1
        except Exception as error:
            report['verificationIssues'].append(protocol + ': ' + str(error))
        result['rawTranscripts'] = runner.transcripts
    report['passed'] = (not report['verificationIssues'] and
                        all(row['passedCases'] == len(CASES) for row in report['protocols'].values()))
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n')
    print({k: v['passedCases'] for k,v in report['protocols'].items()}, report['verificationIssues'])
    return 0 if report['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
