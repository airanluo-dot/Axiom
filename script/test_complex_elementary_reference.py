#!/usr/bin/env python3
"""Run fixed independent complex elementary cases through C, actual CLI and MCP."""
import argparse
import ctypes
import json
import math
import os
from pathlib import Path
import platform
import shlex
import sys

from release_gate import source_fingerprint
from test_precision_reference import git_metadata
from test_complex_hyperbolic_reference import digest, expected_components, run_record, tool_checks

ROOT = Path(__file__).resolve().parents[1]
FIXTURE = ROOT / 'Docs/ValidationCases/ComplexElementary.json'
OPERATIONS = ['sin', 'cos', 'tan', 'sec', 'csc', 'cot', 'asin', 'acos', 'atan',
              'asec', 'acsc', 'acot', 'exp', 'ln', 'sqrt', 'log10', 'log2']


def native_checks(cases, receipt, directory):
    darwin = platform.system() == 'Darwin'
    binary = directory / ('libAxiomComplexElementaryTests.dylib' if darwin else 'libAxiomComplexElementaryTests.so')
    compiler = shlex.split(os.environ.get('CC', 'clang' if darwin else 'cc'))
    command = compiler + ['-std=c11', '-O2', '-Wall', '-Wextra', '-Werror', '-fPIC',
                          '-dynamiclib' if darwin else '-shared', str(ROOT / 'Sources/CNativeMath/Complex.c'),
                          '-I' + str(ROOT / 'Sources/CNativeMath/include'), '-o', str(binary)]
    if not darwin:
        command += ['-lm']
    receipt['nativeBuild'] = run_record(command, cwd=ROOT)
    if receipt['nativeBuild']['exitCode']:
        raise RuntimeError('The actual C elementary bridge did not compile')
    receipt['compiler'] = run_record(compiler + ['--version'], cwd=ROOT)
    receipt['nativeBinarySHA256'] = digest(binary)
    receipt['nativeSourceSHA256'] = digest(ROOT / 'Sources/CNativeMath/Complex.c')
    receipt['nativeHeaderSHA256'] = digest(ROOT / 'Sources/CNativeMath/include/AxiomComplex.h')
    receipt['nativeUndefinedSymbols'] = run_record(['nm', '-u', str(binary)], cwd=ROOT)
    receipt['nativeLinkage'] = run_record(['otool', '-L', str(binary)] if darwin else ['ldd', str(binary)], cwd=ROOT)
    symbols = receipt['nativeUndefinedSymbols']['stdout']
    if receipt['nativeUndefinedSymbols']['exitCode'] or receipt['nativeLinkage']['exitCode']:
        raise RuntimeError('Could not inspect actual native linkage')
    if any(name not in symbols for name in ['csin', 'ccos', 'ctan', 'casin', 'cacos', 'catan', 'cexp', 'clog', 'csqrt']):
        raise RuntimeError('The actual native binary is missing a required platform complex call')
    library = ctypes.CDLL(str(binary))
    library.axiom_complex_backend.restype = ctypes.c_char_p
    receipt['nativeBackend'] = library.axiom_complex_backend().decode()
    call = library.axiom_complex_elementary
    address = ctypes.POINTER(ctypes.c_double)
    call.argtypes, call.restype = [ctypes.c_int, ctypes.c_double, ctypes.c_double, address, address], ctypes.c_int
    rows = []
    for case in cases:
        real, imaginary = ctypes.c_double(123), ctypes.c_double(456)
        status = call(OPERATIONS.index(case['function']), float(case['input']['real']),
                      float(case['input']['imaginary']), ctypes.byref(real), ctypes.byref(imaginary))
        if 'expectedError' in case:
            expected_status = {'division_by_zero': 2, 'domain_error': 2, 'unsupported_operation': 3}[case['expectedError']]
            passed = status == expected_status and real.value == 0 and imaginary.value == 0
        else:
            passed = status == 0 and expected_components(case, real.value, imaginary.value)
        rows.append({'id': case['id'], 'input': case['input'], 'status': status, 'real': real.value,
                     'imaginary': imaginary.value, 'realHex': real.value.hex(),
                     'imaginaryHex': imaginary.value.hex(), 'passed': passed})
    controls = []
    for operation, x, y in [(0, math.inf, 1), (0, 1, math.nan), (13, -math.inf, 0), (999, 1, 1)]:
        real, imaginary = ctypes.c_double(123), ctypes.c_double(456)
        status = call(operation, x, y, ctypes.byref(real), ctypes.byref(imaginary))
        controls.append({'operation': operation, 'input': [str(x), str(y)], 'status': status,
                         'passed': status == (7 if operation == 999 else 2) and real.value == 0 and imaginary.value == 0})
    for missing in ['real', 'imaginary', 'same-address']:
        real, imaginary = ctypes.c_double(123), ctypes.c_double(456)
        first = None if missing == 'real' else ctypes.byref(real)
        second = None if missing == 'imaginary' else ctypes.byref(real if missing == 'same-address' else imaginary)
        status = call(0, 1, 1, first, second)
        controls.append({'outputControl': missing, 'status': status, 'passed': status == 1})
    for name, x, y in [('sin', -0.0, -0.0), ('tan', -0.0, -0.0),
                       ('asin', -0.0, -0.0), ('atan', -0.0, -0.0)]:
        real, imaginary = ctypes.c_double(), ctypes.c_double()
        status = call(OPERATIONS.index(name), x, y, ctypes.byref(real), ctypes.byref(imaginary))
        controls.append({'signedZeroOperation': name, 'status': status,
                         'realHex': real.value.hex(), 'imaginaryHex': imaginary.value.hex(),
                         'passed': status == 0 and real.value == 0 and imaginary.value == 0
                         and math.copysign(1, real.value) == -1 and math.copysign(1, imaginary.value) == -1})
    receipt['nativeResults'], receipt['nativeControls'] = rows, controls
    receipt['nativeCaseCount'], receipt['nativeControlCount'] = len(rows), len(controls)
    receipt['nativePassed'], receipt['nativeControlsPassed'] = sum(r['passed'] for r in rows), sum(r['passed'] for r in controls)
    return all(row['passed'] for row in rows + controls)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--native-only', action='store_true')
    parser.add_argument('--binary-dir', type=Path, default=ROOT / '.build/debug')
    parser.add_argument('--output', type=Path, default=ROOT / 'artifacts/complex/ComplexElementaryResults.json')
    args = parser.parse_args()
    directory = ROOT / 'artifacts/complex'
    directory.mkdir(parents=True, exist_ok=True)
    fingerprint = source_fingerprint()
    fixture = json.loads(FIXTURE.read_text())
    cases = fixture['cases']
    if fixture['schemaVersion'] != 1 or len({case['id'] for case in cases}) != len(cases):
        raise RuntimeError('Invalid fixed independent elementary fixture')
    receipt = {'schemaVersion': 1, 'sourceCommit': git_metadata('rev-parse', 'HEAD').strip(),
               'worktreeChanges': git_metadata('status', '--porcelain').splitlines(),
               'sourceFingerprint': fingerprint, 'platform': platform.platform(), 'nativeOnly': args.native_only,
               'fixture': str(FIXTURE.relative_to(ROOT)), 'fixtureSHA256': digest(FIXTURE)}
    passed = False
    try:
        native_passed = native_checks(cases, receipt, directory)
        machine_passed = True if args.native_only else tool_checks(cases, receipt, args.binary_dir.resolve())
        passed = native_passed and machine_passed
    except Exception as error:
        receipt['executionError'] = f'{type(error).__name__}: {error}'
    if source_fingerprint() != fingerprint:
        receipt['executionError'] = 'Source fingerprint changed during verification'
        passed = False
    receipt['passed'] = passed
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(receipt, indent=2, allow_nan=False) + '\n')
    machine = 'CLI/MCP not run' if args.native_only else f"CLI {receipt.get('cliPassed', 0)}/{receipt.get('machineCaseCount', 0)}, MCP {receipt.get('mcpPassed', 0)}/{receipt.get('machineCaseCount', 0)}"
    print(f"Complex elementary: native {receipt.get('nativePassed', 0)}/{len(cases)}, ABI {receipt.get('nativeControlsPassed', 0)}/{receipt.get('nativeControlCount', 0)}, {machine}.")
    if not passed:
        print('Failed:', ', '.join(row['id'] for row in receipt.get('nativeResults', []) if not row['passed']))
        if 'executionError' in receipt:
            print(receipt['executionError'])
    return 0 if passed else 1


if __name__ == '__main__':
    sys.exit(main())
