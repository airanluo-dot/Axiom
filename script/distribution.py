"""File and source identity checks shared by packaging, release and download verification."""
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import unicodedata

from version import ROOT

MANIFEST = 'BuildManifest.json'
CHECKSUMS = 'SHA256SUMS.txt'
SIGNATURES = ('ad-hoc', 'developer-id', 'other-verified-signature')


def require(value, reason):
    if not value:
        raise ValueError(reason)


def regular(path):
    require(path.is_file() and not path.is_symlink(), 'Missing or linked regular file: ' + str(path))
    return path


def read_json(path):
    def unique(pairs):
        result = {}
        for key, value in pairs:
            require(key not in result, 'Duplicate JSON key: ' + key)
            result[key] = value
        return result

    def invalid(text):
        raise ValueError('Non-finite JSON value: ' + text)

    data = json.loads(regular(path).read_bytes(), object_pairs_hook=unique, parse_constant=invalid)
    require(isinstance(data, dict), 'Expected an object in ' + str(path))
    return data


def git_head():
    commit = subprocess.check_output(['git', '-c', 'safe.directory=' + str(ROOT), 'rev-parse',
                                      '--verify', 'HEAD^{commit}'], cwd=ROOT, text=True).strip()
    require(re.fullmatch('[0-9a-f]{40}', commit), 'Cannot identify the current release commit')
    return commit


def checksum(path):
    digest = hashlib.sha256()
    with regular(path).open('rb') as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b''):
            digest.update(chunk)
    return digest.hexdigest()


def names(candidate):
    prefix = 'Axiom-' + candidate['semver'] + '-macos-arm64'
    return (prefix + '.dmg', prefix + '.zip')


def records(directory, candidate):
    require(directory.is_dir() and not directory.is_symlink(), 'Missing or linked distribution directory')
    output = []
    for name in names(candidate):
        path = regular(directory / name)
        size = path.stat().st_size
        require(size > 0, 'Empty installer: ' + name)
        output.append({'name': name, 'bytes': size, 'sha256': checksum(path)})
    return output


def checksum_text(items):
    return ''.join(row['sha256'] + '  ' + row['name'] + '\n' for row in items)


def verify_payload(directory, candidate, manifest):
    # Only open the two names derived from the canonical version. Never treat
    # a path in a manifest or checksum file as an input path.
    items = records(directory, candidate)
    entries = manifest.get('files')
    require(isinstance(entries, list) and all(isinstance(row, dict) and type(row.get('bytes')) is int
            for row in entries) and entries == items, 'Installer names, lengths or digests differ from the manifest')
    require(regular(directory / CHECKSUMS).read_bytes() == checksum_text(items).encode('ascii'),
            'SHA256SUMS.txt does not match both installer files')
    return items


def validate_source(manifest, candidate, commit, fingerprint):
    require(type(manifest.get('schemaVersion')) is int and manifest['schemaVersion'] == 2,
            'Unknown distribution manifest version')
    require(manifest.get('release') == candidate['semver'] and manifest.get('target') == candidate['tag']
            and manifest.get('title') == candidate['title'] and manifest.get('channel') == candidate['channel']
            and type(manifest.get('build')) is int and manifest['build'] == candidate['build'],
            'Distribution version differs from the canonical release')
    require(re.fullmatch('[0-9a-f]{40}', commit) and manifest.get('commit') == commit,
            'Distribution belongs to a different commit')
    require(re.fullmatch('[0-9a-f]{64}', fingerprint) and manifest.get('sourceFingerprint') == fingerprint,
            'Distribution belongs to different source inputs')
    require(manifest.get('architecture') == 'arm64' and manifest.get('signature') in SIGNATURES,
            'Expected a verified ARM64 signature classification')
    ticket = manifest.get('notarized')
    require(type(ticket) is bool and (not ticket or manifest['signature'] == 'developer-id'),
            'Inconsistent notarization metadata')
    require(manifest.get('notarizationCheck') == ('validated-staple' if ticket else 'no-verified-staple'),
            'Unverified notarization label')
    tree = manifest.get('applicationTree')
    require(isinstance(tree, dict) and type(tree.get('entries')) is int and tree['entries'] > 0
            and type(tree.get('fileBytes')) is int and tree['fileBytes'] > 0
            and isinstance(tree.get('sha256'), str) and re.fullmatch('[0-9a-f]{64}', tree['sha256']),
            'Missing application file tree digest')
    require(manifest.get('physicalMacAcceptance') == 'not-established-by-this-script',
            'Packaging cannot establish physical acceptance')


def bundle_tree(app):
    """Hash the entire installed file tree, including symlink targets and executable flags."""
    require(app.is_dir() and not app.is_symlink(), 'Invalid application root: ' + str(app))
    root = app.resolve(strict=True)
    rows = {}
    total = 0
    for path in app.rglob('*'):
        name = unicodedata.normalize('NFC', path.relative_to(app).as_posix())
        require(name not in rows, 'Colliding normalized bundle entries: ' + name)
        mode = path.lstat().st_mode
        if stat.S_ISLNK(mode):
            target = os.readlink(path)
            require(not Path(target).is_absolute() and path.resolve(strict=True).is_relative_to(root),
                    'Application link escapes its bundle: ' + name)
            rows[name] = ['link', unicodedata.normalize('NFC', target)]
        elif stat.S_ISDIR(mode):
            rows[name] = ['directory']
        else:
            require(stat.S_ISREG(mode), 'Non-regular application resource: ' + name)
            size = path.stat().st_size
            rows[name] = ['file', size, bool(mode & 0o111), checksum(path)]
            total += size
    require(rows and total > 0, 'Empty application bundle')
    raw = json.dumps(rows, sort_keys=True, ensure_ascii=False, separators=(',', ':')).encode()
    return {'entries': len(rows), 'fileBytes': total, 'sha256': hashlib.sha256(raw).hexdigest()}


def check_inspection(receipt, manifest, manifest_path, checksum_path):
    require(receipt.get('passed') is True and receipt.get('verificationIssues') == []
            and receipt.get('manifestSHA256') == checksum(manifest_path)
            and receipt.get('checksumsSHA256') == checksum(checksum_path),
            'No successful inspection for these exact distribution files')
    for key in ('commit', 'sourceFingerprint', 'target', 'build', 'architecture'):
        require(receipt.get(key) == manifest[key], 'Installer inspection mismatch: ' + key)
    require(receipt.get('diskImageVerified') is True and receipt.get('diskImageDetached') is True,
            'Disk image verification and detach are required')
    observed = receipt.get('applications')
    require(isinstance(observed, dict) and set(observed) == {'original', 'dmg', 'zip'},
            'Both installers and the staged application must be inspected')
    for kind, sample in observed.items():
        require(isinstance(sample, dict) and sample.get('tree') == manifest['applicationTree']
                and sample.get('signature') == manifest['signature'] and sample.get('codesignVerified') is True
                and sample.get('notarized') is manifest['notarized']
                and sample.get('executableArchitectures') == {n: ['arm64'] for n in EXECUTABLES}
                and sample.get('version') == manifest['release']
                and sample.get('cliVersion') == sample.get('mcpVersion') == manifest['release']
                and sample.get('build') == sample.get('cliBuild') == str(manifest['build']),
                'Application verification failed for ' + kind)


EXECUTABLES = ('MacOS/Axiom', 'Helpers/axiom', 'Helpers/axiom-mcp')
