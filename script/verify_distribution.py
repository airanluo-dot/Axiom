#!/usr/bin/env python3
"""Inspect the real staged app, mounted DMG and extracted ZIP independently on an ARM64 Mac."""
from contextlib import contextmanager
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import platform
import plistlib
import shutil
import subprocess
import sys
import tempfile

from app_icon import check_installation, check_source
from artifact_manifest import signature_state
from distribution import (CHECKSUMS, EXECUTABLES, MANIFEST, bundle_tree, check_inspection, checksum,
                          git_head, names, read_json, regular, require, validate_source, verify_payload)
from document_handlers import validate_handlers
from installed_docs import verify as verify_guides
from release_gate import source_fingerprint
from version import ROOT, version


def inspect_application(app, manifest, candidate, cwd):
    info = plistlib.loads(regular(app / 'Contents/Info.plist').read_bytes())
    expected = {'CFBundleIdentifier': 'io.github.airanluo-dot.Axiom', 'CFBundleExecutable': 'Axiom',
                'CFBundleShortVersionString': candidate['marketing'], 'CFBundleVersion': str(candidate['build']),
                'AxiomReleaseVersion': candidate['semver'], 'AxiomDisplayVersion': candidate['title'],
                'AxiomReleaseChannel': candidate['channel'], 'LSMinimumSystemVersion': '27.0',
                'AxiomBetaNumber': candidate['prerelease'][1] if candidate['prerelease'] else ''}
    require(all(info.get(k) == value for k, value in expected.items()), 'Info.plist disagrees with the version source')
    ranks = validate_handlers(info)
    tree = bundle_tree(app)
    require(tree == manifest['applicationTree'], 'Unpacked app differs from original signed file tree')
    signature, notarized = signature_state(app)
    require(signature == manifest['signature'] and notarized is manifest['notarized'],
            'Unpacked signature or stapled ticket differs from original')
    require(verify_guides(app / 'Contents/Resources') == manifest['offlineGuides'], 'Bundled guides changed')
    architectures = {}
    for name in EXECUTABLES:
        binary = regular(app / 'Contents' / name)
        require(os.access(binary, os.X_OK), 'Installed program is not executable: ' + name)
        arch = subprocess.check_output(['lipo', '-archs', str(binary)], text=True, timeout=60).split()
        require(arch == ['arm64'], 'Unexpected Mach-O architectures: ' + name)
        architectures[name] = arch
    environment = {k: os.environ[k] for k in ('HOME', 'TMPDIR', 'LANG', 'USER', 'LOGNAME') if k in os.environ}
    environment['PATH'] = '/usr/bin:/bin:/usr/sbin:/sbin'

    def helper(name):
        return subprocess.check_output([str(app / 'Contents/Helpers' / name), '--version'], env=environment,
                                       cwd=cwd, text=True, timeout=90).strip()

    cli = json.loads(helper('axiom'))
    mcp = helper('axiom-mcp')
    require(cli.get('version') == mcp == candidate['semver'] and cli.get('build') == str(candidate['build']),
            'Packaged helper version mismatch')
    return {'documentHandlerRanks': ranks, 'appIcon': check_installation(app, info), 'tree': tree, 'codesignVerified': True, 'signature': signature, 'notarized': notarized,
            'version': info['AxiomReleaseVersion'], 'build': info['CFBundleVersion'],
            'cliVersion': cli['version'], 'cliBuild': cli['build'], 'mcpVersion': mcp,
            'executableArchitectures': architectures}


@contextmanager
def mounted_dmg(path, receipt):
    # The mount point is deliberately separate from all recursively cleaned
    # scratch space. Never walk or remove a still-mounted volume on failure.
    mount = Path(tempfile.mkdtemp(prefix='axiom-readonly-')).resolve()
    attached = False
    try:
        subprocess.run(['hdiutil', 'verify', str(path)], check=True, timeout=300)
        receipt['diskImageVerified'] = True
        subprocess.run(['hdiutil', 'attach', '-readonly', '-nobrowse', '-noautoopen',
                        '-mountpoint', str(mount), str(path)], check=True, timeout=300)
        attached = True
        require(mount.is_mount(), 'hdiutil did not mount the expected distribution volume')
        require((mount / 'Applications').is_symlink() and os.readlink(mount / 'Applications') == '/Applications',
                'The DMG installation shortcut differs')
        yield mount / 'Axiom.app'
    finally:
        if attached or mount.is_mount():
            subprocess.run(['hdiutil', 'detach', str(mount)], check=True, timeout=150)
            receipt['diskImageDetached'] = not mount.is_mount()
        if mount.is_dir() and not mount.is_mount():
            mount.rmdir()


