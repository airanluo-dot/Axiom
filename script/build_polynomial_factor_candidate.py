#!/usr/bin/env python3
"""Build the locked FLINT candidate in isolation; never mutate .native-math."""
import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import platform
import shlex
import shutil
import subprocess
import tarfile

ROOT = Path(__file__).resolve().parent.parent
LOCK = ROOT / 'ThirdParty/flint-factor-candidate.lock.json'


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def run(arguments, *, cwd, environment, log):
    with log.open('a') as stream:
        stream.write('\n$ ' + shlex.join(map(str, arguments)) + '\n')
        stream.flush()
        subprocess.run(list(map(str, arguments)), cwd=cwd, env=environment,
                       stdout=stream, stderr=subprocess.STDOUT, check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--prefix', type=Path, default=ROOT / 'artifacts/factor-native')
    parser.add_argument('--native-prefix', type=Path, default=ROOT / '.native-math')
    parser.add_argument('--jobs', type=int, default=2)
    parser.add_argument('--check', action='store_true', help='Run the upstream fmpq_poly and fmpz_poly_factor modules only')
    args = parser.parse_args()
    if args.jobs < 1:
        raise SystemExit('At least one build job is required.')
    prefix, native = args.prefix.resolve(), args.native_prefix.resolve()
    shared = (ROOT / '.native-math').resolve()
    if any(prefix == path or prefix in path.parents or path in prefix.parents for path in (native, shared)):
        raise SystemExit('The candidate prefix must be separate from all existing native-math dependencies.')
    system = platform.system()
    if system not in ('Darwin', 'Linux') or (system == 'Darwin' and platform.machine() != 'arm64'):
        raise SystemExit('Use an ARM64 Mac for native validation or Linux for portable verification.')
    lock = json.loads(LOCK.read_text())
    native_lock = json.loads((ROOT / 'ThirdParty/native-math.lock.json').read_text())
    dependency_versions = {item['name']: item['version'] for item in native_lock['libraries'] if item['name'] in ('gmp', 'mpfr')}
    extension = '.dylib' if system == 'Darwin' else '.so'
    inputs = [native / 'include/gmp.h', native / 'include/mpfr.h', native / 'BuildReceipt.json']
    inputs += [(native / ('lib/lib' + name + extension)).resolve() for name in ('gmp', 'mpfr')]
    if not all(path.is_file() for path in inputs):
        raise SystemExit('The existing locked GMP/MPFR headers, libraries and receipt must be available read-only.')
    original_dependencies = {str(path): digest(path) for path in inputs}
    for directory in ('cache', 'src', 'build', 'logs', 'install', 'licenses'):
        (prefix / directory).mkdir(parents=True, exist_ok=True)
    archive = prefix / 'cache' / lock['archive']
    environment = dict(os.environ)
    environment.setdefault('CC', 'clang' if system == 'Darwin' else 'cc')
    environment['CFLAGS'] = '-O2 -fPIC' + (' -arch arm64 -mmacosx-version-min=27.0' if system == 'Darwin' else '')
    environment['CPPFLAGS'] = '-I' + str(native / 'include')
    environment['LDFLAGS'] = '-L' + str(native / 'lib') + ' -Wl,-rpath,' + str(native / 'lib')
    if system == 'Darwin':
        environment['MACOSX_DEPLOYMENT_TARGET'] = '27.0'
        environment['LDFLAGS'] += ' -arch arm64 -mmacosx-version-min=27.0'
    loader_variable = 'DYLD_LIBRARY_PATH' if system == 'Darwin' else 'LD_LIBRARY_PATH'
    environment[loader_variable] = str(native / 'lib') + (':' + environment[loader_variable] if environment.get(loader_variable) else '')
    compiler = subprocess.check_output(shlex.split(environment['CC']) + ['--version'], text=True).splitlines()[0]
    identity = {'lockSHA256': digest(LOCK), 'buildScriptSHA256': digest(Path(__file__)),
                'system': system, 'architecture': platform.machine(), 'compiler': compiler,
                'deploymentTarget': '27.0' if system == 'Darwin' else None,
                'nativePrefix': str(native), 'dependencyVersions': dependency_versions,
                'dependencySHA256': original_dependencies,
                'flags': {key: environment[key] for key in ('CC', 'CFLAGS', 'CPPFLAGS', 'LDFLAGS')}}
    receipt_path = prefix / 'BuildReceipt.json'
    if receipt_path.is_file():
        prior = json.loads(receipt_path.read_text())
        if (prior.get('identity') == identity and prior.get('passed') and prior.get('artifacts')
                and all((prefix / item['path']).is_file() and digest(prefix / item['path']) == item['sha256'] for item in prior['artifacts'])
                and (not args.check or prior.get('upstreamPolynomialTests') == 'passed')):
            print(json.dumps({'passed': True, 'reusedVerifiedBuild': True, 'receipt': str(receipt_path)}))
            return 0
    receipt = {'schemaVersion': 1, 'startedAt': datetime.now(timezone.utc).isoformat(), 'identity': identity,
               'source': lock, 'passed': False, 'upstreamPolynomialTests': 'not-run',
               'scope': 'Isolated candidate library build, not Axiom linkage, macOS acceptance, or a release.'}
    log = prefix / 'logs/build.log'
    log.write_text('')
    try:
        if not archive.is_file():
            temporary = archive.with_suffix(archive.suffix + '.download')
            run(['curl', '--fail', '--location', '--proto', '=https', '--max-redirs', '5',
                 '--connect-timeout', '20', '--max-time', '180', lock['source'], '-o', temporary],
                cwd=prefix, environment=environment, log=log)
            if digest(temporary) != lock['sha256']:
                raise ValueError('Downloaded source differs from its lock.')
            temporary.replace(archive)
        if digest(archive) != lock['sha256']:
            raise ValueError('Cached source differs from its lock.')
        source = prefix / 'src' / ('flint-' + lock['version'])
        build = prefix / 'build/flint'
        if source.exists():
            shutil.rmtree(source)
        if build.exists():
            shutil.rmtree(build)
        build.mkdir()
        with tarfile.open(archive) as stream:
            stream.extractall(prefix / 'src', filter='data')
        for name in lock['licenseFiles']:
            shutil.copyfile(source / name, prefix / 'licenses' / name)
        arguments = [source / 'configure', '--prefix=' + str(prefix / 'install'),
                     '--with-gmp=' + str(native), '--with-mpfr=' + str(native),
                     '--enable-shared', '--disable-static', '--enable-thread-safe',
                     '--enable-reentrant', '--disable-gmp-internals', '--disable-debug']
        receipt['configureArguments'] = list(map(str, arguments))
        run(arguments, cwd=build, environment=environment, log=log)
        run(['make', '-j' + str(args.jobs)], cwd=build, environment=environment, log=log)
        if args.check:
            # Only the ordinary rational-polynomial and polynomial-factor modules
            # belong to this task. Do not run unrelated number-theory tests.
            run(['make', '-j' + str(args.jobs), 'check', 'MOD=fmpq_poly fmpz_poly_factor'],
                cwd=build, environment=environment, log=log)
            receipt['upstreamPolynomialTests'] = 'passed'
        run(['make', 'install'], cwd=build, environment=environment, log=log)
        artifacts = sorted(path for base in ('install/include', 'install/lib', 'licenses')
                           for path in (prefix / base).rglob('*') if path.is_file())
        receipt['artifacts'] = [{'path': str(path.relative_to(prefix)), 'sha256': digest(path)} for path in artifacts]
        receipt['passed'] = True
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        receipt['error'] = str(error)
    finally:
        receipt['dependencySHA256After'] = {str(path): digest(path) for path in inputs}
        if receipt['dependencySHA256After'] != original_dependencies:
            receipt['passed'] = False
            receipt['dependencyError'] = 'An existing native dependency changed during the isolated build.'
        receipt['logSHA256'] = digest(log)
        receipt['finishedAt'] = datetime.now(timezone.utc).isoformat()
        receipt_path.write_text(json.dumps(receipt, indent=2) + '\n')
    print(json.dumps({'passed': receipt['passed'], 'upstreamPolynomialTests': receipt['upstreamPolynomialTests'],
                      'receipt': str(receipt_path), 'log': str(log), 'error': receipt.get('error')}))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
