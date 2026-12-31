#!/usr/bin/env python3
"""Run the locked upstream tests for newly used Sturm and inverse-erf functions.

This augments, rather than relabels, the existing fmpq_poly/fmpz_poly_factor
build receipt. Only the three named upstream test functions are executed.
"""
import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import platform
import subprocess
import sys
import time

from test_formula_context_reference import git_metadata
from version import ROOT


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--native-prefix', type=Path, default=ROOT / '.native-math')
    parser.add_argument('--output', type=Path, default=ROOT / 'artifacts/native-flint-functions')
    args = parser.parse_args()
    prefix, output = args.native_prefix.resolve(), args.output.resolve()
    if output == prefix or prefix in output.parents:
        parser.error('Evidence must be outside the dependency prefix')
    output.mkdir(parents=True, exist_ok=True)
    lock = json.loads((ROOT / 'ThirdParty/native-math.lock.json').read_text())
    flint = next(item for item in lock['libraries'] if item['name'] == 'flint')
    source = prefix / 'src' / ('flint-' + flint['version'])
    build = prefix / 'build/flint'
    receipt = {'schemaVersion': 1, 'startedAt': datetime.now(timezone.utc).isoformat(),
               'sourceCommit': git_metadata('rev-parse', 'HEAD'),
               'system': platform.system(), 'architecture': platform.machine(),
               'lockedLibrary': flint, 'buildReceiptSHA256': digest(prefix / 'BuildReceipt.json'),
               'commands': [], 'verificationIssues': [],
               'scope': 'Only upstream fmpz_poly_is_squarefree, fmpz_poly_num_real_roots_sturm, '
                        'and arb_hypgeom_erfinv (which exercises erfcinv). Not the entire FLINT/Arb suite, '
                        'not product tests, and not a native Mac or UI result on Linux.'}
    libraries = []
    try:
        archive = prefix / 'cache' / flint['archive']
        if digest(archive) != flint['sha256']:
            raise ValueError('The installed source archive does not match the lock')
        suffix = '.dylib' if platform.system() == 'Darwin' else '.so'
        libraries = [(prefix / 'lib' / ('lib' + name + suffix)).resolve() for name in ('flint', 'mpfr', 'gmp')]
        receipt['installedLibrarySHA256'] = {str(p): digest(p) for p in libraries}
        built_library = (build / ('libflint' + suffix)).resolve()
        receipt['upstreamBuildLibrary'] = {'path': str(built_library), 'sha256': digest(built_library)}
        if digest(built_library) != digest(libraries[0]):
            raise ValueError('The upstream test build and installed FLINT library differ')
        files = ['src/test_helpers.h', 'src/fmpz_poly/test/main.c',
                 'src/fmpz_poly/test/t-is_squarefree.c', 'src/fmpz_poly/test/t-num_real_roots_sturm.c',
                 'src/arb_hypgeom/test/main.c', 'src/arb_hypgeom/test/t-erfinv.c']
        receipt['upstreamTestSourceSHA256'] = {name: digest(source / name) for name in files}
        environment = os.environ.copy()
        loader = 'DYLD_LIBRARY_PATH' if platform.system() == 'Darwin' else 'LD_LIBRARY_PATH'
        environment[loader] = str(prefix / 'lib') + (':' + environment[loader] if environment.get(loader) else '')
        for module, tests in [('fmpz_poly', ['fmpz_poly_is_squarefree', 'fmpz_poly_num_real_roots_sturm']),
                              ('arb_hypgeom', ['arb_hypgeom_erfinv'])]:
            command = ['make', '-j', '4', 'check', 'MOD=' + module, 'ARGS=' + ' '.join(tests)]
            log = output / (module + '.log')
            started = time.monotonic()
            with log.open('w') as stream:
                try:
                    result = subprocess.run(command, cwd=build, env=environment, stdout=stream,
                                            stderr=subprocess.STDOUT, timeout=240)
                    code = result.returncode
                except subprocess.TimeoutExpired:
                    code = None
            receipt['commands'].append({'module': module, 'testFunctions': tests, 'argv': command,
                'cwd': str(build), 'exitCode': code, 'elapsedSeconds': time.monotonic() - started,
                'log': str(log), 'logSHA256': digest(log)})
            print(module + ': exit ' + str(code), flush=True)
        receipt['upstreamTestSourceSHA256After'] = {name: digest(source / name) for name in files}
        if receipt['upstreamTestSourceSHA256After'] != receipt['upstreamTestSourceSHA256']:
            receipt['verificationIssues'].append('Upstream test sources changed during verification')
    except (OSError, ValueError, KeyError) as error:
        receipt['verificationIssues'].append(type(error).__name__ + ': ' + str(error))
    finally:
        receipt['installedLibrarySHA256After'] = {str(p): digest(p) for p in libraries}
        if receipt.get('installedLibrarySHA256') != receipt['installedLibrarySHA256After']:
            receipt['verificationIssues'].append('Installed native libraries changed during verification')
        receipt['finishedAt'] = datetime.now(timezone.utc).isoformat()
        receipt['passed'] = (not receipt['verificationIssues'] and len(receipt['commands']) == 2
                             and all(item['exitCode'] == 0 for item in receipt['commands']))
        (output / 'Results.json').write_text(json.dumps(receipt, indent=2) + '\n')
    print(json.dumps({'passed': receipt['passed'], 'verificationIssues': receipt['verificationIssues'],
                      'result': str(output / 'Results.json')}))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    sys.exit(main())
