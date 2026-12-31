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
import shutil
import subprocess
import tempfile
import tarfile
import sys
import time

from test_formula_context_reference import git_metadata
from test_polynomial_factor_candidate import installed_inputs
from version import ROOT


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def verify_installation(built, installed, output, receipt):
    """Reproduce exactly the locked Makefile's macOS install step on a copy."""
    raw = digest(built)
    installed_hash = digest(installed)
    check = {'buildSHA256': raw, 'installedSHA256': installed_hash,
             'method': 'byte equality', 'verified': False}
    receipt['installationCheck'] = check
    if built.name != installed.name:
        raise ValueError('Upstream and installed FLINT library filenames differ')
    if platform.system() == 'Darwin':
        # FLINT 3.6 installs the full image and two aliases, then changes
        # LC_ID_DYLIB through the unversioned alias. Neither original file
        # may be touched. Reproduce this in a new disposable directory.
        check['method'] = 'byte equality after replaying FLINT install_name_tool -id on a private copy'
        def run(*args):
            command = [str(a) for a in args]
            result = subprocess.run(command, text=True, capture_output=True, timeout=60)
            check.setdefault('commands', []).append({'argv': command, 'exitCode': result.returncode,
                'stdout': result.stdout, 'stderr': result.stderr})
            if result.returncode:
                raise ValueError('FLINT install identity check failed: ' + result.stderr.strip())
            return result.stdout
        def identity(path):
            lines = run('/usr/bin/xcrun', 'otool', '-D', path).strip().splitlines()
            if len(lines) != 2:
                raise ValueError('Expected a single FLINT Mach-O install name')
            return lines[1].strip()
        check['builtID'] = identity(built)
        check['installedID'] = identity(installed)
        if check['installedID'] != str(installed):
            raise ValueError('Installed FLINT ID is not the locked prefix library path')
        with tempfile.TemporaryDirectory(dir=output, prefix='replay-') as directory:
            image = Path(directory) / built.name
            shutil.copy2(built, image)
            alias = Path(directory) / 'libflint.dylib'
            alias.symlink_to(image.name)
            run('/usr/bin/xcrun', 'install_name_tool', '-id', installed, alias)
            check['replayedID'] = identity(image)
            check['replayedSHA256'] = digest(image)
            if check['replayedID'] != check['installedID'] or check['replayedSHA256'] != installed_hash:
                raise ValueError('Installed FLINT differs from the exact replay of its install-name change')
    elif raw != installed_hash:
        raise ValueError('The upstream test build and installed FLINT library differ')
    if raw != digest(built) or installed_hash != digest(installed):
        raise ValueError('The original FLINT binaries changed during verification')
    check['verified'] = True


def verify_upstream_sources(archive, source, names):
    """The executed upstream tests and install recipe must match the pinned source."""
    hashes = {}
    with tarfile.open(archive, 'r:gz') as tar:
        for name in names:
            member = tar.getmember(source.name + '/' + name)
            if not member.isfile():
                raise ValueError('Expected a regular locked FLINT source: ' + name)
            expected = hashlib.sha256(tar.extractfile(member).read()).hexdigest()
            if expected != digest(source / name):
                raise ValueError('FLINT test source differs from the locked archive: ' + name)
            hashes[name] = expected
    return hashes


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
    receipt = {'schemaVersion': 2, 'startedAt': datetime.now(timezone.utc).isoformat(),
               'sourceCommit': git_metadata('rev-parse', 'HEAD'),
               'system': platform.system(), 'architecture': platform.machine(),
               'lockedLibrary': flint, 'buildReceiptSHA256': digest(prefix / 'BuildReceipt.json'),
               'commands': [], 'verificationIssues': [],
               'scope': 'Only upstream fmpz_poly_is_squarefree, fmpz_poly_num_real_roots_sturm, '
                        'and arb_hypgeom_erfinv (which exercises erfcinv). Not the entire FLINT/Arb suite, '
                        'not product tests, and not a native Mac or UI result on Linux.'}
    libraries = []
    try:
        installed_inputs(prefix, ROOT / 'ThirdParty/native-math.lock.json')
        archive = prefix / 'cache' / flint['archive']
        if digest(archive) != flint['sha256']:
            raise ValueError('The installed source archive does not match the lock')
        suffix = '.dylib' if platform.system() == 'Darwin' else '.so'
        libraries = [(prefix / 'lib' / ('lib' + name + suffix)).resolve() for name in ('flint', 'mpfr', 'gmp')]
        receipt['installedLibrarySHA256'] = {str(p): digest(p) for p in libraries}
        built_library = (build / ('libflint' + suffix)).resolve()
        receipt['upstreamBuildLibrary'] = {'path': str(built_library), 'sha256': digest(built_library)}
        files = ['Makefile.in', 'src/test_helpers.h', 'src/fmpz_poly/test/main.c',
                 'src/fmpz_poly/test/t-is_squarefree.c', 'src/fmpz_poly/test/t-num_real_roots_sturm.c',
                 'src/arb_hypgeom/test/main.c', 'src/arb_hypgeom/test/t-erfinv.c']
        receipt['upstreamTestSourceSHA256'] = verify_upstream_sources(archive, source, files)
        try:
            verify_installation(built_library, libraries[0], output, receipt)
        except (OSError, ValueError, subprocess.TimeoutExpired) as error:
            # Keep the failure fatal, but collect the independent upstream
            # results when installed hashes and pinned sources are verified.
            receipt['verificationIssues'].append(type(error).__name__ + ': ' + str(error))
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
            transcript = log.read_text(errors='replace')
            confirmed = [name for name in tests if any(
                line.startswith(name + ' ') and 'PASS' in line for line in transcript.splitlines())]
            if confirmed != tests:
                receipt['verificationIssues'].append('Missing named upstream PASS record(s) for ' + module)
            receipt['commands'].append({'module': module, 'testFunctions': tests, 'passedFunctions': confirmed, 'argv': command,
                'cwd': str(build), 'exitCode': code, 'elapsedSeconds': time.monotonic() - started,
                'log': str(log), 'logSHA256': digest(log)})
            print(module + ': exit ' + str(code), flush=True)
        if digest(built_library) != receipt['upstreamBuildLibrary']['sha256']:
            receipt['verificationIssues'].append('FLINT build library changed during testing')
        receipt['upstreamTestSourceSHA256After'] = {name: digest(source / name) for name in files}
        if receipt['upstreamTestSourceSHA256After'] != receipt['upstreamTestSourceSHA256']:
            receipt['verificationIssues'].append('Upstream test sources changed during verification')
    except (OSError, ValueError, KeyError, tarfile.TarError) as error:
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
                      'installationCheck': receipt.get('installationCheck'),
                      'result': str(output / 'Results.json')}))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    sys.exit(main())
