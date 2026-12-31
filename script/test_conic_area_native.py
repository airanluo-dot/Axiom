#!/usr/bin/env python3
"""Direct pi*sqrt(q) C ABI checks against the independent conic-area reference."""
import argparse
import ctypes as c
from datetime import datetime, timezone
from fractions import Fraction
import json
import math
import os
from pathlib import Path
import platform
import shlex
import subprocess

from release_gate import source_fingerprint
from test_conic_area_reference import projected_square
from test_exact_geometry_reference import digest
from test_formula_context_reference import git_metadata
from version import ROOT


def loaded_images(library, prefix, suffix):
    class Info(c.Structure):
        _fields_ = [('filename', c.c_char_p), ('base', c.c_void_p),
                    ('symbol', c.c_char_p), ('address', c.c_void_p)]
    dladdr = c.CDLL(None).dladdr
    dladdr.argtypes = [c.c_void_p, c.POINTER(Info)]
    dladdr.restype = c.c_int
    images = {}
    for symbol, dependency in [('arb_sqrt', 'flint'), ('arb_const_pi', 'flint'),
                               ('arb_get_interval_mpfr', 'flint'), ('mpfr_get_d', 'mpfr'),
                               ('__gmpq_canonicalize', 'gmp')]:
        info = Info()
        if not dladdr(c.cast(getattr(library, symbol), c.c_void_p), c.byref(info)) or not info.filename:
            raise RuntimeError('Cannot identify loaded symbol '+symbol)
        path = Path(info.filename.decode()).resolve()
        expected = (prefix/'lib'/('lib'+dependency+suffix)).resolve()
        if path != expected:
            raise RuntimeError('Unexpected linked image for '+symbol+': '+str(path))
        images[symbol] = {'path': str(path), 'sha256': digest(path)}
    return images


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--native-prefix', type=Path, default=ROOT/'.native-math')
    parser.add_argument('--output', type=Path, default=ROOT/'artifacts/conic-area/NativeResults.json')
    args = parser.parse_args()
    root = args.output.parent
    root.mkdir(parents=True, exist_ok=True)
    prefix = args.native_prefix.resolve()
    suffix = '.dylib' if platform.system() == 'Darwin' else '.so'
    library_path = root/('libAxiomConicAreaTests'+suffix)
    source = ROOT/'Sources/CNativeMath/Scientific.cpp'
    header = ROOT/'Sources/CNativeMath/include/AxiomScientific.h'
    receipt = {'schemaVersion': 1, 'sourceCommit': git_metadata('rev-parse', 'HEAD'),
               'sourceFingerprint': source_fingerprint(), 'system': platform.system(),
               'architecture': platform.machine(), 'startedAt': datetime.now(timezone.utc).isoformat(),
               'sourceSHA256': digest(source), 'headerSHA256': digest(header),
               'checkerSHA256': digest(Path(__file__)),
               'referenceSHA256': digest(ROOT/'script/test_conic_area_reference.py'),
               'results': [], 'boundaries': [], 'verificationIssues': [],
               'scope': 'Actual isolated Scientific.cpp C ABI, exact inputs, independent Fraction/Machin/Decimal results and loaded native images. No UI acceptance.'}
    try:
        compiler = shlex.split(os.environ.get('CXX', 'clang++' if platform.system() == 'Darwin' else 'g++'))
        command = compiler+['-std=c++17', '-O2', '-fPIC',
            '-dynamiclib' if platform.system() == 'Darwin' else '-shared',
            '-I'+str(ROOT/'Sources/CNativeMath/include'), '-I'+str(prefix/'include'), str(source),
            '-L'+str(prefix/'lib'), '-Wl,-rpath,'+str(prefix/'lib'),
            '-lflint', '-lmpfr', '-lgmp', '-o', str(library_path)]
        receipt['buildCommand'] = command
        built = subprocess.run(command, capture_output=True, text=True, timeout=120)
        receipt['build'] = {'returncode': built.returncode, 'stdout': built.stdout, 'stderr': built.stderr}
        if built.returncode:
            raise RuntimeError('The dedicated real native ABI library failed to build')
        receipt['librarySHA256'] = digest(library_path)
        library = c.CDLL(str(library_path.resolve()))
        receipt['loadedImages'] = loaded_images(library, prefix, suffix)
        call = library.axiom_scientific_binary64
        call.argtypes = [c.c_char_p, c.c_char_p, c.c_size_t, c.c_char_p, c.c_size_t,
                         c.c_int32, c.POINTER(c.c_double), c.POINTER(c.c_uint32)]
        call.restype = c.c_int
        def invoke(raw, parameter=b'', degrees=0):
            value, bits = c.c_double(123), c.c_uint32(999)
            status = call(b'pi_sqrt', raw, len(raw), parameter, len(parameter),
                          degrees, c.byref(value), c.byref(bits))
            return status, value.value, bits.value
        for name, square in [
            ('unit', Fraction(1)), ('four', Fraction(4)), ('irrational', Fraction(4,3)),
            ('subnormal', Fraction(2)**-2148), ('rescued-final-subnormal', Fraction(2)**-2152),
            ('nonzero-underflow', Fraction(2)**-2156), ('finite-large', Fraction(2)**2044),
            ('overflow', Fraction(2)**2048), ('zero', Fraction(0)), ('negative-domain', Fraction(-1))]:
            expected_status = 2 if square < 0 else 0
            target = 0.0
            if square > 0:
                try:
                    target = projected_square(square)
                except OverflowError:
                    expected_status = 3
            status, actual, bits = invoke(str(square).encode())
            passed = (status == expected_status and math.isfinite(actual) and actual.hex() == target.hex()
                      and bits in [128,256,512,1024,2048,4096,8192,16384,32768])
            receipt['results'].append({'id': name, 'input': str(square), 'expectedStatus': expected_status,
                'expectedHex': target.hex(), 'status': status, 'actualHex': actual.hex(),
                'workingPrecision': bits, 'passed': passed})
        for name, raw, parameter, degrees, expected in [
            ('empty-input', b'', b'', 0, 1), ('zero-denominator', b'1/0', b'', 0, 1),
            ('unexpected-parameter', b'1', b'2', 0, 1),
            ('invalid-degree-mode', b'1', b'', 2, 1),
            ('bounded-input-size', b'1'*200003, b'', 0, 3)]:
            status, actual, bits = invoke(raw, parameter, degrees)
            receipt['boundaries'].append({'id': name, 'inputBytes': len(raw),
                'expectedStatus': expected, 'status': status, 'actualHex': actual.hex(),
                'workingPrecision': bits, 'passed': status == expected and actual == 0 and bits == 0})
        if digest(library_path) != receipt['librarySHA256']:
            raise ValueError('Native library changed during verification')
    except (ValueError, RuntimeError, OSError, AttributeError, subprocess.TimeoutExpired) as failure:
        receipt['verificationIssues'].append(str(failure))
    receipt['sourceFingerprintAfter'] = source_fingerprint()
    if receipt['sourceFingerprintAfter'] != receipt['sourceFingerprint']:
        receipt['verificationIssues'].append('Product source changed during verification')
    if digest(source) != receipt['sourceSHA256'] or digest(header) != receipt['headerSHA256']:
        receipt['verificationIssues'].append('The exercised ABI source/header changed')
    if (digest(Path(__file__)) != receipt['checkerSHA256']
            or digest(ROOT/'script/test_conic_area_reference.py') != receipt['referenceSHA256']):
        receipt['verificationIssues'].append('An independent checker changed')
    receipt['caseCount'] = len(receipt['results'])+len(receipt['boundaries'])
    receipt['passedCount'] = sum(row['passed'] for row in receipt['results']+receipt['boundaries'])
    receipt['passed'] = (not receipt['verificationIssues']
                         and receipt['caseCount'] == receipt['passedCount'] == 15)
    receipt['finishedAt'] = datetime.now(timezone.utc).isoformat()
    args.output.write_text(json.dumps(receipt, indent=2)+'\n')
    print(json.dumps({key: receipt[key] for key in ['caseCount', 'passedCount', 'verificationIssues', 'passed']}))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
