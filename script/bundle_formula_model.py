#!/usr/bin/env python3
"""Build and verify the offline formula-model resources used by Axiom.

All ten original files must already be in the verified development cache. This
script never downloads them. It compiles with the selected native Xcode tools,
ships compiled weights once, and records both source and compiled-file hashes.
Python and coremlcompiler are build tools, not application runtime dependencies.
"""
import argparse
from datetime import datetime, timezone
import json
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tempfile

from prepare_formula_model_probe import LOCK, ROOT, checked_relative, sha256, verify

LOCK_SHA256 = '72eee716e21f5865899d434220392b40939d78362b27a264b676a270edc9011d'
SMALL_FILES = ('LICENSE.txt', 'README.md', 'config.json', 'tokens.txt')
MODEL_NAMES = ('encoder', 'decoder')


def file_record(path, relative):
    if path.is_symlink() or not path.is_file():
        raise ValueError('Expected a regular model resource: ' + str(path))
    return {'path': relative, 'bytes': path.stat().st_size, 'sha256': sha256(path)}


def verify_bundle(output, lock):
    if sha256(output / 'Model.lock.json') != LOCK_SHA256:
        raise ValueError('The bundled source lock differs from the pinned model lock.')
    receipt = json.loads((output / 'Manifest.json').read_text())
    source_files = [{key: item[key] for key in ('path', 'bytes', 'sha256')} for item in lock['files']]
    if receipt['schemaVersion'] != 1 or receipt['status'] != 'compiled' or receipt['modelLockSHA256'] != LOCK_SHA256:
        raise ValueError('Invalid formula-model compilation manifest.')
    if receipt['sourceFiles'] != source_files or receipt['model'] != lock['model']:
        raise ValueError('Compiled resources do not record the exact pinned source files.')
    listed = set()
    for item in receipt['bundledFiles']:
        relative = checked_relative(item['path'])
        if item['path'] in listed or item['path'] in ('Model.lock.json', 'Manifest.json'):
            raise ValueError('Duplicate or recursive bundled-file record.')
        listed.add(item['path'])
        path = output / relative
        if path.is_symlink() or path.resolve() != path.absolute():
            raise ValueError('Model resource symlinks are not accepted.')
        verify(path, item)
    members = list(output.rglob('*'))
    if any(path.is_symlink() for path in members):
        raise ValueError('Model resource symlinks are not accepted.')
    actual = {path.relative_to(output).as_posix() for path in members if path.is_file()}
    if actual != listed | {'Model.lock.json', 'Manifest.json'}:
        raise ValueError('Unlisted or missing model resource.')
    for name in MODEL_NAMES:
        if not any(path.startswith(name + '.mlmodelc/') for path in listed):
            raise ValueError('Missing compiled model: ' + name)
    for name in SMALL_FILES:
        verify(output / name, next(item for item in lock['files'] if item['path'] == name))
    return receipt


def command(arguments):
    completed = subprocess.run(arguments, text=True, capture_output=True, timeout=300, check=False)
    record = {'arguments': arguments, 'exitCode': completed.returncode,
              'stdout': completed.stdout, 'stderr': completed.stderr}
    if completed.returncode:
        raise RuntimeError('Native model compilation failed: ' + json.dumps(record))
    return record


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--model-cache', type=Path, default=ROOT / 'artifacts/formula-model-probe/model')
    parser.add_argument('--output', type=Path, required=True, help='The FormulaRecognition resource directory.')
    parser.add_argument('--verify-only', action='store_true', help='Verify an existing compiled directory without invoking Xcode.')
    parser.add_argument('--reuse-compiled', type=Path, help='Copy this fully verified compiled directory instead of compiling a second time.')
    args = parser.parse_args()
    cache, output = args.model_cache.resolve(), args.output.resolve()
    if cache == output or cache in output.parents or output in cache.parents:
        raise ValueError('The compiled output must be separate from the original model cache.')
    if args.verify_only and args.reuse_compiled:
        raise ValueError('Choose verification or reuse, not both.')
    if sha256(LOCK) != LOCK_SHA256:
        raise ValueError('The formula model lock changed; review the model/runtime contract before updating its pin.')
    lock = json.loads(LOCK.read_text())
    for item in lock['files']:
        verify(cache / checked_relative(item['path']), item)
    if args.verify_only:
        receipt = verify_bundle(output, lock)
        print(f"Verified {len(lock['files'])} original files and {len(receipt['bundledFiles'])} compiled resources; no model inference was executed.")
        return 0
    if output.exists() and not (output / 'Manifest.json').is_file() and any(output.iterdir()):
        raise ValueError('Refusing to replace a nonempty directory that is not an existing formula model pack.')
    if not args.reuse_compiled and (platform.system() != 'Darwin' or platform.machine() != 'arm64'):
        raise RuntimeError('Compiling Axiom formula resources requires macOS on Apple Silicon; no native compilation was executed.')
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='.axiom-formula-', dir=output.parent) as temporary:
        stage = Path(temporary) / 'FormulaRecognition'
        if args.reuse_compiled:
            reusable = args.reuse_compiled.resolve()
            verify_bundle(reusable, lock)
            shutil.copytree(reusable, stage)
        else:
            stage.mkdir()
            for name in SMALL_FILES:
                shutil.copyfile(cache / name, stage / name)
            shutil.copyfile(LOCK, stage / 'Model.lock.json')
            toolchain = command(['xcodebuild', '-version'])
            sdk = command(['xcrun', '--sdk', 'macosx', '--show-sdk-version'])
            if int(sdk['stdout'].strip().split('.')[0]) < 27:
                raise RuntimeError('Formula resources require the macOS 27 SDK or newer.')
            commands = [command(['xcrun', 'coremlcompiler', 'compile', str(cache / (name + '.mlpackage')), str(stage)]) for name in MODEL_NAMES]
            records = [file_record(path, path.relative_to(stage).as_posix())
                       for path in sorted(stage.rglob('*')) if path.is_file() and path.name != 'Model.lock.json']
            receipt = {'schemaVersion': 1, 'status': 'compiled', 'recordedAtUTC': datetime.now(timezone.utc).isoformat(),
                'model': lock['model'], 'modelLockSHA256': LOCK_SHA256,
                'sourceFiles': [{key: item[key] for key in ('path', 'bytes', 'sha256')} for item in lock['files']],
                'bundledFiles': records, 'originalSourceBytes': lock['totalBytes'],
                'bundledBytes': sum(item['bytes'] for item in records), 'system': platform.platform(),
                'architecture': platform.machine(), 'xcode': toolchain, 'sdk': sdk, 'compileCommands': commands,
                'nativeInferenceExecuted': False,
                'license': 'Apache-2.0 model; GPL host/converter source is not copied or linked.',
                'scriptSHA256': sha256(Path(__file__).resolve())}
            (stage / 'Manifest.json').write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + '\n')
        verify_bundle(stage, lock)
        # Only replace this explicitly selected resource directory after the
        # complete new directory has passed verification.
        backup = Path(temporary) / 'previous'
        if output.exists():
            output.rename(backup)
        try:
            stage.rename(output)
        except Exception:
            if backup.exists():
                backup.rename(output)
            raise
    print(f"{'Reused' if args.reuse_compiled else 'Compiled'} and verified offline formula resources: {output}")
    print('This build receipt is not an inference or recognition-accuracy result.')
    return 0


if __name__ == '__main__':
    try:
        sys.exit(main())
    except Exception as error:
        print(str(error), file=sys.stderr)
        sys.exit(1)
