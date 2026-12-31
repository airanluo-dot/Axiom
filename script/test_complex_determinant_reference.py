#!/usr/bin/env python3
"""Compare real executable determinants with independent rational cofactor expansions."""
import argparse
import json
from pathlib import Path
import platform
import tempfile

from release_gate import source_fingerprint
from test_complex_matrix_inverse_reference import ONE, ZERO, Q, cell, determinant, mul
from test_document_list_reference import invoke
from test_exact_geometry_reference import digest
from test_formula_context_reference import git_metadata
from version import ROOT, version


def cases():
    result = []

    def append(name, rows, expected=None, *, expression=False):
        source = 'matrix([' + ','.join('[' + ','.join(
            'complex(' + str(a) + ',' + str(b) + ')' if b else str(a)
            for a, b in row) + ']' for row in rows) + '])'
        request = ({'operation': 'evaluate', 'arguments': {'expression': 'det(' + source + ')'}}
                   if expression else {'operation': 'matrix', 'arguments': {'op': 'determinant', 'expression': source}})
        target = determinant(rows) if expected is None else expected
        result.append({'id': name, 'request': request, 'expectedRationals': [str(x) for x in target],
                       'inputExact': all(not b for row in rows for _, b in row)})

    i = (Q(0), Q(1))
    append('imaginary-scalar', [[i]])
    append('imaginary-scalar-expression', [[i]], expression=True)
    append('symmetric', [[ONE, i], [i, ONE]], expression=True)
    append('odd-permutation', [[ZERO, i], [ONE, ZERO]])
    append('singular', [[ONE, i], [i, (Q(-1), Q(0))]])
    append('preserved-real-fractions', [[(Q(1, 3), Q(0)), i], [i, (Q(2, 3), Q(0))]])
    append('real-exact-control', [[(Q(1, 3), Q(0)), ONE], [ONE, (Q(2, 3), Q(0))]])
    # Premature conversion of these two exact cells would erase the determinant.
    append('mixed-large-cancellation', [[(Q(10**45 + 1), Q(0)), i], [(Q(10**45), Q(0)), i]])
    append('intermediate-overflow-cancels', [[(Q(10**310), Q(0)), i], [(Q(10**310 - 7), Q(0)), i]])
    for n in range(2, 6):
        for seed in range(3):
            # All complex components are small integers, so the input bits are exact.
            rows = [[(Q(2 + seed if r == c else (r + 2*c + seed) % 5 - 2),
                      Q((3*r - 2*c + seed) % 7 - 3)) for c in range(n)] for r in range(n)]
            append(f'dense-{n}-{seed}', rows, expression=seed == 1)
    for n in (6, 12, 25):
        # A=(1-i)I+iJ has eigenvalues 1-i (n-1 times) and 1+(n-1)i.
        expected = (Q(1), Q(n-1))
        for _ in range(n-1):
            expected = mul(expected, (Q(1), Q(-1)))
        append(f'equal-off-diagonal-{n}', [[ONE if a == b else i for b in range(n)] for a in range(n)], expected)
    for name, source, code in [
        ('not-square', 'matrix([[i,1,2],[0,1,0]])', 'dimension_mismatch'),
        ('overflow', 'matrix([[complex(1e308,1),1],[1,2]])', 'unsupported_operation'),
        ('tiny-real-part', 'matrix([[complex(1e-320,1),0],[0,1/1000000]])', 'unsupported_operation'),
    ]:
        result.append({'id': name, 'request': {'operation': 'evaluate', 'arguments': {'expression': 'det(' + source + ')'}},
                       'expectedError': code})
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT / '.build/debug')
    parser.add_argument('--output', type=Path, default=ROOT / 'artifacts/complex-matrix-determinant/ReferenceResults.json')
    arguments = parser.parse_args()
    binary = arguments.binary_dir.resolve()
    inputs = cases()
    report = dict(version=version(), platform=platform.platform(), sourceCommit=git_metadata('rev-parse', 'HEAD'),
                  sourceFingerprint=source_fingerprint(), caseCount=len(inputs), verificationIssues=[], cases=inputs,
                  scriptSHA256=digest(Path(__file__)), executions={}, results={},
                  binarySHA256={name: digest(binary / name) for name in ('axiom', 'axiom-mcp')})
    for adapter in ('CLI', 'MCP'):
        with tempfile.TemporaryDirectory(prefix='axiom-det-') as folder:
            rows, run, issues = invoke(binary, adapter, inputs, Path(folder).resolve())
        report['verificationIssues'].extend(issues)
        report['executions'][adapter] = run
        checks = []
        for item in inputs:
            reply, output, error, problems = rows[item['id']]
            problems = list(problems)
            try:
                if 'expectedError' in item:
                    if output is not None or error.get('code') != item['expectedError']:
                        problems.append('Different error category')
                elif error is not None:
                    problems.append('Unexpected operation error: ' + str(error))
                else:
                    exact, pair, is_exact = cell(output['value'])
                    target = tuple(map(Q, item['expectedRationals']))
                    if output['exact'] is not item['inputExact'] or is_exact is not item['inputExact']:
                        problems.append('Scalar provenance changed')
                    if (is_exact and exact != target) or (not is_exact and pair != tuple(map(float, target))):
                        problems.append('Scalar components must agree with closest binary64 projections')
            except (KeyError, TypeError, ValueError, AttributeError, OverflowError) as failure:
                problems.append(str(failure))
            checks.append(dict(id=item['id'], passed=not problems, issues=problems, reply=reply))
        report['results'][adapter] = checks
        report[adapter.lower()+'Passed'] = sum(x['passed'] for x in checks)
    if source_fingerprint() != report['sourceFingerprint']:
        report['verificationIssues'].append('Source changed during the determinant checks')
    report['passed'] = report['caseCount'] == 27 == report['cliPassed'] == report['mcpPassed'] and not report['verificationIssues']
    arguments.output.parent.mkdir(parents=True, exist_ok=True)
    arguments.output.write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps({k: report[k] for k in ('caseCount', 'cliPassed', 'mcpPassed', 'verificationIssues', 'passed')}))
    return 0 if report['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
