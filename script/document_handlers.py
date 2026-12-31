#!/usr/bin/env python3
"""Keep Finder document claims on the staged Axiom app, never on build intermediates."""
import argparse
from pathlib import Path
import plistlib

from version import version

WORKSPACE = 'io.github.airanluo-dot.axiom.workspace'
RANKS = {WORKSPACE: 'Owner', 'public.json': 'Alternate'}


def validate_handlers(info, *, packaged=True):
    """Read the actual declarations, including the exported workspace UTI."""
    if info.get('CFBundleIdentifier') != 'io.github.airanluo-dot.Axiom' or info.get('CFBundleExecutable') != 'Axiom':
        raise ValueError('Unexpected application identity')
    types = info.get('CFBundleDocumentTypes')
    if not isinstance(types, list) or len(types) != len(RANKS):
        raise ValueError('Unexpected document type count')
    ranks = {}
    for entry in types:
        identifiers = entry.get('LSItemContentTypes') if isinstance(entry, dict) else None
        if (not isinstance(identifiers, list) or len(identifiers) != 1
                or not isinstance(identifiers[0], str) or identifiers[0] not in RANKS
                or identifiers[0] in ranks or entry.get('CFBundleTypeRole') != 'Editor'):
            raise ValueError('Missing, duplicate or unexpected document handler')
        identifier = identifiers[0]
        rank = entry.get('LSHandlerRank')
        if rank != (RANKS[identifier] if packaged else 'None'):
            raise ValueError('Unexpected document handler rank for ' + identifier)
        ranks[identifier] = rank
    exports = info.get('UTExportedTypeDeclarations')
    if not isinstance(exports, list) or len(exports) != 1 or not isinstance(exports[0], dict):
        raise ValueError('Missing exported workspace type')
    workspace = exports[0]
    tags = workspace.get('UTTypeTagSpecification')
    if (workspace.get('UTTypeIdentifier') != WORKSPACE or workspace.get('UTTypeConformsTo') != ['public.json']
            or not isinstance(tags, dict) or tags.get('public.filename-extension') != ['axiom']
            or tags.get('public.mime-type') != 'application/vnd.axiom.workspace+json'):
        raise ValueError('Workspace type does not match the editable .axiom format')
    return ranks


def prepare_copy(source, destination):
    """Apply package ranks to a new, unsigned copy of Xcode's processed plist."""
    if (any(p.is_symlink() or not p.is_file() for p in (source, destination))
            or source.samefile(destination) or destination.stat().st_nlink != 1):
        raise ValueError('Expected independent regular property lists')
    original = source.read_bytes()
    if original != destination.read_bytes():
        raise ValueError('Staged property list differs from the Xcode product')
    info = plistlib.loads(original)
    checked = validate_handlers(info, packaged=False)
    v = version()
    if info.get('CFBundleVersion') != str(v['build']) or info.get('AxiomReleaseVersion') != v['semver']:
        raise ValueError('The Xcode product belongs to a different build')
    for entry in info['CFBundleDocumentTypes']:
        entry['LSHandlerRank'] = RANKS[entry['LSItemContentTypes'][0]]
    packaged = validate_handlers(info)
    fmt = plistlib.FMT_BINARY if original.startswith(b'bplist') else plistlib.FMT_XML
    destination.write_bytes(plistlib.dumps(info, fmt=fmt, sort_keys=False))
    if plistlib.loads(destination.read_bytes()) != info or source.read_bytes() != original:
        raise ValueError('Failed to retain original Xcode metadata while staging')
    return checked, packaged


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    parser.add_argument('destination', type=Path)
    args = parser.parse_args()
    print('Document handler ranks (intermediate, packaged)', prepare_copy(args.source, args.destination))
