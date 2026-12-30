#!/usr/bin/env python3
"""Acquire and verify the locked, isolated Core ML formula probe inputs.

Development preparation only. No model is compiled or executed by this script;
inference uses the separate Swift/Core ML executable on an Apple Silicon Mac.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path, PurePosixPath
import platform
import re
import sys
import time
from urllib.request import Request, urlopen
import zipfile

ROOT = Path(__file__).resolve().parents[1]
LOCK = ROOT / 'ThirdParty/formula-model-probe.lock.json'


def sha256(path):
    digest = hashlib.sha256()
    with path.open('rb') as stream:
        while chunk := stream.read(1024 * 1024):
            digest.update(chunk)
    return digest.hexdigest()


def checked_relative(value):
    path = PurePosixPath(value)
    if path.is_absolute() or not path.parts or any(part in ('..', '.') for part in path.parts):
        raise ValueError('Expected a relative locked path: ' + value)
    return Path(*path.parts)


def verify(path, item):
    if not path.is_file() or path.stat().st_size != item['bytes']:
        raise ValueError('Missing file or wrong size: ' + str(path))
    actual = sha256(path)
    if actual != item['sha256']:
        raise ValueError('SHA256 mismatch: ' + str(path))
    return actual


def acquire(item, cache, offline):
    began = time.monotonic()
    target = cache / checked_relative(item['path'])
    method = 'verified-existing'
    if target.exists():
        actual = verify(target, item)
    else:
        if offline:
            raise FileNotFoundError('Verification-only mode needs the cached file: ' + str(target))
        method = 'downloaded-and-verified'
        target.parent.mkdir(parents=True, exist_ok=True)
        temporary = target.with_name(target.name + '.partial')
        digest, size = hashlib.sha256(), 0
        try:
            request = Request(item['url'], headers={'User-Agent': 'Axiom-development-formula-probe/1'})
            with urlopen(request, timeout=45) as response, temporary.open('wb') as stream:
                while chunk := response.read(1024 * 1024):
                    size += len(chunk)
                    if size > item['bytes']:
                        raise ValueError('Download exceeds locked size: ' + item['path'])
                    stream.write(chunk)
                    digest.update(chunk)
            actual = digest.hexdigest()
            if size != item['bytes'] or actual != item['sha256']:
                raise ValueError('Downloaded bytes do not match the lock: ' + item['path'])
            temporary.replace(target)
        finally:
            temporary.unlink(missing_ok=True)
    print(method + ': ' + item['path'], flush=True)
    return {'path': item['path'], 'url': item['url'], 'bytes': item['bytes'],
            'sha256': actual, 'method': method,
            'elapsedSeconds': time.monotonic() - began}


def write_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_name(path.name + '.partial')
    temporary.write_text(json.dumps(value, ensure_ascii=False, indent=2) + '\n')
    temporary.replace(path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--cache', type=Path, default=ROOT / 'artifacts/formula-model-probe/model')
    parser.add_argument('--fixtures', type=Path, default=ROOT / 'artifacts/formula-model-probe/fixtures')
    parser.add_argument('--output', type=Path, default=ROOT / 'artifacts/formula-model-probe/preparation.json')
    parser.add_argument('--verify-only', action='store_true', help='Do not use the network; verify existing model bytes.')
    args = parser.parse_args()
    cache, fixtures, output = (value.resolve() for value in (args.cache, args.fixtures, args.output))
    receipt = {'schemaVersion': 1, 'recordedAtUTC': datetime.now(timezone.utc).isoformat(),
        'status': 'preparing', 'nativeInferenceExecuted': False, 'acceptanceClaim': False,
        'system': platform.system(), 'architecture': platform.machine(),
        'modelDirectory': str(cache), 'fixtureDirectory': str(fixtures),
        'verifyOnly': args.verify_only, 'files': [], 'cases': [], 'errors': []}
    try:
        lock = json.loads(LOCK.read_text())
        if lock['schemaVersion'] != 1:
            raise ValueError('Unsupported formula probe lock schema')
        receipt['lockSHA256'] = sha256(LOCK)
        receipt['preparationScriptSHA256'] = sha256(Path(__file__).resolve())
        swift_source = ROOT / 'script/probe_coreml_formula.swift'
        receipt['swiftProbeSHA256'] = sha256(swift_source) if swift_source.is_file() else None
        receipt['model'] = lock['model']
        prefix = ('https://huggingface.co/' + lock['model']['convertedRepository']
                  + '/resolve/' + lock['model']['convertedRevision'] + '/')
        paths = set()
        for item in lock['files']:
            checked_relative(item['path'])
            if item['path'] in paths or item['url'] != prefix + item['path']:
                raise ValueError('Duplicate file or unpinned source in lock')
            if not isinstance(item['bytes'], int) or item['bytes'] <= 0 or not re.fullmatch('[0-9a-f]{64}', item['sha256']):
                raise ValueError('Invalid locked size/hash')
            paths.add(item['path'])
        if sum(item['bytes'] for item in lock['files']) != lock['totalBytes']:
            raise ValueError('Model total does not match the lock')
        with ThreadPoolExecutor(max_workers=3) as pool:
            futures = {pool.submit(acquire, item, cache, args.verify_only): item['path'] for item in lock['files']}
            for future in as_completed(futures):
                try:
                    receipt['files'].append(future.result())
                except Exception as error:
                    receipt['errors'].append({'file': futures[future], 'type': type(error).__name__, 'message': str(error)})
        receipt['files'].sort(key=lambda item: item['path'])
        if receipt['errors']:
            raise RuntimeError('One or more locked model files failed verification')
        archive = lock['fixtureArchive']
        archive_path = ROOT / checked_relative(archive['path'])
        verify(archive_path, archive)
        receipt['fixtureArchive'] = archive
        fixtures.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(archive_path) as source:
            for case in lock['cases']:
                if not re.fullmatch('[a-z0-9][a-z0-9-]*', case['id']):
                    raise ValueError('Invalid fixture identifier')
                info = source.getinfo(case['archiveMember'])
                if info.file_size != case['bytes']:
                    raise ValueError('Fixture size mismatch: ' + case['id'])
                raw = source.read(info)
                if hashlib.sha256(raw).hexdigest() != case['sha256']:
                    raise ValueError('Fixture hash mismatch: ' + case['id'])
                target = fixtures / (case['id'] + '.png')
                if target.exists():
                    verify(target, case)
                else:
                    target.write_bytes(raw)
                receipt['cases'].append({**case, 'imagePath': str(target)})
        # The publisher notice in the repository is the exact licensed text.
        notice = ROOT / 'ThirdParty/Licenses/pp-formulanet-coreml-LICENSE.txt'
        verify(notice, next(item for item in lock['files'] if item['path'] == 'LICENSE.txt'))
        receipt['verifiedBytes'] = sum(item['bytes'] for item in receipt['files'])
        receipt['status'] = 'prepared'
    except Exception as error:
        receipt['status'] = 'failed'
        receipt['errors'].append({'type': type(error).__name__, 'message': str(error)})
    receipt['finishedAtUTC'] = datetime.now(timezone.utc).isoformat()
    write_json(output, receipt)
    print('Preparation receipt: ' + str(output), flush=True)
    if receipt['status'] != 'prepared':
        for error in receipt['errors']:
            print(error['message'], file=sys.stderr)
        return 1
    print('Locked model files and original images verified; native Core ML inference has not been executed.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
