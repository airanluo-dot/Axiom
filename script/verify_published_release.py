#!/usr/bin/env python3
"""Read back the published tag and anonymously download the four public files. Never upload."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
from urllib.request import Request, urlopen

from distribution import (CHECKSUMS, MANIFEST, checksum, git_head, names, read_json, regular,
                          require, validate_source, verify_payload)
from release_gate import source_fingerprint
from version import ROOT, version

REPOSITORY = 'airanluo-dot/Axiom'


def validate_public_metadata(release, candidate, directory, notes):
    tag = candidate['tag']
    expected = set(names(candidate)) | {CHECKSUMS, MANIFEST}
    require(release.get('tag_name') == tag and release.get('name') == candidate['title']
            and release.get('draft') is False and release.get('prerelease') is (candidate['channel'] == 'beta')
            and release.get('html_url') == 'https://github.com/' + REPOSITORY + '/releases/tag/' + tag,
            'Release identity, channel or publication state differs')
    require(release.get('body', '').replace('\r\n', '\n').strip() == notes.strip(),
            'Published notes differ from the accepted source')
    assets = release.get('assets')
    require(isinstance(assets, list) and len(assets) == len(expected)
            and {item['name'] for item in assets} == expected, 'Unexpected public asset list')
    for item in assets:
        file = regular(directory / item['name'])
        link = f"https://github.com/{REPOSITORY}/releases/download/{tag}/{file.name}"
        require(item.get('state') == 'uploaded' and item.get('browser_download_url') == link
                and type(item.get('size')) is int and item['size'] == file.stat().st_size,
                'Wrong public file identity: ' + file.name)
        if item.get('digest') is not None:
            require(item['digest'] == 'sha256:' + checksum(file), 'Server digest differs: ' + file.name)
    return assets


def verify_downloaded(directory, original, candidate, commit, fingerprint):
    files = set(names(candidate)) | {CHECKSUMS, MANIFEST}
    require({item.name for item in directory.iterdir()} == files, 'Unexpected download contents')
    for name in (CHECKSUMS, MANIFEST):
        require(regular(directory / name).read_bytes() == regular(original / name).read_bytes(),
                'Downloaded metadata differs: ' + name)
    manifest = read_json(directory / MANIFEST)
    validate_source(manifest, candidate, commit, fingerprint)
    return verify_payload(directory, candidate, manifest)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--repository', required=True)
    args = parser.parse_args()
    require(args.repository == REPOSITORY, 'Unexpected release repository')
    v = version()
    tag, commit = v['tag'], git_head()
    reference = 'refs/tags/' + tag
    refs = subprocess.check_output(['git', 'ls-remote', '--tags', 'origin', reference, reference + '^{}'],
                                   text=True, cwd=ROOT, timeout=90)
    targets = {line.split()[1]: line.split()[0] for line in refs.splitlines()}
    require(reference in targets and targets.get(reference + '^{}', targets[reference]) == commit,
            'Published Git tag targets a different source commit')
    local = ROOT / 'dist'
    notes = (ROOT / 'Docs/ReleaseNotes' / (tag + '.md')).read_text()
    release = json.loads(subprocess.check_output(['gh', 'api', 'repos/' + REPOSITORY + '/releases/tags/' + tag],
                                                 text=True, timeout=90))
    assets = validate_public_metadata(release, v, local, notes)
    with tempfile.TemporaryDirectory(prefix='axiom-public-release-') as scratch:
        folder = Path(scratch)
        for asset in assets:
            # Check the browser-facing link with no GitHub credentials. A
            # private service token must not make an unreachable release pass.
            req = Request(asset['browser_download_url'], headers={'User-Agent': 'Axiom-public-download-check'})
            with urlopen(req, timeout=180) as response, (folder / asset['name']).open('xb') as stream:
                require(response.status == 200 and response.geturl().startswith('https://'),
                        'Public HTTPS download unavailable: ' + asset['name'])
                shutil.copyfileobj(response, stream, length=1024 * 1024)
        checked = verify_downloaded(folder, local, v, commit, source_fingerprint())
    report = {'release': release['html_url'], 'commit': commit, 'files': checked,
              'publicDownloadVerified': True, 'metadataIdentical': True}
    (ROOT / 'artifacts').mkdir(exist_ok=True)
    (ROOT / 'artifacts/PublishedDownloads.json').write_text(json.dumps(report, indent=2) + '\n')
    print(json.dumps(report))


if __name__ == '__main__':
    main()
