#!/usr/bin/env python3
"""Compile the narrow product C ABI and verify fixed exact Sturm counts.

Uses the installed locked native libraries, never builds Swift or changes the
dependency cache. Expected counts follow the documented elementary references;
no sampled or floating-point root finder is an oracle.
"""
import argparse
import ctypes
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import platform
import shutil
import subprocess
import sys

from version import ROOT
from test_formula_context_reference import git_metadata


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--native-prefix', type=Path, default=ROOT / '.native-math')
    parser.add_argument('--output', type=Path, default=ROOT / 'artifacts/polynomial-real-root-count')
    args = parser.parse_args()
    prefix, output = args.native_prefix.resolve(), args.output.resolve()
    if output == prefix or prefix in output.parents:
        parser.error('Verification output cannot modify the dependency prefix')
    output.mkdir(parents=True, exist_ok=True)
    sources = [ROOT / 'Sources/CNativeMath/PolynomialRealRootCount.cpp',
               ROOT / 'Sources/CNativeMath/include/AxiomPolynomialRealRootCount.h']
    result = {'schemaVersion': 1, 'startedAt': datetime.now(timezone.utc).isoformat(),
              'system': platform.system(), 'architecture': platform.machine(),
              'sourceCommit': git_metadata('rev-parse', 'HEAD'),
              'worktreeChanges': git_metadata('status', '--porcelain').splitlines(),
              'sources': {str(p.relative_to(ROOT)): digest(p) for p in sources},
              'nativePrefix': str(prefix), 'nativeLibrarySHA256': {}, 'results': [],
              'verificationIssues': [], 'swiftWasRun': False,
              'scope': 'Exact squarefree integer polynomial root counts through the real product C ABI. '
                       'No root isolation, native Mac run, UI or complete geometry acceptance is inferred.'}
    library = output / ('libAxiomRootCount.dylib' if platform.system() == 'Darwin' else 'libAxiomRootCount.so')
    try:
        suffix = '.dylib' if platform.system() == 'Darwin' else '.so'
        libraries = [(prefix / 'lib' / ('lib' + name + suffix)).resolve() for name in ['flint', 'gmp', 'mpfr']]
        result['nativeLibrarySHA256'] = {str(p): digest(p) for p in libraries}
        command = [shutil.which('c++') or 'c++', '-std=c++17', '-Wall', '-Wextra', '-Werror',
                   '-O2', '-fPIC', '-dynamiclib' if platform.system() == 'Darwin' else '-shared', str(sources[0]), '-I' + str(ROOT / 'Sources/CNativeMath/include'),
                   '-I' + str(prefix / 'include'), '-L' + str(prefix / 'lib'),
                   '-Wl,-rpath,' + str(prefix / 'lib'), '-lflint', '-lgmp', '-lmpfr', '-o', str(library)]
        if platform.system() == 'Darwin':
            command[1:1] = ['-arch', 'arm64', '-mmacosx-version-min=27.0']
        built = subprocess.run(command, capture_output=True, text=True, timeout=180)
        result['compiler'] = {'argv': command, 'exitCode': built.returncode,
                              'stdout': built.stdout, 'stderr': built.stderr}
        if built.returncode:
            raise RuntimeError('The product root-count bridge did not compile')
        result['binarySHA256'] = digest(library)
        listing = subprocess.run(['otool', '-L', str(library)] if platform.system() == 'Darwin'
                                 else ['ldd', str(library)], capture_output=True, text=True, timeout=30)
        result['linkedLibraries'] = {'exitCode': listing.returncode, 'stdout': listing.stdout, 'stderr': listing.stderr}
        native = ctypes.CDLL(str(library))
        class SymbolOrigin(ctypes.Structure):
            _fields_ = [('path', ctypes.c_char_p), ('base', ctypes.c_void_p),
                        ('symbol', ctypes.c_char_p), ('address', ctypes.c_void_p)]
        dladdr = ctypes.CDLL(None).dladdr
        dladdr.argtypes = [ctypes.c_void_p, ctypes.POINTER(SymbolOrigin)]
        dladdr.restype = ctypes.c_int
        result['loadedNativeSymbols'] = {}
        for name, expected in zip(['fmpz_poly_num_real_roots_sturm', '__gmpz_add', 'mpfr_get_version'], libraries):
            origin = SymbolOrigin()
            if not dladdr(ctypes.cast(getattr(native, name), ctypes.c_void_p), ctypes.byref(origin)) or not origin.path:
                raise RuntimeError('Cannot identify the loaded native symbol: ' + name)
            actual = Path(origin.path.decode()).resolve()
            result['loadedNativeSymbols'][name] = {'path': str(actual), 'sha256': digest(actual)}
            if actual != expected:
                raise RuntimeError('A native symbol resolved outside the selected installation: ' + name)
        call = native.axiom_polynomial_real_root_count
        call.argtypes = [ctypes.c_char_p, ctypes.c_size_t, ctypes.POINTER(ctypes.c_int32)]
        call.restype = ctypes.c_int

        def record(identifier, data, status, roots, reference, null_output=False):
            raw = data.encode() if isinstance(data, str) else data
            value = ctypes.c_int32(123)
            actual_status = call(raw, len(raw) if raw is not None else 1, None if null_output else ctypes.byref(value))
            actual_roots = None if null_output else value.value
            passed = actual_status == status and actual_roots == roots
            result['results'].append({'id': identifier, 'input': data if isinstance(data, str) else repr(data),
                                      'reference': reference, 'expectedStatus': status, 'expectedCount': roots,
                                      'status': actual_status, 'count': actual_roots, 'passed': passed})

        n = 10**20
        cases = [
            ('positive-constant', '7', 0, 'A nonzero constant has no roots.'),
            ('negative-linear', '3;-1', 1, 'The unique root is 3.'),
            ('zero-linear', '0;1', 1, 'The unique root is zero; the public FLINT API includes it.'),
            ('quadratic-no-real-root', '1;0;1', 0, 'x^2+1 is strictly positive.'),
            ('quadratic-two-roots', '-2;0;1', 2, 'The roots are ±sqrt(2).'),
            ('cubic-one-root', '1;0;0;1', 1, 'x^3+1=(x+1)(x^2-x+1).'),
            ('cubic-three-roots', '0;-1;0;1', 3, 'x(x-1)(x+1) has three distinct roots.'),
            ('quartic-two-roots', '-1;0;0;0;1', 2, 'x^4-1 has real roots ±1.'),
            ('quartic-four-roots', '9;0;-10;0;1', 4, '(x^2-1)(x^2-9) has four real roots.'),
            ('quartic-no-real-root', '4;0;0;0;1', 0, 'x^4+4 is strictly positive.'),
            ('near-tangent-four', f'{(n-1)**2};0;{-4*n*n};0;{4*n*n}', 4,
             'With u=x^2, u^2-u+(1-1/N)^2/4 has two positive distinct roots, N=10^20.'),
            ('near-tangent-empty', f'{(n+1)**2};0;{-4*n*n};0;{4*n*n}', 0,
             'The same quadratic in u has negative discriminant for (1+1/N)^2/4.'),
            ('maximum-constant-bits', str(1 << 8191), 0, 'An 8192-bit nonzero constant is within the documented bound.'),
        ]
        for identifier, data, count, reference in cases:
            record(identifier, data, 0, count, reference)
        failures = [
            ('null-input', None, 1), ('empty-input', '', 1), ('missing-coefficient', '1;;1', 1),
            ('trailing-separator', '1;', 1), ('rational-not-integer', '1/2;1', 1),
            ('embedded-null', b'1\x00;1', 1), ('plus-sign', '+1;1', 1),
            ('zero-polynomial', '0;0', 2), ('repeated-zero-root', '0;0;1', 2),
            ('repeated-tangent-factor', '1;0;-4;0;4', 2),
            ('degree-five', '1;0;0;0;0;1', 3), ('byte-limit', '1' * 32769, 3),
            ('coefficient-bit-limit', str(1 << 8192), 3),
            ('aggregate-bit-limit', ';'.join(str((1 << 8191) + i) for i in range(5)), 3),
        ]
        for identifier, data, status in failures:
            record(identifier, data, status, -1, 'The declared ABI precondition/resource boundary rejects this input before Sturm counting.')
        record('null-output', '1;1', 1, None, 'An output pointer is required.', null_output=True)
    except Exception as error:
        result['verificationIssues'].append(type(error).__name__ + ': ' + str(error))
    finally:
        result['sourcesAfter'] = {str(p.relative_to(ROOT)): digest(p) for p in sources}
        result['nativeLibrarySHA256After'] = {p: digest(Path(p)) for p in result['nativeLibrarySHA256']}
        if result['sourcesAfter'] != result['sources'] or result['nativeLibrarySHA256After'] != result['nativeLibrarySHA256']:
            result['verificationIssues'].append('Source or native library changed during the run')
        result['passedCount'] = sum(item['passed'] for item in result['results'])
        result['caseCount'] = len(result['results'])
        result['passed'] = not result['verificationIssues'] and result['caseCount'] == 28 and result['passedCount'] == result['caseCount']
        result['finishedAt'] = datetime.now(timezone.utc).isoformat()
        (output / 'Results.json').write_text(json.dumps(result, indent=2) + '\n')
    print(f"Native polynomial root counts: {result['passedCount']}/{result['caseCount']}; {output / 'Results.json'}")
    return 0 if result['passed'] else 1


if __name__ == '__main__':
    sys.exit(main())
