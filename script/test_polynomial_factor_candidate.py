#!/usr/bin/env python3
"""Compile and call the isolated native QQ[x] candidate; do not compile Swift."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import ctypes
from datetime import datetime, timezone
from fractions import Fraction
import hashlib
import json
import math
import os
from pathlib import Path
import platform
import shlex
import subprocess
import time

ROOT = Path(__file__).resolve().parent.parent
FIXTURE = ROOT / 'Tests/Fixtures/polynomial-factor-reference.json'
SOURCE = ROOT / 'Sources/CNativeMath/PolynomialFactorization.cpp'
HEADER = ROOT / 'Sources/CNativeMath/include/AxiomPolynomialFactorization.h'


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def multiply(a, b):
    result = [Fraction(0)] * (len(a) + len(b) - 1)
    for i, x in enumerate(a):
        for j, y in enumerate(b):
            result[i + j] += x * y
    return result


def trim(values):
    values = list(values)
    while len(values) > 1 and not values[-1]:
        values.pop()
    return values


def parse_result(text):
    lines = text.split('\n')
    content = Fraction(lines[0])
    if str(content) != lines[0]:
        raise ValueError('Noncanonical content')
    factors = []
    for line in lines[1:]:
        exponent, coefficients = line.split('|')
        multiplicity = int(exponent)
        values = tuple(map(int, coefficients.split(';')))
        if (not 1 <= multiplicity <= 64 or not 2 <= len(values) <= 65
                or values[-1] <= 0 or math.gcd(*values) != 1):
            raise ValueError('Nonprimitive, constant, negative-leading or invalid factor')
        factors.append((values, multiplicity))
    if len({values for values, _ in factors}) != len(factors):
        raise ValueError('Repeated factors were not consolidated into multiplicities')
    return content, factors


def check_case(case, invoke):
    source = ';'.join(case['coefficients']).encode('ascii')
    result = invoke(source)
    issues = []
    try:
        if result['status'] != 0:
            raise ValueError('Native status is not success')
        content, factors = parse_result(result['output'])
        expected = sorted((tuple(map(int, factor['coefficients'])), factor['multiplicity']) for factor in case['factors'])
        if content != Fraction(case['content']) or sorted(factors) != expected:
            issues.append('Content, irreducible factors or multiplicities differ from the fixed reference')
        product = [content]
        for coefficients, multiplicity in factors:
            for _ in range(multiplicity):
                product = multiply(product, coefficients)
        if trim(product) != trim(map(Fraction, case['coefficients'])):
            issues.append('Independent Fraction coefficient multiplication does not equal the complete input')
    except (ValueError, KeyError, TypeError, ZeroDivisionError) as error:
        issues.append(str(error))
    return {'id': case['id'], 'input': source.decode(), 'reference': case, 'actual': result,
            'passed': not issues, 'issues': issues}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--prefix', type=Path, default=ROOT / 'artifacts/factor-native')
    parser.add_argument('--native-prefix', type=Path, default=ROOT / '.native-math')
    parser.add_argument('--output', type=Path, default=ROOT / 'artifacts/factor-native/CandidateResults.json')
    args = parser.parse_args()
    prefix, native, output = args.prefix.resolve(), args.native_prefix.resolve(), args.output.resolve()
    build_receipt = json.loads((prefix / 'BuildReceipt.json').read_text())
    if not build_receipt.get('passed') or build_receipt.get('upstreamPolynomialTests') != 'passed':
        raise SystemExit('Run build_polynomial_factor_candidate.py --check successfully first.')
    fixture = json.loads(FIXTURE.read_text())
    system = platform.system()
    library_path = prefix / ('libAxiomPolynomialFactorCandidate.dylib' if system == 'Darwin' else 'libAxiomPolynomialFactorCandidate.so')
    source_paths = [SOURCE, HEADER, ROOT / 'Sources/CNativeMath/NativeStatus.cpp', ROOT / 'Sources/CNativeMath/include/AxiomNativeStatus.h', FIXTURE,
                    ROOT / 'ThirdParty/flint-factor-candidate.lock.json', Path(__file__)]
    hashes = {str(path.relative_to(ROOT)): digest(path) for path in source_paths}
    dependencies = {str(path): digest(path) for path in (prefix / 'install/lib').glob('libflint*') if path.is_file()}
    dependencies.update(build_receipt['identity']['dependencySHA256'])
    command = shlex.split(os.environ.get('CXX', 'clang++' if system == 'Darwin' else 'c++'))
    command += ['-std=c++17', '-O2', '-Wall', '-Wextra', '-Werror', '-fPIC', '-dynamiclib' if system == 'Darwin' else '-shared']
    if system == 'Darwin':
        command += ['-arch', 'arm64', '-mmacosx-version-min=27.0']
    command += ['-I' + str(ROOT / 'Sources/CNativeMath/include'), '-I' + str(prefix / 'install/include'), '-I' + str(native / 'include'),
                str(SOURCE), str(ROOT / 'Sources/CNativeMath/NativeStatus.cpp'),
                '-L' + str(prefix / 'install/lib'), '-Wl,-rpath,' + str(prefix / 'install/lib'),
                '-L' + str(native / 'lib'), '-Wl,-rpath,' + str(native / 'lib'),
                '-lflint', '-lmpfr', '-lgmp', '-o', str(library_path)]
    receipt = {'schemaVersion': 1, 'startedAt': datetime.now(timezone.utc).isoformat(),
               'sourceCommit': subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip(),
               'worktreeChanges': subprocess.check_output(['git', 'status', '--porcelain'], cwd=ROOT, text=True).splitlines(),
               'system': system, 'architecture': platform.machine(), 'sourceSHA256': hashes,
               'dependencySHA256': dependencies, 'buildReceiptSHA256': digest(prefix / 'BuildReceipt.json'),
               'compileCommand': command, 'swiftWasRun': False, 'results': [], 'boundaryResults': [],
               'scope': 'Actual isolated native ABI and exact coefficient references. Axiom CLI/MCP, Swift domains and macOS packaging remain unverified.',
               'verificationIssues': []}
    try:
        compiled = subprocess.run(command, capture_output=True, text=True)
        receipt['compile'] = {'exitCode': compiled.returncode, 'stdout': compiled.stdout, 'stderr': compiled.stderr}
        if compiled.returncode:
            raise ValueError('Candidate bridge compilation failed')
        receipt['librarySHA256'] = digest(library_path)
        linkage = subprocess.run(['otool', '-L', library_path] if system == 'Darwin' else ['ldd', library_path], capture_output=True, text=True)
        receipt['linkage'] = {'exitCode': linkage.returncode, 'stdout': linkage.stdout, 'stderr': linkage.stderr}
        if linkage.returncode or 'libflint' not in linkage.stdout or 'not found' in linkage.stdout:
            raise ValueError('Actual candidate shared-library linkage is incomplete')
        library = ctypes.CDLL(str(library_path))
        library.axiom_polynomial_factor_backend_version.restype = ctypes.c_char_p
        library.mpfr_get_version.restype = ctypes.c_char_p
        receipt['actualVersions'] = {'flint': library.axiom_polynomial_factor_backend_version().decode(),
                                     'gmp': ctypes.c_char_p.in_dll(library, '__gmp_version').value.decode(),
                                     'mpfr': library.mpfr_get_version().decode()}
        locked = json.loads((ROOT / 'ThirdParty/flint-factor-candidate.lock.json').read_text())
        expected_versions = dict(build_receipt['identity']['dependencyVersions'], flint=locked['version'])
        if receipt['actualVersions'] != expected_versions:
            raise ValueError('Runtime library versions differ from locked build inputs')
        function = library.axiom_polynomial_factor
        function.argtypes = [ctypes.c_char_p, ctypes.c_size_t, ctypes.POINTER(ctypes.c_void_p), ctypes.POINTER(ctypes.c_size_t)]
        function.restype = ctypes.c_int
        library.axiom_native_free.argtypes = [ctypes.c_void_p]
        library.axiom_native_free.restype = None

        def invoke(source):
            pointer, length = ctypes.c_void_p(), ctypes.c_size_t(91)
            started = time.perf_counter_ns()
            status = function(source, len(source) if source is not None else 0, ctypes.byref(pointer), ctypes.byref(length))
            elapsed = time.perf_counter_ns() - started
            try:
                data = ctypes.string_at(pointer, length.value).decode('ascii') if pointer else None
                if pointer and ctypes.string_at(pointer.value + length.value, 1) != b'\x00':
                    raise ValueError('Native output lacks its documented terminator')
                return {'status': status, 'output': data, 'length': length.value, 'elapsedNanoseconds': elapsed}
            finally:
                if pointer:
                    library.axiom_native_free(pointer)

        receipt['results'] = [check_case(case, invoke) for case in fixture['cases']]
        invalid = [('null', None, 1), ('empty', b'', 1), ('empty-coefficient', b'1;;2', 1),
                   ('zero-denominator', b'1/0;1', 2), ('negative-denominator', b'1/-2;1', 1),
                   ('embedded-nul', b'1\x00;1', 1), ('expression-not-coefficients', b'x^4+4', 1),
                   ('two-slashes', b'1/2/3;1', 1), ('space', b'1; 2', 1),
                   ('degree-over-budget', ';'.join(['1'] * 66).encode(), 3),
                   ('coefficient-over-budget', (str(1 << 4096) + ';1').encode(), 3),
                   ('input-over-budget', b'1' * 262145, 3)]
        for identity, source, expected in invalid:
            actual = invoke(source)
            passed = actual['status'] == expected and actual['output'] is None and actual['length'] == 0
            receipt['boundaryResults'].append({'id': identity, 'input': source.decode('ascii') if source is not None and len(source) < 3000 else None,
                                                'inputLength': len(source) if source is not None else None,
                                                'inputSHA256': hashlib.sha256(source).hexdigest() if source is not None else None,
                                                'expectedStatus': expected, 'actual': actual, 'passed': passed})
        # ctypes releases the GIL during each native call. This checks real
        # overlapping calls without pretending to establish universal thread safety.
        concurrent_cases = fixture['cases'] * 3
        with ThreadPoolExecutor(max_workers=4) as executor:
            concurrent = list(executor.map(lambda case: check_case(case, invoke), concurrent_cases))
        receipt['concurrency'] = {'workers': 4, 'calls': len(concurrent), 'passed': sum(item['passed'] for item in concurrent),
                                  'failures': [item for item in concurrent if not item['passed']]}
    except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError) as error:
        receipt['verificationIssues'].append(str(error))
    receipt['sourceSHA256After'] = {str(path.relative_to(ROOT)): digest(path) for path in source_paths}
    receipt['dependencySHA256After'] = {path: digest(Path(path)) for path in dependencies}
    if receipt['sourceSHA256After'] != hashes:
        receipt['verificationIssues'].append('Source or fixed references changed during verification')
    if receipt['dependencySHA256After'] != dependencies:
        receipt['verificationIssues'].append('A native library/input changed during verification')
    receipt['caseCount'] = len(fixture['cases'])
    receipt['passedCases'] = sum(item['passed'] for item in receipt['results'])
    receipt['passedBoundaries'] = sum(item['passed'] for item in receipt['boundaryResults'])
    receipt['passed'] = (not receipt['verificationIssues'] and receipt['passedCases'] == receipt['caseCount']
                         and receipt['passedBoundaries'] == 12 and receipt.get('concurrency', {}).get('passed') == 3 * receipt['caseCount'])
    receipt['finishedAt'] = datetime.now(timezone.utc).isoformat()
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(receipt, indent=2) + '\n')
    print(json.dumps({key: receipt[key] for key in ('caseCount', 'passedCases', 'passedBoundaries', 'verificationIssues', 'passed')}))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