@contextmanager
def unpacked_zip(path):
    with tempfile.TemporaryDirectory(prefix='axiom-install-') as scratch:
        folder = Path(scratch).resolve()
        subprocess.run(['ditto', '-x', '-k', str(path), str(folder)], check=True, timeout=300)
        require({file.name for file in folder.iterdir()} == {'Axiom.app'}, 'Unexpected ZIP root contents')
        yield folder / 'Axiom.app'


def main():
    directory = ROOT / 'dist'
    output = ROOT / 'artifacts/distribution'
    output.mkdir(parents=True, exist_ok=True)
    v = version()
    report = dict(schemaVersion=1, commit=git_head(), sourceFingerprint=source_fingerprint(),
                  target=v['tag'], build=v['build'], architecture=platform.machine(), passed=False,
                  startedUTC=datetime.now(timezone.utc).isoformat(), applications={}, verificationIssues=[],
                  diskImageVerified=False, diskImageDetached=False, physicalMacAcceptance='pending')

    def retain():
        (output / 'Inspection.json').write_text(json.dumps(report, indent=2) + '\n')

    retain()
    try:
        require(platform.system() == 'Darwin' and platform.machine() == 'arm64'
                and platform.mac_ver()[0].split('.')[0] == '27', 'macOS 27 on ARM64 is required')
        report['iconSources'] = check_source()
        manifest = read_json(directory / MANIFEST)
        validate_source(manifest, v, report['commit'], report['sourceFingerprint'])
        verify_payload(directory, v, manifest)
        for name, field in ((MANIFEST, 'manifestSHA256'), (CHECKSUMS, 'checksumsSHA256')):
            report[field] = checksum(directory / name)
            shutil.copyfile(directory / name, output / name)
        dmg, archive = (directory / name for name in names(v))
        with tempfile.TemporaryDirectory(prefix='axiom-helper-cwd-') as work:
            # A failed DMG must not suppress the ZIP diagnostics or vice versa.
            for label, location in [('original', None), ('dmg', mounted_dmg(dmg, report)),
                                    ('zip', unpacked_zip(archive))]:
                try:
                    if location is None:
                        sample = inspect_application(directory / 'Axiom.app', manifest, v, work)
                    else:
                        with location as app:
                            sample = inspect_application(app, manifest, v, work)
                    report['applications'][label] = sample
                except Exception as error:
                    report['verificationIssues'].append(label + ': ' + str(error))
                retain()
        require(not report['verificationIssues'], 'One or more application inspections failed')
        icon = report['applications']['original']['appIcon']
        require(all(sample['appIcon'] == icon for sample in report['applications'].values()),
                'Installer icons differ from the staged app')
        subprocess.run(['xcrun', 'swift', str(ROOT / 'script/InspectAppIcon.swift'),
                        str(directory / 'Axiom.app'), str(output)], check=True, timeout=150)
        report['workspaceIconPreviews'] = {str(size): checksum(output / f'AppIcon-{size}.png')
                                           for size in (32, 256)}
        require(report['commit'] == git_head() and report['sourceFingerprint'] == source_fingerprint(),
                'The source changed during inspection')
        report['passed'] = True
        check_inspection(report, manifest, directory / MANIFEST, directory / CHECKSUMS)
    except Exception as error:
        report['passed'] = False
        report['verificationIssues'].append(str(error))
    report['finishedUTC'] = datetime.now(timezone.utc).isoformat()
    retain()
    print(json.dumps({k: report[k] for k in ('target', 'passed', 'verificationIssues')}))
    return 0 if report['passed'] else 1


if __name__ == '__main__':
    sys.exit(main())
