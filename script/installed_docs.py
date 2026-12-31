#!/usr/bin/env python3
"""Install only the indexed offline guides and examples. Check the moved package byte for byte."""
import argparse
import hashlib
import json
from pathlib import Path
import posixpath
import re
from urllib.parse import urlsplit

from version import ROOT

INDEX = 'Docs/OfflineLibrary.json'
AGENTS = 'Docs/InstalledAgents.md'
EXAMPLES = {'Examples/PreCalculus.axiom', 'Examples/ParabolaAndLine.axiom',
            'Examples/functions.axiomplugin.json'}
REQUIRED = {AGENTS, 'Docs/AgentAPI.md', 'Docs/OfflineGuide.md', 'Docs/FileFormats.md',
            'Docs/ThirdPartyNotices.txt'} | EXAMPLES
LINK = re.compile(r'\[([^]\n]+)\]\(([^)\n]+)\)')


def require(ok, message):
    if not ok:
        raise ValueError(message)


def inventory(root=ROOT):
    index = root / INDEX
    require(index.is_file() and not index.is_symlink(), 'Missing original guide index')
    data = json.loads(index.read_text(encoding='utf-8'))
    require(set(data) == {'schemaVersion', 'items'} and type(data['schemaVersion']) is int
            and data['schemaVersion'] == 1 and isinstance(data['items'], list), 'Invalid guide index')
    paths, names = set(), set()
    schemas = {'Schema/' + file.name for file in (root / 'Schema').glob('*.schema.json')}
    require(len(schemas) >= 5, 'Canonical schemas missing')
    for item in data['items']:
        require(isinstance(item, dict) and set(item) == {'path', 'title', 'section'} and
                all(isinstance(v, str) and v.strip() for v in item.values()), 'Invalid offline guide entry')
        path = item['path']
        require(path in EXAMPLES | schemas or path == 'Docs/ThirdPartyNotices.txt' or
                (re.fullmatch(r'Docs/[A-Za-z0-9]+\.md', path) and
                 path not in ('Docs/DevelopmentProgress.md', 'Docs/Acceptance.md', 'Docs/ProductRequirements.md')),
                'Unexpected offline file: ' + path)
        require(path.casefold() not in names, 'Duplicate guide: ' + path)
        paths.add(path)
        names.add(path.casefold())
        file = root / path
        require(not file.is_symlink() and file.is_file() and file.stat().st_size > 0
                and file.resolve() == root.resolve() / path, 'Missing, empty or linked guide: ' + path)
    require(REQUIRED <= paths, 'Required guides are missing: ' + str(sorted(REQUIRED - paths)))
    require(schemas <= paths, 'Schema missing from the offline guide')
    return data


def source_files(root=ROOT):
    return [root / INDEX] + [root / item['path'] for item in inventory(root)['items']]


def installed_path(name):
    return 'AGENTS.md' if name == AGENTS else name


def materialize(root=ROOT):
    table = inventory(root)
    names = {item['path'] for item in table['items']}
    result = {}
    for item in table['items']:
        source = item['path']
        destination = installed_path(source)
        item['path'] = destination

        def relocate(match):
            label, raw = match.groups()
            link = urlsplit(raw)
            if link.scheme in ('http', 'https'):
                return match.group(0)
            require(not link.scheme and not link.netloc and not link.query and not raw.startswith('/'),
                    'Unexpected guide link in ' + source + ': ' + raw)
            if not link.path:
                return match.group(0)
            target = posixpath.normpath(posixpath.join(posixpath.dirname(source), link.path))
            require(not target.startswith('../') and (root / target).is_file(),
                    'Missing source link in ' + source + ': ' + raw)
            if target not in names:
                # Keep engineering traceability as text. No file: links into
                # the checkout, network fallback or embedded test artifacts.
                return label + '（仓库参考 `' + target + '`）'
            relative = posixpath.relpath(installed_path(target), posixpath.dirname(destination) or '.')
            if link.fragment:
                relative += '#' + link.fragment
            return '[' + label + '](' + relative + ')'

        raw = (root / source).read_bytes()
        if source.endswith('.md'):
            raw = LINK.sub(relocate, raw.decode('utf-8')).encode('utf-8')
        result[destination] = raw
    result[INDEX] = (json.dumps(table, ensure_ascii=False, indent=2) + '\n').encode('utf-8')
    return result


def verify(resources, root=ROOT):
    expected = materialize(root)
    require(not resources.is_symlink() and resources.is_dir(), 'Missing application Resources directory')
    found = set()
    for folder in ('Docs', 'Examples', 'Schema'):
        directory = resources / folder
        require(not directory.is_symlink() and directory.is_dir(), 'Missing or linked ' + folder)
        for file in directory.iterdir():
            require(not file.is_symlink() and file.is_file(), 'Unexpected directory or link: ' + str(file))
            found.add(file.relative_to(resources).as_posix())
    found.add('AGENTS.md')
    require(found == set(expected), 'Guide inventory differs: ' + str(sorted(found ^ set(expected))))
    hashes = {}
    for name, raw in expected.items():
        file = resources / name
        require(not file.is_symlink() and file.is_file() and file.read_bytes() == raw,
                'Missing or changed offline material: ' + name)
        hashes[name] = hashlib.sha256(raw).hexdigest()
    return {'files': hashes, 'bytes': sum(map(len, expected.values())),
            'schemaNames': sorted(Path(n).name for n in hashes if n.startswith('Schema/')), 'examples': sorted(EXAMPLES)}


def install(resources, root=ROOT):
    expected = materialize(root)
    require(resources.is_dir() and not resources.is_symlink(), 'Invalid staging directory')
    for item in ('Docs', 'Examples', 'Schema', 'AGENTS.md'):
        candidate = resources / item
        require(not candidate.exists() and not candidate.is_symlink(), 'Refusing to overlay ' + str(candidate))
    for name, raw in expected.items():
        target = resources / name
        target.parent.mkdir(parents=True, exist_ok=True)
        with target.open('xb') as stream:
            stream.write(raw)
    return verify(resources, root)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('operation', choices=['install', 'verify'])
    parser.add_argument('resources', type=Path)
    args = parser.parse_args()
    result = (install if args.operation == 'install' else verify)(args.resources)
    print(json.dumps({'installedFiles': len(result['files']), 'bytes': result['bytes'],
                      'exampleCount': len(result['examples']), 'schemas': result['schemaNames']}))


if __name__ == '__main__':
    main()
