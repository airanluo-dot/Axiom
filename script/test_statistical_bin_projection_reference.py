#!/usr/bin/env python3
"""Cross-check neighboring binary64 samples, exact membership, geometry and density."""
import argparse
from fractions import Fraction as Q
import json
import math
from pathlib import Path
import subprocess

from release_gate import source_fingerprint
from test_formula_context_reference import ProtocolRunner, digest, git_metadata
from version import ROOT, version


def datasets():
    widths = [0.1, 0.2, 0.3, math.nextafter(0.2, 0.0), math.nextafter(0.1, 1.0),
              0.5, 1.0, 2.0**-1022, 1.5 * 2.0**-1022, 1e-200, 1e200, 2.0**1017]
    for i, width in enumerate(widths):
        for mode in ['left', 'center']:
            offset = Q(1, 2) if mode == 'center' else Q(0)
            w = Q.from_float(width)
            data = []
            for n in [-8, -3, -1, 0, 1, 2, 3, 7, 8]:
                edge = float((n - offset) * w)
                data.extend([edge, math.nextafter(edge, -math.inf), edge, math.nextafter(edge, math.inf)])
            yield f'{mode}-{i}', data, width, mode


def reference(data, width, alignment):
    w = Q.from_float(width)
    offset = Q(1, 2) if alignment == 'center' else Q(0)
    indices = [math.floor(Q.from_float(x) / w + offset) for x in data]
    groups = {}
    for position, index in enumerate(indices):
        groups.setdefault(index, []).append(position)
    bins, dots = [], []
    for index in range(min(indices), max(indices) + 1):
        members = groups.get(index, [])
        count = len(members)
        lower = (index - offset) * w
        center = float(lower + w / 2)
        proportion = Q(count, len(data))
        density = float(proportion / w)
        bins.append(dict(lower=float(lower), upper=float(lower + w), center=center, count=count,
                         relativeFrequency=float(proportion), density=density, height=density))
        for stack, source in enumerate(sorted(members, key=lambda i: (data[i], i)), 1):
            dots.append(dict(binIndex=index, sourceIndex=source, value=data[source], x=center, stack=stack))
    return bins, dots


def compare(name, value, rows):
    if not isinstance(value, dict) or not isinstance(value.get(name), list):
        return ['missing ' + name]
    actual = value[name]
    if len(actual) != len(rows):
        return [f'{name} length: {len(actual)} != {len(rows)}']
    differences = []
    for idx, (observed, expected) in enumerate(zip(actual, rows)):
        for key, number in expected.items():
            found = observed.get(key)
            if type(found) not in (int, float) or found != number:
                differences.append(f'{name}[{idx}].{key}: {found!r} != {number!r}')
    return differences


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, default=ROOT/'artifacts/statistical-plot-expressions/ProjectionResults.json')
    args = parser.parse_args()
    binary = ROOT / '.build/debug'
    actual = json.loads(subprocess.check_output([str(binary / 'axiom'), '--version']))
    if actual['build'] != str(version()['build']) or actual['version'] != version()['semver']:
        raise ValueError('Stale binaries')
    report = dict(sourceCommit=git_metadata('rev-parse', 'HEAD'), sourceFingerprint=source_fingerprint(),
                  worktreeChanges=git_metadata('status', '--porcelain').splitlines(), protocols={},
                  version=actual, verificationIssues=[], nativeGeometryExecuted=False,
                  binarySHA256={n: digest(binary / n) for n in ('axiom','axiom-mcp')})
    queries, expected = {}, {}
    for key, data, width, alignment in datasets():
        bins, points = reference(data, width, alignment)
        for op, name, rows in [('histogram','bins',bins), ('dotplot','points',points)]:
            arguments = dict(op=op, data=data, binWidth=width, alignment=alignment)
            arguments.update(dict(scale='density') if name == 'bins' else dict(position='binned'))
            queries[key+'-'+op] = dict(operation='statistics', arguments=arguments)
            expected[key+'-'+op] = (name, rows)
    if len(queries) != 48:
        raise ValueError('Expected 24 datasets and both operations')
    report.update(caseCount=len(queries), reference=expected)
    for name in ['CLI','MCP']:
        runner = ProtocolRunner(binary, name, actual)
        result = report['protocols'][name] = {'passedCases': 0}
        try:
            rows = runner.exchange(queries)
            for key in queries:
                item = rows[key]
                field, values = expected[key]
                item['issues'].extend(compare(field, item['value'], values))
                result['passedCases'] += int(not item['issues'])
            result['issues'] = {key: item['issues'] for key,item in rows.items() if item['issues']}
        except Exception as error:
            report['verificationIssues'].append(name + ': ' + str(error))
        result['rawTranscripts'] = runner.transcripts
    report['passed'] = (not report['verificationIssues'] and all(
        r['passedCases'] == len(queries) for r in report['protocols'].values()))
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n')
    print({k:r['passedCases'] for k,r in report['protocols'].items()}, report['verificationIssues'])
    return 0 if report['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
